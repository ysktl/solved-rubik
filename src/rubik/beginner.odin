package rubik

// Beginner layer-by-layer method on a 3x3 (or the virtual 3x3 of a reduced
// big cube). Every step is computed from the current state only, so the hint
// stays correct whatever the player did in between.
//
// Orientation: white cross on D, yellow last layer on U.

Phase :: enum u8 {
	Centers,      // big cubes: solve the center blocks
	Edges,        // big cubes: pair the edge wings
	Orient,       // hold the cube with the white center on D
	Cross,        // white cross
	First_Layer,  // white corners
	Second_Layer, // middle layer edges
	Yellow_Cross, // orient last layer edges
	Yellow_Face,  // orient last layer corners
	LL_Corners,   // permute last layer corners
	LL_Edges,     // permute last layer edges
	Solved,
}

Step_Kind :: enum u8 {
	None,
	Rotate,
	Cross_Edge,
	Corner_Eject,
	Corner_Insert,
	Edge_Eject,
	Edge_Insert_Right,
	Edge_Insert_Left,
	Yellow_Cross_Alg,
	Sune,
	Corner_Cycle,
	Edge_Cycle,
	Final_Turn,
	OLL_Parity,
	PLL_Parity,
	Center_Move,
	Center_Comm,
	Edge_Pair,
	Edge_Flip,
	Centers_Guide,
	Edges_Guide,
	Unsupported,
	Stuck,
}

SEQ_MAX :: 96

Seq :: struct {
	count: int,
	moves: [SEQ_MAX]Move,
}

seq_push :: proc(s: ^Seq, m: Move) {
	if s.count < SEQ_MAX {s.moves[s.count] = m; s.count += 1}
}

seq_append :: proc(s: ^Seq, other: ^Seq) {
	for k in 0 ..< other.count {seq_push(s, other.moves[k])}
}

seq_slice :: proc(s: ^Seq) -> []Move {return s.moves[:s.count]}

Step :: struct {
	phase:       Phase,
	kind:        Step_Kind,
	setup:       Seq, // preparatory turns (usually U adjustments)
	alg:         Seq, // the algorithm / main turns
	repeat:      int, // how many times `alg` is applied
	post:        Seq, // turns that undo the setup (big-cube commutators)
	face:        Face, // face being built (centers phase)
	piece:       [3]Color,
	piece_count: int,
	focus:       [3]u16, // stickers of the piece the step is about (cube coords)
	focus_count: int,
}

// All moves of a step in order: setup, alg x repeat, then post.
step_moves :: proc(s: ^Step, out: ^Move_List) {
	for k in 0 ..< s.setup.count {move_list_push(out, s.setup.moves[k])}
	for _ in 0 ..< max(s.repeat, 1) {
		for k in 0 ..< s.alg.count {move_list_push(out, s.alg.moves[k])}
	}
	for k in 0 ..< s.post.count {move_list_push(out, s.post.moves[k])}
}

FIRST_COLOR :: Color.White

SIDES :: [4]Face{.F, .R, .B, .L}

@(private)
side :: proc(k: int) -> Face {
	s := SIDES
	return s[((k % 4) + 4) % 4]
}

// Parse a front-view algorithm as seen from side k (y rotations relabel
// F R B L). Only face letters are relabeled, so algorithms must not use M/S.
alg_from_side :: proc(text: string, k: int) -> (s: Seq) {
	buf: [128]u8
	assert(len(text) <= len(buf))
	letter :: proc(f: Face) -> u8 {
		switch f {
		case .U: return 'U'
		case .R: return 'R'
		case .F: return 'F'
		case .D: return 'D'
		case .L: return 'L'
		case .B: return 'B'
		}
		return '?'
	}
	for i in 0 ..< len(text) {
		ch := text[i]
		switch ch {
		case 'F': ch = letter(side(k))
		case 'R': ch = letter(side(k + 1))
		case 'B': ch = letter(side(k + 2))
		case 'L': ch = letter(side(k + 3))
		}
		buf[i] = ch
	}
	list: Move_List
	ok := parse_moves(3, string(buf[:len(text)]), &list)
	assert(ok, text)
	for m in move_list_slice(&list) {seq_push(&s, m)}
	return
}

@(private)
u_turns :: proc(u: int) -> (s: Seq) {
	if u % 4 != 0 {seq_push(&s, face_move(3, .U, 1, 1, u % 4))}
	return
}

@(private)
apply_seq :: proc(c: ^Cube, s: ^Seq, times := 1) {
	for _ in 0 ..< times {apply_moves(c, seq_slice(s))}
}

