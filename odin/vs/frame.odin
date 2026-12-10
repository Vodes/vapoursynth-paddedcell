package vs

import "core:c"

Frame :: struct {
	raw:   ^VSFrame,
	vsapi: ^API,
	core:  ^Core,
}

frame_free :: #force_inline proc "contextless" (f: Frame) {
	if f.raw != nil {
		f.vsapi.freeFrame(f.raw)
	}
}

frame_add_ref :: #force_inline proc "contextless" (f: Frame) -> ^VSFrame {
	return f.vsapi.addFrameRef(f.raw)
}

frame_copy :: #force_inline proc "contextless" (f: Frame) -> (dst: Frame, ok: bool) {
	raw := f.vsapi.copyFrame(f.raw, f.core)
	return Frame{raw = raw, vsapi = f.vsapi, core = f.core}, raw != nil
}

frame_new_like :: #force_inline proc "contextless" (f: Frame, width: c.int = 0, height: c.int = 0) -> (dst: Frame, ok: bool) {
	fmt := f.vsapi.getVideoFrameFormat(f.raw)
	w := width > 0 ? width : f.vsapi.getFrameWidth(f.raw, 0)
	h := height > 0 ? height : f.vsapi.getFrameHeight(f.raw, 0)
	raw := f.vsapi.newVideoFrame(fmt, w, h, f.raw, f.core)
	return Frame{raw = raw, vsapi = f.vsapi, core = f.core}, raw != nil
}

frame_props_ro :: #force_inline proc "contextless" (f: Frame) -> Map {
	return Map{raw = f.vsapi.getFramePropertiesRO(f.raw), vsapi = f.vsapi}
}

frame_props_rw :: #force_inline proc "contextless" (f: Frame) -> Map {
	return Map{raw = f.vsapi.getFramePropertiesRW(f.raw), vsapi = f.vsapi}
}

frame_format :: #force_inline proc "contextless" (f: Frame) -> ^Video_Format {
	return f.vsapi.getVideoFrameFormat(f.raw)
}

frame_type :: #force_inline proc "contextless" (f: Frame) -> Media_Type {
	return f.vsapi.getFrameType(f.raw)
}

frame_width :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> int {
	return int(f.vsapi.getFrameWidth(f.raw, c.int(plane)))
}

frame_height :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> int {
	return int(f.vsapi.getFrameHeight(f.raw, c.int(plane)))
}

frame_stride :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> int {
	return int(f.vsapi.getStride(f.raw, c.int(plane)))
}

frame_stride_typed :: #force_inline proc "contextless" (f: Frame, $T: typeid, plane: int = 0) -> int {
	return frame_stride(f, plane) / size_of(T)
}

frame_dimensions :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> (width, height, stride: int) {
	p := c.int(plane)
	return int(f.vsapi.getFrameWidth(f.raw, p)), int(f.vsapi.getFrameHeight(f.raw, p)), int(f.vsapi.getStride(f.raw, p))
}

frame_read_ptr :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> [^]u8 {
	return f.vsapi.getReadPtr(f.raw, c.int(plane))
}

frame_write_ptr :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> [^]u8 {
	return f.vsapi.getWritePtr(f.raw, c.int(plane))
}

frame_read_plane :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> (ptr: [^]u8, width, height, stride: int) {
	p := c.int(plane)
	return f.vsapi.getReadPtr(f.raw, p), int(f.vsapi.getFrameWidth(f.raw, p)), int(f.vsapi.getFrameHeight(f.raw, p)), int(f.vsapi.getStride(f.raw, p))
}

frame_write_plane :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> (ptr: [^]u8, width, height, stride: int) {
	p := c.int(plane)
	return f.vsapi.getWritePtr(f.raw, p), int(f.vsapi.getFrameWidth(f.raw, p)), int(f.vsapi.getFrameHeight(f.raw, p)), int(f.vsapi.getStride(f.raw, p))
}

frame_read_slice :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> []u8 {
	ptr, _, h, stride := frame_read_plane(f, plane)
	if ptr == nil || h <= 0 || stride <= 0 {
		return nil
	}
	return ptr[:h * stride]
}

frame_write_slice :: #force_inline proc "contextless" (f: Frame, plane: int = 0) -> []u8 {
	ptr, _, h, stride := frame_write_plane(f, plane)
	if ptr == nil || h <= 0 || stride <= 0 {
		return nil
	}
	return ptr[:h * stride]
}

frame_read_slice_typed :: #force_inline proc "contextless" (f: Frame, $T: typeid, plane: int = 0) -> (slice: []T, stride_elems: int) {
	ptr, _, h, stride := frame_read_plane(f, plane)
	if ptr == nil || h <= 0 || stride <= 0 || stride % size_of(T) != 0 {
		return nil, 0
	}
	stride_elems = stride / size_of(T)
	return (cast([^]T)ptr)[:h * stride_elems], stride_elems
}

frame_write_slice_typed :: #force_inline proc "contextless" (f: Frame, $T: typeid, plane: int = 0) -> (slice: []T, stride_elems: int) {
	ptr, _, h, stride := frame_write_plane(f, plane)
	if ptr == nil || h <= 0 || stride <= 0 || stride % size_of(T) != 0 {
		return nil, 0
	}
	stride_elems = stride / size_of(T)
	return (cast([^]T)ptr)[:h * stride_elems], stride_elems
}
