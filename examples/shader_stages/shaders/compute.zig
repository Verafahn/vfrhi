const std = @import("std");

const Vec4 = @Vector(4, f32);

const Image = @SpirvType(.{ .image = .{
    .usage = .{ .storage = f32 },
    .format = .rgba32f,
    .dim = .@"2d",
    .depth = .not_depth,
    .access = .write_only,
    .arrayed = false,
    .multisampled = false,
} });

const Uniforms = extern struct {
    params: Vec4,
};

const uniforms = @extern(*addrspace(.uniform) Uniforms, .{
    .name = "uniforms",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 1 } },
});
const output_image = @extern(*addrspace(.constant) Image, .{
    .name = "output_image",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 0 } },
});

export fn main() callconv(.{ .spirv_kernel = .{
    .x = 8,
    .y = 8,
    .z = 1,
} }) void {
    const invocation = std.spirv.global_invocation_id;

    const x = @as(f32, @floatFromInt(invocation[0])) / 256.0;
    const y = @as(f32, @floatFromInt(invocation[1])) / 256.0;
    const time = uniforms.params[0];

    const red = @sin((x * 9.0 + time) * std.math.pi) *
        0.5 + 0.5;
    const green = @sin((y * 7.0 - time * 0.8) * std.math.pi) *
        0.5 + 0.5;
    const blue = @sin(((x + y) * 12.0 + time * 1.3) *
        std.math.pi) * 0.5 + 0.5;

    const coordinate: @Vector(2, u32) = .{
        invocation[0],
        invocation[1],
    };
    const texel: Vec4 = .{ red, green, blue, 1.0 };
    asm volatile (
        \\%loaded_image = OpLoad %Image %image
        \\OpImageWrite %loaded_image %coordinate %texel
        :
        : [Image] "t" (Image),
          [image] "" (output_image),
          [coordinate] "" (coordinate),
          [texel] "" (texel),
    );
}
