"""Keep the native launcher declarations and the Flutter choices in sync."""
import json
from pathlib import Path
import re
import unittest
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
ANDROID = '{http://schemas.android.com/apk/res/android}'
COLORS = {'green', 'ocean', 'purple', 'ink', 'sunset', 'pink'}


class AppIconsTest(unittest.TestCase):
    def test_desktop_previews_and_mobile_variants(self):
        ios = ROOT / 'ios/Runner/Assets.xcassets'
        project = (ROOT / 'ios/Runner.xcodeproj/project.pbxproj').read_text()
        settings = re.findall(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]+)"', project)
        self.assertTrue(settings)
        for names in settings:
            self.assertEqual(set(names.split()), {'Modu' + c.title() for c in COLORS})
        harmony = ROOT / 'ohos/AppScope'
        icons = json.loads((harmony / 'app.json5').read_text())['app']['alternateIcons']
        self.assertEqual({icon['name'] for icon in icons}, COLORS)
        for icon in icons:
            media = icon['icon'].removeprefix('$media:')
            self.assertTrue((harmony / 'resources/base/media' / (media + '.png')).is_file())
        for name in COLORS | {'modu'}:
            for ext in ['ico', 'png']:
                self.assertTrue((ROOT / f'assets/icon/modu-{name}.{ext}').is_file())
            key = 'AppIcon' if name == 'modu' else 'Modu' + name.title()
            folder = ios / (key + '.appiconset')
            for item in json.loads((folder / 'Contents.json').read_text())['images']:
                self.assertTrue((folder / item['filename']).is_file())

    def test_only_launchers_switch_never_the_running_reader(self):
        android = ROOT / 'android/app/src/main'
        app = ElementTree.parse(android / 'AndroidManifest.xml').find('application')
        launchers = {el.get(ANDROID + 'name'): el for el in app
                     if any(c.get(ANDROID + 'name') == 'android.intent.category.LAUNCHER'
                            for c in el.findall('intent-filter/category'))}
        self.assertEqual(set(launchers), {'.Launcher' + c.title() for c in COLORS | {'modu'}})
        self.assertEqual([name for name, el in launchers.items()
                          if el.get(ANDROID + 'enabled', 'true') == 'true'], ['.LauncherModu'])
        self.assertEqual(launchers['.LauncherModu'].tag, 'activity')
        for color in COLORS:
            alias = launchers['.Launcher' + color.title()]
            self.assertEqual(alias.get(ANDROID + 'targetActivity'), '.IconLauncher')
            self.assertEqual(alias.get(ANDROID + 'icon'), '@mipmap/launcher_' + color)

    def test_android_recents_only_shows_the_reader(self):
        manifest = ElementTree.parse(ROOT / 'android/app/src/main/AndroidManifest.xml')
        activities = {el.get(ANDROID + 'name'): el
                      for el in manifest.findall('application/activity')}
        for name in ('.LauncherModu', '.IconLauncher'):
            self.assertEqual(activities[name].get(ANDROID + 'excludeFromRecents'), 'true', name)
            self.assertEqual(activities[name].get(ANDROID + 'autoRemoveFromRecents'), 'true', name)
        self.assertNotEqual(activities['.MainActivity'].get(ANDROID + 'excludeFromRecents'), 'true')

    def test_android_adaptive_icons_share_one_foreground(self):
        res = ROOT / 'android/app/src/main/res'
        foreground = res / 'mipmap-nodpi/ic_launcher_foreground.xml'
        self.assertEqual(list(res.glob('mipmap-*/ic_launcher_foreground.*')), [foreground])
        self.assertEqual(ElementTree.parse(foreground).getroot().get(ANDROID + 'drawable'),
                         '@mipmap/ic_launcher_artwork')
        self.assertTrue((res / 'mipmap-nodpi/ic_launcher_artwork.webp').is_file())
        icons = {'ic_launcher', 'ic_launcher_round'} | {'launcher_' + c for c in COLORS}
        for name in icons:
            with self.subTest(icon=name):
                icon = ElementTree.parse(res / 'mipmap-anydpi-v26' / f'{name}.xml')
                self.assertEqual(icon.find('foreground').get(ANDROID + 'drawable'),
                                 '@mipmap/ic_launcher_foreground')
                bg = 'ic_launcher_background' if name.startswith('ic_') else name + '_bg'
                self.assertEqual(icon.find('background').get(ANDROID + 'drawable'), '@mipmap/' + bg)
                self.assertTrue(list(res.glob(f'mipmap-*/{bg}.png')))
