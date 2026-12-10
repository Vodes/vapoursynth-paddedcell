package paddedcell

import "core:c"
import "core:mem"
import "core:testing"
import vs "../vs"

PadMode :: enum c.int {
	Constant = 0,
	Mirror   = 1,
	Repeat   = 2,
}

PadAlign :: enum c.int {
	TopLeft = 0,
	Center  = 1,
}

PadOffsets :: struct {
	left:   int,
	right:  int,
	top:    int,
	bottom: int,
}

gcd :: proc "contextless" (a, b: int) -> int {
	x := a < 0 ? -a : a
	y := b < 0 ? -b : b
	for y != 0 {
		x, y = y, x % y
	}
	return x
}

lcm_checked :: proc "contextless" (a, b: int) -> (res: int, ok: bool) {
	if a <= 0 || b <= 0 {
		return 0, false
	}
	q := a / gcd(a, b)
	if q > max(int) / b {
		return 0, false
	}
	return q * b, true
}

ceil_div :: proc "contextless" (a, b: int) -> int {
	if a <= 0 || b <= 0 {
		return 0
	}
	return (a - 1) / b + 1
}

align_dim_checked :: proc "contextless" (dim, mod, sub_step: int) -> (out: int, ok: bool) {
	eff_mod := lcm_checked(mod, sub_step) or_return
	units := ceil_div(dim, eff_mod)
	if units > int(max(c.int)) / eff_mod {
		return 0, false
	}
	return units * eff_mod, true
}

ptr_add :: #force_inline proc "contextless" (p: [^]u8, offset: int) -> [^]u8 {
	return ([^]u8)(uintptr(p) + uintptr(offset))
}

compute_pad_offsets :: proc "contextless" (src_w, src_h, dst_w, dst_h, sub_w, sub_h: int, align: PadAlign) -> PadOffsets {
	if align == .Center {
		step_w := 1 << uint(sub_w)
		step_h := 1 << uint(sub_h)
		pad_l := ((dst_w - src_w) / 2) & ~(step_w - 1)
		pad_t := ((dst_h - src_h) / 2) & ~(step_h - 1)
		return PadOffsets{
			left   = pad_l,
			right  = dst_w - src_w - pad_l,
			top    = pad_t,
			bottom = dst_h - src_h - pad_t,
		}
	}
	return PadOffsets{
		left   = 0,
		right  = dst_w - src_w,
		top    = 0,
		bottom = dst_h - src_h,
	}
}

mirror_index :: proc "contextless" (idx: int, length: int) -> int {
	if length <= 1 {
		return 0
	}
	period := 2 * length
	m := idx %% period
	return m < length ? m : period - 1 - m
}

clamp_index :: proc "contextless" (idx: int, length: int) -> int {
	if idx < 0 {
		return 0
	}
	if idx >= length {
		return length - 1
	}
	return idx
}

