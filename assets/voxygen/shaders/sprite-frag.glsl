#version 440 core

#include <constants.glsl>

#ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
    #include <random.glsl>
#endif

#define LIGHTING_TYPE LIGHTING_TYPE_REFLECTION

#define LIGHTING_REFLECTION_KIND LIGHTING_REFLECTION_KIND_GLOSSY

#if (FLUID_MODE == FLUID_MODE_LOW)
    #define LIGHTING_TRANSPORT_MODE LIGHTING_TRANSPORT_MODE_IMPORTANCE
#elif (FLUID_MODE >= FLUID_MODE_MEDIUM)
    #define LIGHTING_TRANSPORT_MODE LIGHTING_TRANSPORT_MODE_RADIANCE
#endif

#define LIGHTING_DISTRIBUTION_SCHEME LIGHTING_DISTRIBUTION_SCHEME_MICROFACET

#define LIGHTING_DISTRIBUTION LIGHTING_DISTRIBUTION_BECKMANN

#define HAS_SHADOW_MAPS

#include <globals.glsl>

layout(location = 0) in vec3 f_pos;
layout(location = 1) flat in uint f_norm_idx;
layout(location = 2) flat in float f_select;
layout(location = 3) in ivec4 f_vox;
layout(location = 4) in vec4 f_inst_glow;
layout(location = 5) in float f_inst_light;
layout(location = 6) in vec3 m_pos;

#ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
layout(location = 7) flat in uint f_inst_idx;
#endif
layout(location = 9) in vec3 f_ray_dir;
layout(location = 10) flat in vec4 f_inst_mat0;
layout(location = 11) flat in vec4 f_inst_mat1;
layout(location = 12) flat in vec4 f_inst_mat2;
layout(location = 13) flat in vec4 f_inst_mat3;

layout(set = 2, binding = 0)
uniform texture2D t_col_light;
layout(set = 2, binding = 1)
uniform sampler s_col_light;

layout(location = 0) out vec4 tgt_color;
layout(location = 1) out uvec4 tgt_mat;

#include <sky.glsl>
#include <light.glsl>
#include <lod.glsl>

const float FADE_DIST = 32.0;

const int WRAP_W_EXP = 10;
const int WRAP_W = 1 << 10;
const float TMAX = 1000.0;
const uint VOXEL_NONE = 255;

struct Ray {
    vec3 origin, dir, inv_dir;
};

ivec3 imix(ivec3 a, ivec3 b, bvec3 c) {
    return ivec3(
        c.x ? b.x : a.x,
        c.y ? b.y : a.y,
        c.z ? b.z : a.z
    );
    // return ivec3(mix(a, b, ivec3(c)));
}

vec4 get_tex(int index) {
    ivec2 tex_coord = ivec2(index & (WRAP_W - 1), index >> WRAP_W_EXP);
    vec4 tex = texelFetch(sampler2D(t_col_light, s_col_light), tex_coord, 0);
    return tex;
}

uint get_voxel(ivec3 coord) {
    // z-first
    int index = coord.z + (coord.y + coord.x * f_vox.y) * f_vox.z;
    int tex_index = f_vox.w + index >> 2;
    return uint(get_tex(tex_index)[index & 3] * 255.0) & 0xFF;
    // return coord == ivec3(0) ? 0u : VOXEL_NONE;
    // return coord.xy == ivec2(1) ? 0u : VOXEL_NONE;
    // return coord.xyz == coord.zxy ? 0u : VOXEL_NONE;
    // return sin(coord.x * 0.7) * 3 > coord.z ? 0u : VOXEL_NONE;
}