@(private)
set_focus :: proc(st: ^Step, c: ^Cube, slot: Piece) {
	st.piece_count = slot.count
	st.focus_count = slot.count
	for k in 0 ..< slot.count {
		st.focus[k] = slot.stickers[k]
		st.piece[k] = c.stickers[slot.stickers[k]]
	}
}

center :: proc(c: ^Cube, f: Face) -> Color {return c.stickers[center_sticker(c.n, f)]}

// ---------------------------------------------------------------------------
// Phase detection

cross_slots :: proc() -> (out: [4]Piece) {
	for k in 0 ..< 4 {out[k] = edge_slot(.D, side(k))}
	return
}

d_corner_slots :: proc() -> (out: [4]Piece) {
	for k in 0 ..< 4 {out[k] = corner_slot(.D, side(k), side(k + 1))}
	return
}

middle_slots :: proc() -> (out: [4]Piece) {
	for k in 0 ..< 4 {out[k] = edge_slot(side(k), side(k + 1))}
	return
}

u_edges_oriented :: proc(c: ^Cube) -> int {
	count := 0
	for k in 0 ..< 4 {
		p := edge_slot(.U, side(k))
		if c.stickers[p.stickers[0]] == center(c, .U) {count += 1}
	}
	return count
}

u_face_done :: proc(c: ^Cube) -> bool {
	for r in 0 ..< 3 {
		for col in 0 ..< 3 {
			if c.stickers[sticker_index(3, .U, r, col)] != center(c, .U) {return false}
		}
	}
	return true
}

u_corners_placed :: proc(c: ^Cube) -> bool {
	for u in 0 ..< 4 {
		t := c^
		s := u_turns(u)
		apply_seq(&t, &s)
		all := true
		for k in 0 ..< 4 {
			if !piece_solved(&t, corner_slot(.U, side(k), side(k + 1))) {all = false; break}
		}
		if all {return true}
	}
	return false
}

phase_3x3 :: proc(c: ^Cube) -> Phase {
	assert(c.n == 3)
	if center(c, .D) != FIRST_COLOR {return .Orient}
	for p in cross_slots() {if !piece_solved(c, p) {return .Cross}}
	for p in d_corner_slots() {if !piece_solved(c, p) {return .First_Layer}}
	for p in middle_slots() {if !piece_solved(c, p) {return .Second_Layer}}
	if u_edges_oriented(c) != 4 {return .Yellow_Cross}
	if !u_face_done(c) {return .Yellow_Face}
	if !u_corners_placed(c) {return .LL_Corners}
	if !is_solved(c) {return .LL_Edges}
	return .Solved
}

// ---------------------------------------------------------------------------
// Steps

beginner_step :: proc(c: ^Cube) -> (st: Step) {
	st.phase = phase_3x3(c)
	switch st.phase {
	case .Orient: step_orient(c, &st)
	case .Cross: step_cross(c, &st)
	case .First_Layer: step_corner(c, &st)
	case .Second_Layer: step_middle(c, &st)
	case .Yellow_Cross: step_macro(c, &st, .Yellow_Cross_Alg, {"F R U R' U' F'"}, 3, goal_yellow_cross)
	case .Yellow_Face: step_macro(c, &st, .Sune, {"R U R' U R U2 R'"}, 4, goal_yellow_face)
	case .LL_Corners: step_macro(c, &st, .Corner_Cycle, {"R' F R' B2 R F' R' B2 R2"}, 3, goal_ll_corners)
	case .LL_Edges:
		step_macro(c, &st, .Edge_Cycle, {"R U' R U R U R U' R' U' R2", "R2 U R U R' U' R' U' R' U R'"}, 3, goal_solved)
	case .Centers, .Edges, .Solved:
	}
	return
}

@(private)
step_orient :: proc(c: ^Cube, st: ^Step) {
	st.kind = .Rotate
	for text in ([]string{"x", "x'", "z", "z'", "x2"}) {
		list: Move_List
		parse_moves(3, text, &list)
		t := c^
		apply_moves(&t, move_list_slice(&list))
		if center(&t, .D) == FIRST_COLOR {
			seq_push(&st.alg, list.moves[0])
			st.repeat = 1
			return
		}
	}
}

// --- cross: IDA* over the 18 face turns with a per-sticker distance bound ---

@(private)
FACE_MOVES :: 18

@(private)
face_moves3: [FACE_MOVES]Move
@(private)
move_target: [FACE_MOVES][54]u8
@(private)
sticker_dist: [54][54]u8

