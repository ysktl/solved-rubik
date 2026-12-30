# solved-rubik

[![CI](https://github.com/ysktl/solved-rubik/actions/workflows/ci.yml/badge.svg)](https://github.com/ysktl/solved-rubik/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/ysktl/solved-rubik?include_prereleases&label=release)](https://github.com/ysktl/solved-rubik/releases)

A 3D Rubik's cube you solve by turning it, with hints and a phase-by-phase guide that always know the next step.
It supports 3x3x3 and larger cubes up to 7x7x7.

**▶ Play in the browser: <https://ysktl.github.io/solved-rubik/>**

![Auto solve on a 4x4x4: centers, edge pairing, then the 3x3 phases](docs/media/autosolve.gif)

## Get it

| Where | How |
|---|---|
| Browser | Open the [demo site](https://ysktl.github.io/solved-rubik/). Works on desktop and mobile browsers with WebGL 2. Nothing to install. |
| Windows x64 | Download `*win-x64-*Setup*.zip` from [Releases](https://github.com/ysktl/solved-rubik/releases), unzip it and run the installer. The build is unsigned, so SmartScreen may warn: choose **More info** → **Run anyway**. |
| Linux x64 | Download `*linux-x64-*Setup*.tar.gz` from [Releases](https://github.com/ysktl/solved-rubik/releases), extract it and run `./installer`. Needs GTK 3, WebKitGTK 4.1, Ayatana AppIndicator and librsvg (Ubuntu: `sudo apt install libgtk-3-0 libwebkit2gtk-4.1-0 libayatana-appindicator3-1 librsvg2-2`). |

The UI is in Japanese. The labels below give the Japanese text next to its meaning.

## How to play

### 1. Pick a size

The menu offers 3×3×3 to 7×7×7. 3×3×3 is the recommended start (入門におすすめ). 4×4×4 and 5×5×5 use the reduction method (リダクション法), and 6×6×6 and 7×7×7 are experimental (実験的).
The cube starts scrambled. Use **スクランブル** (scramble) to get a new one, **リセット** (reset) to return to the solved cube, and the cube icon at the top left to go back to the menu.

### 2. Turn the cube

![Dragging stickers turns layers, dragging the background orbits the view](docs/media/drag.gif)

- **Turn a layer:** drag a sticker. The layer follows the pointer and snaps to the nearest quarter turn when you let go. A short flick also turns it.
- **Rotate the view:** drag the background, or drag with the right or middle mouse button. The view keeps some inertia.
- **Zoom:** mouse wheel, or pinch with two fingers.
- **Reset the view:** double-click or double-tap the background, or press the viewfinder button in the top bar.
- **Undo:** **戻す** (undo), `Ctrl+Z` or `Backspace`.
- **Speed:** the **速度** (speed) slider sets how fast turns animate.

Mouse, touch and pen all work, so the game is playable on phones and tablets.

### 3. Ask for a hint

![A hint highlights the piece to move and plays the step](docs/media/hint.gif)

- **ヒント** (hint) or `H` shows what to do next: the piece to move is highlighted on the cube and the moves are shown in notation.
- **この手順を実行** (play this step) or `Space` plays the hinted moves for you.
- **フェーズの手順** (phase steps) or `G` lists every remaining step of the current phase.
- The **フェーズ** (phases) panel on the right shows where you are in the method and explains the current phase.
- **自動で解く** (auto solve) plays hint steps until the cube is solved. Press it again to stop.

Hints are computed from the current state alone, so you can turn the cube freely between hints and they stay correct.
[How hints work](docs/hints.md) describes the methods behind them.

### Keyboard and notation

| Input | Action |
|---|---|
| `U R F D L B` | Turn a face clockwise |
| `M E S` | Turn a middle slice (3x3) |
| `x y z` | Rotate the whole cube |
| `Shift` + key | Turn counter-clockwise |
| `Alt` + key | Wide turn (for example `Rw`) |
| Arrow keys | Rotate the view |
| `H` / `G` / `Space` | Hint / phase steps / play the hinted step |
| `Esc` | Close the hint card |
| `Ctrl+Z`, `Backspace` | Undo |

The notation box at the bottom right (記法で回す) accepts move sequences such as `R U R' U'`, `Rw`, `3Rw`, `2R`, `2-3R` and `x2`. Press Enter to play them.

## Documentation

- [How hints work](docs/hints.md): the beginner method for 3x3 and the reduction method for larger cubes
- [Development](docs/development.md): stack, setup, tests and CI
- [Desktop app and releases](docs/desktop.md): the Electrobun shell and how to publish a release

## License

[CC0 1.0](LICENSE)
