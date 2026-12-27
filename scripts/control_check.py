"""Tests screen control: several agents at once, over MCP, against copies of a small app that logs what it receives.

    python3 scripts/control_check.py turns       two windows and MCP sessions, no input permission needed
    python3 scripts/control_check.py run         also check clicks and drags with existing fixture consent
    python3 scripts/control_check.py self        the complete engine with real input inside the test app; needs no permission
    python3 scripts/control_check.py install     build, sign and install the test app (needed once, or after changing it)
"""
import argparse, contextlib, itertools, json, socket, tempfile, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import os, plistlib, shutil, signal, subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FIXTURE = os.path.expanduser("~/Applications/Creator Bridge Fixture.app")
FIXTURE_ID = "local.creator-bridge.fixture"


def built(product):
    """Builds one product for development and returns its path."""
    build = ["swift", "build", "--package-path", ROOT, "--scratch-path", f"{ROOT}/.build-control", "--product", product]
    subprocess.run(build, check=True, stdout=subprocess.DEVNULL)
    return Path(subprocess.run(build[:-2] + ["--show-bin-path"], check=True, capture_output=True, text=True).stdout.strip()) / product


def sign(path, *options):
    identities = subprocess.run(["security", "find-identity", "-v", "-p", "codesigning"], capture_output=True, text=True).stdout
    identity = next(line.split()[1] for line in identities.splitlines() if "Apple Development" in line)
    subprocess.run(["codesign", "--force", "--options", "runtime", "--timestamp=none", *options, "--sign", identity, path], check=True, capture_output=True)
    subprocess.run(["codesign", "--verify", "--strict", path], check=True)


def install(app=FIXTURE):
    """A fixed id, place and certificate, so the user's permission for the test app survives rebuilding it."""
    binary = built("ControlFixture")
    shutil.rmtree(app, ignore_errors=True)
    os.makedirs(f"{app}/Contents/MacOS")
    shutil.copy(binary, f"{app}/Contents/MacOS/")
    with open(f"{app}/Contents/Info.plist", "wb") as file:
        plistlib.dump({"CFBundleIdentifier": FIXTURE_ID, "CFBundleName": "Creator Bridge Fixture", "CFBundleExecutable": "ControlFixture",
                       "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0", "LSMinimumSystemVersion": "15.0", "NSHighResolutionCapable": True}, file)
    sign(app)
    print("installed", app)


HOST = Path.home() / "Applications/Kurbel.app/Contents/MacOS/Kurbel"
BINARY = Path(FIXTURE) / "Contents/MacOS/ControlFixture"


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def until(read, description, seconds=8):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = read()
        if value:
            return value
        time.sleep(.05)
    raise TimeoutError(description)


class Agent:
    def __init__(self, stack, path, name):
        self.sock = stack.enter_context(socket.socket(socket.AF_UNIX))
        self.sock.settimeout(20)
        self.sock.connect(str(path))
        self.reader = stack.enter_context(self.sock.makefile("rb"))
        self.ids = itertools.count(1)
        self.request("initialize", protocolVersion="2025-06-18", capabilities={},
                     clientInfo={"name": "fixture-" + name, "version": "1"})
        tools = {t["name"] for t in self.request("tools/list")["tools"]}
        require("screen_drag" in tools and "screen_control_start" not in tools, "Expected fixture server")

    def request(self, method, **params):
        number = next(self.ids)
        data = dict(jsonrpc="2.0", id=number, method=method, params=params)
        self.sock.sendall((json.dumps(data) + "\n").encode())
        while True:
            line = self.reader.readline()
            require(line, "Server disconnected")
            reply = json.loads(line)
            if reply.get("id") == number:
                require("result" in reply, str(reply.get("error")))
                return reply["result"]

    def call(self, name, reject=None, **args):
        result = self.request("tools/call", name=name, arguments=args)
        text = result["content"][0]["text"]
        if reject:
            require(result.get("isError") and reject in text, f"Expected {reject}, got {text}")
        else:
            require(not result.get("isError"), f"{name}: {text}")
        return text

    def disconnect(self):
        self.reader.close()
        self.sock.close()


def launch(stack, args, **options):
    child = subprocess.Popen(args, **options)
    def stop():
        if child.poll() is None:
            child.terminate()
            try: child.wait(3)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
    stack.callback(stop)
    return child


