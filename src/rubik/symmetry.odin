package rubik

// Whole-cube rotations and sticker permutations. The reduction solver builds
// a small library of algorithms in one orientation and reuses it in all 24
// orientations by relabeling moves and stickers.

// Images of +x, +y and +z under the rotation.
Rotation :: [3]Vec3i

ROTATION_COUNT :: 24

// Where the sticker at each position goes: perm[i] is the new position of
// the piece that was at i.
Perm :: [MAX_STICKERS]u16

@(private)
rotations: [ROTATION_COUNT]Rotation

@(private)
Sym_Table :: struct {
	// rot_map[r][i]: position of sticker i after whole-cube rotation r
	rot_map:  [ROTATION_COUNT]Perm,
	// move_map[axis][layer][q-1]: one layer turned q quarters
	move_map: [Axis][MAX_N][3]Perm,
}

@(private)
sym_tables: [MAX_N + 1]Sym_Table

rot_apply :: proc(r: Rotation, v: Vec3i) -> Vec3i {
	return r[0] * v.x + r[1] * v.y + r[2] * v.z
}

@(private)
build_rotations :: proc() {
	rotations[0] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
	count := 1
	for k := 0; k < count; k += 1 {
		for g in ([]Axis{.X, .Y}) {
			nr: Rotation
			for i in 0 ..< 3 {
				e: Vec3i
				e[i] = 1
				nr[i] = rot_apply(rotations[k], rotate_ccw(e, g))
			}
			known := false
			for j in 0 ..< count {if rotations[j] == nr {known = true; break}}
			if !known {rotations[count] = nr; count += 1}
		}
	}
	assert(count == ROTATION_COUNT)
	for r in 0 ..< ROTATION_COUNT {rotation_inverses[r] = inverse_rotation(r)}
}

@(private)
build_sym :: proc(n: int) {
	t := &sym_tables[n]
	for r in 0 ..< ROTATION_COUNT {
		for i in 0 ..< sticker_count(n) {
			pos, normal := sticker_pos(n, i)
			t.rot_map[r][i] = u16(sticker_at(n, rot_apply(rotations[r], pos), rot_apply(rotations[r], normal)))
		}
	}
	for axis in Axis {
		for layer in 0 ..< n {
			p := layer_perm(n, axis, layer)
			base := &t.move_map[axis][layer][0]
			for i in 0 ..< sticker_count(n) {base[i] = u16(i)}
			for k in 0 ..< p.count {base[p.from[k]] = p.to[k]}
			for q in 1 ..< 3 {
				prev := &t.move_map[axis][layer][q - 1]
				cur := &t.move_map[axis][layer][q]
				for i in 0 ..< sticker_count(n) {cur[i] = base[prev[i]]}
			}
		}
	}
}

// The same move seen after rotating the whole cube by r.
rotate_move :: proc(n: int, m: Move, r: Rotation) -> Move {
	a: Vec3i
	a[int(m.axis)] = 1
	b := rot_apply(r, a)
	out := m
	for k in 0 ..< 3 {
		if b[k] == 0 {continue}
		out.axis = Axis(k)
		if b[k] < 0 {
			out.lo = u8(n - 1 - int(m.hi))
			out.hi = u8(n - 1 - int(m.lo))
			out.quarter = u8((4 - int(m.quarter) % 4) % 4)
		}
	}
	return out
}

rotation :: proc(r: int) -> Rotation {return rotations[r]}

rot_sticker :: proc(n: int, r: int, i: int) -> int {return int(sym_tables[n].rot_map[r][i])}

perm_identity :: proc(n: int) -> (p: Perm) {
	for i in 0 ..< sticker_count(n) {p[i] = u16(i)}
	return
}

// Follow every piece through one more move.
perm_move :: proc(n: int, p: ^Perm, m: Move) {
	q := int(m.quarter) % 4
	if q == 0 {return}
	for layer in int(m.lo) ..= int(m.hi) {
		mm := &sym_tables[n].move_map[m.axis][layer][q - 1]
		for i in 0 ..< sticker_count(n) {p[i] = mm[p[i]]}
	}
}

seq_perm :: proc(n: int, moves: []Move) -> Perm {
	p := perm_identity(n)
	for m in moves {perm_move(n, &p, m)}
	return p
}

// Single-layer turns: every layer of every axis, quarter 1..3.
single_moves :: proc(n: int, out: []Move) -> int {
	count := 0
	for axis in Axis {
		for layer in 0 ..< n {
			for q in 1 ..= 3 {
				out[count] = {axis, u8(layer), u8(layer), u8(q)}
				count += 1
			}
		}
	}
	return count
}

// Outer face turns only (18 moves).
outer_moves :: proc(n: int, out: []Move) -> int {
	count := 0
	for f in Face {
		for q in 1 ..= 3 {
			out[count] = face_move(n, f, 1, 1, q)
			count += 1
		}
	}
	return count
}

is_outer_move :: proc(n: int, m: Move) -> bool {
	return m.lo == m.hi && (m.lo == 0 || int(m.lo) == n - 1)
}

// Rewrite whole-cube rotations away: later moves are relabeled so the
// sequence keeps its effect up to the final orientation of the cube.
strip_rotations :: proc(n: int, s: ^Seq) {
	acc := 0 // index into rotations of everything rotated so far
	out := 0
	for k in 0 ..< s.count {
		m := s.moves[k]
		mm := rotate_move(n, m, rotations[inverse_rotation(acc)])
		if m.lo == 0 && int(m.hi) == n - 1 {
			acc = compose_rotation(acc, m)
			continue
		}
		s.moves[out] = mm
		out += 1
	}
	s.count = out
}

@(private)
inverse_rotation :: proc(r: int) -> int {
	for k in 0 ..< ROTATION_COUNT {
		if rot_apply(rotations[k], rot_apply(rotations[r], {1, 0, 0})) == {1, 0, 0} &&
		   rot_apply(rotations[k], rot_apply(rotations[r], {0, 1, 0})) == {0, 1, 0} {
			return k
		}
	}
	panic("no inverse rotation")
}

// r followed by the whole-cube rotation m.
@(private)
compose_rotation :: proc(r: int, m: Move) -> int {
	nr: Rotation
	for i in 0 ..< 3 {
		v := rotations[r][i]
		for _ in 0 ..< int(m.quarter) % 4 {v = rotate_ccw(v, m.axis)}
		nr[i] = v
	}
	for k in 0 ..< ROTATION_COUNT {if rotations[k] == nr {return k}}
	panic("not a rotation")
}
