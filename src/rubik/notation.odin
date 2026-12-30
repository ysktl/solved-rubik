package rubik

import "core:strings"

// Move notation (WCA style, extended for big cubes):
//   R U F L D B        outer face turns, suffix ' (counter-clockwise) or 2
//   Rw / r             two outer layers (lowercase = Rw)
//   3Rw                three outer layers
//   2R                 only the 2nd layer from R
//   2-3R               inner layers 2..3 from R
//   M E S              all inner layers (following L, D, F)
//   x y z              whole cube rotation (following R, U, F)

MAX_MOVES :: 512

Move_List :: struct {
	count: int,
	moves: [MAX_MOVES]Move,
}

move_list_push :: proc(l: ^Move_List, m: Move) {
	if l.count < MAX_MOVES {
		l.moves[l.count] = m
		l.count += 1
	}
}

move_list_slice :: proc(l: ^Move_List) -> []Move {return l.moves[:l.count]}

@(private)
Face_Spec :: struct {
	axis:     Axis,
	positive: bool,
}

@(private)
face_spec :: proc(ch: u8) -> (Face_Spec, bool) {
	switch ch {
	case 'R', 'r': return {.X, true}, true
	case 'L', 'l': return {.X, false}, true
	case 'U', 'u': return {.Y, true}, true
	case 'D', 'd': return {.Y, false}, true
	case 'F', 'f': return {.Z, true}, true
	case 'B', 'b': return {.Z, false}, true
	}
	return {}, false
}

// Build a move from a face, a 1-based depth range counted from that face and
// a clockwise quarter count (1 = clockwise, 2 = half, 3 = counter-clockwise).
face_move :: proc(n: int, spec_face: Face, from_depth, to_depth: int, cw_quarters: int) -> Move {
	spec: Face_Spec
	switch spec_face {
	case .R: spec = {.X, true}
	case .L: spec = {.X, false}
	case .U: spec = {.Y, true}
	case .D: spec = {.Y, false}
	case .F: spec = {.Z, true}
	case .B: spec = {.Z, false}
	}
	return spec_move(n, spec, from_depth, to_depth, cw_quarters)
}

@(private)
spec_move :: proc(n: int, spec: Face_Spec, from, to: int, cw: int) -> Move {
	a := clamp(from, 1, n)
	b := clamp(to, a, n)
	m: Move
	m.axis = spec.axis
	if spec.positive {
		m.lo = u8(n - b)
		m.hi = u8(n - a)
		m.quarter = u8(((4 - cw % 4) % 4))
	} else {
		m.lo = u8(a - 1)
		m.hi = u8(b - 1)
		m.quarter = u8(cw % 4)
	}
	return m
}

is_space :: proc(ch: u8) -> bool {return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == ','}

// Parse a whitespace separated move sequence. Returns ok=false on the first
// invalid token (the moves parsed so far stay in `out`).
parse_moves :: proc(n: int, text: string, out: ^Move_List) -> (ok: bool) {
	i := 0
	for i < len(text) {
		for i < len(text) && is_space(text[i]) {i += 1}
		if i >= len(text) {break}
		start := i
		for i < len(text) && !is_space(text[i]) && text[i] != '(' && text[i] != ')' {i += 1}
		if i == start {i += 1; continue} // skip parentheses
		m, tok_ok := parse_token(n, text[start:i])
		if !tok_ok {return false}
		move_list_push(out, m)
	}
	return true
}

@(private)
read_int :: proc(s: string, i: ^int) -> (v: int, ok: bool) {
	for i^ < len(s) && s[i^] >= '0' && s[i^] <= '9' {
		v = v * 10 + int(s[i^] - '0')
		i^ += 1
		ok = true
	}
	return
}