def events(log, kind):
    if not log.exists(): return []
    rows = [json.loads(line) for line in log.read_bytes().split(b"\n")[:-1]]
    return [row for row in rows if row["event"] == kind]


def run(folder, actions, server=HOST, staged=False, ask=False):
    with contextlib.ExitStack() as stack:
        path = folder / "test.sock"
        windows, logs = [], []
        for i, name in enumerate("AB"):
            log = folder / (name + ".jsonl")
            options = ["--name", name, "--log", log, "--origin", f"{40+580*i},90"]
            if staged:
                # Started as a child, macOS would take it for part of the terminal and refuse the user's permission for it.
                subprocess.run(["open", "-n", "-g", FIXTURE, "--args", *options], check=True)
            else:
                proc = launch(stack, [BINARY, *options])
            ready = until(lambda: events(log, "ready"), "Fixture startup")[0]
            wid = ready["window"]
            if staged: stack.callback(os.kill, ready["pid"], signal.SIGTERM)
            else: require(ready["pid"] == proc.pid, "Unexpected process")
            windows.append(wid)
            logs.append(log)
        if staged:
            # LaunchServices gives the signed app its own permission identity.
            app = Path(ROOT) / ".build-app/Kurbel.app"
            if ask:
                print("Submitting one fixture-only request. Only approve Creator Bridge Fixture.", flush=True)
                subprocess.run(["open", "-n", "-W", app, "--args", "--ask-for-test-app"], check=True, timeout=135)
            host = launch(stack, ["open", "-n", "-W", "-g", app, "--env", f"KURBEL_SOCKET={path}",
                                  "--args", "--serve-test-app", "--until-socket-removed"])
            def end_host():
                if path.is_socket():
                    path.unlink()
                    try: host.wait(timeout=4)
                    except subprocess.TimeoutExpired: pass
            stack.callback(end_host)
        else:
            host = launch(stack, [server, "--serve-test-app"], env=dict(os.environ, KURBEL_SOCKET=str(path)))
        until(lambda: path.is_socket() or host.poll() is not None, "Fixture server startup")
        require(host.poll() is None, "Fixture server exited")
        a, b = [Agent(stack, path, name) for name in "AB"]
        for wid, log in zip(windows, logs):
            pid = events(log, "ready")[0]["pid"]
            until(lambda: any(app["pid"] == pid and app["bundle_id"] == FIXTURE_ID and
                              any(w["window"] == wid for w in app["windows"])
                              for app in json.loads(a.call("screen_apps"))), "Fixture window missing")
        turn = dict(app=FIXTURE_ID, window=windows[0])
        a.call("turn_take", **turn)
        b.call("turn_take", reject="Not your turn", **turn)
        second = dict(app=FIXTURE_ID, window=windows[1])
        b.call("turn_take", **second)
        b.call("turn_take", app=FIXTURE_ID, reject="Not your turn")
        a.call("turn_extend", seconds=15, **turn)
        b.call("turn_release", **second)
        # Confirm the second client is actually queued before disconnecting the owner.
        with ThreadPoolExecutor(max_workers=1) as pool:
            queued = pool.submit(b.call, "turn_take", wait=6, **turn)
            until(lambda: any(t["waiting"] == 1 for t in json.loads(a.call("turn_list"))),
                  "No queued client", 4)
            a.disconnect()
            require(json.loads(queued.result())["holder"] == "you", "Wrong handoff")
        b.call("turn_release", **turn)
        print("PASS exclusive turns and disconnect recovery", flush=True)
        require(b.call("turn_list") == "No turns are taken.", "Stale turn")
        if not actions: return
        a = Agent(stack, path, "A2")
        exercise(a, b, windows, logs)


