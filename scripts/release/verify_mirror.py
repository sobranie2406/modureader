"""Verify public Modu installers and prepare the Gitee manifest without publishing."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
import hashlib
import http.client
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time
from urllib import error, parse, request

from update_manifest import create_manifest
from validate_assets import installer_names

REPO = 'sobranie2406/modureader'
MANIFEST = f'/{REPO}/raw/master/updates/latest.json'
LIMIT = 1024 * 1024


class Redirects(request.HTTPRedirectHandler):
    max_redirections = 5

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        old, new = parse.urlsplit(req.full_url), parse.urlsplit(newurl)
        valid = False
        if old.hostname in ('github.com', 'release-assets.githubusercontent.com', 'objects.githubusercontent.com'):
            valid = new.hostname in ('release-assets.githubusercontent.com', 'objects.githubusercontent.com')
        elif old.hostname in ('gitee.com', 'raw.giteeusercontent.com', 'foruda.gitee.com'):
            if old.path == MANIFEST:
                valid = new.hostname in ('gitee.com', 'raw.giteeusercontent.com') and new.path == MANIFEST
            elif old.path.startswith((f'/{REPO}/releases/download/', f'/{REPO}/attach_files/', '/attach_file/')):
                valid = ((new.hostname == 'foruda.gitee.com' and new.path.startswith('/attach_file/'))
                         or (new.hostname == 'gitee.com' and new.path.startswith(f'/{REPO}/attach_files/')))
        if (not valid or new.scheme != 'https' or new.port not in (None, 443)
                or new.username is not None or new.fragment):
            raise ValueError('Untrusted release redirect')
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def fetch(url, read):
    for attempt in range(3):
        try:
            query = request.Request(url, headers={'User-Agent': 'Modu-Updater', 'Accept-Encoding': 'identity'})
            with request.build_opener(Redirects()).open(query, timeout=30) as response:
                if response.status != 200 or response.headers.get('Content-Encoding', 'identity') != 'identity':
                    raise ValueError('Invalid public download response')
                return read(response)
        except (error.URLError, ConnectionError, TimeoutError, http.client.HTTPException) as exc:
            if attempt == 2 or (isinstance(exc, error.HTTPError) and exc.code not in (408, 429, 500, 502, 503, 504)):
                raise
            time.sleep(2 ** attempt)


def metadata(url):
    def read(response):
        payload = response.read(LIMIT + 1)
        if len(payload) > LIMIT:
            raise ValueError('Metadata exceeds 1 MiB')
        return json.loads(payload)
    return fetch(url, read)


def installers(release, tag):
    expected = installer_names(tag, include_harmony=True)
    # Standalone APKs are mirrored, but never offered by the standard app.
    if tag == 'v1.3.17':
        expected.update(f'Modu-EInk-{tag[1:]}-android-{abi}.apk'
                        for abi in ('armeabi-v7a', 'arm64-v8a'))
    assets = release['assets']
    if (release['tag_name'] != tag or release['draft'] is not False or release['prerelease'] is not False
            or len(assets) != len(expected) or {a['name'] for a in assets} != expected):
        raise ValueError('Expected exact stable installer set')
    for asset in assets:
        name = asset['name']
        if (asset['state'] != 'uploaded' or type(asset['size']) is not int or not 0 < asset['size'] <= 2**31
                or not re.fullmatch(r'sha256:[a-fA-F0-9]{64}', asset['digest'] or '')
                or asset['browser_download_url'] != f'https://github.com/{REPO}/releases/download/{tag}/{name}'):
            raise ValueError(f'Invalid installer metadata for {name}')
    return assets


def check_mirror(release, mirror):
    tag = release['tag_name']
    if (mirror['tag_name'] != tag or mirror.get('prerelease') or mirror.get('draft')
            or mirror['name'] != release['name']
            or mirror['body'].replace('\r\n', '\n').strip() != release['body'].replace('\r\n', '\n').strip()):
        raise ValueError('Gitee version, title or notes differ')
    generated = {(tag + ext, f'https://gitee.com/{REPO}/archive/refs/tags/{tag}{ext}') for ext in ('.zip', '.tar.gz')}
    actual = [(a['name'], a['browser_download_url']) for a in mirror['assets']]
    expected = [(a['name'], a['browser_download_url'].replace('https://github.com/', 'https://gitee.com/'))
                for a in release['assets']]
    if sorted(item for item in actual if item not in generated) != sorted(expected):
        raise ValueError('Gitee installer names or links differ')


def verify_file(asset, path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size != asset['size']:
        raise ValueError(f'Invalid local installer {path.name}')
    with path.open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != asset['digest'][7:].lower():
            raise ValueError(f'Invalid local digest for {path.name}')


def transfer(asset, folder, mirror):
    path = folder / asset['name']
    if mirror or path.exists() or path.is_symlink():
        verify_file(asset, path)
        if not mirror:
            return
    url = asset['browser_download_url']
    if mirror:
        url = url.replace('https://github.com/', 'https://gitee.com/')

    def read(response):
        digest, size, start = hashlib.sha256(), 0, time.monotonic()
        with (nullcontext() if mirror else tempfile.TemporaryDirectory(dir=folder.parent)) as tmp:
            staged = Path(tmp) / path.name if tmp else None
            with (staged.open('wb') if staged else nullcontext()) as out:
                while block := response.read(LIMIT):
                    size += len(block)
                    if size > asset['size'] or time.monotonic() - start > 600:
                        raise ValueError(f'Exceeded size or timeout for {path.name}')
                    digest.update(block)
                    if out:
                        out.write(block)
            if size != asset['size'] or digest.hexdigest() != asset['digest'][7:].lower():
                raise ValueError(f'Size or SHA-256 mismatch for {path.name}')
            if staged:
                path.hardlink_to(staged)  # Fail if another process created the destination.
    fetch(url, read)


def save(path, data):
    text = json.dumps(data, ensure_ascii=False, indent=2) + '\n'
    if len(text.encode()) > LIMIT:
        raise ValueError('Release metadata exceeds 1 MiB')
    with tempfile.TemporaryDirectory(dir=path.parent) as temp:
        output = Path(temp) / path.name
        output.write_text(text, encoding='utf-8')
        output.replace(path)


def verify(stage, tag, source, root):
    if stage not in ('github', 'gitee', 'manifest'):
        raise ValueError('Unknown verification stage')
    if not re.fullmatch(r'v\d+\.\d+\.\d+', tag) or not re.fullmatch(r'[a-f0-9]{40}', source):
        raise ValueError('Expected stable tag and full package commit')
    ref = f'refs/tags/{tag}'
    remote = subprocess.check_output(['git', 'ls-remote', '--exit-code', f'https://github.com/{REPO}.git',
                                      ref, ref + '^{}'], text=True, timeout=30)
    refs = {key: value for value, key in (line.split() for line in remote.splitlines())}
    if refs.get(ref + '^{}', refs.get(ref)) != source:
        raise ValueError('Release tag does not match the verified commit')
    release = metadata(f'https://api.github.com/repos/{REPO}/releases/tags/{tag}')
    assets = installers(release, tag)
    folder = root / 'assets'
    folder.mkdir(parents=True, exist_ok=True)
    if folder.is_symlink() or {p.name for p in folder.iterdir()} - {a['name'] for a in assets}:
        raise ValueError('Unexpected local installer directory or files')
    if stage == 'gitee':
        check_mirror(release, metadata(f'https://gitee.com/api/v5/repos/{REPO}/releases/tags/{tag}'))
    if stage == 'manifest':
        expected = create_manifest(release)
        if (json.loads((root / 'latest.json').read_text(encoding='utf-8')) != expected
                or metadata('https://gitee.com' + MANIFEST) != expected):
            raise ValueError('Public manifest or local copy differs from GitHub. Check CDN freshness.')
        print(f"{tag} public manifest OK, {len(expected['assets'])} updates")
        return
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda asset: transfer(asset, folder, stage == 'gitee'), assets))
    if stage == 'github':
        save(root / 'github-release.json', release)
    else:
        save(root / 'latest.json', create_manifest(release))
    print(f"{tag} {stage} OK, {len(assets)} installers, {sum(a['size'] for a in assets)} bytes")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['github', 'gitee', 'manifest'])
    parser.add_argument('tag')
    parser.add_argument('commit')
    parser.add_argument('directory', type=Path)
    args = parser.parse_args()
    try:
        verify(args.stage, args.tag, args.commit, args.directory)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, http.client.HTTPException, subprocess.SubprocessError) as exc:
        parser.exit(1, f'Verification failed: {exc}\n')
