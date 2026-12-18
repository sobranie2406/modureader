"""Architecture checks must reject cross-labelled or malformed native binaries."""
import importlib.util
import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
import sys
import plistlib
import json
import zipfile
import os
import subprocess
import textwrap
import shutil
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts/release'))
from verify_mobile import apple_version, verify_android_elf, verify_apple_bundle
from windows_runtime import prepare_windows_runtime, verify_crt, pe_imports
import bundle_models
from verify_onnx_jni import CONSTRUCTORS, REQUIRED_CLASSES, definitions, verify_definitions
from validate_assets import validate as validate_release_assets


class ReleaseReplacementTest(unittest.TestCase):
    def run_publication(self, existing=False, api_failure=False, tag_changed=False,
                        tag_name='v1.1.3', replace=True):
        project = Path(__file__).resolve().parents[1]
        workflow = (project / '.github/workflows/build.yaml').read_text()
        step = workflow.split('      - name: Verify complete package set and publish release\n', 1)[1]
        block = textwrap.dedent(step.split('        run: |\n', 1)[1].split('\n  notify-telegram:', 1)[0])
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'scripts').symlink_to(project / 'scripts', target_is_directory=True)
            (root / 'pubspec.yaml').write_text(f'version: {tag_name[1:]}+1\n')
            (root / 'dist-release').mkdir()
            installer = f'Modu-{tag_name[1:]}-android-arm64.apk'
            for name in (installer, f'Modu-{tag_name[1:]}-android-armeabi-v7a.apk'):
                payload = root / 'dist-release' / name
                payload.write_bytes(b'fixture')
                payload.with_suffix('.apk.sha256').write_text(
                    f'{hashlib.sha256(b"fixture").hexdigest()}  {name}\n')
            env = dict(os.environ, RUNNER_TEMP=tmp, GITHUB_REPOSITORY='test/repo',
                       RELEASE_TAG=tag_name, RELEASE_COMMIT='b' * 40, RELEASE_TARGETS='android',
                       EXPECTED_TAG_COMMIT='a' * 40, CREATE_RELEASE_TAG=str(replace).lower(),
                       REPLACE_RELEASE=str(replace).lower())
            tag = json.dumps({'object': {'type': 'commit',
                                        'sha': ('c' if tag_changed else 'a') * 40}})
            releases = [{'tag_name': 'v1.1.2', 'assets': [{'id': 33, 'name': 'other.sha256'}]}]
            if existing:
                releases.append({'tag_name': tag_name, 'assets': [
                    {'id': 31, 'name': installer + '.sha256'}, {'id': 32, 'name': installer}]})
            releases = json.dumps([releases])
            # Run the actual workflow shell with a fake gh, never a network call.
            prelude = f'''set -euo pipefail
gh() {{
  printf '%s\\n' "$*" >> "$RUNNER_TEMP/calls"
  if [[ "$*" == "api repos/test/repo/git/ref/tags/$RELEASE_TAG" ]]; then
    printf '%s' '{tag}'
  elif [[ "$*" == "api --paginate --slurp repos/test/repo/releases?per_page=100" ]]; then
    {'return 1' if api_failure else "printf '%s' '" + releases + "'"}
  fi
}}
'''
            result = subprocess.run(['bash', '-c', prelude + block], env=env, cwd=root,
                                    capture_output=True, text=True)
            calls = (Path(tmp) / 'calls').read_text()
            return result, calls

    def test_missing_release_is_created_draft_from_new_source(self):
        result, calls = self.run_publication()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('sha=' + 'b' * 40, calls)
        self.assertIn('release create v1.1.3 --verify-tag --draft', calls)
        self.assertLess(calls.index('api --method PATCH'), calls.index('release create'))
        self.assertLess(calls.index('release upload'), calls.index('--draft=false'))

    def test_existing_release_is_hidden_and_replaced(self):
        result, calls = self.run_publication(existing=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('release edit v1.1.3 --draft\n', calls)
        self.assertNotIn('release create', calls)
        self.assertIn('release upload v1.1.3 dist-release/Modu-1.1.3-android-arm64.apk '
                      'dist-release/Modu-1.1.3-android-armeabi-v7a.apk --clobber', calls)
        self.assertNotIn('.sha256', calls)
        self.assertEqual([line for line in calls.splitlines() if '--method DELETE' in line],
                         ['api --method DELETE repos/test/repo/releases/assets/31'])
        self.assertLess(calls.index('release upload'), calls.index('--method DELETE'))
        self.assertLess(calls.index('--method DELETE'), calls.index('--draft=false'))

    def test_new_stable_and_beta_publish_installers_only(self):
        for tag_name, option in [('v1.1.3', '--latest'), ('v1.1.3-beta.1', '--prerelease')]:
            with self.subTest(tag=tag_name):
                result, calls = self.run_publication(tag_name=tag_name, replace=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f'release create {tag_name} dist-release/Modu-{tag_name[1:]}-android-arm64.apk', calls)
                self.assertIn(option, calls)
                self.assertNotIn('.sha256', calls)
                self.assertNotIn('--method DELETE', calls)

    def test_failed_listing_does_not_modify_tag_or_release(self):
        result, calls = self.run_publication(api_failure=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('--method PATCH', calls)
        self.assertNotIn('release ', calls)

    def test_unexpected_tag_does_not_modify_anything(self):
        result, calls = self.run_publication(tag_changed=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('--method PATCH', calls)
        self.assertNotIn('release ', calls)


class ReleaseAssetSetTest(unittest.TestCase):
    def fixture(self, folder):
        names = [f'Modu-1.0.0-{platform}-{arch}{suffix}'
                 for platform, suffix in [('android', '.apk'), ('linux', '.deb'),
                                          ('windows', '-setup.exe'), ('macos', '.dmg')]
                 for arch in ('x64', 'arm64')
                 if platform != 'android' or arch == 'arm64']
        names += ['Modu-1.0.0-android-armeabi-v7a.apk', 'Modu-1.0.0-ios-arm64.ipa', 'Modu-1.0.0-linux-x64.AppImage']
        for name in names:
            data = b'synthetic packaging test'
            (folder / name).write_bytes(data)
            (folder / (name + '.sha256')).write_text(f'{hashlib.sha256(data).hexdigest()}  {name}\n')
        return names

    def test_all_ten_packages_are_required_without_notices(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            self.fixture(folder)
            self.assertEqual(validate_release_assets(folder, 'v1.0.0'), 10)
            (folder / 'Modu-1.0.0-android-armeabi-v7a.apk').unlink()
            with self.assertRaisesRegex(ValueError, 'missing='):
                validate_release_assets(folder, 'v1.0.0')

    def test_bad_checksum_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            names = self.fixture(folder)
            (folder / names[0]).write_bytes(b'altered')
            with self.assertRaisesRegex(ValueError, 'Checksum mismatch'):
                validate_release_assets(folder, 'v1.0.0')

    def test_harmony_release_requires_eleven_packages_and_matching_checksum(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            self.fixture(folder)
            with self.assertRaisesRegex(ValueError, 'missing='):
                validate_release_assets(folder, 'v1.0.0', include_harmony=True)
            name = 'Modu-1.0.0-harmony-arm64.hap'
            payload = b'synthetic HAP; actual HAP structure checked before packaging'
            (folder / name).write_bytes(payload)
            (folder / (name + '.sha256')).write_text(
                f'{hashlib.sha256(payload).hexdigest()}  {name}\n')
            self.assertEqual(validate_release_assets(folder, 'v1.0.0', True), 11)
            (folder / name).write_bytes(b'truncated')
            with self.assertRaisesRegex(ValueError, 'Checksum mismatch'):
                validate_release_assets(folder, 'v1.0.0', True)

    def test_linux_x64_requires_both_deb_and_appimage_and_their_checksums(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            for suffix in ('.deb', '.AppImage'):
                name = f'Modu-1.0.0-linux-x64{suffix}'
                (folder / name).write_bytes(b'sample')
                (folder / (name + '.sha256')).write_text(
                    f'{hashlib.sha256(b"sample").hexdigest()}  {name}\n')
            self.assertEqual(validate_release_assets(folder, 'v1.0.0', targets='linux-x64'), 2)
            checksum = folder / 'Modu-1.0.0-linux-x64.AppImage.sha256'
            checksum.unlink()
            with self.assertRaisesRegex(ValueError, r'missing=.*AppImage\.sha256'):
                validate_release_assets(folder, 'v1.0.0', targets='linux-x64')

    def test_android_x64_cannot_be_packaged_or_published(self):
        with self.assertRaisesRegex(ValueError, 'internal test target'):
            release_package.package('android', 'x64', '1.0.0')
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            self.fixture(folder)
            (folder / 'Modu-1.0.0-android-x64.apk').write_bytes(b'test only')
            with self.assertRaisesRegex(ValueError, 'unexpected='):
                validate_release_assets(folder, 'v1.0.0')

    def test_stale_notices_attachment_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            self.fixture(folder)
            (folder / 'Modu-1.0.0-android-arm64-notices.zip').write_bytes(b'old')
            with self.assertRaisesRegex(ValueError, 'unexpected='):
                validate_release_assets(folder, 'v1.0.0')

    def test_checksum_must_reference_the_new_filename(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            self.fixture(folder)
            checksum = folder / 'Modu-1.0.0-ios-arm64.ipa.sha256'
            checksum.write_text(checksum.read_text().replace('.ipa', '-unsigned.ipa'))
            with self.assertRaisesRegex(ValueError, 'Checksum mismatch'):
                validate_release_assets(folder, 'v1.0.0')

    def test_mixed_versions_and_invalid_tags_are_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            self.fixture(folder)
            (folder / 'Modu-old.apk').write_bytes(b'old')
            with self.assertRaisesRegex(ValueError, 'unexpected='):
                validate_release_assets(folder, 'v1.0.0')
            with self.assertRaisesRegex(ValueError, 'Invalid version tag'):
                validate_release_assets(folder, '../bad')


class OnnxJniReleaseTest(unittest.TestCase):
    def valid_classes(self):
        return {name: {('<init>', CONSTRUCTORS[name])} if name in CONSTRUCTORS else set()
                for name in REQUIRED_CLASSES}

    def test_original_classes_and_constructors_pass(self):
        verify_definitions(self.valid_classes())

    def test_beta4_6331_renamed_tensor_info_is_rejected(self):
        classes = self.valid_classes()
        classes['Lc/l;'] = classes.pop('Lai/onnxruntime/TensorInfo;')
        with self.assertRaisesRegex(ValueError, 'classes removed/renamed'):
            verify_definitions(classes)

    def test_retained_class_with_rewritten_constructor_is_rejected(self):
        classes = self.valid_classes()
        classes['Lai/onnxruntime/OnnxTensor;'] = {('<init>', '(JLc/l;Ljava/nio/Buffer;)V')}
        with self.assertRaisesRegex(ValueError, 'constructor removed/rewritten'):
            verify_definitions(classes)

    def test_no_dex_is_rejected(self):
        with self.assertRaises(ValueError):
            verify_definitions({})

    def test_definitions_not_string_references(self):
        dump = """Class #0 header:
Class #0 -
  Class descriptor : 'Lactual/Class;'
  Static fields -
    name : 'field'
    type : 'Lai/onnxruntime/TensorInfo;'
  Direct methods -
    name : '<init>'
    type : '()V'
"""
        # dexdump without -f has no separate class header block.
        dump = dump.replace('Class #0 header:\n', '')
        self.assertEqual(definitions(dump), {'Lactual/Class;': {('<init>', '()V')}})

    def test_missing_native_constructor_is_rejected(self):
        classes = self.valid_classes()
        classes['Lai/onnxruntime/TensorInfo;'] = set()
        with self.assertRaises(ValueError):
            verify_definitions(classes)


class BundledModelsTest(unittest.TestCase):
    def test_manifest_pins_all_four_models_and_tokenizers(self):
        models = bundle_models.manifest()['models']
        self.assertEqual(len(models), 4)
        self.assertEqual({m['id'] for m in models}, {
            'all-MiniLM-L6-v2', 'bge-small-en-v1.5',
            'bge-small-zh-v1.5', 'multilingual-e5-small'})
        for model in models:
            self.assertRegex(model['revision'], r'^[0-9a-f]{40}$')
            self.assertEqual({f['name'] for f in model['files']},
                             {'model_quantized.onnx', 'tokenizer.json'})
            for item in model['files']:
                self.assertGreater(item['size'], 0)
                self.assertRegex(item['sha256'], r'^[0-9a-f]{64}$')

    def test_on_demand_packages_require_manifest_and_reject_weights(self):
        payload = b'public test model'
        manifest = {'models': [{'id': 'test', 'files': [{
            'name': 'model_quantized.onnx', 'size': len(payload),
            'sha256': hashlib.sha256(payload).hexdigest()}]}]}
        with tempfile.TemporaryDirectory() as tmp, patch.object(bundle_models, 'manifest', return_value=manifest):
            root = Path(tmp)
            base = root / 'assets/models/embeddings'
            base.mkdir(parents=True)
            with self.assertRaises(ValueError):
                bundle_models.verify_directory(root)
            (base / 'manifest.json').write_text(json.dumps(manifest))
            bundle_models.verify_directory(root)
            with zipfile.ZipFile(root / 'catalog.zip', 'w') as archive:
                archive.write(base / 'manifest.json', 'flutter_assets/assets/models/embeddings/manifest.json')
            with zipfile.ZipFile(root / 'catalog.zip') as archive:
                bundle_models.verify_archive(archive, 'flutter_assets/')
            (base / 'test').mkdir()
            model = base / 'test/model_quantized.onnx'
            model.write_bytes(payload)
            with self.assertRaises(ValueError):
                bundle_models.verify_directory(root)
            for content in (payload, b'x' * len(payload)):
                model.write_bytes(content)
                with zipfile.ZipFile(root / 'assets.zip', 'w') as archive:
                    for asset in base.rglob('*'):
                        if asset.is_file():
                            archive.write(asset, 'flutter_assets/' + asset.relative_to(root).as_posix())
                with zipfile.ZipFile(root / 'assets.zip') as archive:
                    with self.assertRaises(ValueError):
                        bundle_models.verify_archive(archive, 'flutter_assets/')
                    with self.assertRaises(ValueError):
                        bundle_models.verify_directory(root)

    def test_flutter_declares_only_manifest_not_model_directories(self):
        root = Path(__file__).resolve().parents[1]
        spec = (root / 'pubspec.yaml').read_text()
        self.assertIn('    - assets/models/embeddings/manifest.json\n', spec)
        for model in bundle_models.manifest()['models']:
            self.assertNotIn(f'    - assets/models/embeddings/{model["id"]}/', spec)
        self.assertNotIn('    - assets/models/embeddings/\n', spec)
        self.assertIn("androidTest.assets.srcDirs", (root / 'android/app/build.gradle').read_text())
        workflow = (root / '.github/workflows/build.yaml').read_text()
        self.assertNotIn('--install-assets', workflow)

    def test_staging_copies_verified_files_and_repairs_corrupt_assets(self):
        payload = b'pinned offline fixture'
        manifest = {'models': [{'id': 'fixture', 'files': [{
            'name': 'model_quantized.onnx', 'size': len(payload),
            'sha256': hashlib.sha256(payload).hexdigest()}]}]}
        with tempfile.TemporaryDirectory() as tmp, patch.object(bundle_models, 'manifest', return_value=manifest):
            source = Path(tmp) / 'source'
            target = Path(tmp) / 'assets'
            (source / 'fixture').mkdir(parents=True)
            original = source / 'fixture/model_quantized.onnx'
            original.write_bytes(payload)
            bundle_models.install_assets(source, target)
            staged = target / 'fixture/model_quantized.onnx'
            self.assertEqual(staged.read_bytes(), payload)
            staged.write_bytes(b'corrupt')
            bundle_models.install_assets(source, target)
            self.assertEqual(staged.read_bytes(), payload)
            original.write_bytes(b'corrupt input')
            with self.assertRaises(ValueError):
                bundle_models.install_assets(source, target)
            self.assertEqual(staged.read_bytes(), payload)

spec = importlib.util.spec_from_file_location(
    "release_package", Path(__file__).resolve().parents[1] / "scripts/release/package.py")
release_package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release_package)

native_spec = importlib.util.spec_from_file_location(
    'native_installers', Path(__file__).resolve().parents[1] / 'scripts/release/native_installers.py')
native = importlib.util.module_from_spec(native_spec)
native_spec.loader.exec_module(native)


class PortableAppImageTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        self.prefix = root / 'wpe'
        self.appdir = root / 'AppDir'
        self.app = self.appdir / 'usr/lib/modureader'
        self.processes = tuple(Path('libexec/wpe-webkit-2.0') / f'WPE{name}Process'
                               for name in ('Web', 'Network', 'GPU'))
        elf = bytearray(20)
        elf[:6] = b'\x7fELF\x02\x01'
        struct.pack_into('<H', elf, 18, 62)
        runtime = (
            Path('lib/libWPEWebKit-2.0.so.1.11.6'),
            Path('lib/wpe-webkit-2.0/injected-bundle/libWPEInjectedBundle.so'),
            *self.processes,
        )
        for binary in (self.app / 'modu', *(self.prefix / path for path in runtime)):
            binary.parent.mkdir(parents=True, exist_ok=True)
            binary.write_bytes(elf)
            binary.chmod(0o755)
        (self.prefix / 'lib/libWPEWebKit-2.0.so.1').symlink_to('libWPEWebKit-2.0.so.1.11.6')
        for name in ('share/wpe-webkit-2.0/inspector.gresource', 'share/doc/modu-wpe/SOURCE.txt'):
            path = self.prefix / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('fixture')
        (self.app / 'lib').mkdir()
        (self.app / 'lib/libWPEWebKit-2.0.so.1').write_text('old runtime')

    def test_wpe_and_helpers_use_private_relative_library_paths(self):
        wpe = self.appdir / 'usr/lib/libWPEWebKit-2.0.so.1'
        onnx = self.app / 'lib' / native.LINUX_ONNX_LIBRARY
        onnx.write_bytes((self.app / 'modu').read_bytes())

        def command(tool, *args, **kwargs):
            if tool == 'readelf':
                return 'Dynamic section at offset 1\nVersion needs section\nName: GLIBC_2.39'
            if tool == 'ldd':
                self.assertNotIn('LD_LIBRARY_PATH', kwargs['env'])
                return f'libWPEWebKit-2.0.so.1 => {wpe} (0x1)'
            return ''

        with patch.object(native, 'command', side_effect=command) as run:
            native.prepare_appimage_wpe(self.prefix, self.appdir, self.app)
        self.assertTrue(wpe.resolve().is_relative_to(self.appdir))
        self.assertFalse((self.app / 'lib/libWPEWebKit-2.0.so.1').exists())
        run.assert_any_call('patchelf', '--set-rpath', '$ORIGIN/lib:$ORIGIN/..',
                            self.app / 'modu')
        run.assert_any_call('patchelf', '--set-rpath', '$ORIGIN/../../lib',
                            self.appdir / 'usr' / self.processes[0])
        self.assertFalse(any(call.args[0] == 'patchelf' and call.args[-1] == onnx
                             for call in run.call_args_list))

    def test_missing_helper_fails_before_packing(self):
        (self.prefix / self.processes[0]).unlink()
        with self.assertRaisesRegex(ValueError, 'Incomplete.*WPEWebProcess'):
            native.prepare_appimage_wpe(self.prefix, self.appdir, self.app)

    def test_manette_and_its_dependencies_are_copied_from_build_packages(self):
        libraries = {
            'libmanette-0.2.so.0': 'libmanette-0.2-0',
            'libevdev.so.2': 'libevdev2',
            'libgudev-1.0.so.0': 'libgudev-1.0-0',
        }
        sources = {package: self.prefix / soname
                   for soname, package in libraries.items()}
        for source in sources.values():
            source.write_bytes((self.app / 'modu').read_bytes())

        def command(tool, *args, **kwargs):
            if tool == 'readelf':
                binary = args[-1].name
                if binary.startswith('libWPEWebKit-2.0.so.'):
                    return '(NEEDED) Shared library: [libmanette-0.2.so.0]'
                if binary == 'libmanette-0.2.so.0':
                    return '\n'.join(f'(NEEDED) Shared library: [{soname}]'
                                     for soname in libraries if soname != binary)
            if tool == 'dpkg-query' and args[0] == '-L':
                return str(sources[args[-1]])
            return ''

        copy_file = shutil.copy2

        def copy_with_fixture_notice(source, target, **kwargs):
            if Path(source).parent.parent == Path('/usr/share/doc'):
                Path(target).write_text('fixture license')
                return
            copy_file(source, target, **kwargs)

        with patch.object(native, 'command', side_effect=command), \
                patch.object(native.shutil, 'copy2', side_effect=copy_with_fixture_notice):
            native.prepare_appimage_wpe(self.prefix, self.appdir, self.app)
        for soname, package in libraries.items():
            self.assertEqual((self.appdir / 'usr/lib' / soname).read_bytes(),
                             sources[package].read_bytes())

    def test_rejects_components_built_for_newer_glibc(self):
        with patch.object(native, 'command',
                          return_value='Version needs section\nName: GLIBC_2.40'):
            with self.assertRaisesRegex(ValueError, 'GLIBC_2.40, newer than Ubuntu 24.04'):
                native.prepare_appimage_wpe(self.prefix, self.appdir, self.app)


class NativeInstallerTest(unittest.TestCase):
    def test_wrong_silent_switch_is_rejected_before_the_wizard(self):
        for arch in ('x64', 'arm64'):
            script = native.windows_script(Path('payload'), arch, '1.3.3-beta.1', Path('out'))
            self.assertIn('SetupLogging=yes', script)
            self.assertIn('function InitializeSetup(): Boolean;', script)
            self.assertIn("CompareText(ParamStr(I), '/S') = 0", script)
            self.assertIn('Result := False;', script)
            self.assertIn('/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-', script)
            self.assertNotIn('MsgBox(', script)

    def test_reading_link_registry_quotes_executable_and_argument(self):
        for arch in ('x64', 'arm64'):
            script = native.windows_script(Path('payload'), arch, '1.1.6', Path('out'))
            self.assertIn('[Registry]', script)
            self.assertIn('ValueName: "URL Protocol"', script)
            self.assertIn('ValueData: """{app}\\modu.exe"" ""%1"""', script)
            self.assertNotIn('Root: HKLM', script)

    def test_apple_reading_scheme_preserves_share_scheme(self):
        root = Path(__file__).resolve().parents[1]
        for platform in ('ios', 'macos'):
            with (root / platform / 'Runner/Info.plist').open('rb') as source:
                info = plistlib.load(source)
            schemes = [scheme for entry in info['CFBundleURLTypes']
                       for scheme in entry['CFBundleURLSchemes']]
            self.assertIn('modu', schemes)
            self.assertNotIn('https', schemes)
            if platform == 'ios':
                self.assertIn('ShareMedia-$(PRODUCT_BUNDLE_IDENTIFIER)', schemes)
                self.assertFalse(info['FlutterDeepLinkingEnabled'])

    def test_android_reading_filter_does_not_claim_web_links(self):
        import xml.etree.ElementTree as ET
        root = Path(__file__).resolve().parents[1]
        manifest = ET.parse(root / 'android/app/src/main/AndroidManifest.xml')
        ns = '{http://schemas.android.com/apk/res/android}'
        filters = [f for f in manifest.findall('.//activity/intent-filter')
                   if any(d.get(ns + 'scheme') == 'modu' for d in f.findall('data'))]
        targets = []
        for f in filters:
            data = f.findall('data')
            self.assertEqual(len(data), 1)
            self.assertEqual(data[0].get(ns + 'scheme'), 'modu')
            self.assertIsNone(data[0].get(ns + 'mimeType'))
            targets.append((data[0].get(ns + 'host'), data[0].get(ns + 'path')))
            self.assertTrue(any(c.get(ns + 'name') == 'android.intent.category.BROWSABLE'
                                for c in f.findall('category')))
        self.assertCountEqual(targets, [('read', None), ('bangumi', '/callback')])

    def test_linux_link_entry_preserves_single_instance_delivery(self):
        root = Path(__file__).resolve().parents[1]
        runner = (root / 'linux/my_application.cc').read_text()
        with tempfile.TemporaryDirectory() as tmp, patch.object(native, 'command') as validate_desktop:
            entry = Path(tmp) / 'modureader.desktop'
            for executable in ('modureader', 'AppRun'):
                with self.subTest(executable=executable):
                    native.write_linux_desktop_entry(entry, executable)
                    desktop = entry.read_text().splitlines()
                    self.assertIn(f'Exec={executable} %U', desktop)
                    mime_types = next(line for line in desktop if line.startswith('MimeType='))
                    self.assertIn('x-scheme-handler/modu', mime_types.removeprefix('MimeType=').split(';'))
                    validate_desktop.assert_called_with('desktop-file-validate', entry)
        self.assertIn('G_APPLICATION_HANDLES_COMMAND_LINE', runner)
        self.assertNotIn('G_APPLICATION_NON_UNIQUE', runner)
        self.assertIn('gtk_window_present', runner)

    def test_debian_prerelease_sorts_before_final(self):
        self.assertEqual(native.deb_version('0.1.0-beta.1'), '0.1.0~beta.1')
        self.assertEqual(native.deb_version('1.0.0'), '1.0.0')
        self.assertEqual(native.deb_version('0.1.0-beta.1', 6326), '0.1.0~beta.1-6326')
        with self.assertRaises(ValueError):
            native.deb_version('0.1.0-beta.1', 'bad\nrevision')

    def test_invalid_versions_cannot_inject_installer_configuration(self):
        for version in ('../x', 'v1.0.0', '1.0.0\nAppId=Other', '1.0.0;evil'):
            with self.assertRaises(ValueError):
                native.validate_version(version)

    def test_windows_native_os_restrictions_and_user_data_safety(self):
        for arch, rule in [('x64', 'x64os'), ('arm64', 'arm64')]:
            script = native.windows_script(Path('payload'), arch, '0.1.0-beta.1', Path('out'))
            self.assertIn(f'ArchitecturesAllowed={rule}\n', script)
            self.assertIn(f'ArchitecturesInstallIn64BitMode={rule}\n', script)
            self.assertIn('PrivilegesRequired=lowest', script)
            self.assertNotIn('[UninstallDelete]', script)
            self.assertIn('skipifsilent', script)

    def test_native_checksum_is_portable(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'package.deb'
            path.write_bytes(b'native package')
            native.checksum(path)
            self.assertEqual(path.with_suffix('.deb.sha256').read_bytes(),
                             f'{hashlib.sha256(b"native package").hexdigest()}  package.deb\n'.encode())

    def test_macos_install_window_only_contains_app_and_applications(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bundle, stage = root / 'bundle', root / 'image'
            (bundle / 'Modu.app/Contents/Resources').mkdir(parents=True)
            for name in ('LICENSE', 'NOTICE', 'SOURCE.txt', 'INSTALL.md'):
                (bundle / name).write_text(name)
            (bundle / 'LICENSES').mkdir()
            (bundle / 'LICENSES/OCR.txt').write_text('OCR license')
            (bundle / 'unrelated.txt').write_text('not an install item')
            calls = []

            def fake_command(*args):
                calls.append(args)
                if args[0] == 'ditto':
                    shutil.copytree(args[1], args[2])
                return ''

            with patch.object(native, 'command', side_effect=fake_command):
                native.prepare_macos_image(bundle, stage)
            self.assertEqual({p.name for p in stage.iterdir()}, {'Modu.app', 'Applications'})
            self.assertEqual(os.readlink(stage / 'Applications'), '/Applications')
            notices = stage / 'Modu.app/Contents/Resources/Distribution'
            self.assertEqual((notices / 'SOURCE.txt').read_text(), 'SOURCE.txt')
            self.assertEqual((notices / 'LICENSES/OCR.txt').read_text(), 'OCR license')
            self.assertFalse((bundle / 'Modu.app/Contents/Resources/Distribution').exists())
            self.assertEqual(calls[-1][:4], ('codesign', '--verify', '--deep', '--strict'))

    def test_only_installed_uninstaller_engine_can_have_different_architecture(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('LICENSE', 'NOTICE', 'SOURCE.txt'):
                (root / name).write_text('notice')
            data = bytearray(512)
            data[:2] = b'MZ'
            struct.pack_into('<I', data, 0x3c, 128)
            data[128:132] = b'PE\0\0'
            struct.pack_into('<H', data, 132, 0xaa64)
            for name in ('modu.exe', 'flutter_windows.dll', 'onnxruntime.dll', 'tokenizers_ffi.dll'):
                (root / name).write_bytes(data)
            struct.pack_into('<H', data, 132, 0x14c)
            (root / 'unins000.exe').write_bytes(data)
            native.verify_payload(root, 'windows', 'arm64', installed=True)
            with self.assertRaises(ValueError):
                native.verify_payload(root, 'windows', 'arm64')
            (root / 'wrong.dll').write_bytes(data)
            with self.assertRaises(ValueError):
                native.verify_payload(root, 'windows', 'arm64', installed=True)


class ArchitectureTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="modu-package-test-")
        self.addCleanup(self.directory.cleanup)
        self.binary = Path(self.directory.name) / "binary"

    def test_windows_x64_and_arm64_are_not_interchangeable(self):
        for arch, machine in {"x64": 0x8664, "arm64": 0xAA64}.items():
            data = bytearray(512)
            data[:2] = b"MZ"
            struct.pack_into("<I", data, 0x3C, 128)
            data[128:132] = b"PE\0\0"
            struct.pack_into("<H", data, 132, machine)
            self.binary.write_bytes(data)
            release_package.verify(self.binary, "windows", arch)
            with self.assertRaises(AssertionError):
                release_package.verify(self.binary, "windows", "arm64" if arch == "x64" else "x64")

    def test_linux_x64_and_arm64_are_not_interchangeable(self):
        for arch, machine in {"x64": 62, "arm64": 183}.items():
            data = bytearray(64)
            data[:5] = b"\x7fELF\x02"
            struct.pack_into("<H", data, 18, machine)
            self.binary.write_bytes(data)
            release_package.verify(self.binary, "linux", arch)
            with self.assertRaises(AssertionError):
                release_package.verify(self.binary, "linux", "arm64" if arch == "x64" else "x64")

    def test_text_file_cannot_pass_as_a_linux_program(self):
        self.binary.write_text("not a program")
        with self.assertRaises(AssertionError):
            release_package.verify(self.binary, "linux", "arm64")

    def test_missing_binary_is_an_error(self):
        with self.assertRaises(FileNotFoundError):
            release_package.verify(self.binary, "linux", "x64")

    def test_checksums_use_portable_lf_bytes(self):
        self.binary.write_bytes(b"Modu release artifact")
        release_package.write_checksum(self.binary)
        checksum = self.binary.with_name(self.binary.name + ".sha256").read_bytes()
        digest = hashlib.sha256(self.binary.read_bytes()).hexdigest()
        self.assertEqual(checksum, f"{digest}  binary\n".encode("utf-8"))
        self.assertNotIn(b"\r", checksum)


class CompatibilityTest(unittest.TestCase):
    def test_arm64_redist_excludes_only_unneeded_foreign_compatibility_dll(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / 'redist/arm64/Microsoft.VC143.CRT'
            source.mkdir(parents=True)
            bundle = root / 'bundle'
            bundle.mkdir()
            data = bytearray(1024)
            data[:2] = b'MZ'
            struct.pack_into('<I', data, 0x3c, 128)
            data[128:132] = b'PE\0\0'
            struct.pack_into('<HH', data, 132, 0xaa64, 1)
            struct.pack_into('<H', data, 148, 240)
            struct.pack_into('<H', data, 152, 0x20b)
            struct.pack_into('<I', data, 260, 16)
            struct.pack_into('<IIII', data, 400, 512, 0x1000, 512, 512)
            for name in ('msvcp140.dll', 'msvcp140_1.dll', 'vcruntime140.dll'):
                (source / name).write_bytes(data)
            struct.pack_into('<H', data, 132, 0x8664)
            (source / 'vcruntime140_1.dll').write_bytes(data)
            prepare_windows_runtime(bundle, 'arm64', root / 'redist')
            self.assertFalse((bundle / 'vcruntime140_1.dll').exists())
            verify_crt(bundle, 'arm64')
            # Both ordinary and delay imports must prevent unsafe exclusion.
            struct.pack_into('<H', data, 132, 0xaa64)
            for directory, name_offset in [(1, 12), (13, 4)]:
                image = bytearray(data)
                struct.pack_into('<II', image, 264 + directory * 8, 0x1000, 64)
                if directory == 13:
                    struct.pack_into('<I', image, 512, 1)
                struct.pack_into('<I', image, 512 + name_offset, 0x1080)
                image[640:659] = b'vcruntime140_1.dll\0\0'
                (bundle / 'modu.exe').write_bytes(image)
                self.assertIn('vcruntime140_1.dll', pe_imports(bundle / 'modu.exe'))
                with self.assertRaisesRegex(ValueError, 'Required CRT'):
                    prepare_windows_runtime(bundle, 'arm64', root / 'redist')

    def test_apple_prerelease_does_not_become_four_components(self):
        self.assertEqual(apple_version('0.1.0-beta.1+6325'), '0.1.0')
        self.assertEqual(apple_version('1.2.3'), '1.2.3')
        with self.assertRaises(ValueError):
            apple_version('0.1.0.1')

    def test_invalid_apple_bundle_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp)
            for version in ('0.1.0.1', '0.1.0-beta.1', '1.0.0'):
                (app / 'Info.plist').write_bytes(plistlib.dumps({
                    'CFBundleShortVersionString': version, 'CFBundleVersion': '6325'}))
                with self.assertRaises(ValueError):
                    verify_apple_bundle(app, '0.1.0-beta.1')
            (app / 'Info.plist').write_bytes(plistlib.dumps({
                'CFBundleShortVersionString': '0.1.0', 'CFBundleVersion': '6325'}))
            verify_apple_bundle(app, '0.1.0-beta.1')

    def test_android_16kb_load_segments_required_for_both_architectures(self):
        for machine in (62, 183):
            data = bytearray(120)
            data[:6] = b'\x7fELF\x02\x01'
            struct.pack_into('<H', data, 18, machine)
            struct.pack_into('<Q', data, 32, 64)
            struct.pack_into('<HH', data, 54, 56, 1)
            for alignment in (4096, 8192, 16384, 65536):
                struct.pack_into('<IIQQQQQQ', data, 64, 1, 5, 0, 0, 0, 120, 120, alignment)
                if alignment < 16384:
                    with self.assertRaisesRegex(ValueError, '16 KB'):
                        verify_android_elf(data, machine)
                else:
                    verify_android_elf(data, machine)
            with self.assertRaisesRegex(ValueError, 'architecture'):
                verify_android_elf(data, 183 if machine == 62 else 62)
            struct.pack_into('<Q', data, 80, 4096)  # Misaligned file offset.
            with self.assertRaisesRegex(ValueError, '16 KB'):
                verify_android_elf(data, machine)

    def test_android_armv7_elf32_requires_correct_architecture_and_alignment(self):
        data = bytearray(84)
        data[:6] = b'\x7fELF\x01\x01'
        struct.pack_into('<H', data, 18, 40)
        struct.pack_into('<I', data, 28, 52)
        struct.pack_into('<HH', data, 42, 32, 1)
        struct.pack_into('<8I', data, 52, 1, 0, 0, 0, 84, 84, 5, 4096)
        verify_android_elf(data, 40)
        with self.assertRaisesRegex(ValueError, 'ELF64'):
            verify_android_elf(data, 183)
        struct.pack_into('<I', data, 80, 2048)
        with self.assertRaisesRegex(ValueError, '4 KB'):
            verify_android_elf(data, 40)

    def test_android_malformed_or_empty_program_headers_are_rejected(self):
        for data in (b'', b'not an ELF', b'\x7fELF\x02\x01' + bytes(58)):
            with self.assertRaises(ValueError):
                verify_android_elf(data, 62)

    def test_windows_crt_is_app_local_and_architecture_checked(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for arch, machine in [('x64', 0x8664), ('arm64', 0xaa64)]:
                source = root / '14.44.35211' / arch / 'Microsoft.VC143.CRT'
                source.mkdir(parents=True)
                bundle = root / arch
                bundle.mkdir()
                data = bytearray(512)
                data[:2] = b'MZ'
                struct.pack_into('<I', data, 0x3c, 128)
                data[128:132] = b'PE\0\0'
                struct.pack_into('<H', data, 132, machine)
                for name in ['msvcp140.dll', 'msvcp140_1.dll', 'vcruntime140.dll', 'vcruntime140_1.dll']:
                    (source / name).write_bytes(data)
                prepare_windows_runtime(bundle, arch, root / '14.44.35211')
                verify_crt(bundle, arch)
                self.assertIn('SHA-256:', (bundle / 'WINDOWS-RUNTIME.txt').read_text())
                with self.assertRaises(ValueError):
                    verify_crt(bundle, 'arm64' if arch == 'x64' else 'x64')
                (bundle / 'msvcp140.dll').unlink()
                with self.assertRaisesRegex(ValueError, 'Missing'):
                    verify_crt(bundle, arch)


if __name__ == "__main__":
    unittest.main()
