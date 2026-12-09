#!/usr/bin/env python3
# -*- coding: utf-8 -*-


# ---------------------------------------------------------------------------------------------------------------------
# %% Imports

import argparse
import json
import os
import subprocess

from pathlib import Path
from time import sleep, perf_counter
from socket import socket, AF_UNIX, SOCK_STREAM
from signal import signal, SIGTERM
from enum import Enum

# Potentially missing lib (requires python v3.11+, but v3.10 is still considered supported!)
HAS_TOML_LIB = True
try:
    import tomllib
except ImportError:
    HAS_TOML_LIB = False


# ---------------------------------------------------------------------------------------------------------------------
# %% Args

def build_parser():
    # Define script arguments
    parser = argparse.ArgumentParser(
        description="Script which makes niri tile windows up to a certain stack height, for a given range of columns",
    )
    parser.add_argument(
        "-cfg",
        "--config_path",
        type=str,
        default="~/.config/niri/tilemod_config.toml",
        help="Path to .json or .toml config file (default: '~/.config/niri/tilemod_config.toml')",
    )
    parser.add_argument(
        "-n",
        "--num_stack",
        default=2,
        type=int,
        help="Number of windows to stack in columns (default 2). Use 0 or 1 to disable stacking",
    )
    parser.add_argument(
        "-b",
        "--column_bounds",
        nargs=2,
        default=[2, 2],
        type=int,
        metavar="column-index",
        help="Column start/end range where tiling should occur (default: 2 2), niri indexing starts at 1",
    )
    parser.add_argument(
        "-rtl",
        "--right_to_left",
        action="store_true",
        help="Open windows in right-to-left order",
    )
    parser.add_argument(
        "-m",
        "--apply_to_moved_windows",
        action="store_true",
        help="When a window is moved into another workspace, treat it as a newly spawned window",
    )
    parser.add_argument(
        "--fill_available_columns",
        action="store_true",
        help="Fill the nearest column with spare rows when the preferred column is full",
    )
    parser.add_argument(
        "--autostack_last_column_only",
        action="store_true",
        help="Only enable auto-stacking when the new window is opened in the last-most column",
    )
    parser.add_argument(
        "--autostack_into_row_gaps",
        nargs="?",  # 0 or 1 arg
        default=False,
        const=True,
        choices=["strict"],
        metavar="'strict' : optional",
        help="If set, windows can auto-stack into columns that are not full height (e.g. to fill gaps). Include 'strict' to only stack windows that would fit the gap",
    )
    parser.add_argument(
        "--action_maximize",
        type=str,
        default="MaximizeColumn",
        choices=["MaximizeColumn", "MaximizeWindowToEdges", "FullscreenWindow"],
        help="Set which maximization action to use (default: MaximizeColumn)",
    )
    parser.add_argument(
        "--no_outer_stack",
        action="store_true",
        help="Disable auto-stacking to the right if column is available (or left, when RTL is enabled)",
    )
    parser.add_argument(
        "--no_maximize_solos",
        action="store_true",
        help="Disable auto-maximize of first window opened on a workspace",
    )
    parser.add_argument(
        "--no_maximize_on_close",
        action="store_true",
        help="Disable re-maximize when only one window remains",
    )
    parser.add_argument(
        "--no_collapse_on_open",
        action="store_true",
        help="Disable collapse of solo maximized window when opening a second window",
    )
    parser.add_argument(
        "--no_config_reload",
        action="store_true",
        help="Disable ability to reload tiling config by opening the overview",
    )
    parser.add_argument(
        "-d",
        "--delay_startup_ms",
        default=250,
        type=int,
        help="Number of milliseconds to delay before listening to niri IPC (default: 250)",
    )
    parser.add_argument("-k", "--config_printout", action="store_true", help="Print out the active config (in terminal)")
    parser.add_argument("--notify_unexpected", action="store_true", help="Enable notifications for unexpected behavior")

    return parser


NOTIFY_UNEXPECTED = False
DEBUG = os.environ.get("NIRI_TILEMOD_DEBUG") == "1"

# ---------------------------------------------------------------------------------------------------------------------
# %% Classes


class NiriIPC:
    """Helper used to read/write from niri IPC"""

    def __init__(self, socket_path: str, buffer_size: int = 4096):
        niri_socket = socket(AF_UNIX, SOCK_STREAM)
        niri_socket.connect(socket_path)

        self._writer = niri_socket.makefile("w", buffering=buffer_size)
        self._reader = niri_socket.makefile("r", buffering=buffer_size, newline="\n")
        self._socket = niri_socket
        self._batched_actions_list = []
        self._batched_action_names = []

    def _parse_response(self) -> tuple[bool, dict | str]:

        # Parse 'Ok' response
        resp_str = self._reader.readline()
        if not resp_str:
            raise ConnectionError("niri IPC connection closed")
        resp_dict = json.loads(resp_str)
        resp_data = resp_dict.get("Ok")
        is_ok = "Ok" in resp_dict
        if is_ok:
            return is_ok, resp_data

        # Handle 'Err' response
        resp_data = resp_dict.get("Err", None)
        return is_ok, resp_data

    def batch_action(self, action: str, **kwargs):
        """Queue up an action, without executing immediately. Use .commit_batch() to execute"""
        action_json_str = json.dumps({"Action": {action: kwargs}}, indent=None, separators=(",", ":"))
        self._batched_actions_list.append(action_json_str)
        self._batched_action_names.append(action)
        return self

    def commit_batch(self) -> list[tuple[str, tuple[bool, dict | str]]]:

        # Bail if no actions have been batched
        num_actions = len(self._batched_actions_list)
        if num_actions == 0:
            return []

        # Write single (batched) action string
        batched_action_str = "\n".join(self._batched_actions_list)
        batched_names = self._batched_action_names
        self._batched_actions_list = []
        self._batched_action_names = []
        self._writer.write(batched_action_str)
        self._writer.write("\n")
        self._writer.flush()

        # Read response for each batch item
        return [(name, self._parse_response()) for name in batched_names]

    def message(self, message: str) -> tuple[bool, dict | str]:
        self._writer.write(json.dumps(message) + "\n")
        self._writer.flush()
        return self._parse_response()

    def close(self):
        self._writer.close()
        self._reader.close()
        self._socket.close()

    def read_event_stream(self):

        # Try to request event stream
        ok_stream, evt_resp = self.message("EventStream")
        if not ok_stream:
            raise ConnectionError(f"Error starting EventStream\n{evt_resp}")

        # Read responses (delimited by '\n')
        self._writer.close()
        for evt_message_str in self._reader:
            try:
                msg_dict = json.loads(evt_message_str)
            except json.JSONDecodeError:
                if NOTIFY_UNEXPECTED:
                    notify("Error parsing event stream JSON\n(likely closed/EOF)")
                break
            if not isinstance(msg_dict, dict) or len(msg_dict) != 1:
                continue
            evt_name = next(iter(msg_dict))
            evt_data = msg_dict.get(evt_name, {})
            yield evt_name, evt_data

        raise ConnectionError("niri event stream closed")


