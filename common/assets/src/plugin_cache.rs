use hashbrown::HashSet;
use std::{cell::Cell, path::PathBuf, sync::RwLock};

use super::{ASSETS_PATH, Concatenate, fs::FileSystem};
use assets_manager::{
    Asset, AssetCache, BoxedError, Storable,
    asset::DirLoadable,
    hot_reloading::EventSender,
    source::{DirEntry, FileContent, Source, Tar},
};

thread_local! {
    /// Ids are only looked up in the filesystem (when loading the filesystem part of a combined asset).
    ///
    /// This flag avoids a second filesystem only cache (which complicates future hot-reloading),
    /// but prevents adding the first plugin's content twice
    /// Given two plugins A and B and the content file [a] and [b], which is not present in the game's assets directory:
    ///
    /// CombinedSource::read returns the first of read_multiple which collects the content from the filesystem and every plugin;
    /// CombinedCache::combine then combines these results:
    /// 1. filesystem load, falls back to A -> [a] (prevented by this flag)
    /// 2. concatenate A -> [a, a]
    /// 3. concatenate B -> [a, a, b]
    /// The correct result would be [a, b]
    /// This problem is only visible on Vec not on maps
    static FILESYSTEM_ONLY: Cell<bool> = const { Cell::new(false) };
}

/// Subset of `std::mem::DropGuard`.
// TODO: replace with `std::mem::DropGuard` once the toolchain becomes 1.100+
struct DropGuard<T: Copy, F: FnMut(T)>(T, F);

impl<T: Copy, F: FnMut(T)> DropGuard<T, F> {
    #[must_use]
    fn new(inner: T, f: F) -> Self { Self(inner, f) }
}

impl<T: Copy, F: FnMut(T)> Drop for DropGuard<T, F> {
    fn drop(&mut self) { (self.1)(self.0) }
}

/// execute a function with the FILESYSTEM_ONLY flag active
fn filesystem_only<T>(f: impl FnOnce() -> T) -> T {
    let _reset = DropGuard::new(FILESYSTEM_ONLY.replace(true), |previous| {
        FILESYSTEM_ONLY.set(previous)
    });
    f()
}

struct PluginEntry {
    path: PathBuf,
    cache: AssetCache,
}

/// The location of this asset
enum AssetSource {
    FileSystem,
    Plugin { index: usize },
}

struct SourceAndContents<'a>(AssetSource, FileContent<'a>);

/// This source combines assets loaded from the filesystem and from plugins.
/// It is typically used via the CombinedCache type.
///
/// A load will search through all sources and warn about unhandled duplicates.
pub struct CombinedSource {
    fs: FileSystem,
    plugin_list: RwLock<Vec<PluginEntry>>,
}

impl CombinedSource {
    pub fn new() -> std::io::Result<Self> {
        Ok(Self {
            fs: FileSystem::new()?,
            plugin_list: RwLock::new(Vec::new()),
        })
    }
}

impl CombinedSource {
    /// Look for an asset in all known sources
    fn read_multiple(&self, id: &str, ext: &str) -> Vec<SourceAndContents<'_>> {
        let mut result = Vec::new();
        if let Ok(file_entry) = self.fs.read(id, ext) {
            result.push(SourceAndContents(AssetSource::FileSystem, file_entry));
        }
        for (n, p) in self.plugin_list.read().unwrap().iter().enumerate() {
            if let Ok(entry) = p.cache.source().read(id, ext) {
                // the data is behind an RwLockReadGuard, so own it for returning
                result.push(SourceAndContents(
                    AssetSource::Plugin { index: n },
                    match entry {
                        FileContent::Slice(s) => FileContent::Buffer(Vec::from(s)),
                        FileContent::Buffer(b) => FileContent::Buffer(b),
                        FileContent::Owned(s) => {
                            FileContent::Buffer(Vec::from(s.as_ref().as_ref()))
                        },
                    },
                ));
            }
        }
        result
    }

    /// Return the path of a source
    fn plugin_path(&self, index: &AssetSource) -> Option<PathBuf> {
        match index {
            AssetSource::FileSystem => Some(ASSETS_PATH.clone()),
            AssetSource::Plugin { index } => self
                .plugin_list
                .read()
                .unwrap()
                .get(*index)
                // We don't want to keep the lock, so we clone
                .map(|plugin| plugin.path.clone()),
        }
    }
}

