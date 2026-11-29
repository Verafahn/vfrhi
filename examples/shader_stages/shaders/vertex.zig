const std = @import("std");

const Vec2 = @Vector(2, f32);

const in_position = @extern(*addrspace(.input) Vec2, .{
    .name = "vertex_position",
    .decoration = .{ .location = 0 },
});
const in_uv = @extern(*addrspace(.input) Vec2, .{
    .name = "vertex_uv",
    .decoration = .{ .location = 1 },
});
const out_uv = @extern(*addrspace(.output) Vec2, .{
    .name = "v_uv",
    .decoration = .{ .location = 0 },
});

export fn main() callconv(.spirv_vertex) void {
    const position = in_position.*;
    std.spirv.position_out.* = .{
        position[0],
        position[1],
        0.0,
        1.0,
    };
    out_uv.* = in_uv.*;
}
