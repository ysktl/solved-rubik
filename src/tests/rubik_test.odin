package rubik_tests

import "core:fmt"
import "core:strings"
import "core:testing"
import "core:time"
import rk "../rubik"

apply_text :: proc(t: ^testing.T, c: ^rk.Cube, text: string) {
	list: rk.Move_List
	ok := rk.parse_moves(c.n, text, &list)
	testing.expect(t, ok, text)
	rk.apply_moves(c, rk.move_list_slice(&list))
}

@(test)
move_order_is_four :: proc(t: ^testing.T) {
	for n in rk.MIN_N ..= rk.MAX_N {
		c := rk.cube_make(n)
		for text in ([]string{"R", "U", "F", "L", "D", "B", "x", "Rw", "2R"}) {
			if text == "2R" && n < 3 {continue}
			for _ in 0 ..< 4 {apply_text(t, &c, text)}
			testing.expectf(t, rk.is_solved(&c), "n=%d %s^4", n, text)
		}
	}
}

@(test)
sexy_move_order_is_six :: proc(t: ^testing.T) {
	c := rk.cube_make(3)
	for _ in 0 ..< 6 {apply_text(t, &c, "R U R' U'")}
	testing.expect(t, rk.is_solved(&c))
	apply_text(t, &c, "R U R' U'")
	testing.expect(t, !rk.is_solved(&c))
}

@(test)
r_moves_front_to_up :: proc(t: ^testing.T) {
	c := rk.cube_make(3)
	apply_text(t, &c, "R")
	// right column of U now shows the front color (green)
	testing.expect_value(t, c.stickers[rk.sticker_index(3, .U, 0, 2)], rk.Color.Green)
	testing.expect_value(t, c.stickers[rk.sticker_index(3, .U, 0, 0)], rk.Color.Yellow)
	c = rk.cube_make(3)
	apply_text(t, &c, "U")
	// U clockwise: front row receives the right face color
	testing.expect_value(t, c.stickers[rk.sticker_index(3, .F, 0, 0)], rk.Color.Red)
}

@(test)
notation_round_trip :: proc(t: ^testing.T) {
	cases := [][2]string {
		{"R U' F2 L D' B", "3"},
		{"Rw 3Rw' 2R 2-3R2 Uw2 x y' z2", "6"},
		{"M E' S2 r u'", "3"},
	}
	for cs in cases {
		n := int(cs[1][0] - '0')
		list: rk.Move_List
		testing.expect(t, rk.parse_moves(n, cs[0], &list), cs[0])
		buf: [256]u8
		sb := strings.builder_from_bytes(buf[:])
		rk.format_moves(&sb, n, rk.move_list_slice(&list))
		back: rk.Move_List
		testing.expect(t, rk.parse_moves(n, strings.to_string(sb), &back))
		testing.expect_value(t, back.count, list.count)
		for k in 0 ..< list.count {testing.expect_value(t, back.moves[k], list.moves[k])}
	}
	bad: rk.Move_List
	testing.expect(t, !rk.parse_moves(3, "R Q", &bad))
	testing.expect(t, !rk.parse_moves(3, "4R", &bad))
}

// Follow hints until solved; every hint must make progress.
solve_by_hints :: proc(t: ^testing.T, c: ^rk.Cube, label: string, seed: u64, max_steps := 400) -> bool {
	for steps in 0 ..< max_steps {
		if rk.is_solved(c) {return true}
		h := rk.hint(c)
		if !rk.actionable(h.step.kind) {
			testing.expectf(t, false, "%s seed=%d: no hint (kind=%v phase=%v) after %d steps", label, seed, h.step.kind, h.step.phase, steps)
			return false
		}
		rk.apply_step(c, &h.step)
	}
	testing.expectf(t, false, "%s seed=%d: too many steps", label, seed)
	return false
}

@(test)
hints_solve_random_3x3 :: proc(t: ^testing.T) {
	rng := rk.Rng{12345}
	for i in 0 ..< 300 {
		c := rk.cube_make(3)
		seed := rng.state
		list: rk.Move_List
		rk.scramble(3, &rng, 25, &list)
		rk.apply_moves(&c, rk.move_list_slice(&list))
		if i % 3 == 0 {apply_text(t, &c, "x z'")} // start in a wrong orientation
		if !solve_by_hints(t, &c, "3x3", seed) {return}
	}
}

@(test)
phase_plan_covers_phase :: proc(t: ^testing.T) {
	rng := rk.Rng{777}
	c := rk.cube_make(3)
	list: rk.Move_List
	rk.scramble(3, &rng, 25, &list)
	rk.apply_moves(&c, rk.move_list_slice(&list))
	for _ in 0 ..< 20 {
		if rk.is_solved(&c) {break}
		phase := rk.phase_of(&c)
		plan: [32]rk.Step
		count := rk.phase_plan(&c, plan[:])
		testing.expectf(t, count > 0, "empty plan for %v", phase)
		for k in 0 ..< count {rk.apply_step(&c, &plan[k])}
		testing.expectf(t, rk.phase_of(&c) > phase, "plan did not finish %v", phase)
	}
	testing.expect(t, rk.is_solved(&c))
}

