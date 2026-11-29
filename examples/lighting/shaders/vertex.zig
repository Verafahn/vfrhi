const std = @import("std");

const Vec3 = @Vector(3, f32);
const Vec4 = @Vector(4, f32);
const Mat4 = [4]Vec4;

const Uniforms = extern struct {
    mvp: Mat4,
    model: Mat4,
    light_position: Vec4,
    eye_position: Vec4,
    base_color: Vec4,
    light_color: Vec4,
    params: Vec4,
};

const uniforms = @extern(*addrspace(.uniform) Uniforms, .{
    .name = "uniforms",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 0 } },
});

const in_position = @extern(*addrspace(.input) Vec3, .{
    .name = "vertex_position",
    .decoration = .{ .location = 0 },
});
const in_normal = @extern(*addrspace(.input) Vec3, .{
    .name = "vertex_normal",
    .decoration = .{ .location = 1 },
});
const in_color = @extern(*addrspace(.input) Vec3, .{
    .name = "vertex_color",
    .decoration = .{ .location = 2 },
});
const out_world = @extern(*addrspace(.output) Vec3, .{
    .name = "v_world_position",
    .decoration = .{ .location = 0 },
});
const out_normal = @extern(*addrspace(.output) Vec3, .{
    .name = "v_normal",
    .decoration = .{ .location = 1 },
});
const out_color = @extern(*addrspace(.output) Vec3, .{
    .name = "v_color",
    .decoration = .{ .location = 2 },
});

export fn main() callconv(.spirv_vertex) void {
    const position = in_position.*;
    const clip =
        uniforms.mvp[0] * @as(Vec4, @splat(position[0])) +
        uniforms.mvp[1] * @as(Vec4, @splat(position[1])) +
        uniforms.mvp[2] * @as(Vec4, @splat(position[2])) +
        uniforms.mvp[3];
    std.spirv.position_out.* = clip;

    out_world.* = .{
        uniforms.model[0][0] * position[0] +
            uniforms.model[1][0] * position[1] +
            uniforms.model[2][0] * position[2] +
            uniforms.model[3][0],
        uniforms.model[0][1] * position[0] +
            uniforms.model[1][1] * position[1] +
            uniforms.model[2][1] * position[2] +
            uniforms.model[3][1],
        uniforms.model[0][2] * position[0] +
            uniforms.model[1][2] * position[1] +
            uniforms.model[2][2] * position[2] +
            uniforms.model[3][2],
    };

    const normal = in_normal.*;
    out_normal.* = .{
        uniforms.model[0][0] * normal[0] +
            uniforms.model[1][0] * normal[1] +
            uniforms.model[2][0] * normal[2],
        uniforms.model[0][1] * normal[0] +
            uniforms.model[1][1] * normal[1] +
            uniforms.model[2][1] * normal[2],
        uniforms.model[0][2] * normal[0] +
            uniforms.model[1][2] * normal[1] +
            uniforms.model[2][2] * normal[2],
    };

    out_color.* = in_color.*;
}
