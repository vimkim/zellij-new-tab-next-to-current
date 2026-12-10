# zellij-new-tab-next-to-current task runner. Run `just` for the menu or `just --choose` to pick a recipe.

set shell := ["bash", "-cu"]

default_target := "wasm32-wasip1"
plugin_name := "zellij-new-tab-next-to-current"
install_dir := if os() == "windows" {
    env("APPDATA") / "zellij/plugins"
} else {
    env("HOME") / ".config/zellij/plugins"
}

[private]
default:
    @just --list

# Add the wasm32-wasip1 Rust target if it is missing
setup:
    rustup target add {{ default_target }}

# First-time setup: add the wasm target, build, and install the plugin
init: setup install

# Build the release plugin and copy it to the Zellij plugins directory
install: build
    mkdir -p {{ install_dir }}
    cp target/{{ default_target }}/release/{{ plugin_name }}.wasm {{ install_dir }}/{{ plugin_name }}.wasm
    @echo "Installed to {{ install_dir }}/{{ plugin_name }}.wasm. Restart Zellij to load the updated plugin."

# Build and install in one step
bi: install

# Show the installed plugin file
info:
    @echo "Plugin: {{ plugin_name }}"
    @ls -lh {{ install_dir }}/{{ plugin_name }}.wasm 2>/dev/null || echo "Not installed yet. Run: just install"

# Type-check the plugin for wasm32-wasip1 without building
check:
    cargo check

# Run the library unit tests on the host target (wasm test binaries cannot run here)
test:
    cargo test --lib --target "$(rustc -vV | sed -n 's/^host: //p')"

# Run clippy on all targets
lint:
    cargo clippy --all-targets

# Format the code
fmt:
    cargo fmt

# Fail if the code is not formatted
fmt-check:
    cargo fmt --check

# Build the plugin in release mode
build:
    cargo build --release

# Build the plugin in debug mode
build-debug:
    cargo build

# Regenerate the README diagram SVGs (set ARCHIFY to the archify skill directory)
readme-diagrams:
    utils/readme-diagrams.sh

# Remove build output
clean:
    cargo clean