uint dda(Ray ray, ivec3 size, uint axismin, out float t_hit, out uint axis_hit) {
    bvec3 is_dir_neg = ray.dir < vec3(0);
    ivec4 coord_step = ivec4(imix(ivec3(1), ivec3(-1), is_dir_neg), 0);
    ivec3 hit_axes_offset = imix(ivec3(1), ivec3(0), is_dir_neg);

    // vec3 ray_start = fma(ray.dir, vec3(max(0, aabb_hit.tmin)), ray.origin);
    vec3 ray_start = ray.origin;
    // voxel that where the ray is
    ivec3 coord = ivec3(floor(ray_start));

    // if aabb_hit.tmin > 0 {
    //     coord[aabb_hit.axismin] = select(bmin, bmax - 1, is_dir_neg)[aabb_hit.axismin];
    // }
    coord[axismin] = imix(ivec3(0), size - 1, is_dir_neg)[axismin];
    // coord = clamp(coord, ivec3(0), size - 1);

    vec3 t = mix((vec3(coord + hit_axes_offset) - ray.origin) * ray.inv_dir, vec3(TMAX), vec3(ray.dir == vec3(0)));

    vec4 t_step = vec4(abs(ray.inv_dir), 0.0);
    ivec3 end = imix(size, ivec3(-1), is_dir_neg);

    while (true) {
        uint voxel = get_voxel(coord);
        if (voxel != VOXEL_NONE) {
            t_hit = t[axis_hit] - t_step[axis_hit];
            return voxel;
        }
        
        float tmin = min(min(t.x, t.y), t.z);
        axis_hit = (tmin == t.x) ? 0 : ((tmin == t.y) ? 1 : 2);
        // coord[axis_hit] += coord_step[axis_hit];
        coord += (tmin == t.x) ? coord_step.xww : ((tmin == t.y) ? coord_step.wyw : coord_step.wwz);
        // coord += imix(ivec3(0), coord_step.xyz, equal(vec3(tmin), t));
        if (any(equal(coord, end))) { break; }
        // t[axis_hit] += t_step[axis_hit];
        t += (tmin == t.x) ? t_step.xww : ((tmin == t.y) ? t_step.wyw : t_step.wwz);
        // t += mix(ivec3(0), t_step.xyz, equal(vec3(tmin), t));
        

        // if (t.x < t.y) {
        //     if (t.x < t.z) {
        //         axis_hit = 0;
        //         coord.x += coord_step.x;
        //         if (coord.x == end.x) break;
        //         t.x += t_step.x;
        //     } else {
        //         axis_hit = 2;
        //         coord.z += coord_step.z;
        //         if (coord.z == end.z) break;
        //         t.z += t_step.z;
        //     }
        // } else {
        //     if (t.y < t.z) {
        //         axis_hit = 1;
        //         coord.y += coord_step.y;
        //         if (coord.y == end.y) break;
        //         t.y += t_step.y;
        //     } else {
        //         axis_hit = 2;
        //         coord.z += coord_step.z;
        //         if (coord.z == end.z) break;
        //         t.z += t_step.z;
        //     }
        // }
    }

    return VOXEL_NONE;
}

vec4 get_material_raw(uint mat_id) {
    int size = f_vox.x * f_vox.y * f_vox.z;
    // Materials are aligned as 4 bytes
    int index = (f_vox.w + size >> 2) + int((size & 3) != 0);
    vec4 raw = get_tex(index + int(mat_id));
    return raw;
}

