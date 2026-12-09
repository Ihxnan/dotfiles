#!/usr/bin/env python3
"""Opt-in desktop audit using disposable kitty windows on empty workspaces.

Run: uv run --no-project python scripts/tests/audit_niri_tilemod_live.py
The running tilemod instance must use the configuration from config.kdl.
Only windows with this run's unique app-id prefix are moved or closed.
"""
import argparse
import json
import subprocess
import time
import uuid
from pathlib import Path


COLORS = {"A": "#153040", "B": "#403015", "C": "#254025", "D": "#402540",
          "E": "#204050", "F": "#504020", "G": "#405060", "H": "#305040"}


def query(name):
    return json.loads(subprocess.check_output(["niri", "msg", "-j", name], text=True))


def action(*args):
    result = subprocess.run(["niri", "msg", "action", *map(str, args)], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stderr.strip())


class Audit:
    def __init__(self, output):
        self.output = Path(output)
        self.output.mkdir(parents=True, exist_ok=True)
        self.prefix = "tilemod-audit-" + uuid.uuid4().hex[:8] + "-"
        self.original = next((w["id"] for w in query("windows") if w["is_focused"]), None)
        self.ids = {}
        self.results = []
        self.target = None

    def windows(self):
        return {w["id"]: w for w in query("windows") if (w.get("app_id") or "").startswith(self.prefix)}

    def empty(self):
        ws = next(ws for ws in sorted(query("workspaces"), key=lambda ws: ws["idx"]) if ws["active_window_id"] is None)
        action("focus-workspace", ws["idx"])
        time.sleep(0.12)
        return ws["id"]

    def index(self, workspace):
        return next(ws["idx"] for ws in query("workspaces") if ws["id"] == workspace)

    def focus(self, label):
        action("focus-window", "--id", self.ids[label])
        time.sleep(0.08)

    def spawn(self, label, settle=0.22):
        marker = self.prefix + label
        action("spawn", "--", "/usr/bin/kitty", "--class", marker, "--title", marker,
               "-o", "background_opacity=1", "-o", "background=" + COLORS[label], "-o", "font_size=28",
               "/usr/bin/sh", "-c", "printf '%s\\n' '" + label + "'; exec sleep 600")
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            win = next((w for w in self.windows().values() if w["app_id"] == marker), None)
            if win:
                self.ids[label] = win["id"]
                time.sleep(settle)
                return win["id"]
            time.sleep(0.025)
        raise AssertionError("Window did not appear: " + label)

    def setup(self, count=2, side="B"):
        self.target = self.empty()
        for label in list(COLORS)[:count]:
            self.spawn(label)
        if side in self.ids:
            self.focus(side)

    def move(self, label, destination, follow=True, column=False):
        if column:
            self.focus(label)
            action("move-column-to-workspace", "--focus", str(follow).lower(), self.index(destination))
        else:
            action("move-window-to-workspace", "--window-id", self.ids[label], "--focus", str(follow).lower(), self.index(destination))
        time.sleep(0.45)

    def close(self, label):
        action("close-window", "--id", self.ids[label])
        time.sleep(0.25)

    def assert_layout(self, groups, *, workspace=None, focus=None, visible=True):
        workspace = self.target if workspace is None else workspace
        wins = self.windows()
        expected = {self.ids[label] for group in groups for label in group}
        tiled = {wid: w for wid, w in wins.items() if w["workspace_id"] == workspace and w["layout"]["pos_in_scrolling_layout"] is not None}
        assert set(tiled) == expected, ("workspace membership", set(tiled), expected)
        actual = [set() for _ in groups]
        for label, wid in self.ids.items():
            if wid in tiled:
                col = tiled[wid]["layout"]["pos_in_scrolling_layout"][0]
                assert 1 <= col <= len(groups), ("unexpected column", label, col)
                actual[col - 1].add(label)
        assert actual == [set(group) for group in groups], ("column grouping", actual, groups)
        if focus is not None:
            focused = next((w["id"] for w in query("windows") if w["is_focused"]), None)
            assert focused == self.ids[focus], ("focus", focused, self.ids[focus])
        if visible:
            self.assert_visible(groups)

    def assert_visible(self, groups):
        # Sample window background colors on a grid; this checks actual viewport
        # visibility because this niri build reports null tile_pos_in_workspace_view.
        data = subprocess.check_output(["grim", "-t", "ppm", "-"])
        header, dimensions, maximum, pixels = data.split(b"\n", 3)
        assert header == b"P6" and maximum == b"255"
        width, height = map(int, dimensions.split())
        visible_colors = set()
        for x in range(width // 20, width, max(1, width // 20)):
            for y in range(height // 10, height, max(1, height // 20)):
                offset = (y * width + x) * 3
                visible_colors.add(pixels[offset:offset + 3].hex())
        for group in groups:
            for label in group:
                assert COLORS[label][1:] in visible_colors, ("off-screen", label)

    def cleanup(self):
        for wid in list(self.windows()):
            try:
                action("close-window", "--id", wid)
            except RuntimeError:
                pass
        self.ids = {}
        time.sleep(0.12)
        if self.original is not None and any(w["id"] == self.original for w in query("windows")):
            action("focus-window", "--id", self.original)

    def run(self, name, check):
        if not any(win["is_focused"] for win in query("windows")):
            raise RuntimeError("Desktop has no focused window (possibly locked); live audit stopped.")
        try:
            check()
        except Exception as err:
            result = {"case": name, "status": "FAIL", "error": str(err)}
            result["windows"] = self.windows()
            subprocess.run(["grim", str(self.output / (name + ".png"))], capture_output=True)
        else:
            result = {"case": name, "status": "PASS"}
        finally:
            self.cleanup()
        self.results.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
        (self.output / "results.json").write_text(json.dumps(self.results, indent=2, ensure_ascii=False))


def cases(audit):
    def opening(side):
        audit.setup(side=side)
        audit.spawn("C")
        audit.assert_layout(["AC", "B"] if side == "A" else ["A", "BC"], focus="C")

    def basic():
        audit.setup(count=1, side="A")
        audit.assert_layout(["A"], focus="A")
        win = audit.windows()[audit.ids["A"]]
        output = next(iter(query("outputs").values()))["logical"]["width"]
        assert win["layout"]["tile_size"][0] / output > 0.9
        audit.spawn("B")
        audit.assert_layout(["A", "B"], focus="B")

    def moving(side, follow=True, group=False, destination_count=2):
        audit.setup(count=destination_count, side=side)
        source = audit.empty()
        audit.spawn("C")
        if group:
            audit.spawn("D")
            action("consume-or-expel-window-left", "--id", audit.ids["D"])
            time.sleep(0.15)
            action("set-column-width", "100%")
            time.sleep(0.15)
        audit.move("C", audit.target, follow=follow, column=group)
        if not follow:
            focused_ws = next(ws["id"] for ws in query("workspaces") if ws["is_focused"])
            assert focused_ws == source, ("background move switched workspace", focused_ws, source)
            action("focus-workspace", audit.index(audit.target))
            time.sleep(0.25)
        incoming = "CD" if group else "C"
        if destination_count == 2 and group:
            groups = ["AC", "BD"] if side == "A" else ["AD", "BC"]
        else:
            groups = (["A" + incoming, "B"] if side == "A" else ["A", "B" + incoming]) if destination_count == 2 else ["A", incoming]
        audit.assert_layout(groups)

    def close_variant(label, stacked=False):
        audit.setup()
        if stacked:
            audit.spawn("C")
        audit.close(label)
        groups = (["A", "B"] if label == "C" else (["A", "C"] if label == "B" else ["BC"])) if stacked else (["B"] if label == "A" else ["A"])
        audit.assert_layout(groups)

    def source_solo():
        audit.setup()
        destination = audit.empty()
        audit.move("B", destination)
        audit.focus("A")
        audit.assert_layout(["A"], focus="A")
        assert audit.windows()[audit.ids["A"]]["layout"]["tile_size"][0] > 1800

    def floating_return():
        audit.setup()
        audit.spawn("C")
        action("move-window-to-floating", "--id", audit.ids["C"])
        time.sleep(0.2)
        audit.assert_layout(["A", "B"], visible=False)
        action("move-window-to-tiling", "--id", audit.ids["C"])
        time.sleep(0.45)
        audit.assert_layout(["A", "BC"])

    def float_solo():
        audit.setup()
        action("move-window-to-floating", "--id", audit.ids["B"])
        time.sleep(0.3)
        assert audit.windows()[audit.ids["A"]]["layout"]["tile_size"][0] > 1800

    def fullscreen():
        audit.setup()
        action("fullscreen-window", "--id", audit.ids["B"])
        time.sleep(0.25)
        action("fullscreen-window", "--id", audit.ids["B"])
        time.sleep(0.35)
        audit.assert_layout(["A", "B"], focus="B")

    def fullscreen_stack(side, label, single=False):
        audit.setup(side=side)
        audit.spawn("C")
        audit.focus("C")
        audit.spawn("D")
        # The automatic policy produces 2x2; create the three-row manual stack
        # explicitly so fullscreen coverage still includes overfilled columns.
        direction = "consume-or-expel-window-left" if side == "A" else "consume-or-expel-window-right"
        for _ in range(2):
            action(direction, "--id", audit.ids["D"])
        time.sleep(0.2)
        stack = "ACD" if side == "A" else "BCD"
        groups = [stack, "B"] if side == "A" else ["A", stack]
        if single:
            audit.close("B" if side == "A" else "A")
            groups = [stack]
        audit.focus(label)
        # Repeat to catch restoration state left over from the previous toggle.
        for _ in range(2):
            action("fullscreen-window", "--id", audit.ids[label])
            time.sleep(0.25)
            action("fullscreen-window", "--id", audit.ids[label])
            time.sleep(0.4)
            audit.assert_layout(groups, focus=label)
            wins = audit.windows()
            assert [wins[audit.ids[key]]["layout"]["pos_in_scrolling_layout"][1] for key in stack] == [1, 2, 3]

    def fullscreen_changed_stack(change):
        audit.setup(count=3, side="C")
        if change == "close-peer":
            audit.spawn("D")
            for _ in range(2):
                action("consume-or-expel-window-right", "--id", audit.ids["D"])
            time.sleep(0.2)
        label = "D" if change == "close-peer" else "C"
        action("fullscreen-window", "--id", audit.ids[label])
        time.sleep(0.25)
        if change in ("close-peer", "close-all-peers"):
            audit.close("B")
        elif change == "move":
            destination = audit.empty()
            audit.move(label, destination)
        else:
            action("move-window-to-floating", "--id", audit.ids[label])
            time.sleep(0.3)
            win = audit.windows()[audit.ids[label]]
            assert win["is_floating"]
            audit.assert_layout(["A", "B"], visible=False)
            return
        action("fullscreen-window", "--id", audit.ids[label])
        time.sleep(0.4)
        if change == "move":
            audit.assert_layout(["C"], workspace=destination, focus="C")
            audit.assert_layout(["A", "B"], visible=False)
        else:
            audit.assert_layout(["A", "CD"] if change == "close-peer" else ["A", "C"])

    def manual_expulsion():
        audit.setup()
        audit.spawn("C")
        action("consume-or-expel-window-right", "--id", audit.ids["C"])
        time.sleep(0.3)
        audit.assert_layout(["A", "B", "C"], visible=False)
        action("consume-or-expel-window-left", "--id", audit.ids["C"])
        time.sleep(0.3)
        audit.assert_layout(["A", "BC"])

    def burst():
        audit.setup()
        for label in "CDE":
            audit.spawn(label, settle=0)
        time.sleep(0.6)
        wins = audit.windows()
        tiled = [w for w in wins.values() if w["workspace_id"] == audit.target]
        assert len(tiled) == 5
        rows = {}
        for win in tiled:
            col = win["layout"]["pos_in_scrolling_layout"][0]
            rows[col] = rows.get(col, 0) + 1
        assert sorted(rows.values()) == [1, 2, 2], rows

    def rapid_close():
        audit.setup()
        for label in "CDE":
            audit.spawn(label)
        for label in "BCDE":
            action("close-window", "--id", audit.ids[label])
        time.sleep(0.5)
        audit.assert_layout(["A"], focus="A")
        assert audit.windows()[audit.ids["A"]]["layout"]["tile_size"][0] > 1800, "solo not maximized after rapid closes"

    def background_with_remaining_source(side):
        audit.setup(side=side)
        source = audit.empty()
        audit.spawn("C")
        audit.spawn("D")
        audit.focus("C")
        audit.move("C", audit.target, follow=False)
        audit.assert_layout(["D"], workspace=source, focus="D")
        assert audit.windows()[audit.ids["D"]]["layout"]["tile_size"][0] > 1800
        action("focus-workspace", audit.index(audit.target))
        time.sleep(0.3)
        audit.assert_layout(["AC", "B"] if side == "A" else ["A", "BC"])

    def manual_width(side):
        audit.setup(side=side)
        audit.focus("A")
        action("set-column-width", "40%")
        audit.focus("B")
        action("set-column-width", "60%")
        audit.focus(side)
        audit.empty()
        audit.spawn("C")
        audit.move("C", audit.target)
        audit.assert_layout(["AC", "B"] if side == "A" else ["A", "BC"])
        wins = audit.windows()
        assert wins[audit.ids["A"]]["layout"]["tile_size"][0] < 900
        assert wins[audit.ids["B"]]["layout"]["tile_size"][0] > 1100

    def manual_reorder():
        audit.setup()
        action("move-column-left")
        time.sleep(0.2)
        audit.spawn("C")
        audit.assert_layout(["BC", "A"], focus="C")

    def maximize_roundtrip(edges=False):
        audit.setup()
        command = "maximize-window-to-edges" if edges else "maximize-column"
        action(command)
        time.sleep(0.2)
        action(command)
        time.sleep(0.3)
        audit.assert_layout(["A", "B"], focus="B")

    def floating_close():
        audit.setup()
        audit.spawn("C")
        action("move-window-to-floating", "--id", audit.ids["C"])
        time.sleep(0.2)
        audit.close("C")
        audit.assert_layout(["A", "B"])

    def overview():
        audit.setup()
        action("open-overview")
        time.sleep(0.15)
        action("close-overview")
        time.sleep(0.3)
        audit.assert_layout(["A", "B"], focus="B")

    def rapid_move():
        audit.setup()
        source = audit.empty()
        audit.spawn("C")
        audit.spawn("D")
        for destination in (audit.target, source, audit.target, source):
            action("move-window-to-workspace", "--window-id", audit.ids["C"], "--focus", "false", audit.index(destination))
        audit.move("C", audit.target)
        action("focus-workspace", audit.index(audit.target))
        time.sleep(0.35)
        audit.assert_layout(["A", "BC"])

    def move_to_empty(group=False):
        audit.setup()
        if group:
            action("consume-or-expel-window-left", "--id", audit.ids["B"])
            time.sleep(0.15)
        destination = audit.empty()
        audit.move("B", destination, column=group)
        audit.assert_layout(["AB"] if group else ["B"], workspace=destination)

    def fill_progression(side, fifth_side):
        audit.setup(side=side)
        audit.spawn("C")
        audit.assert_layout(["AC", "B"] if side == "A" else ["A", "BC"], focus="C")
        audit.spawn("D")
        groups = ["AC", "BD"] if side == "A" else ["AD", "BC"]
        audit.assert_layout(groups, focus="D")
        audit.focus(fifth_side)
        audit.spawn("E")
        insertion = next(index + 1 for index, group in enumerate(groups) if fifth_side in group)
        groups.insert(insertion, "E")
        audit.assert_layout(groups, focus="E", visible=False)
        # Open from the original full column, so F must find the nearest gap.
        audit.focus(fifth_side)
        audit.spawn("F")
        groups[insertion] = "EF"
        audit.assert_layout(groups, focus="F", visible=False)
        audit.spawn("G")
        groups.insert(insertion + 1, "G")
        audit.assert_layout(groups, focus="G", visible=False)
        audit.spawn("H")
        groups[insertion + 1] = "GH"
        audit.assert_layout(groups, focus="H", visible=False)

    def fill_far_gap():
        audit.setup(count=4)
        audit.focus("B")
        audit.spawn("E")
        audit.assert_layout(["AD", "BC", "E"], visible=False)
        audit.focus("A")
        audit.spawn("F")
        audit.assert_layout(["AD", "BC", "EF"], focus="F", visible=False)

    def fill_manual_overflow():
        audit.setup(count=4)
        audit.assert_layout(["AD", "BC"])
        for _ in range(2):
            action("consume-or-expel-window-right", "--id", audit.ids["D"])
        time.sleep(0.3)
        audit.assert_layout(["A", "BCD"])
        audit.focus("B")
        audit.spawn("E")
        audit.assert_layout(["AE", "BCD"], focus="E")

    def fill_manual_split():
        audit.setup(count=4)
        action("consume-or-expel-window-right", "--id", audit.ids["D"])
        time.sleep(0.2)
        audit.focus("D")
        action("move-column-right")
        time.sleep(0.2)
        audit.assert_layout(["A", "BC", "D"], visible=False)
        audit.focus("B")
        audit.spawn("E")
        audit.assert_layout(["AE", "BC", "D"], focus="E", visible=False)

    def fill_one_manual_column():
        audit.setup(count=2)
        action("consume-or-expel-window-left", "--id", audit.ids["B"])
        time.sleep(0.2)
        audit.assert_layout(["AB"])
        audit.spawn("C")
        audit.assert_layout(["AB", "C"], focus="C")
        audit.spawn("D")
        audit.assert_layout(["AB", "CD"], focus="D")

    def fill_background(floating=False):
        audit.setup(count=3)
        audit.focus("C")
        if floating:
            audit.spawn("D")
            action("move-window-to-floating", "--id", audit.ids["D"])
            time.sleep(0.2)
            audit.focus("C")
            action("move-window-to-tiling", "--id", audit.ids["D"])
            time.sleep(0.4)
        else:
            source = audit.empty()
            audit.spawn("D")
            audit.spawn("E")
            audit.move("D", audit.target, follow=False)
            audit.assert_layout(["E"], workspace=source, focus="E")
            action("focus-workspace", audit.index(audit.target))
            time.sleep(0.3)
        audit.assert_layout(["AD", "BC"])

    for side in "AB":
        for fifth_side in "AB":
            yield f"fill-progression-{side}-{fifth_side}", lambda side=side, fifth_side=fifth_side: fill_progression(side, fifth_side)
    yield "fill-far-gap", fill_far_gap
    yield "fill-manual-overflow", fill_manual_overflow
    yield "fill-manual-split", fill_manual_split
    yield "fill-one-manual-column", fill_one_manual_column
    yield "fill-background-move", fill_background
    yield "fill-floating-return", lambda: fill_background(True)

    yield "solo-and-second", basic
    for side in "AB":
        yield "open-" + side, lambda side=side: opening(side)
        for follow in (True, False):
            for group in (False, True):
                yield f"move-{side}-follow-{follow}-column-{group}", lambda side=side, follow=follow, group=group: moving(side, follow, group)
    yield "move-to-one-column", lambda: moving("A", destination_count=1)
    yield "move-column-to-one-column", lambda: moving("A", group=True, destination_count=1)
    for label in "AB":
        yield "close-" + label, lambda label=label: close_variant(label)
    for label in "ABC":
        yield "close-stacked-" + label, lambda label=label: close_variant(label, True)
    yield "move-source-solo", source_solo
    yield "floating-roundtrip", floating_return
    yield "floating-source-solo", float_solo
    yield "fullscreen-roundtrip", fullscreen
    for side in "AB":
        for label in side + "CD":
            yield f"fullscreen-stack-{side}-{label}", lambda side=side, label=label: fullscreen_stack(side, label)
    for label in "BCD":
        yield "fullscreen-single-stack-" + label, lambda label=label: fullscreen_stack("B", label, True)
    for change in ("close-peer", "close-all-peers", "move", "floating"):
        yield "fullscreen-changed-stack-" + change, lambda change=change: fullscreen_changed_stack(change)
    yield "manual-expel-consume", manual_expulsion
    yield "rapid-open", burst
    yield "rapid-close", rapid_close
    yield "rapid-move", rapid_move
    for side in "AB":
        yield "background-source-remains-" + side, lambda side=side: background_with_remaining_source(side)
        yield "manual-width-move-" + side, lambda side=side: manual_width(side)
    yield "manual-reorder-open", manual_reorder
    yield "maximize-roundtrip", maximize_roundtrip
    yield "maximize-edges-roundtrip", lambda: maximize_roundtrip(True)
    yield "floating-close", floating_close
    yield "overview-roundtrip", overview
    yield "move-to-empty", move_to_empty
    yield "move-column-to-empty", lambda: move_to_empty(True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", default="/tmp/niri-tilemod-audit")
    parser.add_argument("--match", default="")
    args = parser.parse_args()
    audit = Audit(args.output)
    try:
        for name, check in cases(audit):
            if args.match in name:
                audit.run(name, check)
    finally:
        audit.cleanup()
    failures = sum(result["status"] == "FAIL" for result in audit.results)
    print(f"{len(audit.results)} scenarios, {failures} failures. Results: {audit.output / 'results.json'}")
    raise SystemExit(bool(failures))


if __name__ == "__main__":
    main()
