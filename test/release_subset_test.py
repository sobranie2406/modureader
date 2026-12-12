"""A beta subset must contain exactly the requested installers and checksums."""
import hashlib
import os
import shutil
import subprocess
import zipfile
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts/release'))
from validate_assets import validate


class SubsetReleaseTest(unittest.TestCase):
    def test_flutter_zip_fallback_with_spaces_and_existing_files(self):
        script = Path(__file__).resolve().parents[1] / 'scripts/release/ensure-windows-unzip.sh'
        with tempfile.TemporaryDirectory(prefix='sdk test ') as tmp:
            root = Path(tmp)
            # Simulate Git Bash without unzip.
            for cmd in ('mkdir', 'cat', 'chmod'):
                (root / cmd).symlink_to(shutil.which(cmd))
            (root / 'python').symlink_to(sys.executable)
            (root / 'cygpath').write_text('#!/bin/bash\necho "$2"\n')
            (root / 'cygpath').chmod(0o755)
            output = root / 'path'
            env = dict(os.environ, PATH=tmp, RUNNER_TEMP=tmp, GITHUB_PATH=str(output))
            subprocess.run(['/bin/bash', script], env=env, check=True)
            unzip = Path(output.read_text().strip()) / 'unzip'
            archive = root / 'test sdk.zip'
            with zipfile.ZipFile(archive, 'w') as source:
                source.writestr('flutter/bin/flutter.bat', 'new')
            args = [unzip, '-q', '-o', archive, '-d', root / 'sdk']
            for _ in range(2):
                subprocess.run(args, env=env, check=True)
                sdk = root / 'sdk/flutter/bin/flutter.bat'
                self.assertEqual(sdk.read_text(), 'new')
                sdk.write_text('old')
            self.assertNotEqual(subprocess.run([unzip, '-l', archive], env=env,
                                               capture_output=True).returncode, 0)

    @unittest.skipUnless(shutil.which('jq'), 'source verification uses jq')
    def test_windows_rebuild_only_reuses_unchanged_apple_and_linux_inputs(self):
        repo = Path(__file__).resolve().parents[1]
        script = repo / 'scripts/release/reuse_artifacts.sh'
        workflow = Path('.github/workflows/build.yaml')
        current = (repo / workflow).read_text()
        step = ("      - if: matrix.platform == 'windows'\n"
                "        run: bash scripts/release/ensure-windows-unzip.sh\n")
        self.assertIn(step, current)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / workflow).parent.mkdir(parents=True)
            (root / workflow).write_text(current)
            (root / 'previous').write_text(current)
            (root / 'gh').write_text('''#!/bin/bash
if [[ "$2" == */compare/* ]]; then echo ahead; else
  echo '{"path":".github/workflows/build.yaml","head_repository":{"full_name":"demo/modu"},"head_branch":"release/test","event":"workflow_dispatch","head_sha":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}'
fi
''')
            (root / 'git').write_text('''#!/bin/bash
case "$1" in
  show) cat previous ;;
  diff) echo "$CHANGED_PATH" ;;
  fetch) exit 0 ;;
  *) exit 1 ;;
esac
''')
            for tool in ('gh', 'git'):
                (root / tool).chmod(0o755)
            env = dict(os.environ, PATH=tmp + os.pathsep + os.environ['PATH'],
                       MODU_BUILD_TARGETS='windows-x64,windows-arm64,harmony',
                       REUSE_RUN_ID='11', GITHUB_RUN_ID='12', GITHUB_REPOSITORY='demo/modu',
                       GITHUB_REF_NAME='release/test', GITHUB_SHA='b' * 40)

            def verify(path=str(workflow)):
                return subprocess.run(['bash', script, '--verify-source'], cwd=tmp,
                                      env=dict(env, CHANGED_PATH=path), capture_output=True)

            result = verify()
            self.assertEqual(result.returncode, 0, result.stderr)
            for changed in ('ios/Podfile', 'macos/Podfile', 'lib/main.dart', 'pubspec.yaml'):
                self.assertNotEqual(verify(changed).returncode, 0)
            for job in ('targets', 'prepare', 'desktop', 'ios', 'android'):
                (root / workflow).write_text(current.replace(f'\n  {job}:\n', f'\n  {job}:\n    name: changed\n'))
                self.assertNotEqual(verify().returncode, 0)

    def test_exact_subset_and_no_other_platforms(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            names = ['android-arm64.apk', 'android-armeabi-v7a.apk', 'macos-arm64.dmg', 'windows-x64-setup.exe']
            for suffix in names:
                path = root / f'Modu-1.2.10-beta.1-{suffix}'
                path.write_bytes(b'fixture')
                path.with_name(path.name + '.sha256').write_text(
                    hashlib.sha256(b'fixture').hexdigest() + '  ' + path.name + '\n')
            targets = 'android,macos-arm64,windows-x64'
            self.assertEqual(validate(root, 'v1.2.10-beta.1', targets=targets), 4)
            with self.assertRaises(ValueError):
                validate(root, 'v1.2.10-beta.1')
            for invalid in ['', 'macos', targets + ',android']:
                with self.assertRaises(ValueError):
                    validate(root, 'v1.2.10-beta.1', targets=invalid)
            ios = root / 'Modu-1.2.10-beta.1-ios-arm64.ipa'
            ios.write_bytes(b'fixture')
            ios.with_name(ios.name + '.sha256').write_text(
                hashlib.sha256(b'fixture').hexdigest() + '  ' + ios.name + '\n')
            targets += ',ios'
            self.assertEqual(validate(root, 'v1.2.10-beta.1', targets=targets), 5)
            (root / 'unrequested.ipa').write_bytes(b'fixture')
            with self.assertRaises(ValueError):
                validate(root, 'v1.2.10-beta.1', targets=targets)


if __name__ == '__main__':
    unittest.main()
