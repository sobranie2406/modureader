"""Package real release outputs, checking architecture before creating archives."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import struct
import subprocess
import zipfile
from verify_mobile import ANDROID_ABIS, verify_android_apk, verify_apple_bundle
from bundle_models import verify_archive, verify_directory

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "dist-release"


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def write_checksum(path):
    with path.open("rb") as artifact:
        digest = hashlib.file_digest(artifact, "sha256").hexdigest()
    # Binary output preserves LF on Windows as well: CRLF makes Unix checksum
    # readers interpret the carriage return as part of the artifact filename.
    path.with_name(path.name + ".sha256").write_bytes(
        f"{digest}  {path.name}\n".encode("utf-8"))


def one(pattern):
    files = list(ROOT.glob(pattern))
    if len(files) != 1:
        raise RuntimeError(f"Expected one {pattern}, got {files}")
    return files[0]


def verify(path, platform, arch):
    data = path.read_bytes()[:4096]
    if platform == "windows":
        offset = struct.unpack_from("<I", data, 0x3C)[0]
        assert data[:2] == b"MZ" and data[offset:offset+4] == b"PE\0\0", path
        machine = struct.unpack_from("<H", data, offset+4)[0]
        assert machine == {"x64": 0x8664, "arm64": 0xAA64}[arch], (path, machine)
    elif platform == "linux":
        assert data[:5] == b"\x7fELF\x02", path
        machine = struct.unpack_from("<H", data, 18)[0]
        assert machine == {"x64": 62, "arm64": 183}[arch], (path, machine)
    else:
        expected = "x86_64" if arch == "x64" else "arm64"
        assert expected in run("lipo", "-archs", str(path)).split(), path


def notices(folder, platform, appimage=False):
    folder.mkdir(parents=True, exist_ok=True)
    for name in ("LICENSE", "NOTICE", "UPSTREAM.md", "PRIVACY.md"):
        shutil.copy2(ROOT / name, folder / name)
    shutil.copytree(ROOT / "LICENSES", folder / "LICENSES", dirs_exist_ok=True)
    shutil.copy2(ROOT / "docs/RELEASING.md", folder / "INSTALL.md")
    sha = run("git", "rev-parse", "HEAD")
    (folder / "SOURCE.txt").write_text(
        f"Modu / 默读 — derived from Anx Reader and ReadAny\n"
        f"GPL-3.0-or-later. Corresponding source revision: {sha}\n"
        f"https://github.com/sobranie2406/modureader/tree/{sha}\n"
        f"https://github.com/sobranie2406/modureader/archive/{sha}.tar.gz\n"
        "Dependency versions and source URLs: pubspec.lock, UPSTREAM.md.\n",
        encoding="utf-8",
    )
    if platform == 'linux' and not appimage:
        source_packages = []
        for package in ("libwpewebkit-2.0-1", "libwpe-1.0-1", "libwpebackend-fdo-1.0-1"):
            copyright_file = Path("/usr/share/doc") / package / "copyright"
            shutil.copy2(copyright_file, folder / "LICENSES" / f"{package}-copyright.txt")
            source_packages.append(run("dpkg-query", "--show",
                "--showformat=${source:Package} ${source:Version}", package))
        with (folder / "SOURCE.txt").open("a", encoding="utf-8") as source:
            source.write("\nBundled WPE libraries — Debian corresponding source packages:\n")
            source.write("\n".join(source_packages))
            source.write("\nRetrieve with apt-get source PACKAGE=VERSION after enabling matching deb-src repositories.\n")


def package_signed_apk(apk, arch, name, *, eink=False):
    # Gradle must have signed the APK; verify it, do not silently ship debug.
    sdk = Path(os.environ["ANDROID_HOME"])
    apksigner = sorted((sdk / "build-tools").glob("*/apksigner"))[-1]
    run(str(apksigner.parent / 'zipalign'), '-c', '-P', '4' if arch == 'armv7' else '16', '4', str(apk))
    result = run(str(apksigner), "verify", "--verbose", "--print-certs", str(apk))
    expected = (ROOT / "docs/android-signing-certificate.sha256").read_text().strip()
    fingerprints = [line.rsplit(":", 1)[1].strip().lower() for line in result.splitlines()
                    if "certificate SHA-256 digest:" in line]
    assert fingerprints == [expected], "APK is not signed by the Modu release identity"
    if eink:
        spec = next(line.split()[1] for line in (ROOT / "pubspec.yaml").read_text().splitlines()
                    if line.startswith('version:'))
        version, build = spec.split('+')
        identity = f"package: name='com.modu.reader.ink' versionCode='{build}' versionName='{version}'"
        badging = run(str(apksigner.parent / "aapt"), "dump", "badging", str(apk))
        if not badging.startswith(identity) or "application-debuggable" in badging or "sdkVersion:'24'" not in badging:
            raise ValueError(f"Wrong E-Ink identity, version or minSdk: {apk}")
    shutil.copy2(apk, OUT / f"{name}.apk")


def package(platform, arch, version, appimage=False):
    if platform == 'android' and arch == 'x64':
        raise ValueError('Android x64 is an internal test target, not a release artifact')
    allowed = {
        'android': ('arm64', 'armv7'),
        'ios': ('arm64',),
        'linux': ('x64', 'arm64'),
        'macos': ('x64', 'arm64'),
        'windows': ('x64', 'arm64'),
    }
    if arch not in allowed[platform]:
        raise ValueError(f'Unsupported release architecture: {platform} {arch}')
    runtime = wpe_prefix = None
    if appimage:
        if (platform, arch) != ('linux', 'x64'):
            raise ValueError('AppImage packaging requires a Linux x64 build')
        runtime = os.environ.get('MODU_APPIMAGE_RUNTIME')
        if not runtime:
            raise RuntimeError('Set MODU_APPIMAGE_RUNTIME to the verified x64 AppImage runtime')
        wpe_prefix = os.environ.get('MODU_APPIMAGE_WPE_PREFIX')
        if not wpe_prefix:
            raise RuntimeError('Set MODU_APPIMAGE_WPE_PREFIX to the Ubuntu WPE runtime')
    filename_arch = ANDROID_ABIS[arch][0] if platform == "android" else arch
    name = f"Modu-{version}-{platform}-{filename_arch}"
    stage = OUT / 'staging' / (name + '-appimage' if appimage else name)
    if stage.exists():
        raise RuntimeError(f"Refusing to overwrite existing staging folder: {stage}")
    stage.mkdir(parents=True)
    if platform == "android":
        abi, _ = ANDROID_ABIS[arch]
        apk = ROOT / f"build/app/outputs/flutter-apk/app-{abi}-release.apk"
        verify_android_apk(apk, arch)
        with zipfile.ZipFile(apk) as archive:
            verify_archive(archive, 'assets/flutter_assets/')
            for notice in ('LICENSE', 'NOTICE', 'UPSTREAM.md', 'PRIVACY.md',
                           'LICENSES/Anx-Reader-MIT.txt',
                           'LICENSES/ReadAny-GPL-3.0-or-later.txt'):
                if not archive.read('assets/flutter_assets/' + notice).strip():
                    raise ValueError(f'Missing or empty bundled notice: {notice}')
            assert f"lib/{abi}/libapp.so" in archive.namelist()
            assert f"lib/{abi}/libflutter.so" in archive.namelist()
        package_signed_apk(apk, arch, name)
        ink = ROOT / f"android-eink/build/outputs/apk/release/ModuInk-{abi}-release.apk"
        verify_android_apk(ink, arch, eink=True)
        package_signed_apk(ink, arch, f"Modu-EInk-{version}-android-{abi}", eink=True)
        # Licenses are bundled as Flutter assets; source/attribution links are
        # published in the release notes, not as separate installer-like ZIPs.
        return
    if platform == "windows":
        bundle = ROOT / f"build/windows/{arch}/runner/Release"
        for binary in ("modu.exe", "flutter_windows.dll", "onnxruntime.dll", "tokenizers_ffi.dll"):
            verify(bundle / binary, platform, arch)
        shutil.copytree(bundle, stage, dirs_exist_ok=True,
                        ignore=shutil.ignore_patterns('*.pdb', '*.ilk', '*.exp', '*.lib'))
        verify_directory(stage / 'data/flutter_assets')
    elif platform == "linux":
        bundle = ROOT / f"build/linux/{arch}/release/bundle"
        verify(bundle / "modu", platform, arch)
        dependencies = run("ldd", str(bundle / "modu"))
        if "not found" in dependencies:
            raise RuntimeError(f"Unresolved Linux runtime libraries:\n{dependencies}")
        for binary in bundle.rglob("*tokenizers*.so"):
            verify(binary, platform, arch)
        shutil.copytree(bundle, stage, dirs_exist_ok=True, symlinks=True)
        verify_directory(stage / 'data/flutter_assets')
    elif platform == "macos":
        app = one("build/macos/Build/Products/Release/*.app")
        verify_apple_bundle(app, version)
        verify_directory(app / 'Contents/Frameworks/App.framework/Resources/flutter_assets')
        executable = run("/usr/libexec/PlistBuddy", "-c", "Print CFBundleExecutable", str(app / "Contents/Info.plist"))
        verify(app / "Contents/MacOS" / executable, platform, arch)
        subprocess.run(["ditto", str(app), str(stage / app.name)], check=True)
        # Flutter's CI build can leave an invalid resource seal. Seal the final
        # copied bundle with the agreed ad-hoc identity, preserving entitlements.
        subprocess.run(["codesign", "--force", "--deep", "--sign", "-",
                        "--entitlements", str(ROOT / "macos/Runner/Release.entitlements"),
                        str(stage / app.name)], check=True)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(stage / app.name)], check=True)
    elif platform == "ios":
        app = one("build/ios/iphoneos/*.app")
        verify_apple_bundle(app, version)
        verify_directory(app / 'Frameworks/App.framework/flutter_assets')
        executable = run("/usr/libexec/PlistBuddy", "-c", "Print CFBundleExecutable", str(app / "Info.plist"))
        verify(app / executable, platform, arch)
        (stage / "Payload").mkdir()
        subprocess.run(["ditto", str(app), str(stage / "Payload" / app.name)], check=True)
    else:
        raise ValueError(platform)
    notices(stage, platform, appimage=appimage)
    if platform == "ios":
        subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", str(stage), str(OUT / f"{name}.ipa")], check=True)
    else:
        from native_installers import build, build_linux_appimage
        if appimage:
            build_linux_appimage(stage, version, OUT, runtime, wpe_prefix)
        else:
            build_number = next(line.split('+', 1)[1].strip() for line in
                                (ROOT / 'pubspec.yaml').read_text().splitlines() if line.startswith('version:'))
            build(stage, platform, arch, version, OUT, build_number=build_number)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=["macos", "windows", "linux", "android", "ios"])
    parser.add_argument("arch", choices=["x64", "arm64", "armv7"])
    parser.add_argument('--appimage', action='store_true', help='Package a Linux x64 AppImage build')
    args = parser.parse_args()
    version = next(line.split(":", 1)[1].strip().split("+")[0] for line in (ROOT / "pubspec.yaml").read_text().splitlines() if line.startswith("version:"))
    os.chdir(ROOT)
    OUT.mkdir(exist_ok=True)
    package(args.platform, args.arch, version, appimage=args.appimage)
    for path in OUT.iterdir():
        if path.is_file() and path.suffix != ".sha256":
            write_checksum(path)