def exercise(a, b, windows, logs):
    def look(agent, wid):
        view = agent.call("screen_look", window=wid, image=False)
        if "No element list." in view:
            raise SystemExit("BLOCKED: no fixture element access. A submitted macOS request does not guarantee a visible prompt. No input sent to this window. " + view[:400])
        require("Add Marker" in view, view[:450])
        return next(row.split()[0] for row in view.splitlines() if '"Add Marker"' in row)

    marker = look(a, windows[0])
    look(b, windows[0])
    a.call("screen_click", window=windows[0], ref=marker)
    until(lambda: events(logs[0], "button"), "No marker press")
    b.call("screen_click", window=windows[0], at=[65, 60], reject="Another agent changed")
    print("PASS marker press and stale-coordinate rejection", flush=True)

    def move(agent, wid, log, name):
        look(agent, wid)
        height = next(w["size"][1] for app in json.loads(agent.call("screen_apps"))
                      for w in app["windows"] if w["window"] == wid)
        top = height - 470 + 10
        for index, track in enumerate((0, 2)):
            point = [65, top + 22 + 44 * track]
            look(agent, wid)
            answer = agent.call("screen_drag", window=wid, by=[100, 0], seconds=.45, **{"from":point})
            until(lambda: len(events(log, "clip moved")) > index, f"{name} missing drag: {answer}", 3)
            row = events(log, "clip moved")[index]
            require(row["clip"] == name + str(1 + 3 * track) and row["track"] == track
                    and abs(row["x"] - 110) <= 1 and row["moves"] > 0, str(row))
        require(len(events(log, "clip moved")) == 2 and not events(log, "lost mouse up")
                and not events(log, "clip clicked"), f"Unexpected timeline events in {log}")

    with ThreadPoolExecutor(max_workers=2) as pool:
        jobs = [pool.submit(move, *args) for args in zip((a,b), windows, logs, "AB")]
        for job in jobs: job.result()
    print("PASS two independent MCP sessions, four timeline drags including tracking loops")


# --- The complete engine with real input inside the test app ---

STAGE = Path(ROOT) / ".build-control/stage"
HOST_ID = "local.creator-bridge.test-host"


