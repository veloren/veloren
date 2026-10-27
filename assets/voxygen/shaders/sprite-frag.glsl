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

#include_defs

layout(location = 0) in vec3 f_pos;
layout(location = 1) flat in uint f_norm_idx;
layout(location = 2) flat in float f_select;
layout(location = 3) flat in ivec4 m_vox;
layout(location = 4) flat in vec4 f_inst_glow;
layout(location = 5) flat in float f_inst_light;
layout(location = 6) in vec3 m_pos;

#ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
layout(location = 7) flat in uint f_inst_idx;
#endif
layout(location = 8) flat in vec3 m_cam_pos;
layout(location = 9) in vec3 m_ray_dir;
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

const int WRAP_W_EXP = 11;
const int WRAP_W = 1 << WRAP_W_EXP;
const float TMAX = 1000.0;

const uint VOXEL_NONE = 255;
const uint OUT_OF_BOUNDS = -1;

struct Ray {
    vec3 origin, dir, inv_dir;
};


int align_tex(int index) {
    return (index >> 2) + int((index & 3) != 0);
}

vec4 get_tex(int index) {
    ivec2 tex_coord = ivec2(index & (WRAP_W - 1), index >> WRAP_W_EXP);
    vec4 tex = texelFetch(sampler2D(t_col_light, s_col_light), tex_coord, 0);
    return tex;
}

uint get_voxel(ivec3 coord, int vox_ptr) {
    // z-first
    int index = coord.z + (coord.y + coord.x * m_vox.y) * m_vox.z;
    int tex_index = index >> 2;
    return uint(get_tex(vox_ptr + tex_index)[index & 3] * 255.0);
}

uint dda(Ray ray, ivec3 size, inout uint axis, out float t_hit) {
    ivec3 coord_step = ivec3(sign(ray.dir));
    ivec3 hit_axes_offset = ivec3(ray.dir > vec3(0));

    vec3 ray_start = ray.origin;
    // voxel that where the ray is
    ivec3 coord = ivec3(floor(ray_start));
    coord = clamp(coord, ivec3(0), size - 1);

    vec3 t = mix((vec3(coord + hit_axes_offset) - ray.origin) * ray.inv_dir, vec3(TMAX), vec3(ray.dir == vec3(0)));

    vec3 t_step = abs(ray.inv_dir);
    ivec3 end = ivec3(mix(size - 1, ivec3(0), ray.dir < vec3(0)));

    uint i = 0;
    while (true) {
        uint voxel = get_voxel(coord, m_vox.w);
        if (voxel != VOXEL_NONE) {
            t_hit = t[axis] - t_step[axis];
            return voxel;
        }

        if (++i > 128) {
            return OUT_OF_BOUNDS;
        }

        if (t.x < t.y) {
            if (t.x < t.z) {
                if (coord.x == end.x) break;
                axis = 0;
                coord.x += coord_step.x;
                t.x += t_step.x;
            } else {
                if (coord.z == end.z) break;
                axis = 2;
                coord.z += coord_step.z;
                t.z += t_step.z;
            }
        } else {
            if (t.y < t.z) {
                if (coord.y == end.y) break;
                axis = 1;
                coord.y += coord_step.y;
                t.y += t_step.y;
            } else {
                if (coord.z == end.z) break;
                axis = 2;
                coord.z += coord_step.z;
                t.z += t_step.z;
            }
        }
    }

    return VOXEL_NONE;
}

vec4 get_material_raw(uint mat_id, int mat_ptr) {
    vec4 raw = get_tex(mat_ptr + int(mat_id));
    return raw;
}

float get_ao(vec3 pos, int ao_ptr) {
    vec3 rel = fract(pos);
    uint ao = get_voxel(ivec3(pos), ao_ptr);

    float value = mix(
        mix(
            mix(float((ao >> 0) & 0x1), float((ao >> 1) & 0x1), rel.x),
            mix(float((ao >> 2) & 0x1), float((ao >> 3) & 0x1), rel.x),
            rel.y
        ),
        mix(
            mix(float((ao >> 4) & 0x1), float((ao >> 5) & 0x1), rel.x),
            mix(float((ao >> 6) & 0x1), float((ao >> 7) & 0x1), rel.x),
            rel.y
        ),
        rel.z
    );
    return value;
}

