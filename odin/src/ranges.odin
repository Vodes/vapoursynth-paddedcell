package paddedcell

import "core:slice"
import "core:testing"

Range :: struct {
	target: int,
	start:  int,
	stop:   int,
}

RangeParseError :: enum {
	None,
	BadLength,
	InvalidTarget,
	InvalidBounds,
	Overlap,
}

range_parse_error_msg :: proc "contextless" (err: RangeParseError, $FILTER: string) -> cstring {
	switch err {
	case .None:
		return nil
	case .BadLength:
		return const_cstr(FILTER + ": ranges length must be a multiple of 3")
	case .InvalidTarget:
		return const_cstr(FILTER + ": range target out of bounds (must be 1..len(clips))")
	case .InvalidBounds:
		return const_cstr(FILTER + ": invalid range start/stop bounds")
	case .Overlap:
		return const_cstr(FILTER + ": overlapping ranges are not allowed")
	}
	return const_cstr(FILTER + ": invalid ranges")
}

parse_ranges :: proc(raw: []i64, num_clips: int, num_frames: int, allocator := context.allocator) -> ([]Range, RangeParseError) {
	if len(raw) % 3 != 0 {
		return nil, .BadLength
	}
	count := len(raw) / 3
	if count == 0 {
		return nil, .None
	}

	ranges := make([]Range, count, allocator)
	ok := false
	defer if !ok {
		delete(ranges, allocator)
	}

	for i in 0 ..< count {
		t := raw[i * 3 + 0]
		s := raw[i * 3 + 1]
		e := raw[i * 3 + 2]
		if t < 1 || t > i64(num_clips) {
			return nil, .InvalidTarget
		}
		if s < 0 || s > e || e >= i64(num_frames) {
			return nil, .InvalidBounds
		}
		ranges[i] = Range{
			target = int(t),
			start  = int(s),
			stop   = int(e),
		}
	}

	slice.sort_by(ranges, proc(a, b: Range) -> bool {
		if a.start != b.start {
			return a.start < b.start
		}
		return a.stop < b.stop
	})

	for i in 1 ..< count {
		if ranges[i].start <= ranges[i - 1].stop {
			return nil, .Overlap
		}
	}

	ok = true
	return ranges, .None
}

lookup_range :: proc "contextless" (ranges: []Range, frame: int) -> int {
	lo := 0
	hi := len(ranges)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		r := ranges[mid]
		if frame < r.start {
			hi = mid
		} else if frame > r.stop {
			lo = mid + 1
		} else {
			return r.target
		}
	}
	return 0
}

@(test)
test_ranges_parse_sort_and_lookup :: proc(t: ^testing.T) {
	// Unsorted triplets with gaps and adjacent boundaries.
	raw := []i64{
		2, 10, 15,
		1, 0, 4,
		3, 16, 16,
	}
	ranges, err := parse_ranges(raw, 3, 20)
	defer delete(ranges)

	testing.expect_value(t, err, RangeParseError.None)
	testing.expect_value(t, len(ranges), 3)
	testing.expect_value(t, ranges[0], Range{target = 1, start = 0, stop = 4})
	testing.expect_value(t, ranges[1], Range{target = 2, start = 10, stop = 15})
	testing.expect_value(t, ranges[2], Range{target = 3, start = 16, stop = 16})

	testing.expect_value(t, lookup_range(ranges, 0), 1)
	testing.expect_value(t, lookup_range(ranges, 4), 1)
	testing.expect_value(t, lookup_range(ranges, 5), 0)
	testing.expect_value(t, lookup_range(ranges, 9), 0)
	testing.expect_value(t, lookup_range(ranges, 10), 2)
	testing.expect_value(t, lookup_range(ranges, 13), 2)
	testing.expect_value(t, lookup_range(ranges, 15), 2)
	testing.expect_value(t, lookup_range(ranges, 16), 3)
	testing.expect_value(t, lookup_range(ranges, 17), 0)
	testing.expect_value(t, lookup_range(ranges, 19), 0)
}

@(test)
test_ranges_empty :: proc(t: ^testing.T) {
	ranges, err := parse_ranges(nil, 2, 10)
	testing.expect_value(t, err, RangeParseError.None)
	testing.expect_value(t, len(ranges), 0)
	testing.expect_value(t, lookup_range(ranges, 0), 0)
	testing.expect_value(t, lookup_range(ranges, 5), 0)
}

@(test)
test_ranges_errors :: proc(t: ^testing.T) {
	// Bad length
	{
		raw := []i64{1, 0}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.BadLength)
	}
	// Target out of range (0 and > num_clips)
	{
		raw := []i64{0, 0, 5}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.InvalidTarget)
	}
	{
		raw := []i64{3, 0, 5}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.InvalidTarget)
	}
	// Bounds invalid (start < 0, start > stop, stop >= num_frames)
	{
		raw := []i64{1, -1, 5}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.InvalidBounds)
	}
	{
		raw := []i64{1, 6, 5}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.InvalidBounds)
	}
	{
		raw := []i64{1, 0, 10}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.InvalidBounds)
	}
	// Overlaps (partial and touching endpoint)
	{
		raw := []i64{1, 0, 5, 2, 5, 8}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.Overlap)
	}
	{
		raw := []i64{2, 3, 7, 1, 0, 4}
		_, err := parse_ranges(raw, 2, 10)
		testing.expect_value(t, err, RangeParseError.Overlap)
	}
}
