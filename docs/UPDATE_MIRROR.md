# Application update mirror

## Release procedure

Verify all packages and their checksums before updating the mirror manifest. The standard release contains eleven packages from 1.3.14. Every release from 1.3.17 includes two additional standalone Android E-Ink APKs for a total of thirteen installers. Versions 1.3.11–1.3.13 have ten.

A single Update Source option controls both checking and downloading. Each fresh app launch starts with GitHub preferred. A GitHub check that fails because of connection, timeout, TLS/certificate or HTTP request errors falls back to the fixed HTTPS Gitee manifest and switches the source for the whole workflow:

```text
https://gitee.com/sobranie2406/modureader/raw/master/updates/latest.json
```

Successful GitHub checks use GitHub metadata and downloads. A check resolved through Gitee uses Gitee downloads. Changing the source clears pending release/download information and requires a fresh check; downloads never silently switch sources or combine responses from two sources.

### Release package matrix

| Platform | Architectures | Package |
| --- | --- | --- |
| Android | ARM64 and ARMv7 (32-bit, from 1.3.14) | APK |
| iOS | ARM64 | IPA (unsigned; user signing required) |
| macOS | ARM64, x64 | DMG |
| Windows | ARM64, x64 | setup EXE |
| Debian 13 | ARM64, x64 | DEB |
| Arch Linux, Ubuntu 24.04 and 26.04 (Ubuntu from 1.3.12) | x64 | AppImage |
| HarmonyOS | ARM64 | Unsigned HAP; manual signing/installation |

From 1.3.17 onward, mirror both signed `Modu-EInk-<version>-android-{armeabi-v7a,arm64-v8a}.apk` files alongside the standard installers. Their package ID is `com.modu.reader.ink`. Exclude both from the standard update manifest.

The update manifest lists ten packages from 1.3.14. Android uses the running app’s ABI to select the APK. Download the HarmonyOS HAP from the release page and verify it against the GitHub release asset digest.

### macOS browser downloads

On macOS, the app opens the checked source's DMG download link in the default browser. It does not download the DMG in-app, monitor browser completion, verify the browser-downloaded file's SHA-256 or confirm installation. A successful browser handoff means only that the link opened. Do not reuse an old in-app DMG cache. Open the downloaded DMG, quit Modu and replace the app in Applications; the library is preserved. These packages are not Apple-notarized.

If a GitHub browser download fails, select Gitee, check again and download from that source. The app does not switch the browser download automatically. To verify a browser download manually, compare its SHA-256 with the GitHub installer digest or the mirror update manifest.

### Linux AppImage updates

Modu uses the x64 AppImage entry when running from an AppImage. After downloading and verifying the file, Modu shows where it was saved. Quit Modu, replace the old file and make the new one executable. DEB installations receive the DEB for their architecture.

## Publishing order

Gitee synchronization is a required part of every requested stable Modu release, together with GitHub publication. Do not ask whether to include it each time or silently defer it. Completion requires verified public mirror assets and the updated public manifest, not merely a successful GitHub workflow. If credentials, permissions or service limits block this process, preserve verified originals, report the blocker and remaining work, and do not claim the full release is complete.

The mirror repository contains explanations, update manifests and release assets, not imported application source. The existing release policy allows cleanup of old Gitee application releases within the previously agreed scope; it still requires target checks, backups and integrity verification. Any tool-enforced approval or expansion of scope is handled separately. This guide does not itself perform those actions.

1. Finish the stable GitHub release with all verified installers and corresponding source. Publish only installers as attachments.
2. Delete the old Gitee application releases and assets before creating/uploading the new one. First confirm the new GitHub packages are complete, the old version remains downloadable from GitHub, and local originals for uploading are retained. Check each old release's repository, tag and assets, then confirm the release list is empty. Preserve Git tags, source, branches and the separate `modu-models` repository.
3. Upload only the same-version, same-name, byte-identical installers to Gitee. Use the original packages verified in GitHub Actions.
4. Verify every public, anonymous Gitee download, redirect, byte length and SHA-256 against GitHub's asset `digest`. Mirror installer URLs follow `https://gitee.com/sobranie2406/modureader/releases/download/v<version>/<installer-name>`.
5. Generate the manifest from the GitHub Release API JSON: `python3 scripts/release/update_manifest.py github-release.json`. The script prints JSON; it neither uploads nor modifies the repository.
6. Only after verification, publish the result to `updates/latest.json` on the mirror repository's `master` branch. Clients require `modu_update_schema: 1`, a stable version and valid sizes/SHA-256 for their OS/architecture. The mirror can be unavailable between cleanup and upload; do not point the manifest at unverified assets to avoid that gap. Retry interrupted uploads from the local originals and confirm that only the new Gitee application release remains.

