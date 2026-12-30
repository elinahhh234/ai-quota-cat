"""AI 额度读数，给同目录的 ai_quota.ps1 用。

python ai_quota.py          查一次三家并打印
python ai_quota.py --feed [不查的名字...]
                            每次更新输出一行 JSON；stdin 收到 refresh 就都查一次，hide/show 名字 = 停查/恢复，关闭即退出

只调用三家自带的命令，不读登录凭据，也不耗额度：
  Claude       claude -p "/usage"
  Codex        codex app-server 的 account/rateLimits/read
  Antigravity  agy usage --json   只在用户点刷新时查，不自动轮询（论坛有回复说自动轮询有账号风险）
"""
import datetime as dt
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

EVERY = 300   # Claude、Codex 自动刷新间隔，秒；连续失败会逐次加倍，最长 40 分钟
CODEX_WAIT = 30   # Codex 最多等多少秒
LEAST = 60    # 点刷新时，这么多秒内查过的不再查
STATE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ai_quota_last.json")
NOWIN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def exe(name):
    p = shutil.which(name)
    if not p:
        raise RuntimeError("找不到 %s 命令" % name)
    return p


def kill_tree(p):
    """claude、codex 是 .cmd 外壳，只结束外壳的话，里面真正的程序还占着输出管道，会一直等下去"""
    if os.name == "nt":
        subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], stdin=subprocess.DEVNULL,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=NOWIN)
    else:   # Linux、macOS：启动时各自单独成组（start_new_session），整组一起结束
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    if p.poll() is None:
        p.kill()


def run(cmd, timeout):
    # 在临时目录里跑，免得读到某个项目的设置
    p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         encoding="utf-8", errors="replace", creationflags=NOWIN, cwd=tempfile.gettempdir(),
                         start_new_session=os.name != "nt")
    try:
        out, err = p.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        kill_tree(p)
        raise
    try:
        return json.loads(out)
    except ValueError:
        raise RuntimeError((err or out or "没有输出").strip()[-200:])


def when(text, now=None):
    """'Dec 25, 5:10am' / 'Jan 6, 2027, 3pm' / '5:10am' -> 时间戳（本机时区）"""
    now = now or dt.datetime.now()
    m = re.search(r"(?:([A-Z][a-z]{2}) (\d+)(?:, (\d{4}))?,? (?:at )?)?(\d+)(?::(\d+))?\s*([ap])m", text)
    if not m:
        return None
    mon, day, year, h, mi, ap = m.groups()
    t = now.replace(hour=int(h) % 12 + (12 if ap == "p" else 0), minute=int(mi or 0), second=0, microsecond=0)
    if mon:
        months = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
        mo = months.index(mon) + 1
        # 没写年份：月份比现在早很多说明跨年了
        t = dt.datetime(int(year or now.year + (mo < now.month - 6)), mo, int(day), t.hour, t.minute)
    elif t < now:
        t += dt.timedelta(days=1)
    return int(t.timestamp())


def parse_claude(d, now=None):
    row = {"name": "Claude", "h5": None, "week": None, "note": ""}
    for line in d["result"].splitlines():
        m = re.match(r"Current (session|week)(?: \((.+?)\))?: (\d+(?:\.\d+)?)% used(.*)", line)
        if not m:
            continue
        kind, which, used, rest = m.groups()
        i = rest.find("resets ")
        w = {"used": float(used), "reset": when(rest[i:], now) if i >= 0 else None}
        if kind == "session":
            row["h5"] = w
        elif which in (None, "all models"):
            row["week"] = w
        else:
            row["note"] += "%s 单独的周额度：已用 %s%%\n" % (which, used)
    if not (row["h5"] or row["week"]):
        raise RuntimeError("看不懂 /usage 的输出，可能是格式变了")
    return [row]


class Stop(RuntimeError):
    """继续查会花额度，停掉自动刷新"""


def claude():
    d = run([exe("claude"), "-p", "/usage", "--output-format", "json", "--no-session-persistence",
             "--strict-mcp-config"], 60)
    if d.get("num_turns"):   # /usage 没被当成命令，而是发给了模型
        raise Stop("/usage 被当成普通提问了，已停止自动刷新，免得耗额度")
    return parse_claude(d)