class WindowSizeState(Enum):
    NOT_MAXIMIZED = 0
    MAX_COLUMN = 1
    MAX_TO_EDGES = 2
    FULLSCREEN = 3


# ---------------------------------------------------------------------------------------------------------------------
# %% Helpers


def get_tiling_config(tiling_configs_dict: dict, workspace_dict: dict, outputs_dict: dict) -> tuple[str, dict]:
    """Helper used to select tiling config. Checks workspace properties before monitor properties!"""

    # Get workspace/monitor-specific config
    match_key, augment_cfg = None, {}
    for section_key, section_properties_dict in (("workspaces", workspace_dict), ("outputs", outputs_dict)):
        for prop_name, property_entries in tiling_configs_dict[section_key].items():
            if prop_name not in section_properties_dict.keys():
                continue
            curr_prop_value = str(section_properties_dict[prop_name])
            if curr_prop_value in property_entries:
                augment_cfg = property_entries[curr_prop_value]
                match_key = f"{section_key}.{prop_name}.{curr_prop_value}"
                break

        # Break outer loop (e.g. if we find a workspace match first, ignore monitor match)
        if match_key is not None:
            break

    # Fill in missing match key
    if match_key is None:
        match_key = "default"

    # Return specific tiling config
    default_cfg = tiling_configs_dict["default"]
    return match_key, {**default_cfg, **augment_cfg}


def load_user_config(config_path: Path, has_tomllib: bool = False, raise_errors: bool = True) -> tuple[bool, dict]:
    """Helper used to load .toml or .json config file, with basic error handling"""

    # Initilize outputs
    ok_config, loaded_config = False, {}

    config_file_ext = config_path.suffix.lower()
    if config_file_ext == ".toml":
        if not has_tomllib:
            notify("Error, no support for .toml config\n(requires python 3.11+)")
            if raise_errors:
                raise ModuleNotFoundError("No support for .toml file (requires python 3.11+). Please use .json instead")
            return False, {}
        try:
            with open(config_path, "rb") as in_file:
                loaded_config = tomllib.load(in_file)
            ok_config = True
        except (OSError, tomllib.TOMLDecodeError) as err:
            notify("Error parsing toml config!\nRun in terminal to see more details")
            if raise_errors:
                raise err

    elif config_file_ext == ".json":
        try:
            with open(config_path, "r") as in_file:
                loaded_config = json.load(in_file)
            ok_config = True
        except (OSError, json.JSONDecodeError) as err:
            notify("Error parsing json config!\nRun in terminal to see more details")
            if raise_errors:
                raise err

    if not ok_config and config_file_ext not in (".toml", ".json"):
        if raise_errors:
            raise ValueError("Config file must use .toml or .json")
    return ok_config, loaded_config


def update_working_config(base_config: dict[str, dict], update_config: dict[str, dict]) -> dict[str, dict]:
    """Helper used to update a base config with (potentially sparse) update data"""
    if not isinstance(update_config, dict):
        raise ValueError("Config must be a table/object")
    new_config_dict = {}
    for key in base_config:
        section = update_config.get(key, {})
        if not isinstance(section, dict):
            raise ValueError(f"{key} must be a table/object")
        new_config_dict[key] = {**base_config[key], **section}
    default = new_config_dict["default"]
    validate_tiling_config(default)
    for section in ("outputs", "workspaces"):
        for prop, entries in new_config_dict[section].items():
            if not isinstance(entries, dict):
                raise ValueError(f"{section}.{prop} must be a table/object")
            for value, override in entries.items():
                if not isinstance(override, dict):
                    raise ValueError(f"{section}.{prop}.{value} must be a table/object")
                validate_tiling_config({**default, **override})
    return new_config_dict


def notify(message: str, timeout_ms: int | None = None) -> None:
    notify_title = f"{Path(__file__).name}"
    try:
        subprocess.run(["notify-send", notify_title, message, *([] if timeout_ms is None else ["-t", str(timeout_ms)])], check=False)
    except OSError:
        print(f"{notify_title}: {message}", flush=True)
    return


def get_tiled_workspace_windows(multi_window_dict: dict[int, dict], workspace_id: int) -> dict[int, dict]:
    """
    Instead of checking the 'is_floating' state to determine if a window is tiled,
    we check that it has valid column/row indexing, which should generalize better for edge cases
    See: https://github.com/heyoeyo/niri_tweaks/issues/18
    """
    is_tiled_in_wspace = lambda win_info: (
        (win_info["workspace_id"] == workspace_id) and (win_info["layout"]["pos_in_scrolling_layout"] is not None)
    )
    return {win_id: win_info for win_id, win_info in multi_window_dict.items() if is_tiled_in_wspace(win_info)}


def get_focused_id(multi_info_dict: dict[int, dict]) -> int | None:
    focused_id = None
    for data in multi_info_dict.values():
        if data["is_focused"]:
            focused_id = data["id"]
            break
    return focused_id


def get_missing_size_state(
    single_window_dict: dict,
    monitor_info: dict,
    max_w_threshold: float = 0.8,
) -> WindowSizeState:
    """Helper used to guess at missing maximization/fullscreen window state"""

    monitor_w = monitor_info["logical"]["width"]
    monitor_h = monitor_info["logical"]["height"]
    win_w_px, win_h_px = single_window_dict["layout"]["tile_size"]
    gap_w, gap_h = (monitor_w - int(win_w_px)), (monitor_h - int(win_h_px))

    win_state = WindowSizeState.NOT_MAXIMIZED
    if (abs(gap_w) < 5) and (abs(gap_h) < 5):
        win_state = WindowSizeState.FULLSCREEN
    elif (abs(gap_w) < 5) or (abs(gap_h) < 5):
        win_state = WindowSizeState.MAX_TO_EDGES
    elif (win_w_px / monitor_w) > max_w_threshold:
        win_state = WindowSizeState.MAX_COLUMN

    return win_state


def get_rows_per_column(multi_window_dict: dict[int, dict]) -> dict[int, int]:
    """Assumes tiled windows only! Gets rows per column as a dictionary, format: {column_index: row_count}"""

    col_count_per_idx = {}
    for win_info in multi_window_dict.values():
        col_idx = win_info["layout"]["pos_in_scrolling_layout"][0]
        if col_idx not in col_count_per_idx.keys():
            col_count_per_idx[col_idx] = 0
        col_count_per_idx[col_idx] += 1

    return col_count_per_idx


