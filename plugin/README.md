# Veloren plugins

Plugins are tar files which contain assets and/or executable code.

Code ships as WebAssembly components which are loaded at runtime and executed via wasmtime.
The interface between the game and a plugin is defined in [`wit/veloren.wit`](wit/veloren.wit).

## Compiling

While plugins can be written in any language which supports WASI 0.2 components, these examples are compiled via the Rust compiler.

Please add the target via `rustup target add wasm32-wasip2`.

Each example comes with a Makefile which calls `cargo` and `tar` to install the plugin directly into the right asset directory.

## Layout

A plugin contains a toplevel `plugin.toml` which describes its name, dependencies (important for load order, WIP) and which code to load.
It can also contain any number of assets with the same layout as the asset folder, `ron` files typically extend the files shipped with the game (WIP).

## Running

The server will send its plugins to the client. They are cached locally and only loaded when requested by the server.

## Examples

- [hello](examples/hello/): Print text in the logs, distinguish client and server side, reject a user at login (incomplete as join event isn't processed at the moment), add a new command `/test` which prints ECS information about the player.
- [animation](examples/anim/): Add a new figure with animation. `/spawn npc lizard` to add it into the game.
