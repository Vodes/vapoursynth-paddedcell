package vs

import "core:c"

#assert(size_of(rawptr) == 8)

API_MAJOR :: c.int(4)
API_MINOR :: c.int(0)
API_VERSION :: (API_MAJOR << 16) | API_MINOR
AUDIO_FRAME_SAMPLES :: c.int(3072)

make_version :: #force_inline proc "contextless" (major, minor: c.int) -> c.int {
	return (major << 16) | minor
}

VSFrame :: struct {}
VSMap :: struct {}
Node :: struct {}
Core :: struct {}
Plugin :: struct {}
Plugin_Function :: struct {}
Function :: struct {}
Log_Handle :: struct {}
Frame_Context :: struct {}

Color_Family :: enum c.int {
	Undefined = 0,
	Gray      = 1,
	RGB       = 2,
	YUV       = 3,
}

Sample_Type :: enum c.int {
	Integer = 0,
	Float   = 1,
}

make_video_id :: #force_inline proc "contextless" (
	color_family: Color_Family,
	sample_type: Sample_Type,
	bits_per_sample: u32,
	sub_sampling_w: u32 = 0,
	sub_sampling_h: u32 = 0,
) -> u32 {
	return (u32(color_family) << 28) | (u32(sample_type) << 24) | (bits_per_sample << 16) | (sub_sampling_w << 8) | sub_sampling_h
}

