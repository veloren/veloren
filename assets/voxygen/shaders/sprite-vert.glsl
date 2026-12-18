#version 440 core

#include <constants.glsl>

#define LIGHTING_TYPE LIGHTING_TYPE_REFLECTION

#define LIGHTING_REFLECTION_KIND LIGHTING_REFLECTION_KIND_GLOSSY

#define LIGHTING_TRANSPORT_MODE LIGHTING_TRANSPORT_MODE_IMPORTANCE

#define LIGHTING_DISTRIBUTION_SCHEME LIGHTING_DISTRIBUTION_SCHEME_MICROFACET

#define LIGHTING_DISTRIBUTION LIGHTING_DISTRIBUTION_BECKMANN

#include <globals.glsl>
#include <srgb.glsl>
#include <sky.glsl>
#include <light.glsl>

#include_defs

layout(location = 0) in vec4 inst_mat0;
layout(location = 1) in vec4 inst_mat1;
layout(location = 2) in vec4 inst_mat2;
layout(location = 3) in vec4 inst_mat3;
layout(location = 4) in vec4 inst_glow;
// TODO: is there a better way to pack the various vertex attributes?
layout(location = 5) in uint inst_pos;
layout(location = 6) in uint inst_meta;
layout(location = 7) in float inst_light;
layout(location = 8) in float model_wind_sway; // NOTE: this only varies per model
layout(location = 9) in uvec4 model_vox; // NOTE: this could fit in less bits

layout(set = 0, binding = 15) restrict readonly buffer sprite_verts {
    uint verts[];
};

layout (std140, set = 3, binding = 0)
uniform u_terrain_locals {
    mat4 model_mat;
    ivec4 atlas_offs;
    float load_time;
};

// TODO: consider grouping into vec4's
layout(location = 0) out vec3 f_pos;
layout(location = 1) flat out uint f_norm_idx;
layout(location = 2) flat out float f_select;
layout(location = 3) flat out ivec4 m_vox;
layout(location = 4) flat out vec4 f_inst_glow;
layout(location = 5) flat out float f_inst_light;
layout(location = 6) out vec3 m_pos;
#ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
layout(location = 7) flat out uint f_inst_idx;
#endif
layout(location = 8) out vec3 m_ray_origin;
layout(location = 9) out vec3 m_ray_dir;
layout(location = 10) flat out vec4 f_inst_mat0;
layout(location = 11) flat out vec4 f_inst_mat1;
layout(location = 12) flat out vec4 f_inst_mat2;
layout(location = 13) flat out vec4 f_inst_mat3;

const float SCALE = 1.0 / 11.0;
const float SCALE_FACTOR = pow(SCALE, 1.3) * 0.2;

// vec4(vec3(position), distance)
vec4 nearest_entity(in vec3 sprite_pos, const float entity_radius_factor) {
    vec4 closest = vec4(vec3(0), 65536);

    for (uint i = 0u; i < light_shadow_count.y; i ++) {
        // Only access the array once
        Shadow S = shadows[i];
        vec3 shadow_pos = S.shadow_pos_radius.xyz - focus_off.xyz;
        float dist_sq = dot(sprite_pos - shadow_pos, sprite_pos - shadow_pos)
            - S.shadow_pos_radius.w * S.shadow_pos_radius.w * entity_radius_factor;
        if (dist_sq < closest.w) {
            closest = vec4(shadow_pos, dist_sq);
        }
    }
    closest.w = sqrt(max(closest.w, 0));
    return closest;
}

bool within(vec3 x, vec3 min, vec3 max) {
    return all(min <= x) && all(x < max);
}

// MIT License Copyright (c) 2016-2021 The Brenwill Workshop Ltd.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is furnished
// to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice (including the next
// paragraph) shall be included in all copies or substantial portions of the
// Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
// FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS
// OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
// WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF
// OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

// Implementation of 4x4 matrix inversion taken from https://github.com/KhronosGroup/
// SPIRV-Cross/blob/72a2ec4c1b56ce233e0da97a36f87af98927256c/spirv_msl.cpp#L4941-L5079
// since Metal does not natively support matrix inversion and naga shader translation
// currently just fails to translate shaders that call the GLSL function `inverse`
// (https://github.com/gfx-rs/wgpu/issues/4330).