bool aabb(vec3 bmin, vec3 bmax, Ray ray, out float tmin, out int axis) {
    vec3 t1 = (bmin - ray.origin) * ray.inv_dir;
    vec3 t2 = (bmax - ray.origin) * ray.inv_dir;

    vec3 tnear = min(t1, t2);
    vec3 tfar = max(t1, t2);

    float tmax = min(tfar.x, min(tfar.y, tfar.z));

    // The ray is intersecting AABB, but the whole AABB is behing us
    if (tmax < 0) {
        return false;
    }

    // Need to know which axis
    if (tnear.x > tnear.y) {
        if (tnear.x > tnear.z) {
            tmin = tnear.x;
            axis = 0;
        } else {
            tmin = tnear.z;
            axis = 2;
        }
    } else {
        if (tnear.y > tnear.z) {
            tmin = tnear.y;
            axis = 1;
        } else {
            tmin = tnear.z;
            axis = 2;
        }
    }


    // if tmin > tmax: the ray doesn't intersect AABB
    // else: tmin < 0: starts within AABB
    //       tmin > 0: starts outside
    return tmin <= tmax;
}

bool within(vec3 x, vec3 min, vec3 max) {
    return all(min <= x) && all(x < max);
}

void main() {
    #ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
        float dither_factor = 1.0 - clamp((distance(focus_pos.xy, f_pos.xy) - (sprite_render_distance - FADE_DIST)) / FADE_DIST, 0, 1);
        if (dither(gl_FragCoord.xy, dither_factor, f_inst_idx)) {
            discard;
        }
    #endif


    uint axis = f_norm_idx & 0x3u;
    vec3 dir = m_ray_dir;
    Ray ray = Ray(m_pos, dir, 1 / dir);

    #ifdef WRITE_DEPTH
    const vec3 NEAR_CULL_MARGIN = vec3(2.75);
    bool is_pos = (f_norm_idx >> 2) == 1;
    if (within(m_cam_pos, -NEAR_CULL_MARGIN, m_vox.xyz + NEAR_CULL_MARGIN)) {
        ray.origin = m_cam_pos;
        if (!within(m_cam_pos, vec3(0), m_vox.xyz)) {
            float t;
            if (!aabb(vec3(0), m_vox.xyz, ray, t, axis)) {
                discard;
            }
            ray.origin += ray.dir * t;
        }
    } else if ((m_ray_dir[axis] > 0) == is_pos) {
        discard;
    }
    #endif


    mat4 f_inst_mat;
    f_inst_mat[0] = f_inst_mat0;
    f_inst_mat[1] = f_inst_mat1;
    f_inst_mat[2] = f_inst_mat2;
    f_inst_mat[3] = f_inst_mat3;


    float t;
    uint mat_id = dda(ray, m_vox.xyz, axis, t);

    if (mat_id == OUT_OF_BOUNDS) {
        ivec3 c = ivec3(m_pos);
        float interleave = (c.x + c.y + c.z) % 2;
        tgt_color = vec4(vec3(1, 0, 1) * interleave, 1);

        #ifdef WRITE_DEPTH
        vec3 f_pos = (f_inst_mat * vec4(m_pos, 1)).xyz;
        vec4 clip_pos = all_mat * vec4(f_pos, 1);
        float depth = clip_pos.z / clip_pos.w;
        gl_FragDepth = depth;
        #endif

        return;
    }

    if (mat_id == VOXEL_NONE) {
        discard;
    }

    vec3 advance = dir * t;
    vec3 hit_pos = ray.origin + advance;
    vec3 f_pos = (f_inst_mat * vec4(hit_pos, 1)).xyz;

    #ifdef WRITE_DEPTH
    vec4 clip_pos = all_mat * vec4(f_pos, 1);
    float depth = clip_pos.z / clip_pos.w;
    gl_FragDepth = depth;
    #endif

    ivec3 ao_size = m_vox.xyz;
    int vox_size = m_vox.x * m_vox.y * m_vox.z;
    int vox_ao_size = ao_size.x * ao_size.y * ao_size.z;

    int vox_ptr = m_vox.w;
    int ao_ptr = vox_ptr + align_tex(vox_size);
    int mat_ptr = ao_ptr + align_tex(vox_size);

    vec4 raw = get_material_raw(mat_id, mat_ptr);

    float f_ao = get_ao(hit_pos, ao_ptr);
    float min = 0.2;
    f_ao = f_ao * (1 - min) + min;
    uint material = 0xFFu;
    vec3 f_col = raw_extract_col_attr(raw, material);

    // Determine normal
    // TODO: do changes here effect perf on vulkan
    // TODO: dx12 doesn't like dynamic index
    // TODO: use mix?
    // Shader@0x000001AABD89BEE0(112,43-53): error X4576: Input array signature parameter  cannot be indexed dynamically.
    vec3 norm;
    if (axis == 0) {
        norm = f_inst_mat[0].xyz * -sign(dir[0]);
    } else if (axis == 1) {
        norm = f_inst_mat[1].xyz * -sign(dir[1]);
    } else {
        norm = f_inst_mat[2].xyz * -sign(dir[2]);
    }
    vec3 f_norm = normalize(norm);

#ifdef EXPERIMENTAL_BAREMINIMUM
    tgt_color = vec4(simple_lighting(f_pos.xyz, f_col, f_ao), 1);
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
