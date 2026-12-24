"""Run the native Wayland showcase on an empty workspace in the running niri session."""

import contextlib
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import time


SHOWCASE = "Sati KDE Widget Showcase"
TIMEOUT = 8
KEYS = {
    **dict(zip("1234567890", range(2, 12))),
    **dict(zip("qwertyuiop", range(16, 26))),
    **dict(zip("asdfghjkl", range(30, 39))),
    **dict(zip("zxcvbnm", range(44, 51))),
    "Escape": 1, "BackSpace": 14, "Tab": 15, "Return": 28,
    "Space": 57, "End": 107, "Left": 105, "Right": 106, "Up": 103, "Down": 108,
}
MODS = {"shift": 1, "ctrl": 4, "alt": 8}
BUTTONS = {"left": 272, "right": 273, "middle": 274}


@contextlib.contextmanager
def running(argv, **kwargs):
    with subprocess.Popen(argv, text=True, encoding="utf-8", **kwargs) as process:
        try:
            yield process
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


class Trace:
    def __init__(self, stream, path):
        self.lines = []
        self.closed = False
        self.changed = threading.Condition()
        self.reader = threading.Thread(target=self.read, args=(stream, path), daemon=True)
        self.reader.start()

    def read(self, stream, path):
        with stream, path.open("w", encoding="utf-8") as log:
            for line in stream:
                log.write(line)
                log.flush()
                with self.changed:
                    self.lines.append(line.rstrip("\n"))
                    self.changed.notify_all()
        with self.changed:
            self.closed = True
            self.changed.notify_all()

    def mark(self):
        with self.changed:
            return len(self.lines)

    def wait(self, check, start=0, description="matching event"):
        with self.changed:
            deadline = time.monotonic() + TIMEOUT
            while True:
                for entry in self.lines[start:]:
                    if result := check(entry):
                        return result
                start = len(self.lines)
                remaining = deadline - time.monotonic()
                if self.closed or remaining <= 0:
                    raise AssertionError(f"Missing {description}")
                self.changed.wait(remaining)

    def expect(self, text, start=0):
        self.wait(lambda line: line == text, start, repr(text))


class Desktop:
    def __init__(self, env, stream, controller, out):
        self.env, self.events, self.controller, self.out = env, stream, controller, out
        outputs = self.query("outputs")
        connected = [output for output in outputs.values() if output["logical"] is not None]
        if len(connected) != 1:
            raise RuntimeError("Virtual pointer replay currently requires one active output")
        logical = connected[0]["logical"]
        if logical["scale"] != 1:
            raise RuntimeError("The fixture expects output scale 1")
        self.pressed = set()
        self.workspace = None
        self.width, self.height = logical["width"], logical["height"]
        if self.width < 1010 or self.height < 690:
            raise RuntimeError("The output must fit the 1010×690 fixture")

    def msg(self, *args):
        return subprocess.check_output(
            ["niri", "msg", "--json", *map(str, args)], env=self.env, text=True, timeout=TIMEOUT
        )

    def query(self, *args):
        return json.loads(self.msg(*args))

    def action(self, *args):
        self.msg("action", *args)

    def window(self, wid):
        return next((w for w in self.query("windows") if w["id"] == wid), None)

    def wait_window(self, check, description):
        mark = self.events.mark()
        if result := check():
            return result
        return self.events.wait(lambda _: check(), mark, description)

    def command(self, cmd):
        if not any(w["id"] == self.workspace and w["is_focused"] for w in self.query("workspaces")):
            raise RuntimeError("Replay lost its workspace")
        self.send(cmd)

    def send(self, cmd):
        mark = self.controller.trace.mark()
        self.controller.stdin.write(cmd + "\n")
        self.controller.stdin.flush()
        self.controller.trace.expect("ok", mark)

    def move_screen(self, x, y):
        if not (0 <= x < self.width and 0 <= y < self.height):
            raise AssertionError(f"Point outside test output: {(x, y)}")
        self.command(f"motion {x} {y} {self.width} {self.height}")

    def move(self, wid, x, y):
        layout = self.window(wid)["layout"]
        tile_x, tile_y = layout["tile_pos_in_workspace_view"]
        offset_x, offset_y = layout["window_offset_in_tile"]
        self.move_screen(round(tile_x + offset_x + x), round(tile_y + offset_y + y))

    def button(self, name, pressed):
        self.command(f"button {BUTTONS[name]} {int(pressed)}")
        if pressed:
            self.pressed.add(name)
        else:
            self.pressed.discard(name)

    def release_buttons(self):
        for name in self.pressed:
            self.send(f"button {BUTTONS[name]} 0")
        self.pressed.clear()

    def key(self, *chords):
        for chord in chords:
            *modifiers, key = chord.split("+")
            mask = sum(MODS[modifier] for modifier in modifiers)
            if mask:
                self.command(f"mods {mask}")
            self.command(f"key {KEYS[key]} 1")
            self.command(f"key {KEYS[key]} 0")
            if mask:
                self.command("mods 0")

    def type(self, text):
        for ch in text:
            self.key("Space" if ch == " " else f"shift+{ch.lower()}" if ch.isupper() else ch)

    def screenshot(self, wid, name):
        self.action("screenshot-window", "--id", wid, "--path", self.out / f"{name}.png")


