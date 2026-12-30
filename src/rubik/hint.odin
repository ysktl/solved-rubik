package rubik

import "core:strings"

// Hints for every supported size. 3x3 uses the beginner method directly.
// Bigger cubes use the reduction method: centers -> edge pairing -> solve the
// "virtual 3x3" (outer layers only) with the beginner method, plus the two
// even-cube parity algorithms.

Hint :: struct {
	step:  Step, // moves are in the real cube's layer coordinates
	focus: [MAX_STICKERS]bool,
}

// --- reduction state -------------------------------------------------------

centers_solved :: proc(c: ^Cube) -> bool {
	n := c.n
	if n < 4 {return true}
	for f in Face {
		first := c.stickers[sticker_index(n, f, 1, 1)]
		for r in 1 ..< n - 1 {
			for col in 1 ..< n - 1 {
				if c.stickers[sticker_index(n, f, r, col)] != first {return false}
			}
		}
	}
	return true
}

edge_group_paired :: proc(c: ^Cube, g: ^Edge_Group) -> bool {
	a := c.stickers[g.wings[0].stickers[0]]
	b := c.stickers[g.wings[0].stickers[1]]
	for w in 1 ..< g.wing_count {
		if c.stickers[g.wings[w].stickers[0]] != a || c.stickers[g.wings[w].stickers[1]] != b {return false}
	}
	return true
}

edges_paired :: proc(c: ^Cube) -> bool {
	if c.n < 4 {return true}
	t := pieces(c.n)
	for g in 0 ..< 12 {
		if !edge_group_paired(c, &t.edge_groups[g]) {return false}
	}
	return true
}

// Index along an edge/center used for the virtual 3x3 (0, inner, n-1).
@(private)
virtual_coord :: proc(n: int, v: int) -> int {
	switch v {
	case 0: return 0
	case 1: return n % 2 == 1 ? n / 2 : 1
	}
	return n - 1
}

virtual_cube :: proc(c: ^Cube) -> (v: Cube) {
	v.n = 3
	for f in Face {
		for r in 0 ..< 3 {
			for col in 0 ..< 3 {
				v.stickers[sticker_index(3, f, r, col)] =
				c.stickers[sticker_index(c.n, f, virtual_coord(c.n, r), virtual_coord(c.n, col))]
			}
		}
	}
	return
}

// Map a virtual 3x3 move onto the real cube (middle layer -> all inner layers).
virtual_move :: proc(n: int, m: Move) -> Move {
	r := m
	map_lo :: proc(n: int, l: u8) -> u8 {return l == 0 ? 0 : (l == 1 ? 1 : u8(n - 1))}
	map_hi :: proc(n: int, l: u8) -> u8 {return l == 0 ? 0 : (l == 1 ? u8(n - 2) : u8(n - 1))}
	r.lo = map_lo(n, m.lo)
	r.hi = map_hi(n, m.hi)
	return r
}

@(private)
virtual_seq :: proc(n: int, s: ^Seq) {
	for k in 0 ..< s.count {s.moves[k] = virtual_move(n, s.moves[k])}
}

// Even cubes can reduce to a color scheme that no 3x3 can have (swapped
// centers). Every virtual corner must exist with the right cyclic colors.
center_scheme_ok :: proc(v: ^Cube) -> bool {
	t := pieces(3)
	for home in t.corners {
		want := slot_colors(v, home)
		found := false
		for p in t.corners {
			got: [3]Color
			for k in 0 ..< 3 {got[k] = v.stickers[p.stickers[k]]}
			for rot in 0 ..< 3 {
				if got[rot] == want[0] && got[(rot + 1) % 3] == want[1] && got[(rot + 2) % 3] == want[2] {found = true}
			}
		}
		if !found {return false}
	}
	return true
}

// --- parity algorithms (even cubes) ---------------------------------------

@(private)
parse_into :: proc(n: int, text: string) -> (s: Seq) {
	list: Move_List
	ok := parse_moves(n, text, &list)
	assert(ok, text)
	for m in move_list_slice(&list) {seq_push(&s, m)}
	return
}

