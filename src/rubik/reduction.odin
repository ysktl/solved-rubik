package rubik

// Step-by-step hints for the first two stages of the reduction method on
// 4x4x4 and larger: solving the centers and pairing the edge wings.
//
// Every step is chosen from the current state alone. A "progress key" is
// computed from the state and every hinted step strictly increases it, so
// following hints always terminates, whatever the player did in between.
//
// Steps come from two sources:
//   - short intuitive moves (1-3 turns) that happen to make progress,
//   - pure 3-cycles (commutators) from a library built at startup in one
//     orientation and reused in all 24 by relabeling, optionally conjugated
//     by a setup turn. A pure 3-cycle moves exactly three center stickers
//     (or three edge wings) and nothing else.

MAX_CYCLE :: 6
MAX_BASE_MOVES :: 10
MAX_BASES :: 4096

// One library algorithm in the reference orientation and the stickers it
// cycles: the sticker at src[k] ends up at dst[k].
Base :: struct {
	moves: [MAX_BASE_MOVES]Move,
	count: u8,
	size:  u8,
	src:   [MAX_CYCLE]u16,
	dst:   [MAX_CYCLE]u16,
}

Base_Lib :: struct {
	count:  int,
	bases:  [MAX_BASES]Base,
	// bases indexed by destination sticker (counting sort)
	offset: [MAX_STICKERS + 1]u32,
	items:  [MAX_BASES * MAX_CYCLE]u16,
}

// Libraries exist for n = 4..MAX_N only.
@(private)
center_libs: [MAX_N - 3]Base_Lib
@(private)
wing_libs: [MAX_N - 3]Base_Lib

@(private)
center_lib :: proc(n: int) -> ^Base_Lib {return &center_libs[n - 4]}
@(private)
wing_lib :: proc(n: int) -> ^Base_Lib {return &wing_libs[n - 4]}

MAX_FLIPS :: 16

// Algorithms that flip the wings of one edge (the UF edge in the reference
// orientation) without disturbing anything a reduced cube cares about.
@(private)
Flip_Lib :: struct {
	count: int,
	algs:  [MAX_FLIPS * 8]Seq,
}

@(private)
flip_libs: [MAX_N + 1]Flip_Lib

// Slice-flip-slice pairing macros: an inner E-slice turn joins wings of the
// FL and FR edges, outer turns swap the joined edge out, the slice goes back.
@(private)
sfs_libs: [MAX_N + 1]Flip_Lib

@(private)
SFS_ALGS := []string{"R U R' F R' F' R", "R F' U R' F", "F R' F' R U' R U' R'", "F' R U' F R'"}

flip_count :: proc(n: int) -> int {return flip_libs[n].count}

// Which edge wing a sticker belongs to (group < 0: not an edge wing).
@(private)
Wing_Slot :: struct {
	group, wing, which: i8,
}

@(private)
wing_slots: [MAX_N + 1][MAX_STICKERS]Wing_Slot

// Face colors of the 24 orientations of a correctly colored cube.
@(private)
schemes: [ROTATION_COUNT][Face]Color

// --- geometry helpers --------------------------------------------------------

opposite :: proc(f: Face) -> Face {return Face((int(f) + 3) % 6)}

is_center_sticker :: proc(n: int, i: int) -> bool {
	_, r, c := sticker_coords(n, i)
	return r > 0 && r < n - 1 && c > 0 && c < n - 1
}

is_true_center :: proc(n: int, i: int) -> bool {
	if n % 2 == 0 {return false}
	_, r, c := sticker_coords(n, i)
	return r == n / 2 && c == n / 2
}

is_midge :: proc(n: int, wing: int) -> bool {return n % 2 == 1 && wing == (n - 3) / 2}

@(private)
is_free_wing :: proc(n: int, i: int) -> bool {
	ws := wing_slots[n][i]
	return ws.group >= 0 && !is_midge(n, int(ws.wing))
}

@(private)
inverse_seq :: proc(moves: []Move, out: ^Seq) {
	for k := len(moves) - 1; k >= 0; k -= 1 {seq_push(out, move_inverse(moves[k]))}
}

// --- library construction ----------------------------------------------------

@(private)
build_reduction :: proc() {
	for r in 0 ..< ROTATION_COUNT {
		for g in Face {
			nv := rot_apply(rotations[r], FACE_NORMAL[g])
			schemes[r][face_from_normal(nv)] = Color(g)
		}
	}
	for n in MIN_N ..= MAX_N {
		for i in 0 ..< MAX_STICKERS {wing_slots[n][i] = {-1, -1, -1}}
		t := pieces(n)
		for g in 0 ..< 12 {
			grp := &t.edge_groups[g]
			for w in 0 ..< grp.wing_count {
				for k in 0 ..< 2 {wing_slots[n][grp.wings[w].stickers[k]] = {i8(g), i8(w), i8(k)}}
			}
		}
	}
	for n in 4 ..= MAX_N {
		build_center_lib(n)
		build_wing_lib(n)
		build_flip_lib(n)
		build_sfs_lib(n)
	}
}

@(private)
Seen :: struct {
	keys: [16384]u64,
}

// Scratch space for building the libraries at startup (no heap use there:
// growing wasm memory before the page is ready detaches its views).
@(private)
build_seen: Seen
@(private)
part_xs: [2 * MAX_N]Part
@(private)
part_ys: [512]Part

