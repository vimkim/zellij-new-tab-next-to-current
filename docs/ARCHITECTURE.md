# Architecture

This document describes the current design, which targets `zellij-tile = "0.44"`. For the earlier 0.43 design (sequential `zellij action move-tab left` subprocesses, three states) and why it changed, see [patch-0.44.md](patch-0.44.md).

Line numbers below refer to `src/main.rs` and `src/lib.rs` at the time of writing. Treat them as anchors, and search for the named item if they drift.

## Overview

The plugin runs in the background and opens a new tab directly to the right of the focused tab. Zellij's plugin API can only append a tab at the end, so the plugin appends it, waits for the `TabUpdate` that reports where it landed, and moves it left with `run_action()` until it reaches the target.

```
Before: [A, B, C, D]       B focused (position 1), target = 2
new_tab():  [A, B, C, D, NEW]  NEW at position 4
MoveTab Left x 2
After:  [A, B, NEW, C, D]  NEW focused
```

| File | Contents |
|------|----------|
| `src/main.rs` | The plugin: `State`, the `ZellijPlugin` impl, and the cross-instance marker I/O. |
| `src/lib.rs` | Pure helpers with host-run unit tests: `MARKER_DIR`, `sanitize_session_name()`, `marker_path()`. |
| `config/new-tab-right.kdl` | Example `load_plugins` block, `Alt n` keybinding, and the `$PWD` shell function. |
| `docs/patch-0.44.md` | Migration notes from the 0.43 design. |
| `assets/readme/source/how-it-works.json` | Source of the README "How it works" diagram. It cites `src/main.rs` lines. |

`src/main.rs` is a binary crate. `register_plugin!(State)` (`src/main.rs:120`) generates `main()`, which Zellij runs through the wasm `_start` export. `src/lib.rs` is compiled as a separate library crate, so `just test` can run its tests on the host target.

## State machine

```
                 pipe("new-tab-right"), guards pass
                 new_tab(), set_timeout(5.0)
      ┌──────┐ ─────────────────────────────────────► ┌──────────────────────┐
 ───► │ Idle │                                        │  WaitingForNewTab    │
      └──────┘ ◄───────────────────────────────────── │  { target_position,  │
                 TabUpdate with more tabs:            │    tab_count_before }│
                   run_action(MoveTab Left) x N       └──────────────────────┘
                 or no focused tab / new pos < target       │        ▲
                 or Timer                                   └────────┘
                                                      TabUpdate, tab count
                                                      not larger: keep waiting
```

`PluginState` (`src/main.rs:101`) has two variants:

| State | Fields | Entered when | Left when |
|-------|--------|--------------|-----------|
| `Idle` | none | `load()`, after moves are dispatched, after an abort | `pipe()` accepts a trigger |
| `WaitingForNewTab` | `target_position`, `tab_count_before` | `pipe()` calls `new_tab()` | A `TabUpdate` shows more tabs, or the timer fires |

`State.plugin_state` is an `Option<PluginState>`. The `TabUpdate` handler moves the state out with `.take()` (`src/main.rs:275`), so each match arm can set the next state without a borrow conflict. `reset_to_idle()` (`src/main.rs:131`) sets `Idle`.

### Transitions