def get_col_index(single_window_dict: dict) -> int:
    """Helper used to simplify access to column x-index. Assumes a tiled window!"""
    return single_window_dict["layout"]["pos_in_scrolling_layout"][0]


def get_column_widths(tiled_windows: dict[int, dict]) -> dict[int, float]:
    """Use the widest tile because client resize acknowledgements can lag."""
    widths = {}
    for win in tiled_windows.values():
        col = get_col_index(win)
        widths[col] = max(widths.get(col, 0), win["layout"]["tile_size"][0])
    return widths


def sigterm_to_interrupt(signum, frame):
    raise InterruptedError


def validate_tiling_config(config: dict) -> None:
    """Reject invalid settings before any layout actions can be queued."""
    if not isinstance(config["num_stack"], int) or isinstance(config["num_stack"], bool) or config["num_stack"] < 0:
        raise ValueError("num_stack must be a non-negative integer")
    bounds = config["column_bounds"]
    if (
        not isinstance(bounds, list) or len(bounds) != 2
        or any(type(value) is not int or value < 1 for value in bounds)
    ):
        raise ValueError("column_bounds must contain two positive integers")
    if config["action_maximize"] not in ("MaximizeColumn", "MaximizeWindowToEdges", "FullscreenWindow"):
        raise ValueError("Invalid action_maximize")
    gap_mode = config["autostack_into_row_gaps"]
    if gap_mode is not False and gap_mode is not True and gap_mode != "strict":
        raise ValueError("autostack_into_row_gaps must be true, false, or 'strict'")
    for key in (
        "maximize_solos_on_open", "maximize_solos_on_close", "collapse_solos_on_open",
        "allow_outer_stack", "apply_to_moved_windows", "autostack_last_column_only",
        "right_to_left", "disabled", "fill_available_columns",
    ):
        if type(config.get(key, False)) is not bool:
            raise ValueError(f"{key} must be a boolean")


def plan_available_stacks(tiled, incoming, config, monitor):
    """Fill spare rows without moving existing columns relative to each other.

    Model each expulsion/consumption so a whole column move can distribute its
    tiles across several gaps. Only incoming tiles may leave their current column.
    """
    columns = [
        sorted((wid for wid in tiled if get_col_index(tiled[wid]) == col),
               key=lambda wid: tiled[wid]["layout"]["pos_in_scrolling_layout"][1])
        for col in sorted(get_rows_per_column(tiled))
    ]
    ordered = sorted(incoming, key=lambda wid: tiled[wid]["layout"]["pos_in_scrolling_layout"][1])
    source = next(col for col in columns if ordered[0] in col)
    existing = [col for col in columns if col is not source]
    if len(existing) < 2 or config["num_stack"] < 2:
        return [], set()
    source_index = columns.index(source)
    if config["autostack_last_column_only"] and source_index != (1 if config["right_to_left"] else len(columns) - 1):
        return [], set()
    preferred = columns[max(0, source_index - 1)]
    if preferred is source:
        preferred = existing[0]
    start, end = sorted(config["column_bounds"])
    eligible = [col for index, col in enumerate(existing, 1)
                if start <= (len(existing) - index + 1 if config["right_to_left"] else index) <= end
                and all(get_missing_size_state(tiled[wid], monitor) != WindowSizeState.FULLSCREEN for wid in col)]
    actions, merged = [], set()
    for wid in ordered:
        available = [col for col in eligible if len(col) < config["num_stack"]]
        if not available:
            break
        target = min(available, key=lambda col: (abs(existing.index(col) - existing.index(preferred)), existing.index(col)))
        source = next(col for col in columns if wid in col)
        if get_missing_size_state(tiled[wid], monitor) == WindowSizeState.MAX_TO_EDGES:
            actions.append(("MaximizeWindowToEdges", {"id": wid}))
        if len(source) > 1:
            actions.append(("ConsumeOrExpelWindowRight", {"id": wid}))
            source.remove(wid)
            detached = [wid]
            columns.insert(columns.index(source) + 1, detached)
            source = detached
        # Put just this incoming column immediately to the right of its target.
        # Removing it shifts target indices when it started on the left.
        source_index, target_index = columns.index(source), columns.index(target)
        desired_index = target_index + (source_index > target_index)
        distance = desired_index - source_index
        if distance:
            actions.append(("FocusWindow", {"id": wid}))
            actions.extend(("MoveColumnRight" if distance > 0 else "MoveColumnLeft", {})
                           for _ in range(abs(distance)))
            columns.remove(source)
            columns.insert(desired_index, source)
        actions.append(("ConsumeOrExpelWindowLeft", {"id": wid}))
        target.append(wid)
        columns.remove(source)
        merged.add(wid)
    return actions, merged


