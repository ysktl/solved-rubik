// Package game owns the interactive 3D cube: rendering with raylib, layer
// turn animation, pointer interaction, undo history and the hint overlay.
// The UI (menus, hint panel) lives in the web layer and talks to this package
// through the procedures in api.odin and input.odin.
package game

import "core:math"
import "core:math/linalg"
import rl "vendored:raylib"
import rlgl "vendored:raylib/rlgl"
import rk "../rubik"

Queued :: struct {
	move:   rk.Move,
	record: bool, // counts as a player move (goes to undo history)
	fast:   bool, // scramble: skip hint tracking
	pace:   f32,  // duration multiplier (1 = normal)
}

QUEUE_MAX :: 1024
HISTORY_MAX :: 4096

// The layer turn being shown: from a queued move or a released drag.
Anim :: struct {
	using q:  Queued,
	from, to: f32, // degrees about the move axis (counter-clockwise positive)
	apply:    bool, // apply `move` to the cube when done
}

State :: struct {
	cube:          rk.Cube,
	queue:         [QUEUE_MAX]Queued,
	queue_head:    int,
	queue_len:     int,
	anim:          Anim,
	anim_t:        f32, // 0..1 progress of the current turn, <0 when idle
	speed:         f32,
	history:       [HISTORY_MAX]rk.Move,
	history_len:   int,
	move_count:    int,
	scrambled:     bool,
	solved_flag:   bool,
	auto_solve:    bool, // keep queueing hint steps until solved
	version:       i32,

	// view: the camera eases toward the target values
	view:          View,
	target:        View,
	spin:          [2]f32, // orbit inertia (yaw, pitch) in radians per second
	width, height: i32,
	px_scale:      f32, // device pixels per CSS pixel
	input_enabled: bool,

	// hint overlay
	hint_active:   bool,
	hint:          rk.Hint,
	hint_move:     rk.Move, // first move of the hint, its layer is outlined
	hint_has_move: bool,
	time:          f32,
}

View :: struct {
	yaw, pitch, zoom: f32,
}

s: State

STICKER_COLORS := [rk.Color]rl.Color {
	.Yellow = {255, 213, 0, 255},
	.Red    = {200, 32, 48, 255},
	.Green  = {0, 160, 90, 255},
	.White  = {245, 245, 245, 255},
	.Orange = {255, 120, 20, 255},
	.Blue   = {20, 80, 200, 255},
}

BACKGROUND :: rl.Color{24, 26, 34, 255}
BODY :: rl.Color{18, 18, 20, 255}

init :: proc(width, height: i32) {
	s.width, s.height = width, height
	s.px_scale = 1
	// No WINDOW_RESIZABLE: the page sizes the canvas (in device pixels).
	rl.SetConfigFlags({.MSAA_4X_HINT})
	rl.InitWindow(width, height, "solved-rubik")
	s.speed = 1
	s.input_enabled = true
	new_game(3)
	s.view = s.target
}

shutdown :: proc() {rl.CloseWindow()}

resize :: proc(w, h: i32, px_scale: f32) {
	if w <= 0 || h <= 0 {return}
	s.width, s.height = w, h
	s.px_scale = clamp(px_scale, 0.5, 4)
	rl.SetWindowSize(w, h)
}

bump :: proc() {s.version += 1}

reset_view :: proc() {
	s.target = {yaw = -0.6, pitch = 0.5, zoom = 1}
	s.spin = {}
}

new_game :: proc(size: int) {
	n := clamp(size, rk.MIN_N, rk.MAX_N)
	rk.cube_init(&s.cube, n)
	s.queue_len = 0
	s.anim_t = -1
	s.history_len = 0
	s.move_count = 0
	s.scrambled = false
	s.solved_flag = true
	s.auto_solve = false
	cancel_drag()
	clear_hint()
	reset_view()
	bump()
}

busy :: proc() -> bool {return s.anim_t >= 0 || s.queue_len > 0 || turning()}

enqueue :: proc(m: rk.Move, record := true, fast := false, pace: f32 = 1) {
	if s.queue_len >= QUEUE_MAX {return}
	p := fast ? 0.27 : pace
	s.queue[(s.queue_head + s.queue_len) % QUEUE_MAX] = {m, record, fast, p}
	s.queue_len += 1
}

enqueue_list :: proc(moves: []rk.Move, record := true, fast := false, pace: f32 = 1) {
	for m in moves {enqueue(m, record, fast, pace)}
}

