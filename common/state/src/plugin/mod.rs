pub mod errors;
pub mod memory_manager;
pub mod module;

use bincode::error::DecodeError;
use common::{assets::ASSETS_PATH, event::PluginHash, uid::Uid};
use serde::{Deserialize, Serialize};
use std::{
    collections::{HashMap, HashSet},
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
};
use tracing::{error, info};

use self::{
    errors::{PluginError, PluginModuleError},
    memory_manager::EcsWorld,
    module::PluginModule,
};

use sha2::Digest;
use specs::WorldExt;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PluginData {
    name: String,
    modules: Vec<PathBuf>,
    dependencies: HashSet<String>,
}

fn compute_hash(data: &[u8]) -> PluginHash {
    let shasum = sha2::Sha256::digest(data);
    let mut shasum_iter = shasum.iter();
    // a newer generic-array supports into_array ...
    let shasum: PluginHash = std::array::from_fn(|_| *shasum_iter.next().unwrap());
    shasum
}

fn cache_file_name(
    mut base_dir: PathBuf,
    hash: &PluginHash,
    create_dir: bool,
) -> Result<PathBuf, std::io::Error> {
    base_dir.push("server-plugins");
    if create_dir {
        std::fs::create_dir_all(base_dir.as_path())?;
    }
    let name = hex::encode(hash);
    base_dir.push(name);
    base_dir.set_extension("plugin.tar");
    Ok(base_dir)
}

// write received plugin to disk cache
pub fn store_server_plugin(base_dir: &Path, data: Vec<u8>) -> Result<PathBuf, std::io::Error> {
    let shasum = compute_hash(data.as_slice());
    let result = cache_file_name(base_dir.to_path_buf(), &shasum, true)?;
    let mut file = std::fs::File::create(result.as_path())?;
    file.write_all(data.as_slice())?;
    Ok(result)
}

pub fn find_cached(base_dir: &Path, hash: &PluginHash) -> Result<PathBuf, std::io::Error> {
    let local_path = cache_file_name(base_dir.to_path_buf(), hash, false)?;
    if local_path.as_path().exists() {
        Ok(local_path)
    } else {
        Err(std::io::Error::from(std::io::ErrorKind::NotFound))
    }
}

pub struct Plugin {
    data: PluginData,
    modules: Vec<PluginModule>,
    hash: PluginHash,
    path: PathBuf,
    data_buf: Vec<u8>,
}

impl Plugin {
    pub fn from_path(path_buf: PathBuf) -> Result<Self, PluginError> {
        let mut reader = fs::File::open(path_buf.as_path()).map_err(PluginError::Io)?;
        let mut buf = Vec::new();
        reader.read_to_end(&mut buf).map_err(PluginError::Io)?;
        let shasum = compute_hash(buf.as_slice());

        let mut files = tar::Archive::new(&*buf)
            .entries()
            .map_err(PluginError::Io)?
            .map(|e| {
                e.and_then(|e| {
                    Ok((e.path()?.into_owned(), {
                        let offset = e.raw_file_position() as usize;
                        buf[offset..offset + e.size() as usize].to_vec()
                    }))
                })
            })
            .collect::<Result<HashMap<_, _>, _>>()
            .map_err(PluginError::Io)?;

        let data = toml::de::from_str::<PluginData>(
            std::str::from_utf8(
                files
                    .get(Path::new("plugin.toml"))
                    .ok_or(PluginError::NoConfig)?,
            )
            .map_err(|inner| PluginError::Encoding(Box::new(DecodeError::Utf8 { inner })))?,
        )
        .map_err(PluginError::Toml)?;

        let modules = data
            .modules
            .iter()
            .map(|path| {
                let wasm_data = files.remove(path).ok_or(PluginError::NoSuchModule)?;
                PluginModule::new(data.name.to_owned(), &wasm_data).map_err(|e| {
                    PluginError::PluginModuleError(data.name.to_owned(), "<init>".to_owned(), e)
                })
            })
            .collect::<Result<_, _>>()?;

        let data_buf = fs::read(&path_buf).map_err(PluginError::Io)?;

        Ok(Plugin {
            data,
            modules,
            hash: shasum,
            path: path_buf,
            data_buf,
        })
    }

    pub fn load_event(
        &mut self,
        ecs: &EcsWorld,
        mode: common::resources::GameMode,
    ) -> Result<(), PluginModuleError> {
        self.modules
            .iter_mut()
            .try_for_each(|module| module.load_event(ecs, mode))
    }

    pub fn command_event(
        &mut self,
        ecs: &EcsWorld,
        name: &str,
        args: &[String],
        player: common::uid::Uid,
    ) -> Result<Vec<String>, CommandResults> {
        let mut result = Err(CommandResults::UnknownCommand);
        self.modules.iter_mut().for_each(|module| {
            match module.command_event(ecs, name, args, player) {
                Ok(res) => result = Ok(res),
                Err(CommandResults::UnknownCommand) => (),
                Err(err) => {
                    if result.is_err() {
                        result = Err(err)
                    }
                },
            }
        });
        result
    }

    /// get the path to the plugin file
    pub fn path(&self) -> &Path { self.path.as_path() }

    /// Get the data of this plugin
    pub fn data_buf(&self) -> &[u8] { &self.data_buf }

    pub fn take_pending_messages(&mut self) -> Vec<(common::uid::Uid, String)> {
        self.modules
            .iter_mut()
            .flat_map(|module| module.take_pending_messages())
            .collect()
    }

    /// Skeleton of a body for this species
    pub fn skeleton(
        &mut self,
        species: &str,
        dep: &module::Dependency,
        time: f32,
    ) -> Option<module::Skeleton> {
        self.modules
            .iter_mut()
            .find_map(|module| module.skeleton(species, dep, time))
    }
}

