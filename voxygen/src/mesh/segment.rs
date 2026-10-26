use crate::{
    mesh::{
        MeshGen,
        greedy::{self, GreedyConfig, GreedyMesh},
        terrain::FaceKind,
    },
    render::{Mesh, ParticleVertex, TerrainVertex, pipelines::FigureSpriteAtlasData},
    scene::math,
};
use common::{
    figure::{Cell, CellSurface},
    terrain::Block,
    vol::{BaseVol, FilledVox, ReadVol, SizedVol},
};
use core::convert::TryFrom;
use vek::*;

//    /// NOTE: bone_idx must be in [0, 15] (may be bumped to [0, 31] at some
//    /// point).
// TODO: this function name...
pub fn generate_mesh_base_vol_figure<'a: 'b, 'b, V>(
    vol: V,
    (greedy, opaque_mesh, offs, scale, bone_idx): (
        &'b mut GreedyMesh<'a, FigureSpriteAtlasData>,
        &'b mut Mesh<TerrainVertex>,
        Vec3<f32>,
        Vec3<f32>,
        u8,
    ),
) -> MeshGen<TerrainVertex, TerrainVertex, TerrainVertex, math::Aabb<f32>>
where
    V: BaseVol<Vox = Cell> + ReadVol + SizedVol + 'a,
{
    assert!(bone_idx <= 15, "Bone index for figures must be in [0, 15]");
    let max_size = greedy.max_size();
    // NOTE: Required because we steal two bits from the normal in the shadow uint
    // in order to store the bone index.  The two bits are instead taken out
    // of the atlas coordinates, which is why we "only" allow 1 << 15 per
    // coordinate instead of 1 << 16.
    assert!(max_size.reduce_max() < 1 << 15);

    let lower_bound = vol.lower_bound();
    let upper_bound = vol.upper_bound();
    assert!(
        lower_bound.x <= upper_bound.x
            && lower_bound.y <= upper_bound.y
            && lower_bound.z <= upper_bound.z
    );
    // NOTE: Figure sizes should be no more than 512 along each axis.
    let greedy_size = upper_bound - lower_bound + 1;
    assert!(greedy_size.x <= 512 && greedy_size.y <= 512 && greedy_size.z <= 512);
    // NOTE: Cast to usize is safe because of previous check, since all values fit
    // into u16 which is safe to cast to usize.
    let greedy_size = greedy_size.as_::<usize>();
    let greedy_size_cross = greedy_size;
    let draw_delta = lower_bound;

    let get_light = |vol: &mut V, pos: Vec3<i32>| {
        vol.get(pos).map_or(true, |vox| !vox.is_filled()) as i32 as f32
    };
    let get_glow = |_vol: &mut V, _pos: Vec3<i32>| 0.0;
    let get_opacity =
        |vol: &mut V, pos: Vec3<i32>| vol.get(pos).map_or(true, |vox| !vox.is_filled());
    let should_draw = |vol: &mut V, pos: Vec3<i32>, delta: Vec3<i32>, uv| {
        should_draw_greedy(pos, delta, uv, |vox| {
            vol.get(vox).copied().unwrap_or_else(|_| Cell::empty())
        })
    };
    let create_opaque = |atlas_pos, pos, norm| {
        TerrainVertex::new_figure(atlas_pos, (pos + offs) * scale, norm, bone_idx)
    };

    greedy.push(GreedyConfig {
        data: vol,
        draw_delta,
        greedy_size,
        greedy_size_cross,
        get_ao: |_: &mut V, _: Vec3<i32>| 1.0,
        get_light,
        get_glow,
        get_opacity,
        should_draw,
        push_quad: |atlas_origin, dim, origin, draw_dim, norm, meta: &()| {
            opaque_mesh.push_quad(greedy::create_quad(
                atlas_origin,
                dim,
                origin,
                draw_dim,
                norm,
                meta,
                |atlas_pos, pos, norm, &_meta| create_opaque(atlas_pos, pos, norm),
            ));
        },
        make_face_texel: |col_light: &mut [u8; 4], vol: &mut V, pos, light, _, _| {
            let cell = vol.get(pos).ok();
            let col = cell
                .and_then(|vox| vox.get_color())
                .unwrap_or_else(Rgb::zero);
            let surf = cell
                .and_then(|vox| vox.get_surf())
                .unwrap_or(CellSurface::Matte);
            *col_light = TerrainVertex::make_col_light_figure(light, col, surf);
        },
    });
    let bounds = math::Aabb {
        // NOTE: Casts are safe since lower_bound and upper_bound both fit in a i16.
        min: ((lower_bound.as_::<f32>() + offs) * scale),
        max: ((upper_bound.as_::<f32>() + offs) * scale),
    }
    .made_valid();

    (Mesh::new(), Mesh::new(), Mesh::new(), bounds)
}