// A reduced big cube: scramble with outer-layer turns only, plus parities.
reduced_scramble :: proc(t: ^testing.T, n: int, rng: ^rk.Rng, with_parity: bool) -> rk.Cube {
	c := rk.cube_make(n)
	faces := "URFDLB"
	for k in 0 ..< 40 {
		f := faces[rk.rng_int(rng, 6)]
		buf := [2]u8{f, ' '}
		apply_text(t, &c, string(buf[:1]))
		if with_parity && n % 2 == 0 && k % 13 == 5 {
			if rk.rng_int(rng, 2) == 0 {
				s := rk.oll_parity(n)
				rk.apply_moves(&c, s.moves[:s.count])
			} else {
				s := rk.pll_parity(n)
				rk.apply_moves(&c, s.moves[:s.count])
			}
		}
	}
	return c
}

@(test)
parity_algs_keep_reduction :: proc(t: ^testing.T) {
	for n in ([]int{4, 6}) {
		c := rk.cube_make(n)
		s := rk.oll_parity(n)
		rk.apply_moves(&c, s.moves[:s.count])
		testing.expectf(t, rk.centers_solved(&c), "n=%d oll parity breaks centers", n)
		testing.expectf(t, rk.edges_paired(&c), "n=%d oll parity breaks pairing", n)
		v := rk.virtual_cube(&c)
		testing.expectf(t, rk.u_edges_oriented(&v) == 3, "n=%d oll parity should flip one edge (got %d)", n, rk.u_edges_oriented(&v))

		c = rk.cube_make(n)
		s = rk.pll_parity(n)
		rk.apply_moves(&c, s.moves[:s.count])
		testing.expectf(t, rk.centers_solved(&c), "n=%d pll parity breaks centers", n)
		testing.expectf(t, rk.edges_paired(&c), "n=%d pll parity breaks pairing", n)
		v = rk.virtual_cube(&c)
		testing.expectf(t, rk.phase_3x3(&v) == .LL_Edges, "n=%d pll parity phase %v", n, rk.phase_3x3(&v))
	}
}

@(test)
hints_solve_reduced_big_cubes :: proc(t: ^testing.T) {
	rng := rk.Rng{4242}
	for n in 4 ..= 6 {
		for _ in 0 ..< 60 {
			seed := rng.state
			c := reduced_scramble(t, n, &rng, true)
			if !solve_by_hints(t, &c, "big", seed) {return}
		}
	}
}

@(test)
big_cube_phases :: proc(t: ^testing.T) {
	c := rk.cube_make(4)
	testing.expect_value(t, rk.phase_of(&c), rk.Phase.Solved)
	apply_text(t, &c, "2R")
	testing.expect_value(t, rk.phase_of(&c), rk.Phase.Centers)
	h := rk.hint(&c)
	testing.expect(t, h.step.kind == .Center_Move || h.step.kind == .Center_Comm)
	c = rk.cube_make(5)
	apply_text(t, &c, "Rw U R' U' Rw'")
	testing.expect(t, rk.phase_of(&c) <= .Edges)
}

// Fully scrambled big cubes: centers, edge pairing, then the 3x3 stage, all
// from hints alone.
@(test)
hints_solve_scrambled_big_cubes :: proc(t: ^testing.T) {
	rng := rk.Rng{9001}
	for n in 4 ..= rk.MAX_N {
		runs := n <= 5 ? 12 : 6
		start := time.now()
		total_moves := 0
		for _ in 0 ..< runs {
			seed := rng.state
			c := rk.cube_make(n)
			list: rk.Move_List
			rk.scramble(n, &rng, rk.scramble_length(n), &list)
			rk.apply_moves(&c, rk.move_list_slice(&list))
			steps := 0
			for steps < 1500 && !rk.is_solved(&c) {
				h := rk.hint(&c)
				if !rk.actionable(h.step.kind) {
					testing.expectf(t, false, "n=%d seed=%d: no hint (kind=%v phase=%v) after %d steps", n, seed, h.step.kind, h.step.phase, steps)
					return
				}
				moves: rk.Move_List
				rk.step_moves(&h.step, &moves)
				total_moves += moves.count
				rk.apply_step(&c, &h.step)
				steps += 1
			}
			if !testing.expectf(t, rk.is_solved(&c), "n=%d seed=%d: not solved after %d steps", n, seed, steps) {return}
		}
		elapsed := time.since(start)
		fmt.printfln("n=%d: %d solves, avg %d moves, %v per solve", n, runs, total_moves / runs, elapsed / time.Duration(runs))
	}
}

@(test)
flip_algs_exist :: proc(t: ^testing.T) {
	for n in 5 ..= rk.MAX_N {
		testing.expectf(t, rk.flip_count(n) > 0, "n=%d: no edge flip algorithm", n)
	}
}

@(test)
rotated_moves_match_rotated_stickers :: proc(t: ^testing.T) {
	for n in ([]int{3, 4, 5}) {
		for r in 0 ..< rk.ROTATION_COUNT {
			list: rk.Move_List
			rk.parse_moves(n, "R U' 2F Bw D2 x", &list)
			p := rk.seq_perm(n, rk.move_list_slice(&list))
			rot: rk.Move_List
			for m in rk.move_list_slice(&list) {rk.move_list_push(&rot, rk.rotate_move(n, m, rk.rotation(r)))}
			q := rk.seq_perm(n, rk.move_list_slice(&rot))
			for i in 0 ..< rk.sticker_count(n) {
				ri := rk.rot_sticker(n, r, i)
				if !testing.expectf(t, int(q[ri]) == rk.rot_sticker(n, r, int(p[i])), "n=%d r=%d sticker %d", n, r, i) {return}
			}
		}
	}
}