pad_plane :: proc "contextless" (
	$T: typeid,
	src_ptr: [^]u8,
	src_stride: int,
	src_w, src_h: int,
	dst_ptr: [^]u8,
	dst_stride: int,
	dst_w, dst_h: int,
	pad_l, pad_t: int,
	mode: PadMode,
	fill_val: T,
) {
	if dst_w <= 0 || dst_h <= 0 || src_w <= 0 || src_h <= 0 || pad_l < 0 || pad_t < 0 || pad_l + src_w > dst_w || pad_t + src_h > dst_h {
		return
	}

	right_start := pad_l + src_w
	bottom_start := pad_t + src_h

	// Pad interior rows first so top/bottom borders can memcpy complete rows.
	for sy in 0 ..< src_h {
		src_row := cast([^]T)ptr_add(src_ptr, sy * src_stride)
		dst_row := cast([^]T)ptr_add(dst_ptr, (pad_t + sy) * dst_stride)

		switch mode {
		case .Constant:
			for dx in 0 ..< pad_l {
				dst_row[dx] = fill_val
			}
			copy(dst_row[pad_l:right_start], src_row[:src_w])
			for dx in right_start ..< dst_w {
				dst_row[dx] = fill_val
			}
		case .Mirror:
			for dx in 0 ..< pad_l {
				dst_row[dx] = src_row[mirror_index(dx - pad_l, src_w)]
			}
			copy(dst_row[pad_l:right_start], src_row[:src_w])
			for dx in right_start ..< dst_w {
				dst_row[dx] = src_row[mirror_index(dx - pad_l, src_w)]
			}
		case .Repeat:
			first := src_row[0]
			last := src_row[src_w - 1]
			for dx in 0 ..< pad_l {
				dst_row[dx] = first
			}
			copy(dst_row[pad_l:right_start], src_row[:src_w])
			for dx in right_start ..< dst_w {
				dst_row[dx] = last
			}
		}
	}

	switch mode {
	case .Constant:
		proto_row: [^]T = nil
		for dy in 0 ..< pad_t {
			dst_row := cast([^]T)ptr_add(dst_ptr, dy * dst_stride)
			if proto_row == nil {
				for dx in 0 ..< dst_w {
					dst_row[dx] = fill_val
				}
				proto_row = dst_row
			} else {
				copy(dst_row[:dst_w], proto_row[:dst_w])
			}
		}
		for dy in bottom_start ..< dst_h {
			dst_row := cast([^]T)ptr_add(dst_ptr, dy * dst_stride)
			if proto_row == nil {
				for dx in 0 ..< dst_w {
					dst_row[dx] = fill_val
				}
				proto_row = dst_row
			} else {
				copy(dst_row[:dst_w], proto_row[:dst_w])
			}
		}
	case .Repeat:
		top_src := cast([^]T)ptr_add(dst_ptr, pad_t * dst_stride)
		for dy in 0 ..< pad_t {
			dst_row := cast([^]T)ptr_add(dst_ptr, dy * dst_stride)
			copy(dst_row[:dst_w], top_src[:dst_w])
		}
		bot_src := cast([^]T)ptr_add(dst_ptr, (bottom_start - 1) * dst_stride)
		for dy in bottom_start ..< dst_h {
			dst_row := cast([^]T)ptr_add(dst_ptr, dy * dst_stride)
			copy(dst_row[:dst_w], bot_src[:dst_w])
		}
	case .Mirror:
		for dy in 0 ..< pad_t {
			sy := mirror_index(dy - pad_t, src_h)
			src_padded := cast([^]T)ptr_add(dst_ptr, (pad_t + sy) * dst_stride)
			dst_row := cast([^]T)ptr_add(dst_ptr, dy * dst_stride)
			copy(dst_row[:dst_w], src_padded[:dst_w])
		}
		for dy in bottom_start ..< dst_h {
			sy := mirror_index(dy - pad_t, src_h)
			src_padded := cast([^]T)ptr_add(dst_ptr, (pad_t + sy) * dst_stride)
			dst_row := cast([^]T)ptr_add(dst_ptr, dy * dst_stride)
			copy(dst_row[:dst_w], src_padded[:dst_w])
		}
	}
}

zero_plane :: proc "contextless" (dst_ptr: [^]u8, dst_stride: int, dst_w, dst_h, bytes_per_sample: int) {
	row_bytes := dst_w * bytes_per_sample
	if dst_h <= 0 || row_bytes <= 0 {
		return
	}
	if dst_stride == row_bytes {
		mem.zero(dst_ptr, row_bytes * dst_h)
		return
	}
	for dy in 0 ..< dst_h {
		mem.zero(ptr_add(dst_ptr, dy * dst_stride), row_bytes)
	}
}

@(test)
test_mirror_index_beyond_src_dim :: proc(t: ^testing.T) {
	for i in -5 ..= 5 {
		testing.expect_value(t, mirror_index(i, 1), 0)
	}
	expected := []int{0, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0, 0, 1, 2}
	for k in 0 ..< len(expected) {
		testing.expect_value(t, mirror_index(k - 6, 3), expected[k])
	}
}