parse_token :: proc(n: int, tok: string) -> (m: Move, ok: bool) {
	i := 0
	first, has_first := read_int(tok, &i)
	second, has_second := 0, false
	if has_first && i < len(tok) && tok[i] == '-' {
		i += 1
		second, has_second = read_int(tok, &i)
		if !has_second {return}
	}
	if i >= len(tok) {return}
	ch := tok[i]
	i += 1

	cw := 1
	// suffix: optional amount then optional prime
	parse_suffix :: proc(tok: string, i: ^int, cw: ^int) -> bool {
		if i^ < len(tok) && tok[i^] >= '0' && tok[i^] <= '9' {
			cw^ = int(tok[i^] - '0')
			i^ += 1
		}
		if i^ < len(tok) && (tok[i^] == '\'' || tok[i^] == '`') {
			cw^ = -cw^
			i^ += 1
		}
		return i^ == len(tok)
	}

	switch ch {
	case 'x', 'y', 'z':
		if has_first {return}
		if !parse_suffix(tok, &i, &cw) {return}
		axis := Axis(ch - 'x')
		return spec_move(n, {axis, true}, 1, n, (cw % 4 + 4) % 4), true
	case 'M', 'E', 'S':
		if has_first || n < 3 {return}
		if !parse_suffix(tok, &i, &cw) {return}
		spec: Face_Spec
		switch ch {
		case 'M': spec = {.X, false}
		case 'E': spec = {.Y, false}
		case 'S': spec = {.Z, true}
		}
		return spec_move(n, spec, 2, n - 1, (cw % 4 + 4) % 4), true
	}

	spec, is_face := face_spec(ch)
	if !is_face {return}
	lower := ch >= 'a' && ch <= 'z'
	wide := lower
	if i < len(tok) && tok[i] == 'w' {
		if lower {return}
		wide = true
		i += 1
	}
	if !parse_suffix(tok, &i, &cw) {return}
	q := (cw % 4 + 4) % 4

	a, b := 1, 1
	switch {
	case has_second:
		if wide {return}
		a, b = first, second
	case wide:
		b = has_first ? first : 2
	case has_first:
		a, b = first, first
	}
	if a < 1 || b > n || a > b {return}
	return spec_move(n, spec, a, b, q), true
}

// Write a move in notation form into the builder.
format_move :: proc(sb: ^strings.Builder, n: int, m: Move) {
	q := int(m.quarter) % 4
	lo, hi := int(m.lo), int(m.hi)
	pos_letters := [Axis]u8{.X = 'R', .Y = 'U', .Z = 'F'}
	neg_letters := [Axis]u8{.X = 'L', .Y = 'D', .Z = 'B'}
	rot_letters := [Axis]u8{.X = 'x', .Y = 'y', .Z = 'z'}

	positive := true
	switch {
	case lo == 0 && hi == n - 1:
		strings.write_byte(sb, rot_letters[m.axis])
	case hi == n - 1:
		depth := n - lo
		if depth > 2 {strings.write_int(sb, depth)}
		strings.write_byte(sb, pos_letters[m.axis])
		if depth > 1 {strings.write_byte(sb, 'w')}
	case lo == 0:
		positive = false
		depth := hi + 1
		if depth > 2 {strings.write_int(sb, depth)}
		strings.write_byte(sb, neg_letters[m.axis])
		if depth > 1 {strings.write_byte(sb, 'w')}
	case n == 3:
		// middle layer of a 3x3: M follows L, E follows D, S follows F
		switch m.axis {
		case .X: strings.write_byte(sb, 'M'); positive = false
		case .Y: strings.write_byte(sb, 'E'); positive = false
		case .Z: strings.write_byte(sb, 'S')
		}
	case:
		a, b := n - hi, n - lo
		strings.write_int(sb, a)
		if b != a {
			strings.write_byte(sb, '-')
			strings.write_int(sb, b)
		}
		strings.write_byte(sb, pos_letters[m.axis])
	}
	cw := positive ? (4 - q) % 4 : q
	switch cw {
	case 2: strings.write_byte(sb, '2')
	case 3: strings.write_byte(sb, '\'')
	}
}

format_moves :: proc(sb: ^strings.Builder, n: int, moves: []Move) {
	for m, k in moves {
		if k > 0 {strings.write_byte(sb, ' ')}
		format_move(sb, n, m)
	}
}

// Merge consecutive turns of the same layers and drop identity turns.
simplify_moves :: proc(l: ^Move_List) {
	out := 0
	for k in 0 ..< l.count {
		m := l.moves[k]
		if out > 0 {
			p := &l.moves[out - 1]
			if p.axis == m.axis && p.lo == m.lo && p.hi == m.hi {
				p.quarter = u8((int(p.quarter) + int(m.quarter)) % 4)
				if p.quarter == 0 {out -= 1}
				continue
			}
		}
		if m.quarter % 4 == 0 {continue}
		l.moves[out] = m
		out += 1
	}
	l.count = out
}
