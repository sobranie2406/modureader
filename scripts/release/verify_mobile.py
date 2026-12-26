"""Fail packaging on native mobile ABI, page-size or Apple version mistakes."""
import argparse
from pathlib import Path
import plistlib
import re
import struct
import zipfile
from verify_onnx_jni import verify_onnx_jni


def apple_version(version):
    if not re.fullmatch(r'\d+\.\d+\.\d+(?:-[A-Za-z0-9.]+)?(?:\+\d+)?', version):
        raise ValueError('Invalid application version')
    return version.split('+')[0].split('-')[0]


def verify_apple_bundle(app, expected):
    info = app / ('Contents/Info.plist' if (app / 'Contents').is_dir() else 'Info.plist')
    metadata = plistlib.loads(info.read_bytes())
    if metadata.get('CFBundleShortVersionString') != apple_version(expected):
        raise ValueError(f'Apple marketing version must be {apple_version(expected)}: {info}')
    if not re.fullmatch(r'\d+(?:\.\d+){0,2}', str(metadata.get('CFBundleVersion', ''))):
        raise ValueError(f'Invalid Apple build number: {info}')


ANDROID_ABIS = {
    'armv7': ('armeabi-v7a', 40),
    'arm64': ('arm64-v8a', 183),
    'x64': ('x86_64', 62),
}


def verify_android_elf(data, machine):
    is_armv7 = machine == ANDROID_ABIS['armv7'][1]
    page_size = 4096 if is_armv7 else 16384
    elf_class = 1 if is_armv7 else 2
    elf_header_size = 52 if is_armv7 else 64
    if len(data) < elf_header_size or data[:6] != b'\x7fELF' + bytes((elf_class, 1)):
        raise ValueError(f'Expected a little-endian ELF{32 if is_armv7 else 64} library')
    if struct.unpack_from('<H', data, 18)[0] != machine:
        raise ValueError('Incorrect Android native architecture')
    if is_armv7:
        offset = struct.unpack_from('<I', data, 28)[0]
        size, count = struct.unpack_from('<HH', data, 42)
        layout = struct.Struct('<8I')
        file_offset_field, address_field = 1, 2
    else:
        offset = struct.unpack_from('<Q', data, 32)[0]
        size, count = struct.unpack_from('<HH', data, 54)
        layout = struct.Struct('<IIQQQQQQ')
        file_offset_field, address_field = 2, 3
    if offset < elf_header_size or size < layout.size or not count or offset + size * count > len(data):
        raise ValueError('Malformed ELF program headers')
    has_load = False
    for i in range(count):
        header = layout.unpack_from(data, offset + i * size)
        if header[0] != 1:
            continue
        has_load = True
        alignment = header[7]
        if (alignment < page_size or alignment & (alignment - 1)
                or (header[address_field] - header[file_offset_field]) % page_size):
            raise ValueError(f'ELF LOAD segments must be {page_size // 1024} KB aligned')
    if not has_load:
        raise ValueError('ELF has no LOAD segments')


def verify_android_apk(apk, arch, *, eink=False):
    abi, machine = ANDROID_ABIS[arch]
    with zipfile.ZipFile(apk) as archive:
        if archive.testzip() is not None:
            raise ValueError('Corrupt APK')
        verify_onnx_jni(archive)
        libraries = [n for n in archive.namelist() if n.startswith('lib/') and n.endswith('.so')]
        libraries_needed = ['libonnxruntime.so', 'libonnxruntime4j_jni.so']
        if not eink:
            libraries_needed.extend(['libapp.so', 'libflutter.so', 'libtokenizers_ffi.so'])
        for required in libraries_needed:
            if f'lib/{abi}/{required}' not in libraries:
                raise ValueError(f'Missing Android native library: {required}')
        for name in libraries:
            if not name.startswith(f'lib/{abi}/'):
                raise ValueError(f'Unexpected APK ABI: {name}')
            try:
                verify_android_elf(archive.read(name), machine)
            except ValueError as error:
                raise ValueError(f'{name}: {error}') from error
    page_kb = 4 if arch == 'armv7' else 16
    print(f'Android {arch}: all {len(libraries)} native libraries have correct ABI and {page_kb} KB ELF alignment')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--apple-build-name', action='store_true')
    args = parser.parse_args()
    if args.apple_build_name:
        pubspec = Path(__file__).resolve().parents[2] / 'pubspec.yaml'
        version = next(line.split(':', 1)[1].strip() for line in pubspec.read_text().splitlines()
                       if line.startswith('version:'))
        print(apple_version(version))
