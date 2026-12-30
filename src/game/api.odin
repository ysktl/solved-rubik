package game

import "core:strings"
import rk "../rubik"

// Text interface shared with the web layer. Input text goes into `input_buf`
// and results come back as JSON in `output_buf`.

input_buf: [4096]u8
output_buf: [32768]u8
output_len: int

@(private)
out_builder :: proc() -> strings.Builder {
	return strings.builder_from_bytes(output_buf[:])
}

@(private)
finish :: proc(sb: ^strings.Builder) -> int {
	output_len = strings.builder_len(sb^)
	return output_len
}

PHASE_IDS := [rk.Phase]string {
	.Centers      = "centers",
	.Edges        = "edges",
	.Orient       = "orient",
	.Cross        = "cross",
	.First_Layer  = "first_layer",
	.Second_Layer = "second_layer",
	.Yellow_Cross = "yellow_cross",
	.Yellow_Face  = "yellow_face",
	.LL_Corners   = "ll_corners",
	.LL_Edges     = "ll_edges",
	.Solved       = "solved",
}

KIND_IDS := [rk.Step_Kind]string {
	.None              = "none",
	.Rotate            = "rotate",
	.Cross_Edge        = "cross_edge",
	.Corner_Eject      = "corner_eject",
	.Corner_Insert     = "corner_insert",
	.Edge_Eject        = "edge_eject",
	.Edge_Insert_Right = "edge_insert_right",
	.Edge_Insert_Left  = "edge_insert_left",
	.Yellow_Cross_Alg  = "yellow_cross_alg",
	.Sune              = "sune",
	.Corner_Cycle      = "corner_cycle",
	.Edge_Cycle        = "edge_cycle",
	.Final_Turn        = "final_turn",
	.OLL_Parity        = "oll_parity",
	.PLL_Parity        = "pll_parity",
	.Center_Move       = "center_move",
	.Center_Comm       = "center_comm",
	.Edge_Pair         = "edge_pair",
	.Edge_Flip         = "edge_flip",
	.Centers_Guide     = "centers_guide",
	.Edges_Guide       = "edges_guide",
	.Unsupported       = "unsupported",
	.Stuck             = "stuck",
}

COLOR_IDS := [rk.Color]string {
	.Yellow = "yellow",
	.Red    = "red",
	.Green  = "green",
	.White  = "white",
	.Orange = "orange",
	.Blue   = "blue",
}

@(private)
write_seq :: proc(sb: ^strings.Builder, n: int, seq: ^rk.Seq) {
	strings.write_byte(sb, '"')
	rk.format_moves(sb, n, rk.seq_slice(seq))
	strings.write_byte(sb, '"')
}

@(private)
write_step :: proc(sb: ^strings.Builder, n: int, st: ^rk.Step) {
	strings.write_string(sb, `{"phase":"`)
	strings.write_string(sb, PHASE_IDS[st.phase])
	strings.write_string(sb, `","kind":"`)
	strings.write_string(sb, KIND_IDS[st.kind])
	strings.write_string(sb, `","setup":`)
	write_seq(sb, n, &st.setup)
	strings.write_string(sb, `,"alg":`)
	write_seq(sb, n, &st.alg)
	strings.write_string(sb, `,"post":`)
	write_seq(sb, n, &st.post)
	strings.write_string(sb, `,"repeat":`)
	strings.write_int(sb, max(st.repeat, 1))
	strings.write_string(sb, `,"piece":[`)
	for k in 0 ..< st.piece_count {
		if k > 0 {strings.write_byte(sb, ',')}
		strings.write_byte(sb, '"')
		strings.write_string(sb, COLOR_IDS[st.piece[k]])
		strings.write_byte(sb, '"')
	}
	strings.write_string(sb, "]}")
}

status_json :: proc() -> int {
	sb := out_builder()
	n := s.cube.n
	phase := rk.phase_of(&s.cube)
	strings.write_string(&sb, `{"n":`)
	strings.write_int(&sb, n)
	strings.write_string(&sb, `,"busy":`)
	strings.write_string(&sb, busy() ? "true" : "false")
	strings.write_string(&sb, `,"solved":`)
	strings.write_string(&sb, rk.is_solved(&s.cube) ? "true" : "false")
	strings.write_string(&sb, `,"scrambled":`)
	strings.write_string(&sb, s.scrambled ? "true" : "false")
	strings.write_string(&sb, `,"moves":`)
	strings.write_int(&sb, s.move_count)
	strings.write_string(&sb, `,"canUndo":`)
	strings.write_string(&sb, s.history_len > 0 ? "true" : "false")
	strings.write_string(&sb, `,"auto":`)
	strings.write_string(&sb, s.auto_solve ? "true" : "false")
	strings.write_string(&sb, `,"hintActive":`)
	strings.write_string(&sb, s.hint_active ? "true" : "false")
	strings.write_string(&sb, `,"phase":"`)
	strings.write_string(&sb, PHASE_IDS[phase])
	strings.write_string(&sb, `"}`)
	return finish(&sb)
}

// Compute a hint for the current state, show it on the cube and return it
// together with the remaining steps of the phase.
hint_json :: proc() -> int {
	h := rk.hint(&s.cube)
	set_hint(h)
	n := s.cube.n
	sb := out_builder()
	strings.write_string(&sb, `{"step":`)
	write_step(&sb, n, &h.step)
	strings.write_string(&sb, `,"plan":[`)
	plan: [24]rk.Step
	count := rk.phase_plan(&s.cube, plan[:])
	for k in 0 ..< count {
		if k > 0 {strings.write_byte(&sb, ',')}
		write_step(&sb, n, &plan[k])
	}
	strings.write_string(&sb, "]}")
	return finish(&sb)
}

// Animate the currently shown hint step.
play_hint :: proc() -> bool {
	if !s.hint_active || busy() {return false}
	list: rk.Move_List
	rk.step_moves(&s.hint.step, &list)
	if list.count == 0 {return false}
	stop_auto()
	enqueue_list(rk.move_list_slice(&list))
	return true
}

// Queue moves typed in notation. Returns false if the text does not parse.
apply_text :: proc(text: string) -> bool {
	list: rk.Move_List
	if !rk.parse_moves(s.cube.n, text, &list) {return false}
	player_moves(rk.move_list_slice(&list))
	return true
}

// Play hint steps one after another until the cube is solved. Every size and
// every state works: the next step is computed when the previous one ends.
solve_all :: proc() -> bool {
	if busy() || rk.is_solved(&s.cube) {return false}
	clear_hint()
	if !queue_auto_step() {return false}
	s.auto_solve = true
	bump()
	return true
}

stop_solve :: proc() {stop_auto()}