//    /// NOTE: bone_idx must be in [0, 15] (may be bumped to [0, 31] at some
//    /// point).
// TODO: this function name...
pub fn generate_mesh_base_vol_terrain<'a: 'b, 'b, V>(
    vol: V,
    (greedy, opaque_mesh, offs, scale, bone_idx): (
        &'b mut GreedyMesh<'a, FigureSpriteAtlasData>,
        &'b mut Mesh<TerrainVertex>,
        Vec3<f32>,
        Vec3<f32>,
        u8,
    ),
) -> MeshGen<TerrainVertex, TerrainVertex, TerrainVertex, math::Aabb<f32>>
where
    V: BaseVol<Vox = Block> + ReadVol + SizedVol + 'a,
{
    assert!(bone_idx <= 15, "Bone index for figures must be in [0, 15]");
    let max_size = greedy.max_size();
    // NOTE: Required because we steal two bits from the normal in the shadow uint
    // in order to store the bone index.  The two bits are instead taken out
    // of the atlas coordinates, which is why we "only" allow 1 << 15 per
    // coordinate instead of 1 << 16.
    assert!(max_size.reduce_max() < 1 << 15);

    let lower_bound = vol.lower_bound();
    let upper_bound = vol.upper_bound();
    assert!(
        lower_bound.x <= upper_bound.x
            && lower_bound.y <= upper_bound.y
            && lower_bound.z <= upper_bound.z
    );
    // NOTE: Figure sizes should be no more than 512 along each axis.
    let greedy_size = upper_bound - lower_bound + 1;
    assert!(greedy_size.x <= 512 && greedy_size.y <= 512 && greedy_size.z <= 512);
    // NOTE: Cast to usize is safe because of previous check, since all values fit
    // into u16 which is safe to cast to usize.
    let greedy_size = greedy_size.as_::<usize>();
    let greedy_size_cross = greedy_size;
    let draw_delta = lower_bound;

    let get_light =
        |vol: &mut V, pos: Vec3<i32>| vol.get(pos).map_or(true, |vox| vox.is_fluid()) as i32 as f32;
    let get_ao =
        |vol: &mut V, pos: Vec3<i32>| vol.get(pos).is_ok_and(|vox| vox.is_opaque()) as i32 as f32;
    let get_glow = |vol: &mut V, pos: Vec3<i32>| {
        vol.get(pos)
            .ok()
            .and_then(|vox| vox.get_glow())
            .unwrap_or(0) as f32
            / 255.0
    };
    let get_opacity = |vol: &mut V, pos: Vec3<i32>| vol.get(pos).map_or(true, |vox| vox.is_fluid());
    let should_draw = |vol: &mut V, pos: Vec3<i32>, delta: Vec3<i32>, _uv| {
        super::terrain::should_draw_greedy(pos, delta, |vox| {
            vol.get(vox).copied().unwrap_or_else(|_| Block::empty())
        })
    };

    let create_opaque = |atlas_pos, pos, norm| {
        TerrainVertex::new_figure(atlas_pos, (pos + offs) * scale, norm, bone_idx)
    };

    greedy.push(GreedyConfig {
        data: vol,
        draw_delta,
        greedy_size,
        greedy_size_cross,
        get_ao,
        get_light,
        get_glow,
        get_opacity,
        should_draw,
        push_quad: |atlas_origin, dim, origin, draw_dim, norm, meta: &FaceKind| match meta {
            FaceKind::Opaque(meta) => {
                opaque_mesh.push_quad(greedy::create_quad(
                    atlas_origin,
                    dim,
                    origin,
                    draw_dim,
                    norm,
                    meta,
                    |atlas_pos, pos, norm, &_meta| create_opaque(atlas_pos, pos, norm),
                ));
            },
            FaceKind::Fluid => {},
        },
        make_face_texel: |col_light: &mut [u8; 4], vol: &mut V, pos, light, _, _| {
            let block = vol.get(pos).ok();
            let col = block
                .and_then(|vox| vox.get_color())
                .unwrap_or_else(Rgb::zero);
            let surf = if block.is_some_and(|c| c.get_glow().is_some()) {
                CellSurface::Glowy
            } else {
                CellSurface::Matte
            };
            *col_light = TerrainVertex::make_col_light_figure(light, col, surf);
        },
    });
    let bounds = math::Aabb {
        // NOTE: Casts are safe since lower_bound and upper_bound both fit in a i16.
        min: ((lower_bound.as_::<f32>() + offs) * scale),
        max: ((upper_bound.as_::<f32>() + offs) * scale),
    }
    .made_valid();

    (Mesh::new(), Mesh::new(), Mesh::new(), bounds)
}

