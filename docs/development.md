# Development

## Stack

| Layer | Technology | Role |
|---|---|---|
| Cube logic and solver | Odin (`src/rubik`) | NxN facelet model, notation, beginner-method hints, reduction method (centers, edge pairing, parity) |
| 3D rendering and input | Odin + raylib 6.2 (`src/game`) | Layer-turn animation, live sticker drag, touch and pinch camera, hint highlighting |
| WASM | Emscripten (`src/main_web`, `scripts/build-wasm.sh`) | Links the Odin wasm object with `libraylib.web.a` |
| UI | TypeScript + XState + Heroicons (`web/`) | App state machine, hint panel, phase guide |
| Desktop | Electrobun (`desktop/`) | Wraps the `dist/` web build in a webview. See [Desktop app and releases](desktop.md). |

## Setup

The toolchain (Odin, Emscripten, Bun) comes from the Nix flake.

```sh
nix develop            # odin, emscripten, bun
bun install
bun run engine         # build raylib (web), then Odin, then wasm into web/public/engine
bun run dev            # http://localhost:5173
```

The first `bun run engine` builds raylib for the web and fills the Emscripten cache in `.cache/`. Later builds reuse both.

## Scripts

| Command | What it does |
|---|---|
| `bun run engine` | Release build of the wasm engine (`bun run engine:debug` adds debug info and assertions) |
| `bun run dev` | Dev server with the UI and the engine |
| `bun run test` | Odin solver tests and XState machine tests |
| `bun run typecheck` | TypeScript type check of `web/` |
| `bun run build` | Static production build in `dist/` (needs the engine built first) |

The Odin tests cover 300 random 3x3 scrambles, reduced 4x4 to 6x6 cubes with parity, and fully scrambled 4x4 to 7x7 cubes solved by following hints alone.

## CI and the demo site

`.github/workflows/build-web.yml` is a reusable workflow that builds the engine, runs the tests and the type check, and uploads `dist/` as the `web-dist` artifact.

- `ci.yml` runs it on every pull request and every push to `main`.
  A push to `main` also deploys `dist/` to GitHub Pages: <https://ysktl.github.io/solved-rubik/>.
- `release-desktop.yml` runs it before building the desktop apps. See [Desktop app and releases](desktop.md).

Actions are pinned in `.github/workflows/actions.lock`.
After you change a workflow, run `gh actions-lock` to update the lockfile, and commit it with the workflow. `gh actions-lock --no-fix` checks it without writing.
