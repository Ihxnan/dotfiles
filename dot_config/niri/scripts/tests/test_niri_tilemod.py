#!/usr/bin/env python3
"""Offline regression coverage for tilemod decisions and event handling."""
import importlib.util
import io
import os
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "niri_tilemod.py"
spec = importlib.util.spec_from_file_location("niri_tilemod", SCRIPT)
tilemod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tilemod)

MONITOR = {"name": "test", "logical": {"width": 2000, "height": 1200}}


def window(wid, col=1, row=1, workspace=1, focused=False, width=980, height=1150):
    return {
        "id": wid, "workspace_id": workspace, "is_focused": focused, "is_floating": col is None,
        "layout": {"pos_in_scrolling_layout": [col, row] if col else None, "tile_size": [width, height]},
    }


def config(**changes):
    return {
        "num_stack": 1000, "column_bounds": [1, 1000], "maximize_solos_on_open": True,
        "maximize_solos_on_close": True, "collapse_solos_on_open": True,
        "allow_outer_stack": False, "apply_to_moved_windows": True,
        "autostack_last_column_only": False, "autostack_into_row_gaps": False,
        "right_to_left": False, "action_maximize": "MaximizeColumn", "disabled": False,
        **changes,
    }


def plan(items, *, new_id=None, moved=False, previous=None, **settings):
    windows = {win["id"]: win for win in items}
    return tilemod.plan_window_open(
        new_id or items[-1]["id"], windows, previous or {}, config(**settings), MONITOR, moved,
    )


def moves(actions):
    return [(name, args["id"]) for name, args in actions if name.startswith("ConsumeOrExpel")]


class PlanningTests(unittest.TestCase):

    def test_full_width_column_moved_to_empty_workspace_keeps_its_width(self):
        items = [window(1, focused=True, width=1980, height=570),
                 window(2, row=2, width=1980, height=570)]
        self.assertEqual(plan(items, new_id=1, moved=True), [])

    def test_first_window_maximizes(self):
        self.assertIn(("MaximizeColumn", {}), plan([window(1, focused=True)]))

    def test_second_window_splits_maximized_column(self):
        actions = plan([window(1, width=1980), window(2, 2, focused=True)])
        self.assertEqual(moves(actions), [])
        self.assertEqual(sum(name == "SetColumnWidth" for name, _ in actions), 2)
        self.assertNotIn(("MaximizeColumn", {}), actions)
        self.assertEqual(actions[-1], ("FocusWindow", {"id": 2}))

    def test_left_column_receives_new_window(self):
        # Fresh layout is [A] [new] [B], unlike the duplicated indices in the event.
        self.assertEqual(moves(plan([window(1), window(2, 3), window(3, 2, focused=True)])),
                         [("ConsumeOrExpelWindowLeft", 3)])

    def test_right_column_receives_new_window(self):
        self.assertEqual(moves(plan([window(1), window(2, 2), window(3, 3, focused=True)])),
                         [("ConsumeOrExpelWindowLeft", 3)])

    def test_single_stacked_column_gets_second_column(self):
        actions = plan([window(1, height=570), window(2, row=2, height=570), window(3, 2, focused=True)])
        self.assertEqual(moves(actions), [])

    def test_disabled_and_move_opt_out_have_no_actions(self):
        items = [window(1), window(2, 2), window(3, 3, focused=True, width=1980)]
        self.assertEqual(plan(items, moved=True, disabled=True), [])
        self.assertEqual(plan(items, moved=True, apply_to_moved_windows=False), [])

    def test_moved_maximized_window_merges_without_resizing_destination(self):
        actions = plan([window(1), window(2, 2), window(3, 3, focused=True, width=1980)], moved=True)
        self.assertEqual(moves(actions), [("ConsumeOrExpelWindowLeft", 3)])
        self.assertFalse(any(name == "SetColumnWidth" for name, _ in actions))

    def test_stack_limit_and_disabled_stacking_apply_to_moves(self):
        items = [window(1), window(2, 2), window(3, 3, focused=True)]
        for limit in (0, 1):
            self.assertEqual(moves(plan(items, moved=True, num_stack=limit)), [])

    def test_column_bounds_apply_to_moves_and_gap_filling(self):
        items = [window(1), window(2, 2, height=100), window(3, 3, focused=True, height=100)]
        self.assertEqual(moves(plan(items, moved=True, column_bounds=[1, 1],
                                    num_stack=1, autostack_into_row_gaps=True)), [])

    def test_outer_stack_uses_actual_right_neighbor(self):
        items = [window(1), window(2, row=2), window(3, 3), window(4, 2, focused=True)]
        self.assertEqual(moves(plan(items, num_stack=2, allow_outer_stack=True, column_bounds=[2, 2])),
                         [("ConsumeOrExpelWindowRight", 4)])

    def test_rtl_bounds_count_existing_columns_from_right(self):
        items = [window(1), window(2, 3), window(3, 2, focused=True)]
        self.assertEqual(moves(plan(items, right_to_left=True, column_bounds=[2, 2])),
                         [("ConsumeOrExpelWindowLeft", 3)])
        self.assertEqual(moves(plan(items, right_to_left=True, column_bounds=[1, 1])), [])

    def test_last_only_is_respected(self):
        items = [window(1), window(2, 3), window(3, 2, focused=True)]
        self.assertEqual(moves(plan(items, moved=True, autostack_last_column_only=True)), [])

    def test_whole_moved_column_expels_then_consumes_each_tile(self):
        items = [window(1), window(2, 2), window(3, 3, focused=True, height=570),
                 window(4, 3, row=2, height=570)]
        previous = {wid: window(wid, workspace=2) for wid in (3, 4)}
        self.assertEqual(moves(plan(items, new_id=3, moved=True, previous=previous)), [
            ("ConsumeOrExpelWindowLeft", 3), ("ConsumeOrExpelWindowLeft", 3),
            ("ConsumeOrExpelWindowLeft", 4),
        ])

    def test_whole_column_merge_respects_remaining_capacity(self):
        items = [window(1), window(2, 2), window(3, 3, focused=True), window(4, 3, row=2)]
        self.assertEqual(moves(plan(items, new_id=3, moved=True, num_stack=2)), [
            ("ConsumeOrExpelWindowLeft", 3), ("ConsumeOrExpelWindowLeft", 3),
        ])

    def test_later_column_move_event_does_not_expel_merged_tile(self):
        items = [window(1), window(2, 2), window(3, 2, row=2, focused=True)]
        previous = {1: items[0], 2: items[1], 3: window(3, workspace=2)}
        self.assertEqual(plan(items, moved=True, previous=previous), [])

    def test_background_window_restores_original_focus(self):
        actions = plan([window(1, workspace=2, focused=True), window(2, workspace=1)])
        self.assertEqual(actions[-1], ("FocusWindow", {"id": 1}))

    def test_floating_fullscreen_detached_and_unfocused_are_ignored(self):
        for win in (
            window(1, col=None, focused=True), window(1, focused=True, width=2000, height=1200),
            window(1, workspace=None, focused=True), window(1),
        ):
            self.assertEqual(plan([win]), [])

    def test_closed_window_before_snapshot_is_ignored(self):
        self.assertEqual(plan([window(1, focused=True)], new_id=2), [])

    def test_fullscreen_neighbor_is_not_collapsed(self):
        actions = plan([window(1, width=2000, height=1200), window(2, 2, focused=True)])
        self.assertEqual(actions, [])

    def test_source_solo_maximizes_and_restores_focus(self):
        windows = {1: window(1, workspace=2), 2: window(2, focused=True)}
        actions = tilemod.plan_solo_after_removal(2, windows, config(), MONITOR)
        self.assertEqual(actions, [
            ("FocusWindow", {"id": 1}), ("MaximizeColumn", {}), ("FocusWindow", {"id": 2}),
        ])

    def test_solo_maximization_does_not_toggle_existing_maximization(self):
        windows = {1: window(1, focused=True, width=1980)}
        self.assertEqual(tilemod.plan_solo_after_removal(1, windows, config(), MONITOR), [])