// A move the player asked for (keys, notation, drag while busy).
player_moves :: proc(moves: []rk.Move) {
	stop_auto()
	enqueue_list(moves)
}

scramble :: proc(seed: u64) {
	new_game(s.cube.n)
	rng := rk.Rng{seed | 1}
	list: rk.Move_List
	rk.scramble(s.cube.n, &rng, rk.scramble_length(s.cube.n), &list)
	enqueue_list(rk.move_list_slice(&list), record = false, fast = true)
	s.scrambled = true
	s.solved_flag = false
	bump()
}

undo :: proc() {
	if s.history_len == 0 || busy() {return}
	stop_auto()
	s.history_len -= 1
	m := s.history[s.history_len]
	enqueue(rk.move_inverse(m), record = false)
	s.move_count = max(s.move_count - 1, 0)
	clear_hint()
	bump()
}

stop_auto :: proc() {
	if !s.auto_solve {return}
	s.auto_solve = false
	bump()
}

clear_hint :: proc() {
	s.hint_active = false
	s.hint_has_move = false
}

set_hint :: proc(h: rk.Hint) {
	s.hint = h
	s.hint_active = true
	list: rk.Move_List
	step := h.step
	rk.step_moves(&step, &list)
	s.hint_has_move = list.count > 0
	if s.hint_has_move {s.hint_move = list.moves[0]}
}

// Queue the next hint step of the auto solver. False when there is none.
queue_auto_step :: proc() -> bool {
	if rk.is_solved(&s.cube) {return false}
	h := rk.hint(&s.cube)
	if !rk.actionable(h.step.kind) {return false}
	list: rk.Move_List
	rk.step_moves(&h.step, &list)
	rk.simplify_moves(&list)
	if list.count == 0 {return false}
	enqueue_list(rk.move_list_slice(&list), pace = s.cube.n > 3 ? 0.3 : 0.5)
	return true
}

// --- frame -------------------------------------------------------------------

update :: proc() {
	dt := min(rl.GetFrameTime(), 0.1)
	s.time += dt
	input_frame(dt)
	update_camera(dt)
	advance_animation(dt)
	draw()
}

turn_duration :: proc(q: Queued) -> f32 {
	base: f32 = 0.22 * q.pace
	if q.move.quarter == 2 {base *= 1.45}
	return base / max(s.speed, 0.1)
}

quarter_degrees :: proc(q: u8) -> f32 {
	switch q % 4 {
	case 1: return 90
	case 2: return 180
	case 3: return -90
	}
	return 0
}

advance_animation :: proc(dt: f32) {
	if s.anim_t < 0 {
		if s.queue_len == 0 || turning() {return}
		q := s.queue[s.queue_head]
		s.queue_head = (s.queue_head + 1) % QUEUE_MAX
		s.queue_len -= 1
		s.anim = {q = q, from = 0, to = quarter_degrees(q.move.quarter), apply = true}
		s.anim_t = 0
	}
	s.anim_t += dt / anim_duration()
	if s.anim_t < 1 {return}
	s.anim_t = -1
	if s.anim.apply {finish_move(s.anim.q)}
	if s.auto_solve && s.queue_len == 0 && !queue_auto_step() {s.auto_solve = false}
	if !busy() {
		was := s.solved_flag
		s.solved_flag = rk.is_solved(&s.cube)
		if s.solved_flag != was {bump()}
	}
	bump()
}

// Released drags finish the remaining angle, queued moves take the usual time.
anim_duration :: proc() -> f32 {
	d := turn_duration(s.anim.q)
	span := abs(s.anim.to - s.anim.from)
	full := abs(quarter_degrees(s.anim.move.quarter))
	if full == 0 {full = 90}
	return max(d * span / full, 0.06)
}

finish_move :: proc(q: Queued) {
	rk.apply_move(&s.cube, q.move)
	if q.record {
		if s.history_len < HISTORY_MAX {
			s.history[s.history_len] = q.move
			s.history_len += 1
		}
		s.move_count += 1
	}
	if s.hint_active && !q.fast {
		// keep the hint only while the player follows it exactly
		if s.hint_has_move && q.move == s.hint_move {
			advance_hint()
		} else if q.record {
			clear_hint()
		}
	}
}

