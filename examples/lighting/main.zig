const std = @import("std");
const rhi = @import("vfrhi");
const framework = @import("framework");

const vertex_spv align(32) = @embedFile("vert_spv").*;
const fragment_spv align(32) = @embedFile("frag_spv").*;

const Vec3 = @Vector(3, f32);
const Mat4 = [4][4]f32;

const Vertex = extern struct {
    position: [3]f32,
    normal: [3]f32,
    color: [3]f32,
};

const Uniforms = extern struct {
    mvp: Mat4,
    model: Mat4,
    light_position: [4]f32,
    eye_position: [4]f32,
    base_color: [4]f32,
    light_color: [4]f32,
    params: [4]f32,
};

/// Size reserved for one uniform buffer.
///
/// Direct3D 12 requires a constant buffer view size that is a multiple
/// of 256 bytes, so the buffer is larger than `Uniforms`.
const uniform_buffer_size: u64 = 256;

fn face(
    p0: [3]f32,
    p1: [3]f32,
    p2: [3]f32,
    p3: [3]f32,
    normal: [3]f32,
    color: [3]f32,
) [4]Vertex {
    return .{
        .{ .position = p0, .normal = normal, .color = color },
        .{ .position = p1, .normal = normal, .color = color },
        .{ .position = p2, .normal = normal, .color = color },
        .{ .position = p3, .normal = normal, .color = color },
    };
}

const cube_vertices =
    face(
        .{ 0.7, -0.7, 0.7 },
        .{ 0.7, -0.7, -0.7 },
        .{ 0.7, 0.7, -0.7 },
        .{ 0.7, 0.7, 0.7 },
        .{ 1, 0, 0 },
        .{ 0.95, 0.35, 0.3 },
    ) ++
    face(
        .{ -0.7, -0.7, -0.7 },
        .{ -0.7, -0.7, 0.7 },
        .{ -0.7, 0.7, 0.7 },
        .{ -0.7, 0.7, -0.7 },
        .{ -1, 0, 0 },
        .{ 0.75, 0.25, 0.22 },
    ) ++
    face(
        .{ -0.7, 0.7, 0.7 },
        .{ 0.7, 0.7, 0.7 },
        .{ 0.7, 0.7, -0.7 },
        .{ -0.7, 0.7, -0.7 },
        .{ 0, 1, 0 },
        .{ 0.4, 0.85, 0.35 },
    ) ++
    face(
        .{ -0.7, -0.7, -0.7 },
        .{ 0.7, -0.7, -0.7 },
        .{ 0.7, -0.7, 0.7 },
        .{ -0.7, -0.7, 0.7 },
        .{ 0, -1, 0 },
        .{ 0.28, 0.55, 0.28 },
    ) ++
    face(
        .{ -0.7, -0.7, 0.7 },
        .{ 0.7, -0.7, 0.7 },
        .{ 0.7, 0.7, 0.7 },
        .{ -0.7, 0.7, 0.7 },
        .{ 0, 0, 1 },
        .{ 0.3, 0.5, 0.95 },
    ) ++
    face(
        .{ 0.7, -0.7, -0.7 },
        .{ -0.7, -0.7, -0.7 },
        .{ -0.7, 0.7, -0.7 },
        .{ 0.7, 0.7, -0.7 },
        .{ 0, 0, -1 },
        .{ 0.22, 0.3, 0.7 },
    );

const cube_indices = [_]u16{
    0,  1,  2,  0,  2,  3,
    4,  5,  6,  4,  6,  7,
    8,  9,  10, 8,  10, 11,
    12, 13, 14, 12, 14, 15,
    16, 17, 18, 16, 18, 19,
    20, 21, 22, 20, 22, 23,
};

const SphereMesh = struct {
    vertices: []Vertex,
    indices: []u16,
};