class Bench:
    """Test app windows that act on themselves, and a development host with the real engine in front of them."""

    def __init__(self, stack, folder, **windows):
        app, host = STAGE / "Creator Bridge Fixture.app", STAGE / "ControlTestHost"
        install(str(app))
        shutil.copy(built("ControlTestHost"), host)
        sign(host, "--identifier", HOST_ID)
        self.stack, self.path, self.logs, self.windows, links = stack, folder / "mcp.sock", {}, {}, []
        for number, (name, options) in enumerate(windows.items()):
            log, link = folder / f"{name}.jsonl", folder / f"{name}.sock"
            launch(stack, [app / "Contents/MacOS/ControlFixture", "--name", name, "--log", log, "--origin", f"{40 + 90 * number},{90 + 40 * number}", "--self-drive", link, *options])
            self.windows[name] = until(lambda: events(log, "ready"), "test app start")[0]["window"]
            self.logs[name] = log
            links += ["--link", link]
        self.host = launch(stack, [host, *links], env=dict(os.environ, KURBEL_SOCKET=str(self.path)), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        require(self.host.stdout.readline() == "ready\n", "test host did not start")

    def user(self, line):
        """Does what the user could do in the menu bar app."""
        self.host.stdin.write(line + "\n"); self.host.stdin.flush()
        require(self.host.stdout.readline().startswith("done"), "test host is gone")

    def agent(self, name): return Agent(self.stack, self.path, name)
    def rows(self, name, kind): return events(self.logs[name], kind)

    def look(self, agent, name):
        """What the agent is shown: label -> (ref, [x, y])."""
        found = {}
        for line in agent.call("screen_look", window=self.windows[name], image=False).splitlines()[1:]:
            ref, rest = line.split(" ", 1)
            label, numbers = rest.split('"')[1], rest.split('"')[2].split()
            found.setdefault(label, (ref, [int(n) for n in numbers[0].split(",")]))
        return found

    def settled(self, name):
        """Every press on the timeline must have ended, also in its nested event loop."""
        def balanced():
            ends = sum(len(self.rows(name, kind)) for kind in ("clip moved", "clip clicked", "timeline up"))
            return len(self.rows(name, "timeline down")) == ends
        until(balanced, f"{name}: a mouse button is still pressed", 3)
        require(not self.rows(name, "lost mouse up"), f"{name}: a mouse up got lost")


def self_test(folder):
    passed = 0
    def ok(text):
        nonlocal passed
        passed += 1; print("PASS", text, flush=True)

    with contextlib.ExitStack() as stack, ThreadPoolExecutor(max_workers=12) as pool:
        front = ["--first-mouse"]
        bench = Bench(stack, folder, A=front, B=front, C=[])
        w, rows = bench.windows, bench.rows
        a, b, c = [bench.agent(name) for name in "abc"]

        # The private line takes only our own signed test host.
        stranger = stack.enter_context(socket.socket(socket.AF_UNIX)); stranger.settimeout(5)
        stranger.connect(str(folder / "A.sock"))
        until(lambda: rows("A", "refused peer"), "stranger was not refused")
        require(stranger.recv(1) == b"", "stranger was not cut off")
        ok("the test app refuses a program that is not our signed test host")

        seen = bench.look(a, "A")
        a.call("screen_click", window=w["A"], ref=seen["Add Marker"][0])
        bench.user("events")
        a.call("screen_click", window=w["A"], at=seen["Add Marker"][1])
        a.call("screen_click", window=w["A"], at=seen["Snapping"][1])
        require([row["count"] for row in rows("A", "button")] == [1, 2] and [row["on"] for row in rows("A", "checkbox")] == [True], "buttons")
        ok("button by element press and by mouse, checkbox by mouse")

        clip = seen["Clip A2"]
        a.call("screen_click", window=w["A"], ref=clip[0], double=True)
        a.call("screen_click", window=w["A"], ref=clip[0], modifiers=["cmd", "shift"])
        a.call("screen_click", window=w["A"], at=clip[1], button="right")
        clicks = rows("A", "clip clicked")
        require([row["clicks"] for row in clicks] == [1, 2, 1] and clicks[2]["modifiers"] == ["cmd", "shift"] and {row["clip"] for row in clicks} == {"A2"}, str(clicks))
        require([row["clip"] for row in rows("A", "right click")] == ["A2"], "right click")
        ok("double click, click with cmd and shift, right click, all on the clip aimed at")

        def moved(name, before):
            until(lambda: len(rows(name, "clip moved")) > before, "no drag result", 3)
            row = rows(name, "clip moved")[before]
            return row["clip"], round(row["x"]), row["track"], row["copied"]
        a.call("screen_drag", window=w["A"], ref=seen["Clip A1"][0], by=[100, 44])
        require(moved("A", 0) == ("A1", 110, 1, False), str(rows("A", "clip moved")))
        a.call("screen_drag", window=w["A"], ref=seen["Clip A3"][0], via=[[430, 60], [480, 100]], to=[460, 148])
        require(moved("A", 1) == ("A3", 405, 2, False), str(rows("A", "clip moved")))
        a.call("screen_drag", window=w["A"], ref=seen["Clip A7"][0], by=[30, -88])
        require(moved("A", 2) == ("A7", 40, 0, False), str(rows("A", "clip moved")))
        a.call("screen_drag", window=w["A"], ref=seen["Clip A9"][0], by=[130, -88], modifiers=["alt"])
        require(moved("A", 3) == ("A9", 400, 0, True), str(rows("A", "clip moved")))
        bench.settled("A")
        ok("drags between tracks, along a path, out of a nested tracking loop, and an alt drag that copies")

        a.call("screen_scroll", window=w["A"], at=[400, 300], down=240)
        a.call("screen_scroll", window=w["A"], at=[400, 300], down=-48)
        require([round(row["y"]) for row in rows("A", "scrolled")] == [240, 192], str(rows("A", "scrolled")))
        a.call("screen_type", reject="password", window=w["A"], at=[490, 230], text="secret")
        require(not [row for row in rows("A", "text") if row["field"] == "Password"], "typed into the password field")
        a.call("screen_menu", app=str(rows("A", "ready")[0]["pid"]), path=["Edit", "Trim", "Trim End"])
        a.call("screen_key", window=w["A"], keys="cmd+d")
        require([row["item"] for row in rows("A", "menu")] == ["Trim End", "Duplicate Clip"], "menu")
        ok("scrolling, menu command, keyboard shortcut; password field refused")

        # An agent that looked before another one acted must look again.
        spot = bench.look(b, "A")["Clip A5"][1]
        a.call("screen_click", window=w["A"], at=bench.look(a, "A")["Add Marker"][1])
        downs = len(rows("A", "timeline down"))
        b.call("screen_click", reject="Another agent changed", window=w["A"], at=spot)
        require(len(rows("A", "timeline down")) == downs, "stale click was sent")
        b.call("screen_click", window=w["A"], at=bench.look(b, "A")["Clip A5"][1])
        ok("coordinates from before another agent's change are refused and nothing is sent")

        # Six agents at once: four drag their own clip back and forth, two type.
        before = {name: (len(rows(name, "clip moved")), len(rows(name, "timeline down"))) for name in "AB"}
        crew = [bench.agent(f"crew{n}") for n in range(8)]
        def drags(agent, name, label):
            ref = bench.look(agent, name)[f"Clip {label}"][0]
            for distance in (20, 10, -30, 15): agent.call("screen_drag", window=w[name], ref=ref, by=[distance, 0], seconds=.15)
            return label
        def types(agent, name, field, text):
            ref = bench.look(agent, name)[field][0]
            for word in text.split(" "): agent.call("screen_type", window=w[name], ref=ref, text=word)
        work = [("A", "A4"), ("A", "A8"), ("A", "A6"), ("B", "B1"), ("B", "B8")]
        texts = [("A", "Title", "one two three"), ("A", "Artist", "vier fünf sechs"), ("B", "Title", "sieben acht neun")]
        started = time.monotonic()
        jobs = [pool.submit(drags, agent, *job) for agent, job in zip(crew, work)] + [pool.submit(types, agent, *job) for agent, job in zip(crew[5:], texts)]
        for job in jobs: job.result()
        for name in "AB":
            result, mine = rows(name, "clip moved")[before[name][0]:], [label for window, label in work if window == name]
            require(len(result) == 4 * len(mine), f"{name}: {len(result)} drags arrived")
            for label in mine:
                steps = [row["x"] - row["from_x"] for row in result if row["clip"] == label]
                require([round(step) for step in steps] == [20, 10, -30, 15], f"{label}: {steps}")
            # Each press must be followed by its own release before the next press.
            order = [json.loads(line)["event"] for line in bench.logs[name].read_text().splitlines()]
            order = [kind for kind in order if kind in ("timeline down", "clip moved", "clip clicked", "timeline up")]
            require(all(kind == "timeline down" for kind in order[::2]) and "timeline down" not in order[1::2], f"{name}: actions were mixed")
            bench.settled(name)
        for name, field, text in texts:
            # Focusing a field again selects its text, so each word replaces the one before. All must have arrived whole.
            typed = [row["text"] for row in rows(name, "text") if row["field"] == field]
            require([value for value in typed if value in text.split(" ")] == text.split(" "), f"{name} {field}: {typed}")
        ok(f"8 agents at once in 2 windows, 20 drags and 9 texts exact and never mixed ({time.monotonic() - started:.0f} s)")

        # A turn, and a second agent waiting for it.
        ref = bench.look(b, "A")["Clip A6"][0]
        a.call("turn_take", app=FIXTURE_ID, window=w["A"], seconds=30, task="editing")
        b.call("screen_drag", reject="Another agent has the turn", window=w["A"], ref=ref, by=[5, 0])
        waiting = pool.submit(b.call, "turn_take", app=FIXTURE_ID, window=w["A"], wait=10)
        until(lambda: json.loads(c.call("turn_list"))[0]["waiting"] == 1, "nobody waits")
        a.call("screen_drag", window=w["A"], ref=bench.look(a, "A")["Clip A6"][0], by=[5, 0])
        require(not waiting.done(), "the turn was handed over too early")
        a.call("turn_release", app=FIXTURE_ID, window=w["A"])
        require(json.loads(waiting.result())["holder"] == "you", "no handover")
        b.call("screen_drag", window=w["A"], ref=ref, by=[5, 0])
        b.call("turn_release", app=FIXTURE_ID, window=w["A"])
        ok("a turn keeps others out, and the agent waiting gets it next")

        # Interruptions halfway, on a plain track and in the nested loop.
        def interrupt(title, act, expect):
            for label in ("B2", "B9"):
                agent = bench.agent("victim")
                ref, count, downs = bench.look(agent, "B")[f"Clip {label}"][0], len(rows("B", "clip moved")), len(rows("B", "timeline down"))
                drag = pool.submit(agent.request, "tools/call", name="screen_drag", arguments=dict(window=w["B"], ref=ref, by=[60, 0], seconds=8))
                until(lambda: len(rows("B", "timeline down")) > downs, "drag did not start")
                time.sleep(.4)
                act(agent)
                until(lambda: len(rows("B", "clip moved")) > count, f"{title}: the button stayed down", 3)
                row = rows("B", "clip moved")[count]
                require(row["clip"] == label and row["moves"] > 3 and row["x"] == row["from_x"] and row["track"] == row["from_track"], f"{title}: not put back: {row}")
                try: answer = drag.result(5)["content"][0]["text"]
                except (OSError, RuntimeError, ValueError): answer = "disconnected"
                require(expect in answer, f"{title}: {answer}")
                bench.settled("B")
                bench.user("resume"); bench.user("allow fixture-victim")
                # Others can go on at once.
                count = len(rows("B", "clip moved"))
                c.call("screen_drag", window=w["B"], ref=bench.look(c, "B")[f"Clip {label}"][0], by=[3, 0], seconds=.1)
                require(len(rows("B", "clip moved")) == count + 1, f"{title}: the next agent was blocked")
            ok(f"{title} halfway through a drag: clip back in place, button released, others go on")
        interrupt("Stop All", lambda agent: bench.user("stop"), "Stopped")
        interrupt("disconnecting", lambda agent: agent.sock.shutdown(socket.SHUT_RDWR), "disconnected")
        interrupt("ending an agent's access", lambda agent: bench.user("revoke fixture-victim"), "ended your access")

        # A view that keeps AppKit's default ignores the first click on a window that is not in front.
        answer = c.call("screen_drag", window=w["C"], ref=bench.look(c, "C")["Clip C1"][0], by=[50, 0])
        require("none seen" in answer and not rows("C", "clip moved"), answer)
        ok("input that a background window ignores is reported as having no effect")

        # The system runs drag and drop with the real cursor, so our events start it but cannot finish it.
        c.call("screen_drag", window=w["B"], **{"from": [60, 410], "by": [220, 0]})
        until(lambda: rows("B", "source ended"), "the drag session did not end")
        require(rows("B", "session started") and not rows("B", "source ended")[0]["dropped"] and not rows("B", "dropped"), "unexpected drop")
        print("NOTE drag and drop sessions start but do not drop: they follow the real cursor, so this stays untested", flush=True)

        # Losing the host itself must not leave the button down either.
        count, downs = len(rows("B", "clip moved")), len(rows("B", "timeline down"))
        ref = bench.look(c, "B")["Clip B9"][0]
        drag = pool.submit(c.request, "tools/call", name="screen_drag", arguments=dict(window=w["B"], ref=ref, by=[60, 0], seconds=8))
        until(lambda: len(rows("B", "timeline down")) > downs, "drag did not start"); time.sleep(.3)
        bench.host.kill()
        until(lambda: len(rows("B", "clip moved")) > count, "the button stayed down", 3)
        row = rows("B", "clip moved")[count]
        require(row["x"] == row["from_x"], str(row))
        try: drag.result(5)
        except (OSError, RuntimeError): pass
        bench.settled("B")
        ok("the host dying halfway through a drag: the test app lets go by itself")

        # macOS may put a new app in front when it starts. What counts is that the engine never does.
        started = max(rows(name, "host connected")[0]["time"] for name in "ABC")
        for name in "ABC":
            if any(row["time"] < started for row in rows(name, "activated")): print(f"NOTE {name} was in front from its start, so not everything ran in the background", flush=True)
            require(not [row for row in rows(name, "activated") if row["time"] > started], f"{name} came to the front")
        ok("the engine never made a test window the active app")
    print(f"{passed} checks passed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["self", "install", "turns", "run"])
    parser.add_argument("--build-dir", type=Path, help="SwiftPM debug directory for turns only")
    parser.add_argument("--staged", action="store_true", help="Launch scripts/app.sh --stage-only build through LaunchServices")
    parser.add_argument("--ask", action="store_true", help="Explicitly request access to the running fixture once")
    args = parser.parse_args()
    if args.ask and (not args.staged or args.mode != "run"): parser.error("--ask requires run --staged")
    if args.staged and (args.build_dir or args.mode == "install"): parser.error("Invalid --staged combination")
    mode = args.mode
    if args.build_dir and mode != "turns": parser.error("--build-dir is for turns only")
    if mode == "install": install()
    elif mode == "self":
        folder = Path(tempfile.mkdtemp(prefix="kurbel-", dir="/private/tmp"))
        print("Fixture logs", folder, flush=True)
        self_test(folder)
    else:
        folder = Path(tempfile.mkdtemp(prefix="kurbel-", dir="/private/tmp"))
        print("Fixture logs", folder, flush=True)
        run(folder, mode == "run", args.build_dir / "BridgeApp" if args.build_dir else HOST, args.staged, args.ask)