@(test)
test_pad_offsets_and_dim_math :: proc(t: ^testing.T) {
	o1 := compute_pad_offsets(10, 8, 16, 12, 1, 1, .TopLeft)
	testing.expect_value(t, o1, PadOffsets{left = 0, right = 6, top = 0, bottom = 4})

	o2 := compute_pad_offsets(10, 8, 16, 14, 1, 1, .Center)
	testing.expect_value(t, o2, PadOffsets{left = 2, right = 4, top = 2, bottom = 4})

	o3 := compute_pad_offsets(10, 8, 16, 13, 0, 0, .Center)
	testing.expect_value(t, o3, PadOffsets{left = 3, right = 3, top = 2, bottom = 3})

	v1, ok1 := lcm_checked(3, 2)
	testing.expect(t, ok1)
	testing.expect_value(t, v1, 6)

	v2, ok2 := lcm_checked(8, 2)
	testing.expect(t, ok2)
	testing.expect_value(t, v2, 8)

	_, ok_ovf := lcm_checked(max(int), 2)
	testing.expect(t, !ok_ovf)

	testing.expect_value(t, ceil_div(10, 6) * 6, 12)
	testing.expect_value(t, ceil_div(max(int), max(int)), 1)

	d1, dok1 := align_dim_checked(10, 3, 2)
	testing.expect(t, dok1)
	testing.expect_value(t, d1, 12)

	_, dok_ovf := align_dim_checked(100, int(max(c.int)), 2)
	testing.expect(t, !dok_ovf)
}

@(test)
test_pad_plane_f32_modes_and_strides :: proc(t: ^testing.T) {
	src_stride := 16
	src_buf := make([]u8, 2 * src_stride)
	defer delete(src_buf)
	(cast([^]f32)ptr_add(raw_data(src_buf), 0))[0] = 1.0
	(cast([^]f32)ptr_add(raw_data(src_buf), 0))[1] = 2.0
	(cast([^]f32)ptr_add(raw_data(src_buf), src_stride))[0] = 3.0
	(cast([^]f32)ptr_add(raw_data(src_buf), src_stride))[1] = 4.0

	dst_w, dst_h := 8, 6
	dst_stride := 40
	dst_buf := make([]u8, dst_h * dst_stride)
	defer delete(dst_buf)

	get_dst :: proc(buf: []u8, stride, x, y: int) -> f32 {
		return (cast([^]f32)ptr_add(raw_data(buf), y * stride))[x]
	}

	pad_plane(f32, raw_data(src_buf), src_stride, 2, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 3, 2, .Constant, f32(-0.5))
	for y in 0 ..< dst_h {
		for x in 0 ..< dst_w {
			v := get_dst(dst_buf, dst_stride, x, y)
			if x == 3 && y == 2 {
				testing.expect_value(t, v, f32(1.0))
			} else if x == 4 && y == 2 {
				testing.expect_value(t, v, f32(2.0))
			} else if x == 3 && y == 3 {
				testing.expect_value(t, v, f32(3.0))
			} else if x == 4 && y == 3 {
				testing.expect_value(t, v, f32(4.0))
			} else {
				testing.expect_value(t, v, f32(-0.5))
			}
		}
	}

	pad_plane(f32, raw_data(src_buf), src_stride, 2, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 3, 2, .Repeat, f32(0.0))
	for y in 0 ..< dst_h {
		for x in 0 ..< dst_w {
			sx := clamp_index(x - 3, 2)
			sy := clamp_index(y - 2, 2)
			testing.expect_value(t, get_dst(dst_buf, dst_stride, x, y), f32(sy * 2 + sx + 1))
		}
	}

	pad_plane(f32, raw_data(src_buf), src_stride, 2, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 3, 2, .Mirror, f32(0.0))
	for y in 0 ..< dst_h {
		for x in 0 ..< dst_w {
			sx := mirror_index(x - 3, 2)
			sy := mirror_index(y - 2, 2)
			testing.expect_value(t, get_dst(dst_buf, dst_stride, x, y), f32(sy * 2 + sx + 1))
		}
	}
}

