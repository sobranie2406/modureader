import fs from 'node:fs';

export const desktops = [
  {os: 'ubuntu-24.04', platform: 'linux', arch: 'x64', container: 'debian:trixie'},
  {os: 'ubuntu-24.04', platform: 'linux', arch: 'x64', container: 'ubuntu:24.04', appimage: true},
  {os: 'ubuntu-24.04-arm', platform: 'linux', arch: 'arm64', container: 'debian:trixie'},
  {os: 'windows-2025', platform: 'windows', arch: 'x64', sdk_arch: 'x64', model_test: true},
  {os: 'windows-11-arm', platform: 'windows', arch: 'arm64', sdk_arch: 'x64'},
  {os: 'macos-15-intel', platform: 'macos', arch: 'x64', xcode_arch: 'x86_64'},
  {os: 'macos-15', platform: 'macos', arch: 'arm64', xcode_arch: 'arm64', model_test: true},
];

export function selectTargets(value) {
  const names = new Set([...desktops.map(t => `${t.platform}-${t.arch}`), 'android', 'ios', 'harmony']);
  const requested = value === 'all' ? [...names] : value.split(',').map(s => s.trim());
  if (!requested.length || requested.some(t => !names.has(t))) throw Error('Invalid release targets');
  const desktop = desktops.filter(t => requested.includes(`${t.platform}-${t.arch}`));
  return {desktop, has_desktop: desktop.length > 0, linux_appimage: requested.includes('linux-x64'), android: requested.includes('android'), ios: requested.includes('ios'), harmony: requested.includes('harmony')};
}

export function validateRelease(tag, version, targets, reuse) {
  if (!tag) return;
  if (!version || tag !== 'v' + version) throw Error('Release tag does not match pubspec.yaml');
  if (/^v\d+\.\d+\.\d+$/.test(tag) && targets !== 'all' && !reuse) {
    throw Error('A stable release needs the complete installer set');
  }
}

if (process.env.GITHUB_OUTPUT) {
  const {MODU_RELEASE_TAG, MODU_BUILD_TARGETS = 'all', REUSE_RUN_ID} = process.env;
  if (MODU_RELEASE_TAG) {
    const version = fs.readFileSync('pubspec.yaml', 'utf8').match(/^version:\s*([^+\s]+)/m)?.[1];
    validateRelease(MODU_RELEASE_TAG, version, MODU_BUILD_TARGETS, REUSE_RUN_ID);
  }
  for (const [key, value] of Object.entries(selectTargets(MODU_BUILD_TARGETS))) {
    fs.appendFileSync(process.env.GITHUB_OUTPUT, `${key}=${JSON.stringify(value)}\n`);
  }
}