float det2x2(float a1, float a2, float b1, float b2) {
    return a1 * b2 - b1 * a2;
}

float det3x3(float a1, float a2, float a3, float b1, float b2, float b3, float c1, float c2, float c3) {
    return a1 * det2x2(b2, b3, c2, c3) - b1 * det2x2(a2, a3, c2, c3) + c1 * det2x2(a2, a3, b2, b3);
}

mat4 inverse4x4(mat4 m) {
    mat4 adj;	// The adjoint matrix (inverse after dividing by determinant)");
    adj[0][0] =  det3x3(m[1][1], m[1][2], m[1][3], m[2][1], m[2][2], m[2][3], m[3][1], m[3][2], m[3][3]);
    adj[0][1] = -det3x3(m[0][1], m[0][2], m[0][3], m[2][1], m[2][2], m[2][3], m[3][1], m[3][2], m[3][3]);
    adj[0][2] =  det3x3(m[0][1], m[0][2], m[0][3], m[1][1], m[1][2], m[1][3], m[3][1], m[3][2], m[3][3]);
    adj[0][3] = -det3x3(m[0][1], m[0][2], m[0][3], m[1][1], m[1][2], m[1][3], m[2][1], m[2][2], m[2][3]);
    adj[1][0] = -det3x3(m[1][0], m[1][2], m[1][3], m[2][0], m[2][2], m[2][3], m[3][0], m[3][2], m[3][3]);
    adj[1][1] =  det3x3(m[0][0], m[0][2], m[0][3], m[2][0], m[2][2], m[2][3], m[3][0], m[3][2], m[3][3]);
    adj[1][2] = -det3x3(m[0][0], m[0][2], m[0][3], m[1][0], m[1][2], m[1][3], m[3][0], m[3][2], m[3][3]);
    adj[1][3] =  det3x3(m[0][0], m[0][2], m[0][3], m[1][0], m[1][2], m[1][3], m[2][0], m[2][2], m[2][3]);
    adj[2][0] =  det3x3(m[1][0], m[1][1], m[1][3], m[2][0], m[2][1], m[2][3], m[3][0], m[3][1], m[3][3]);
    adj[2][1] = -det3x3(m[0][0], m[0][1], m[0][3], m[2][0], m[2][1], m[2][3], m[3][0], m[3][1], m[3][3]);
    adj[2][2] =  det3x3(m[0][0], m[0][1], m[0][3], m[1][0], m[1][1], m[1][3], m[3][0], m[3][1], m[3][3]);
    adj[2][3] = -det3x3(m[0][0], m[0][1], m[0][3], m[1][0], m[1][1], m[1][3], m[2][0], m[2][1], m[2][3]);
    adj[3][0] = -det3x3(m[1][0], m[1][1], m[1][2], m[2][0], m[2][1], m[2][2], m[3][0], m[3][1], m[3][2]);
    adj[3][1] =  det3x3(m[0][0], m[0][1], m[0][2], m[2][0], m[2][1], m[2][2], m[3][0], m[3][1], m[3][2]);
    adj[3][2] = -det3x3(m[0][0], m[0][1], m[0][2], m[1][0], m[1][1], m[1][2], m[3][0], m[3][1], m[3][2]);
    adj[3][3] =  det3x3(m[0][0], m[0][1], m[0][2], m[1][0], m[1][1], m[1][2], m[2][0], m[2][1], m[2][2]);
    float det = (adj[0][0] * m[0][0]) + (adj[0][1] * m[1][0]) + (adj[0][2] * m[2][0]) + (adj[0][3] * m[3][0]);
    return (det != 0.0f) ? (adj * (1.0f / det)) : m;
}

// End of MIT licensed snippet