class FullscreenStackTests(unittest.TestCase):
    def setUp(self):
        self.tracker = tilemod.FullscreenStacks()
        self.location = lambda _: (config(), MONITOR)
        self.stacked = {1: window(1), 2: window(2, 2, height=570),
                        3: window(3, 2, row=2, focused=True, height=570)}
        self.expelled = {1: window(1), 2: window(2, 2), 3: window(3, 3, focused=True)}

    def enter(self):
        self.tracker.observe(self.stacked, self.expelled, self.location)
        full = {**self.expelled, 3: window(3, 3, focused=True, width=2000, height=1200)}
        self.tracker.observe(self.expelled, full, self.location)
        return full

    def test_separate_expulsion_and_fullscreen_events_restore_stack(self):
        self.enter()
        self.assertEqual(self.tracker.plan_restore(3, self.expelled, MONITOR), [
            ("FocusWindow", {"id": 3}), ("ConsumeOrExpelWindowLeft", {"id": 3}),
        ])

    def test_top_middle_bottom_restore_original_row(self):
        for wid in (2, 3, 4):
            with self.subTest(wid=wid):
                tracker = tilemod.FullscreenStacks()
                before = {key: window(key, 2, row=key - 1) for key in (2, 3, 4)}
                after = {key: window(key, 2, row=index + 1)
                         for index, key in enumerate(key for key in before if key != wid)}
                after[wid] = window(wid, 3, focused=True, width=2000, height=1200)
                tracker.observe(before, after, self.location)
                after[wid] = window(wid, 3, focused=True)
                actions = tracker.plan_restore(wid, after, MONITOR)
                self.assertEqual(sum(name == "MoveWindowUp" for name, _ in actions), 4 - wid)

    def test_fullscreen_and_manual_expulsion_do_not_trigger_restore(self):
        full = self.enter()
        self.assertEqual(self.tracker.plan_restore(3, full, MONITOR), [])
        tracker = tilemod.FullscreenStacks()
        tracker.observe(self.stacked, self.expelled, self.location)
        self.assertEqual(tracker.plan_restore(3, self.expelled, MONITOR), [])

    def test_provisional_duplicate_positions_do_not_save_false_origin(self):
        before = {1: window(1), 2: window(2, 2), 3: window(3, 2, focused=True)}
        self.tracker.observe(before, self.expelled, self.location)
        self.assertEqual(self.tracker.origins, {})

    def test_rejoining_stack_clears_unconfirmed_expulsion(self):
        self.tracker.observe(self.stacked, self.expelled, self.location)
        self.tracker.observe(self.expelled, self.stacked, self.location)
        self.assertNotIn(3, self.tracker.origins)

    def test_unconfirmed_expulsion_expires_but_fullscreen_does_not(self):
        with patch.object(tilemod, "perf_counter", return_value=0):
            self.tracker.observe(self.stacked, self.expelled, self.location)
        with patch.object(tilemod, "perf_counter", return_value=2):
            self.tracker.observe(self.expelled, self.expelled, self.location)
        self.assertNotIn(3, self.tracker.origins)
        full = self.enter()
        with patch.object(tilemod, "perf_counter", return_value=float("inf")):
            self.tracker.observe(full, full, self.location)
        self.assertTrue(self.tracker.origins[3]["fullscreen"])

    def test_closed_moved_floating_and_disabled_cancel_origin(self):
        for replacement in (None, window(3, 3, workspace=2), window(3, col=None)):
            self.enter()
            after = dict(self.expelled)
            if replacement is None:
                del after[3]
            else:
                after[3] = replacement
            self.tracker.observe(self.expelled, after, self.location)
            self.assertNotIn(3, self.tracker.origins)
        full = self.enter()
        self.tracker.observe(full, full, lambda _: (config(disabled=True), MONITOR))
        self.assertEqual(self.tracker.origins, {})

    def test_changed_destination_or_missing_peers_does_not_merge(self):
        self.enter()
        for after in ({1: window(1), 3: window(3, 3, focused=True)},
                      {**self.expelled, 2: window(2, 1, row=2)},
                      {**self.expelled, 2: window(2, 2, width=2000, height=1200)}):
            self.assertEqual(self.tracker.plan_restore(3, after, MONITOR), [])

    def test_surviving_peer_and_background_focus_are_preserved(self):
        before = {1: window(1, row=1), 2: window(2, row=2), 3: window(3, row=3)}
        full = {1: window(1), 2: window(2, row=2),
                3: window(3, 2, focused=True, width=2000, height=1200)}
        self.tracker.observe(before, full, self.location)
        after = {1: window(1), 3: window(3, 2), 4: window(4, workspace=2, focused=True)}
        actions = self.tracker.plan_restore(3, after, MONITOR)
        self.assertIn(("ConsumeOrExpelWindowLeft", {"id": 3}), actions)
        self.assertEqual(actions[-1], ("FocusWindow", {"id": 4}))


