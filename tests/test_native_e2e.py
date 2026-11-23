"""Kontrakt natywnego E2E F9A; wykonanie wymaga prawdziwego Mudleta 5.1.x."""
import os
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "tests" / "native"


class NativeE2EContractTest(unittest.TestCase):
    def test_runner_covers_two_profiles_media_restart_and_fallback(self):
        for name in ("run_native.py", "runner.lua", "fake_arkadia.py"):
            self.assertTrue((NATIVE / name).is_file(), f"brak tests/native/{name}")
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        for marker in (
            "sysInstallPackage", "sysLoadEvent", "gmcp.Char.Name",
            "phase_pair", "phase_media", "phase_restart", "phase_fallback",
            "saveProfile", "contact_after_restart", "session_after_restart",
            "history_after_restart", "settings_after_restart",
            "image.decode", "audio.decode", "audio.encode",
        ):
            self.assertIn(marker, runner)

    def test_native_workflow_uses_pinned_mudlet_and_local_gate(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("Mudlet-5.1.1-linux-x64.AppImage.tar", workflow)
        self.assertIn("SHA256SUMS.txt", workflow)
        self.assertIn("sha256sum -c", workflow)
        self.assertIn("xvfb-run", workflow)
        self.assertIn("libopengl0", workflow)
        self.assertIn("libegl1", workflow)
        self.assertIn("libgl1", workflow)
        self.assertIn("tests/test_native_e2e.py", workflow)
        self.assertIn("ARKSZEPT_MUDLET_BINARY", workflow)
        self.assertIn("scripts/build_xml.py", workflow)
        self.assertIn("scripts/validate_xml.py", workflow)
        # CI buduje helper ze zrodel w czystym katalogu, nie uzywa artefaktow checkout.
        self.assertIn("rm -rf helper-artifacts/linux-x86_64", workflow)
        self.assertIn("helper/ha0/fetch_deps.py", workflow)
        self.assertIn("cmake --build", workflow)
        self.assertIn("scripts/bundle_helper.py", workflow)
        self.assertIn("helper-artifacts/linux-x86_64", workflow)
        self.assertIn("arkszept-audio\" probe", workflow)

    def test_restart_marker_has_one_shared_path(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn('self.control / "expect-restart"', orchestrator)
        self.assertIn('root .. "/expect-restart"', runner)
        self.assertNotIn('control .. "/expect-restart"', runner)

    def test_native_ready_waits_for_persisted_package_and_gmcp(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        self.assertIn("local function pollReady()", runner)
        self.assertIn("tempTimer(0.1, pollReady)", runner)
        self.assertIn("pollReady()\n    tick()", runner)

    def test_native_covers_sequential_voice_queue_and_wipe(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn("expect_queue", runner)
        self.assertIn("queueObserved", runner)
        self.assertIn("receiver:enqueue", runner)
        self.assertIn("phase_wipe", runner)
        self.assertIn("expect_wipe", runner)
        self.assertNotIn("queue.wav", orchestrator)
        self.assertIn('"queue", "wipe"', orchestrator)

    def test_pair_prepares_both_contacts_before_offer(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        prepare = 'self.both("phase_pair_prepare")'
        pair = 'self.both("phase_pair")'
        self.assertIn(prepare, orchestrator)
        self.assertLess(orchestrator.index(prepare), orchestrator.index(pair))
        self.assertIn('action == "phase_pair_prepare"', runner)
        self.assertIn('local function pairPrepare()', runner)

    def test_ui_smoke_uses_real_input_and_product_state(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        for marker in (
            "--ui-smoke", "run_ui_smoke", "xdotool", "01-ready.png",
            "02-panel.png", "03-after-click.png", "native-ui-smoke-result.json",
        ):
            self.assertIn(marker, orchestrator)
        self.assertIn('action == "expect_panel"', runner)
        self.assertIn('action == "expect_add_form"', runner)
        self.assertIn('ui.viewState().inlineMode == "add"', runner)
        self.assertIn("scripts/build_mpackage.py", workflow)
        self.assertIn("--ui-smoke", workflow)

    def test_ui_fields_cancel_layers_and_negative_click(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for marker in (
            "expect_no_overlay", "expect_form_values", "expect_add_cancelled",
            "expect_contact_saved", "expect_settings", "expect_help",
            "expect_contact_list",
        ):
            self.assertIn(f'action == "{marker}"', runner)
        for marker in (
            "03-negative-click.png", "04-fields-entered.png",
            "05-contact-added.png", "06-settings.png", "07-help.png",
            "08-returned.png", "keyboard:form-fields", "mouse:Anuluj",
            "mouse:Zapisz kontakt", "mouse:Ustawienia", "mouse:Pomoc",
        ):
            self.assertIn(marker, orchestrator)
        self.assertTrue((NATIVE / "mutate_ui_click.py").is_file())
        mutation = (NATIVE / "mutate_ui_click.py").read_text(encoding="utf-8")
        for marker in ("baseline-before", "mutant", "baseline-after", "finally",
                       "sha256", "returncode", "write_bytes"):
            self.assertIn(marker, mutation)

    def test_ui_conversation_reactions_and_native_scroll(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        host = (ROOT / "src" / "arkszept" / "host.lua").read_text(encoding="utf-8")
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        for marker in (
            "expect_ui_contact", "expect_pair_offer", "expect_ui_paired",
            "expect_contact_names", "expect_composer_text", "expect_ui_text", "expect_reaction_picker",
            "expect_ui_reaction", "capture_history_scroll",
            "expect_history_scroll_top", "expect_history_scroll_preserved",
            "expect_history_scroll_bottom", "expect_new_below",
            "expect_read_at_bottom",
        ):
            self.assertIn(f'action == "{marker}"', runner)
        for marker in (
            "function M.historyViewState", "getScroll", "getRowCount",
            "scrollTo", "enableScrollBar", "captureHistoryScroll", "getCmdLine",
        ):
            self.assertIn(marker, host)
        for marker in (
            "--ui-conversation", "run_ui_conversation", "getwindowpid",
            "windowactivate", "keyboard:composer", "mouse:Wyślij",
            "mouse:sparuj", "mouse:Akceptuj", "mouse:reaction-toggle",
            "mouse:reaction-pick", "wheel:up", "wheel:down",
            "conversation-01-paired.png", "conversation-02-message.png",
            "conversation-03-reaction.png", "conversation-04-scrolled.png",
            "conversation-05-preserved.png", "conversation-06-new-below.png",
            "conversation-07-bottom.png", "native-ui-conversation-result.json",
        ):
            self.assertIn(marker, orchestrator)
        start = orchestrator.index("    def run_ui_conversation(self) -> None:")
        end = orchestrator.index("\n    def run(self) -> None:", start)
        scenario = orchestrator[start:end]
        for forbidden in ("phase_pair", "phase_text", "phase_reaction",
                          "pairPrepare", "sendText", "sendReaction"):
            self.assertNotIn(forbidden, scenario)
        self.assertIn("--ui-conversation", workflow)
        mutation = (NATIVE / "mutate_ui_click.py").read_text(encoding="utf-8")
        for marker in ("CONVERSATION_ORIGINAL", "CONVERSATION_MUTATED",
                       "--ui-conversation", "expect_ui_reaction out native-ui-001",
                       "restoredByteForByte"):
            self.assertIn(marker, mutation)

    def test_pair_offer_targets_native_button_center(self):
        from unittest.mock import Mock
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        runner.window_geometry = Mock(return_value={"WIDTH": 450})
        runner.activate_window = Mock()
        runner.click = Mock()
        runner.command = Mock(return_value="ok")

        runner.send_ui_pair_offer("alice-window")

        # Zrzut CI: przycisk zajmuje y=53..70 wzgledem okna, srodek y=61.5.
        # Dawne y=72 trafialo pod kontrolke i nie moglo wyslac oferty.
        runner.click.assert_called_once_with("alice-window", 408, 62)

    def test_pair_offer_retries_one_missed_native_click(self):
        from unittest.mock import Mock
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        runner.window_geometry = Mock(return_value={"WIDTH": 450})
        runner.activate_window = Mock()
        runner.click = Mock()
        runner.command = Mock(side_effect=[TimeoutError("brak oferty"), "ok"])

        runner.send_ui_pair_offer("alice-window")

        self.assertEqual(runner.activate_window.call_count, 2)
        self.assertEqual(runner.click.call_count, 2)
        runner.click.assert_called_with("alice-window", 408, 62)
        self.assertEqual(runner.command.call_count, 2)
        runner.command.assert_called_with("Bob", "expect_pair_offer", 30)

        runner.activate_window.reset_mock()
        runner.click.reset_mock()
        runner.command = Mock(return_value="ok")
        runner.send_ui_pair_offer("alice-window")
        self.assertEqual(runner.activate_window.call_count, 1)
        self.assertEqual(runner.click.call_count, 1)
        self.assertEqual(runner.command.call_count, 1)

    @unittest.skipUnless(os.environ.get("ARKSZEPT_MUDLET_BINARY"),
                         "wymaga sciezki do prawdziwego Mudleta 5.1.x")
    def test_native_mudlet_5_1_1(self):
        env = os.environ.copy()
        env["ARKSZEPT_NATIVE_E2E"] = "1"
        result = subprocess.run(
            [sys.executable, str(NATIVE / "run_native.py"),
             "--mudlet", os.environ["ARKSZEPT_MUDLET_BINARY"]],
            cwd=ROOT, env=env, timeout=1200,
        )
        self.assertEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
