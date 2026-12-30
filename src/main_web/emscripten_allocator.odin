package main_web

import "core:c"
import "core:mem"

// Odin's own wasm allocator conflicts with Emscripten's heap, so every Odin
// allocation goes through Emscripten's libc instead.
@(default_calling_convention = "c")
foreign {
	malloc  :: proc(size: c.size_t) -> rawptr ---
	calloc  :: proc(num, size: c.size_t) -> rawptr ---
	free    :: proc(ptr: rawptr) ---
	realloc :: proc(ptr: rawptr, size: c.size_t) -> rawptr ---
}

emscripten_allocator :: proc "contextless" () -> mem.Allocator {
	return {emscripten_allocator_proc, nil}
}

// Over-allocate and store the original pointer just before the aligned block.
@(private = "file")
aligned_alloc :: proc(size, alignment: int, zero: bool, old: rawptr = nil) -> ([]byte, mem.Allocator_Error) {
	a := max(alignment, align_of(rawptr))
	space := size + a - 1 + size_of(rawptr)
	raw: rawptr
	if old != nil {
		raw = realloc((^rawptr)(uintptr(old) - size_of(rawptr))^, c.size_t(space))
	} else if zero {
		raw = calloc(c.size_t(space), 1)
	} else {
		raw = malloc(c.size_t(space))
	}
	if raw == nil {return nil, .Out_Of_Memory}
	base := uintptr(raw) + size_of(rawptr)
	aligned := (base + uintptr(a) - 1) & ~(uintptr(a) - 1)
	(^rawptr)(aligned - size_of(rawptr))^ = raw
	return mem.byte_slice(rawptr(aligned), size), nil
}

@(private = "file")
aligned_free :: proc(p: rawptr) {
	if p != nil {free((^rawptr)(uintptr(p) - size_of(rawptr))^)}
}

emscripten_allocator_proc :: proc(
	allocator_data: rawptr,
	mode: mem.Allocator_Mode,
	size, alignment: int,
	old_memory: rawptr,
	old_size: int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		return aligned_alloc(size, alignment, mode == .Alloc)
	case .Free:
		aligned_free(old_memory)
		return nil, nil
	case .Resize, .Resize_Non_Zeroed:
		if old_memory == nil {return aligned_alloc(size, alignment, true)}
		// realloc moves the block, which can break alignment: copy instead
		data, err := aligned_alloc(size, alignment, mode == .Resize)
		if err != nil {return nil, err}
		copy(data, mem.byte_slice(old_memory, min(old_size, size)))
		aligned_free(old_memory)
		return data, nil
	case .Query_Features:
		set := (^mem.Allocator_Mode_Set)(old_memory)
		if set != nil {set^ = {.Alloc, .Alloc_Non_Zeroed, .Free, .Resize, .Resize_Non_Zeroed, .Query_Features}}
		return nil, nil
	case .Free_All, .Query_Info:
		return nil, .Mode_Not_Implemented
	}
	return nil, .Mode_Not_Implemented
}
