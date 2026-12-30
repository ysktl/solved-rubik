// Package rubik is the pure cube logic: an NxN facelet model, move notation,
// and the hint/solver engine. It has no rendering dependency so it can be
// tested natively and reused by any front end.
package rubik

import "base:runtime"

MIN_N :: 2
MAX_N :: 7
MAX_STICKERS :: 6 * MAX_N * MAX_N

// Face order follows the common U R F D L B convention.
Face :: enum u8 {U, R, F, D, L, B}

// Sticker colors. The solved cube has face f colored Color(f).
// U=yellow, D=white so the beginner method builds the white cross on the bottom.
Color :: enum u8 {Yellow, Red, Green, White, Orange, Blue}

Axis :: enum u8 {X, Y, Z}

Vec3i :: [3]i32

// A layer turn. Layers are indexed 0..n-1 from the negative to the positive
// side of the axis. `quarter` counts quarter turns counter-clockwise when
// looking from the positive end of the axis toward the origin (1..3).
Move :: struct {
	axis:    Axis,
	lo, hi:  u8,
	quarter: u8,
}

Cube :: struct {
	n:        int,
	stickers: [MAX_STICKERS]Color,
}

// Outward normal, column direction and row direction of each face as seen
// from outside, laid out like the usual cube net.
FACE_NORMAL := [Face]Vec3i {
	.U = {0, 1, 0},
	.R = {1, 0, 0},
	.F = {0, 0, 1},
	.D = {0, -1, 0},
	.L = {-1, 0, 0},
	.B = {0, 0, -1},
}
FACE_RIGHT := [Face]Vec3i {
	.U = {1, 0, 0},
	.R = {0, 0, -1},
	.F = {1, 0, 0},
	.D = {1, 0, 0},
	.L = {0, 0, 1},
	.B = {-1, 0, 0},
}
FACE_DOWN := [Face]Vec3i {
	.U = {0, 0, 1},
	.R = {0, -1, 0},
	.F = {0, -1, 0},
	.D = {0, 0, -1},
	.L = {0, -1, 0},
	.B = {0, -1, 0},
}

sticker_count :: proc(n: int) -> int {return 6 * n * n}

sticker_index :: proc(n: int, f: Face, row, col: int) -> int {
	return int(f) * n * n + row * n + col
}

sticker_coords :: proc(n: int, i: int) -> (f: Face, row, col: int) {
	f = Face(i / (n * n))
	rem := i % (n * n)
	return f, rem / n, rem % n
}

dot :: proc(a, b: Vec3i) -> i32 {return a.x * b.x + a.y * b.y + a.z * b.z}

// Position of a sticker center in doubled units: cubie centers sit on odd
// (or even, for odd n) coordinates in [-(n-1), n-1], face planes at +-n.
sticker_pos :: proc(n: int, i: int) -> (pos: Vec3i, normal: Vec3i) {
	f, r, c := sticker_coords(n, i)
	N := i32(n)
	normal = FACE_NORMAL[f]
	pos = normal * N + FACE_RIGHT[f] * (2 * i32(c) - (N - 1)) + FACE_DOWN[f] * (2 * i32(r) - (N - 1))
	return
}

face_from_normal :: proc(normal: Vec3i) -> Face {
	for f in Face {
		if FACE_NORMAL[f] == normal {return f}
	}
	panic("not a face normal")
}

sticker_at :: proc(n: int, pos, normal: Vec3i) -> int {
	f := face_from_normal(normal)
	N := i32(n)
	c := (dot(pos, FACE_RIGHT[f]) + (N - 1)) / 2
	r := (dot(pos, FACE_DOWN[f]) + (N - 1)) / 2
	return sticker_index(n, f, int(r), int(c))
}

// Layer index (0..n-1) of a doubled-unit coordinate along an axis.
layer_of :: proc(n: int, coord: i32) -> int {
	N := i32(n)
	if coord >= N {return n - 1}
	if coord <= -N {return 0}
	return int((coord + (N - 1)) / 2)
}

// Rotate v by +90 degrees (counter-clockwise) about the given axis.
rotate_ccw :: proc(v: Vec3i, axis: Axis) -> Vec3i {
	switch axis {
	case .X: return {v.x, -v.z, v.y}
	case .Y: return {v.z, v.y, -v.x}
	case .Z: return {-v.y, v.x, v.z}
	}
	return v
}

cube_init :: proc(c: ^Cube, n: int) {
	assert(n >= MIN_N && n <= MAX_N)
	c.n = n
	for i in 0 ..< sticker_count(n) {
		f, _, _ := sticker_coords(n, i)
		c.stickers[i] = Color(f)
	}
}

cube_make :: proc(n: int) -> (c: Cube) {
	cube_init(&c, n)
	return
}

// Per-size cache of single quarter-turn permutations, one per (axis, layer).
Layer_Perm :: struct {
	count:    int,
	from, to: [4 * MAX_N + MAX_N * MAX_N]u16,
}

@(private)
perm_cache: [MAX_N + 1][Axis][MAX_N]Layer_Perm

// All lookup tables are built once at startup so they are read-only (and
// thread-safe) afterwards.
@(init, private)
init_tables :: proc "contextless" () {
	context = runtime.default_context()
	for n in MIN_N ..= MAX_N {
		build_perms(n)
		build_pieces(n)
	}
	build_dist()
	build_rotations()
	for n in MIN_N ..= MAX_N {build_sym(n)}
	build_reduction()
}

@(private)
build_perms :: proc(n: int) {
	for axis in Axis {
		for layer in 0 ..< n {
			p := &perm_cache[n][axis][layer]
			p.count = 0
			for i in 0 ..< sticker_count(n) {
				pos, normal := sticker_pos(n, i)
				if layer_of(n, pos[int(axis)]) != layer {continue}
				j := sticker_at(n, rotate_ccw(pos, axis), rotate_ccw(normal, axis))
				p.from[p.count] = u16(i)
				p.to[p.count] = u16(j)
				p.count += 1
			}
		}
	}
}

layer_perm :: proc(n: int, axis: Axis, layer: int) -> ^Layer_Perm {
	return &perm_cache[n][axis][layer]
}

apply_move :: proc(c: ^Cube, m: Move) {
	q := int(m.quarter) % 4
	if q == 0 {return}
	for layer in int(m.lo) ..= int(m.hi) {
		p := layer_perm(c.n, m.axis, layer)
		for _ in 0 ..< q {
			tmp: [len(p.from)]Color
			for k in 0 ..< p.count {tmp[k] = c.stickers[p.from[k]]}
			for k in 0 ..< p.count {c.stickers[p.to[k]] = tmp[k]}
		}
	}
}

apply_moves :: proc(c: ^Cube, moves: []Move) {
	for m in moves {apply_move(c, m)}
}

move_inverse :: proc(m: Move) -> Move {
	r := m
	r.quarter = u8((4 - int(m.quarter) % 4) % 4)
	return r
}

// True when every face is a single color (any orientation counts as solved).
is_solved :: proc(c: ^Cube) -> bool {
	nn := c.n * c.n
	for f in 0 ..< 6 {
		first := c.stickers[f * nn]
		for k in 1 ..< nn {
			if c.stickers[f * nn + k] != first {return false}
		}
	}
	return true
}

// Does the move rotate stickers in a way that touches sticker i?
move_touches :: proc(n: int, m: Move, i: int) -> bool {
	pos, _ := sticker_pos(n, i)
	l := layer_of(n, pos[int(m.axis)])
	return l >= int(m.lo) && l <= int(m.hi)
}