@(private)
Parts :: struct {
	buf:   []Part,
	count: int,
}

@(private)
parts_add :: proc(p: ^Parts, n: int, moves: []Move) {
	assert(p.count < len(p.buf))
	p.buf[p.count] = make_part(n, moves)
	p.count += 1
}

@(private)
seen_insert :: proc(s: ^Seen, key: u64) -> bool {
	k := key | 1
	idx := int(k % u64(len(s.keys)))
	for {
		if s.keys[idx] == 0 {s.keys[idx] = k; return true}
		if s.keys[idx] == k {return false}
		idx = (idx + 1) % len(s.keys)
	}
}

// Add the commutator if its effect is a pure cycle accepted by `keep`.
@(private)
lib_try :: proc(
	lib: ^Base_Lib,
	seen: ^Seen,
	n: int,
	p: ^Perm,
	moves: []Move,
	size: int,
	keep: proc(n: int, i: int) -> bool,
) {
	if lib.count >= MAX_BASES {return}
	b: Base
	cnt := 0
	for i in 0 ..< sticker_count(n) {
		if int(p[i]) == i {continue}
		if cnt >= size || !keep(n, i) {return}
		b.src[cnt] = u16(i)
		b.dst[cnt] = p[i]
		cnt += 1
	}
	if cnt != size {return}
	h: u64 = 1469598103934665603
	for k in 0 ..< cnt {
		h = (h ~ u64(b.src[k]) << 16 ~ u64(b.dst[k])) * 1099511628211
	}
	if !seen_insert(seen, h) {return}
	b.size = u8(cnt)
	b.count = u8(len(moves))
	for m, k in moves {b.moves[k] = m}
	lib.bases[lib.count] = b
	lib.count += 1
}

@(private)
lib_index :: proc(lib: ^Base_Lib) {
	lib.offset = {}
	for k in 0 ..< lib.count {
		b := &lib.bases[k]
		for j in 0 ..< int(b.size) {lib.offset[b.dst[j] + 1] += 1}
	}
	for i in 1 ..= MAX_STICKERS {lib.offset[i] += lib.offset[i - 1]}
	fill: [MAX_STICKERS]u32
	for k in 0 ..< lib.count {
		b := &lib.bases[k]
		for j in 0 ..< int(b.size) {
			d := b.dst[j]
			lib.items[lib.offset[d] + fill[d]] = u16(k)
			fill[d] += 1
		}
	}
}

@(private)
Part :: struct {
	moves: [4]Move,
	count: int,
	perm:  Perm,
	inv:   Perm,
}

@(private)
make_part :: proc(n: int, moves: []Move) -> (p: Part) {
	for m, k in moves {p.moves[k] = m}
	p.count = len(moves)
	p.perm = seq_perm(n, moves)
	inv: Seq
	inverse_seq(moves, &inv)
	p.inv = seq_perm(n, seq_slice(&inv))
	return
}

// [x, y] = x y x' y' for every pair, in both orders.
@(private)
lib_commutators :: proc(
	lib: ^Base_Lib,
	n: int,
	xs, ys: []Part,
	size: int,
	keep: proc(n: int, i: int) -> bool,
) {
	seen := &build_seen
	seen^ = {}
	for &x in xs {
		for &y in ys {
			for order in 0 ..< 2 {
				a, b := &x, &y
				if order == 1 {a, b = &y, &x}
				p: Perm
				for i in 0 ..< sticker_count(n) {p[i] = b.inv[a.inv[b.perm[a.perm[i]]]]}
				moves: [MAX_BASE_MOVES]Move
				count := 0
				for k in 0 ..< a.count {moves[count] = a.moves[k]; count += 1}
				for k in 0 ..< b.count {moves[count] = b.moves[k]; count += 1}
				for k := a.count - 1; k >= 0; k -= 1 {moves[count] = move_inverse(a.moves[k]); count += 1}
				for k := b.count - 1; k >= 0; k -= 1 {moves[count] = move_inverse(b.moves[k]); count += 1}
				lib_try(lib, seen, n, &p, moves[:count], size, keep)
			}
		}
	}
	lib_index(lib)
}

@(private)
center_keep :: proc(n: int, i: int) -> bool {return is_center_sticker(n, i) && !is_true_center(n, i)}

@(private)
wing_keep :: proc(n: int, i: int) -> bool {return is_free_wing(n, i)}

// Center 3-cycles: [inner x-slice, (face turn) slice (face turn)'].
@(private)
build_center_lib :: proc(n: int) {
	xs := Parts{buf = part_xs[:]}
	ys := Parts{buf = part_ys[:]}
	for l in 1 ..< n - 1 {
		for q in ([]u8{1, 3}) {
			parts_add(&xs, n, {Move{.X, u8(l), u8(l), q}})
		}
	}
	for f in Face {
		fa := FACE_NORMAL[f]
		for k in 1 ..= 3 {
			for axis in Axis {
				if fa[int(axis)] != 0 {continue}
				for l in 1 ..< n - 1 {
					for q in ([]u8{1, 3}) {
						parts_add(&ys, n, {face_move(n, f, 1, 1, k), {axis, u8(l), u8(l), q}, face_move(n, f, 1, 1, 4 - k)})
					}
				}
			}
		}
	}
	lib_commutators(center_lib(n), n, xs.buf[:xs.count], ys.buf[:ys.count], 3, center_keep)
}

