"""Exercise both anonymous download stages offline, including a failed retry."""
import hashlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.request import Request

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts/release'))
import verify_mirror as verify


class MirrorTest(unittest.TestCase):
    tag = 'v1.3.16'
    sha = 'a' * 40

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.assets = [
            dict(name=name, size=len(name), state='uploaded',
                 digest='sha256:' + hashlib.sha256(name.encode()).hexdigest(),
                 browser_download_url=f'https://github.com/{verify.REPO}/releases/download/{self.tag}/{name}')
            for name in sorted(verify.installer_names(self.tag, include_harmony=True))
        ]
        self.github = dict(tag_name=self.tag, draft=False, prerelease=False, name='Title',
                           body='中文\nEnglish\n', assets=self.assets)
        self.gitee = dict(self.github, body='中文\r\nEnglish', assets=[
            dict(name=a['name'], browser_download_url=a['browser_download_url'].replace('github.com', 'gitee.com'))
            for a in self.assets])
        self.corrupt = False

    def download(self, url, read):
        if url.endswith(verify.MANIFEST):
            return self.public
        if '/releases/tags/' in url:
            return self.github if 'api.github.com' in url else self.gitee
        name = url.split('/')[-1]
        return read(io.BytesIO(b'bad' if self.corrupt else name.encode()))

    def stage(self, name):
        with (patch.object(verify.subprocess, 'check_output', return_value=f'{self.sha}\trefs/tags/{self.tag}'),
              patch.object(verify, 'fetch', side_effect=self.download)):
            verify.verify(name, self.tag, self.sha, self.root)

    def test_both_ink_installers_required_but_never_offered_as_updates(self):
        for tag in ('v1.3.17', 'v1.3.18', 'v1.4.0'):
            with self.subTest(tag=tag):
                self.check_ink(tag)

    def check_ink(self, tag):
        names = verify.installer_names(tag, include_harmony=True, include_eink=False)
        self.assertEqual(len(verify.installer_names(tag, targets='android')), 4)
        self.assertEqual(len(names), 11)
        assets = []
        for name in sorted(names) + [f'Modu-EInk-{tag[1:]}-android-armeabi-v7a.apk',
                                     f'Modu-EInk-{tag[1:]}-android-arm64-v8a.apk']:
            url = f'https://github.com/{verify.REPO}/releases/download/{tag}/{name}'
            assets.append(dict(self.assets[0], name=name, browser_download_url=url))
        release = dict(self.github, tag_name=tag, assets=assets)
        self.assertEqual(len(verify.installers(release, tag)), 13)
        updates = verify.create_manifest(release)['assets']
        self.assertEqual({a['name'] for a in updates}, verify.installer_names(tag, include_eink=False))
        for missing in assets[-2:]:
            with self.assertRaisesRegex(ValueError, 'exact stable installer set'):
                verify.installers(dict(release, assets=[a for a in assets if a != missing]), tag)

    def test_write_manifest_only_after_every_installer_matches(self):
        self.stage('github')
        self.assertEqual(len(list((self.root / 'assets').iterdir())), 11)
        self.corrupt = True
        with self.assertRaisesRegex(ValueError, 'SHA-256 mismatch'):
            self.stage('gitee')
        path = self.root / 'latest.json'
        self.assertFalse(path.exists())
        self.corrupt = False
        self.stage('gitee')
        self.public = json.loads(path.read_text())
        self.assertEqual(len(self.public['assets']), 10)
        self.stage('manifest')
        self.public['tag_name'] = 'v1.3.14'
        with self.assertRaisesRegex(ValueError, 'CDN'):
            self.stage('manifest')

    def test_rejects_extra_attachments_and_changed_notes(self):
        for change in [dict(body='other'), dict(assets=self.gitee['assets'] * 2), dict(prerelease=True)]:
            with self.assertRaises(ValueError):
                verify.check_mirror(self.github, {**self.gitee, **change})
        self.assets[-1]['browser_download_url'] = 'https://example.org/untrusted'
        with self.assertRaises(ValueError):
            verify.installers(self.github, self.tag)

    def test_existing_mismatched_files_are_preserved(self):
        (self.root / 'assets').mkdir()
        path = self.root / 'assets' / self.assets[0]['name']
        path.write_bytes(b'original')
        with self.assertRaisesRegex(ValueError, 'Invalid local installer'):
            self.stage('github')
        self.assertEqual(path.read_bytes(), b'original')

    def test_untrusted_redirects_stop_before_download(self):
        req = Request('https://gitee.com' + verify.MANIFEST)
        target = 'https://raw.giteeusercontent.com' + verify.MANIFEST
        redirect = verify.Redirects().redirect_request
        self.assertEqual(redirect(req, None, 302, '', {}, target).full_url, target)
        for url in (target + '.bad', target.replace('https:', 'http:'), 'https://example.org' + verify.MANIFEST):
            with self.assertRaises(ValueError):
                redirect(req, None, 302, '', {}, url)
