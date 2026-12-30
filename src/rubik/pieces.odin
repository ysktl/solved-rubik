package rubik

// Piece geometry for any cube size. A piece (cubie) is identified by the
// stickers that share its position. Corner stickers are stored in a fixed
// right-handed cyclic order starting from the U/D sticker, edge stickers
// start from the U/D sticker (or F/B for middle-layer edges).

Piece :: struct {
	count:    int,
	stickers: [3]u16,
}

MAX_EDGE_GROUPS :: 12
MAX_WINGS :: MAX_N - 2

// One edge position of the cube: a row of n-2 two-sticker pieces.
Edge_Group :: struct {
	wing_count: int,
	wings:      [MAX_WINGS]Piece,
}

Piece_Table :: struct {
	n:           int,
	corners:     [8]Piece,
	edge_groups: [12]Edge_Group,
}

@(private)
piece_tables: [MAX_N + 1]Piece_Table

cross :: proc(a, b: Vec3i) -> Vec3i {
	return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}
}

sticker_face :: proc(n: int, i: int) -> Face {
	f, _, _ := sticker_coords(n, i)
	return f
}

@(private)
axis_rank :: proc(normal: Vec3i) -> int {
	if normal.y != 0 {return 0}
	if normal.z != 0 {return 1}
	return 2
}

@(private)
order_piece :: proc(n: int, p: ^Piece) {
	// primary sticker first (U/D, then F/B, then R/L)
	for a in 0 ..< p.count {
		for b in a + 1 ..< p.count {
			_, na := sticker_pos(n, int(p.stickers[a]))
			_, nb := sticker_pos(n, int(p.stickers[b]))
			if axis_rank(nb) < axis_rank(na) {
				p.stickers[a], p.stickers[b] = p.stickers[b], p.stickers[a]
			}
		}
	}
	if p.count == 3 {
		_, n0 := sticker_pos(n, int(p.stickers[0]))
		_, n1 := sticker_pos(n, int(p.stickers[1]))
		_, n2 := sticker_pos(n, int(p.stickers[2]))
		if dot(cross(n0, n1), n2) < 0 {
			p.stickers[1], p.stickers[2] = p.stickers[2], p.stickers[1]
		}
	}
}

pieces :: proc(n: int) -> ^Piece_Table {
	return &piece_tables[n]
}

@(private)
build_pieces :: proc(n: int) {
	t := &piece_tables[n]
	t^ = {}
	t.n = n
	N := i32(n)
	edge_keys: [12]Vec3i
	edge_count := 0
	corner_count := 0
	for i in 0 ..< sticker_count(n) {
		pos, normal := sticker_pos(n, i)
		cubie := pos - normal
		extreme := 0
		for k in 0 ..< 3 {
			if abs(cubie[k]) == N - 1 {extreme += 1}
		}
		switch extreme {
		case 3:
			// corner: find or create by cubie position
			found := -1
			for k in 0 ..< corner_count {
				p0, n0 := sticker_pos(n, int(t.corners[k].stickers[0]))
				if p0 - n0 == cubie {found = k; break}
			}
			if found < 0 {found = corner_count; corner_count += 1}
			p := &t.corners[found]
			p.stickers[p.count] = u16(i)
			p.count += 1
		case 2:
			// edge group key: the cubie with the inner coordinate zeroed
			key := cubie
			inner_axis := 0
			for k in 0 ..< 3 {
				if abs(cubie[k]) != N - 1 {key[k] = 0; inner_axis = k}
			}
			g := -1
			for k in 0 ..< edge_count {
				if edge_keys[k] == key {g = k; break}
			}
			if g < 0 {g = edge_count; edge_keys[g] = key; edge_count += 1}
			grp := &t.edge_groups[g]
			// wing index along the edge, from the negative end of the inner axis
			w := (int(cubie[inner_axis]) + (n - 1)) / 2 - 1
			wp := &grp.wings[w]
			wp.stickers[wp.count] = u16(i)
			wp.count += 1
			grp.wing_count = max(grp.wing_count, w + 1)
		}
	}
	for k in 0 ..< 8 {order_piece(n, &t.corners[k])}
	for g in 0 ..< 12 {
		for w in 0 ..< t.edge_groups[g].wing_count {order_piece(n, &t.edge_groups[g].wings[w])}
	}
}

center_sticker :: proc(n: int, f: Face) -> int {
	mid := n / 2
	return sticker_index(n, f, mid, mid)
}

// Color the sticker at position i should have when the cube is solved
// relative to its current centers (3x3 only: centers are fixed pieces).
home_color :: proc(c: ^Cube, i: int) -> Color {
	return c.stickers[center_sticker(c.n, sticker_face(c.n, i))]
}

piece_solved :: proc(c: ^Cube, p: Piece) -> bool {
	for k in 0 ..< p.count {
		s := int(p.stickers[k])
		if c.stickers[s] != home_color(c, s) {return false}
	}
	return true
}

piece_has_colors :: proc(c: ^Cube, p: Piece, colors: []Color) -> bool {
	if p.count != len(colors) {return false}
	for k in 0 ..< p.count {
		col := c.stickers[p.stickers[k]]
		found := false
		for want in colors {if want == col {found = true}}
		if !found {return false}
	}
	return true
}

// Colors a piece slot expects (center colors of its faces), in sticker order.
slot_colors :: proc(c: ^Cube, p: Piece) -> (out: [3]Color) {
	for k in 0 ..< p.count {out[k] = home_color(c, int(p.stickers[k]))}
	return
}

// Locate the 3x3 edge (or corner) whose colors match the home slot `home`.
// Returns the slot where it currently is and the sticker holding the home
// slot's primary color.
find_piece :: proc(c: ^Cube, home: Piece) -> (slot: Piece, primary: int) {
	t := pieces(c.n)
	want := slot_colors(c, home)
	if home.count == 3 {
		for p in t.corners {
			if piece_has_colors(c, p, want[:3]) {
				for k in 0 ..< 3 {if c.stickers[p.stickers[k]] == want[0] {return p, int(p.stickers[k])}}
			}
		}
	} else {
		for g in 0 ..< 12 {
			p := t.edge_groups[g].wings[0]
			if piece_has_colors(c, p, want[:2]) {
				for k in 0 ..< 2 {if c.stickers[p.stickers[k]] == want[0] {return p, int(p.stickers[k])}}
			}
		}
	}
	return {}, -1
}

piece_on_face :: proc(n: int, p: Piece, f: Face) -> bool {
	for k in 0 ..< p.count {
		if sticker_face(n, int(p.stickers[k])) == f {return true}
	}
	return false
}

same_piece :: proc(a, b: Piece) -> bool {
	if a.count != b.count {return false}
	for k in 0 ..< a.count {
		found := false
		for j in 0 ..< b.count {if a.stickers[k] == b.stickers[j] {found = true}}
		if !found {return false}
	}
	return true
}

// The 3x3 edge / corner slot touching exactly the given faces.
edge_slot :: proc(a, b: Face) -> Piece {
	t := pieces(3)
	for g in 0 ..< 12 {
		p := t.edge_groups[g].wings[0]
		if piece_on_face(3, p, a) && piece_on_face(3, p, b) {return p}
	}
	panic("no such edge")
}

corner_slot :: proc(a, b, c: Face) -> Piece {
	t := pieces(3)
	for p in t.corners {
		if piece_on_face(3, p, a) && piece_on_face(3, p, b) && piece_on_face(3, p, c) {return p}
	}
	panic("no such corner")
}
