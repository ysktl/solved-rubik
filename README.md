# solved-rubik

A 3D game for solving a Rubik's cube by turning it, with navigation that guides you by hints and by phase.
It supports 3x3x3 plus 4x4x4, 5x5x5 and larger (up to 7x7x7).

## Stack

| Layer | Technology | Role |
|---|---|---|
| Cube logic / solver | Odin (`src/rubik`) | NxN facelet model, notation, beginner-method hints, reduction method (centers, edge pairing, parity) |
| 3D rendering / input | Odin + raylib 6.2 (`src/game`) | Layer-turn animation, live sticker drag, touch/pinch camera, hint highlighting |
| WASM | Emscripten | Link the Odin wasm object with `libraylib.web.a` |
| UI | TypeScript + XState + Heroicons (`web/`) | App state machine, hint panel, phase guide |
| Desktop (planned) | Electrobun | Reuse the `dist/` web build in a webview |
| Guide character (planned) | Recast Navigation | Reserved for a guide character that walks the cube surface |

## Setup

```sh
nix develop            # odin, emscripten, bun
bun install
bun run engine         # raylib (web) build -> Odin -> wasm (web/public/engine)
bun run dev            # http://localhost:5173
```

- `bun run test` — Odin solver tests (300 random 3x3 scrambles, reduced 4–6 cubes with parity, fully scrambled 4–7 cubes solved by hints alone) plus XState machine tests
- `bun run build` — static production build in `dist/`

## Controls

- Drag a sticker: the layer follows the pointer and snaps to the nearest quarter turn on release (a short flick also turns it)
- Drag the background, or right / middle drag: orbit the view, with inertia
- Mouse wheel or two-finger pinch: zoom; two-finger drag: orbit
- Double-click / double-tap the background: reset the view
- Mouse, touch and pen all go through Pointer Events; the canvas renders at device resolution (capped at 2x)
- Keys: `U R F D L B` / `M E S` (3x3) / `x y z`; Shift turns counter-clockwise, Alt turns wide (Rw); arrow keys orbit the view
- `H` hint, `G` phase steps, `Space` play the hinted step, `Ctrl+Z` / `Backspace` undo
- Notation input: `R U R' U'`, `Rw`, `3Rw`, `2R`, `2-3R`, `x2`, and so on

## How hints work

Every hint is computed from the current state alone, so it stays correct even if the player turns the cube freely in between.

- **3x3 (beginner layer-by-layer)**: orient → white cross (piece-by-piece IDA*) → first-layer corners → second-layer edges → yellow cross → yellow face (Sune) → last-layer corners (A-perm) → last-layer edges (U-perm)
- **NxN (reduction)**: centers → edge pairing → the beginner method above on the virtual 3x3, which is outer layers only. On even cubes, OLL and PLL parity are detected and fixed automatically.
  - **Centers** are built face by face (white, yellow, then the sides). A hint is either a short intuitive move (1–3 turns) or a pure center 3-cycle (commutator) that leaves finished faces alone, shown as setup → commutator → undo setup.
  - **Edge pairing** uses pure wing 3-cycles, slice-flip-slice macros for the last edges, and an edge-parity flip on 5x5 and larger when the last wings are swapped.
  - Each hinted step strictly increases a progress score computed from the state, so following hints always finishes. The commutator libraries are built once at startup from a few templates in one orientation and reused in all 24 by relabeling.
- **Auto solve** plays hint steps one after another (any size, any state); press the button again to stop.

## Desktop app (Electrobun)

`desktop/` is an Electrobun shell that wraps the web build (`dist/`) in a webview. It uses WebView2 on Windows and WebKitGTK on Linux.

```sh
curl -fsSL https://hutch.blackboard.sh/hutch/install.sh | sh   # Hutch (Electrobun CLI)
bun run desktop:dev      # launch the app
bun run desktop:build    # installers for the current OS in desktop/artifacts/ (canary channel)
```

To release, set `app.version` in `desktop/electrobun.config.ts` and push a matching tag (e.g. `v0.1.0-alpha.1`).
`.github/workflows/release-desktop.yml` builds Windows x64 and Linux x64 and publishes a GitHub prerelease.