pub fn generate_atlas_base_vol_sprite<'a: 'b, 'b, V>(
    vol: V,
) -> (
    Vec<u8>,
    impl Iterator<Item = u8>,
    impl Iterator<Item = [u8; 4]>,
    Vec3<i32>,
)
where
    V: BaseVol<Vox = Cell> + ReadVol + SizedVol + 'a,
{
    let lower_bound = vol.lower_bound();
    let upper_bound = vol.upper_bound();
    assert!(
        lower_bound.x <= upper_bound.x
            && lower_bound.y <= upper_bound.y
            && lower_bound.z <= upper_bound.z
    );
    // Lower bound coordinates must fit in an i16 (which means upper bound
    // coordinates fit as integers in a f23).
    assert!(
        i16::try_from(lower_bound.x).is_ok()
            && i16::try_from(lower_bound.y).is_ok()
            && i16::try_from(lower_bound.z).is_ok(),
        "Sprite offsets should fit in i16",
    );
    let size = upper_bound - lower_bound + 1;
    // TODO: Should this be 16, 16, 64?
    assert!(
        size.x <= 32 && size.y <= 32 && size.z <= 64,
        "Sprite size out of bounds: {:?} ≤ (31, 31, 63)",
        size - 1
    );

    // For every cell in the model, if it isn't in the palette, push the cell into
    // the palette and reference the palette index in the flat grid.
    //
    // Then, for every grid point, we look up the AO value based on the opacity of
    // its 8 neighboring voxels.
    //
    // Each voxel cell in the flat grid has 8 vertices, so we pack the 8
    // corresponding AO value into one byte, which can then be fetched with one
    // texture read on the GPU.
    let (flat, flat_ao, flat_palette) = {
        const VOXEL_NONE: u8 = u8::MAX;

        let mut flat = vec![VOXEL_NONE; size.product() as usize];
        let mut flat_palette = Vec::with_capacity(256);

        // TODO: [itertools::iproduct!] is much better than this.
        // Rewrite all coord iterating code with it at some point,
        // or make more utility functions like iter_zyx using it.
        /// Z-first
        fn iter_xyz(min: Vec3<i32>, max: Vec3<i32>) -> impl Iterator<Item = Vec3<i32>> {
            (min.x..max.x).flat_map(move |x| {
                (min.y..max.y).flat_map(move |y| (min.z..max.z).map(move |z| Vec3::new(x, y, z)))
            })
        }

        for (i, coord) in iter_xyz(0.into(), size).enumerate() {
            let wpos = lower_bound + coord;
            if let Ok(cell) = vol.get(wpos)
                && cell.is_filled()
            {
                flat[i] = flat_palette
                    .iter()
                    .position(|c| c == cell)
                    .unwrap_or_else(|| {
                        let i = flat_palette.len();
                        flat_palette.push(*cell);
                        i
                    }) as u8;
            }
        }

        let get_index = |Vec3 { x, y, z }, size: Vec3<_>| {
            let (_w, h, d) = size.into_tuple();
            (x * h * d + y * d + z) as usize
        };

        /// The LUT takes as input the occupancy of 8 neighbouring voxels
        /// around a voxel grid point. These occupancy values are [`bool`]s,
        /// and get translated into the 8 bits of the index.
        /// The output value is a [`bool`] indicating whether the grid point
        /// should be considered occluded (false) or unoccluded (true).
        ///
        /// The grid point is considered as unoccluded when there is at lease
        /// one clear side, that is, 4 empty voxels (think of 8 cubes stacked as
        /// a 2x2x2 block).
        static LUT: [bool; 1 << u8::BITS] = {
            let sides = [0b00001111, 0b00110011, 0b01010101];
            let sides = [
                sides[0], sides[1], sides[2], !sides[0], !sides[1], !sides[2],
            ];

            let mut lut = [false; 1 << u8::BITS];
            let mut i = 0;
            while i < lut.len() {
                let mut j = 0;
                while j < sides.len() {
                    if (i as u8 & sides[j]) == 0 {
                        lut[i] = true;
                        break;
                    }
                    j += 1;
                }
                i += 1;
            }
            lut
        };

        let flat_ao = {
            // Turns xyz (z-first) into zyx (x-first)
            let iter_offsets = || iter_xyz(0.into(), 2.into()).map(Vec3::zyx);

            let ao_size = size + 1;
            let mut flat_ao_verts = vec![false; ao_size.product() as usize];

            let flat_aabb = Aabb {
                min: 0.into(),
                max: size - 1,
            };
            for (i, coord) in iter_xyz(0.into(), ao_size).enumerate() {
                // Bits of the 8 neighbors, represents opacity, shifted to form a bitmap
                let bitmap = iter_offsets()
                    .map(|offset| {
                        let coord = coord + offset - 1;
                        flat_aabb.contains_point(coord)
                            && flat[get_index(coord, size)] != VOXEL_NONE
                    })
                    .fold(0, |bits, b| bits << 1 | b as u8)
                     // Though a vertex AO value only cares whether there was
                     // an empty side or not, but I still kept this for consistency
                    .reverse_bits();
                flat_ao_verts[i] = LUT[bitmap as usize];
            }

            // Yes, I love iterators. But still, it's wasteful to allocate so many
            // vecs, maybe we'll rewrite this later
            let flat_ao = iter_xyz(0.into(), size).map(move |coord| {
                // We pack the 8 opacity values of the 8 cell verts into one byte
                let bitmap = iter_offsets()
                    .map(|offset| flat_ao_verts[get_index(coord + offset, ao_size)])
                    .fold(0, |bits, b| bits << 1 | b as u8)
                    .reverse_bits();
                bitmap
            });
            flat_ao
        };

        let make_cell_col = |cell: Cell| {
            let surf = cell.get_surf().unwrap_or(CellSurface::Matte);
            TerrainVertex::make_col(cell.get_color().unwrap_or_else(Rgb::zero), surf)
        };

        let flat_palette = flat_palette.into_iter().map(make_cell_col);

        (flat, flat_ao, flat_palette)
    };

    (flat, flat_ao, flat_palette, size)
}

