const std = @import("std");

const Vec2 = @Vector(2, f32);
const Vec4 = @Vector(4, f32);

const Image = @SpirvType(.{ .image = .{
    .usage = .{ .sampled = f32 },
    .format = .unknown,
    .dim = .@"2d",
    .depth = .not_depth,
    .access = .unknown,
    .arrayed = false,
    .multisampled = false,
} });
const SampledImage = @SpirvType(.{ .sampled_image = Image });

const in_uv = @extern(*addrspace(.input) Vec2, .{
    .name = "v_uv",
    .decoration = .{ .location = 0 },
});
const image = @extern(*addrspace(.constant) SampledImage, .{
    .name = "image",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 0 } },
});
const out_color = @extern(*addrspace(.output) Vec4, .{
    .name = "out_color",
    .decoration = .{ .location = 0 },
});

export fn main() callconv(.{ .spirv_fragment = .{} }) void {
    const texel = std.spirv.imageSampleImplicitLod(image, in_uv.*);
    out_color.* = .{
        texel[0],
        texel[1],
        texel[2],
        1.0,
    };
}