class ConfigAndIPCTests(unittest.TestCase):
    def test_event_stream_eof_is_an_error_so_service_can_restart(self):
        ipc = object.__new__(tilemod.NiriIPC)
        ipc._reader = io.StringIO("")
        ipc._writer = io.StringIO()
        ipc.message = lambda name: (True, "Handled")
        with self.assertRaises(ConnectionError):
            list(ipc.read_event_stream())

    def test_failed_focus_does_not_resize_an_unrelated_window(self):
        ipc = FakeIPC()

        def fail_focus():
            pending, ipc.pending = ipc.pending, []
            ipc.sent.extend(pending)
            return [(name, (name != "FocusWindow", "missing window")) for name, _ in pending]

        ipc.commit_batch = fail_focus
        with patch.object(tilemod, "notify"), redirect_stdout(io.StringIO()):
            self.assertFalse(tilemod.commit_actions(ipc, [
                ("FocusWindow", {"id": 999}), ("SetColumnWidth", {"change": {"SetProportion": 50.0}}),
            ]))
        self.assertEqual(ipc.sent, [("FocusWindow", {"id": 999})])
        self.assertEqual(ipc.pending, [])
    def test_invalid_configs_rejected_before_layout(self):
        for changes in (
            {"num_stack": -1}, {"num_stack": True}, {"column_bounds": [1, "2"]},
            {"column_bounds": [0, 2]}, {"disabled": "false"}, {"action_maximize": "invalid"},
            {"fill_available_columns": "true"},
        ):
            with self.assertRaises(ValueError):
                tilemod.validate_tiling_config(config(**changes))

    def test_sparse_workspace_override_is_validated(self):
        base = {"default": config(), "outputs": {}, "workspaces": {}}
        updated = tilemod.update_working_config(base, {"workspaces": {"name": {"chat": {"num_stack": 2}}}})
        self.assertEqual(updated["workspaces"]["name"]["chat"]["num_stack"], 2)
        with self.assertRaises(ValueError):
            tilemod.update_working_config(base, {"workspaces": {"name": {"chat": {"num_stack": -1}}}})
        self.assertEqual(base["workspaces"], {})

    def test_ipc_null_ok_is_success_and_eof_is_connection_error(self):
        ipc = object.__new__(tilemod.NiriIPC)
        ipc._reader = io.StringIO('{"Ok":null}\n')
        self.assertEqual(ipc._parse_response(), (True, None))
        with self.assertRaises(ConnectionError):
            ipc._parse_response()

    def test_missing_config_on_reload_does_not_raise(self):
        with patch.object(tilemod, "notify"):
            self.assertEqual(tilemod.load_user_config(Path("/nonexistent/tilemod.json"), raise_errors=False),
                             (False, {}))