// Wing 3-cycles: [inner x-slice, (face turn) face turn (face turn)'].
@(private)
build_wing_lib :: proc(n: int) {
	xs := Parts{buf = part_xs[:]}
	ys := Parts{buf = part_ys[:]}
	for l in 1 ..< n - 1 {
		if n % 2 == 1 && l == n / 2 {continue}
		for q in ([]u8{1, 3}) {
			parts_add(&xs, n, {Move{.X, u8(l), u8(l), q}})
		}
	}
	for f2 in Face {
		for q in 1 ..= 3 {
			parts_add(&ys, n, {face_move(n, f2, 1, 1, q)})
		}
	}
	for f1 in Face {
		for k in 1 ..= 3 {
			for f2 in Face {
				if f2 == f1 || f2 == opposite(f1) {continue}
				for q in 1 ..= 3 {
					parts_add(&ys, n, {face_move(n, f1, 1, 1, k), face_move(n, f2, 1, 1, q), face_move(n, f1, 1, 1, 4 - k)})
				}
			}
		}
	}
	lib_commutators(wing_lib(n), n, xs.buf[:xs.count], ys.buf[:ys.count], 6, wing_keep)
}

// Edge-parity algorithms, kept only when they move nothing but the wings of
// one edge (centers may trade places within their own face).
@(private)
build_flip_lib :: proc(n: int) {
	lib := &flip_libs[n]
	templates := []string {
		"{r} U2 x {r} U2 {r} U2 {r}' U2 {l} U2 {r}' U2 {r} U2 {r}' U2 {r}'",
		"{r}2 B2 U2 {l} U2 {r}' U2 {r} U2 F2 {r} F2 {l}' B2 {r}2",
	}
	for depth in 2 ..= n / 2 {
		for wide in ([]bool{false, true}) {
			for tpl in templates {
				buf: [256]u8
				out := 0
				for i := 0; i < len(tpl); i += 1 {
					if tpl[i] == '{' {
						letter := tpl[i + 1]
						i += 2
						if !wide {
							out += write_int_buf(buf[out:], depth)
							buf[out] = letter == 'r' ? 'R' : 'L'
							out += 1
						} else {
							if depth > 2 {out += write_int_buf(buf[out:], depth)}
							buf[out] = letter == 'r' ? 'R' : 'L'
							buf[out + 1] = 'w'
							out += 2
						}
						continue
					}
					buf[out] = tpl[i]
					out += 1
				}
				list: Move_List
				if !parse_moves(n, string(buf[:out]), &list) {continue}
				s: Seq
				for m in move_list_slice(&list) {seq_push(&s, m)}
				strip_rotations(n, &s)
				if flip_ok(n, &s) && lib.count < MAX_FLIPS {
					lib.algs[lib.count] = s
					lib.count += 1
				}
			}
		}
	}
}

@(private)
build_sfs_lib :: proc(n: int) {
	lib := &sfs_libs[n]
	for l in 1 ..< n - 1 {
		for q in ([]u8{1, 3}) {
			for text in SFS_ALGS {
				list: Move_List
				ok := parse_moves(n, text, &list)
				assert(ok)
				slice := Move{.Y, u8(l), u8(l), q}
				s: Seq
				seq_push(&s, slice)
				for m in move_list_slice(&list) {seq_push(&s, m)}
				seq_push(&s, move_inverse(slice))
				if lib.count < MAX_FLIPS * 8 {
					lib.algs[lib.count] = s
					lib.count += 1
				}
			}
		}
	}
}

@(private)
write_int_buf :: proc(buf: []u8, v: int) -> int {
	if v >= 10 {
		buf[0] = u8('0' + v / 10)
		buf[1] = u8('0' + v % 10)
		return 2
	}
	buf[0] = u8('0' + v)
	return 1
}

@(private)
flip_ok :: proc(n: int, s: ^Seq) -> bool {
	p := seq_perm(n, seq_slice(s))
	group := -1
	moved := 0
	for i in 0 ..< sticker_count(n) {
		if int(p[i]) == i {continue}
		if is_center_sticker(n, i) {
			if sticker_face(n, i) != sticker_face(n, int(p[i])) {return false}
			if is_true_center(n, i) {return false}
			continue
		}
		ws := wing_slots[n][i]
		if ws.group < 0 || is_midge(n, int(ws.wing)) {return false}
		if group >= 0 && int(ws.group) != group {return false}
		group = int(ws.group)
		moved += 1
	}
	return moved > 0
}

// --- centers -------------------------------------------------------------------

Center_Goal :: struct {
	key:     int,
	done:    bool,
	current: Face,
	color:   [Face]Color, // target color of the locked faces and the current one
	locked:  [Face]bool,
}

@(private)
center_counts :: proc(c: ^Cube) -> (counts: [Face][Color]int) {
	n := c.n
	for f in Face {
		for r in 1 ..< n - 1 {
			for col in 1 ..< n - 1 {counts[f][c.stickers[sticker_index(n, f, r, col)]] += 1}
		}
	}
	return
}

