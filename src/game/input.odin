package game

// Pointer input, fed by the page's Pointer Events (mouse, touch and pen) in
// device pixels:
//   - press a sticker and drag: the layer follows the pointer, and on release
//     snaps to the nearest quarter turn (a short flick also counts)
//   - drag the background (or right / middle drag): orbit, with inertia
//   - two fingers: pinch to zoom, drag to orbit
//   - wheel: zoom; double tap / double click the background: reset the view

import "core:math"
import "core:math/linalg"
import rl "vendored:raylib"
import rk "../rubik"

Gesture :: enum {
	None,
	Orbit,
	Pending, // pressed on a sticker, direction not decided yet
	Turn,    // a layer follows the pointer
	Pinch,
}

Pointer :: struct {
	id:         i32,
	pos, start: [2]f32,
}

Input :: struct {
	gesture:      Gesture,
	pointers:     [2]Pointer,
	count:        int,

	// sticker grab
	grab_point:   [3]f32,
	grab_normal:  [3]f32,
	grab_sticker: int,

	// live layer turn
	turn_axis:    int,
	turn_layer:   int,
	turn_sign:    f32, // maps the on-screen drag to the angle about +axis
	turn_dir:     [2]f32, // unit screen direction of a positive drag
	px_per_deg:   f32,
	turn_origin:  [2]f32,
	turn_angle:   f32,
	turn_prev:    f32,
	turn_vel:     f32, // degrees per second

	// orbit velocity, measured per frame
	frame_orbit:  [2]f32,
	orbit_vel:    [2]f32,

	pinch_dist:   f32,
	pinch_zoom:   f32,
	pinch_mid:    [2]f32,

	last_tap:     f32,
	last_tap_pos: [2]f32,
	hover:        int,
}

inp := Input {
	hover        = -1,
	grab_sticker = -1,
	last_tap     = -10,
}

ORBIT_PER_PX :: 0.0085 // radians per CSS pixel
DRAG_THRESHOLD :: 9.0 // CSS pixels before a press becomes a drag
DOUBLE_TAP_TIME :: 0.35

turning :: proc() -> bool {return inp.gesture == .Turn}
orbiting :: proc() -> bool {return inp.gesture == .Orbit || inp.gesture == .Pinch}

live_turn :: proc() -> (t: Turning_Layers, ok: bool) {
	if inp.gesture != .Turn {return}
	return {true, inp.turn_axis, inp.turn_layer, inp.turn_layer, inp.turn_angle}, true
}

hovered_sticker :: proc() -> int {
	#partial switch inp.gesture {
	case .None: return inp.hover
	case .Pending, .Turn: return inp.grab_sticker
	}
	return -1
}

@(private = "file")
find_pointer :: proc(id: i32) -> int {
	for k in 0 ..< inp.count {if inp.pointers[k].id == id {return k}}
	return -1
}

@(private = "file")
threshold :: proc() -> f32 {return DRAG_THRESHOLD * s.px_scale}

pointer_down :: proc(id: i32, x, y: f32, button: i32) {
	if !s.input_enabled || inp.count >= 2 || find_pointer(id) >= 0 {return}
	p := [2]f32{x, y}
	inp.pointers[inp.count] = {id, p, p}
	inp.count += 1
	inp.hover = -1
	if inp.count == 2 {
		if inp.gesture == .Turn {release_turn(true)}
		start_pinch()
		return
	}
	s.spin = {}
	inp.orbit_vel = {}
	inp.frame_orbit = {}
	inp.grab_sticker = -1
	if button != 0 {inp.gesture = .Orbit; return}
	point, normal, hit := pick(p)
	if !hit {inp.gesture = .Orbit; return}
	inp.gesture = .Pending
	inp.grab_point = point
	inp.grab_normal = normal
	inp.grab_sticker = sticker_from_hit(point, normal)
}

pointer_move :: proc(id: i32, x, y: f32) {
	p := [2]f32{x, y}
	k := find_pointer(id)
	if k < 0 {
		if inp.count == 0 && s.input_enabled {update_hover(p)}
		return
	}
	ptr := &inp.pointers[k]
	delta := p - ptr.pos
	ptr.pos = p
	switch inp.gesture {
	case .None:
	case .Orbit:
		orbit_px(delta)
	case .Pending:
		if linalg.length(p - ptr.start) >= threshold() {lock_turn(ptr.start, p)}
	case .Turn:
		update_turn(p)
	case .Pinch:
		update_pinch()
	}
}