/// Generates a UV sphere on the unit radius.
fn createSphere(
    allocator: std.mem.Allocator,
    latitude_segments: u32,
    longitude_segments: u32,
) !SphereMesh {
    const row_length = longitude_segments + 1;
    const vertex_count = (latitude_segments + 1) * row_length;
    const index_count = latitude_segments * longitude_segments * 6;
    const vertices = try allocator.alloc(Vertex, vertex_count);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u16, index_count);
    errdefer allocator.free(indices);

    const latitude_count: f32 = @floatFromInt(latitude_segments);
    const longitude_count: f32 = @floatFromInt(longitude_segments);
    for (0..latitude_segments + 1) |latitude| {
        const theta = std.math.pi *
            @as(f32, @floatFromInt(latitude)) / latitude_count;
        const sin_theta = @sin(theta);
        const cos_theta = @cos(theta);
        for (0..longitude_segments + 1) |longitude| {
            const phi = 2.0 * std.math.pi *
                @as(f32, @floatFromInt(longitude)) / longitude_count;
            const normal = [3]f32{
                sin_theta * @cos(phi),
                cos_theta,
                sin_theta * @sin(phi),
            };
            vertices[latitude * row_length + longitude] = .{
                .position = normal,
                .normal = normal,
                .color = .{ 1.0, 1.0, 1.0 },
            };
        }
    }

    var index: usize = 0;
    for (0..latitude_segments) |latitude| {
        for (0..longitude_segments) |longitude| {
            const a: u16 = @intCast(latitude * row_length + longitude);
            const b = a + 1;
            const c = a + @as(u16, @intCast(row_length));
            const d = c + 1;
            indices[index..][0..6].* = .{ a, c, b, b, c, d };
            index += 6;
        }
    }

    return .{ .vertices = vertices, .indices = indices };
}

fn identity() Mat4 {
    return .{
        .{ 1, 0, 0, 0 },
        .{ 0, 1, 0, 0 },
        .{ 0, 0, 1, 0 },
        .{ 0, 0, 0, 1 },
    };
}

fn multiply(a: Mat4, b: Mat4) Mat4 {
    var result: Mat4 = undefined;
    for (0..4) |row| {
        for (0..4) |column| {
            result[row][column] =
                a[row][0] * b[0][column] +
                a[row][1] * b[1][column] +
                a[row][2] * b[2][column] +
                a[row][3] * b[3][column];
        }
    }
    return result;
}

/// Converts a row-major matrix into the column-major layout the
/// shaders consume as four `vec4` columns.
fn toColumns(m: Mat4) Mat4 {
    var result: Mat4 = undefined;
    for (0..4) |row| {
        for (0..4) |column| {
            result[row][column] = m[column][row];
        }
    }
    return result;
}

fn rotationX(angle: f32) Mat4 {
    const c = @cos(angle);
    const s = @sin(angle);
    return .{
        .{ 1, 0, 0, 0 },
        .{ 0, c, -s, 0 },
        .{ 0, s, c, 0 },
        .{ 0, 0, 0, 1 },
    };
}

fn rotationY(angle: f32) Mat4 {
    const c = @cos(angle);
    const s = @sin(angle);
    return .{
        .{ c, 0, s, 0 },
        .{ 0, 1, 0, 0 },
        .{ -s, 0, c, 0 },
        .{ 0, 0, 0, 1 },
    };
}

fn translation(offset: Vec3) Mat4 {
    var result = identity();
    result[0][3] = offset[0];
    result[1][3] = offset[1];
    result[2][3] = offset[2];
    return result;
}

fn scaling(scale: f32) Mat4 {
    return .{
        .{ scale, 0, 0, 0 },
        .{ 0, scale, 0, 0 },
        .{ 0, 0, scale, 0 },
        .{ 0, 0, 0, 1 },
    };
}

fn perspective(
    field_of_view: f32,
    aspect_ratio: f32,
    near: f32,
    far: f32,
) Mat4 {
    const f = 1.0 / @tan(field_of_view * 0.5);
    return .{
        .{ f / aspect_ratio, 0, 0, 0 },
        .{ 0, f, 0, 0 },
        .{
            0,
            0,
            far / (near - far),
            far * near / (near - far),
        },
        .{ 0, 0, -1, 0 },
    };
}

fn dot(a: Vec3, b: Vec3) f32 {
    return @reduce(.Add, a * b);
}

fn cross(a: Vec3, b: Vec3) Vec3 {
    return .{
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    };
}

fn normalize(value: Vec3) Vec3 {
    return value * @as(Vec3, @splat(1.0 / @sqrt(dot(value, value))));
}

fn lookAt(eye: Vec3, target: Vec3, up: Vec3) Mat4 {
    const z_axis = normalize(eye - target);
    const x_axis = normalize(cross(up, z_axis));
    const y_axis = cross(z_axis, x_axis);
    return .{
        .{
            x_axis[0],
            x_axis[1],
            x_axis[2],
            -dot(x_axis, eye),
        },
        .{
            y_axis[0],
            y_axis[1],
            y_axis[2],
            -dot(y_axis, eye),
        },
        .{
            z_axis[0],
            z_axis[1],
            z_axis[2],
            -dot(z_axis, eye),
        },
        .{ 0, 0, 0, 1 },
    };
}

