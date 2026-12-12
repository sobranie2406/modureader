# Development and release checks

## Local changes

Start with the user-visible behavior and the nearest regression test. Inspect the changed files and direct callers. Use [the project toolchain](local-toolchain.md) to generate sources when dependencies, translations or generator inputs change.

Run named tests from the repository root. Python 3.12+, Flutter and Node 22 are used in CI. Set up the JavaScript fixtures once if needed.

```sh
npm install --prefix build/js-tests jsdom@26.1.0 acorn@8.15.0
python3 scripts/dev/check.py test/widgets/reader_popup_preferences_test.dart test/release_matrix.test.mjs test/ci_pipeline_test.py
python3 scripts/dev/check.py --full
```

The command groups tests by runtime and runs those groups concurrently. Each command writes its own log under `build/checks/`. Only elapsed time, the log path and a short failure excerpt appear in the terminal. The full option covers Flutter tests, Python discovery, root-level Node tests and the QQ bot tests. Run the analyzer and relevant device checks separately.

## Build graph

1. Validate the requested targets and release version before compiling. Stable releases need the complete installer set.
2. Generate Dart, localization and reader JavaScript once for the checked-out revision. Standard builds and two Flutter test workers download that run's exact artifact with digest verification. Each host resolves its own Flutter plugins and checks the lockfile. Never pass a package cache, signing key or native output through the shared artifact. HarmonyOS generates sources separately with Flutter OH.
3. The two Flutter workers take alternating paths from one sorted file list. Analysis, native lifecycle checks, Python discovery and JavaScript regression tests each run once. The platform builds, model verification and community checks can run alongside the test workers.
4. Require the applicable quality, installation, architecture and signing checks before publishing. Test the packaged AppImage on Ubuntu 24.04, Ubuntu 26.04 and Arch. Keep the public release to eleven installers with matching bilingual notes.

## Reuse and recovery

- Run `python3 scripts/release/status.py RUN_ID --watch` for changed job states and failed-step links. It only reads the specified Modu run. Inspect the failed step first.
- Retry transient failures on the same revision with the failed-jobs action after the run finishes. If only a notification failed, verify delivery first and retry only that notification.
- For a changed revision on the same release branch, `reuse_run_id` supports `windows-x64,windows-arm64,harmony` or `macos-x64,macos-arm64,ios,harmony`. The recovery script checks ancestry, paths, build jobs and the successful jobs supplying each installer. It verifies the recovered subset and the final set with SHA-256. A changed shared input invalidates reuse.
- Only the WebKit SDK may cross release branches. It is an internal Actions artifact retained for up to 90 days. Look up a successful package workflow at the latest stable tag in this repository. Match Ubuntu 24.04 x64, Clang and LLD 18, the pinned build recipe (including version and source checksum) and the relocation patch. Verify the download digest, embedded sources, SDK and linked libraries before moving it into place. Missing, expired or incompatible archives fall back to a source build. The AppImage itself is always rebuilt for a new release.
- For a QQ notification failure, check the Worker’s [public status](https://modureader-bot.2406.fun/qq/status). If the matching event failed at the GitHub lookup and the remaining quota is zero, wait until the reported reset time before retrying the failed notification alone. Confirm the delivery result before any further action.
- Use the [mirror checks](../UPDATE_MIRROR.md#reusable-verification-commands) for public downloads and the client manifest. They can be repeated without running a build.
- For a requested official release, follow [Releasing](../RELEASING.md) and [Update mirror](../UPDATE_MIRROR.md). Verify the tag, GitHub assets, Gitee downloads and manifest, QQ and Telegram separately. Keep GitHub history and fast-forward the published branch only to verified release code.