pointer_up :: proc(id: i32, cancel: bool) {
	k := find_pointer(id)
	if k < 0 {return}
	ptr := inp.pointers[k]
	for j in k ..< inp.count - 1 {inp.pointers[j] = inp.pointers[j + 1]}
	inp.count -= 1
	switch inp.gesture {
	case .None, .Pending:
	case .Turn:
		release_turn(cancel)
	case .Orbit:
		s.spin = inp.orbit_vel
		if linalg.length(s.spin) < 0.4 {s.spin = {}}
		if !cancel && linalg.length(ptr.pos - ptr.start) < threshold() {background_tap(ptr.pos)}
	case .Pinch:
		if inp.count == 1 {
			// keep orbiting with the finger that stayed
			inp.pointers[0].start = inp.pointers[0].pos
			inp.gesture = .Orbit
			inp.orbit_vel = {}
			return
		}
	}
	if inp.count == 0 {
		inp.gesture = .None
		inp.grab_sticker = -1
	}
}

wheel :: proc(dy: f32) {
	if !s.input_enabled {return}
	zoom_by(math.exp(-dy * 0.0016))
}

// Called once per frame before the camera update.
input_frame :: proc(dt: f32) {
	if dt <= 0 {return}
	if inp.gesture == .Orbit {
		inp.orbit_vel = linalg.lerp(inp.orbit_vel, inp.frame_orbit / dt, f32(0.5))
	}
	inp.frame_orbit = {}
	if inp.gesture == .Turn {
		inp.turn_vel = linalg.lerp(inp.turn_vel, (inp.turn_angle - inp.turn_prev) / dt, f32(0.5))
		inp.turn_prev = inp.turn_angle
	}
}

@(private = "file")
orbit_px :: proc(delta: [2]f32) {
	k := ORBIT_PER_PX / s.px_scale
	d := [2]f32{-delta.x * k, delta.y * k}
	orbit_by(d.x, d.y)
	inp.frame_orbit += d
}

@(private = "file")
background_tap :: proc(p: [2]f32) {
	if s.time - inp.last_tap < DOUBLE_TAP_TIME && linalg.length(p - inp.last_tap_pos) < 30 * s.px_scale {
		reset_view()
		inp.last_tap = -10
		return
	}
	inp.last_tap = s.time
	inp.last_tap_pos = p
}

@(private = "file")
pick :: proc(p: [2]f32) -> (point, normal: [3]f32, hit: bool) {
	half := f32(s.cube.n) / 2
	ray := rl.GetScreenToWorldRay(p, camera())
	h := rl.GetRayCollisionBox(ray, {{-half, -half, -half}, {half, half, half}})
	if !h.hit {return}
	return h.point, {math.round(h.normal.x), math.round(h.normal.y), math.round(h.normal.z)}, true
}

@(private = "file")
sticker_from_hit :: proc(point, normal: [3]f32) -> int {
	n := s.cube.n
	pos, nrm: rk.Vec3i
	for k in 0 ..< 3 {
		nrm[k] = i32(normal[k])
		if nrm[k] != 0 {
			pos[k] = nrm[k] * i32(n)
		} else {
			l := clamp(int(math.floor(point[k] + f32(n) / 2)), 0, n - 1)
			pos[k] = i32(2 * l - (n - 1))
		}
	}
	if abs(nrm.x) + abs(nrm.y) + abs(nrm.z) != 1 {return -1}
	return rk.sticker_at(n, pos, nrm)
}

@(private = "file")
update_hover :: proc(p: [2]f32) {
	point, normal, hit := pick(p)
	inp.hover = hit ? sticker_from_hit(point, normal) : -1
}