class FakeIPC:
    def __init__(self, windows=(), events=()):
        self.windows = {win["id"]: win for win in windows}
        self.events = events
        self.pending = []
        self.sent = []

    def message(self, name):
        values = {
            "Version": {"Version": "26.04"}, "Outputs": {"Outputs": {"test": MONITOR}},
            "Windows": {"Windows": list(self.windows.values())},
            "Workspaces": {"Workspaces": [{"id": 1, "output": "test", "is_focused": True},
                                         {"id": 2, "output": "test", "is_focused": False}]},
        }
        return True, values[name]

    def batch_action(self, name, **kwargs):
        self.pending.append((name, kwargs))

    def commit_batch(self):
        pending, self.pending = self.pending, []
        self.sent.extend(pending)
        return [(name, (True, "Handled")) for name, _ in pending]

    def read_event_stream(self):
        yield from self.events

    def close(self):
        pass


class EventLoopTests(unittest.TestCase):
    def test_stale_event_indices_use_fresh_layout_and_unknown_ids_are_safe(self):
        fresh = [window(1), window(2, 3), window(3, 2, focused=True)]
        events = [
            ("WorkspacesChanged", {"workspaces": [{"id": 1, "output": "test", "is_focused": True}]}),
            ("WindowsChanged", {"windows": [window(1, focused=True), window(2, 2)]}),
            ("WindowClosed", {"id": 999}),
            ("WindowFocusChanged", {"id": 999}),
            ("WindowLayoutsChanged", {"changes": [[999, {}]]}),
            ("WindowUrgencyChanged", {"id": 999, "urgent": True}),
            ("WorkspaceActivated", {"id": 999, "focused": True}),
            ("WorkspaceUrgencyChanged", {"id": 999, "urgent": True}),
            ("WindowOpenedOrChanged", {"window": window(3, 2, focused=True)}),
        ]
        stream, command = FakeIPC(events=events), FakeIPC(windows=fresh)
        with patch.object(tilemod, "NiriIPC", side_effect=[stream, command]), patch.object(tilemod, "notify"), \
             patch.dict(os.environ, {"NIRI_SOCKET": str(SCRIPT)}), redirect_stdout(io.StringIO()):
            tilemod.main(["--config_path", "/nonexistent/tilemod.json", "--delay_startup_ms", "0",
                          "--num_stack", "1000", "--column_bounds", "1", "1000", "--no_outer_stack"])
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])
        self.assertEqual(command.pending, [])

    def test_camera_does_not_touch_three_columns_or_background_workspace(self):
        for wins, workspace_id in (
            ([window(1), window(2, 2), window(3, 3, focused=True)], 1),
            ([window(1), window(2, 2), window(3, workspace=2, focused=True)], 1),
        ):
            ipc = FakeIPC(windows=wins)
            tilemod.restore_two_column_view(ipc, workspace_id, MONITOR)
            self.assertEqual(ipc.sent, [])


class StatefulIPC(FakeIPC):
    """Small layout model to check the effects of planned action sequences."""
    def commit_batch(self):
        pending = list(self.pending)
        result = super().commit_batch()
        for name, args in pending:
            if name == "FocusWindow":
                for win in self.windows.values():
                    win["is_focused"] = win["id"] == args["id"]
            elif name.startswith("ConsumeOrExpel") or name in ("MoveColumnLeft", "MoveColumnRight"):
                wid = args.get("id", tilemod.get_focused_id(self.windows))
                win = self.windows[wid]
                workspace_id = win["workspace_id"]
                tiled = tilemod.get_tiled_workspace_windows(self.windows, workspace_id)
                cols = [
                    sorted((key for key, item in tiled.items() if tilemod.get_col_index(item) == col),
                           key=lambda key: tiled[key]["layout"]["pos_in_scrolling_layout"][1])
                    for col in sorted(tilemod.get_rows_per_column(tiled))
                ]
                source = next(index for index, col in enumerate(cols) if wid in col)
                step = -1 if name.endswith("Left") else 1
                if name in ("MoveColumnLeft", "MoveColumnRight"):
                    if 0 <= source + step < len(cols):
                        cols[source + step], cols[source] = cols[source], cols[source + step]
                elif len(cols[source]) > 1:
                    cols[source].remove(wid)
                    cols.insert(source if step == -1 else source + 1, [wid])
                elif 0 <= source + step < len(cols):
                    cols[source + step].append(wid)
                    cols.pop(source)
                for col_index, col in enumerate(cols, 1):
                    for row_index, key in enumerate(col, 1):
                        self.windows[key]["layout"]["pos_in_scrolling_layout"] = [col_index, row_index]
        return result