// Faces are finished in order: white, yellow, then the four sides. On odd
// cubes the fixed middle centers give the colors; even cubes pick the
// orientation with the most progress.
center_goal :: proc(c: ^Cube) -> (g: Center_Goal) {
	n := c.n
	full := (n - 2) * (n - 2)
	counts := center_counts(c)
	wf := Face.U
	fixed: [Face]Color
	if n % 2 == 1 {
		for f in Face {
			fixed[f] = c.stickers[center_sticker(n, f)]
			if fixed[f] == .White {wf = f}
		}
	} else {
		for f in Face {if counts[f][.White] > counts[wf][.White] {wf = f}}
	}
	g.color[wf] = .White
	if counts[wf][.White] < full {
		g.current = wf
		g.key = counts[wf][.White]
		return
	}
	g.locked[wf] = true
	yf := opposite(wf)
	g.color[yf] = .Yellow
	if counts[yf][.Yellow] < full {
		g.current = yf
		g.key = 100 + counts[yf][.Yellow]
		return
	}
	g.locked[yf] = true
	best := -1
	for r in 0 ..< ROTATION_COUNT {
		sc := schemes[r]
		if n % 2 == 1 && sc != fixed {continue}
		if sc[wf] != .White {continue}
		complete, most := 0, -1
		cur := wf
		for f in Face {
			if f == wf || f == yf {continue}
			cnt := counts[f][sc[f]]
			if cnt == full {
				complete += 1
			} else if cnt > most {
				most = cnt
				cur = f
			}
		}
		score := complete * 100 + max(most, 0)
		if score <= best {continue}
		best = score
		g.current = cur
		g.done = complete == 4
		for f in Face {
			if f == wf || f == yf {continue}
			g.color[f] = sc[f]
			g.locked[f] = counts[f][sc[f]] == full
		}
	}
	g.key = 200 + best
	return
}

centers_done :: proc(c: ^Cube) -> bool {
	if c.n < 4 {return true}
	g := center_goal(c)
	return g.done
}

@(private)
Candidate :: struct {
	gain:  int,
	setup: Seq,
	alg:   Seq,
	post:  Seq,
}

@(private)
Key_Proc :: #type proc(c: ^Cube) -> int

@(private)
center_key :: proc(c: ^Cube) -> int {return center_goal(c).key}

@(private)
try_moves :: proc(c: ^Cube, moves: []Move, key: Key_Proc, base: int) -> int {
	t := c^
	apply_moves(&t, moves)
	return key(&t) - base
}

// Short intuitive moves: one turn, two turns, or slice-face-slice'.
@(private)
center_free_step :: proc(c: ^Cube, g: ^Center_Goal, out: ^Candidate) -> bool {
	n := c.n
	singles: [3 * 3 * MAX_N]Move
	count := 0
	{
		all: [3 * 3 * MAX_N]Move
		total := single_moves(n, all[:])
		for m in all[:total] {
			if n % 2 == 1 && int(m.lo) == n / 2 {continue} // keep the fixed centers
			singles[count] = m
			count += 1
		}
	}
	best := 0
	for m in singles[:count] {
		gain := try_moves(c, {m}, center_key, g.key)
		if gain > best {best = gain; out.alg = {}; seq_push(&out.alg, m)}
	}
	if best > 0 {out.gain = best; return true}
	for a in singles[:count] {
		for b in singles[:count] {
			if a.axis == b.axis && a.lo == b.lo {continue}
			gain := try_moves(c, {a, b}, center_key, g.key)
			if gain > best {best = gain; out.alg = {}; seq_push(&out.alg, a); seq_push(&out.alg, b)}
		}
	}
	if best > 0 {out.gain = best; return true}
	faces: [18]Move
	nf := outer_moves(n, faces[:])
	for axis in Axis {
		for l in 1 ..< n - 1 {
			for q in 1 ..= 3 {
				s := Move{axis, u8(l), u8(l), u8(q)}
				for f in faces[:nf] {
					if f.axis == axis {continue}
					gain := try_moves(c, {s, f, move_inverse(s)}, center_key, g.key)
					if gain > best {
						best = gain
						out.alg = {}
						seq_push(&out.alg, s)
						seq_push(&out.alg, f)
						seq_push(&out.alg, move_inverse(s))
					}
				}
			}
		}
	}
	out.gain = best
	return best > 0
}

// Setup sequences tried around a library cycle, shortest first.
@(private)
Conj :: struct {
	moves: [2]Move,
	count: int,
	perm:  Perm, // where each sticker goes under the setup
	inv:   Perm,
}

// Setup tiers: 0 none, 1 any single turn, 2 two outer turns, 3 any two
// turns (minus tier 2), 4 one outer turn. Setups are generated on the fly.
@(private)
Conj_Iter :: struct {
	n, tier: int,
	a, b:    int,
	moves:   [3 * 3 * MAX_N]Move,
	count:   int,
}

@(private)
conj_iter :: proc(n: int, tier: int) -> (it: Conj_Iter) {
	it.n = n
	it.tier = tier
	switch tier {
	case 2, 4: it.count = outer_moves(n, it.moves[:])
	case: it.count = single_moves(n, it.moves[:])
	}
	return
}

