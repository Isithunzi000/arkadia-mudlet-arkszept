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

    def test_native_prepare_profiles_disables_mudlet_auto_download(self):
        import configparser
        import tempfile
        from tests.native.run_native import NativeRun

        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary) / "home"
            settings = home / ".config" / "mudlet" / "Mudlet.ini"
            settings.parent.mkdir(parents=True)
            settings.write_text("[General]\ninterfaceLanguage=en_GB\n", "ascii")
            runner = object.__new__(NativeRun)
            runner.home = home
            runner.control = Path(temporary) / "control"
            runner.profiles = ("F9A-Alice",)
            runner.package_name = "arkadia_mudlet_arkszept.xml"

            runner.prepare_profiles(36349)
            runner.prepare_profiles(36349)

            parser = configparser.ConfigParser()
            with settings.open("r", encoding="utf-8") as source:
                parser.read_file(source)
            self.assertFalse(parser["DBLSQD"].getboolean("autoDownload"))
            self.assertEqual(parser["General"]["interfaceLanguage"], "en_GB")
            self.assertEqual(parser.sections().count("DBLSQD"), 1)
            self.assertIn("interfaceLanguage", settings.read_text("utf-8"))

    def test_native_workflow_separates_production_and_test_helpers(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("-DARKSZEPT_TEST_HOOKS=OFF", workflow)
        self.assertIn("-DARKSZEPT_TEST_HOOKS=ON", workflow)
        self.assertIn('ARKSZEPT_RELEASE_BIN="$PWD/helper/ha0/build-ci/arkszept-audio"', workflow)
        self.assertIn('--output "$RUNNER_TEMP/arkszept-helper-on"', workflow)
        self.assertEqual(workflow.count('--helpers-dir "$RUNNER_TEMP/arkszept-helper-on"'), 2)
        self.assertIn("--ui-ptt", workflow)
        self.assertIn("--record-fault permission", workflow)
        self.assertIn("/tmp/arkszept-f9a-native-ptt", workflow)
        self.assertIn("/tmp/arkszept-f9a-native-record-fault", workflow)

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

    def test_ui_ptt_uses_separate_native_keydown_and_keyup(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for marker in (
            "--ui-ptt", "run_ui_ptt", '"keydown", "F5"', '"keyup", "F5"',
            "native-ui-ptt-result.json",
        ):
            self.assertIn(marker, orchestrator)

    def test_ui_ptt_stops_keydown_repeats_after_native_recording(self):
        from tempfile import TemporaryDirectory
        from unittest.mock import Mock
        from tests.native.run_native import NativeRun

        with TemporaryDirectory() as directory:
            runner = object.__new__(NativeRun)
            runner.control = Path(directory)
            runner.issue = Mock(return_value="ptt-001")
            runner.xdotool = Mock()
            runner.processes = {}

            def observe_after_third_press(*args):
                if runner.xdotool.call_count == 3:
                    (runner.control / "Alice.done").write_text(
                        "ptt-001 OK wait\n", encoding="utf-8")

            runner.xdotool.side_effect = observe_after_third_press
            with unittest.mock.patch("tests.native.run_native.time.sleep", return_value=None):
                command_id, presses = runner.hold_ui_ptt_until_recording()

            self.assertEqual(command_id, "ptt-001")
            self.assertEqual(presses, 3)
            self.assertEqual(runner.xdotool.call_args_list,
                             [unittest.mock.call("keydown", "F5")] * 3)
            runner.issue.assert_called_once_with("Alice", "expect_vos_recording F5")

    def test_ui_ptt_covers_native_record_permission_failure(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        for marker in (
            '"--record-fault"', '"PERMISSION"', 'expect_vos_record_fault',
            'native-ui-record-fault-result.json', '"recordProcessesExited": True',
        ):
            self.assertIn(marker, orchestrator)
        self.assertIn('ui.status.text:find(argument, 1, true)', runner)

    def test_ui_ptt_covers_real_focus_and_recorder_cleanup(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for marker in (
            'self.activate_window(bob_main)', '"focus-lost"',
            'ptt-05-focus-preview.png', 'wait_record_processes_exit',
            '"focus-preview-cancelled"',
        ):
            self.assertIn(marker, orchestrator)

    def test_native_focus_distinguishes_application_event_from_ptt_watchdog(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        host = (ROOT / "src" / "arkszept" / "host.lua").read_text(encoding="utf-8")
        for marker in (
            'self.activate_window(bob_main)', '"uiFinishReasons"',
            'finish_reasons != ["keyup", "blur"]',
        ):
            self.assertIn(marker, orchestrator)
        for marker in (
            'OBS_VOS_FINISH', 'OBS_APPLICATION_FOCUS',
            'return originalFinish(self, reason, done)',
            'registerAnonymousEventHandler("sysApplicationFocusChangeEvent", function(_, focused)',
        ):
            self.assertIn(marker, runner)
        self.assertIn(
            'registerAnonymousEventHandler("sysApplicationFocusChangeEvent", onFocusChange)',
            host,
        )

    def test_native_ptt_uses_audible_deterministic_capture(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn('{"ARKSZEPT_TEST_CAPTURE": "tone"}', orchestrator)
        self.assertNotIn('{"ARKSZEPT_TEST_CAPTURE": "silence"}', orchestrator)

    def test_native_ptt_timeout_reports_observed_vos_state(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        for marker in (
            "local function waitFor(id, predicate, timeout, detail)",
            'log("STAN_VOS " .. detail())',
            '"recording=" .. tostring(vs.vosRecording)',
            '" io=" .. tostring(M.vosIo and M.vosIo.state)',
        ):
            self.assertIn(marker, runner)

    def test_ptt_settings_targets_measured_native_controls(self):
        from unittest.mock import Mock, call
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        runner.window_geometry = Mock(return_value={"WIDTH": 450})
        runner.activate_window = Mock()
        runner.click = Mock()
        runner.command = Mock(return_value="ok")
        runner.xdotool = Mock()
        runner.screenshot = Mock()

        runner.configure_ui_ptt("alice-window")

        self.assertEqual(runner.click.call_args_list, [
            call("alice-window", 398, 41),
            call("alice-window", 56, 222),
            call("alice-window", 225, 256),
            call("alice-window", 16, 92),
        ])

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

    def test_native_close_accepts_only_own_sigterm_after_acknowledged_close(self):
        import signal
        from unittest.mock import Mock, patch
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        runner.roles = ["Alice"]
        runner.command = Mock(return_value="initial-018 OK close")
        process = Mock()
        process.pid = 4242
        process.wait.side_effect = [subprocess.TimeoutExpired("mudlet", 90), None]
        process.returncode = -signal.SIGTERM
        runner.processes = {"Alice": process}

        with patch("tests.native.run_native.os.killpg") as killpg:
            runner.close()

        killpg.assert_called_once_with(4242, signal.SIGTERM)
        self.assertEqual(runner.processes, {})
        runner.command.assert_called_once_with("Alice", "close", 30)

        unexpected = Mock()
        unexpected.wait.return_value = None
        unexpected.returncode = -signal.SIGTERM
        runner.processes = {"Alice": unexpected}
        runner.command.reset_mock()
        with patch("tests.native.run_native.os.killpg") as unexpected_kill:
            with self.assertRaisesRegex(RuntimeError, "Mudlet Alice close RC=-15"):
                runner.close()
        unexpected_kill.assert_not_called()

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
