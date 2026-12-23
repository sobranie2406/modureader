"""Test the pinned Linux WebView producer and consumer without requiring a GPU."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import urljoin, urlsplit
from urllib.request import url2pathname

ROOT = Path(__file__).resolve().parents[1]


sys.path.insert(0, str(ROOT / 'scripts/release'))
import verify_linux_appimage as smoke


class AppImageRenderingTest(unittest.TestCase):
    def test_dmabuf_requires_visible_book_and_successful_binding(self):
        for lines, success in [
            ('', False),
            ('Modu WebView: DMA-BUF bound on Flutter display', True),
            ('Modu WebView: DMA-BUF bound on Flutter display\n'
             'Modu WebView: DMA-BUF import or binding failed', False),
        ]:
            with self.subTest(lines=lines), tempfile.TemporaryDirectory() as tmp:
                work = Path(tmp)
                for name in ('smoke.epub', 'smoke.pdf'):
                    (work / (name + '.log')).write_text(lines)
                with patch.object(smoke, 'launch') as launch, patch.object(smoke, 'wait_for_app') as wait:
                    if success:
                        smoke.verify('app', work, 'framebuffer', 'dmabuf')
                        self.assertEqual(wait.call_count, 3)
                    else:
                        with self.assertRaisesRegex(RuntimeError, 'DMA-BUF'):
                            smoke.verify('app', work, 'framebuffer', 'dmabuf')
                    env = launch.call_args.args[-1]
                    self.assertNotIn('LIBGL_ALWAYS_SOFTWARE', env)
                    self.assertNotIn('FLUTTER_INAPPWEBVIEW_LINUX_DISABLE_GL', env)
                    self.assertEqual(env['MODU_VERIFY_DMABUF'], '1')

    def test_software_auto_and_pixel_selectors(self):
        for mode in ['software', 'auto', 'pixel']:
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as tmp, \
                    patch.object(smoke, 'launch') as launch, patch.object(smoke, 'wait_for_app'):
                smoke.verify('app', Path(tmp), 'framebuffer', mode)
                env = launch.call_args.args[-1]
                self.assertEqual('LIBGL_ALWAYS_SOFTWARE' in env, mode == 'software')
                self.assertEqual('FLUTTER_INAPPWEBVIEW_LINUX_DISABLE_GL' in env, mode == 'pixel')


class WebViewFrameTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('c++') and shutil.which('cmake'), 'requires CMake and C++')
    def test_patched_frame_delivery(self):
        config = ROOT / '.dart_tool/package_config.json'
        if not config.is_file():
            self.skipTest('run flutter pub get first')
        uri = next(p['rootUri'] for p in json.loads(config.read_text())['packages']
                   if p['name'] == 'flutter_inappwebview_linux')
        source = Path(url2pathname(urlsplit(urljoin(config.as_uri(), uri)).path)) / 'linux'
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            native = root / 'native'
            shutil.copytree(source / 'in_app_webview', native / 'in_app_webview')
            for name in ('wpe_rendering.cmake', 'wpe-rendering.patch'):
                shutil.copy(ROOT / 'linux' / name, root)
            (root / 'CMakeLists.txt').write_text(
                'cmake_minimum_required(VERSION 3.14)\nproject(FrameTest CXX)\n'
                'add_subdirectory(native)\ninclude(wpe_rendering.cmake)\n'
                'modu_fix_wpe_rendering(webview)\n')
            (native / 'CMakeLists.txt').write_text(
                'set(HAVE_WPE_PLATFORM ON)\nadd_library(webview STATIC '
                'in_app_webview/in_app_webview.cc in_app_webview/inappwebview_egl_texture.cc)\n')
            for _ in range(2):
                subprocess.run(['cmake', '-S', root, '-B', root / 'build'], check=True,
                               stdout=subprocess.DEVNULL)
            patched = root / 'build/modu-webview/in_app_webview'
            cc = (patched / 'in_app_webview.cc').read_text()
            start = cc.index('void InAppWebView::OnWpePlatformBufferRendered')
            (root / 'frame_methods.inc').write_text(cc[start:cc.index('#endif', start)])
            self.assertIn('BindCurrentDmaBuf(', (patched / 'inappwebview_egl_texture.cc').read_text())
            self.assertNotIn('BindCurrentDmaBuf(', (native / 'in_app_webview/in_app_webview.cc').read_text())
            compiler = ['xcrun', '--sdk', 'macosx', 'clang++'] if sys.platform == 'darwin' else ['c++']
            subprocess.run([*compiler, '-std=c++17', '-Wall', '-Werror', '-pthread',
                            '-I', root, '-I', ROOT / 'linux', '-I', patched,
                            ROOT / 'test/native/WpeFrameTest.cpp', '-o', root / 'test'], check=True)
            subprocess.run([root / 'test'], check=True)