@(private)
conj_next :: proc(it: ^Conj_Iter, out: ^Conj) -> bool {
	n := it.n
	switch it.tier {
	case 0:
		if it.a > 0 {return false}
		it.a = 1
		out.count = 0
		out.perm = perm_identity(n)
		out.inv = out.perm
		return true
	case 1, 4:
		if it.a >= it.count {return false}
		out^ = make_conj(n, {it.moves[it.a]})
		it.a += 1
		return true
	}
	for it.a < it.count {
		a, b := it.moves[it.a], it.moves[it.b]
		it.b += 1
		if it.b >= it.count {it.b = 0; it.a += 1}
		if it.tier == 2 && a.axis == b.axis {continue}
		if it.tier == 3 {
			if a.axis == b.axis && a.lo == b.lo {continue}
			if is_outer_move(n, a) && is_outer_move(n, b) {continue}
		}
		out^ = make_conj(n, {a, b})
		return true
	}
	return false
}

@(private)
make_conj :: proc(n: int, moves: []Move) -> (cj: Conj) {
	for m, k in moves {cj.moves[k] = m}
	cj.count = len(moves)
	cj.perm = seq_perm(n, moves)
	for i in 0 ..< sticker_count(n) {cj.inv[cj.perm[i]] = u16(i)}
	return
}

// The library cycle `b` seen in rotation r and conjugated by cj, in final
// sticker positions.
@(private)
Placed :: struct {
	size:     int,
	src, dst: [MAX_CYCLE]int,
}

@(private)
place :: proc(n: int, b: ^Base, r: int, cj: ^Conj) -> (p: Placed) {
	rm := &sym_tables[n].rot_map[r]
	p.size = int(b.size)
	for k in 0 ..< p.size {
		p.src[k] = int(cj.inv[rm[b.src[k]]])
		p.dst[k] = int(cj.inv[rm[b.dst[k]]])
	}
	return
}

@(private)
emit_placed :: proc(n: int, b: ^Base, r: int, cj: ^Conj, out: ^Candidate) {
	out.setup = {}
	out.alg = {}
	out.post = {}
	for k in 0 ..< cj.count {seq_push(&out.setup, cj.moves[k])}
	for k in 0 ..< int(b.count) {seq_push(&out.alg, rotate_move(n, b.moves[k], rotations[r]))}
	inverse_seq(cj.moves[:cj.count], &out.post)
}

// Visit every library cycle (all orientations, given setup) that puts some
// sticker into position `dest`.
@(private)
for_cycles_into :: proc(
	n: int,
	lib: ^Base_Lib,
	cj: ^Conj,
	dest: int,
	data: rawptr,
	visit: proc(data: rawptr, b: ^Base, r: int, p: ^Placed),
) {
	d := int(cj.perm[dest]) // position in the setup frame
	for r in 0 ..< ROTATION_COUNT {
		inv := inverse_rotation_cached(r)
		ref := int(sym_tables[n].rot_map[inv][d])
		for k in lib.offset[ref] ..< lib.offset[ref + 1] {
			b := &lib.bases[lib.items[k]]
			p := place(n, b, r, cj)
			visit(data, b, r, &p)
		}
	}
}

@(private)
rotation_inverses: [ROTATION_COUNT]int

@(private)
inverse_rotation_cached :: proc(r: int) -> int {return rotation_inverses[r]}

@(private)
Center_Search :: struct {
	c:     ^Cube,
	g:     ^Center_Goal,
	best:  int,
	found: bool,
	b:     ^Base,
	r:     int,
	p:     Placed,
}

@(private)
center_visit :: proc(data: rawptr, b: ^Base, r: int, p: ^Placed) {
	s := cast(^Center_Search)data
	c, g := s.c, s.g
	n := c.n
	gain := 0
	for k in 0 ..< p.size {
		dst := p.dst[k]
		f := sticker_face(n, dst)
		newc := c.stickers[p.src[k]]
		oldc := c.stickers[dst]
		if g.locked[f] {
			if newc != g.color[f] {return}
			continue
		}
		if f == g.current {
			gain += int(newc == g.color[f]) - int(oldc == g.color[f])
		}
	}
	if gain <= s.best {return}
	s.best = gain
	s.found = true
	s.b = b
	s.r = r
	s.p = p^
}

@(private)
center_comm_step :: proc(c: ^Cube, g: ^Center_Goal, out: ^Candidate) -> bool {
	n := c.n
	lib := center_lib(n)
	want := g.color[g.current]
	for tier in 0 ..< 4 {
		it := conj_iter(n, tier)
		cj: Conj
		for conj_next(&it, &cj) {
			s := Center_Search{c = c, g = g}
			for r in 1 ..< n - 1 {
				for col in 1 ..< n - 1 {
					t := sticker_index(n, g.current, r, col)
					if c.stickers[t] == want {continue}
					for_cycles_into(n, lib, &cj, t, &s, center_visit)
				}
			}
			if !s.found {continue}
			emit_placed(n, s.b, s.r, &cj, out)
			if !verify_step(c, out, center_key, g.key) {continue}
			out.gain = s.best
			return true
		}
	}
	return false
}

// --- edges -------------------------------------------------------------------

Edge_Goal :: struct {
	key:     int,
	done:    bool,
	ref:     [12][2]Color, // colors each edge should show, in sticker order
	matches: [12]int,
	paired:  [12]bool,
}