class AvailableColumnTests(unittest.TestCase):
    def apply(self, groups, source, incoming=1, **settings):
        items, wid = [], 1
        for col, count in enumerate(groups, 1):
            for row in range(1, count + 1):
                items.append(window(wid, col, row=row))
                wid += 1
        first_new = wid
        for item in items:
            if tilemod.get_col_index(item) >= source:
                item["layout"]["pos_in_scrolling_layout"][0] += 1
        items.extend(window(key, source, row=index + 1, focused=index == 0)
                     for index, key in enumerate(range(wid, wid + incoming)))
        ipc = StatefulIPC(windows=items)
        actions = plan(items, new_id=first_new, moved=incoming > 1,
                       num_stack=2, fill_available_columns=True, **settings)
        tilemod.commit_actions(ipc, actions)
        return ipc, first_new

    def test_fourth_window_fills_other_column_on_both_sides(self):
        for groups, source in (([1, 2], 3), ([2, 1], 2)):
            ipc, new_id = self.apply(groups, source)
            rows = tilemod.get_rows_per_column(ipc.windows)
            self.assertEqual(list(rows.values()), [2, 2])
            self.assertEqual(tilemod.get_focused_id(ipc.windows), new_id)

    def test_full_columns_leave_new_column_beside_preferred_column(self):
        for source in (2, 3):
            ipc, new_id = self.apply([2, 2], source)
            self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]), source)
            self.assertEqual(moves(ipc.sent), [])

    def test_rtl_keeps_second_window_and_full_column_overflow_on_left(self):
        for groups, source in (([1], 2), ([2, 2], 2), ([2, 2], 3)):
            with self.subTest(groups=groups, source=source):
                ipc, new_id = self.apply(groups, source, right_to_left=True)
                self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]), source - 1)
                self.assertEqual(tilemod.get_focused_id(ipc.windows), new_id)
                self.assertEqual(moves(ipc.sent), [])

    def test_rtl_partial_column_merge_moves_only_remaining_column_left(self):
        ipc, new_id = self.apply([2, 1], 3, incoming=2, right_to_left=True)
        self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]), 3)
        self.assertEqual(tilemod.get_col_index(ipc.windows[new_id + 1]), 2)
        self.assertEqual(tilemod.get_col_index(ipc.windows[3]), 3)
        self.assertEqual(tilemod.get_focused_id(ipc.windows), new_id)
        self.assertEqual(sorted(tilemod.get_rows_per_column(ipc.windows).values()), [1, 2, 2])

    def test_rtl_complete_merge_does_not_move_existing_column(self):
        ipc, new_id = self.apply([1, 1], 3, right_to_left=True)
        self.assertEqual(tilemod.get_col_index(ipc.windows[1]), 1)
        self.assertEqual(tilemod.get_col_index(ipc.windows[2]), 2)
        self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]), 2)

    def test_preferred_column_wins_then_nearest_gap_with_left_tie_break(self):
        for groups, source, expected_peer in (([1, 1, 1], 3, 2),
                                              ([1, 2, 1], 3, 1),
                                              ([2, 2, 2, 1], 2, 7)):
            ipc, new_id = self.apply(groups, source)
            self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]),
                             tilemod.get_col_index(ipc.windows[expected_peer]))

    def test_whole_incoming_column_distributes_across_multiple_gaps(self):
        ipc, new_id = self.apply([1, 1], 3, incoming=2)
        self.assertEqual(sorted(tilemod.get_rows_per_column(ipc.windows).values()), [2, 2])
        self.assertNotEqual(tilemod.get_col_index(ipc.windows[new_id]),
                            tilemod.get_col_index(ipc.windows[new_id + 1]))

    def test_preserves_manually_overfilled_column(self):
        ipc, new_id = self.apply([3, 1], 2)
        self.assertEqual([ipc.windows[key]["layout"]["pos_in_scrolling_layout"] for key in (1, 2, 3)],
                         [[1, 1], [1, 2], [1, 3]])
        self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]), tilemod.get_col_index(ipc.windows[4]))

    def test_one_manually_stacked_column_gets_second_column_first(self):
        ipc, new_id = self.apply([3], 2)
        self.assertEqual(tilemod.get_col_index(ipc.windows[new_id]), 2)
        self.assertEqual(moves(ipc.sent), [])

    def test_column_bounds_and_last_only_are_respected(self):
        ipc, _ = self.apply([1, 2, 1], 3, column_bounds=[2, 2])
        self.assertEqual(moves(ipc.sent), [])
        ipc, _ = self.apply([1, 2, 1], 3, autostack_last_column_only=True)
        self.assertEqual(moves(ipc.sent), [])

    def test_fullscreen_column_is_not_a_gap(self):
        items = [window(1, width=2000, height=1200), window(2, 2),
                 window(3, 2, row=2), window(4, 3, focused=True)]
        actions = plan(items, num_stack=2, fill_available_columns=True)
        self.assertEqual(actions, [])

    def test_layout_invariants_for_varied_manual_layouts_and_column_moves(self):
        from itertools import product
        for columns in range(1, 5):
            for groups in product((1, 2, 3), repeat=columns):
                for source in range(2, columns + 2):
                    for incoming in (1, 2, 3):
                        with self.subTest(groups=groups, source=source, incoming=incoming):
                            ipc, new_id = self.apply(groups, source, incoming)
                            self.assertEqual(set(ipc.windows), set(range(1, new_id + incoming)))
                            self.assertEqual(tilemod.get_focused_id(ipc.windows), new_id)
                            old_ids = list(range(1, new_id))
                            old_cols = []
                            offset = 0
                            spare = sum(max(0, 2 - count) for count in groups) if columns >= 2 else 0
                            for count in groups:
                                peers = old_ids[offset:offset + count]
                                offset += count
                                col = tilemod.get_col_index(ipc.windows[peers[0]])
                                self.assertTrue(all(tilemod.get_col_index(ipc.windows[key]) == col for key in peers))
                                self.assertEqual([ipc.windows[key]["layout"]["pos_in_scrolling_layout"][1]
                                                  for key in peers], list(range(1, count + 1)))
                                self.assertLessEqual(sum(tilemod.get_col_index(win) == col for win in ipc.windows.values()),
                                                     max(2, count))
                                old_cols.append(col)
                            self.assertEqual(old_cols, sorted(set(old_cols)))
                            placed = sum(tilemod.get_col_index(ipc.windows[key]) in old_cols
                                         for key in range(new_id, new_id + incoming))
                            self.assertEqual(placed, min(incoming, spare))