void main() {
    // Matrix to transform this sprite instance from model space to chunk space
    mat4 inst_mat;
    inst_mat[0] = inst_mat0;
    inst_mat[1] = inst_mat1;
    inst_mat[2] = inst_mat2;
    inst_mat[3] = inst_mat3;

    // Below is how the transforms work, we will get to the final matrix step by step
    // M_inst = T(-focus_off) * T(terrain_pop + curve_world) * M_model * T(rel_pos) * M_sway * M_inst * R_door
    mat4 f_inst_mat = inst_mat;

    // Worldpos of the chunk that this sprite is in
    vec3 chunk_offs = -focus_off.xyz;

    f_inst_glow = inst_glow;
    f_inst_light = inst_light;

    uint vert_page_index = uint(gl_VertexIndex);

    if ((inst_meta & (1 << 29)) != 0) {
        // Change winding order by mirroring the vertices on the quad.
        // By flipping bottom bit to map 0,1,2,3 to 1,0,3,2
        vert_page_index = vert_page_index ^ 1;
    }

    // Index of the vertex data in the 1D vertex texture
    uint vertex_index = vert_page_index;

    uint v_pos_norm = verts[vertex_index];

    // Expand the model vertex position bits into float values
    // TODO: Use this instead, see [https://gitlab.com/veloren/veloren/-/merge_requests/3091]
    vec3 v_pos = vec3(
        float(v_pos_norm & 0x1u),
        float((v_pos_norm >> 1) & 0x1u),
        float((v_pos_norm >> 2) & 0x1u)
    );

    v_pos *= vec3(model_vox.xyz);

    const float EXTRA_NEG_Z = 32768.0;
    vec3 rel_pos = vec3(
        float(inst_pos & 0x00FFu),
        float((inst_pos >> 8) & 0x00FFu),
        float((inst_pos >> 16) & 0xFFFFu) - EXTRA_NEG_Z
    ) + vec3(0.5, 0.5, 0.0);

    // Position of the sprite block in the chunk
    // Used for highlighting the selected sprite, opening doors,
    // and experimental curve world effect
    // T(-focus_off) * M_model * T(rel_pos) * M_inst
    vec3 sprite_pos = (f_inst_mat * vec4(model_vox.xy / 2.0, 0, 1)).xyz + rel_pos;
    sprite_pos = (model_mat * vec4(sprite_pos, 1)).xyz + chunk_offs;

    #ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
    #else
        const float FADE_DIST = 12.0;
        float vanish = 1.0 - clamp((distance(focus_pos.xy, sprite_pos.xy) - (sprite_render_distance - FADE_DIST)) / FADE_DIST, 0, 1);
        if (vanish < 1.0) {
            // 'Vanish' away the sprite
            v_pos *= 0.0;
        }
    #endif

    m_pos = v_pos;

    uint axis = (v_pos_norm >> 3) & 0x3u;
    bool is_pos = ((v_pos_norm >> 5) & 0x1u) == 1;
    f_norm_idx = axis;

    #ifndef EXPERIMENTAL_BAREMINIMUM
        if ((inst_meta & (1 << 28)) != 0) {
            const float MIN_OPEN_DIST = 0.2;
            const float MAX_OPEN_DIST = 1.5;
            float min_entity_dist = nearest_entity(sprite_pos, 1.0).w;

            if (min_entity_dist < MAX_OPEN_DIST) {
                // Make sure doors on the same axis rotate the same way.
                float flip = -sign(dot(inst_mat[1].xy, vec2(1.0)));
                float theta = mix(PI/2.0, 0, pow(max(0.0, min_entity_dist - MIN_OPEN_DIST) / (MAX_OPEN_DIST - MIN_OPEN_DIST), 1.0));
                float costheta = cos(flip * theta);
                float sintheta = sin(flip * theta);
                mat3 rot_z = mat3(
                    vec3(costheta, -sintheta, 0),
                    vec3(sintheta, costheta, 0),
                    vec3(0, 0, 1)
                );

                // Applying the rotation before any other transforms
                // with a manual origin offset is the cleanest approach right now
                vec3 delta = vec3(1, 6.0, 0);
                mat4 rot_z_off = mat4(
                    vec4(rot_z[0], 0),
                    vec4(rot_z[1], 0),
                    vec4(rot_z[2], 0),
                    vec4(delta - rot_z * delta, 1)
                );
                // M_inst = M_inst * R_door
                f_inst_mat *= rot_z_off;
            }
        }
    #endif

    vec3 offset = vec3(0);

    #ifndef EXPERIMENTAL_BAREMINIMUM
        #ifdef EXPERIMENTAL_TERRAINPOP
            // Terrain 'pop-in' effect
            offset.z -= 250.0 * (1.0 - min(1.0001 - 0.02 / pow(time_since(load_time), 10.0), 1.0));
        #endif
    #endif

    #ifdef EXPERIMENTAL_CURVEDWORLD
        offset.z -= pow(distance(sprite_pos.xy, focus_pos.xy) * 0.05, 2);
    #endif

    #ifndef EXPERIMENTAL_BAREMINIMUM
        // Wind sway effect
        vec2 center = sprite_pos.xy - chunk_offs.xy;
        vec2 sway = (wind_vel * 0.35 + vec2(
            wind_wave(center.y * 0.1, 0.9, wind_vel.x, wind_vel.y),
            wind_wave(center.x * 0.1, 1.1, wind_vel.y, wind_vel.x)
        )) * model_wind_sway;

        if (model_wind_sway > 0.0) {
            vec4 min_entity = nearest_entity(sprite_pos, 0.0);

            const float PUSH_FACTOR = 5;

            float push_dist = max(1.0 - min_entity.w, 0.0);

            sway += normalize(sprite_pos.xy - min_entity.xy) * PUSH_FACTOR * push_dist;
        }

        sway *= SCALE_FACTOR * 11;
        mat4 sway_mat = mat4(1);
        sway_mat[2] += vec4(sway, 0, 0);
        // M_inst = M_sway * M_inst * R_door
        f_inst_mat = sway_mat * f_inst_mat;
    #endif


    // M_inst = T(rel_pos) * M_sway * M_inst * R_door
    f_inst_mat[3] += vec4(rel_pos, 0);
    // Convert to model space (chunk, airship)
    // M_inst = M_model * T(rel_pos) * M_sway * M_inst * R_door
    f_inst_mat = model_mat * f_inst_mat;
    // Possible height offset by terrain pop and crazy curve world
    // M_inst = T(-focus_off) * T(terrain_pop + curve_world) * M_model * T(rel_pos) * M_sway * M_inst * R_door
    f_inst_mat[3] += vec4(offset + chunk_offs, 0);

    f_pos = (f_inst_mat * vec4(v_pos, 1.0)).xyz;

    mat4 inv = inverse4x4(f_inst_mat);
    vec3 m_cam_pos = (inv * vec4(cam_pos.xyz, 1)).xyz;
    m_ray_dir = (inv * vec4(f_pos, 1)).xyz - m_cam_pos;
    m_ray_origin = m_pos;

    #ifdef WRITE_DEPTH
        // Back face cull is disabled for near pipeline, so we need some extra check here
        if ((m_ray_dir[axis] > 0) == is_pos) {
            // back face
            if (!within(m_cam_pos, vec3(0), model_vox.xyz)) {
                // discard if camera outside volume (seeing front face)
                gl_Position = vec4(0);
                return;
            }
            m_ray_origin = m_cam_pos;
        }
    #endif

    f_inst_mat0 = f_inst_mat[0];
    f_inst_mat1 = f_inst_mat[1];
    f_inst_mat2 = f_inst_mat[2];
    f_inst_mat3 = f_inst_mat[3];

    m_vox = ivec4(model_vox);

    // Select glowing
    f_select = (select_pos.w > 0 && select_pos.xyz == floor(sprite_pos)) ? 1.0 : 0.0;

    #ifdef EXPERIMENTAL_DISCARDTRANSPARENCY
        f_inst_idx = gl_InstanceIndex;
    #endif

    gl_Position =
        all_mat *
        vec4(f_pos, 1);

    #ifdef WRITE_DEPTH
        gl_Position.z = gl_Position.w;
    #endif
}
