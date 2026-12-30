// Package game owns the interactive 3D cube: rendering with raylib, layer
// turn animation, mouse interaction, undo history and the hint overlay.
// The UI (menus, hint panel) lives in the web layer and talks to this package
// through the procedures in api.odin.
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

Drag_Mode :: enum {None, Orbit, Sticker}

State :: struct {
	cube:           rk.Cube,
	queue:          [QUEUE_MAX]Queued,
	queue_head:     int,
	queue_len:      int,
	anim:           Queued,
	anim_t:         f32, // 0..1 progress of the current turn, <0 when idle
	speed:          f32,
	history:        rk.Move_List,
	move_count:     int,
	scrambled:      bool,
	solved_flag:    bool,
	version:        i32,

	// view
	yaw, pitch:     f32,
	zoom:           f32,
	width, height:  i32,
	input_enabled:  bool,

	// interaction
	drag:           Drag_Mode,
	drag_start:     rl.Vector2,
	drag_normal:    [3]f32,
	drag_point:     [3]f32,
	drag_done:      bool,

	// hint overlay
	hint_active:    bool,
	hint:           rk.Hint,
	hint_move:      rk.Move, // first move of the hint, its layer is outlined
	hint_has_move:  bool,
	time:           f32,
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
	rl.SetConfigFlags({.MSAA_4X_HINT, .WINDOW_RESIZABLE})
	rl.InitWindow(width, height, "solved-rubik")
	s.speed = 1
	s.input_enabled = true
	new_game(3)
}

shutdown :: proc() {rl.CloseWindow()}

resize :: proc(w, h: i32) {
	if w <= 0 || h <= 0 {return}
	s.width, s.height = w, h
	rl.SetWindowSize(w, h)
}

bump :: proc() {s.version += 1}

reset_view :: proc() {
	s.yaw = -0.6
	s.pitch = 0.5
	s.zoom = 1
}

new_game :: proc(size: int) {
	n := clamp(size, rk.MIN_N, rk.MAX_N)
	rk.cube_init(&s.cube, n)
	s.queue_len = 0
	s.anim_t = -1
	s.history = {}
	s.move_count = 0
	s.scrambled = false
	s.solved_flag = true
	clear_hint()
	reset_view()
	bump()
}

busy :: proc() -> bool {return s.anim_t >= 0 || s.queue_len > 0}

enqueue :: proc(m: rk.Move, record := true, fast := false, pace: f32 = 1) {
	if s.queue_len >= QUEUE_MAX {return}
	p := fast ? 0.27 : pace
	s.queue[(s.queue_head + s.queue_len) % QUEUE_MAX] = {m, record, fast, p}
	s.queue_len += 1
}

