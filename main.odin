package main

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:math/linalg"
import "core:mem"
import sdl "vendor:sdl3"
import sdl_image "vendor:sdl3/image"

default_context: runtime.Context

main :: proc() {
	context.logger = log.create_console_logger()
	default_context = context

	sdl.SetLogPriorities(.VERBOSE)
	// sdl.SetLogOutputFunction(
	// 	proc "c" (
	// 		userdata: rawptr,
	// 		category: sdl.LogCategory,
	// 		priority: sdl.LogPriority,
	// 		message: cstring,
	// 	) {
	// 		context = default_context
	// 		log.debugf("SDL {} [{}]: {}", category, priority, message)
	// 	},
	// 	nil,
	// )

	ok := sdl.Init({.VIDEO}); assert(ok)

	window := sdl.CreateWindow("Hello SDL3", 1280, 780, {}); assert(window != nil)
	defer sdl.DestroyWindow(window)

	gpu := sdl.CreateGPUDevice({.SPIRV, .MSL}, true, nil); assert(gpu != nil)
	defer sdl.DestroyGPUDevice(gpu)

	ok = sdl.ClaimWindowForGPUDevice(gpu, window); assert(ok)

	vert_shader := load_shader(gpu, "shaders/vertex", .VERTEX, 1, 0); assert(vert_shader != nil)
	frag_shader := load_shader(
		gpu,
		"shaders/fragment",
		.FRAGMENT,
		0,
		1,
	); assert(frag_shader != nil)

	// Load the pixels
	// Create texture on gpu
	load_cmd_buff := sdl.AcquireGPUCommandBuffer(gpu)
	load_copy_pass := sdl.BeginGPUCopyPass(load_cmd_buff)
	img_size: [2]i32
	texture := sdl_image.LoadGPUTexture(
		gpu,
		load_copy_pass,
		"assets/cobblestone_1.png",
		&img_size.x,
		&img_size.y,
	)
	sdl.EndGPUCopyPass(load_copy_pass)
	ok = sdl.SubmitGPUCommandBuffer(load_cmd_buff)
	// assign texture coordinates to vertices
	//create a sampler for the shader
	//make shader sample colors from textures

	// Describe vertex attributes and vertex buffers in the pipeline
	// Create vertex data
	Vec3 :: [3]f32
	Vertex_Data :: struct {
		pos:   Vec3,
		color: sdl.FColor,
		uv:    [2]f32,
	}

	WHITE := sdl.FColor{1, 1, 1, 1}

	vertices := []Vertex_Data {
		{pos = {-0.5, 0.5, 0}, color = WHITE, uv = {0, 0}}, // top left
		{pos = {0.5, 0.5, 0}, color = WHITE, uv = {1, 0}}, // top right
		{pos = {-0.5, -0.5, 0}, color = WHITE, uv = {0, 1}}, // bottom left
		{pos = {0.5, -0.5, 0}, color = WHITE, uv = {1, 1}}, //bottom right
	}

	indices := []u16{0, 1, 2, 2, 1, 3}
	indices_byte_size := len(indices) * size_of(indices[0])

	vertex_attributes := []sdl.GPUVertexAttribute {
		{
			buffer_slot = 0,
			location = 0,
			format = .FLOAT3,
			offset = u32(offset_of(Vertex_Data, pos)),
		},
		{
			buffer_slot = 0,
			location = 1,
			format = .FLOAT4,
			offset = u32(offset_of(Vertex_Data, color)),
		},
		{
			buffer_slot = 0,
			location = 2,
			format = .FLOAT2,
			offset = u32(offset_of(Vertex_Data, uv)),
		},
	}

	verticies_byte_size := len(vertices) * size_of(vertices[0])
	// create vertex buffer
	vertex_buff := sdl.CreateGPUBuffer(gpu, {usage = {.VERTEX}, size = u32(verticies_byte_size)})
	indices_buff := sdl.CreateGPUBuffer(gpu, {usage = {.INDEX}, size = u32(indices_byte_size)})

	// upload vertex data to vertex buffer
	//- create transfer buffer
	transfer_buff := sdl.CreateGPUTransferBuffer(
		gpu,
		{usage = .UPLOAD, size = u32(verticies_byte_size + indices_byte_size)},
	)
	// - map transfer buffer mem and cop from cpu
	transfer_mem := transmute([^]byte)sdl.MapGPUTransferBuffer(gpu, transfer_buff, false)
	mem.copy(transfer_mem, raw_data(vertices), verticies_byte_size)
	mem.copy(transfer_mem[verticies_byte_size:], raw_data(indices), indices_byte_size)
	sdl.UnmapGPUTransferBuffer(gpu, transfer_buff)

	copy_cmd_buff := sdl.AcquireGPUCommandBuffer(gpu)
	copy_pass := sdl.BeginGPUCopyPass(copy_cmd_buff)
	sdl.UploadToGPUBuffer(
		copy_pass,
		{transfer_buffer = transfer_buff},
		{buffer = vertex_buff, size = u32(verticies_byte_size)},
		false,
	)
	sdl.UploadToGPUBuffer(
		copy_pass,
		{transfer_buffer = transfer_buff, offset = u32(verticies_byte_size)},
		{buffer = indices_buff, size = u32(indices_byte_size)},
		false,
	)

	sdl.EndGPUCopyPass(copy_pass)
	ok = sdl.SubmitGPUCommandBuffer(copy_cmd_buff)

	sdl.ReleaseGPUTransferBuffer(gpu, transfer_buff)

	sampler := sdl.CreateGPUSampler(gpu, {})
	// - begin copy pass
	// -  invoke copy commands
	// - end copy pass and submit


	pipeline := sdl.CreateGPUGraphicsPipeline(
		gpu,
		{
			vertex_shader = vert_shader,
			fragment_shader = frag_shader,
			primitive_type = .TRIANGLELIST,
			vertex_input_state = {
				num_vertex_buffers = 1,
				vertex_buffer_descriptions = &(sdl.GPUVertexBufferDescription {
						slot = 0,
						pitch = size_of(Vertex_Data),
					}),
				num_vertex_attributes = u32(len(vertex_attributes)),
				vertex_attributes = raw_data(vertex_attributes),
			},
			target_info = {
				num_color_targets = 1,
				color_target_descriptions = &(sdl.GPUColorTargetDescription {
						format = sdl.GetGPUSwapchainTextureFormat(gpu, window),
					}),
			},
		},
	)
	defer sdl.ReleaseGPUGraphicsPipeline(gpu, pipeline)

	sdl.ReleaseGPUShader(gpu, vert_shader)
	sdl.ReleaseGPUShader(gpu, frag_shader)

	win_w, win_h: i32
	ok = sdl.GetWindowSize(window, &win_w, &win_h); assert(ok)


	rotation := f32(0)
	ROTATION_SPD := linalg.to_radians(f32(90))
	aspect := f32(win_w) / f32(win_h)
	projection := linalg.matrix4_perspective_f32(linalg.to_radians(f32(70)), aspect, 0.1, 1000)
	model_mat := linalg.matrix4_rotate_f32(rotation, {0, 1, 0})

	UBO :: struct {
		mvp: matrix[4, 4]f32,
	}

	last_tick := sdl.GetTicks()
	main_loop: for {
		new_tick := sdl.GetTicks()
		delta_time := f32(new_tick - last_tick) / 1000

		last_tick = new_tick
		// process events
		ev: sdl.Event
		for sdl.PollEvent(&ev) {
			#partial switch ev.type {
			case .QUIT:
				break main_loop
			case .KEY_DOWN:
				if ev.key.scancode == .ESCAPE do break main_loop
			}
		}

		// update game state

		// render
		cmd_buf := sdl.AcquireGPUCommandBuffer(gpu)
		swapchain_tex: ^sdl.GPUTexture
		ok = sdl.WaitAndAcquireGPUSwapchainTexture(
			cmd_buf,
			window,
			&swapchain_tex,
			nil,
			nil,
		); assert(ok)

		rotation += ROTATION_SPD * delta_time

		model_mat :=
			linalg.matrix4_translate_f32({0, 0, -2}) *
			linalg.matrix4_rotate_f32(rotation, {0, 1, 0})
		ubo := UBO {
			mvp = projection * model_mat,
		}

		if swapchain_tex != nil {
			color_target := sdl.GPUColorTargetInfo {
				texture     = swapchain_tex,
				load_op     = .CLEAR,
				clear_color = {0, 0.2, 0.4, 1},
				store_op    = .STORE,
			}
			render_pass := sdl.BeginGPURenderPass(cmd_buf, &color_target, 1, nil)
			sdl.BindGPUGraphicsPipeline(render_pass, pipeline)
			//bind vertex buffer to the render call
			sdl.BindGPUVertexBuffers(
				render_pass,
				0,
				&(sdl.GPUBufferBinding{buffer = vertex_buff, offset = 0}),
				1,
			)
			sdl.PushGPUVertexUniformData(cmd_buf, 0, &ubo, size_of(ubo))
			sdl.BindGPUFragmentSamplers(
				render_pass,
				0,
				&(sdl.GPUTextureSamplerBinding{texture = texture, sampler = sampler}),
				1,
			)
			sdl.BindGPUIndexBuffer(render_pass, {buffer = indices_buff}, ._16BIT)
			//sdl.DrawGPUPrimitives(render_pass, 3, 1, 0, 0)
			sdl.DrawGPUIndexedPrimitives(render_pass, 6, 1, 0, 0, 0)
			sdl.EndGPURenderPass(render_pass)
		}

		ok = sdl.SubmitGPUCommandBuffer(cmd_buf); assert(ok)
	}
}