// The player made the hinted move: drop it and highlight the next one.
advance_hint :: proc() {
	list: rk.Move_List
	rk.step_moves(&s.hint.step, &list)
	if list.count <= 1 {clear_hint(); return}
	s.hint_move = list.moves[1]
	// rebuild the remaining moves as a plain sequence
	rest: rk.Seq
	for k in 1 ..< list.count {rk.seq_push(&rest, list.moves[k])}
	s.hint.step.setup = {}
	s.hint.step.post = {}
	s.hint.step.alg = rest
	s.hint.step.repeat = 1
}

// --- camera ------------------------------------------------------------------

PITCH_LIMIT :: 1.5
ZOOM_MIN :: 0.45
ZOOM_MAX :: 2.6

update_camera :: proc(dt: f32) {
	if !orbiting() {
		s.target.yaw += s.spin.x * dt
		s.target.pitch = clamp(s.target.pitch + s.spin.y * dt, -PITCH_LIMIT, PITCH_LIMIT)
		decay := math.exp(-dt * 4.5)
		s.spin *= decay
		if linalg.length(s.spin) < 0.02 {s.spin = {}}
	}
	k := 1 - math.exp(-dt * 22)
	s.view.yaw += (s.target.yaw - s.view.yaw) * k
	s.view.pitch += (s.target.pitch - s.view.pitch) * k
	s.view.zoom += (s.target.zoom - s.view.zoom) * k
}

orbit_by :: proc(dyaw, dpitch: f32) {
	s.target.yaw += dyaw
	s.target.pitch = clamp(s.target.pitch + dpitch, -PITCH_LIMIT, PITCH_LIMIT)
}

zoom_by :: proc(factor: f32) {
	s.target.zoom = clamp(s.target.zoom * factor, ZOOM_MIN, ZOOM_MAX)
}

FOVY :: 35.0

// Distance that keeps the whole cube (and the face letters) in view for the
// current aspect ratio, so portrait phones see all of it too.
camera :: proc() -> rl.Camera3D {
	n := f32(s.cube.n)
	radius := n * 0.8 + 0.7
	half_v := f32(FOVY) * 0.5 * math.RAD_PER_DEG
	aspect := f32(max(s.width, 1)) / f32(max(s.height, 1))
	half_h := math.atan(math.tan(half_v) * aspect)
	dist := radius / math.sin(min(half_v, half_h)) * 1.04 / s.view.zoom
	cp := math.cos(s.view.pitch)
	pos := rl.Vector3 {
		dist * cp * math.sin(s.view.yaw),
		dist * math.sin(s.view.pitch),
		dist * cp * math.cos(s.view.yaw),
	}
	return {position = pos, target = {0, 0, 0}, up = {0, 1, 0}, fovy = FOVY, projection = .PERSPECTIVE}
}

// --- drawing -----------------------------------------------------------------

// The layers currently drawn rotated, if any.
Turning_Layers :: struct {
	active: bool,
	axis:   int,
	lo, hi: int,
	angle:  f32,
}

turning_layers :: proc() -> (t: Turning_Layers) {
	if d, ok := live_turn(); ok {return d}
	if s.anim_t < 0 {return}
	m := s.anim.move
	t = {true, int(m.axis), int(m.lo), int(m.hi), 0}
	t.angle = s.anim.from + (s.anim.to - s.anim.from) * ease(clamp(s.anim_t, 0, 1))
	return
}

in_layers :: proc(t: ^Turning_Layers, coord: f32) -> bool {
	if !t.active {return false}
	n := s.cube.n
	layer := clamp(int(math.floor(coord + f32(n) / 2)), 0, n - 1)
	return layer >= t.lo && layer <= t.hi
}

ease :: proc(t: f32) -> f32 {return t * t * (3 - 2 * t)}

draw :: proc() {
	rl.BeginDrawing()
	rl.ClearBackground(BACKGROUND)
	cam := camera()
	rl.BeginMode3D(cam)

	turn := turning_layers()
	axis_vec: [3]f32
	if turn.active {axis_vec[turn.axis] = 1}
	for pass in 0 ..< 2 {
		rotating := pass == 1
		if rotating {
			if !turn.active {break}
			rlgl.PushMatrix()
			rlgl.Rotatef(turn.angle, axis_vec.x, axis_vec.y, axis_vec.z)
		}
		draw_bodies(&turn, rotating)
		draw_stickers(&turn, rotating)
		if rotating {rlgl.PopMatrix()}
	}
	rl.EndMode3D()
	draw_face_labels(cam)
	rl.EndDrawing()
}

