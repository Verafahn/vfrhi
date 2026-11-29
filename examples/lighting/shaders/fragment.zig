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

const in_world = @extern(*addrspace(.input) Vec3, .{
    .name = "v_world_position",
    .decoration = .{ .location = 0 },
});
const in_normal = @extern(*addrspace(.input) Vec3, .{
    .name = "v_normal",
    .decoration = .{ .location = 1 },
});
const in_color = @extern(*addrspace(.input) Vec3, .{
    .name = "v_color",
    .decoration = .{ .location = 2 },
});
const out_color = @extern(*addrspace(.output) Vec4, .{
    .name = "out_color",
    .decoration = .{ .location = 0 },
});

export fn main() callconv(.{ .spirv_fragment = .{} }) void {
    const normal_length = @sqrt(@reduce(.Add, in_normal.* *
        in_normal.*));
    const normal = in_normal.* *
        @as(Vec3, @splat(1.0 / normal_length));

    const light_position = Vec3{
        uniforms.light_position[0],
        uniforms.light_position[1],
        uniforms.light_position[2],
    };
    const to_light = light_position - in_world.*;
    const distance = @sqrt(@reduce(.Add, to_light * to_light));
    const light_direction = to_light *
        @as(Vec3, @splat(1.0 / distance));

    const diffuse = @max(
        @reduce(.Add, normal * light_direction),
        0.0,
    );
    const attenuation = 1.0 / (1.0 +
        0.12 * distance +
        0.035 * distance * distance);

    const base_color = Vec3{
        uniforms.base_color[0],
        uniforms.base_color[1],
        uniforms.base_color[2],
    } * in_color.*;
    const light_color = Vec3{
        uniforms.light_color[0],
        uniforms.light_color[1],
        uniforms.light_color[2],
    };
    const ambient = uniforms.params[0];
    const emissive = uniforms.params[1];
    const lit = base_color *
        @as(Vec3, @splat(ambient + diffuse * attenuation)) +
        light_color * @as(Vec3, @splat(emissive));

    out_color.* = .{ lit[0], lit[1], lit[2], 1.0 };
}