impl Source for CombinedSource {
    fn read(&self, id: &str, ext: &str) -> std::io::Result<FileContent<'_>> {
        if FILESYSTEM_ONLY.get() {
            return self.fs.read(id, ext);
        }
        // We could shortcut on fs if we dont check for conflicts
        let mut entries = self.read_multiple(id, ext);
        if entries.is_empty() {
            Err(std::io::ErrorKind::NotFound.into())
        } else {
            if entries.len() > 1 {
                let patha = self.plugin_path(&entries[0].0);
                let pathb = self.plugin_path(&entries[1].0);
                tracing::error!("Duplicate asset {id} in {patha:?} and {pathb:?}");
            }
            // unconditionally return the first asset found
            Ok(entries.swap_remove(0).1)
        }
    }

    fn read_dir(&self, id: &str, f: &mut dyn FnMut(DirEntry)) -> std::io::Result<()> {
        if FILESYSTEM_ONLY.get() {
            return self.fs.read_dir(id, f);
        }
        let mut seen = HashSet::new();
        let mut list = |entry: DirEntry| {
            let key = match entry {
                DirEntry::File(id, ext) => (id.to_owned(), Some(ext.to_owned())),
                DirEntry::Directory(id) => (id.to_owned(), None),
            };
            // only report an entry once
            if seen.insert(key) {
                f(entry);
            }
        };
        let mut result = self.fs.read_dir(id, &mut list);
        for plugin in self.plugin_list.read().unwrap().iter() {
            if plugin.cache.source().read_dir(id, &mut list).is_ok() {
                // replace previous error with success
                result = Ok(());
            }
        }
        result
    }

    fn exists(&self, entry: DirEntry) -> bool {
        self.fs.exists(entry)
            || self
                .plugin_list
                .read()
                .unwrap()
                .iter()
                .any(|plugin| plugin.cache.source().exists(entry))
    }

    // TODO: Enable hot reloading for plugins
    fn configure_hot_reloading(&self, events: EventSender) -> Result<(), BoxedError> {
        self.fs.configure_hot_reloading(events)
    }
}

/// A cache combining filesystem and plugin assets
pub struct CombinedCache(AssetCache);

impl CombinedCache {
    pub fn new() -> std::io::Result<Self> {
        CombinedSource::new().map(|combined_source| Self(AssetCache::with_source(combined_source)))
    }

    pub fn as_cache(&self) -> &AssetCache { &self.0 }

    /// Combine objects from filesystem and plugins
    pub fn combine<T: Concatenate>(
        &self,
        // this cache registers with hot reloading
        cache: &AssetCache,
        mut load_from: impl FnMut(&AssetCache) -> Result<T, assets_manager::Error>,
    ) -> Result<T, assets_manager::Error> {
        let mut result = filesystem_only(|| load_from(cache));
        // Report a severe error from the filesystem asset even if later overwritten by
        // an Ok value from a plugin
        if let Err(ref fs_error) = result {
            match fs_error
                .reason()
                .downcast_ref::<std::io::Error>()
                .map(|io_error| io_error.kind())
            {
                Some(std::io::ErrorKind::NotFound) => (),
                _ => tracing::error!("Filesystem asset load {fs_error:?}"),
            }
        }
        for plugin in self
            .0
            .downcast_raw_source::<CombinedSource>()
            .unwrap()
            .plugin_list
            .read()
            .unwrap()
            .iter()
        {
            match load_from(&plugin.cache) {
                Ok(b) => {
                    result = if let Ok(a) = result {
                        Ok(a.concatenate(b))
                    } else {
                        Ok(b)
                    };
                },
                // Report any error other than NotFound
                Err(plugin_error) => {
                    match plugin_error
                        .reason()
                        .downcast_ref::<std::io::Error>()
                        .map(|io_error| io_error.kind())
                    {
                        Some(std::io::ErrorKind::NotFound) => (),
                        _ => tracing::error!(
                            "Loading from {:?} failed {plugin_error:?}",
                            plugin.path
                        ),
                    }
                },
            }
        }
        result
    }

    /// Add a tar archive (a plugin) to the system.
    /// All files in that tar file become potential assets.
    pub fn register_tar(&self, path: PathBuf) -> std::io::Result<()> {
        let tar_source = Tar::open(&path)?;
        let cache = AssetCache::with_source(tar_source);
        self.0
            .downcast_raw_source::<CombinedSource>()
            .unwrap()
            .plugin_list
            .write()
            .unwrap()
            .push(PluginEntry { path, cache });
        Ok(())
    }

    pub fn no_record<T>(&self, f: impl FnOnce() -> T) -> T { self.0.no_record(f) }

    // Just forward these methods to the cache
    #[inline]
    pub fn load_rec_dir<A: DirLoadable + Asset>(
        &self,
        id: &str,
    ) -> Result<&assets_manager::Handle<assets_manager::RecursiveDirectory<A>>, assets_manager::Error>
    {
        self.0.load_rec_dir(id)
    }

    #[inline]
    pub fn load<A: Asset>(
        &self,
        id: &str,
    ) -> Result<&assets_manager::Handle<A>, assets_manager::Error> {
        self.0.load(id)
    }

    #[inline]
    pub fn get_or_insert<A: Storable>(&self, id: &str, a: A) -> &assets_manager::Handle<A> {
        self.0.get_or_insert(id, a)
    }

    #[inline]
    pub fn load_owned<A: Asset>(&self, id: &str) -> Result<A, assets_manager::Error> {
        self.0.load_owned(id)
    }
}