def plan_window_open(
    window_id: int,
    windows: dict[int, dict],
    previous_windows: dict[int, dict],
    config: dict,
    monitor: dict,
    is_moved: bool,
) -> list[tuple[str, dict]]:
    """Plan against a fresh Windows response, never provisional event positions."""
    actions = []
    new_window = windows.get(window_id)
    if new_window is None or config["disabled"] or (is_moved and not config["apply_to_moved_windows"]):
        return actions
    workspace_id = new_window["workspace_id"]
    tiled = get_tiled_workspace_windows(windows, workspace_id)
    if workspace_id is None or window_id not in tiled:
        return actions
    focused_id = get_focused_id(windows)
    # Column actions need focus. Do not switch away from an empty/locked workspace
    # when there is no window to restore afterwards.
    if focused_id is None:
        return actions
    state = get_missing_size_state(new_window, monitor)
    if state == WindowSizeState.FULLSCREEN or (not is_moved and state != WindowSizeState.NOT_MAXIMIZED):
        return actions

    def act(name, **kwargs):
        actions.append((name, kwargs))

    def focus(window_id):
        act("FocusWindow", id=window_id)

    def half_width(window_id, size_state):
        focus(window_id)
        if size_state == WindowSizeState.MAX_TO_EDGES:
            act("MaximizeWindowToEdges", id=window_id)
        act("SetColumnWidth", change={"SetProportion": 50.0})

    if len(tiled) == 1:
        if config["maximize_solos_on_open"] and state == WindowSizeState.NOT_MAXIMIZED:
            focus(window_id)
            act(config["action_maximize"])
    else:
        source_col = get_col_index(new_window)
        source = {wid: win for wid, win in tiled.items() if get_col_index(win) == source_col}
        if is_moved:
            incoming = {
                wid: win for wid, win in source.items()
                if wid == window_id or previous_windows.get(wid, {}).get("workspace_id") != workspace_id
            }
        else:
            incoming = {window_id: new_window}
        # It already belongs to a destination column (e.g. a later event from
        # a column move we have handled, or a rule opening in an existing column).
        if len(source) != len(incoming):
            return actions
        if any(get_missing_size_state(win, monitor) == WindowSizeState.FULLSCREEN for win in incoming.values()):
            return actions
        others = {wid: win for wid, win in tiled.items() if wid not in incoming}
        rows = get_rows_per_column(others)
        target_col = None
        capacity = 0
        fill_available = config.get("fill_available_columns", False)
        if fill_available:
            stack_actions, merged = plan_available_stacks(tiled, incoming, config, monitor)
            actions.extend(stack_actions)
            # A moved maximized tile left in its own column still needs a normal
            # width. Merged tiles inherit their destination column width.
            remaining = [wid for wid in incoming if wid not in merged]
            if is_moved and remaining:
                remaining_id = remaining[0]
                remaining_state = get_missing_size_state(tiled[remaining_id], monitor)
                if remaining_state in (WindowSizeState.MAX_COLUMN, WindowSizeState.MAX_TO_EDGES):
                    half_width(remaining_id, remaining_state)
            if remaining and config["right_to_left"]:
                # Merged tiles are gone, but the remaining source column still
                # follows its preferred neighbor. Preserve RTL insertion order.
                focus(remaining[0])
                act("MoveColumnLeft")

        # Leave space for the second column, even when the first is stacked.
        allow_stack = len(rows) >= 2
        if config["autostack_last_column_only"]:
            allow_stack &= source_col == (2 if config["right_to_left"] else max(rows, default=0) + 1)
        candidates = [source_col - 1]
        if config["allow_outer_stack"]:
            candidates.append(source_col - 2 if config["right_to_left"] else source_col + 1)
        start, end = sorted(config["column_bounds"])
        for col in candidates if allow_stack and not fill_available else ():
            if col not in rows:
                continue
            # Bounds refer to existing columns before insertion of the new one.
            logical_col = col - (col > source_col)
            if config["right_to_left"]:
                logical_col = len(rows) - logical_col + 1
            if not start <= logical_col <= end:
                continue
            available = max(0, config["num_stack"] - rows[col])
            if available == 0 and config["autostack_into_row_gaps"] and rows[col] == 1 and len(incoming) == 1:
                height = sum(win["layout"]["tile_size"][1] for win in others.values() if get_col_index(win) == col)
                monitor_height = monitor["logical"]["height"]
                if config["autostack_into_row_gaps"] == "strict":
                    fits = height + new_window["layout"]["tile_size"][1] <= monitor_height
                else:
                    fits = height < monitor_height * 0.8
                available = int(fits)
            if available:
                target_col, capacity = col, available
                break

        if target_col is not None:
            if target_col == source_col - 2:
                # In RTL mode the outer neighbor is beyond the focused column.
                # Move the incoming column left once before consuming its tiles.
                focus(window_id)
                act("MoveColumnLeft")
            direction = "ConsumeOrExpelWindowLeft" if target_col < source_col else "ConsumeOrExpelWindowRight"
            ordered = sorted(incoming, key=lambda wid: (incoming[wid]["layout"]["pos_in_scrolling_layout"][1], wid))
            remaining = len(source)
            for wid in ordered[:capacity]:
                if get_missing_size_state(incoming[wid], monitor) == WindowSizeState.MAX_TO_EDGES:
                    act("MaximizeWindowToEdges", id=wid)
                # A tile in a multi-window column must first be expelled, then
                # consumed into its neighbor. Explicit IDs also support right merges.
                for _ in range(2 if remaining > 1 else 1):
                    act(direction, id=wid)
                remaining -= 1
        elif not fill_available:
            if others and is_moved and state in (WindowSizeState.MAX_COLUMN, WindowSizeState.MAX_TO_EDGES):
                half_width(window_id, state)
            if config["right_to_left"]:
                focus(window_id)
                act("MoveColumnLeft")

        if len(rows) == 1 and config["collapse_solos_on_open"]:
            other_id = next(iter(others))
            other_state = get_missing_size_state(others[other_id], monitor)
            if other_state in (WindowSizeState.MAX_COLUMN, WindowSizeState.MAX_TO_EDGES):
                # A fixed 50% width is deterministic; toggling maximization could
                # restore a stale custom width rather than the intended half.
                half_width(other_id, other_state)
                half_width(window_id, WindowSizeState.NOT_MAXIMIZED)

    if any(name == "FocusWindow" for name, _ in actions):
        focus(focused_id)
    return actions


def plan_solo_after_removal(
    workspace_id: int,
    windows: dict[int, dict],
    config: dict,
    monitor: dict,
) -> list[tuple[str, dict]]:
    if config["disabled"] or not config["maximize_solos_on_close"]:
        return []
    tiled = get_tiled_workspace_windows(windows, workspace_id)
    focused_id = get_focused_id(windows)
    if len(tiled) != 1 or focused_id is None:
        return []
    solo_id, solo = next(iter(tiled.items()))
    if get_missing_size_state(solo, monitor) != WindowSizeState.NOT_MAXIMIZED:
        return []
    actions = [("FocusWindow", {"id": solo_id}), (config["action_maximize"], {})]
    if focused_id != solo_id:
        actions.append(("FocusWindow", {"id": focused_id}))
    return actions


def commit_actions(niri: NiriIPC, actions: list[tuple[str, dict]]) -> bool:
    if DEBUG and actions:
        print(f"[dbg] actions={actions}", flush=True)

    def flush():
        responses = niri.commit_batch()
        for name, (ok, message) in responses:
            if not ok:
                print(f"Action error: {name}: {message}", flush=True)
                notify(f"Action error: {name}\n{message}")
        return all(ok for _, (ok, _) in responses)

    for name, kwargs in actions:
        if name == "FocusWindow":
            if not flush():
                return False
            niri.batch_action(name, **kwargs)
            # Size/column commands act on focus. A disappeared target must not
            # cause those commands to run against an unrelated focused window.
            if not flush():
                return False
        else:
            niri.batch_action(name, **kwargs)
    return flush()


def read_windows(niri: NiriIPC) -> dict[int, dict]:
    ok, response = niri.message("Windows")
    if not ok:
        raise ConnectionError(f"Error getting windows: {response}")
    return {win["id"]: win for win in response["Windows"]}