@(private)
wing_colors :: proc(c: ^Cube, p: Piece) -> [2]Color {
	return {c.stickers[p.stickers[0]], c.stickers[p.stickers[1]]}
}

edge_goal :: proc(c: ^Cube) -> (g: Edge_Goal) {
	n := c.n
	t := pieces(n)
	if n % 2 == 1 {
		mid := (n - 3) / 2
		for gi in 0 ..< 12 {g.ref[gi] = wing_colors(c, t.edge_groups[gi].wings[mid])}
	} else {
		// assign each edge position the color pair it is closest to having
		solved := pieces(n)
		weight: [12][12]int
		orient: [12][12]bool
		for gi in 0 ..< 12 {
			grp := &t.edge_groups[gi]
			for d in 0 ..< 12 {
				dp := solved.edge_groups[d].wings[0]
				a := Color(sticker_face(n, int(dp.stickers[0])))
				b := Color(sticker_face(n, int(dp.stickers[1])))
				same, flipped := 0, 0
				for w in 0 ..< grp.wing_count {
					wc := wing_colors(c, grp.wings[w])
					if wc == {a, b} {same += 1}
					if wc == {b, a} {flipped += 1}
				}
				weight[gi][d] = max(same, flipped)
				orient[gi][d] = flipped > same
			}
		}
		assign := hungarian_max(&weight)
		for gi in 0 ..< 12 {
			d := assign[gi]
			dp := solved.edge_groups[d].wings[0]
			a := Color(sticker_face(n, int(dp.stickers[0])))
			b := Color(sticker_face(n, int(dp.stickers[1])))
			g.ref[gi] = orient[gi][d] ? [2]Color{b, a} : [2]Color{a, b}
		}
	}
	g.done = true
	for gi in 0 ..< 12 {
		grp := &t.edge_groups[gi]
		for w in 0 ..< grp.wing_count {
			if wing_colors(c, grp.wings[w]) == g.ref[gi] {g.matches[gi] += 1}
		}
		g.paired[gi] = edge_group_paired(c, grp)
		if !g.paired[gi] {g.done = false}
		g.key += g.matches[gi] + (g.paired[gi] ? 1000 : 0)
	}
	return
}

// Maximum weight perfect matching of rows to columns (Hungarian method).
@(private)
hungarian_max :: proc(w: ^[12][12]int) -> (assign: [12]int) {
	N :: 12
	INF :: 1 << 30
	u, v: [N + 1]int
	p, way: [N + 1]int
	for i in 1 ..= N {
		p[0] = i
		j0 := 0
		minv: [N + 1]int
		used: [N + 1]bool
		for j in 0 ..= N {minv[j] = INF}
		for {
			used[j0] = true
			i0 := p[j0]
			delta := INF
			j1 := 0
			for j in 1 ..= N {
				if used[j] {continue}
				cur := -w[i0 - 1][j - 1] - u[i0] - v[j]
				if cur < minv[j] {minv[j] = cur; way[j] = j0}
				if minv[j] < delta {delta = minv[j]; j1 = j}
			}
			for j in 0 ..= N {
				if used[j] {
					u[p[j]] += delta
					v[j] -= delta
				} else {
					minv[j] -= delta
				}
			}
			j0 = j1
			if p[j0] == 0 {break}
		}
		for {
			j1 := way[j0]
			p[j0] = p[j1]
			j0 = j1
			if j0 == 0 {break}
		}
	}
	for j in 1 ..= N {assign[p[j] - 1] = j - 1}
	return
}

@(private)
edge_key :: proc(c: ^Cube) -> int {
	if !centers_done(c) {return -1}
	return edge_goal(c).key
}

@(private)
Edge_Search :: struct {
	c:     ^Cube,
	g:     ^Edge_Goal,
	group: int,
	slot:  int,
	best:  int,
	found: bool,
	b:     ^Base,
	r:     int,
	p:     Placed,
}

@(private)
edge_visit :: proc(data: rawptr, b: ^Base, r: int, p: ^Placed) {
	s := cast(^Edge_Search)data
	c, g := s.c, s.g
	n := c.n
	t := pieces(n)
	// new colors of the (up to three) wings the cycle touches
	slots: [3][2]int
	colors: [3][2]Color
	ns := 0
	for k in 0 ..< p.size {
		ws := wing_slots[n][p.dst[k]]
		if g.paired[int(ws.group)] {return}
		idx := -1
		for j in 0 ..< ns {if slots[j] == {int(ws.group), int(ws.wing)} {idx = j}}
		if idx < 0 {idx = ns; slots[ns] = {int(ws.group), int(ws.wing)}; ns += 1}
		colors[idx][int(ws.which)] = c.stickers[p.src[k]]
	}
	target_ok := false
	gain := 0
	delta: [12]int
	for j in 0 ..< ns {
		gi, w := slots[j][0], slots[j][1]
		old := wing_colors(c, t.edge_groups[gi].wings[w])
		d := int(colors[j] == g.ref[gi]) - int(old == g.ref[gi])
		delta[gi] += d
		gain += d
		if gi == s.group && w == s.slot && colors[j] == g.ref[gi] {target_ok = true}
	}
	if !target_ok {return}
	for j in 0 ..< ns {
		gi := slots[j][0]
		if delta[gi] > 0 && g.matches[gi] + delta[gi] == t.edge_groups[gi].wing_count {gain += 1000; delta[gi] = 0}
	}
	if gain <= s.best {return}
	s.best = gain
	s.found = true
	s.b = b
	s.r = r
	s.p = p^
}