The historical GitHub cleanup scope covers releases/assets through 1.0.9, preserving tags and source. Releases from 1.1.0 onward remain. This does not mean GitHub retains only the newest release.

The manifest retains GitHub's `tag_name`, `draft`, `prerelease`, `body`, `assets` and original GitHub download URLs. The client derives the Gitee URLs itself; the manifest cannot choose arbitrary download hosts. The generator accepts the ten supported update packages for 1.3.14 and later and omits tokens, upload URLs and other API fields. It can also regenerate manifests from earlier stable releases.

## Reusable verification commands

For a stable release from 1.3.14 onward, set `TAG` to the release tag, `SHA` to the full commit from the verified package run and `DIR` to a local folder dedicated to that release. Use Python 3.12+ and Git. Each command verifies the remote tag. These commands only read remote data.

1. After publication on GitHub, run `python3 scripts/release/verify_mirror.py github "$TAG" "$SHA" "$DIR"`. The command downloads four installers at a time into `$DIR/assets/` and checks their digests. It verifies existing originals before reusing them and stops on a mismatch. Use an empty folder for a fresh public download check.
2. After uploading those installers to Gitee, run `python3 scripts/release/verify_mirror.py gitee "$TAG" "$SHA" "$DIR"`. It checks the title, notes, links and local originals, then streams and hashes all public mirror downloads. Only a successful check writes `$DIR/latest.json`. If this run fails, leave the public manifest unchanged.
3. After committing the verified manifest on Gitee, run `python3 scripts/release/verify_mirror.py manifest "$TAG" "$SHA" "$DIR"`. It checks the exact public URL used by the app. If a CDN still serves the previous version, wait for its cache to expire and repeat this last command.

## Fallback and integrity

- GitHub checking has a 12-second overall limit. Success avoids requesting the mirror. DNS errors, resets, timeouts, TLS/certificate failures and HTTP request errors, including 401, 403, 404, 407, 429 and 5xx, trigger an eight-second Gitee check. HTTPS certificate verification remains enabled. If both checks fail, the app reports failure rather than claiming to be current.
- When GitHub is available, its version/checksum information is authoritative; differing mirror versions or digests do not override it. The app does not downgrade the installed version.
- Internal downloads use the source resolved by that check. The expected size and SHA-256 are the same across sources; failure stops the download. Complete cached files are reverified before reuse and again before handing an installer to the OS. These file checks do not apply to the macOS browser handoff described above.
- Invalid manifests, unsafe redirects, cancellation, checksum failure, application errors and disk-write failures do not start a fallback request.
- Only HTTPS is accepted. Allowed Gitee paths are under `gitee.com/sobranie2406/modureader/`, the verified attachment CDN `foruda.gitee.com/attach_file/`, and the exact manifest path `/sobranie2406/modureader/raw/master/updates/latest.json` on `raw.giteeusercontent.com`. Other accounts, paths, ports and lookalike domains are rejected. GitHub redirects are restricted to official resource hosts listed in the code.
- The fixed official account and HTTPS establish manifest trust. SHA-256 verifies integrity, not a digital signature. Protect both publishing accounts and do not treat untrusted mirrors as official sources.
- If Gitee file-size, total-capacity or review limits cannot accommodate complete installers, report the limitation and resolve the publishing approach. Split archives or HTML download pages do not substitute for installable assets.

The client needs no Gitee login, does not read browser sessions and does not attach library configuration or API keys to update requests. Store distribution, Android installation confirmation and iOS self-signing restrictions remain applicable.

## Historical milestones and optional verification

The nine installers for 1.0.9 were anonymously downloaded and matched GitHub digests. The stable mirror manifest was published. Starting with `1.0.9+10028`, the client accepted Gitee raw-file CDN redirects.

After a release, the following opt-in check verifies public metadata redirects and simulates GitHub unavailability:

```sh
flutter test test/service/update/app_update_mirror_live_test.dart --dart-define=MODU_VERIFY_UPDATE_MIRROR=true
```

Verify the SHA-256 of each public installer.