def restore_two_column_view(niri: NiriIPC, workspace_id: int, monitor: dict) -> bool:
    """Return False while workspace activation or client resizing is still pending."""
    windows = read_windows(niri)
    focused_id = get_focused_id(windows)
    if focused_id is None or windows[focused_id]["workspace_id"] != workspace_id:
        return False
    tiled = get_tiled_workspace_windows(windows, workspace_id)
    if focused_id not in tiled:
        # Focusing a tile here would change niri's remembered tiling column even
        # after restoring floating focus, changing the later float-to-tile target.
        return True
    widths = get_column_widths(tiled)
    if len(widths) != 2:
        return True
    if sum(widths.values()) > monitor["logical"]["width"]:
        # A moved tile can still report its previous full width after consumption.
        # Retry on WindowLayoutsChanged once the client acknowledges its new size.
        return False
    first_id = min(tiled, key=lambda wid: (get_col_index(tiled[wid]), wid))
    if first_id == focused_id:
        return True
    if not commit_actions(niri, [("FocusWindow", {"id": first_id})]):
        return True
    sleep(0.02)
    # A real focus change during the camera adjustment takes precedence.
    if get_focused_id(read_windows(niri)) == first_id:
        commit_actions(niri, [("FocusWindow", {"id": focused_id})])
    return True


class FullscreenStacks:
    """Remember stacks across niri's separate expulsion and fullscreen events."""

    def __init__(self):
        self.origins = {}

    def observe(self, before, windows, location_config):
        now = perf_counter()
        for wid, win in windows.items():
            pos = win["layout"]["pos_in_scrolling_layout"]
            if pos is None or win.get("is_floating"):
                self.origins.pop(wid, None)
                continue
            location = location_config(win["workspace_id"])
            if location is None or location[0]["disabled"]:
                self.origins.pop(wid, None)
                continue
            origin = self.origins.get(wid)
            current = get_tiled_workspace_windows(windows, win["workspace_id"])
            solo = sum(get_col_index(item) == pos[0] for item in current.values()) == 1
            if origin is not None and (
                origin["workspace"] != win["workspace_id"]
                or (not origin["fullscreen"] and now >= origin["deadline"])
                or (not origin["fullscreen"] and not solo)
            ):
                self.origins.pop(wid, None)
                origin = None
            old = before.get(wid)
            if origin is None and old is not None and old["workspace_id"] == win["workspace_id"]:
                old_pos = old["layout"]["pos_in_scrolling_layout"]
                if old_pos is not None and old_pos != pos and not old.get("is_floating"):
                    old_tiled = get_tiled_workspace_windows(before, win["workspace_id"])
                    positions = [tuple(item["layout"]["pos_in_scrolling_layout"]) for item in old_tiled.values()]
                    if len(set(positions)) != len(positions):
                        continue
                    peers = sorted(
                        (key for key, item in old_tiled.items()
                         if get_col_index(item) == old_pos[0]),
                        key=lambda key: before[key]["layout"]["pos_in_scrolling_layout"][1],
                    )
                    if len(peers) > 1 and solo:
                        origin = {"workspace": win["workspace_id"], "order": peers,
                                  "fullscreen": False, "deadline": now + 1.0}
                        self.origins[wid] = origin
            if origin is not None and get_missing_size_state(win, location[1]) == WindowSizeState.FULLSCREEN:
                origin["fullscreen"] = True
        for wid in self.origins.keys() - windows.keys():
            self.origins.pop(wid, None)

    def plan_restore(self, wid, windows, monitor):
        origin = self.origins.get(wid)
        if origin is None or not origin["fullscreen"]:
            return []
        win = windows.get(wid)
        if win is None or win["workspace_id"] != origin["workspace"] or win.get("is_floating"):
            return []
        tiled = get_tiled_workspace_windows(windows, origin["workspace"])
        if wid not in tiled or get_missing_size_state(win, monitor) == WindowSizeState.FULLSCREEN:
            return []
        source_col = get_col_index(win)
        if sum(get_col_index(item) == source_col for item in tiled.values()) != 1:
            return []
        peers = [key for key in origin["order"] if key != wid and key in tiled]
        if not peers:
            return []
        target_col = get_col_index(tiled[peers[0]])
        # A moved/rearranged stack takes precedence over its old fullscreen origin.
        if source_col != target_col + 1 or any(get_col_index(tiled[key]) != target_col for key in peers):
            return []
        destination = sorted(
            (key for key in tiled if get_col_index(tiled[key]) == target_col),
            key=lambda key: tiled[key]["layout"]["pos_in_scrolling_layout"][1],
        )
        if [key for key in destination if key in peers] != peers:
            return []
        if any(get_missing_size_state(tiled[key], monitor) == WindowSizeState.FULLSCREEN for key in destination):
            return []
        focused_id = get_focused_id(windows)
        if focused_id is None:
            return []
        later = origin["order"][origin["order"].index(wid) + 1:]
        insertion = next((index for index, key in enumerate(destination) if key in later), len(destination))
        actions = [("FocusWindow", {"id": wid}), ("ConsumeOrExpelWindowLeft", {"id": wid})]
        actions.extend(("MoveWindowUp", {}) for _ in range(len(destination) - insertion))
        if focused_id != wid:
            actions.append(("FocusWindow", {"id": focused_id}))
        return actions