// Flips the UF dedge (OLL parity).
oll_parity :: proc(n: int) -> Seq {
	buf: [256]u8
	sb := strings.builder_from_bytes(buf[:])
	w := n / 2
	wide :: proc(sb: ^strings.Builder, w: int, face: string, suffix: string) {
		if w > 2 {strings.write_int(sb, w)}
		strings.write_string(sb, face)
		strings.write_string(sb, "w")
		strings.write_string(sb, suffix)
		strings.write_byte(sb, ' ')
	}
	wide(&sb, w, "R", ""); strings.write_string(&sb, "U2 x ")
	wide(&sb, w, "R", ""); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "R", ""); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "R", "'"); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "L", ""); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "R", "'"); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "R", ""); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "R", "'"); strings.write_string(&sb, "U2 ")
	wide(&sb, w, "R", "'")
	return parse_into(n, strings.to_string(sb))
}

// Swaps the UF and UB dedges (PLL parity).
pll_parity :: proc(n: int) -> Seq {
	buf: [256]u8
	sb := strings.builder_from_bytes(buf[:])
	w := n / 2
	inner :: proc(sb: ^strings.Builder, w: int) {
		strings.write_string(sb, "2")
		if w > 2 {strings.write_byte(sb, '-'); strings.write_int(sb, w)}
		strings.write_string(sb, "R2 ")
	}
	uw :: proc(sb: ^strings.Builder, w: int) {
		if w > 2 {strings.write_int(sb, w)}
		strings.write_string(sb, "Uw2 ")
	}
	inner(&sb, w); strings.write_string(&sb, "U2 ")
	inner(&sb, w); uw(&sb, w)
	inner(&sb, w); uw(&sb, w)
	return parse_into(n, strings.to_string(sb))
}

// --- hint -------------------------------------------------------------------

phase_of :: proc(c: ^Cube) -> Phase {
	switch {
	case c.n == 3: return phase_3x3(c)
	case c.n < 3: return is_solved(c) ? .Solved : .First_Layer
	}
	if !centers_solved(c) {return .Centers}
	if !edges_paired(c) {return .Edges}
	v := virtual_cube(c)
	if !center_scheme_ok(&v) {return .Centers}
	return phase_3x3(&v)
}

@(private)
mark_virtual_focus :: proc(n: int, st: ^Step, focus: ^[MAX_STICKERS]bool) {
	for k in 0 ..< st.focus_count {
		f, r, col := sticker_coords(3, int(st.focus[k]))
		expand :: proc(n, v: int) -> (lo, hi: int) {
			switch v {
			case 0: return 0, 0
			case 1: return 1, n - 2
			}
			return n - 1, n - 1
		}
		rlo, rhi := expand(n, r)
		clo, chi := expand(n, col)
		for rr in rlo ..= rhi {
			for cc in clo ..= chi {focus[sticker_index(n, f, rr, cc)] = true}
		}
	}
}

hint :: proc(c: ^Cube) -> (h: Hint) {
	n := c.n
	if n == 3 {
		h.step = beginner_step(c)
		mark_virtual_focus(3, &h.step, &h.focus)
		return
	}
	if n < 3 {
		h.step.kind = .Unsupported
		h.step.phase = is_solved(c) ? .Solved : .First_Layer
		return
	}
	if !centers_solved(c) {
		h.step.phase = .Centers
		h.step.kind = .Centers_Guide
		mark_centers(c, &h.focus)
		return
	}
	if !edges_paired(c) {
		h.step.phase = .Edges
		h.step.kind = .Edges_Guide
		t := pieces(n)
		for g in 0 ..< 12 {
			grp := &t.edge_groups[g]
			if edge_group_paired(c, grp) {continue}
			for w in 0 ..< grp.wing_count {
				for k in 0 ..< 2 {h.focus[grp.wings[w].stickers[k]] = true}
			}
		}
		return
	}
	v := virtual_cube(c)
	if !center_scheme_ok(&v) {
		h.step.phase = .Centers
		h.step.kind = .Centers_Guide
		for i in 0 ..< sticker_count(n) {
			_, r, col := sticker_coords(n, i)
			if r > 0 && r < n - 1 && col > 0 && col < n - 1 {h.focus[i] = true}
		}
		return
	}
	st := beginner_step(&v)
	mark_virtual_focus(n, &st, &h.focus)
	virtual_seq(n, &st.setup)
	virtual_seq(n, &st.alg)
	if st.kind == .Stuck && n % 2 == 0 {
		parity_step(c, &st)
	}
	h.step = st
	return
}