Preset_Video_Format :: enum u32 {
	None     = 0,

	Gray8    = (1 << 28) | (0 << 24) | (8 << 16) | (0 << 8) | 0,
	Gray9    = (1 << 28) | (0 << 24) | (9 << 16) | (0 << 8) | 0,
	Gray10   = (1 << 28) | (0 << 24) | (10 << 16) | (0 << 8) | 0,
	Gray12   = (1 << 28) | (0 << 24) | (12 << 16) | (0 << 8) | 0,
	Gray14   = (1 << 28) | (0 << 24) | (14 << 16) | (0 << 8) | 0,
	Gray16   = (1 << 28) | (0 << 24) | (16 << 16) | (0 << 8) | 0,
	Gray32   = (1 << 28) | (0 << 24) | (32 << 16) | (0 << 8) | 0,

	GrayH    = (1 << 28) | (1 << 24) | (16 << 16) | (0 << 8) | 0,
	GrayS    = (1 << 28) | (1 << 24) | (32 << 16) | (0 << 8) | 0,

	YUV410P8 = (3 << 28) | (0 << 24) | (8 << 16) | (2 << 8) | 2,
	YUV411P8 = (3 << 28) | (0 << 24) | (8 << 16) | (2 << 8) | 0,
	YUV440P8 = (3 << 28) | (0 << 24) | (8 << 16) | (0 << 8) | 1,

	YUV420P8 = (3 << 28) | (0 << 24) | (8 << 16) | (1 << 8) | 1,
	YUV422P8 = (3 << 28) | (0 << 24) | (8 << 16) | (1 << 8) | 0,
	YUV444P8 = (3 << 28) | (0 << 24) | (8 << 16) | (0 << 8) | 0,

	YUV420P9 = (3 << 28) | (0 << 24) | (9 << 16) | (1 << 8) | 1,
	YUV422P9 = (3 << 28) | (0 << 24) | (9 << 16) | (1 << 8) | 0,
	YUV444P9 = (3 << 28) | (0 << 24) | (9 << 16) | (0 << 8) | 0,

	YUV420P10 = (3 << 28) | (0 << 24) | (10 << 16) | (1 << 8) | 1,
	YUV422P10 = (3 << 28) | (0 << 24) | (10 << 16) | (1 << 8) | 0,
	YUV444P10 = (3 << 28) | (0 << 24) | (10 << 16) | (0 << 8) | 0,

	YUV420P12 = (3 << 28) | (0 << 24) | (12 << 16) | (1 << 8) | 1,
	YUV422P12 = (3 << 28) | (0 << 24) | (12 << 16) | (1 << 8) | 0,
	YUV444P12 = (3 << 28) | (0 << 24) | (12 << 16) | (0 << 8) | 0,

	YUV420P14 = (3 << 28) | (0 << 24) | (14 << 16) | (1 << 8) | 1,
	YUV422P14 = (3 << 28) | (0 << 24) | (14 << 16) | (1 << 8) | 0,
	YUV444P14 = (3 << 28) | (0 << 24) | (14 << 16) | (0 << 8) | 0,

	YUV410P16 = (3 << 28) | (0 << 24) | (16 << 16) | (2 << 8) | 2,
	YUV411P16 = (3 << 28) | (0 << 24) | (16 << 16) | (2 << 8) | 0,
	YUV440P16 = (3 << 28) | (0 << 24) | (16 << 16) | (0 << 8) | 1,

	YUV420P16 = (3 << 28) | (0 << 24) | (16 << 16) | (1 << 8) | 1,
	YUV422P16 = (3 << 28) | (0 << 24) | (16 << 16) | (1 << 8) | 0,
	YUV444P16 = (3 << 28) | (0 << 24) | (16 << 16) | (0 << 8) | 0,

	YUV410PH = (3 << 28) | (1 << 24) | (16 << 16) | (2 << 8) | 2,
	YUV410PS = (3 << 28) | (1 << 24) | (32 << 16) | (2 << 8) | 2,
	YUV411PH = (3 << 28) | (1 << 24) | (16 << 16) | (2 << 8) | 0,
	YUV411PS = (3 << 28) | (1 << 24) | (32 << 16) | (2 << 8) | 0,
	YUV440PH = (3 << 28) | (1 << 24) | (16 << 16) | (0 << 8) | 1,
	YUV440PS = (3 << 28) | (1 << 24) | (32 << 16) | (0 << 8) | 1,

	YUV420PH = (3 << 28) | (1 << 24) | (16 << 16) | (1 << 8) | 1,
	YUV420PS = (3 << 28) | (1 << 24) | (32 << 16) | (1 << 8) | 1,
	YUV422PH = (3 << 28) | (1 << 24) | (16 << 16) | (1 << 8) | 0,
	YUV422PS = (3 << 28) | (1 << 24) | (32 << 16) | (1 << 8) | 0,
	YUV444PH = (3 << 28) | (1 << 24) | (16 << 16) | (0 << 8) | 0,
	YUV444PS = (3 << 28) | (1 << 24) | (32 << 16) | (0 << 8) | 0,

	RGB24    = (2 << 28) | (0 << 24) | (8 << 16) | (0 << 8) | 0,
	RGB27    = (2 << 28) | (0 << 24) | (9 << 16) | (0 << 8) | 0,
	RGB30    = (2 << 28) | (0 << 24) | (10 << 16) | (0 << 8) | 0,
	RGB36    = (2 << 28) | (0 << 24) | (12 << 16) | (0 << 8) | 0,
	RGB42    = (2 << 28) | (0 << 24) | (14 << 16) | (0 << 8) | 0,
	RGB48    = (2 << 28) | (0 << 24) | (16 << 16) | (0 << 8) | 0,

	RGBH     = (2 << 28) | (1 << 24) | (16 << 16) | (0 << 8) | 0,
	RGBS     = (2 << 28) | (1 << 24) | (32 << 16) | (0 << 8) | 0,
}

Filter_Mode :: enum c.int {
	Parallel          = 0,
	Parallel_Requests = 1,
	Unordered         = 2,
	Frame_State       = 3,
}

Media_Type :: enum c.int {
	Video = 1,
	Audio = 2,
}

Video_Format :: struct {
	color_family:     Color_Family,
	sample_type:      Sample_Type,
	bits_per_sample:  c.int,
	bytes_per_sample: c.int,
	sub_sampling_w:   c.int,
	sub_sampling_h:   c.int,
	num_planes:       c.int,
}

Audio_Channel :: enum c.int {
	Front_Left            = 0,
	Front_Right           = 1,
	Front_Center          = 2,
	Low_Frequency         = 3,
	Back_Left             = 4,
	Back_Right            = 5,
	Front_Left_Of_Center  = 6,
	Front_Right_Of_Center = 7,
	Back_Center           = 8,
	Side_Left             = 9,
	Side_Right            = 10,
	Top_Center            = 11,
	Top_Front_Left        = 12,
	Top_Front_Center      = 13,
	Top_Front_Right       = 14,
	Top_Back_Left         = 15,
	Top_Back_Center       = 16,
	Top_Back_Right        = 17,
	Stereo_Left           = 29,
	Stereo_Right          = 30,
	Wide_Left             = 31,
	Wide_Right            = 32,
	Surround_Direct_Left  = 33,
	Surround_Direct_Right = 34,
	Low_Frequency_2       = 35,
}