@(test)
test_pad_plane_f16_all_modes :: proc(t: ^testing.T) {
	src_stride := 10
	src_buf := make([]u8, 2 * src_stride)
	defer delete(src_buf)
	row0 := cast([^]f16)ptr_add(raw_data(src_buf), 0)
	row1 := cast([^]f16)ptr_add(raw_data(src_buf), src_stride)
	row0[0], row0[1], row0[2] = f16(0.25), f16(0.5), f16(0.75)
	row1[0], row1[1], row1[2] = f16(1.0), f16(1.25), f16(1.5)

	dst_w, dst_h := 9, 6
	dst_stride := 24
	dst_buf := make([]u8, dst_h * dst_stride)
	defer delete(dst_buf)

	get_dst :: proc(buf: []u8, stride, x, y: int) -> f16 {
		return (cast([^]f16)ptr_add(raw_data(buf), y * stride))[x]
	}

	pad_plane(f16, raw_data(src_buf), src_stride, 3, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 0, 0, .Constant, f16(2.0))
	testing.expect_value(t, get_dst(dst_buf, dst_stride, 0, 0), f16(0.25))
	testing.expect_value(t, get_dst(dst_buf, dst_stride, 2, 1), f16(1.5))
	testing.expect_value(t, get_dst(dst_buf, dst_stride, 3, 0), f16(2.0))
	testing.expect_value(t, get_dst(dst_buf, dst_stride, 8, 5), f16(2.0))

	pad_plane(f16, raw_data(src_buf), src_stride, 3, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 4, 2, .Mirror, f16(0.0))
	src_vals := [2][3]f16{{f16(0.25), f16(0.5), f16(0.75)}, {f16(1.0), f16(1.25), f16(1.5)}}
	for y in 0 ..< dst_h {
		for x in 0 ..< dst_w {
			sx := mirror_index(x - 4, 3)
			sy := mirror_index(y - 2, 2)
			testing.expect_value(t, get_dst(dst_buf, dst_stride, x, y), src_vals[sy][sx])
		}
	}

	pad_plane(f16, raw_data(src_buf), src_stride, 3, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 4, 2, .Repeat, f16(0.0))
	for y in 0 ..< dst_h {
		for x in 0 ..< dst_w {
			sx := clamp_index(x - 4, 3)
			sy := clamp_index(y - 2, 2)
			testing.expect_value(t, get_dst(dst_buf, dst_stride, x, y), src_vals[sy][sx])
		}
	}

	// Crop round-trip back to 3x2 via vs.bitblt
	crop_stride := 8
	crop_buf := make([]u8, 2 * crop_stride)
	defer delete(crop_buf)
	crop_src := ptr_add(raw_data(dst_buf), 2 * dst_stride + 4 * size_of(f16))
	vs.bitblt(raw_data(crop_buf), crop_stride, crop_src, dst_stride, 3 * size_of(f16), 2)
	for y in 0 ..< 2 {
		for x in 0 ..< 3 {
			testing.expect_value(t, get_dst(crop_buf, crop_stride, x, y), src_vals[y][x])
		}
	}

	// Runtime f64 -> f16 conversion and zero_plane (strided + contiguous)
	runtime_fill := f64(1.5)
	pad_plane(f16, raw_data(src_buf), src_stride, 3, 2, raw_data(dst_buf), dst_stride, dst_w, dst_h, 0, 0, .Constant, f16(runtime_fill))
	testing.expect_value(t, get_dst(dst_buf, dst_stride, 8, 5), f16(1.5))

	zero_plane(raw_data(dst_buf), dst_stride, dst_w, dst_h, size_of(f16))
	for y in 0 ..< dst_h {
		for x in 0 ..< dst_w {
			testing.expect_value(t, get_dst(dst_buf, dst_stride, x, y), f16(0.0))
		}
	}

	contig := make([]u8, 4 * 6)
	defer delete(contig)
	for &b in contig {
		b = 0xFF
	}
	zero_plane(raw_data(contig), 6, 3, 4, size_of(f16))
	for b in contig {
		testing.expect_value(t, b, u8(0))
	}
}
