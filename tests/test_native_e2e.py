"""Kontrakt natywnego E2E okna webview; wykonanie wymaga prawdziwego Mudleta 5.1.1."""
import configparser
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "tests" / "native"


class NativeE2EContractTest(unittest.TestCase):
    def test_native_files_exist_and_geyser_modes_removed(self):
        for name in ("run_native.py", "runner.lua", "fake_arkadia.py"):
            self.assertTrue((NATIVE / name).is_file(), f"brak tests/native/{name}")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for obsolete in ("--ui-smoke", "--ui-conversation", "--ui-ptt", "--record-fault"):
            self.assertNotIn(obsolete, orchestrator)

    def test_runner_installs_mpackage_and_checks_console_and_alias(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        for marker in (
            "installPackage(packagePath)", "sysInstallPackage", "sysLoadEvent",
            "sysConnectionEvent", "gmcp", "local function pollReady()",
            "tempTimer(0.1, pollReady)", "pollReady()\n    tick()",
            "expandAlias(argument)", "getLines", "deleteLine",
            "elseif action == \"close\" then", 'action == "wait_deleted"',
            'action == "expect_console_lacks"', 'action == "alias"',
        ):
            self.assertIn(marker, runner)
        close = runner[runner.index('elseif action == "close" then'):]
        self.assertLess(close.index("_G.__cov_flush()"), close.index("closeMudlet()"))
        self.assertNotIn("wiring", runner)
        self.assertNotIn("ios_preview", runner)

    def test_native_workflow_uses_pinned_mudlet_and_local_gate(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("Mudlet-5.1.1-linux-x64.AppImage.tar", workflow)
        self.assertIn("SHA256SUMS.txt", workflow)
        self.assertIn("sha256sum -c", workflow)
        self.assertIn("xvfb-run", workflow)
        self.assertIn("libopengl0", workflow)
        self.assertIn("libegl1", workflow)
        self.assertIn("libgl1", workflow)
        self.assertIn("libwebkit2gtk-4.1", workflow)
        self.assertIn("xdotool", workflow)
        self.assertIn("tests/test_native_e2e.py", workflow)
        self.assertIn("ARKSZEPT_MUDLET_BINARY", workflow)
        self.assertIn("scripts/build_xml.py", workflow)
        self.assertIn("scripts/validate_xml.py", workflow)
        self.assertIn("rm -rf helper-artifacts/linux-x86_64", workflow)
        self.assertIn("helper/ha0/fetch_deps.py", workflow)
        self.assertIn("cmake --build", workflow)
        self.assertIn("scripts/bundle_helper.py", workflow)
        self.assertIn("helper-artifacts/linux-x86_64", workflow)
        self.assertIn('arkszept-audio" probe', workflow)
        # .mpackage budowane PO spakowaniu swiezego helpera, zawiera lib/libarkszept_webview.so.
        self.assertIn("scripts/build_mpackage.py", workflow)
        self.assertLess(workflow.index("python3 scripts/bundle_helper.py"),
                        workflow.index("python3 scripts/build_mpackage.py"))
        self.assertIn("-DARKSZEPT_TEST_HOOKS=OFF", workflow)
        self.assertNotIn("-DARKSZEPT_TEST_HOOKS=ON", workflow)
        for obsolete in ("--ui-smoke", "--ui-conversation", "--ui-ptt", "--record-fault"):
            self.assertNotIn(obsolete, workflow)

    def test_native_workflow_triggers_also_on_gui_sources(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        self.assertIn('- "gui/**"', workflow)

    def test_restart_marker_has_one_shared_path(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn('self.control / "expect-restart"', orchestrator)
        self.assertIn('root .. "/expect-restart"', runner)
        self.assertNotIn('control .. "/expect-restart"', runner)

    def test_orchestrator_covers_window_ptt_crypto_and_restart(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for marker in (
            '"/window/eval"', "def run_window_lifecycle", "def run_ptt_chain",
            "def run_pair_and_crypto", "def run_restart_persistence",
            "send_wm_delete_message", "WM_DELETE_WINDOW", '"keydown", "F5"', '"keyup", "F5"',
            "setVoiceBind", "setVoicePtt", "123ABD", "K9SecretPlainAlpha",
            "K9PostRestartBeta", "ARKSZEPT_WINDOW_EVAL",
        ):
            self.assertIn(marker, orchestrator)

    def test_native_prepare_profiles_disables_mudlet_auto_download(self):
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
            runner.package_name = "arkadia_mudlet_arkszept.mpackage"

            runner.prepare_profiles(36349)
            runner.prepare_profiles(36349)

            parser = configparser.ConfigParser()
            with settings.open("r", encoding="utf-8") as source:
                parser.read_file(source)
            self.assertFalse(parser["DBLSQD"].getboolean("autoDownload"))
            self.assertEqual(parser["General"]["interfaceLanguage"], "en_GB")
            self.assertEqual(parser.sections().count("DBLSQD"), 1)
            self.assertIn("interfaceLanguage", settings.read_text("utf-8"))

    def test_start_mudlet_exports_window_eval_and_shares_display(self):
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        with tempfile.TemporaryDirectory() as temporary:
            work = Path(temporary)
            control = work / "control"
            control.mkdir()
            for role in ("Alice", "Bob"):
                (control / f"{role}.ready").write_text("ready\n")
            runner.mudlet = Path("/fake/mudlet")
            runner.home = work / "home"
            runner.control = control
            runner.work = work
            runner.profiles = ("F9A-Alice", "F9A-Bob")
            runner.phase = "initial"
            runner.direct_display = True
            runner.processes = {}
            proc = Mock()
            proc.poll.return_value = None
            with patch("tests.native.run_native.subprocess.Popen", return_value=proc) as popen:
                runner.start_mudlet()
            self.assertEqual(popen.call_count, 2)
            for call_obj in popen.call_args_list:
                args = call_obj.args[0]
                self.assertEqual(args[0], "/fake/mudlet")
                self.assertNotIn("xvfb-run", args)
                env = call_obj.kwargs["env"]
                self.assertEqual(env["ARKSZEPT_WINDOW_EVAL"], "1")
                self.assertEqual(env["HOME"], str(work / "home"))

    def test_find_helper_pid_matches_token_argument_exactly(self):
        from tests.native.run_native import NativeRun

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for pid, argv in (
                (111, ["arkszept-audio", "gui", "serve", "--token", "tok-abc"]),
                (222, ["arkszept-audio", "gui", "window", "--token", "tok-abc"]),
                (333, ["arkszept-audio", "gui", "serve", "--token", "tok-abc-extra"]),
            ):
                d = root / str(pid)
                d.mkdir()
                (d / "cmdline").write_bytes(b"\0".join(a.encode() for a in argv) + b"\0")
            runner = object.__new__(NativeRun)
            self.assertEqual(runner.find_helper_pid("tok-abc", root), 111)
            self.assertIsNone(runner.find_helper_pid("missing", root))

    def test_decode_eval_handles_json_and_plain_strings(self):
        from tests.native.run_native import NativeRun
        self.assertEqual(NativeRun._decode_eval('{"a":1}'), {"a": 1})
        self.assertEqual(NativeRun._decode_eval('"LiveBoria"'), "LiveBoria")
        self.assertEqual(NativeRun._decode_eval("LiveBoria"), "LiveBoria")
        self.assertEqual(NativeRun._decode_eval("true"), True)
        self.assertIsNone(NativeRun._decode_eval(None))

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

    def test_eval_sync_raises_on_js_error_without_retrying(self):
        from tests.native.run_native import JsEvalError, NativeRun
        runner = object.__new__(NativeRun)
        runner.eval_seq = 0
        calls = []
        def fake_http(role, method, path, body=None, timeout=15):
            calls.append((method, body))
            if len(calls) == 1:
                return {"ok": True, "status": "submitted"}
            return {"ok": True, "status": "done", "result": '{"__error":"SyntaxError: Unexpected token"}'}
        runner.http_json = fake_http
        with self.assertRaises(JsEvalError):
            runner.eval_sync("Alice", "bad js", timeout=5)
        self.assertEqual(len(calls), 2, "blad JS zglaszany od razu bez petli retry")

    @unittest.skipUnless(os.environ.get("ARKSZEPT_MUDLET_BINARY"),
                         "wymaga sciezki do prawdziwego Mudleta 5.1.1")
    def test_native_mudlet_5_1_1(self):
        env = os.environ.copy()
        env["ARKSZEPT_NATIVE_E2E"] = "1"
        env["ARKSZEPT_WINDOW_EVAL"] = "1"
        result = subprocess.run(
            [sys.executable, str(NATIVE / "run_native.py"),
             "--mudlet", os.environ["ARKSZEPT_MUDLET_BINARY"],
             "--work-dir", "/tmp/arkszept-f9a-native-webview"],
            cwd=ROOT, env=env, timeout=1200,
        )
        self.assertEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
