# How hints work

Every hint is computed from the current state alone, so it stays correct even if the player turns the cube freely between hints.

## 3x3: beginner layer-by-layer

The phases are:

1. Orient the cube (white center down, a chosen side in front)
2. White cross, solved piece by piece with IDA*
3. First-layer corners
4. Second-layer edges
5. Yellow cross
6. Yellow face (Sune)
7. Last-layer corner positions (A-perm)
8. Last-layer edge positions (U-perm)

## NxN: reduction

Larger cubes are reduced to a virtual 3x3 (outer layers only) and then solved with the beginner method above.

1. **Centers** are built face by face: white, yellow, then the sides.
   A hint is either a short intuitive move (1–3 turns) or a pure center 3-cycle (a commutator) that leaves finished faces alone.
   A commutator hint is shown as setup → commutator → undo setup.
2. **Edge pairing** uses pure wing 3-cycles, slice-flip-slice macros for the last edges, and an edge-parity flip on 5x5 and larger when the last wings are swapped.
3. **3x3 phases** on the virtual cube.
   On even cubes, OLL and PLL parity are detected and fixed automatically.

Each hinted step strictly increases a progress score computed from the state, so following hints always finishes.
The commutator libraries are built once at startup from a few templates in one orientation, and reused in all 24 orientations by relabeling.

## Auto solve

Auto solve plays hint steps one after another, for any size and any state, until the cube is solved.
Press the button again to stop.

The solver lives in `src/rubik`: `beginner.odin` (3x3 phases), `reduction.odin` (centers and edges), `hint.odin` (phase selection and the progress score) and `symmetry.odin` (relabeling across the 24 orientations).