@(private)
edge_cycle_step :: proc(c: ^Cube, g: ^Edge_Goal, out: ^Candidate, first_tier, last_tier: int) -> bool {
	n := c.n
	t := pieces(n)
	lib := wing_lib(n)
	// unpaired edges, the most complete first
	order: [12]int
	no := 0
	for gi in 0 ..< 12 {if !g.paired[gi] {order[no] = gi; no += 1}}
	for a in 0 ..< no {
		for b in a + 1 ..< no {
			if g.matches[order[b]] > g.matches[order[a]] {order[a], order[b] = order[b], order[a]}
		}
	}
	for tier in first_tier ..= last_tier {
		it := conj_iter(n, tier)
		cj: Conj
		for conj_next(&it, &cj) {
			for oi in 0 ..< no {
				gi := order[oi]
				grp := &t.edge_groups[gi]
				s := Edge_Search{c = c, g = g, group = gi}
				for w in 0 ..< grp.wing_count {
					if is_midge(n, w) || wing_colors(c, grp.wings[w]) == g.ref[gi] {continue}
					s.slot = w
					for_cycles_into(n, lib, &cj, int(grp.wings[w].stickers[0]), &s, edge_visit)
				}
				if !s.found {continue}
				emit_placed(n, s.b, s.r, &cj, out)
				if !verify_step(c, out, edge_key, g.key) {continue}
				out.gain = s.best
				return true
			}
		}
	}
	return false
}

@(private)
candidate_moves :: proc(cand: ^Candidate, out: ^Move_List) {
	for k in 0 ..< cand.setup.count {move_list_push(out, cand.setup.moves[k])}
	for k in 0 ..< cand.alg.count {move_list_push(out, cand.alg.moves[k])}
	for k in 0 ..< cand.post.count {move_list_push(out, cand.post.moves[k])}
}

@(private)
verify_step :: proc(c: ^Cube, cand: ^Candidate, key: Key_Proc, base: int) -> bool {
	all: Move_List
	candidate_moves(cand, &all)
	return try_moves(c, move_list_slice(&all), key, base) > 0
}

// Edge parity: flip the wings of one unpaired edge. Used when no 3-cycle
// helps; a flip that only pays off one step later is accepted when the
// follow-up step is already known.
@(private)
edge_flip_step :: proc(c: ^Cube, g: ^Edge_Goal, out: ^Candidate, lookahead: bool) -> bool {
	n := c.n
	lib := &flip_libs[n]
	uf := edge_slot_n(n, .U, .F)
	best_gain := 0
	best: Candidate
	// pass 0: flips that pay off at once; pass 1: flips the next step builds on
	for pass in 0 ..< 2 {
		if pass == 1 && (best_gain > 0 || !lookahead) {break}
		for tier in (pass == 0 ? []int{0, 4} : []int{0}) {
			it := conj_iter(n, tier)
			cj: Conj
			for conj_next(&it, &cj) {
				for r in 0 ..< ROTATION_COUNT {
					gi := wing_slots[n][cj.inv[rot_sticker(n, r, int(uf.stickers[0]))]].group
					if gi < 0 || g.paired[int(gi)] {continue}
					for k in 0 ..< lib.count {
						cand: Candidate
						for j in 0 ..< cj.count {seq_push(&cand.setup, cj.moves[j])}
						alg := &lib.algs[k]
						for j in 0 ..< alg.count {seq_push(&cand.alg, rotate_move(n, alg.moves[j], rotations[r]))}
						inverse_seq(cj.moves[:cj.count], &cand.post)
						all: Move_List
						candidate_moves(&cand, &all)
						tc := c^
						apply_moves(&tc, move_list_slice(&all))
						if !centers_done(&tc) {continue}
						gain := edge_goal(&tc).key - g.key
						if pass == 0 {
							if gain > best_gain {best_gain = gain; best = cand}
							continue
						}
						// only worth it if the next step then gets past where we are now
						ng := edge_goal(&tc)
						next: Candidate
						if edge_search(&tc, &ng, &next, true, false) == .None {continue}
						nall: Move_List
						candidate_moves(&next, &nall)
						apply_moves(&tc, move_list_slice(&nall))
						if edge_goal(&tc).key - g.key <= 0 {continue}
						out^ = cand
						out.gain = gain
						return true
					}
				}
			}
		}
	}
	if best_gain <= 0 {return false}
	out^ = best
	out.gain = best_gain
	return true
}