pub fn generate_mesh_base_vol_particle<'a: 'b, 'b, V>(
    vol: V,
    greedy: &'b mut GreedyMesh<'a, FigureSpriteAtlasData>,
) -> MeshGen<ParticleVertex, ParticleVertex, TerrainVertex, ()>
where
    V: BaseVol<Vox = Cell> + ReadVol + SizedVol + 'a,
{
    let max_size = greedy.max_size();
    // NOTE: Required because we steal two bits from the normal in the shadow uint
    // in order to store the bone index.  The two bits are instead taken out
    // of the atlas coordinates, which is why we "only" allow 1 << 15 per
    // coordinate instead of 1 << 16.
    assert!(u32::from(max_size.reduce_max()) < 1 << 16);

    let lower_bound = vol.lower_bound();
    let upper_bound = vol.upper_bound();
    assert!(
        lower_bound.x <= upper_bound.x
            && lower_bound.y <= upper_bound.y
            && lower_bound.z <= upper_bound.z
    );
    let greedy_size = upper_bound - lower_bound + 1;
    assert!(
        greedy_size.x <= 16 && greedy_size.y <= 16 && greedy_size.z <= 64,
        "Particle size out of bounds: {:?} ≤ (15, 15, 63)",
        greedy_size - 1
    );
    // NOTE: Cast to usize is safe because of previous check, since all values fit
    // into u16 which is safe to cast to usize.
    let greedy_size = greedy_size.as_::<usize>();

    let greedy_size_cross = greedy_size;
    let draw_delta = lower_bound;

    let get_light = |vol: &mut V, pos: Vec3<i32>| {
        vol.get(pos).map_or(true, |vox| !vox.is_filled()) as i32 as f32
    };
    let get_glow = |_vol: &mut V, _pos: Vec3<i32>| 0.0;
    let get_color = |vol: &mut V, pos: Vec3<i32>| {
        vol.get(pos)
            .ok()
            .and_then(|vox| vox.get_color())
            .unwrap_or_else(Rgb::zero)
    };
    let get_opacity =
        |vol: &mut V, pos: Vec3<i32>| vol.get(pos).map_or(true, |vox| !vox.is_filled());
    let should_draw = |vol: &mut V, pos: Vec3<i32>, delta: Vec3<i32>, uv| {
        should_draw_greedy(pos, delta, uv, |vox| {
            vol.get(vox).copied().unwrap_or_else(|_| Cell::empty())
        })
    };
    let create_opaque = |_atlas_pos, pos: Vec3<f32>, norm| ParticleVertex::new(pos, norm);

    let mut opaque_mesh = Mesh::new();
    greedy.push(GreedyConfig {
        data: vol,
        draw_delta,
        greedy_size,
        greedy_size_cross,
        get_ao: |_: &mut V, _: Vec3<i32>| 1.0,
        get_light,
        get_glow,
        get_opacity,
        should_draw,
        push_quad: |atlas_origin, dim, origin, draw_dim, norm, meta: &()| {
            opaque_mesh.push_quad(greedy::create_quad(
                atlas_origin,
                dim,
                origin,
                draw_dim,
                norm,
                meta,
                |atlas_pos, pos, norm, &_meta| create_opaque(atlas_pos, pos, norm),
            ));
        },
        make_face_texel: move |col_light: &mut [u8; 4], vol: &mut V, pos, light, _glow, _ao| {
            *col_light = TerrainVertex::make_col_light_figure(
                light,
                get_color(vol, pos),
                CellSurface::Matte,
            );
        },
    });

    (opaque_mesh, Mesh::new(), Mesh::new(), ())
}