draw_bodies :: proc(turn: ^Turning_Layers, rotating: bool) {
	n := s.cube.n
	half := f32(n - 1) / 2
	for x in 0 ..< n {
		for y in 0 ..< n {
			for z in 0 ..< n {
				surface := x == 0 || y == 0 || z == 0 || x == n - 1 || y == n - 1 || z == n - 1
				// inner cubies only matter when a slice is open
				if !surface && !turn.active {continue}
				p := [3]f32{f32(x) - half, f32(y) - half, f32(z) - half}
				if in_layers(turn, p[turn.axis]) != rotating {continue}
				rl.DrawCubeV(p, {0.98, 0.98, 0.98}, BODY)
			}
		}
	}
}

sticker_center :: proc(n: int, i: int) -> (center: [3]f32, normal: [3]f32) {
	pos, nrm := rk.sticker_pos(n, i)
	center = {f32(pos.x), f32(pos.y), f32(pos.z)} * 0.5
	normal = {f32(nrm.x), f32(nrm.y), f32(nrm.z)}
	return
}

draw_stickers :: proc(turn: ^Turning_Layers, rotating: bool) {
	n := s.cube.n
	pulse := 0.5 + 0.5 * math.sin(s.time * 6)
	dim := s.hint_active && count_focus() > 0
	idle := !busy()
	for i in 0 ..< rk.sticker_count(n) {
		c, nrm := sticker_center(n, i)
		cubie := c - nrm * 0.5
		if in_layers(turn, cubie[turn.axis]) != rotating {continue}

		size := [3]f32{0.86, 0.86, 0.86}
		for k in 0 ..< 3 {if nrm[k] != 0 {size[k] = 0.02}}
		col := STICKER_COLORS[s.cube.stickers[i]]
		focus := s.hint_active && s.hint.focus[i]
		if focus {
			col = lerp_color(col, {255, 255, 255, 255}, 0.15 + 0.35 * pulse)
		} else if dim {
			col = lerp_color(col, BODY, 0.22)
		}
		if i == hovered_sticker() {col = lerp_color(col, {255, 255, 255, 255}, 0.28)}
		rl.DrawCubeV(c + nrm * 0.01, size, col)
		if focus {
			rl.DrawCubeWiresV(c + nrm * 0.02, size + {0.04, 0.04, 0.04}, {255, 255, 255, 255})
		}
		if s.hint_has_move && idle && rk.move_touches(n, s.hint_move, i) {
			rl.DrawCubeWiresV(c + nrm * 0.025, size, {255, 196, 0, u8(140 + 115 * pulse)})
		}
	}
}

@(private)
focus_total: int
@(private)
focus_frame: f32 = -1

count_focus :: proc() -> int {
	if focus_frame == s.time {return focus_total}
	focus_frame = s.time
	focus_total = 0
	for i in 0 ..< rk.sticker_count(s.cube.n) {if s.hint.focus[i] {focus_total += 1}}
	return focus_total
}

lerp_color :: proc(a, b: rl.Color, amount: f32) -> rl.Color {
	t := clamp(amount, 0, 1)
	return {
		u8(f32(a.r) + (f32(b.r) - f32(a.r)) * t),
		u8(f32(a.g) + (f32(b.g) - f32(a.g)) * t),
		u8(f32(a.b) + (f32(b.b) - f32(a.b)) * t),
		255,
	}
}

// Face letters (U R F D L B) next to the faces that look at the camera, so
// the notation in hints maps onto what the player sees.
draw_face_labels :: proc(cam: rl.Camera3D) {
	n := f32(s.cube.n)
	letters := [rk.Face]cstring{.U = "U", .R = "R", .F = "F", .D = "D", .L = "L", .B = "B"}
	for f in rk.Face {
		nv := rk.FACE_NORMAL[f]
		normal := [3]f32{f32(nv.x), f32(nv.y), f32(nv.z)}
		to_cam := linalg.normalize(cam.position - normal * n * 0.5)
		if linalg.dot(to_cam, normal) < 0.25 {continue}
		p := rl.GetWorldToScreen(normal * (n * 0.5 + 0.55), cam)
		size := i32(22 * s.px_scale)
		w := rl.MeasureText(letters[f], size)
		rl.DrawText(letters[f], i32(p.x) - w / 2, i32(p.y) - size / 2, size, {200, 205, 220, 200})
	}
}