@(private)
build_dist :: proc() {
	k := 0
	for f in Face {
		for q in 1 ..= 3 {
			face_moves3[k] = face_move(3, f, 1, 1, q)
			k += 1
		}
	}
	for mi in 0 ..< FACE_MOVES {
		m := face_moves3[mi]
		for s in 0 ..< 54 {move_target[mi][s] = u8(s)}
		layer := int(m.lo)
		p := layer_perm(3, m.axis, layer)
		for _ in 0 ..< int(m.quarter) {
			for s in 0 ..< 54 {
				cur := move_target[mi][s]
				for j in 0 ..< p.count {
					if int(p.from[j]) == int(cur) {move_target[mi][s] = u8(p.to[j]); break}
				}
			}
		}
	}
	for s in 0 ..< 54 {
		for t in 0 ..< 54 {sticker_dist[s][t] = 255}
		queue: [54]u8
		head, tail := 0, 0
		sticker_dist[s][s] = 0
		queue[tail] = u8(s); tail += 1
		for head < tail {
			cur := queue[head]; head += 1
			for mi in 0 ..< FACE_MOVES {
				nx := move_target[mi][cur]
				if sticker_dist[s][nx] == 255 {
					sticker_dist[s][nx] = sticker_dist[s][cur] + 1
					queue[tail] = nx; tail += 1
				}
			}
		}
	}
}

@(private)
Ida :: struct {
	cube:    Cube,
	targets: [8]Piece,
	count:   int,
	path:    [24]int,
	depth:   int,
}

@(private)
ida_h :: proc(s: ^Ida) -> int {
	h := 0
	for k in 0 ..< s.count {
		home := s.targets[k]
		_, primary := find_piece(&s.cube, home)
		d := int(sticker_dist[primary][home.stickers[0]])
		if d > h {h = d}
		if d == 0 && !piece_solved(&s.cube, home) {h = max(h, 1)}
	}
	return h
}

@(private)
ida_dfs :: proc(s: ^Ida, g, bound: int, last: int) -> bool {
	h := ida_h(s)
	if h == 0 {s.depth = g; return true}
	if g + h > bound {return false}
	for mi in 0 ..< FACE_MOVES {
		if last >= 0 {
			lm, m := face_moves3[last], face_moves3[mi]
			if lm.axis == m.axis && lm.lo == m.lo {continue}
			if lm.axis == m.axis && m.lo < lm.lo {continue} // opposite faces commute
		}
		apply_move(&s.cube, face_moves3[mi])
		s.path[g] = mi
		if ida_dfs(s, g + 1, bound, mi) {return true}
		apply_move(&s.cube, move_inverse(face_moves3[mi]))
	}
	return false
}

@(private)
ida_solve :: proc(c: ^Cube, targets: []Piece, max_depth: int) -> (out: Seq, ok: bool) {
	s: Ida
	s.cube = c^
	s.count = len(targets)
	for t, k in targets {s.targets[k] = t}
	for bound in 0 ..= max_depth {
		s.cube = c^
		if ida_dfs(&s, 0, bound, -1) {
			for k in 0 ..< s.depth {seq_push(&out, face_moves3[s.path[k]])}
			return out, true
		}
	}
	return
}

@(private)
step_cross :: proc(c: ^Cube, st: ^Step) {
	st.kind = .Cross_Edge
	slots := cross_slots()
	solved: [8]Piece
	ns := 0
	for p in slots {if piece_solved(c, p) {solved[ns] = p; ns += 1}}
	best: Seq
	best_slot := -1
	for p, k in slots {
		if piece_solved(c, p) {continue}
		targets := solved
		targets[ns] = p
		seq, ok := ida_solve(c, targets[:ns + 1], 10)
		if ok && (best_slot < 0 || seq.count < best.count) {best = seq; best_slot = k}
	}
	if best_slot < 0 {st.kind = .Stuck; return}
	st.alg = best
	st.repeat = 1
	cur, _ := find_piece(c, slots[best_slot])
	set_focus(st, c, cur)
}

// --- first layer corners: eject / align / repeat R U R' U' ---

@(private)
TRIGGER :: "R U R' U'"

@(private)
side_of_d_corner :: proc(p: Piece) -> int {
	for k in 0 ..< 4 {if same_piece(p, corner_slot(.D, side(k), side(k + 1))) {return k}}
	return -1
}

