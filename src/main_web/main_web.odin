// WebAssembly entry points. These procedures are exported to JavaScript
// (see web/src/engine.ts) and are the only way the UI talks to the game.
package main_web

import "base:runtime"
import "core:c"
import "core:mem"
import game "../game"

@(private = "file")
web_context: runtime.Context

@(export)
rk_start :: proc "c" (width, height: c.int) {
	context = runtime.default_context()
	context.allocator = emscripten_allocator()
	runtime.init_global_temporary_allocator(1 * mem.Megabyte)
	web_context = context
	game.init(i32(width), i32(height))
}

@(export)
rk_frame :: proc "c" () {
	context = web_context
	game.update()
	free_all(context.temp_allocator)
}

@(export)
rk_resize :: proc "c" (width, height: c.int, px_scale: f32) {
	context = web_context
	game.resize(i32(width), i32(height), px_scale)
}

// Pointer Events in device pixels. button: 0 primary, 1 middle, 2 secondary.
@(export)
rk_pointer_down :: proc "c" (id: c.int, x, y: f32, button: c.int) {
	context = web_context
	game.pointer_down(i32(id), x, y, i32(button))
}

@(export)
rk_pointer_move :: proc "c" (id: c.int, x, y: f32) {
	context = web_context
	game.pointer_move(i32(id), x, y)
}

@(export)
rk_pointer_up :: proc "c" (id: c.int, cancel: bool) {
	context = web_context
	game.pointer_up(i32(id), cancel)
}

@(export)
rk_wheel :: proc "c" (dy: f32) {
	context = web_context
	game.wheel(dy)
}

@(export)
rk_orbit :: proc "c" (dyaw, dpitch: f32) {
	context = web_context
	game.orbit_by(dyaw, dpitch)
}

@(export)
rk_stop_solve :: proc "c" () {
	context = web_context
	game.stop_solve()
}

@(export)
rk_version :: proc "c" () -> c.int {return c.int(game.s.version)}

@(export)
rk_input_ptr :: proc "c" () -> rawptr {return &game.input_buf[0]}

@(export)
rk_input_cap :: proc "c" () -> c.int {return c.int(len(game.input_buf))}

@(export)
rk_output_ptr :: proc "c" () -> rawptr {return &game.output_buf[0]}

@(export)
rk_new_game :: proc "c" (n: c.int) {
	context = web_context
	game.new_game(int(n))
}

@(export)
rk_scramble :: proc "c" (seed: c.uint) {
	context = web_context
	game.scramble(u64(seed) * 0x9E3779B97F4A7C15)
}

// Moves typed as notation, `length` bytes already written to the input buffer.
@(export)
rk_apply :: proc "c" (length: c.int) -> bool {
	context = web_context
	n := clamp(int(length), 0, len(game.input_buf))
	return game.apply_text(string(game.input_buf[:n]))
}

@(export)
rk_undo :: proc "c" () {
	context = web_context
	game.undo()
}

@(export)
rk_status :: proc "c" () -> c.int {
	context = web_context
	return c.int(game.status_json())
}

@(export)
rk_hint :: proc "c" () -> c.int {
	context = web_context
	return c.int(game.hint_json())
}

@(export)
rk_clear_hint :: proc "c" () {
	context = web_context
	game.clear_hint()
}

@(export)
rk_play_hint :: proc "c" () -> bool {
	context = web_context
	return game.play_hint()
}

@(export)
rk_solve_all :: proc "c" () -> bool {
	context = web_context
	return game.solve_all()
}

@(export)
rk_set_speed :: proc "c" (speed: f32) {
	game.s.speed = speed
}

@(export)
rk_reset_view :: proc "c" () {
	context = web_context
	game.reset_view()
}

@(export)
rk_set_input_enabled :: proc "c" (enabled: bool) {
	context = web_context
	game.s.input_enabled = enabled
	if !enabled {game.cancel_drag()}
}