@(private)
parity_step :: proc(c: ^Cube, st: ^Step) {
	n := c.n
	#partial switch st.phase {
	case .Yellow_Cross:
		alg := oll_parity(n)
		for u in 0 ..< 4 {
			t := c^
			setup: Seq
			if u > 0 {seq_push(&setup, face_move(n, .U, 1, 1, u))}
			apply_seq(&t, &setup)
			// the parity alg flips UF: pick the setup that puts an unflipped edge there
			vt := virtual_cube(&t)
			uf := edge_slot(.U, .F)
			if vt.stickers[uf.stickers[0]] == center(&vt, .U) {continue}
			st.kind = .OLL_Parity
			st.setup = setup
			st.alg = alg
			st.repeat = 1
			return
		}
	case .LL_Edges:
		alg := pll_parity(n)
		for u in 0 ..< 4 {
			t := c^
			setup: Seq
			if u > 0 {seq_push(&setup, face_move(n, .U, 1, 1, u))}
			apply_seq(&t, &setup)
			apply_seq(&t, &alg)
			vt := virtual_cube(&t)
			next := beginner_step(&vt)
			if next.kind == .Stuck {continue}
			st.kind = .PLL_Parity
			st.setup = setup
			st.alg = alg
			st.repeat = 1
			return
		}
	}
}

@(private)
mark_centers :: proc(c: ^Cube, focus: ^[MAX_STICKERS]bool) {
	n := c.n
	for f in Face {
		target := c.stickers[center_sticker(n, f)]
		if n % 2 == 0 {
			// even cubes: aim for the majority color of the face
			counts: [Color]int
			for r in 1 ..< n - 1 {
				for col in 1 ..< n - 1 {counts[c.stickers[sticker_index(n, f, r, col)]] += 1}
			}
			best := 0
			for col in Color {if counts[col] > best {best = counts[col]; target = col}}
		}
		for r in 1 ..< n - 1 {
			for col in 1 ..< n - 1 {
				i := sticker_index(n, f, r, col)
				if c.stickers[i] != target {focus[i] = true}
			}
		}
	}
}

// Steps from the current state until the phase changes (the "phase guide").
phase_plan :: proc(c: ^Cube, out: []Step) -> int {
	t := c^
	phase := phase_of(&t)
	count := 0
	for count < len(out) {
		h := hint(&t)
		if h.step.phase != phase || h.step.kind == .Stuck || h.step.kind == .Unsupported {break}
		if h.step.kind == .Centers_Guide || h.step.kind == .Edges_Guide {break}
		out[count] = h.step
		count += 1
		apply_step(&t, &out[count - 1])
		if phase_of(&t) != phase {break}
	}
	return count
}

apply_step :: proc(c: ^Cube, st: ^Step) {
	apply_seq(c, &st.setup)
	apply_seq(c, &st.alg, max(st.repeat, 1))
}

// Full solution from a reduced state (or any 3x3), for the "auto solve" demo.
solve_all :: proc(c: ^Cube, out: ^Move_List) -> bool {
	t := c^
	for _ in 0 ..< 200 {
		if is_solved(&t) {return true}
		h := hint(&t)
		#partial switch h.step.kind {
		case .Stuck, .Unsupported, .Centers_Guide, .Edges_Guide, .None: return false
		}
		before := out.count
		step_moves(&h.step, out)
		apply_moves(&t, out.moves[before:out.count])
	}
	return is_solved(&t)
}

// --- scrambles --------------------------------------------------------------

Rng :: struct {
	state: u64,
}

rng_next :: proc(r: ^Rng) -> u64 {
	x := r.state
	if x == 0 {x = 0x9E3779B97F4A7C15}
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.state = x
	return x
}

rng_int :: proc(r: ^Rng, n: int) -> int {return int(rng_next(r) % u64(n))}

scramble_length :: proc(n: int) -> int {
	switch n {
	case 2: return 12
	case 3: return 25
	case 4: return 40
	case 5: return 60
	}
	return 20 * (n - 2)
}

// Random single-layer turns (any layer), never the same layer twice in a row.
scramble :: proc(n: int, rng: ^Rng, length: int, out: ^Move_List) {
	last_axis, last_layer := -1, -1
	for out.count < length {
		axis := rng_int(rng, 3)
		layer := rng_int(rng, n)
		if n % 2 == 1 && layer == n / 2 && n == 3 {continue} // keep 3x3 centers fixed
		if axis == last_axis && layer == last_layer {continue}
		q := 1 + rng_int(rng, 3)
		move_list_push(out, Move{Axis(axis), u8(layer), u8(layer), u8(q)})
		last_axis, last_layer = axis, layer
	}
}