Audio_Format :: struct {
	sample_type:      Sample_Type,
	bits_per_sample:  c.int,
	bytes_per_sample: c.int,
	num_channels:     c.int,
	channel_layout:   u64,
}

Property_Type :: enum c.int {
	Unset       = 0,
	Int         = 1,
	Float       = 2,
	Data        = 3,
	Function    = 4,
	Video_Node  = 5,
	Audio_Node  = 6,
	Video_Frame = 7,
	Audio_Frame = 8,
}

Map_Property_Error :: enum c.int {
	Success = 0,
	Unset   = 1,
	Type    = 2,
	Error   = 3,
	Index   = 4,
}

Map_Append_Mode :: enum c.int {
	Replace = 0,
	Append  = 1,
}

Core_Info :: struct {
	version_string:        cstring,
	core:                  c.int,
	api:                   c.int,
	num_threads:           c.int,
	max_framebuffer_size:  i64,
	used_framebuffer_size: i64,
}

Video_Info :: struct {
	format:     Video_Format,
	fps_num:    i64,
	fps_den:    i64,
	width:      c.int,
	height:     c.int,
	num_frames: c.int,
}

Audio_Info :: struct {
	format:      Audio_Format,
	sample_rate: c.int,
	num_samples: i64,
	num_frames:  c.int,
}

Activation_Reason :: enum c.int {
	Initial          = 0,
	All_Frames_Ready = 1,
	Error            = -1,
}

Message_Type :: enum c.int {
	Debug       = 0,
	Information = 1,
	Warning     = 2,
	Critical    = 3,
	Fatal       = 4,
}

Core_Creation_Flag :: enum c.int {
	Enable_Graph_Inspection   = 0,
	Disable_Auto_Loading      = 1,
	Disable_Library_Unloading = 2,
	Enable_Frame_Ref_Debug    = 3,
}
Core_Creation_Flags :: bit_set[Core_Creation_Flag; c.int]

Plugin_Config_Flag :: enum c.int {
	Modifiable = 0,
}
Plugin_Config_Flags :: bit_set[Plugin_Config_Flag; c.int]

Data_Type_Hint :: enum c.int {
	Unknown = -1,
	Binary  = 0,
	Utf8    = 1,
}

Request_Pattern :: enum c.int {
	General               = 0,
	No_Frame_Reuse        = 1,
	Strict_Spatial        = 2,
	Frame_Reuse_Last_Only = 3,
}

Cache_Mode :: enum c.int {
	Auto          = -1,
	Force_Disable = 0,
	Force_Enable  = 1,
}

Get_VapourSynth_API :: #type proc "c" (version: c.int) -> ^API
Public_Function :: #type proc "c" (in_map: ^VSMap, out_map: ^VSMap, user_data: rawptr, core: ^Core, vsapi: ^API)
Init_Plugin :: #type proc "c" (plugin: ^Plugin, vspapi: ^Plugin_API)
Free_Function_Data :: #type proc "c" (user_data: rawptr)
Filter_Get_Frame :: #type proc "c" (n: c.int, activation_reason: Activation_Reason, instance_data: rawptr, frame_data: ^rawptr, frame_ctx: ^Frame_Context, core: ^Core, vsapi: ^API) -> ^VSFrame
Filter_Free :: #type proc "c" (instance_data: rawptr, core: ^Core, vsapi: ^API)
Frame_Done_Callback :: #type proc "c" (user_data: rawptr, f: ^VSFrame, n: c.int, node: ^Node, error_msg: cstring)
Log_Handler :: #type proc "c" (msg_type: Message_Type, msg: cstring, user_data: rawptr)
Log_Handler_Free :: #type proc "c" (user_data: rawptr)

Plugin_API :: struct {
	getAPIVersion:    proc "c" () -> c.int,
	configPlugin:     proc "c" (identifier, pluginNamespace, name: cstring, pluginVersion, apiVersion: c.int, flags: Plugin_Config_Flags, plugin: ^Plugin) -> c.int,
	registerFunction: proc "c" (name, args, returnType: cstring, argsFunc: Public_Function, functionData: rawptr, plugin: ^Plugin) -> c.int,
}