def codex():
    p = subprocess.Popen([exe("codex"), "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True, encoding="utf-8", creationflags=NOWIN,
                         cwd=tempfile.gettempdir(), start_new_session=os.name != "nt")
    late = threading.Timer(CODEX_WAIT, kill_tree, (p,))   # 不回应就结束它，下面的读取随即停止
    late.start()

    def send(o):
        p.stdin.write(json.dumps(o) + "\n")
        p.stdin.flush()
    try:
        send({"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "quota-widget", "version": "1.0"}}})
        for line in p.stdout:
            d = json.loads(line)
            if d.get("id") and d.get("error"):
                raise RuntimeError(d["error"].get("message", "出错"))
            if d.get("id") == 1:
                send({"method": "initialized"})
                send({"id": 2, "method": "account/rateLimits/read"})
            elif d.get("id") == 2:
                return parse_codex(d["result"])
        raise RuntimeError("codex 没有回应")
    finally:
        late.cancel()
        try:
            p.stdin.close()
        except OSError:
            pass
        try:
            p.wait(5)
        except subprocess.TimeoutExpired:
            kill_tree(p)
        p.stdout.close()


def parse_codex(r):
    row = {"name": "Codex", "h5": None, "week": None, "note": ""}
    for k in "primary", "secondary":   # 按窗口长度认，不按位置认
        w = r["rateLimits"].get(k)
        if w:
            row["week" if (w.get("windowDurationMins") or 0) > 1440 else "h5"] = {
                "used": float(w["usedPercent"]), "reset": w.get("resetsAt")}
    return [row]


def antigravity():
    return parse_agy(run([exe("agy"), "usage", "--json"], 60))


def parse_agy(d):
    left = {}   # 文字版：组、名称、剩余百分比、重置时间；结构化数据缺字段时用
    for line in d.get("response", "").splitlines():
        c = line.split("\t")
        if len(c) > 2 and c[2].endswith("%"):
            left[c[0], c[1]] = float(c[2][:-1]) / 100
    rows = []
    for g in d["command"]["data"]["groups"]:
        row = {"name": "Gemini" if "Gemini" in g["name"] else "Claude/GPT", "h5": None, "week": None, "note": ""}
        for b in g["buckets"]:
            f = b.get("remaining_fraction", left.get((g["name"], b["name"])))
            if f is None:
                continue
            t = b.get("reset_time")
            row["week" if b["window"] == "weekly" else "h5"] = {
                "used": round(100 * (1 - f), 1),
                "reset": int(dt.datetime.fromisoformat(t.replace("Z", "+00:00")).timestamp()) if t else None}
        rows.append(row)
    return rows


SOURCES = {"claude": claude, "codex": codex, "antigravity": antigravity}


class Feed:
    def __init__(self):
        self.lock = threading.Lock()
        self.stopped = set()
        self.hidden = {k for k in SOURCES if k in sys.argv}
        self.data = {k: {"rows": [], "at": 0, "err": "", "busy": False} for k in SOURCES}
        try:
            with open(STATE, encoding="utf-8") as f:
                old = json.load(f)
            for k in SOURCES:
                self.data[k].update(rows=list(old[k]["rows"]), at=float(old[k]["at"]))
        except (OSError, ValueError, KeyError, TypeError):   # 没有或坏了就当没有旧读数
            pass

    def emit(self):
        print(json.dumps(self.data), flush=True)

    def query(self, k):
        with self.lock:
            if self.data[k]["busy"]:
                return
            self.data[k]["busy"] = True
            self.emit()
        new = {"busy": False, "err": ""}
        try:
            new.update(rows=SOURCES[k](), at=int(time.time()))
        except Exception as e:   # 任何一家出错都只影响它自己；旧读数留着
            new["err"] = "超时" if isinstance(e, subprocess.TimeoutExpired) else str(e) or type(e).__name__
            if isinstance(e, Stop):
                self.stopped.add(k)
        with self.lock:
            self.data[k].update(new)
            try:
                with open(STATE + ".tmp", "w", encoding="utf-8") as f:   # 先写临时文件，中途关机也不会写坏
                    json.dump(self.data, f, ensure_ascii=False, indent=1)
                os.replace(STATE + ".tmp", STATE)
            except OSError:
                pass
            self.emit()

    def start(self, names):
        for k in names:
            if k not in self.stopped | self.hidden:
                threading.Thread(target=self.query, args=(k,), daemon=True).start()

    def auto(self, k):
        fails = 0
        while k not in self.stopped:
            if k not in self.hidden:
                self.query(k)
                fails = fails + 1 if self.data[k]["err"] else 0
            time.sleep(EVERY * 2 ** min(fails, 3))


def main():
    sys.stdout.reconfigure(encoding="utf-8")   # 输出接到管道或文件时，默认编码写不了中文
    f = Feed()
    if "--feed" in sys.argv:
        with f.lock:
            f.emit()
        for k in "claude", "codex":
            threading.Thread(target=f.auto, args=(k,), daemon=True).start()
        for line in sys.stdin:
            cmd, _, k = line.strip().partition(" ")
            if cmd == "refresh":
                f.start([k for k in SOURCES if time.time() - f.data[k]["at"] > LEAST])
            elif cmd == "hide":
                f.hidden.add(k)
            elif cmd == "show":
                f.hidden.discard(k)
                if k != "antigravity" and time.time() - f.data[k]["at"] > LEAST:   # Antigravity 仍然只在点刷新时查
                    f.start([k])
        return
    for k, fn in SOURCES.items():
        try:
            for r in fn():
                print(k, json.dumps(r, ensure_ascii=False))
        except Exception as e:
            print(k, "失败：", e)


if __name__ == "__main__":
    main()