fn should_draw_greedy(
    pos: Vec3<i32>,
    delta: Vec3<i32>,
    _uv: Vec2<Vec3<i32>>,
    flat_get: impl Fn(Vec3<i32>) -> Cell,
) -> Option<(bool, /* u8 */ ())> {
    let from = flat_get(pos - delta);
    let to = flat_get(pos);
    let from_opaque = from.is_filled();
    if from_opaque == to.is_filled() {
        None
    } else {
        // If going from transparent to opaque, backward facing; otherwise, forward
        // facing.
        Some((from_opaque, ()))
    }
}

#[allow(dead_code, reason = "I don't know, maybe we could delete it")]
fn should_draw_greedy_ao(
    vertical_stripes: bool,
    pos: Vec3<i32>,
    delta: Vec3<i32>,
    _uv: Vec2<Vec3<i32>>,
    flat_get: impl Fn(Vec3<i32>) -> Cell,
) -> Option<(bool, bool)> {
    let from = flat_get(pos - delta);
    let to = flat_get(pos);
    let from_opaque = from.is_filled();
    if from_opaque == to.is_filled() {
        None
    } else {
        let faces_forward = from_opaque;
        let ao = !vertical_stripes || (pos.z & 1) != 0;
        // If going from transparent to opaque, backward facing; otherwise, forward
        // facing.
        Some((faces_forward, ao))
    }
}