Filter_Dependency :: struct {
	source:          ^Node,
	request_pattern: Request_Pattern,
}

// Matches VapourSynth4.h API 4.0 struct VSAPI layout 1:1 (106 function pointers).
API :: struct {
	createVideoFilter:           proc "c" (out_map: ^VSMap, name: cstring, vi: ^Video_Info, getFrame: Filter_Get_Frame, free: Filter_Free, filterMode: Filter_Mode, dependencies: [^]Filter_Dependency, numDeps: c.int, instanceData: rawptr, core: ^Core),
	createVideoFilter2:          proc "c" (name: cstring, vi: ^Video_Info, getFrame: Filter_Get_Frame, free: Filter_Free, filterMode: Filter_Mode, dependencies: [^]Filter_Dependency, numDeps: c.int, instanceData: rawptr, core: ^Core) -> ^Node,
	createAudioFilter:           proc "c" (out_map: ^VSMap, name: cstring, ai: ^Audio_Info, getFrame: Filter_Get_Frame, free: Filter_Free, filterMode: Filter_Mode, dependencies: [^]Filter_Dependency, numDeps: c.int, instanceData: rawptr, core: ^Core),
	createAudioFilter2:          proc "c" (name: cstring, ai: ^Audio_Info, getFrame: Filter_Get_Frame, free: Filter_Free, filterMode: Filter_Mode, dependencies: [^]Filter_Dependency, numDeps: c.int, instanceData: rawptr, core: ^Core) -> ^Node,
	setLinearFilter:             proc "c" (node: ^Node) -> c.int,
	setCacheMode:                proc "c" (node: ^Node, mode: Cache_Mode),
	setCacheOptions:             proc "c" (node: ^Node, fixedSize, maxSize, maxHistorySize: c.int),

	freeNode:                    proc "c" (node: ^Node),
	addNodeRef:                  proc "c" (node: ^Node) -> ^Node,
	getNodeType:                 proc "c" (node: ^Node) -> Media_Type,
	getVideoInfo:                proc "c" (node: ^Node) -> ^Video_Info,
	getAudioInfo:                proc "c" (node: ^Node) -> ^Audio_Info,

	newVideoFrame:               proc "c" (format: ^Video_Format, width, height: c.int, propSrc: ^VSFrame, core: ^Core) -> ^VSFrame,
	newVideoFrame2:              proc "c" (format: ^Video_Format, width, height: c.int, planeSrc: [^]^VSFrame, planes: [^]c.int, propSrc: ^VSFrame, core: ^Core) -> ^VSFrame,
	newAudioFrame:               proc "c" (format: ^Audio_Format, numSamples: c.int, propSrc: ^VSFrame, core: ^Core) -> ^VSFrame,
	newAudioFrame2:              proc "c" (format: ^Audio_Format, numSamples: c.int, channelSrc: [^]^VSFrame, channels: [^]c.int, propSrc: ^VSFrame, core: ^Core) -> ^VSFrame,
	freeFrame:                   proc "c" (f: ^VSFrame),
	addFrameRef:                 proc "c" (f: ^VSFrame) -> ^VSFrame,
	copyFrame:                   proc "c" (f: ^VSFrame, core: ^Core) -> ^VSFrame,
	getFramePropertiesRO:        proc "c" (f: ^VSFrame) -> ^VSMap,
	getFramePropertiesRW:        proc "c" (f: ^VSFrame) -> ^VSMap,

	getStride:                   proc "c" (f: ^VSFrame, plane: c.int) -> c.ptrdiff_t,
	getReadPtr:                  proc "c" (f: ^VSFrame, plane: c.int) -> [^]u8,
	getWritePtr:                 proc "c" (f: ^VSFrame, plane: c.int) -> [^]u8,

	getVideoFrameFormat:         proc "c" (f: ^VSFrame) -> ^Video_Format,
	getAudioFrameFormat:         proc "c" (f: ^VSFrame) -> ^Audio_Format,
	getFrameType:                proc "c" (f: ^VSFrame) -> Media_Type,
	getFrameWidth:               proc "c" (f: ^VSFrame, plane: c.int) -> c.int,
	getFrameHeight:              proc "c" (f: ^VSFrame, plane: c.int) -> c.int,
	getFrameLength:              proc "c" (f: ^VSFrame) -> c.int,

	getVideoFormatName:          proc "c" (format: ^Video_Format, buffer: [^]u8) -> c.int,
	getAudioFormatName:          proc "c" (format: ^Audio_Format, buffer: [^]u8) -> c.int,
	queryVideoFormat:            proc "c" (format: ^Video_Format, colorFamily: Color_Family, sampleType: Sample_Type, bitsPerSample, subSamplingW, subSamplingH: c.int, core: ^Core) -> c.int,
	queryAudioFormat:            proc "c" (format: ^Audio_Format, sampleType: Sample_Type, bitsPerSample: c.int, channelLayout: u64, core: ^Core) -> c.int,
	queryVideoFormatID:          proc "c" (colorFamily: Color_Family, sampleType: Sample_Type, bitsPerSample, subSamplingW, subSamplingH: c.int, core: ^Core) -> Preset_Video_Format,
	getVideoFormatByID:          proc "c" (format: ^Video_Format, id: Preset_Video_Format, core: ^Core) -> c.int,

	getFrame:                    proc "c" (n: c.int, node: ^Node, errorMsg: [^]u8, bufSize: c.int) -> ^VSFrame,
	getFrameAsync:               proc "c" (n: c.int, node: ^Node, callback: Frame_Done_Callback, userData: rawptr),
	getFrameFilter:              proc "c" (n: c.int, node: ^Node, frameCtx: ^Frame_Context) -> ^VSFrame,
	requestFrameFilter:          proc "c" (n: c.int, node: ^Node, frameCtx: ^Frame_Context),
	releaseFrameEarly:           proc "c" (node: ^Node, n: c.int, frameCtx: ^Frame_Context),
	cacheFrame:                  proc "c" (frame: ^VSFrame, n: c.int, frameCtx: ^Frame_Context),
	setFilterError:              proc "c" (errorMessage: cstring, frameCtx: ^Frame_Context),

	createFunction:              proc "c" (func: Public_Function, userData: rawptr, free: Free_Function_Data, core: ^Core) -> ^Function,
	freeFunction:                proc "c" (f: ^Function),
	addFunctionRef:              proc "c" (f: ^Function) -> ^Function,
	callFunction:                proc "c" (func: ^Function, in_map, out_map: ^VSMap),

	createMap:                   proc "c" () -> ^VSMap,
	freeMap:                     proc "c" (m: ^VSMap),
	clearMap:                    proc "c" (m: ^VSMap),
	copyMap:                     proc "c" (src, dst: ^VSMap),

	mapSetError:                 proc "c" (m: ^VSMap, errorMessage: cstring),
	mapGetError:                 proc "c" (m: ^VSMap) -> cstring,

	mapNumKeys:                  proc "c" (m: ^VSMap) -> c.int,
	mapGetKey:                   proc "c" (m: ^VSMap, index: c.int) -> cstring,
	mapDeleteKey:                proc "c" (m: ^VSMap, key: cstring) -> c.int,
	mapNumElements:              proc "c" (m: ^VSMap, key: cstring) -> c.int,
	mapGetType:                  proc "c" (m: ^VSMap, key: cstring) -> Property_Type,
	mapSetEmpty:                 proc "c" (m: ^VSMap, key: cstring, type: Property_Type) -> c.int,

	mapGetInt:                   proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> i64,
	mapGetIntSaturated:          proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> c.int,
	mapGetIntArray:              proc "c" (m: ^VSMap, key: cstring, err: ^Map_Property_Error) -> [^]i64,
	mapSetInt:                   proc "c" (m: ^VSMap, key: cstring, i: i64, append: Map_Append_Mode) -> c.int,
	mapSetIntArray:              proc "c" (m: ^VSMap, key: cstring, i: [^]i64, size: c.int) -> c.int,

	mapGetFloat:                 proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> f64,
	mapGetFloatSaturated:        proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> f32,
	mapGetFloatArray:            proc "c" (m: ^VSMap, key: cstring, err: ^Map_Property_Error) -> [^]f64,
	mapSetFloat:                 proc "c" (m: ^VSMap, key: cstring, d: f64, append: Map_Append_Mode) -> c.int,
	mapSetFloatArray:            proc "c" (m: ^VSMap, key: cstring, d: [^]f64, size: c.int) -> c.int,

	mapGetData:                  proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> [^]u8,
	mapGetDataSize:              proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> c.int,
	mapGetDataTypeHint:          proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> Data_Type_Hint,
	mapSetData:                  proc "c" (m: ^VSMap, key: cstring, data: [^]u8, size: c.int, type: Data_Type_Hint, append: Map_Append_Mode) -> c.int,

	mapGetNode:                  proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> ^Node,
	mapSetNode:                  proc "c" (m: ^VSMap, key: cstring, node: ^Node, append: Map_Append_Mode) -> c.int,
	mapConsumeNode:              proc "c" (m: ^VSMap, key: cstring, node: ^Node, append: Map_Append_Mode) -> c.int,

	mapGetFrame:                 proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> ^VSFrame,
	mapSetFrame:                 proc "c" (m: ^VSMap, key: cstring, f: ^VSFrame, append: Map_Append_Mode) -> c.int,
	mapConsumeFrame:             proc "c" (m: ^VSMap, key: cstring, f: ^VSFrame, append: Map_Append_Mode) -> c.int,

	mapGetFunction:              proc "c" (m: ^VSMap, key: cstring, index: c.int, err: ^Map_Property_Error) -> ^Function,
	mapSetFunction:              proc "c" (m: ^VSMap, key: cstring, func: ^Function, append: Map_Append_Mode) -> c.int,
	mapConsumeFunction:          proc "c" (m: ^VSMap, key: cstring, func: ^Function, append: Map_Append_Mode) -> c.int,

	registerFunction:            proc "c" (name, args, returnType: cstring, argsFunc: Public_Function, functionData: rawptr, plugin: ^Plugin) -> c.int,
	getPluginByID:               proc "c" (identifier: cstring, core: ^Core) -> ^Plugin,
	getPluginByNamespace:        proc "c" (ns: cstring, core: ^Core) -> ^Plugin,
	getNextPlugin:               proc "c" (plugin: ^Plugin, core: ^Core) -> ^Plugin,
	getPluginName:               proc "c" (plugin: ^Plugin) -> cstring,
	getPluginID:                 proc "c" (plugin: ^Plugin) -> cstring,
	getPluginNamespace:          proc "c" (plugin: ^Plugin) -> cstring,
	getNextPluginFunction:       proc "c" (func: ^Plugin_Function, plugin: ^Plugin) -> ^Plugin_Function,
	getPluginFunctionByName:     proc "c" (name: cstring, plugin: ^Plugin) -> ^Plugin_Function,
	getPluginFunctionName:       proc "c" (func: ^Plugin_Function) -> cstring,
	getPluginFunctionArguments:  proc "c" (func: ^Plugin_Function) -> cstring,
	getPluginFunctionReturnType: proc "c" (func: ^Plugin_Function) -> cstring,
	getPluginPath:               proc "c" (plugin: ^Plugin) -> cstring,
	getPluginVersion:            proc "c" (plugin: ^Plugin) -> c.int,
	invoke:                      proc "c" (plugin: ^Plugin, name: cstring, args: ^VSMap) -> ^VSMap,

	createCore:                  proc "c" (flags: Core_Creation_Flags) -> ^Core,
	freeCore:                    proc "c" (core: ^Core),
	setMaxCacheSize:             proc "c" (bytes: i64, core: ^Core) -> i64,
	setThreadCount:              proc "c" (threads: c.int, core: ^Core) -> c.int,
	getCoreInfo:                 proc "c" (core: ^Core, info: ^Core_Info),
	getAPIVersion:               proc "c" () -> c.int,

	logMessage:                  proc "c" (msgType: Message_Type, msg: cstring, core: ^Core),
	addLogHandler:               proc "c" (handler: Log_Handler, free: Log_Handler_Free, userData: rawptr, core: ^Core) -> ^Log_Handle,
	removeLogHandler:            proc "c" (handle: ^Log_Handle, core: ^Core) -> c.int,
}
