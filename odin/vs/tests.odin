package vs

import "core:c"
import "core:slice"
import "core:testing"

@(test)
test_abi_sizes_and_flags :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Video_Format), 28)
	testing.expect_value(t, size_of(Audio_Format), 24)
	testing.expect_value(t, size_of(Core_Info), 40)
	testing.expect_value(t, size_of(Video_Info), 64)
	testing.expect_value(t, size_of(Audio_Info), 48)
	testing.expect_value(t, size_of(Filter_Dependency), 16)
	testing.expect_value(t, size_of(Plugin_API), 3 * size_of(rawptr))
	testing.expect_value(t, size_of(API), 106 * size_of(rawptr))

	testing.expect_value(t, API_VERSION, make_version(4, 0))
	testing.expect_value(t, transmute(c.int)Plugin_Config_Flags{.Modifiable}, c.int(1))
	testing.expect_value(t, transmute(c.int)Core_Creation_Flags{.Enable_Graph_Inspection}, c.int(1))
	testing.expect_value(t, transmute(c.int)Core_Creation_Flags{.Disable_Auto_Loading}, c.int(2))
	testing.expect_value(t, transmute(c.int)Core_Creation_Flags{.Disable_Library_Unloading}, c.int(4))
	testing.expect_value(t, transmute(c.int)Core_Creation_Flags{.Enable_Frame_Ref_Debug}, c.int(8))
}

@(test)
test_preset_video_format_ids :: proc(t: ^testing.T) {
	testing.expect_value(t, u32(Preset_Video_Format.Gray8), make_video_id(.Gray, .Integer, 8, 0, 0))
	testing.expect_value(t, u32(Preset_Video_Format.GrayH), make_video_id(.Gray, .Float, 16, 0, 0))
	testing.expect_value(t, u32(Preset_Video_Format.GrayS), make_video_id(.Gray, .Float, 32, 0, 0))
	testing.expect_value(t, u32(Preset_Video_Format.YUV420P8), make_video_id(.YUV, .Integer, 8, 1, 1))
	testing.expect_value(t, u32(Preset_Video_Format.YUV420PS), make_video_id(.YUV, .Float, 32, 1, 1))
	testing.expect_value(t, u32(Preset_Video_Format.YUV444PH), make_video_id(.YUV, .Float, 16, 0, 0))
	testing.expect_value(t, u32(Preset_Video_Format.RGB24), make_video_id(.RGB, .Integer, 8, 0, 0))
	testing.expect_value(t, u32(Preset_Video_Format.RGBS), make_video_id(.RGB, .Float, 32, 0, 0))
}

@(test)
test_helpers :: proc(t: ^testing.T) {
	fmt_420 := Video_Format{
		color_family     = .YUV,
		sample_type      = .Float,
		bits_per_sample  = 32,
		bytes_per_sample = 4,
		sub_sampling_w   = 1,
		sub_sampling_h   = 1,
		num_planes       = 3,
	}
	fmt_444 := fmt_420
	fmt_444.sub_sampling_w = 0
	fmt_444.sub_sampling_h = 0

	vi1 := Video_Info{format = fmt_420, width = 1920, height = 1080, num_frames = 100}
	vi2 := vi1
	vi_dyn := Video_Info{format = fmt_420, width = 0, height = 0, num_frames = 100}

	testing.expect(t, is_constant_video_format(vi1))
	testing.expect(t, !is_constant_video_format(vi_dyn))
	testing.expect(t, is_same_video_format(fmt_420, fmt_420))
	testing.expect(t, !is_same_video_format(fmt_420, fmt_444))
	testing.expect(t, is_same_video_info(vi1, vi2))
	testing.expect(t, are_valid_dimensions(fmt_420, 1920, 1080))
	testing.expect(t, are_valid_dimensions(fmt_420, 0, 0))
	testing.expect(t, !are_valid_dimensions(fmt_420, 1921, 1080))
	testing.expect(t, !are_valid_dimensions(fmt_420, -2, 1080))
	testing.expect(t, !are_valid_dimensions(fmt_420, 1920, -2))
	testing.expect(t, are_valid_dimensions(fmt_444, 1921, 1081))
	testing.expect(t, !are_valid_dimensions(fmt_444, -1, 10))

	num, den: i64 = 24000, 1001
	muldiv_rational(&num, &den, 2, 1)
	testing.expect_value(t, num, i64(48000))
	testing.expect_value(t, den, i64(1001))

	// Zero denominator / divisor are no-ops
	num, den = 24, 0
	muldiv_rational(&num, &den, 2, 1)
	testing.expect_value(t, num, i64(24))
	testing.expect_value(t, den, i64(0))
	num, den = 24, 1
	muldiv_rational(&num, &den, 2, 0)
	testing.expect_value(t, num, i64(24))
	testing.expect_value(t, den, i64(1))

	// Zero numerator normalizes to 0/1
	num, den = 5, 7
	muldiv_rational(&num, &den, 0, 3)
	testing.expect_value(t, num, i64(0))
	testing.expect_value(t, den, i64(1))

	// Negative denominators normalize to den > 0
	num, den = 24000, -1001
	muldiv_rational(&num, &den, 2, 1)
	testing.expect_value(t, num, i64(-48000))
	testing.expect_value(t, den, i64(1001))
	num, den = -24000, -1001
	muldiv_rational(&num, &den, 1, -2)
	testing.expect_value(t, num, i64(-12000))
	testing.expect_value(t, den, i64(1001))

	// Pre-reduction prevents intermediate overflow
	num, den = 1_000_000_000_000, 3
	muldiv_rational(&num, &den, 9, 1_000_000_000_000)
	testing.expect_value(t, num, i64(3))
	testing.expect_value(t, den, i64(1))

	testing.expect_value(t, ceil_n(13, 8), 16)
	testing.expect_value(t, ceil_n(16, 8), 16)

	src := [12]u8{1, 2, 3, 99, 4, 5, 6, 99, 7, 8, 9, 99}
	dst := [15]u8{}
	bitblt(raw_data(dst[:]), 5, raw_data(src[:]), 4, 3, 3)
	testing.expect(t, slice.equal(dst[0:3], []u8{1, 2, 3}))
	testing.expect(t, slice.equal(dst[5:8], []u8{4, 5, 6}))
	testing.expect(t, slice.equal(dst[10:13], []u8{7, 8, 9}))
}
