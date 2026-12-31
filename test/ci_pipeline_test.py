"""Offline checks for shared build outputs and SDK provenance."""
import os
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/release"))
sys.path.insert(0, str(ROOT / "scripts/dev"))
sys.path.insert(0, str(ROOT / "scripts/testing"))
import flutter_shard
import appimage_sdk as sdk
import check
import status


class PipelineTest(unittest.TestCase):
    def test_generated_inputs_are_scoped_to_one_commit_and_run(self):
        workflows = ROOT / ".github/workflows"
        prepare = (workflows / "prepare-sources.yml").read_text()
        build = (workflows / "build.yaml").read_text()
        quality = (workflows / "pr-check.yml").read_text()
        self.assertEqual((prepare + build + quality).count("dart run build_runner build"), 1)
        self.assertEqual((prepare + build + quality).count("npm ci --prefix assets/foliate-js"), 1)
        self.assertEqual(build.count("name: generated-${{ github.sha }}"), 3)
        self.assertIn("name: generated-${{ steps.checkout.outputs.commit }}", prepare)
        self.assertIn("shard: [0, 1]", quality)
        self.assertIn("flutter_shard.py ${{ matrix.shard }} ${{ strategy.job-total }}", quality)
        self.assertEqual(quality.count("unittest discover"), 1)
        self.assertIn("needs.prepare.result == 'success'", build)
        for channel in ("qq", "telegram"):
            notification = build.split(f"  notify-{channel}:\n", 1)[1].split("\n  notify-", 1)[0]
            self.assertIn("if: always() && !cancelled() && needs.release.result == 'success'", notification)
        self.assertIn("needs.linux_appimage_smoke.result == 'success'", build)

    def test_flutter_suites_cover_every_file_once(self):
        left, right = (set(flutter_shard.shard(index, 2)) for index in range(2))
        self.assertFalse(left & right)
        self.assertEqual(left | right, set(Path("test").rglob("*_test.dart")))
        with self.assertRaises(ValueError):
            flutter_shard.shard(2, 2)

    def test_local_plan_runs_each_named_test_once_and_rejects_source(self):
        files = ["test/ci_pipeline_test.py", "test/release_matrix.test.mjs"] * 2
        tasks = dict(check.plan([ROOT / f for f in files]))
        self.assertEqual(set(tasks), {"python", "node"})
        self.assertEqual(tasks["python"].count("ci_pipeline_test"), 1)
        with self.assertRaises(ValueError):
            list(check.plan([ROOT / "lib/main.dart"]))

    def test_status_reports_the_failed_step_without_log_output(self):
        run = {"jobs": [{"name": "build", "conclusion": "failure", "url": "link", "steps": [
            {"name": "Setup", "conclusion": "success"}, {"name": "Compile", "conclusion": "failure"},
        ]}]}
        self.assertEqual(status.snapshot(run), {"build": "failure Compile  link"})


class SdkTest(unittest.TestCase):
    @patch.dict(os.environ, GITHUB_REPOSITORY=sdk.REPO)
    def test_requires_published_source_and_unexpired_matching_digest(self):
        name = "sdk-123"
        run = dict(head_repository=dict(full_name=sdk.REPO), head_sha="a"*40,
                   head_branch="release/1.3.15", conclusion="success", id=42)
        artifact = dict(name=name, expired=False, digest="sha256:"+"0"*64, id=93)

        def lookup(job=run, item=artifact):
            with patch.object(sdk, "api", side_effect=[
                dict(tag_name="v1.3.15"), dict(object=dict(type="commit", sha="a"*40)),
                dict(workflow_runs=[job]), *([dict(total_count=0, jobs=[])] if job["conclusion"] == "failure" else []),
                dict(artifacts=[item]),
            ]):
                return sdk.find_release_sdk(name)

        self.assertEqual(lookup(), (42, 93))
        for change in [dict(head_repository=dict(full_name="elsewhere/modu")),
                       dict(head_sha="c"*40), dict(head_branch="test"), dict(conclusion="failure")]:
            self.assertIsNone(lookup(job={**run, **change}))
        for change in [dict(name="other"), dict(expired=True), dict(digest=None)]:
            self.assertIsNone(lookup(item={**artifact, **change}))

    def test_only_post_release_notification_failures_allow_sdk_reuse(self):
        run = dict(conclusion="failure", id=42)
        jobs = [dict(name="linux-x64-appimage", conclusion="success"),
                dict(name="release", conclusion="success"),
                dict(name="notify-qq / announce", conclusion="failure")]
        with patch.object(sdk, "api", return_value=dict(total_count=3, jobs=jobs)):
            self.assertTrue(sdk.published_packages_passed(run))
            for i in (0, 1):
                jobs[i]["conclusion"] = "skipped"
                self.assertFalse(sdk.published_packages_passed(run))
                jobs[i]["conclusion"] = "success"
            jobs[2]["name"] = "quality / Flutter Test 0"
            self.assertFalse(sdk.published_packages_passed(run))
        with patch.object(sdk, "api", return_value=dict(total_count=4, jobs=jobs)):
            self.assertFalse(sdk.published_packages_passed(run))

    @patch.object(sdk, "compatible_host", return_value=True)
    @patch.object(sdk, "check_install")
    @patch.object(sdk.subprocess, "check_output", return_value="ok")
    def test_failed_sdk_never_replaces_prefix(self, dependencies, check_install, host):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            docs = root / "contents/share/doc/modu-wpe"
            docs.mkdir(parents=True)
            prefix = root / "output"
            archive = root / "sdk.tar.gz"
            for file in (sdk.ROOT / "build_appimage_wpe.py", sdk.PATCH):
                (docs / file.name).write_bytes(file.read_bytes())

            def pack():
                with tarfile.open(archive, "w:gz") as target:
                    target.add(root / "contents", arcname=".")

            pack()
            dependencies.return_value = "libmissing.so => not found"
            with self.assertRaises(ValueError):
                sdk.restore(archive, prefix)
            self.assertFalse(prefix.exists())
            dependencies.return_value = "ok"
            (docs / sdk.PATCH.name).write_text("wrong")
            pack()
            with self.assertRaises(ValueError):
                sdk.restore(archive, prefix)
            self.assertFalse(prefix.exists())
            (docs / sdk.PATCH.name).write_bytes(sdk.PATCH.read_bytes())
            pack()
            sdk.restore(archive, prefix)
            self.assertTrue(prefix.is_dir())
            self.assertEqual(check_install.call_count, 2)