class StatefulLayoutTests(unittest.TestCase):
    def test_whole_column_merge_preserves_all_tiles_and_capacity(self):
        for count in range(1, 5):
            for capacity in range(1, 5):
                with self.subTest(count=count, capacity=capacity):
                    incoming_ids = list(range(3, count + 3))
                    items = [window(1), window(2, 2)] + [
                        window(wid, 3, row=index + 1, focused=index == 0)
                        for index, wid in enumerate(incoming_ids)
                    ]
                    ipc = StatefulIPC(windows=items)
                    actions = plan(items, new_id=3, moved=True, num_stack=capacity + 1)
                    tilemod.commit_actions(ipc, actions)
                    target = {wid for wid, win in ipc.windows.items() if tilemod.get_col_index(win) == 2}
                    self.assertEqual(target, {2, *incoming_ids[:capacity]})
                    self.assertEqual(set(ipc.windows), {1, 2, *incoming_ids})

    def test_rtl_outer_merge_reorders_then_merges_into_outer_left_column(self):
        items = [window(1), window(2, 2), window(3, 3, focused=True)]
        ipc = StatefulIPC(windows=items)
        actions = plan(items, right_to_left=True, allow_outer_stack=True, column_bounds=[2, 2])
        tilemod.commit_actions(ipc, actions)
        self.assertEqual(tilemod.get_col_index(ipc.windows[1]), tilemod.get_col_index(ipc.windows[3]))
        self.assertNotEqual(tilemod.get_col_index(ipc.windows[1]), tilemod.get_col_index(ipc.windows[2]))
        self.assertEqual(tilemod.get_focused_id(ipc.windows), 3)

    def test_camera_restores_focus_but_respects_user_focus_change(self):
        items = [window(1), window(2, 2, focused=True), window(3, col=None)]
        ipc = StatefulIPC(windows=items)
        with patch.object(tilemod, "sleep"):
            tilemod.restore_two_column_view(ipc, 1, MONITOR)
        self.assertEqual(tilemod.get_focused_id(ipc.windows), 2)

        def user_changes_focus(_delay):
            for win in ipc.windows.values():
                win["is_focused"] = win["id"] == 3

        with patch.object(tilemod, "sleep", side_effect=user_changes_focus):
            tilemod.restore_two_column_view(ipc, 1, MONITOR)
        self.assertEqual(tilemod.get_focused_id(ipc.windows), 3)

    def test_camera_waits_for_moved_tile_to_acknowledge_half_width(self):
        ipc = StatefulIPC(windows=[
            window(1), window(2, 2, height=570),
            window(3, 2, row=2, focused=True, width=1980),
        ])
        self.assertFalse(tilemod.restore_two_column_view(ipc, 1, MONITOR))
        self.assertEqual(ipc.sent, [])
        ipc.windows[3]["layout"]["tile_size"] = [980, 570]
        with patch.object(tilemod, "sleep"):
            self.assertTrue(tilemod.restore_two_column_view(ipc, 1, MONITOR))
        self.assertEqual(tilemod.get_focused_id(ipc.windows), 3)
        self.assertEqual(ipc.sent, [("FocusWindow", {"id": 1}), ("FocusWindow", {"id": 3})])

    def test_floating_focus_does_not_change_remembered_tiling_column(self):
        ipc = StatefulIPC(windows=[window(1), window(2, 2), window(3, col=None, focused=True)])
        self.assertTrue(tilemod.restore_two_column_view(ipc, 1, MONITOR))
        self.assertEqual(ipc.sent, [])


