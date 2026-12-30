"""ai_quota.py 的测试：python test_ai_quota.py
全用假数据，不联网，不碰 ai_quota_last.json，约 10 秒。"""
import contextlib
import datetime as dt
import io
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import ai_quota as q

NOW = dt.datetime(2026, 12, 25, 14, 0)


def ts(*a):
    return int(dt.datetime(*a).timestamp())


class Parse(unittest.TestCase):
    def test_when(self):
        for text, want in [("resets Dec 30, 3pm", ts(2026, 12, 30, 15)), ("Dec 26, 5:10am", ts(2026, 12, 26, 5, 10)),
                           ("Dec 26 at 5:10am", ts(2026, 12, 26, 5, 10)), ("5:10pm", ts(2026, 12, 25, 17, 10)),
                           ("5:10am", ts(2026, 12, 26, 5, 10)), ("12am", ts(2026, 12, 26, 0)),
                           ("12:30pm", ts(2026, 12, 26, 12, 30)), ("Jan 1, 9am", ts(2027, 1, 1, 9)),
                           ("Jan 6, 2027, 3pm", ts(2027, 1, 6, 15)), ("Jan 6, 2027 at 3:05pm", ts(2027, 1, 6, 15, 5)), ("soon", None)]:
            self.assertEqual(q.when(text, NOW), want, text)

    def test_claude(self):
        r, = q.parse_claude({"result": "Current session: 35% used · resets 5:10pm (Europe/Amsterdam)\n"
                             "Current week (all models): 25.5% used · resets Dec 30, 3pm\n"
                             "Current week (Fable): 4% used"}, NOW)
        self.assertEqual(r["h5"], {"used": 35.0, "reset": ts(2026, 12, 25, 17, 10)})
        self.assertEqual(r["week"], {"used": 25.5, "reset": ts(2026, 12, 30, 15)})
        self.assertIn("Fable", r["note"])
        with self.assertRaises(RuntimeError):
            q.parse_claude({"result": "something else"})

    def test_claude_stops_when_it_costs(self):
        with mock.patch.object(q, "exe", return_value="x"), mock.patch.object(q, "run", return_value={"num_turns": 1}):
            self.assertRaises(q.Stop, q.claude)

    def test_codex_by_window_length(self):
        r, = q.parse_codex({"rateLimits": {"primary": {"usedPercent": 2, "windowDurationMins": 10080, "resetsAt": 9},
                                           "secondary": {"usedPercent": 7, "windowDurationMins": 300}}})
        self.assertEqual((r["week"]["used"], r["h5"]["used"], r["week"]["reset"]), (2, 7, 9))

    def test_agy(self):
        d = {"response": "Gemini Models\t5h\t31.1%\tx", "command": {"data": {"groups": [
            {"name": "Gemini Models", "buckets": [{"name": "5h", "window": "5h", "reset_time": "2026-12-25T10:00:00Z"},
                                                  {"name": "wk", "window": "weekly", "remaining_fraction": 1}]}]}}}
        r, = q.parse_agy(d)
        self.assertEqual((r["name"], r["h5"]["used"], r["week"]["used"], r["week"]["reset"]), ("Gemini", 68.9, 0, None))
        self.assertEqual(r["h5"]["reset"], 1798192800)


SLEEP = "ping -n 12 127.0.0.1 >nul\n" if os.name == "nt" else "sleep 12\necho end\n"


class Hang(unittest.TestCase):
    """命令卡住时要按时结束，窗口才不会一直停在“正在读取”"""

    def shim(self, body):
        """假命令：外壳里再起一个程序，和 claude、codex 的装法一样"""
        nt = os.name == "nt"
        f = tempfile.NamedTemporaryFile("w", suffix=".cmd" if nt else ".sh", delete=False)
        f.write(("@echo off\n" if nt else "#!/bin/sh\n") + body)
        f.close()
        os.chmod(f.name, 0o700)
        self.addCleanup(os.remove, f.name)
        return f.name

    def test_run_timeout(self):
        t = time.time()
        with self.assertRaises(subprocess.TimeoutExpired):
            q.run([self.shim(SLEEP)], 1)
        self.assertLess(time.time() - t, 6)

    def test_codex_silent(self):
        t = time.time()
        with mock.patch.object(q, "exe", return_value=self.shim(SLEEP)), \
                mock.patch.object(q, "CODEX_WAIT", 1, create=True):
            self.assertRaises((RuntimeError, OSError), q.codex)
        self.assertLess(time.time() - t, 8)

    def test_run_error_text(self):
        with self.assertRaisesRegex(RuntimeError, "not logged in"):
            q.run([self.shim("echo not logged in 1>&2\n")], 10)


class FeedTest(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.state = os.path.join(d.name, "s.json")
        for p in (mock.patch.object(q, "STATE", self.state), mock.patch.object(sys, "argv", ["x"])):
            p.start()
            self.addCleanup(p.stop)

    def query(self, fn):
        with mock.patch.dict(q.SOURCES, claude=fn), contextlib.redirect_stdout(io.StringIO()) as out:
            f = q.Feed()
            f.query("claude")
        return f, [json.loads(x) for x in out.getvalue().splitlines()]

    def test_bad_state_file(self):
        for bad in ("", "[]", "null", '{"claude": null}', '{"claude": {"rows": null, "at": 1}}', '{"claude": 3}'):
            with open(self.state, "w") as f:
                f.write(bad)
            self.assertEqual(q.Feed().data["codex"]["rows"], [], bad)

    def test_ok_then_error_keeps_old(self):
        _, out = self.query(lambda: [{"name": "Claude"}])
        self.assertEqual([o["claude"]["busy"] for o in out], [True, False])
        self.assertEqual(os.listdir(os.path.dirname(self.state)), ["s.json"])   # 没有留下临时文件

        def boom():
            raise subprocess.TimeoutExpired("x", 1)
        f, _ = self.query(boom)
        self.assertEqual(f.data["claude"]["rows"], [{"name": "Claude"}])
        self.assertEqual(f.data["claude"]["err"], "超时")

    def test_stop(self):
        def boom():
            raise q.Stop("花额度")
        f, _ = self.query(boom)
        self.assertEqual(f.stopped, {"claude"})


class Pipe(unittest.TestCase):
    def test_chinese_through_pipe(self):
        """输出接到管道、系统编码是 cp1252 时不能报错"""
        env = {k: v for k, v in os.environ.items() if k not in ("PYTHONIOENCODING", "PYTHONUTF8")}
        code = ("import sys; sys.dont_write_bytecode = True; sys.path.insert(0, sys.argv.pop()); import ai_quota as q\n"
                "def f(): raise RuntimeError('找不到命令')\n"
                "q.SOURCES = {'claude': f}; q.STATE = 'none'; q.main()")
        r = subprocess.run([sys.executable, "-c", code, HERE], capture_output=True, env=env)
        self.assertEqual(r.stdout.decode("utf-8").strip(), "claude 失败： 找不到命令", r.stderr.decode("utf-8", "replace"))


if __name__ == "__main__":
    unittest.main()