void main() {
    #ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
        float dither_factor = 1.0 - clamp((distance(focus_pos.xy, f_pos.xy) - (sprite_render_distance - FADE_DIST)) / FADE_DIST, 0, 1);
        if (dither(gl_FragCoord.xy, dither_factor, f_inst_idx)) {
            discard;
        }
    #endif

    mat4 f_inst_mat;
    f_inst_mat[0] = f_inst_mat0;
    f_inst_mat[1] = f_inst_mat1;
    f_inst_mat[2] = f_inst_mat2;
    f_inst_mat[3] = f_inst_mat3;

    float t;
    vec3 dir = f_ray_dir;
    // dir = vec3(0);
    // dir[f_norm_idx % 3] = f_norm_idx / 3 == 0 ? 1 : -1;
    uint hit_axis = f_norm_idx % 3;
    uint axis;
    uint mat_id = dda(Ray(m_pos, dir, 1 / dir), f_vox.xyz, hit_axis, t, axis);

    if (mat_id == VOXEL_NONE) {
        discard;
    }

    // ray - sphere
    // vec3 m = m_pos - vec3(4.0);
    // float descriminent = 4 * (pow(dot(m, dir), 2) - dot(dir, dir) * (dot(m, m) - pow(4, 2)));
    // if (descriminent < 0.0) {
    //     discard;
    // }

    vec3 advance = dir * t - 1;
    vec3 f_pos = (f_inst_mat * vec4(m_pos + advance, 1)).xyz - focus_off.xyz;
    vec4 clip_pos = all_mat * vec4(f_pos, 1);
    float depth = clip_pos.z / clip_pos.w;
    gl_FragDepth = depth;
    // float t_hit = length((f_inst_mat * vec4(advance, 0)).xyz);

    // mat_id = 0;
    vec4 raw = get_material_raw(mat_id);

    float f_ao;
    uint material = 0xFFu;
    vec3 f_col = raw_extract_col_light_figure(raw, f_ao, material);
    vec3 norm;
    if (axis == 0) {
        norm = f_inst_mat[0].xyz * -sign(dir[0]);
    } else if (axis == 1) {
        norm = f_inst_mat[1].xyz * -sign(dir[1]);
    } else {
        norm = f_inst_mat[2].xyz * -sign(dir[2]);
    }
    vec3 f_norm = normalize(norm);

// #define EXPERIMENTAL_BAREMINIMUM

#ifdef EXPERIMENTAL_BAREMINIMUM
    tgt_color = vec4(simple_lighting(f_pos.xyz, f_col, f_ao), 1);
    tgt_color = vec4(f_col, 1);
    // tgt_color = vec4(m_pos, 1);
    // tgt_color = vec4(vec3(mat_id / 8), 1);
    // tgt_color = vec4(vec3(i) / 16, 1);
    // tgt_color = vec4(max(vec3(0), f_norm), 1);
    // tgt_color = vec4(vec3(depth), 1);
    // tgt_color = vec4(max(dir, vec3(0)), 1);
    // tgt_color = vec4(step(1, max(dir, vec3(0))), 1);
    // tgt_color = vec4(vec3(hit_axis) / 3.0, 1);
    // tgt_color = vec4(vec3(f_norm_idx / 3) / 2.0, 1);
    // tgt_color = vec4(floor(m_pos) / vec3(f_vox.xyz), 1);
#else

    vec3 cam_to_frag = normalize(f_pos - cam_pos.xyz);
    vec3 view_dir = -cam_to_frag;

#if (SHADOW_MODE == SHADOW_MODE_CHEAP || SHADOW_MODE == SHADOW_MODE_MAP || FLUID_MODE >= FLUID_MODE_MEDIUM)
    float f_alt = alt_at(f_pos.xy);
#elif (SHADOW_MODE == SHADOW_MODE_NONE || FLUID_MODE == FLUID_MODE_LOW)
    float f_alt = f_pos.z;
#endif

#if (SHADOW_MODE == SHADOW_MODE_CHEAP || SHADOW_MODE == SHADOW_MODE_MAP)
    vec4 f_shadow = textureMaybeBicubic(t_horizon, s_horizon, pos_to_tex(f_pos.xy));
    float sun_shade_frac = horizon_at2(f_shadow, f_alt, f_pos, sun_dir);
#elif (SHADOW_MODE == SHADOW_MODE_NONE)
    float sun_shade_frac = 1.0;
#endif
    float moon_shade_frac = 1.0;

    DirectionalLight sun_info = get_sun_info(sun_dir, sun_shade_frac, f_pos);
    DirectionalLight moon_info = get_moon_info(moon_dir, moon_shade_frac);

    vec3 surf_color = f_col;
    float alpha = 1.0;
    const float n2 = 1.5;
    const float R_s2s0 = pow(abs((1.0 - n2) / (1.0 + n2)), 2);
    const float R_s1s0 = pow(abs((1.3325 - n2) / (1.3325 + n2)), 2);
    const float R_s2s1 = pow(abs((1.0 - 1.3325) / (1.0 + 1.3325)), 2);
    const float R_s1s2 = pow(abs((1.3325 - 1.0) / (1.3325 + 1.0)), 2);
    float R_s = (f_pos.z < f_alt) ? mix(R_s2s1 * R_s1s0, R_s1s0, medium.x) : mix(R_s2s0, R_s1s2 * R_s2s0, medium.x);

    vec3 k_a = vec3(1.0);
    vec3 k_d = vec3(1.0);
    vec3 k_s = vec3(R_s);

    vec3 emitted_light = vec3(1);
    vec3 reflected_light = vec3(1);

    // Make voxel shadows block the sun and moon
    sun_info.block = f_inst_light;
    moon_info.block = f_inst_light;

    float max_light = 0.0;

    vec3 cam_attenuation = vec3(1);
    float fluid_alt = max(f_pos.z + 1, floor(f_alt + 1));
    vec3 mu = medium.x == MEDIUM_WATER ? MU_WATER : vec3(0.0);
    #if (FLUID_MODE >= FLUID_MODE_MEDIUM)
        cam_attenuation =
            medium.x == MEDIUM_WATER ? compute_attenuation_point(cam_pos.xyz, view_dir, mu, fluid_alt, f_pos)
            : compute_attenuation_point(f_pos, -view_dir, mu, fluid_alt, cam_pos.xyz);
    #endif

    // Prevent the sky affecting light when underground
    float not_underground = clamp((f_pos.z - f_alt) / 128.0 + 1.0, 0.0, 1.0);

    max_light += get_sun_diffuse2(sun_info, moon_info, f_norm, view_dir, f_pos, mu, cam_attenuation, fluid_alt, k_a, k_d, k_s, alpha, f_norm, 1.0, emitted_light, reflected_light);

    emitted_light *= sun_info.block;
    reflected_light *= sun_info.block;

    max_light += lights_at(f_pos, f_norm, view_dir, mu, cam_attenuation, fluid_alt, k_a, k_d, k_s, alpha, f_norm, 1.0, emitted_light, reflected_light);

    // Apply baked lighting from emissive blocks
    float glow_mag = length(f_inst_glow.xyz) + 0.001;
    vec3 glow = pow(f_inst_glow.w, 3.0) * 6.0
        * glow_light(f_pos)
        * mix((max(dot(f_norm, f_inst_glow.xyz / glow_mag) * 0.5 + 0.5, 0.0)), 1.0, 1.0 / (1.0 + glow_mag * 10.0));
    emitted_light += glow * cam_attenuation;
    // Highlight sprites with incorrect lighting due to chunk border issues
    // if (glow_mag < 0.01 && f_inst_glow.w > 0.05) {
    //     emitted_light += 100;
    // }

    float ao = f_ao;
    reflected_light *= ao;
    emitted_light *= ao;

    float point_shadow = shadow_at(f_pos, f_norm);
    reflected_light *= point_shadow;
    emitted_light *= point_shadow;

    float render_alpha = 1.0;
    uint render_mat = MAT_FIGURE;

    if ((material & 31u) != 0) {
        apply_cell_material(material, f_pos, f_norm, surf_color, emitted_light, render_alpha, render_mat);
    }

    surf_color = illuminate(max_light, view_dir, surf_color * emitted_light, surf_color * reflected_light);

    surf_color += f_select * (surf_color + 0.1) * vec3(0.15, 0.15, 0.15);

    tgt_color = vec4(surf_color, render_alpha);
    tgt_mat = uvec4(uvec3((f_norm + 1.0) * 127.0), render_mat);
#endif
}