#[derive(Default)]
pub struct PluginMgr {
    plugins: Vec<Plugin>,
}

impl PluginMgr {
    pub fn from_asset_or_default() -> Self {
        let mut path = (*ASSETS_PATH).clone();
        path.push("plugins");
        info!("Searching {:?} for plugins...", path);

        match Self::from_dir(&path) {
            Ok(plugin_mgr) => {
                info!("{} plugin(s) loaded", plugin_mgr.plugins.len());
                plugin_mgr
            },
            Err(e) => {
                if let PluginError::FromDirDoesNotExist = e {
                    info!("{:?} does not exist, no plugins loaded", path);
                } else {
                    error!(?e, "Failed to read plugins from assets");
                };
                PluginMgr::default()
            },
        }
    }

    fn from_dir(path: &Path) -> Result<Self, PluginError> {
        let mut files = fs::read_dir(path)
            .map_err(|e| {
                if e.kind() == std::io::ErrorKind::NotFound {
                    PluginError::FromDirDoesNotExist
                } else {
                    PluginError::Io(e)
                }
            })?
            .filter_map(|e| e.ok())
            .collect::<Vec<_>>();
        // sort alphabetically to make order deterministic
        files.sort_by_key(|entry| entry.file_name());
        let plugins = files
            .into_iter()
            .map(|entry| {
                if entry.file_type().map(|ft| ft.is_file()).unwrap_or(false)
                    && entry
                        .path()
                        .file_name()
                        .and_then(|n| n.to_str())
                        .map(|s| s.ends_with(".plugin.tar"))
                        .unwrap_or(false)
                {
                    info!("Loading plugin at {:?}", entry.path());
                    Plugin::from_path(entry.path()).map(|plugin| {
                        if let Err(e) = common::assets::register_tar(entry.path()) {
                            error!("Plugin {:?} tar error {e:?}", entry.path());
                        }
                        Some(plugin)
                    })
                } else {
                    Ok(None)
                }
            })
            .filter_map(Result::transpose)
            .filter_map(|p| {
                p.inspect_err(|e| error!(?e, "Failed to load plugin, skipping it"))
                    .ok()
            })
            .collect::<Vec<_>>();

        for plugin in &plugins {
            info!(
                "Loaded plugin '{}' with {} module(s)",
                plugin.data.name,
                plugin.modules.len()
            );
        }

        Ok(Self { plugins })
    }

    /// Add a plugin received from the server
    pub fn load_server_plugin(
        &mut self,
        path: PathBuf,
        ecs: &specs::World,
    ) -> Result<PluginHash, PluginError> {
        Plugin::from_path(path.clone()).map(|mut plugin| {
            if let Err(e) = common::assets::register_tar(path.clone()) {
                error!("Plugin {:?} tar error {e:?}", path.as_path());
            }
            // Plugins from the asset directory already handled load_event in State::new
            // create a mutable temporary EcsWorld copy
            let ecs_world = EcsWorld {
                entities: &ecs.entities(),
                health: ecs.read_component().into(),
                uid: ecs.read_component().into(),
                id_maps: &ecs.read_resource::<common::uid::IdMaps>().into(),
                player: ecs.read_component().into(),
            };
            let mode = *ecs.read_resource::<common::resources::GameMode>();
            if let Err(e) = plugin.load_event(&ecs_world, mode) {
                error!(?e, "Failed to run server plugin init");
            }
            let hash = plugin.hash;
            self.plugins.push(plugin);
            hash
        })
    }

    pub fn cache_server_plugin(
        &mut self,
        base_dir: &Path,
        data: Vec<u8>,
        ecs: &specs::World,
    ) -> Result<PluginHash, PluginError> {
        let path = store_server_plugin(base_dir, data).map_err(PluginError::Io)?;
        self.load_server_plugin(path, ecs)
    }

    /// list all registered plugins
    pub fn plugin_list(&self) -> Vec<PluginHash> {
        self.plugins.iter().map(|plugin| plugin.hash).collect()
    }

    /// retrieve a specific plugin
    pub fn find(&self, hash: &PluginHash) -> Option<&Plugin> {
        self.plugins.iter().find(|plugin| &plugin.hash == hash)
    }

    pub fn load_event(
        &mut self,
        ecs: &EcsWorld,
        mode: common::resources::GameMode,
    ) -> Result<(), PluginModuleError> {
        self.plugins
            .iter_mut()
            .try_for_each(|plugin| plugin.load_event(ecs, mode))
    }

    pub fn command_event(
        &mut self,
        ecs: &EcsWorld,
        name: &str,
        args: &[String],
        player: Uid,
    ) -> Result<Vec<String>, CommandResults> {
        // return last value or last error
        let mut result = Err(CommandResults::UnknownCommand);
        self.plugins.iter_mut().for_each(|plugin| {
            match plugin.command_event(ecs, name, args, player) {
                Ok(val) => result = Ok(val),
                Err(CommandResults::UnknownCommand) => (),
                Err(err) => {
                    if result.is_err() {
                        result = Err(err);
                    }
                },
            }
        });
        result
    }

    pub fn take_pending_messages(&mut self) -> Vec<(Uid, String)> {
        self.plugins
            .iter_mut()
            .flat_map(|module| module.take_pending_messages())
            .collect()
    }

    pub fn skeleton(
        &mut self,
        species: &str,
        dep: &module::Dependency,
        time: f32,
    ) -> Option<module::Skeleton> {
        self.plugins
            .iter_mut()
            .find_map(|plugin| plugin.skeleton(species, dep, time))
    }
}

/// Error returned by plugin based server commands
pub enum CommandResults {
    UnknownCommand,
    HostError(wasmtime::Error),
    PluginError(String),
}
