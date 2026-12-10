# CLAUDE.md — Project Instructions for Claude Code

Zellij WASM plugin (Rust, `zellij-tile = "0.44"`) that opens a new tab directly to the right of the focused tab instead of at the end of the tab bar.

Before you change plugin behavior, read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). It covers the state machine, the guards, and the cross-instance markers, with code citations. [docs/patch-0.44.md](docs/patch-0.44.md) records the migration from the 0.43 `run_command` design.

## Design in one paragraph

`pipe()` in `src/main.rs` accepts a pipe message named `new-tab-right`. It checks its guards, records `target_position = focused + 1`, calls `new_tab()`, and enters `WaitingForNewTab`. The next `TabUpdate` with a larger tab count gives the new tab's position. `move_tab_left_n()` then dispatches `Action::MoveTab { direction: Left }` through `run_action()` N times in one loop, and the state returns to `Idle`. There are two states (`Idle`, `WaitingForNewTab`). The plugin has no subprocess and no `RunCommandResult` handling.

## Build and verify

Run `just` to see the recipes. Default cargo target is `wasm32-wasip1` (`.cargo/config.toml`); `just setup` adds it.

- Before you commit, run `just check`, `just lint`, `just test`, and `just fmt-check`. All must pass with zero clippy warnings.
- `just test` runs only the `src/lib.rs` unit tests, on the host target. A wasm test binary needs a WASI runtime.
- `just install`, `just bi`, and `just init` overwrite `~/.config/zellij/plugins/zellij-new-tab-next-to-current.wasm`, which is the user's live plugin. To test the install recipe, redirect it: `just --set install_dir <scratch-dir> install`.
- Plugin behavior has no automated test. A live check needs a Zellij session: install, restart Zellij, focus a middle tab, press Alt+n, then `grep "new-tab-right" /tmp/zellij-*/zellij-log/zellij.log`.

## Gotchas

- **Crate layout**: `src/main.rs` is the plugin binary; `register_plugin!` generates `main()`, and Zellij needs the `_start` export. Do not switch it to a `cdylib`. `src/lib.rs` is a plain library for host-testable helpers (marker paths). Put pure logic there so `just test` can cover it.
- **`hide_self()` timing**: the plugin calls `hide_self()` only after `PermissionStatus::Granted`. Calling it in `load()` hides the permission prompt from the user.
- **Permissions**: `ReadApplicationState`, `ChangeApplicationState`, `RunActionsAsUser`. If you add a permission, update `load()`, the denied-permission log message, and both READMEs.
- **Ghost instances**: after a client reattaches, Zellij can keep several plugin instances, and `MessagePlugin` reaches all of them. The heartbeat and lock files under `/data/zellij-new-tab-next-to-current/` make sure only one instance handles a trigger. Keep both markers best-effort: when a write fails, log it and continue.
- **CWD**: KDL `MessagePlugin` cannot expand `$PWD`. CWD inheritance needs the `zellij pipe ... -- "$PWD"` shell function (`config/new-tab-right.kdl`). The payload is passed to `new_tab(None, Some(cwd))`.
- **Docs in parity**: `README.md` and `README.ko.md` must stay in sync. The "How it works" SVGs are generated from `assets/readme/source/how-it-works.json` with `just readme-diagrams`. That JSON cites `src/main.rs` line numbers, so update it when you move the cited code.