def main(argv=None):
    global NOTIFY_UNEXPECTED, DEBUG
    # Get script configs
    args = build_parser().parse_args(argv)
    ARG_CONFIG_PATH = Path(args.config_path).expanduser()
    ARG_NUM_STACK = args.num_stack
    ARG_COLUMN_TILING_BOUNDS = args.column_bounds
    ARG_ALLOW_OUTER_STACK = not args.no_outer_stack
    ARG_ENABLE_RTL = args.right_to_left
    ARG_MAXIMIZE_SOLOS_ON_OPEN = not args.no_maximize_solos
    ARG_MAXIMIZE_SOLOS_ON_CLOSE = not args.no_maximize_on_close
    ARG_COLLAPSE_SOLOS_ON_OPEN = not args.no_collapse_on_open
    ARG_APPLY_TO_MOVED_WINDOWS = args.apply_to_moved_windows
    ARG_AUTOSTACK_LAST_ONLY = args.autostack_last_column_only
    ARG_AUTOSTACK_INTO_GAPS = args.autostack_into_row_gaps
    ARG_ACTION_MAXIMIZE = args.action_maximize
    STARTUP_DELAY_MS = args.delay_startup_ms
    ENABLE_CONFIG_RELOAD = not args.no_config_reload
    RUN_CONFIG_PRINTOUT = args.config_printout
    NOTIFY_UNEXPECTED = args.notify_unexpected
    DEBUG = os.environ.get("NIRI_TILEMOD_DEBUG") == "1"

    # Handle startup delay (prevent listening to niri during potentially busy startup)
    if STARTUP_DELAY_MS > 0:
        sleep(STARTUP_DELAY_MS / 1000)


    # ---------------------------------------------------------------------------------------------------------------------
    # %% Parse config

    # Define base/default config, based on script args
    base_configs_dict = {
        "default": {
            "num_stack": ARG_NUM_STACK,
            "column_bounds": ARG_COLUMN_TILING_BOUNDS,
            "maximize_solos_on_open": ARG_MAXIMIZE_SOLOS_ON_OPEN,
            "maximize_solos_on_close": ARG_MAXIMIZE_SOLOS_ON_CLOSE,
            "collapse_solos_on_open": ARG_COLLAPSE_SOLOS_ON_OPEN,
            "allow_outer_stack": ARG_ALLOW_OUTER_STACK,
            "apply_to_moved_windows": ARG_APPLY_TO_MOVED_WINDOWS,
            "fill_available_columns": args.fill_available_columns,
            "autostack_last_column_only": ARG_AUTOSTACK_LAST_ONLY,
            "autostack_into_row_gaps": ARG_AUTOSTACK_INTO_GAPS,
            "right_to_left": ARG_ENABLE_RTL,
            "action_maximize": ARG_ACTION_MAXIMIZE,
            "disabled": False,
        },
        "outputs": {},
        "workspaces": {},
    }

    # Try to load/parse from config file
    last_config_modify_time = 0
    all_configs_dict = update_working_config(base_configs_dict, {})
    if ARG_CONFIG_PATH.exists():
        last_config_modify_time = ARG_CONFIG_PATH.stat().st_mtime
        _, loaded_config = load_user_config(ARG_CONFIG_PATH, HAS_TOML_LIB, raise_errors=True)
        all_configs_dict = update_working_config(base_configs_dict, loaded_config)
        print("", "Loaded config file:", ARG_CONFIG_PATH, sep="\n")
    else:
        print("", "No config file found:", ARG_CONFIG_PATH, "-> Will use default config", sep="\n")


    # ---------------------------------------------------------------------------------------------------------------------
    # %% Setup

    event_stream_reader = None
    niri = None
    previous_sigterm_handler = None
    try:
        # Set up separate connections for sending commands during event stream
        SCRIPTNAME = Path(__file__).name
        PATH_SOCKET = os.environ["NIRI_SOCKET"]
        if not os.path.exists(PATH_SOCKET):
            raise FileNotFoundError(f"Cannot connect to niri socket: {PATH_SOCKET}")
        event_stream_reader = NiriIPC(PATH_SOCKET)
        niri = NiriIPC(PATH_SOCKET)
        print("", f"({SCRIPTNAME}) - Opened niri IPC connection", sep="\n")

        # Check versioning
        response_ok, response_version = niri.message("Version")
        expected_version = "26.04"
        actual_version = response_version.get("Version", "") if isinstance(response_version, dict) else str(response_version)
        if (not response_ok) or (expected_version not in actual_version):
            version_msg = f"Expecting version {expected_version}, got: {actual_version}"
            if NOTIFY_UNEXPECTED:
                sleep(1)
                notify(version_msg)
            print("", version_msg, sep="\n")

        # Initialize global state
        is_overview_open: bool = False
        focused_win_id: int | None = None
        focused_wspace_id: int | None = None
        all_win_dict: dict[int, dict] = {}
        all_wspace_dict: dict[int, dict] = {}
        pending_opens: dict[int, tuple[dict, dict, bool]] = {}
        pending_views: dict[int, float] = {}
        pending_solos: dict[int, tuple[int, float]] = {}
        fullscreen_stacks = FullscreenStacks()
        ok_monitors, outputs_data = niri.message("Outputs")
        all_monitor_dict: dict[str, dict] = outputs_data["Outputs"] if ok_monitors else {}

        def location_config(workspace_id):
            nonlocal all_wspace_dict, all_monitor_dict
            workspace = all_wspace_dict.get(workspace_id)
            if workspace is None:
                ok, response = niri.message("Workspaces")
                if ok:
                    all_wspace_dict = {ws["id"]: ws for ws in response["Workspaces"]}
                workspace = all_wspace_dict.get(workspace_id)
            if workspace is None:
                return None
            monitor = all_monitor_dict.get(workspace["output"])
            if monitor is None or monitor.get("logical") is None:
                ok, response = niri.message("Outputs")
                if ok:
                    all_monitor_dict = response["Outputs"]
                monitor = all_monitor_dict.get(workspace["output"])
            if monitor is None or monitor.get("logical") is None:
                return None
            _, config = get_tiling_config(all_configs_dict, workspace, monitor)
            return config, monitor


        # ---------------------------------------------------------------------------------------------------------------------
        # %% *** IPC listening loop ***

        # Convert SIGTERM into python interrupt error for graceful shutdown
        previous_sigterm_handler = signal(SIGTERM, sigterm_to_interrupt)

        # Print out active config and close. Used for debugging
        if RUN_CONFIG_PRINTOUT:
            _, response_focused_output = niri.message("FocusedOutput")
            _, response_workspaces = niri.message("Workspaces")
            curr_wspace_dict = [info for info in response_workspaces["Workspaces"] if info["is_focused"]][0]
            curr_monitor_dict = response_focused_output["FocusedOutput"]
            match_key, config = get_tiling_config(all_configs_dict, curr_wspace_dict, curr_monitor_dict)
            print("", f"Tiling config: {match_key}", sep="\n")
            print(json.dumps(config, indent=2) if not config["disabled"] else "***DISABLED***", flush=True)
            raise KeyboardInterrupt()

        # For all event docs, see: https://niri-wm.github.io/niri/niri_ipc/enum.Event.html
        timestamp_ms = int(1000 * perf_counter())
        for evt_name, evt_data in event_stream_reader.read_event_stream():

            # Uncomment for debugging
            # new_timestamp = int(1000 * perf_counter())
            # time_elapsed_ms, timestamp_ms = (new_timestamp - timestamp_ms), new_timestamp
            # if time_elapsed_ms > 250:
            #     print("", f"Time elapsed (ms): {time_elapsed_ms}", sep="\n", flush=True)
            # print("EVENT:", evt_name, flush=True)
            # print(evt_data)

            # Reset event state
            new_win_dict = None
            closed_win_dict = None
            is_win_move_wspace_event = False
            previous_windows = {}
            # Window layout dicts are replaced below, so a shallow snapshot keeps
            # the previous column membership even across partial layout events.
            before_event = {wid: dict(win) for wid, win in all_win_dict.items()}

            # Handle events
            if "WindowFocusChanged" == evt_name:
                evt_win_id = evt_data["id"]
                if focused_win_id in all_win_dict:
                    all_win_dict[focused_win_id]["is_focused"] = False
                if evt_win_id in all_win_dict:
                    all_win_dict[evt_win_id]["is_focused"] = True
                focused_win_id = evt_win_id

            elif "WindowFocusTimestampChanged" == evt_name:
                # Very noisy event but not needed, so skip it. Usage would look like:
                #   all_win_dict[evt_data["id"]]["focus_timestamp"] = evt_data["focus_timestamp"]
                pass

            elif "WorkspaceActiveWindowChanged" == evt_name:
                # Very noisy event but not needed, so skip it. Usage would look like:
                #   all_wspace_dict[evt_data["workspace_id"]]["active_window_id"] = evt_data["active_window_id"]
                pass

            elif "WindowOpenedOrChanged" == evt_name:
                # Confusing event! This triggers when a new window is opened but...
                # - also triggers if certain window properties change (e.g. title, is_floating, workspace_id)
                # - does NOT trigger for all property changes (e.g. is_focused, layout)
                # - will trigger on drag-start/end with floating windows
                previous_windows = all_win_dict.copy()
                evt_win_data = evt_data["window"]
                evt_win_id = evt_win_data["id"]

                # Check for new window vs. moved window events
                is_new_window = evt_win_id not in all_win_dict.keys()
                if not is_new_window:
                    is_win_move_wspace_event = evt_win_data["workspace_id"] != all_win_dict[evt_win_id]["workspace_id"]
                old_window = all_win_dict.get(evt_win_id)
                old_pos = old_window["layout"]["pos_in_scrolling_layout"] if old_window is not None else None
                new_pos = evt_win_data["layout"]["pos_in_scrolling_layout"]
                # Moving a floating window into the tiling layout is equivalent to
                # opening a tile; moving a tile out is equivalent to closing one.
                # WindowOpenedOrChanged is also emitted for title/focus changes, so
                # only react to an actual tiled/floating transition here.
                became_tiled = (
                    old_window is not None and old_window.get("is_floating", False)
                    and not evt_win_data.get("is_floating", False) and new_pos is not None
                )
                became_floating = (
                    old_window is not None and not old_window.get("is_floating", False)
                    and evt_win_data.get("is_floating", False) and old_pos is not None
                )
                if is_new_window or is_win_move_wspace_event or became_tiled:
                    new_win_dict = evt_win_data
                if became_floating:
                    closed_win_dict = old_window

                # Update focus, if needed
                if evt_data["window"]["is_focused"]:
                    if focused_win_id in all_win_dict:
                        all_win_dict[focused_win_id]["is_focused"] = False
                    focused_win_id = evt_win_id

                # Record new/updated window data
                all_win_dict[evt_win_id] = evt_win_data

            elif "WindowClosed" == evt_name:
                evt_win_id = evt_data["id"]
                if focused_win_id == evt_win_id:
                    focused_win_id = None
                closed_win_dict = all_win_dict.pop(evt_win_id, None)

            elif "WindowUrgencyChanged" == evt_name:
                if evt_data["id"] in all_win_dict:
                    all_win_dict[evt_data["id"]]["is_urgent"] = evt_data["urgent"]

            elif "WindowLayoutsChanged" == evt_name:
                changed_workspaces = {
                    all_win_dict[wid]["workspace_id"]
                    for wid, _ in evt_data["changes"] if wid in all_win_dict
                }
                old_widths = {
                    wid: get_column_widths(get_tiled_workspace_windows(all_win_dict, wid))
                    for wid in changed_workspaces
                }
                for evt_win_id, evt_new_layout in evt_data["changes"]:
                    if evt_win_id in all_win_dict:
                        all_win_dict[evt_win_id]["layout"] = evt_new_layout
                for workspace_id, before in old_widths.items():
                    if len(before) != 2:
                        continue
                    after = get_column_widths(get_tiled_workspace_windows(all_win_dict, workspace_id))
                    location = location_config(workspace_id)
                    if location is not None and len(after) == 2:
                        monitor_width = location[1]["logical"]["width"]
                        if sum(before.values()) > monitor_width >= sum(after.values()):
                            # Manual unmaximize/resize can leave the same camera
                            # offset as an automatic merge of a full-width tile.
                            pending_views[workspace_id] = perf_counter() + 1.0

            elif "WorkspaceActivated" == evt_name:
                if evt_data["focused"]:
                    evt_wspace_id = evt_data["id"]
                    if focused_wspace_id in all_wspace_dict:
                        all_wspace_dict[focused_wspace_id]["is_focused"] = False
                    if evt_wspace_id in all_wspace_dict:
                        all_wspace_dict[evt_wspace_id]["is_focused"] = True
                    focused_wspace_id = evt_wspace_id
                pass

            elif "WorkspaceUrgencyChanged" == evt_name:
                if evt_data["id"] in all_wspace_dict:
                    all_wspace_dict[evt_data["id"]]["is_urgent"] = evt_data["urgent"]

            elif "OverviewOpenedOrClosed" == evt_name:
                is_overview_open = evt_data["is_open"]

                # Reload config if file has changed
                if ENABLE_CONFIG_RELOAD and ARG_CONFIG_PATH.exists():
                    new_config_modify_time = ARG_CONFIG_PATH.stat().st_mtime
                    if new_config_modify_time != last_config_modify_time:
                        last_config_modify_time = new_config_modify_time
                        ok_config, loaded_config = load_user_config(ARG_CONFIG_PATH, HAS_TOML_LIB, raise_errors=False)
                        if ok_config:
                            try:
                                candidate_config = update_working_config(base_configs_dict, loaded_config)
                            except (KeyError, TypeError, ValueError) as err:
                                notify(f"Invalid config, keeping previous settings:\n{err}")
                            else:
                                all_configs_dict = candidate_config
                                notify("Config reloaded!", timeout_ms=2500)
                    pass
                pass

            elif "WorkspacesChanged" == evt_name:
                # Signals full re-write of workspace data. Happens on startup or when workspaces are added/removed
                # Event data format: {"workspaces": [... list of workspace dicts ...]}
                all_wspace_dict = {data["id"]: data for data in evt_data["workspaces"]}
                focused_wspace_id = get_focused_id(all_wspace_dict)
                ok_monitors, outputs_data = niri.message("Outputs")
                if ok_monitors:
                    all_monitor_dict = outputs_data["Outputs"]

            elif "WindowsChanged" == evt_name:
                # Signals full re-write of window data. Happens on startup (only?)
                # Event data format: {"windows": [... list of window dicts ...]}
                all_win_dict = {data["id"]: data for data in evt_data["windows"]}
                focused_win_id = get_focused_id(all_win_dict)

            elif "ConfigLoaded" == evt_name:
                # We'll re-read monitor info on config changes (not clear if there is an event for attaching monitors?)
                ok_monitors, outputs_data = niri.message("Outputs")
                if not ok_monitors:
                    notify("Error getting monitor data...")
                    continue
                all_monitor_dict = outputs_data["Outputs"]

            elif evt_name in (
                "CastStartedOrChanged",
                "CastStopped",
                "CastsChanged",
                "KeyboardLayoutSwitched",
                "KeyboardLayoutsChanged",
                "ScreenshotCaptured",
            ):
                # Do nothing
                pass

            else:
                print("Unknown event:", evt_name)
                if NOTIFY_UNEXPECTED:
                    notify(f"Unknown event: {evt_name}")

            # .............................................................................................................
            # %% Window management

            if evt_name in ("WindowLayoutsChanged", "WindowOpenedOrChanged", "WindowClosed"):
                fullscreen_stacks.observe(before_event, all_win_dict, location_config)
                for window_id, origin in list(fullscreen_stacks.origins.items()):
                    cached = all_win_dict.get(window_id)
                    location = location_config(origin["workspace"])
                    if not origin["fullscreen"] or cached is None or location is None:
                        continue
                    if get_missing_size_state(cached, location[1]) == WindowSizeState.FULLSCREEN:
                        continue
                    layout_windows = read_windows(niri)
                    current = layout_windows.get(window_id)
                    if current is not None and get_missing_size_state(current, location[1]) == WindowSizeState.FULLSCREEN:
                        continue
                    actions = fullscreen_stacks.plan_restore(window_id, layout_windows, location[1])
                    fullscreen_stacks.origins.pop(window_id, None)
                    if actions and commit_actions(niri, actions):
                        pending_views[origin["workspace"]] = perf_counter() + 1.0

            # Plan each relevant event against compositor state. Event payload layouts
            # may still use duplicate column indices while an insertion is in progress.
            if new_win_dict is not None:
                pending_opens[new_win_dict["id"]] = (new_win_dict, previous_windows, is_win_move_wspace_event)
            if closed_win_dict is not None:
                pending_opens.pop(closed_win_dict["id"], None)
                pending_solos.pop(closed_win_dict["id"], None)
            retry_pending = (pending_opens or pending_views) and evt_name in (
                "WindowLayoutsChanged", "WindowOpenedOrChanged", "WindowFocusChanged",
                "WorkspacesChanged", "WorkspaceActivated",
            )
            if new_win_dict is not None or closed_win_dict is not None or retry_pending:
                layout_windows = read_windows(niri)

                # Closing and moving away both remove a tile from the source workspace.
                removed_window = closed_win_dict
                if is_win_move_wspace_event:
                    removed_window = previous_windows.get(new_win_dict["id"])
                if removed_window is not None and removed_window["layout"]["pos_in_scrolling_layout"] is not None:
                    source_id = removed_window["workspace_id"]
                    location = location_config(source_id)
                    if location is not None:
                        config, monitor = location
                        solo_actions = plan_solo_after_removal(source_id, layout_windows, config, monitor)
                        if solo_actions:
                            solo_id = solo_actions[0][1]["id"]
                            pending = pending_solos.get(solo_id)
                            if pending is None or pending[0] != source_id or perf_counter() >= pending[1]:
                                if commit_actions(niri, solo_actions):
                                    # MaximizeColumn is a toggle; several queued close
                                    # events can all observe the old client size.
                                    pending_solos[solo_id] = (source_id, perf_counter() + 1.0)
                    pending_views[source_id] = perf_counter() + 1.0

                for window_id, (opened_window, before_open, was_moved) in list(pending_opens.items()):
                    current_window = layout_windows.get(window_id)
                    # A queued event may already be obsolete (closed, dragged, or moved again).
                    if current_window is None or current_window["workspace_id"] != opened_window["workspace_id"]:
                        pending_opens.pop(window_id, None)
                        continue
                    workspace_id = current_window["workspace_id"]
                    tiled = get_tiled_workspace_windows(layout_windows, workspace_id)
                    if len(tiled) > 1:
                        location = location_config(workspace_id)
                        if location is not None and any(
                            solo_workspace == workspace_id and solo_id in tiled
                            and perf_counter() < deadline
                            and get_missing_size_state(tiled[solo_id], location[1]) == WindowSizeState.NOT_MAXIMIZED
                            for solo_id, (solo_workspace, deadline) in pending_solos.items()
                        ):
                            # A close immediately followed by an open may still show
                            # the pre-maximization width. Wait before deciding whether
                            # the previous solo column needs collapsing back to 50%.
                            continue
                        for solo_id, (solo_workspace, _) in list(pending_solos.items()):
                            if solo_workspace == workspace_id:
                                pending_solos.pop(solo_id, None)
                    positions = [tuple(win["layout"]["pos_in_scrolling_layout"]) for win in tiled.values()]
                    if len(set(positions)) != len(positions):
                        continue
                    if get_focused_id(layout_windows) is None:
                        # A non-following move can leave its source workspace empty.
                        # Keep the event until focus is available to restore safely.
                        continue
                    location = location_config(workspace_id)
                    if location is None:
                        continue
                    config, monitor = location
                    actions = plan_window_open(
                        window_id, layout_windows, before_open, config, monitor, was_moved,
                    )
                    pending_opens.pop(window_id, None)
                    if commit_actions(niri, actions) and any(
                        name in ("ConsumeOrExpelWindowLeft", "ConsumeOrExpelWindowRight", "SetColumnWidth", "MoveColumnLeft")
                        for name, _ in actions
                    ):
                        pending_views[workspace_id] = perf_counter() + 1.0
                    if actions:
                        layout_windows = read_windows(niri)

            # Consumption and resizing are separate events. Keep the camera repair
            # until both columns fit, including when workspace activation arrives late.
            # Bound the request so later manual resizing cannot trigger an old repair.
            for workspace_id, deadline in list(pending_views.items()):
                location = location_config(workspace_id)
                if perf_counter() >= deadline or location is None or location[0]["disabled"]:
                    pending_views.pop(workspace_id, None)
                elif restore_two_column_view(niri, workspace_id, location[1]):
                    pending_views.pop(workspace_id, None)
            for solo_id, (_, deadline) in list(pending_solos.items()):
                if perf_counter() >= deadline:
                    pending_solos.pop(solo_id, None)


    except (KeyboardInterrupt, InterruptedError):
        pass

    except ConnectionError as err:
        notify(str(err))
        raise err

    except Exception as err:
        notify(f"Unexpected error:\n{err}")
        raise err

    finally:
        if event_stream_reader is not None:
            event_stream_reader.close()
        if niri is not None:
            niri.close()
        if previous_sigterm_handler is not None:
            signal(SIGTERM, previous_sigterm_handler)
        print("", f"({SCRIPTNAME}) - Closed niri IPC connection", sep="\n")


if __name__ == "__main__":
    main()