class Showcase:
    def __init__(self, desktop, process, name):
        self.desktop = desktop
        self.trace = Trace(process.stdout, desktop.out / f"{name}.log")
        self.wire = Trace(process.stderr, desktop.out / f"{name}.wayland.log")
        self.pid = process.pid
        self.wid = self.find_window(SHOWCASE)["id"]
        desktop.action("move-window-to-floating", "--id", self.wid)
        desktop.action("set-window-width", "--id", self.wid, 1010)
        desktop.action("set-window-height", "--id", self.wid, 690)
        self.find_window(SHOWCASE, (1010, 690))
        desktop.action("center-window", "--id", self.wid)
        self.wire.wait(lambda line: ".damage_buffer(" in line, description="first paint")

    def find_window(self, title, size=None):
        def find():
            return next((w for w in self.desktop.query("windows")
                         if w["pid"] == self.pid and w["title"] == title and w["workspace_id"] == self.desktop.workspace
                         and (size is None or w["layout"]["window_size"] == list(size))), None)
        return self.desktop.wait_window(find, f"{title} at {size}")

    def bounds(self, name):
        prefix = f"bounds {name} "
        self.trace.wait(lambda line: line.startswith(prefix), description=f"{name} bounds")
        line = next(line for line in reversed(self.trace.lines) if line.startswith(prefix))
        return tuple(map(int, line.split()[2:]))

    def expect(self, text, start=0):
        self.trace.expect(text, start)

    def move(self, x, y, wid=None):
        self.desktop.move(wid or self.wid, x, y)

    def click(self, x, y, wid=None, button="left"):
        self.move(x, y, wid)
        self.desktop.button(button, True)
        self.desktop.button(button, False)

    def image(self, name, wid=None):
        self.desktop.screenshot(wid or self.wid, name)

    def dialog(self, kind, title, size, x, y):
        mark = self.trace.mark()
        wire_mark = self.wire.mark()
        self.click(x, y)
        self.expect(f"dialog opened={kind}", mark)
        window = self.find_window(title, size)
        self.wire.wait(lambda line: ".set_parent(xdg_toplevel#" in line, wire_mark,
                       "Wayland transient parent")
        return window["id"]

    def dialog_closed(self, kind, child, mark):
        self.expect(f"dialog closed={kind}", mark)
        self.desktop.wait_window(lambda: not self.desktop.window(child), "child removal")
        self.desktop.wait_window(lambda: self.desktop.window(self.wid)["is_focused"], "parent focus return")

def main():
    controller, binary, *args = sys.argv[1:]
    out = Path(args[-1]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    extra = ["--assets", str(Path(args[0]).resolve())] if len(args) == 2 else []
    binary = str(Path(binary).resolve())
    env = os.environ.copy()
    if not env.get("WAYLAND_DISPLAY") or not env.get("NIRI_SOCKET"):
        raise RuntimeError("Run this from a native niri Wayland session")

    from scenarios import controls, dialogs, drag_and_drop, editors, kde_widgets, layouts, navigation, views, window_move

    cases = {
        "controls": (controls, []),
        "layouts": (layouts, ["--layouts"]),
        "dialogs": (dialogs, ["--dialogs"]),
        "editors": (editors, ["--editors"]),
        "views": (views, ["--views"]),
        "kde-widgets": (kde_widgets, ["--kde-widgets"]),
        "navigation": (navigation, ["--views"]),
        "drag-and-drop": (drag_and_drop, ["--drag-and-drop"]),
        "window-move": (window_move, []),
    }
    selected = os.getenv("SATI_REPLAY_CASE")
    if selected:
        cases = {case: cases[case] for case in selected.split(",")}

    with running(["niri", "msg", "--json", "event-stream"], env=env, stdout=subprocess.PIPE) as events:
        with running([controller], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as driver:
            driver.trace = Trace(driver.stdout, out / "input-driver.log")
            driver.trace.expect("ready")
            d = Desktop(env, Trace(events.stdout, out / "niri-events.jsonl"), driver, out)
            workspaces = d.query("workspaces")
            original = next(w for w in workspaces if w["is_focused"])
            occupied = {w["workspace_id"] for w in d.query("windows")}
            spare = next((w for w in workspaces if w["output"] == original["output"] and w["idx"] > 1
                          and w["id"] != original["id"] and w["id"] not in occupied), None)
            if spare is None:
                raise RuntimeError("No empty non-gaming workspace on the focused output")
            d.workspace = spare["id"]
            d.action("focus-workspace", spare["idx"])
            try:
                for name, (scenario, flags) in cases.items():
                    print(f"Replay {name}", flush=True)
                    with running([binary, "--cpu", "--trace-input", *extra, *flags],
                                 env={**env, "WAYLAND_DEBUG": "1"},
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
                        app = Showcase(d, process, name)
                        try:
                            scenario(app)
                        finally:
                            d.release_buttons()
                            if d.window(app.wid):
                                d.action("close-window", "--id", app.wid)
                                d.wait_window(lambda: not d.window(app.wid), "showcase close")
                    print(f"PASS {name}", flush=True)
            finally:
                current = next(w for w in d.query("workspaces") if w["is_focused"])
                if current["id"] == d.workspace:
                    original_window = original["active_window_id"]
                    if original_window is not None and d.window(original_window):
                        d.action("focus-window", "--id", original_window)
                    else:
                        d.action("focus-workspace", original["idx"])


if __name__ == "__main__":
    try:
        main()
    except (AssertionError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"Showcase replay: {error}")
