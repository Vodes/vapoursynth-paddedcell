package vs

STD_PLUGIN_ID :: cstring("com.vapoursynth.std")
RESIZE_PLUGIN_ID :: cstring("com.vapoursynth.resize")
TEXT_PLUGIN_ID :: cstring("com.vapoursynth.text")

is_constant_video_format :: #force_inline proc "contextless" (vi: Video_Info) -> bool {
	return vi.height > 0 && vi.width > 0 && vi.format.color_family != .Undefined
}

is_same_video_format :: #force_inline proc "contextless" (a, b: Video_Format) -> bool {
	return a.color_family == b.color_family &&
		a.sample_type == b.sample_type &&
		a.bits_per_sample == b.bits_per_sample &&
		a.sub_sampling_w == b.sub_sampling_w &&
		a.sub_sampling_h == b.sub_sampling_h
}

is_same_video_preset_format :: #force_inline proc "contextless" (api: Api, preset: Preset_Video_Format, f: Video_Format) -> bool {
	return query_video_format_id(api, f) == preset
}

is_same_video_info :: #force_inline proc "contextless" (a, b: Video_Info) -> bool {
	return a.height == b.height && a.width == b.width && is_same_video_format(a.format, b.format)
}

is_same_audio_format :: #force_inline proc "contextless" (a, b: Audio_Format) -> bool {
	return a.bits_per_sample == b.bits_per_sample &&
		a.sample_type == b.sample_type &&
		a.channel_layout == b.channel_layout
}

is_same_audio_info :: #force_inline proc "contextless" (a, b: Audio_Info) -> bool {
	return a.sample_rate == b.sample_rate && is_same_audio_format(a.format, b.format)
}

are_valid_dimensions :: #force_inline proc "contextless" (f: Video_Format, width, height: int) -> bool {
	if width < 0 || height < 0 {
		return false
	}
	sw := 1 << uint(f.sub_sampling_w)
	sh := 1 << uint(f.sub_sampling_h)
	return (width % sw) == 0 && (height % sh) == 0
}

bitblt :: proc "contextless" (dst: [^]u8, dst_stride: int, src: [^]u8, src_stride: int, row_size, height: int) {
	if height <= 0 || row_size <= 0 {
		return
	}
	if src_stride == dst_stride && src_stride == row_size {
		copy(dst[:row_size * height], src[:row_size * height])
		return
	}
	for y in 0 ..< height {
		s := ([^]u8)(uintptr(src) + uintptr(y * src_stride))
		d := ([^]u8)(uintptr(dst) + uintptr(y * dst_stride))
		copy(d[:row_size], s[:row_size])
	}
}

@(private = "file")
gcd_u64 :: proc "contextless" (a, b: u64) -> u64 {
	x, y := a, b
	for y != 0 {
		x, y = y, x % y
	}
	return x
}

@(private = "file")
abs_i64_to_u64 :: #force_inline proc "contextless" (v: i64) -> u64 {
	return v < 0 ? u64(0) - u64(v) : u64(v)
}

muldiv_rational :: proc "contextless" (num, den: ^i64, mul, div: i64) {
	if num == nil || den == nil || den^ == 0 || div == 0 {
		return
	}
	if num^ == 0 || mul == 0 {
		num^ = 0
		den^ = 1
		return
	}

	neg := (num^ < 0) != (den^ < 0) != (mul < 0) != (div < 0)
	un := abs_i64_to_u64(num^)
	ud := abs_i64_to_u64(den^)
	um := abs_i64_to_u64(mul)
	uv := abs_i64_to_u64(div)

	g1 := gcd_u64(un, ud)
	un /= g1
	ud /= g1
	g2 := gcd_u64(um, uv)
	um /= g2
	uv /= g2
	g3 := gcd_u64(un, uv)
	un /= g3
	uv /= g3
	g4 := gcd_u64(um, ud)
	um /= g4
	ud /= g4

	rn := un * um
	rd := ud * uv
	num^ = neg ? -i64(rn) : i64(rn)
	den^ = i64(rd)
}

ceil_n :: #force_inline proc "contextless" (x, n: int) -> int {
	return (x + (n - 1)) & ~(n - 1)
}