@(private)
edge_sfs_step :: proc(c: ^Cube, g: ^Edge_Goal, out: ^Candidate) -> bool {
	n := c.n
	lib := &sfs_libs[n]
	fl := edge_slot_n(n, .F, .L)
	fr := edge_slot_n(n, .F, .R)
	// setups: none, one outer turn, two outer turns
	for tier in ([]int{0, 4, 2}) {
		best_gain := 0
		best: Candidate
		it := conj_iter(n, tier)
		cj: Conj
		for conj_next(&it, &cj) {
			for r in 0 ..< ROTATION_COUNT {
				a := rot_sticker(n, r, int(fl.stickers[0]))
				b := rot_sticker(n, r, int(fr.stickers[0]))
				ga := wing_slots[n][cj.inv[a]].group
				gb := wing_slots[n][cj.inv[b]].group
				if g.paired[int(ga)] || g.paired[int(gb)] {continue}
				for k in 0 ..< lib.count {
					cand: Candidate
					for j in 0 ..< cj.count {seq_push(&cand.setup, cj.moves[j])}
					alg := &lib.algs[k]
					for j in 0 ..< alg.count {seq_push(&cand.alg, rotate_move(n, alg.moves[j], rotations[r]))}
					inverse_seq(cj.moves[:cj.count], &cand.post)
					all: Move_List
					candidate_moves(&cand, &all)
					gain := try_moves(c, move_list_slice(&all), edge_key, g.key)
					if gain > best_gain {best_gain = gain; best = cand}
				}
			}
		}
		if best_gain > 0 {
			out^ = best
			out.gain = best_gain
			return true
		}
	}
	return false
}

// Shortest kind of edge step that makes progress.
@(private)
// `deep` and `flips` come last, so a shallower search sees a prefix of the
// same choices (the flip lookahead relies on that).
edge_search :: proc(c: ^Cube, g: ^Edge_Goal, out: ^Candidate, deep, flips: bool) -> Step_Kind {
	switch {
	case edge_cycle_step(c, g, out, 0, 2): return .Edge_Pair
	case edge_sfs_step(c, g, out): return .Edge_Pair
	case deep && edge_cycle_step(c, g, out, 3, 3): return .Edge_Pair
	case flips && edge_flip_step(c, g, out, true): return .Edge_Flip
	}
	return .None
}

@(private)
edge_slot_n :: proc(n: int, a, b: Face) -> Piece {
	t := pieces(n)
	for g in 0 ..< 12 {
		p := t.edge_groups[g].wings[0]
		if piece_on_face(n, p, a) && piece_on_face(n, p, b) {return p}
	}
	panic("no such edge")
}

// --- hints ---------------------------------------------------------------------

@(private)
fill_step :: proc(st: ^Step, cand: ^Candidate) {
	st.setup = cand.setup
	st.alg = cand.alg
	st.post = cand.post
	st.repeat = 1
}

// Next centers step. Returns false when the centers are finished.
center_hint :: proc(c: ^Cube, h: ^Hint) -> bool {
	g := center_goal(c)
	if g.done {return false}
	n := c.n
	st := &h.step
	st.phase = .Centers
	want := g.color[g.current]
	st.piece[0] = want
	st.piece_count = 1
	st.face = g.current
	cand: Candidate
	switch {
	case center_free_step(c, &g, &cand):
		st.kind = .Center_Move
	case center_comm_step(c, &g, &cand):
		st.kind = .Center_Comm
	case:
		st.kind = .Centers_Guide
	}
	fill_step(st, &cand)
	// highlight the stickers the step brings onto the current face
	all: Move_List
	candidate_moves(&cand, &all)
	p := seq_perm(n, move_list_slice(&all))
	for i in 0 ..< sticker_count(n) {
		if !is_center_sticker(n, i) || c.stickers[i] != want {continue}
		d := int(p[i])
		if sticker_face(n, d) == g.current && sticker_face(n, i) != g.current {h.focus[i] = true}
	}
	if st.kind == .Centers_Guide {
		for i in 0 ..< sticker_count(n) {
			if is_center_sticker(n, i) && sticker_face(n, i) == g.current && c.stickers[i] != want {h.focus[i] = true}
		}
	}
	return true
}

// Next edge pairing step. Returns false when every edge is paired.
edge_hint :: proc(c: ^Cube, h: ^Hint) -> bool {
	g := edge_goal(c)
	if g.done {return false}
	n := c.n
	st := &h.step
	st.phase = .Edges
	cand: Candidate
	st.kind = edge_search(c, &g, &cand, true, true)
	if st.kind == .None {st.kind = .Edges_Guide}
	fill_step(st, &cand)
	t := pieces(n)
	all: Move_List
	candidate_moves(&cand, &all)
	p := seq_perm(n, move_list_slice(&all))
	// the edge being completed: the one gaining the most matching wings
	tc := c^
	apply_moves(&tc, move_list_slice(&all))
	ng := edge_goal(&tc)
	target := -1
	for gi in 0 ..< 12 {
		if g.paired[gi] {continue}
		if target < 0 || ng.matches[gi] - g.matches[gi] > ng.matches[target] - g.matches[target] {target = gi}
	}
	if target < 0 {return true}
	st.piece[0] = ng.ref[target][0]
	st.piece[1] = ng.ref[target][1]
	st.piece_count = 2
	grp := &t.edge_groups[target]
	for w in 0 ..< grp.wing_count {
		for k in 0 ..< 2 {
			i := int(grp.wings[w].stickers[k])
			if st.kind == .Edges_Guide {h.focus[i] = true; continue}
			// wings that end up in the target edge
			for j in 0 ..< sticker_count(n) {
				if int(p[j]) == i && j != i {h.focus[j] = true}
			}
		}
	}
	return true
}