load_shader :: proc(
	device: ^sdl.GPUDevice,
	name: string,
	stage: sdl.GPUShaderStage,
	num_uniform_buffers: u32,
	num_samplers: u32,
) -> ^sdl.GPUShader {
	formats := sdl.GetGPUShaderFormats(device)

	path: cstring
	format: sdl.GPUShaderFormat
	entrypoint: cstring
	switch {
	case .MSL in formats:
		// spirv-cross renames `main` to `main0` in generated MSL.
		path = fmt.ctprintf("%s.msl", name)
		format = {.MSL}
		entrypoint = "main0"
	case .SPIRV in formats:
		path = fmt.ctprintf("%s.spv", name)
		format = {.SPIRV}
		entrypoint = "main"
	case:
		log.error("GPU backend supports neither MSL nor SPIR-V shaders")
		return nil
	}

	code_size: uint
	code := sdl.LoadFile(path, &code_size)
	if code == nil {
		log.errorf("Couldn't load shader %s: %s", path, sdl.GetError())
		return nil
	}
	defer sdl.free(code)


	return sdl.CreateGPUShader(
		device,
		{
			code_size = code_size,
			code = ([^]u8)(code),
			entrypoint = entrypoint,
			format = format,
			stage = stage,
			num_uniform_buffers = num_uniform_buffers,
			num_samplers = num_samplers,
		},
	)
}