// The drag direction is decided: pick the layer and start turning it.
@(private = "file")
lock_turn :: proc(start, p: [2]f32) {
	cam := camera()
	normal := inp.grab_normal
	p0 := rl.GetWorldToScreen(inp.grab_point, cam)
	drag := linalg.normalize(p - start)
	best_dot: f32 = -2
	best_dir: [3]f32
	best_sd: [2]f32
	for axis in 0 ..< 3 {
		if normal[axis] != 0 {continue}
		for sign in ([]f32{1, -1}) {
			d: [3]f32
			d[axis] = sign
			sd := rl.GetWorldToScreen(inp.grab_point + d * 0.5, cam) - p0
			l := linalg.length(sd)
			if l < 1e-3 {continue}
			score := linalg.dot(sd / l, drag)
			if score > best_dot {best_dot = score; best_dir = d; best_sd = sd}
		}
	}
	rot := linalg.cross(normal, best_dir) // turning +90 about rot moves the grabbed sticker toward the drag
	axis := 0
	for k in 0 ..< 3 {if rot[k] != 0 {axis = k}}
	n := s.cube.n
	layer := clamp(int(math.floor(inp.grab_point[axis] + f32(n) / 2)), 0, n - 1)
	if s.anim_t >= 0 || s.queue_len > 0 {
		// something is still turning: queue a plain quarter turn instead
		q: u8 = rot[axis] > 0 ? 1 : 3
		player_moves({rk.Move{rk.Axis(axis), u8(layer), u8(layer), q}})
		inp.gesture = .None
		inp.grab_sticker = -1
		return
	}
	stop_auto()
	radius: f32 = 0
	for k in 0 ..< 3 {if k != axis {radius += inp.grab_point[k] * inp.grab_point[k]}}
	radius = max(math.sqrt(radius), 0.5)
	inp.turn_axis = axis
	inp.turn_layer = layer
	inp.turn_sign = rot[axis] > 0 ? 1 : -1
	inp.turn_dir = linalg.normalize(best_sd)
	inp.px_per_deg = max(linalg.length(best_sd) / 0.5 * radius * math.RAD_PER_DEG, 0.05)
	inp.turn_origin = start
	inp.turn_angle = 0
	inp.turn_prev = 0
	inp.turn_vel = 0
	inp.gesture = .Turn
	update_turn(p)
	bump()
}

@(private = "file")
update_turn :: proc(p: [2]f32) {
	proj := linalg.dot(p - inp.turn_origin, inp.turn_dir)
	inp.turn_angle = clamp(proj / inp.px_per_deg * inp.turn_sign, -200, 200)
}

// Snap the dragged layer to a whole number of quarter turns.
@(private = "file")
release_turn :: proc(cancel: bool) {
	a := inp.turn_angle
	k := math.round(a / 90)
	if !cancel && k == 0 {
		flick := abs(inp.turn_vel) > 240 && math.sign(inp.turn_vel) == math.sign(a) && abs(a) > 4
		if abs(a) > 20 || flick {k = math.sign(a)}
	}
	k = clamp(k, -2, 2)
	quarter := u8((int(k) % 4 + 4) % 4)
	m := rk.Move{rk.Axis(inp.turn_axis), u8(inp.turn_layer), u8(inp.turn_layer), quarter}
	s.anim = {q = {move = m, record = true, pace = 1}, from = a, to = k * 90, apply = quarter != 0}
	s.anim_t = 0
	inp.gesture = .None
	bump()
}

@(private = "file")
start_pinch :: proc() {
	a, b := inp.pointers[0].pos, inp.pointers[1].pos
	inp.gesture = .Pinch
	inp.pinch_dist = max(linalg.length(a - b), 1)
	inp.pinch_zoom = s.target.zoom
	inp.pinch_mid = (a + b) * 0.5
	inp.grab_sticker = -1
	s.spin = {}
}

@(private = "file")
update_pinch :: proc() {
	a, b := inp.pointers[0].pos, inp.pointers[1].pos
	d := max(linalg.length(a - b), 1)
	s.target.zoom = clamp(inp.pinch_zoom * d / inp.pinch_dist, ZOOM_MIN, ZOOM_MAX)
	mid := (a + b) * 0.5
	orbit_px(mid - inp.pinch_mid)
	inp.pinch_mid = mid
}

// Forget any gesture in progress (new game, menu).
cancel_drag :: proc() {
	inp.gesture = .None
	inp.count = 0
	inp.grab_sticker = -1
	inp.hover = -1
}
