const std = @import("std");
const rhi = @import("vfrhi");
const framework = @import("framework");

const vertex_spv align(32) = @embedFile("vert_spv").*;
const fragment_spv align(32) = @embedFile("frag_spv").*;
const compute_spv align(32) = @embedFile("comp_spv").*;

const texture_size: u32 = 256;
const workgroup_size: u32 = 8;

const Vertex = extern struct {
    position: [2]f32,
    uv: [2]f32,
};

const vertices = [_]Vertex{
    .{ .position = .{ -0.9, -0.9 }, .uv = .{ 0.0, 0.0 } },
    .{ .position = .{ 0.9, -0.9 }, .uv = .{ 1.0, 0.0 } },
    .{ .position = .{ 0.9, 0.9 }, .uv = .{ 1.0, 1.0 } },
    .{ .position = .{ -0.9, -0.9 }, .uv = .{ 0.0, 0.0 } },
    .{ .position = .{ 0.9, 0.9 }, .uv = .{ 1.0, 1.0 } },
    .{ .position = .{ -0.9, 0.9 }, .uv = .{ 0.0, 1.0 } },
};

/// Runs the shader stages example.
pub fn main(init: std.process.Init) !void {
    const cli = try framework.parseArgs(
        init.gpa,
        init.minimal.args,
    );
    if (cli.help) {
        framework.printUsage(
            "Generates a texture with a compute shader and draws it.",
        );
        return;
    }

    var app = try framework.App.init(init.gpa, .{
        .title = "vfrhi shader stages",
        .backend = cli.backend,
    });
    defer app.deinit();
    const device = app.device;

    const vertex_shader = try device.createShader(.{
        .code = @ptrCast(&vertex_spv),
        .entry_point = "main",
        .stage = .vertex,
    });
    defer vertex_shader.destroy();
    const fragment_shader = try device.createShader(.{
        .code = @ptrCast(&fragment_spv),
        .entry_point = "main",
        .stage = .fragment,
    });
    defer fragment_shader.destroy();
    const compute_shader = try device.createShader(.{
        .code = @ptrCast(&compute_spv),
        .entry_point = "main",
        .stage = .compute,
    });
    defer compute_shader.destroy();

    const texture = try device.createTexture(.{
        .format = .r32g32b32a32_float,
        .width = texture_size,
        .height = texture_size,
        .usage = .{ .sampled = true, .storage = true },
    });
    defer texture.destroy();
    const view = try texture.createView(.{});
    defer view.destroy();
    const sampler = try device.createSampler(.{
        .mag_filter = .linear,
        .min_filter = .linear,
        .address_u = .clamp_to_edge,
        .address_v = .clamp_to_edge,
    });
    defer sampler.destroy();

    const compute_layout = try device.createDescriptorSetLayout(.{
        .bindings = &.{
            .{
                .binding = 0,
                .kind = .storage_texture,
                .stages = .{ .compute = true },
            },
            .{
                .binding = 1,
                .kind = .uniform_buffer,
                .stages = .{ .compute = true },
            },
        },
    });
    defer compute_layout.destroy();
    const compute_pipeline_layout = try device.createPipelineLayout(.{
        .descriptor_sets = &.{compute_layout.resource},
    });
    defer compute_pipeline_layout.destroy();
    const compute_pipeline = try device.createComputePipeline(.{
        .layout = compute_pipeline_layout.resource,
        .shader = compute_shader.resource,
    });
    defer compute_pipeline.destroy();

    const graphics_layout = try device.createDescriptorSetLayout(.{
        .bindings = &.{.{
            .binding = 0,
            .kind = .combined_image_sampler,
            .stages = .{ .fragment = true },
        }},
    });
    defer graphics_layout.destroy();
    const graphics_pipeline_layout = try device.createPipelineLayout(.{
        .descriptor_sets = &.{graphics_layout.resource},
    });
    defer graphics_pipeline_layout.destroy();
    const graphics_pipeline = try device.createGraphicsPipeline(.{
        .layout = graphics_pipeline_layout.resource,
        .vertex = vertex_shader.resource,
        .fragment = fragment_shader.resource,
        .vertex_layout = .{
            .bindings = &.{.{ .stride = @sizeOf(Vertex) }},
            .attributes = &.{
                .{
                    .location = 0,
                    .format = .r32g32_float,
                    .offset = 0,
                },
                .{
                    .location = 1,
                    .format = .r32g32_float,
                    .offset = 8,
                },
            },
        },
        .depth = .{ .enable = false, .write = false },
        .color_formats = &.{.b8g8r8a8_srgb},
    });
    defer graphics_pipeline.destroy();

    const vertex_buffer = try device.createBuffer(.{
        .size = std.mem.sliceAsBytes(&vertices).len,
        .usage = .{ .vertex = true },
        .memory = .{ .host_visible = true },
        .initial_data = std.mem.sliceAsBytes(&vertices),
    });
    defer vertex_buffer.destroy();

    const time_buffer = try device.createBuffer(.{
        .size = 256,
        .usage = .{ .uniform = true },
        .memory = .{ .host_visible = true },
    });
    defer time_buffer.destroy();

    const compute_set = try device.createDescriptorSet(.{
        .layout = compute_layout.resource,
    });
    defer compute_set.destroy();
    try compute_set.update(&.{
        .{
            .binding = 0,
            .kind = .{ .texture = .{ .view = view.resource } },
        },
        .{
            .binding = 1,
            .kind = .{
                .buffer = .{ .buffer = time_buffer.resource },
            },
        },
    });
    const graphics_set = try device.createDescriptorSet(.{
        .layout = graphics_layout.resource,
    });
    defer graphics_set.destroy();
    try graphics_set.update(&.{.{
        .binding = 0,
        .kind = .{ .texture = .{
            .view = view.resource,
            .sampler = sampler.resource,
        } },
    }});

    const animation_start = std.Io.Clock.Timestamp.now(
        init.io,
        .awake,
    );
    var texture_ready = false;
    var frame_index: u32 = 0;
    while (cli.max_frames == 0 or frame_index < cli.max_frames) {
        if (app.shouldClose()) break;
        app.pollEvents();

        const frame = (try app.acquire()) orelse continue;

        const now = std.Io.Clock.Timestamp.now(init.io, .awake);
        const elapsed = animation_start.durationTo(now);
        const time: f32 = @as(f32, @floatFromInt(
            elapsed.raw.toNanoseconds(),
        )) / std.time.ns_per_s;
        const params = [4]f32{ time, 0.0, 0.0, 0.0 };
        try time_buffer.write(0, std.mem.asBytes(&params));

        try app.command_buffer.begin();
        try app.command_buffer.barrier(.{
            .resource = texture.resource,
            .src_stage = if (texture_ready)
                .fragment_shader
            else
                .top_of_pipe,
            .dst_stage = .compute_shader,
            .src_access = if (texture_ready)
                .{ .shader_read = true }
            else
                .{},
            .dst_access = .{ .shader_write = true },
            .layout_before = if (texture_ready)
                .shader_read_only
            else
                .undefined,
            .layout_after = .general,
        });
        texture_ready = true;

        try app.command_buffer.bindPipeline(.{
            .pipeline = compute_pipeline.resource,
        });
        try app.command_buffer.bindDescriptorSets(.{
            .bind_point = .compute,
            .layout = compute_pipeline_layout.resource,
            .sets = &.{compute_set.resource},
        });
        try app.command_buffer.dispatch(.{
            .x = texture_size / workgroup_size,
            .y = texture_size / workgroup_size,
        });

        try app.command_buffer.barrier(.{
            .resource = texture.resource,
            .src_stage = .compute_shader,
            .dst_stage = .fragment_shader,
            .src_access = .{ .shader_write = true },
            .dst_access = .{ .shader_read = true },
            .layout_before = .general,
            .layout_after = .shader_read_only,
        });

        try app.beginPass(frame, .{});
        try app.command_buffer.bindPipeline(.{
            .pipeline = graphics_pipeline.resource,
        });
        try app.command_buffer.bindDescriptorSets(.{
            .layout = graphics_pipeline_layout.resource,
            .sets = &.{graphics_set.resource},
        });
        try app.command_buffer.bindVertexBuffers(.{
            .buffers = &.{vertex_buffer.resource},
        });
        try app.setViewport();
        try app.setScissor();
        try app.command_buffer.draw(.{
            .vertex_count = @intCast(vertices.len),
        });
        try app.endPass(frame);
        try app.command_buffer.end();
        try app.endFrame(frame);

        frame_index += 1;
    }

    try app.waitIdle();
    std.debug.print(
        "shader stages: rendered {d} frame(s) with {s}\n",
        .{ frame_index, cli.backend.name() },
    );
}