class DeferredEventTests(unittest.TestCase):
    def test_fullscreen_exit_restores_stack_after_separate_layout_events(self):
        command = FakeIPC()

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2), window(3, 2, row=2)]}
            yield "WindowLayoutsChanged", {"changes": [[3, window(3, 3)["layout"]]]}
            yield "WindowLayoutsChanged", {"changes": [[3, window(3, 3, width=2000, height=1200)["layout"]]]}
            self.assertEqual(command.sent, [])
            command.windows = {1: window(1), 2: window(2, 2), 3: window(3, 3, focused=True)}
            yield "WindowLayoutsChanged", {"changes": [[3, window(3, 3)["layout"]]]}

        self.run_main(FakeIPC(events=events()), command)
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])

    def test_manual_unmaximize_repairs_view_and_preserves_right_focus(self):
        command = StatefulIPC(windows=[window(1), window(2, 2, focused=True)])
        events = [
            ("WindowsChanged", {"windows": [window(1), window(2, 2, focused=True, width=1980)]}),
            ("WindowLayoutsChanged", {"changes": [[2, command.windows[2]["layout"]]]}),
        ]
        with patch.object(tilemod, "sleep"):
            self.run_main(FakeIPC(events=events), command)
        self.assertEqual(command.sent, [("FocusWindow", {"id": 1}), ("FocusWindow", {"id": 2})])

    def test_manual_height_change_does_not_reposition_view(self):
        command = StatefulIPC(windows=[window(1), window(2, 2, focused=True, height=500)])
        events = [
            ("WindowsChanged", {"windows": [window(1), window(2, 2, focused=True)]}),
            ("WindowLayoutsChanged", {"changes": [[2, command.windows[2]["layout"]]]}),
        ]
        self.run_main(FakeIPC(events=events), command)
        self.assertEqual(command.sent, [])

    def test_non_following_move_waits_until_focus_can_be_restored(self):
        command = StatefulIPC(windows=[window(1), window(2, 2), window(3, 3, width=1980)])

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2), window(3, workspace=2)]}
            yield "WindowOpenedOrChanged", {"window": window(3, 3, width=1980)}
            self.assertEqual(command.sent, [])
            command.windows[2]["is_focused"] = True
            yield "WindowFocusChanged", {"id": 2}

        self.run_main(FakeIPC(events=events()), command, ["--apply_to_moved_windows"])
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])
        self.assertEqual(tilemod.get_focused_id(command.windows), 2)

    def test_floating_to_tiled_transition_stacks_once_and_ignores_title_changes(self):
        command = StatefulIPC(windows=[window(1), window(2, 2), window(3, 3, focused=True)])

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2), window(3, col=None, focused=True)]}
            yield "WindowOpenedOrChanged", {"window": window(3, 3, focused=True)}
            yield "WindowOpenedOrChanged", {"window": {**command.windows[3], "title": "changed"}}

        with patch.object(tilemod, "sleep"):
            self.run_main(FakeIPC(events=events()), command)
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])

    def test_tiled_to_floating_remaximizes_remaining_tile_and_restores_focus(self):
        command = StatefulIPC(windows=[window(1), window(2, col=None, focused=True)])
        events = [
            ("WindowsChanged", {"windows": [window(1), window(2, 2, focused=True)]}),
            ("WindowOpenedOrChanged", {"window": window(2, col=None, focused=True)}),
        ]
        self.run_main(FakeIPC(events=events), command)
        self.assertEqual(command.sent, [
            ("FocusWindow", {"id": 1}), ("MaximizeColumn", {}), ("FocusWindow", {"id": 2}),
        ])

    def test_rapid_closes_do_not_toggle_solo_maximization_repeatedly(self):
        command = StatefulIPC(windows=[window(1, focused=True)])
        events = [("WindowsChanged", {"windows": [window(1), window(2, 2), window(3, 2, row=2), window(4, 2, row=3)]})]
        events.extend(("WindowClosed", {"id": wid}) for wid in (2, 3, 4))
        self.run_main(FakeIPC(events=events), command)
        self.assertEqual(sum(name == "MaximizeColumn" for name, _ in command.sent), 1)

    def test_close_then_open_waits_for_maximize_ack_before_splitting(self):
        command = StatefulIPC(windows=[window(1, focused=True)])

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2)]}
            yield "WindowClosed", {"id": 2}
            command.windows[1]["is_focused"] = False
            command.windows[3] = window(3, 2, focused=True)
            yield "WindowOpenedOrChanged", {"window": window(3, 2, focused=True)}
            self.assertFalse(any(name == "SetColumnWidth" for name, _ in command.sent))
            command.windows[1]["layout"]["tile_size"] = [1980, 1150]
            yield "WindowLayoutsChanged", {"changes": [[1, command.windows[1]["layout"]]]}

        self.run_main(FakeIPC(events=events()), command)
        self.assertEqual(sum(name == "MaximizeColumn" for name, _ in command.sent), 1)
        self.assertEqual(sum(name == "SetColumnWidth" for name, _ in command.sent), 2)
    def run_main(self, stream, command, extra_args=()):
        with patch.object(tilemod, "NiriIPC", side_effect=[stream, command]), patch.object(tilemod, "notify"), \
             patch.dict(os.environ, {"NIRI_SOCKET": str(SCRIPT)}), redirect_stdout(io.StringIO()):
            tilemod.main(["--config_path", "/nonexistent/tilemod.json", "--delay_startup_ms", "0",
                          "--num_stack", "1000", "--column_bounds", "1", "1000", "--no_outer_stack", *extra_args])

    def test_duplicate_snapshot_waits_for_layout_event(self):
        command = FakeIPC(windows=[window(1), window(2, 2), window(3, 2, focused=True)])

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2)]}
            yield "WindowOpenedOrChanged", {"window": window(3, 2, focused=True)}
            self.assertEqual(command.sent, [])
            command.windows[2]["layout"]["pos_in_scrolling_layout"] = [3, 1]
            yield "WindowLayoutsChanged", {"changes": [[2, command.windows[2]["layout"]]]}

        self.run_main(FakeIPC(events=events()), command)
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])

    def test_pending_window_closed_before_layout_update_is_discarded(self):
        command = FakeIPC(windows=[window(1), window(2, 2), window(3, 2, focused=True)])

        def events():
            yield "WindowsChanged", {"windows": [window(1, focused=True), window(2, 2)]}
            yield "WindowOpenedOrChanged", {"window": window(3, 2, focused=True)}
            del command.windows[3]
            command.windows[1]["is_focused"] = True
            yield "WindowClosed", {"id": 3}
            yield "WindowLayoutsChanged", {"changes": []}

        self.run_main(FakeIPC(events=events()), command)
        self.assertEqual(command.sent, [])

    def test_move_repairs_source_workspace_without_waiting_for_activation(self):
        command = FakeIPC(windows=[window(1, workspace=2), window(2), window(3, 2),
                                   window(4, 3, focused=True)])

        def events():
            yield "WindowsChanged", {"windows": [
                window(1, workspace=2), window(2), window(3, 2), window(4, workspace=2),
            ]}
            yield "WindowOpenedOrChanged", {"window": window(4, 3, focused=True)}

        self.run_main(FakeIPC(events=events()), command, ["--apply_to_moved_windows"])
        self.assertIn(("MaximizeColumn", {}), command.sent)
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 4)])

    def test_right_column_move_repairs_view_after_delayed_resize(self):
        command = StatefulIPC(windows=[
            window(1), window(2, 2), window(3, 3, focused=True, width=1980),
        ])

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2), window(3, workspace=2)]}
            yield "WindowOpenedOrChanged", {"window": window(3, 3, focused=True, width=1980)}
            self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])
            self.assertFalse(any(name == "FocusWindow" for name, _ in command.sent))
            command.windows[3]["layout"]["tile_size"] = [980, 570]
            command.windows[2]["layout"]["tile_size"] = [980, 570]
            yield "WindowLayoutsChanged", {"changes": [
                [wid, command.windows[wid]["layout"]] for wid in (2, 3)
            ]}

        with patch.object(tilemod, "sleep"):
            self.run_main(FakeIPC(events=events()), command, ["--apply_to_moved_windows"])
        self.assertEqual(command.sent[-2:], [("FocusWindow", {"id": 1}), ("FocusWindow", {"id": 3})])
        self.assertEqual(tilemod.get_focused_id(command.windows), 3)

    def test_pending_camera_repair_expires_without_changing_wide_columns(self):
        command = StatefulIPC(windows=[
            window(1), window(2, 2), window(3, 3, focused=True, width=1980),
        ])
        clock = [0.0]

        def events():
            yield "WindowsChanged", {"windows": [window(1), window(2, 2), window(3, workspace=2)]}
            yield "WindowOpenedOrChanged", {"window": window(3, 3, focused=True, width=1980)}
            clock[0] = 2.0
            command.windows[3]["layout"]["tile_size"] = [980, 570]
            yield "WindowLayoutsChanged", {"changes": [[3, command.windows[3]["layout"]]]}

        with patch.object(tilemod, "perf_counter", side_effect=lambda: clock[0]):
            self.run_main(FakeIPC(events=events()), command, ["--apply_to_moved_windows"])
        self.assertFalse(any(name == "FocusWindow" for name, _ in command.sent))


    def test_invalid_reload_retains_previous_settings(self):
        import json
        import tempfile

        command = FakeIPC(windows=[window(1), window(2, 3), window(3, 2, focused=True)])
        with tempfile.TemporaryDirectory() as directory:
            config_path = Path(directory) / "tilemod.json"
            config_path.write_text(json.dumps({"default": {"num_stack": 1000, "column_bounds": [1, 1000]}}))
            initial_time = config_path.stat().st_mtime

            def events():
                yield "WindowsChanged", {"windows": [window(1), window(2, 2)]}
                config_path.write_text(json.dumps({"default": {"disabled": "invalid"}}))
                os.utime(config_path, (initial_time + 1, initial_time + 1))
                yield "OverviewOpenedOrClosed", {"is_open": True}
                yield "WindowOpenedOrChanged", {"window": window(3, 2, focused=True)}

            with patch.object(tilemod, "NiriIPC", side_effect=[FakeIPC(events=events()), command]), \
                 patch.object(tilemod, "notify") as notify, \
                 patch.dict(os.environ, {"NIRI_SOCKET": str(SCRIPT)}), redirect_stdout(io.StringIO()):
                tilemod.main(["--config_path", str(config_path), "--delay_startup_ms", "0", "--no_outer_stack"])
            self.assertTrue(any("keeping previous settings" in call.args[0] for call in notify.call_args_list))
        self.assertEqual(moves(command.sent), [("ConsumeOrExpelWindowLeft", 3)])

    def test_partial_ipc_setup_failure_closes_first_connection(self):
        stream = FakeIPC()
        with patch.object(tilemod, "NiriIPC", side_effect=[stream, ConnectionError("test disconnect")]), \
             patch.object(stream, "close") as close, patch.object(tilemod, "notify"), \
             patch.dict(os.environ, {"NIRI_SOCKET": str(SCRIPT)}), redirect_stdout(io.StringIO()):
            with self.assertRaises(ConnectionError):
                tilemod.main(["--config_path", "/nonexistent/tilemod.json", "--delay_startup_ms", "0"])
        close.assert_called_once()


if __name__ == "__main__":
    unittest.main()