1. **Idle to WaitingForNewTab** (`pipe()`, `src/main.rs:165`). All guards in [Guards](#guards) pass. The plugin reads the focused tab, sets `target_position = focused.position + 1` and `tab_count_before = tabs.len()`, enters `WaitingForNewTab`, calls `set_timeout(TIMEOUT_WAITING)` (5 s, `src/main.rs:229`), and calls `new_tab()` (`src/main.rs:232-243`). A non-empty pipe payload is used as the new tab's CWD.
2. **WaitingForNewTab, keep waiting** (`src/main.rs:281-291`). A `TabUpdate` reports `tabs.len() <= tab_count_before`. The state is put back unchanged.
3. **WaitingForNewTab to Idle, moves dispatched** (`src/main.rs:293-334`). The tab count grew. `new_tab()` focuses the new tab, so the active tab's position is the new tab's position. `moves_needed = new_tab_position - target_position`. If it is 0 (the focused tab was the last one), nothing moves. Otherwise `move_tab_left_n(moves_needed)` (`src/main.rs:135`) calls `run_action(Action::MoveTab { direction: Direction::Left }, BTreeMap::new())` `moves_needed` times in one loop.
4. **WaitingForNewTab to Idle, abort**:
   - No active tab after the update (`src/main.rs:294-303`).
   - `new_tab_position < target_position`. This guards the `usize` subtraction (`src/main.rs:311-318`).
   - `Event::Timer` arrives while waiting (`src/main.rs:344-352`).

The plugin does not wait for any result from `run_action()`. It relies on Zellij processing the queued `MoveTab` actions in order. It also does not confirm the final position with a later `TabUpdate`.

## Guards

`pipe()` checks these in order and returns early on the first failure. Every early return leaves the state unchanged.

| Guard | Location | Purpose |
|-------|----------|---------|
| Pipe name | `src/main.rs:167` | Ignore pipe messages not named `new-tab-right` (`PIPE_NAME`, `src/main.rs:8`). |
| Idle check | `src/main.rs:172` | Ignore a second trigger while one is in progress. |
| Permissions | `src/main.rs:177` | Ignore triggers until `PermissionStatus::Granted` has arrived. |
| Ghost detection | `src/main.rs:185-194` | Bow out if this instance stopped receiving `TabUpdate`s (see below). |
| Trigger lock | `src/main.rs:198-202` | Make sure only one live instance handles each trigger (see below). |
| Focused tab | `src/main.rs:205-211` | Abort if no tab in the last `TabUpdate` is active. |

## Cross-instance coordination

After a client reattaches, Zellij can keep several instances of the plugin loaded. `MessagePlugin` delivers the trigger to all of them, and without coordination each would open a tab. The instances coordinate through two files in the plugin's `/data` directory, which Zellij shares between all instances of the plugin (comment at `src/main.rs:11-25`).

- **Paths**: `marker_path()` (`src/lib.rs:22`) builds `/data/zellij-new-tab-next-to-current/<marker>-<session>`. `<marker>` is `heartbeat` or `lock`. `<session>` is `ZELLIJ_SESSION_NAME` passed through `sanitize_session_name()` (`src/lib.rs:5`), which replaces `/`, `\`, and control characters with `_`, so a session name cannot add path components. An empty name becomes `default`.
- **Heartbeat**: every `TabUpdate` stores the current time in `last_tabupdate_ms` and writes it to the heartbeat file (`src/main.rs:268-273`). `load()` seeds `last_tabupdate_ms` with the load time, so a new instance is not treated as a ghost before its first `TabUpdate`. In `pipe()`, if the shared heartbeat is more than `GHOST_TOLERANCE_MS` (500 ms) newer than this instance's own timestamp, another instance is receiving events that this one is not. This instance is a ghost and returns.
- **Lock**: `try_claim_trigger()` (`src/main.rs:90`) reads the lock stamp. If it is less than `LOCK_TTL_MS` (1000 ms) old, another instance already took this trigger, and this one returns. Otherwise it writes the current time and continues.
- **Best effort**: `write_stamp()` (`src/main.rs:58`) creates the directory, writes the file, and only logs on failure. If `/data` is not writable, every instance may handle the trigger, and you get the old behavior of duplicate tabs instead of no tab at all.

## Permissions and events

`load()` (`src/main.rs:146-163`) requests the permissions and subscribes to the events below. It does not call `hide_self()`. The plugin pane hides itself when `PermissionStatus::Granted` arrives (`src/main.rs:250-266`), so the permission prompt stays visible until the user answers it. `load_plugins` in the KDL config loads the plugin at startup, and `launch_new false` on `MessagePlugin` reuses that instance.

| Permission | Needed for |
|------------|------------|
| `ReadApplicationState` | `TabUpdate` events (tab positions and focus) |
| `ChangeApplicationState` | `new_tab()` |
| `RunActionsAsUser` | `run_action(Action::MoveTab { .. })` |

| Event | Handler |
|-------|---------|
| `PermissionRequestResult` | Record the grant and hide the pane, or log the denial. |
| `TabUpdate` | Store the tab list, advance the heartbeat, drive `WaitingForNewTab`. |
| `Timer` | Abort `WaitingForNewTab` after 5 s. |

## Working directory

`PaneInfo` has no CWD field, and KDL `MessagePlugin` cannot expand `$PWD`. A keybinding trigger has no payload, so the tab opens in the session's default directory. To inherit the pane's directory, call the plugin from a shell function that sends `$PWD` as the payload:

```bash
zellij pipe --plugin 'file:~/.config/zellij/plugins/zellij-new-tab-next-to-current.wasm' \
    --name 'new-tab-right' -- "$PWD"
```

`pipe()` passes a non-empty payload to `new_tab(None, Some(cwd))` (`src/main.rs:232-243`).

## Known limitations

- **Shared timer**: Zellij timers carry no ID. Each trigger calls `set_timeout(5.0)`, and that timer fires even after the trigger has finished. If a later trigger is still in `WaitingForNewTab` when an earlier trigger's timer fires, the later trigger aborts and leaves its new tab at the end. A `TabUpdate` usually arrives within milliseconds, so this window is small.
- **Lock before focus check**: the trigger lock is claimed before the focused-tab check. If that check fails, the trigger is lost, and other instances also skip it for up to 1 s.
- **No position confirmation**: the plugin assumes that N queued `MoveTab Left` actions put the tab at the target. It does not check the result.

## Possible improvements

The vendored `zellij-tile 0.44.0` source has APIs that this plugin does not use yet. None of these has been tried in this plugin:

- `new_tab()` returns `Option<usize>`, which the plugin currently ignores. With `Action::MoveTabByTabId`, this ID could identify the new tab without depending on focus.
- `get_pane_cwd(pane_id)` could read the focused pane's CWD directly. The keybinding would then inherit the CWD without the shell-function workaround.

## Debugging

Every log line starts with `[new-tab-right]` and goes through `eprintln!`, and each transition and guard failure is logged. On Linux:

```bash
grep "new-tab-right" /tmp/zellij-*/zellij-log/zellij.log
```