enqueue_list :: proc(moves: []rk.Move, record := true, fast := false, pace: f32 = 1) {
	for m in moves {enqueue(m, record, fast, pace)}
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
	if s.history.count == 0 || busy() {return}
	s.history.count -= 1
	m := s.history.moves[s.history.count]
	enqueue(rk.move_inverse(m), record = false)
	s.move_count = max(s.move_count - 1, 0)
	clear_hint()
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

// --- frame -------------------------------------------------------------------

update :: proc() {
	dt := rl.GetFrameTime()
	s.time += dt
	handle_input()
	advance_animation(dt)
	draw()
}

turn_duration :: proc(q: Queued) -> f32 {
	base: f32 = 0.22 * q.pace
	if q.move.quarter == 2 {base *= 1.45}
	return base / max(s.speed, 0.1)
}

advance_animation :: proc(dt: f32) {
	if s.anim_t < 0 {
		if s.queue_len == 0 {return}
		s.anim = s.queue[s.queue_head]
		s.queue_head = (s.queue_head + 1) % QUEUE_MAX
		s.queue_len -= 1
		s.anim_t = 0
	}
	s.anim_t += dt / turn_duration(s.anim)
	if s.anim_t < 1 {return}

	rk.apply_move(&s.cube, s.anim.move)
	if s.anim.record {
		rk.move_list_push(&s.history, s.anim.move)
		s.move_count += 1
	}
	s.anim_t = -1
	if s.hint_active && !s.anim.fast {
		// keep the hint only while the player follows it exactly
		if s.hint_has_move && s.anim.move == s.hint_move {
			advance_hint()
		} else if s.anim.record {
			clear_hint()
		}
	}
	if !busy() {
		was := s.solved_flag
		s.solved_flag = rk.is_solved(&s.cube)
		if s.solved_flag != was {bump()}
	}
	bump()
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
	s.hint.step.alg = rest
	s.hint.step.repeat = 1
}

// --- camera ------------------------------------------------------------------

camera :: proc() -> rl.Camera3D {
	n := f32(s.cube.n)
	dist := (n * 2.9 + 3) / s.zoom
	cp := math.cos(s.pitch)
	pos := rl.Vector3{dist * cp * math.sin(s.yaw), dist * math.sin(s.pitch), dist * cp * math.cos(s.yaw)}
	return {position = pos, target = {0, 0, 0}, up = {0, 1, 0}, fovy = 35, projection = .PERSPECTIVE}
}

// --- input -------------------------------------------------------------------

handle_input :: proc() {
	if !s.input_enabled {s.drag = .None; return}
	mouse := rl.GetMousePosition()
	wheel := rl.GetMouseWheelMove()
	if wheel != 0 {s.zoom = clamp(s.zoom * (1 + wheel * 0.08), 0.5, 2.2)}

	if rl.IsMouseButtonPressed(.LEFT) || rl.IsMouseButtonPressed(.RIGHT) {
		s.drag_start = mouse
		s.drag_done = false
		s.drag = .Orbit
		if rl.IsMouseButtonPressed(.LEFT) {
			half := f32(s.cube.n) / 2
			ray := rl.GetScreenToWorldRay(mouse, camera())
			hit := rl.GetRayCollisionBox(ray, {{-half, -half, -half}, {half, half, half}})
			if hit.hit {
				s.drag = .Sticker
				s.drag_point = hit.point
				s.drag_normal = {math.round(hit.normal.x), math.round(hit.normal.y), math.round(hit.normal.z)}
			}
		}
	}
	if !rl.IsMouseButtonDown(.LEFT) && !rl.IsMouseButtonDown(.RIGHT) {s.drag = .None; return}

	delta := rl.GetMouseDelta()
	switch s.drag {
	case .None:
	case .Orbit:
		s.yaw -= delta.x * 0.008
		s.pitch = clamp(s.pitch + delta.y * 0.008, -1.45, 1.45)
	case .Sticker:
		if s.drag_done {return}
		total := mouse - s.drag_start
		if linalg.length(total) < 14 {return}
		s.drag_done = true
		sticker_drag(total)
	}
}

// Turn the layer under the grabbed sticker in the drag direction.
sticker_drag :: proc(screen_dir: rl.Vector2) {
	cam := camera()
	normal := s.drag_normal
	p0 := rl.GetWorldToScreen(s.drag_point, cam)
	best_dot: f32 = -2
	best_dir: [3]f32
	for axis in 0 ..< 3 {
		if normal[axis] != 0 {continue}
		for sign in ([]f32{1, -1}) {
			d: [3]f32
			d[axis] = sign
			p1 := rl.GetWorldToScreen(s.drag_point + d * 0.5, cam)
			sd := p1 - p0
			l := linalg.length(sd)
			if l < 1e-3 {continue}
			score := linalg.dot(sd / l, linalg.normalize(screen_dir))
			if score > best_dot {best_dot = score; best_dir = d}
		}
	}
	rot := linalg.cross(normal, best_dir) // rotating +90 about rot moves the normal toward the drag
	axis := 0
	for k in 0 ..< 3 {if rot[k] != 0 {axis = k}}
	n := s.cube.n
	layer := clamp(int(math.floor(s.drag_point[axis] + f32(n) / 2)), 0, n - 1)
	q: u8 = rot[axis] > 0 ? 1 : 3
	enqueue({rk.Axis(axis), u8(layer), u8(layer), q})
}

// --- drawing -----------------------------------------------------------------

in_anim_layer :: proc(axis: int, coord: f32) -> bool {
	if s.anim_t < 0 {return false}
	m := s.anim.move
	if int(m.axis) != axis {return false}
	n := s.cube.n
	layer := clamp(int(math.floor(coord + f32(n) / 2)), 0, n - 1)
	return layer >= int(m.lo) && layer <= int(m.hi)
}

ease :: proc(t: f32) -> f32 {return t * t * (3 - 2 * t)}

draw :: proc() {
	rl.BeginDrawing()
	rl.ClearBackground(BACKGROUND)
	cam := camera()
	rl.BeginMode3D(cam)

	angle: f32 = 0
	axis_vec: [3]f32
	if s.anim_t >= 0 {
		q := f32(s.anim.move.quarter)
		if q == 3 {q = -1}
		angle = ease(clamp(s.anim_t, 0, 1)) * q * 90
		axis_vec[int(s.anim.move.axis)] = 1
	}
	for pass in 0 ..< 2 {
		rotating := pass == 1
		if rotating {
			if s.anim_t < 0 {break}
			rlgl.PushMatrix()
			rlgl.Rotatef(angle, axis_vec.x, axis_vec.y, axis_vec.z)
		}
		draw_bodies(rotating)
		draw_stickers(rotating)
		if rotating {rlgl.PopMatrix()}
	}
	rl.EndMode3D()
	draw_face_labels(cam)
	rl.EndDrawing()
}

draw_bodies :: proc(rotating: bool) {
	n := s.cube.n
	half := f32(n - 1) / 2
	for x in 0 ..< n {
		for y in 0 ..< n {
			for z in 0 ..< n {
				surface := x == 0 || y == 0 || z == 0 || x == n - 1 || y == n - 1 || z == n - 1
				// inner cubies only matter when a slice is open
				if !surface && s.anim_t < 0 {continue}
				p := [3]f32{f32(x) - half, f32(y) - half, f32(z) - half}
				anim := s.anim_t >= 0 && in_anim_layer(int(s.anim.move.axis), p[int(s.anim.move.axis)])
				if anim != rotating {continue}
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

draw_stickers :: proc(rotating: bool) {
	n := s.cube.n
	pulse := 0.5 + 0.5 * math.sin(s.time * 6)
	for i in 0 ..< rk.sticker_count(n) {
		c, nrm := sticker_center(n, i)
		cubie := c - nrm * 0.5
		anim := s.anim_t >= 0 && in_anim_layer(int(s.anim.move.axis), cubie[int(s.anim.move.axis)])
		if anim != rotating {continue}

		size := [3]f32{0.86, 0.86, 0.86}
		for k in 0 ..< 3 {if nrm[k] != 0 {size[k] = 0.02}}
		col := STICKER_COLORS[s.cube.stickers[i]]
		focus := s.hint_active && s.hint.focus[i]
		if focus {
			col = lerp_color(col, {255, 255, 255, 255}, 0.15 + 0.35 * pulse)
		} else if s.hint_active && count_focus() > 0 {
			col = lerp_color(col, BODY, 0.22)
		}
		rl.DrawCubeV(c + nrm * 0.01, size, col)
		if focus {
			rl.DrawCubeWiresV(c + nrm * 0.02, size + {0.04, 0.04, 0.04}, {255, 255, 255, 255})
		}
		if s.hint_has_move && !busy() && rk.move_touches(n, s.hint_move, i) {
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
		size: i32 = 22
		w := rl.MeasureText(letters[f], size)
		rl.DrawText(letters[f], i32(p.x) - w / 2, i32(p.y) - size / 2, size, {200, 205, 220, 200})
	}
}
