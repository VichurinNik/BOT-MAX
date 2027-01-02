import contextlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from unittest.mock import patch


if sys.platform == "win32":
    sys.modules["fcntl"] = types.ModuleType("fcntl")

spec = importlib.util.spec_from_file_location("update", Path(__file__).with_name("update.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
update_bot = module.update_bot


class DeploymentTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.state = Path(self.tmp.name)
        self.subs = contextlib.ExitStack()
        self.addCleanup(self.subs.close)
        self.subs.enter_context(patch.object(module, "STATE", self.state))
        module.record("deployed-sha", "old-sha")
        self.fetch = self.subs.enter_context(patch.object(module, "fetch_commit", return_value=(("git",), "new-sha")))
        self.ci = self.subs.enter_context(patch.object(module, "ci_succeeded", return_value=True))
        self.preview = self.subs.enter_context(patch.object(module, "build_and_check", return_value="new-tag"))
        self.current = self.subs.enter_context(patch.object(module, "current_api", return_value=("old-container", "old-image")))
        self.probe = self.subs.enter_context(patch.object(module, "probe"))
        self.start = self.subs.enter_context(patch.object(module, "start_live"))
        self.run = self.subs.enter_context(patch.object(module, "run", return_value="new-image"))
        self.bot = self.subs.enter_context(patch.object(module, "update_bot"))
        self.subs.enter_context(contextlib.redirect_stdout(io.StringIO()))

    def test_requires_green_ci(self):
        self.ci.return_value = False
        module.update()
        self.preview.assert_not_called()
        self.start.assert_not_called()
        self.bot.assert_not_called()

    def test_candidate_has_to_respond_before_switch(self):
        self.preview.side_effect = RuntimeError("preview failed")
        with self.assertRaises(RuntimeError):
            module.update()
        self.start.assert_not_called()
        self.assertEqual((self.state / "deployed-sha").read_text().strip(), "old-sha")

    def test_skips_candidate_superseded_during_build(self):
        self.fetch.side_effect = [(("git",), "new-sha"), (("git",), "newer-sha")]
        module.update()
        self.start.assert_not_called()

    def test_success_updates_record_only_after_startup(self):
        module.update()
        self.start.assert_called_once_with("new-image")
        self.bot.assert_called_once_with(("git",), "new-sha")
        self.assertEqual((self.state / "deployed-sha").read_text().strip(), "new-sha")
        self.assertFalse((self.state / "pending.json").exists())

    def test_returns_to_previous_image_when_switch_fails(self):
        self.start.side_effect = [subprocess.CalledProcessError(1, ["docker"]), None]
        with self.assertRaises(subprocess.CalledProcessError):
            module.update()
        self.assertEqual([call.args for call in self.start.call_args_list], [("new-image",), ("old-image",)])
        self.assertEqual((self.state / "deployed-sha").read_text().strip(), "old-sha")
        self.assertEqual((self.state / "failed-sha").read_text().strip(), "new-sha")

    def test_recovers_interrupted_switch_before_fetching_again(self):
        module.record("pending.json", json.dumps({
            "previous_image": "old-image",
            "previous_sha": "old-sha",
            "candidate_sha": "new-sha",
        }))
        module.update()
        self.fetch.assert_not_called()
        self.start.assert_called_once_with("old-image")
        self.assertFalse((self.state / "pending.json").exists())

    def test_current_verified_version_stays_running(self):
        self.fetch.return_value = (("git",), "old-sha")
        self.run.return_value = "old-image"
        module.update()
        self.preview.assert_not_called()
        self.start.assert_not_called()
        self.probe.assert_called_once_with("old-container")

    def test_bot_rollback_only_restarts_bot_and_preserves_api(self):
        module.record("max-pending.json", json.dumps({
            "previous": "old-sha old-bot", "previous_image": "old-bot", "candidate_sha": "new-sha",
        }))
        with patch.object(module, "start_bot") as restart:
            module.update()
        restart.assert_called_once_with("old-bot")
        self.fetch.assert_not_called()
        self.start.assert_not_called()
        self.assertEqual((self.state / "max-failed-sha").read_text().strip(), "new-sha")
        self.assertFalse((self.state / "max-pending.json").exists())

    def test_bot_switch_failure_restores_old_image(self):
        module.record("max-deployed", "old-sha old-bot")
        with (
            patch.object(module, "current_bot", return_value="old-bot"),
            patch.object(module, "build_bot", return_value="new-bot"),
            patch.object(module, "start_bot") as restart,
            patch.object(module, "check_max", side_effect=RuntimeError("MAX unavailable")),
        ):
            with self.assertRaises(RuntimeError):
                update_bot(("git",), "new-sha")
        self.assertEqual([call.args for call in restart.call_args_list], [("new-bot",), ("old-bot",)])
        self.assertEqual((self.state / "max-deployed").read_text().strip(), "old-sha old-bot")
        self.assertEqual((self.state / "max-failed-sha").read_text().strip(), "new-sha")

    def test_bot_skips_already_running_version(self):
        module.record("max-deployed", "new-sha new-bot")
        with (
            patch.object(module, "current_bot", return_value="new-bot"),
            patch.object(module, "build_bot") as build,
        ):
            update_bot(("git",), "new-sha")
        build.assert_not_called()


if __name__ == "__main__":
    unittest.main()