@(private)
step_corner :: proc(c: ^Cube, st: ^Step) {
	slots := d_corner_slots()
	// prefer a corner that is already in the top layer
	target := -1
	for p, k in slots {
		if piece_solved(c, p) {continue}
		cur, _ := find_piece(c, p)
		if piece_on_face(3, cur, .U) {target = k; break}
		if target < 0 {target = k}
	}
	cur, _ := find_piece(c, slots[target])
	set_focus(st, c, cur)
	if !piece_on_face(3, cur, .U) {
		st.kind = .Corner_Eject
		st.alg = alg_from_side(TRIGGER, side_of_d_corner(cur))
		st.repeat = 1
		return
	}
	above := corner_slot(.U, side(target), side(target + 1))
	st.kind = .Corner_Insert
	for u in 0 ..< 4 {
		t := c^
		setup := u_turns(u)
		apply_seq(&t, &setup)
		now, _ := find_piece(&t, slots[target])
		if !same_piece(now, above) {continue}
		st.setup = setup
		st.alg = alg_from_side(TRIGGER, target)
		for r in 1 ..= 5 {
			apply_seq(&t, &st.alg)
			if piece_solved(&t, slots[target]) {st.repeat = r; return}
		}
	}
	st.kind = .Stuck
}

// --- second layer edges ---

@(private)
RIGHT_INSERT :: "U R U' R' U' F' U F"
@(private)
LEFT_INSERT :: "U' L' U L U F U' F'"

@(private)
step_middle :: proc(c: ^Cube, st: ^Step) {
	top := center(c, .U)
	for k in 0 ..< 4 {
		p := edge_slot(.U, side(k))
		up, sd := c.stickers[p.stickers[0]], c.stickers[p.stickers[1]]
		if up == top || sd == top {continue}
		// rotate U until the side sticker sits above its own center
		for u in 0 ..< 4 {
			j := k - u // U (clockwise from above) moves the UF edge to UL: side index - 1
			if center(c, side(j)) != sd {continue}
			st.setup = u_turns(u)
			st.repeat = 1
			set_focus(st, c, p)
			if up == center(c, side(j + 1)) {
				st.kind = .Edge_Insert_Right
				st.alg = alg_from_side(RIGHT_INSERT, j)
			} else {
				st.kind = .Edge_Insert_Left
				st.alg = alg_from_side(LEFT_INSERT, j)
			}
			return
		}
	}
	// nothing usable on top: eject a wrong middle edge
	for p, k in middle_slots() {
		if piece_solved(c, p) {continue}
		st.kind = .Edge_Eject
		st.alg = alg_from_side(RIGHT_INSERT, k)
		st.repeat = 1
		set_focus(st, c, p)
		return
	}
	st.kind = .Stuck
}

// --- last layer: shortest sequence of (U adjust + algorithm) macros ---

Goal :: #type proc(c: ^Cube) -> bool

goal_yellow_cross :: proc(c: ^Cube) -> bool {return u_edges_oriented(c) == 4}
goal_yellow_face :: proc(c: ^Cube) -> bool {return u_face_done(c)}
goal_ll_corners :: proc(c: ^Cube) -> bool {return u_corners_placed(c)}
goal_solved :: proc(c: ^Cube) -> bool {return is_solved(c)}

@(private)
Macro :: struct {
	setup: Seq,
	alg:   Seq, // empty = pure U adjustment
}

@(private)
macro_dfs :: proc(c: ^Cube, macros: []Macro, depth: int, goal: Goal, first: ^int) -> bool {
	if goal(c) {return true}
	if depth == 0 {return false}
	for &m, k in macros {
		t := c^
		apply_seq(&t, &m.setup)
		apply_seq(&t, &m.alg)
		if macro_dfs(&t, macros, depth - 1, goal, first) {first^ = k; return true}
	}
	return false
}

@(private)
step_macro :: proc(c: ^Cube, st: ^Step, kind: Step_Kind, algs: []string, max_depth: int, goal: Goal) {
	macros: [32]Macro
	count := 0
	for text in algs {
		alg := alg_from_side(text, 0)
		for u in 0 ..< 4 {
			macros[count] = {u_turns(u), alg}
			count += 1
		}
	}
	for u in 1 ..< 4 {
		macros[count] = {u_turns(u), {}}
		count += 1
	}
	for depth in 1 ..= max_depth {
		first := -1
		if macro_dfs(c, macros[:count], depth, goal, &first) {
			m := &macros[first]
			st.setup = m.setup
			st.alg = m.alg
			st.repeat = 1
			st.kind = m.alg.count == 0 ? .Final_Turn : kind
			if st.kind == .Final_Turn {st.alg = m.setup; st.setup = {}}
			return
		}
	}
	st.kind = .Stuck
}