/// Runs the lighting example.
pub fn main(init: std.process.Init) !void {
    const cli = try framework.parseArgs(
        init.gpa,
        init.minimal.args,
    );
    if (cli.help) {
        framework.printUsage(
            "Draws a rotating cube lit by a visible point light.",
        );
        return;
    }

    const sphere = try createSphere(init.gpa, 12, 24);
    defer init.gpa.free(sphere.vertices);
    defer init.gpa.free(sphere.indices);

    var app = try framework.App.init(init.gpa, .{
        .title = "vfrhi lighting",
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

    const uniform_layout = try device.createDescriptorSetLayout(.{
        .bindings = &.{.{
            .binding = 0,
            .kind = .uniform_buffer,
            .stages = .{ .vertex = true, .fragment = true },
        }},
    });
    defer uniform_layout.destroy();
    const pipeline_layout = try device.createPipelineLayout(.{
        .descriptor_sets = &.{uniform_layout.resource},
    });
    defer pipeline_layout.destroy();

    const pipeline = try device.createGraphicsPipeline(.{
        .layout = pipeline_layout.resource,
        .vertex = vertex_shader.resource,
        .fragment = fragment_shader.resource,
        .vertex_layout = .{
            .bindings = &.{.{ .stride = @sizeOf(Vertex) }},
            .attributes = &.{
                .{
                    .location = 0,
                    .format = .r32g32b32_float,
                    .offset = 0,
                },
                .{
                    .location = 1,
                    .format = .r32g32b32_float,
                    .offset = 12,
                },
                .{
                    .location = 2,
                    .format = .r32g32b32_float,
                    .offset = 24,
                },
            },
        },
        .cull = .none,
        .depth = .{ .enable = true, .write = true },
        .color_formats = &.{.b8g8r8a8_srgb},
        .depth_format = .d32_float,
    });
    defer pipeline.destroy();

    const cube_vertex_buffer = try device.createBuffer(.{
        .size = std.mem.sliceAsBytes(&cube_vertices).len,
        .usage = .{ .vertex = true },
        .memory = .{ .host_visible = true },
        .initial_data = std.mem.sliceAsBytes(&cube_vertices),
    });
    defer cube_vertex_buffer.destroy();
    const cube_index_buffer = try device.createBuffer(.{
        .size = std.mem.sliceAsBytes(&cube_indices).len,
        .usage = .{ .index = true },
        .memory = .{ .host_visible = true },
        .initial_data = std.mem.sliceAsBytes(&cube_indices),
    });
    defer cube_index_buffer.destroy();

    const light_vertex_buffer = try device.createBuffer(.{
        .size = std.mem.sliceAsBytes(sphere.vertices).len,
        .usage = .{ .vertex = true },
        .memory = .{ .host_visible = true },
        .initial_data = std.mem.sliceAsBytes(sphere.vertices),
    });
    defer light_vertex_buffer.destroy();
    const light_index_buffer = try device.createBuffer(.{
        .size = std.mem.sliceAsBytes(sphere.indices).len,
        .usage = .{ .index = true },
        .memory = .{ .host_visible = true },
        .initial_data = std.mem.sliceAsBytes(sphere.indices),
    });
    defer light_index_buffer.destroy();

    const cube_uniforms = try device.createBuffer(.{
        .size = uniform_buffer_size,
        .usage = .{ .uniform = true },
        .memory = .{ .host_visible = true },
    });
    defer cube_uniforms.destroy();
    const light_uniforms = try device.createBuffer(.{
        .size = uniform_buffer_size,
        .usage = .{ .uniform = true },
        .memory = .{ .host_visible = true },
    });
    defer light_uniforms.destroy();

    const cube_set = try device.createDescriptorSet(.{
        .layout = uniform_layout.resource,
    });
    defer cube_set.destroy();
    try cube_set.update(&.{.{
        .binding = 0,
        .kind = .{ .buffer = .{ .buffer = cube_uniforms.resource } },
    }});
    const light_set = try device.createDescriptorSet(.{
        .layout = uniform_layout.resource,
    });
    defer light_set.destroy();
    try light_set.update(&.{.{
        .binding = 0,
        .kind = .{ .buffer = .{ .buffer = light_uniforms.resource } },
    }});

    const depth_texture = try device.createTexture(.{
        .format = .d32_float,
        .width = app.width(),
        .height = app.height(),
        .usage = .{ .depth_attachment = true },
    });
    defer depth_texture.destroy();
    const depth_view = try depth_texture.createView(.{});
    defer depth_view.destroy();

    const light_color = Vec3{ 1.15, 1.05, 0.9 };
    const eye_position = Vec3{ 0.0, 1.4, 4.5 };
    const target = Vec3{ 0.0, 0.0, 0.0 };
    const up = Vec3{ 0.0, 1.0, 0.0 };

    const animation_start = std.Io.Clock.Timestamp.now(
        init.io,
        .awake,
    );
    var depth_ready = false;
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
        const light_angle = time * 1.1;
        const light_position = Vec3{
            @cos(light_angle) * 1.9,
            0.9 + @sin(time * 1.7) * 0.35,
            @sin(light_angle) * 1.9,
        };

        const aspect = @as(f32, @floatFromInt(app.width())) /
            @as(f32, @floatFromInt(app.height()));
        const projection = perspective(
            std.math.degreesToRadians(50.0),
            aspect,
            0.1,
            50.0,
        );
        const view = lookAt(eye_position, target, up);
        const model = multiply(
            rotationY(time * 0.9),
            rotationX(0.35),
        );
        const light_model = multiply(
            translation(light_position),
            scaling(0.16),
        );

        var cube_data: Uniforms = undefined;
        cube_data.mvp = toColumns(multiply(
            projection,
            multiply(view, model),
        ));
        cube_data.model = toColumns(model);
        cube_data.light_position = .{
            light_position[0],
            light_position[1],
            light_position[2],
            1.0,
        };
        cube_data.eye_position = .{
            eye_position[0],
            eye_position[1],
            eye_position[2],
            1.0,
        };
        cube_data.base_color = .{ 1.0, 1.0, 1.0, 1.0 };
        cube_data.light_color = .{
            light_color[0],
            light_color[1],
            light_color[2],
            1.0,
        };
        cube_data.params = .{ 0.26, 0.0, 0.0, 0.0 };
        try cube_uniforms.write(
            0,
            std.mem.asBytes(&cube_data),
        );

        var light_data = cube_data;
        light_data.mvp = toColumns(multiply(
            projection,
            multiply(view, light_model),
        ));
        light_data.model = toColumns(light_model);
        light_data.base_color = .{ 1.0, 0.85, 0.55, 1.0 };
        light_data.params = .{ 0.26, 1.0, 0.0, 0.0 };
        try light_uniforms.write(
            0,
            std.mem.asBytes(&light_data),
        );

        try app.command_buffer.begin();
        if (!depth_ready) {
            try app.command_buffer.barrier(.{
                .resource = depth_texture.resource,
                .src_stage = .top_of_pipe,
                .dst_stage = .all_commands,
                .dst_access = .{
                    .depth_stencil_attachment_write = true,
                },
                .layout_before = .undefined,
                .layout_after = .depth_attachment,
            });
            depth_ready = true;
        }
        try app.beginPassWithDepth(
            frame,
            .{},
            depth_view.resource,
        );
        try app.command_buffer.bindPipeline(.{
            .pipeline = pipeline.resource,
        });
        try app.setViewport();
        try app.setScissor();

        try app.command_buffer.bindDescriptorSets(.{
            .layout = pipeline_layout.resource,
            .sets = &.{cube_set.resource},
        });
        try app.command_buffer.bindVertexBuffers(.{
            .buffers = &.{cube_vertex_buffer.resource},
        });
        try app.command_buffer.bindIndexBuffer(.{
            .buffer = cube_index_buffer.resource,
            .type = .uint16,
        });
        try app.command_buffer.drawIndexed(.{
            .index_count = @intCast(cube_indices.len),
        });

        try app.command_buffer.bindDescriptorSets(.{
            .layout = pipeline_layout.resource,
            .sets = &.{light_set.resource},
        });
        try app.command_buffer.bindVertexBuffers(.{
            .buffers = &.{light_vertex_buffer.resource},
        });
        try app.command_buffer.bindIndexBuffer(.{
            .buffer = light_index_buffer.resource,
            .type = .uint16,
        });
        try app.command_buffer.drawIndexed(.{
            .index_count = @intCast(sphere.indices.len),
        });

        try app.endPass(frame);
        try app.command_buffer.end();
        try app.endFrame(frame);

        frame_index += 1;
    }

    try app.waitIdle();
    std.debug.print(
        "lighting: rendered {d} frame(s) with {s}\n",
        .{ frame_index, cli.backend.name() },
    );
}
