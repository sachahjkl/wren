use crate::ERR_CANCELLED;
use resvg::usvg::fontdb::Database;
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::Duration;

// Check shutdown within 20 ms while another caller owns discovery, with at most 50 timer wakes per second.
const CANCEL_WAIT: Duration = Duration::from_millis(20);

pub(super) struct FontCache {
    ready: OnceLock<Arc<Database>>,
    loading: Mutex<bool>,
    changed: Condvar,
}

impl FontCache {
    pub(super) const fn new() -> Self {
        Self {
            ready: OnceLock::new(),
            loading: Mutex::new(false),
            changed: Condvar::new(),
        }
    }

    pub(super) fn get(
        &self,
        cancelled: &dyn Fn(bool) -> bool,
        load: impl FnOnce() -> Result<Database, i32>,
    ) -> Result<Arc<Database>, i32> {
        if cancelled(false) {
            return Err(ERR_CANCELLED);
        }
        if let Some(db) = self.ready.get() {
            return Ok(db.clone());
        }
        let mut loading = self.loading.lock().unwrap();
        loop {
            if cancelled(false) {
                return Err(ERR_CANCELLED);
            }
            if let Some(db) = self.ready.get() {
                return Ok(db.clone());
            }
            if !*loading {
                *loading = true;
                break;
            }
            (loading, _) = self.changed.wait_timeout(loading, CANCEL_WAIT).unwrap();
        }
        drop(loading);
        let _attempt = FontLoad(self);
        let db = Arc::new(load()?);
        Ok(self.ready.get_or_init(|| db).clone())
    }
}

struct FontLoad<'a>(&'a FontCache);

impl Drop for FontLoad<'_> {
    fn drop(&mut self) {
        *self.0.loading.lock().unwrap() = false;
        self.0.changed.notify_all();
    }
}

// The same roots, in the same order, as fontdb 0.24's Windows loader.
#[cfg(target_os = "windows")]
pub(super) fn load_system_fonts(db: &mut Database, stopped: impl Fn() -> bool) -> Result<(), i32> {
    use std::io::Write;

    static TRACED: OnceLock<()> = OnceLock::new();
    let system = std::env::var_os("SYSTEMROOT").map_or_else(
        || PathBuf::from(r"C:\Windows\Fonts\"),
        |root| PathBuf::from(root).join("Fonts"),
    );
    let mut roots = vec![system];
    if let Ok(home) = std::env::var("USERPROFILE") {
        let home = Path::new(&home);
        roots.push(home.join(r"AppData\Local\Microsoft\Windows\Fonts"));
        roots.push(home.join(r"AppData\Roaming\Microsoft\Windows\Fonts"));
    }
    let trace =
        std::env::var_os("WREN_PHASES").is_some_and(|value| value == "1") && TRACED.set(()).is_ok();
    let mut first_file = true;
    let result = visit_fonts(roots, stopped, |path| {
        // A quit before the first file gives no evidence that discovery can stop between files.
        if db.load_font_file(path).is_ok() && trace && first_file {
            first_file = false;
            let _ = std::io::stderr().write_all(b"WREN_SVG_FONTS first_file\n");
        }
    });
    if trace {
        let _ = std::io::stderr().write_all(if result.is_ok() {
            b"WREN_SVG_FONTS complete\n"
        } else {
            b"WREN_SVG_FONTS cancelled\n"
        });
    }
    result
}

fn visit_fonts(
    roots: impl IntoIterator<Item = PathBuf>,
    stopped: impl Fn() -> bool,
    mut load: impl FnMut(&Path),
) -> Result<(), i32> {
    let mut seen = HashSet::new();
    for root in roots {
        if stopped() {
            return Err(ERR_CANCELLED);
        }
        // Use the canonical path only as a key. Opening a directory can work without it.
        let root_key = root.canonicalize().unwrap_or_else(|_| root.clone());
        if seen.contains(&root_key) {
            continue;
        }
        if stopped() {
            return Err(ERR_CANCELLED);
        }
        let Ok(entries) = fs::read_dir(&root) else {
            continue;
        };
        seen.insert(root_key.clone());
        let mut stack = vec![(root_key, entries)];
        while let Some((directory_key, entries)) = stack.last_mut() {
            if stopped() {
                return Err(ERR_CANCELLED);
            }
            let Some(entry) = entries.next() else {
                stack.pop();
                continue;
            };
            let Ok(entry) = entry else { continue };
            let Ok(mut kind) = entry.file_type() else {
                continue;
            };
            let mut path = entry.path();
            // Rust reports Windows name-surrogate reparse points, including junctions, as symlinks.
            let key = if kind.is_symlink() {
                if stopped() {
                    return Err(ERR_CANCELLED);
                }
                let Ok(target) = path.canonicalize() else {
                    continue;
                };
                if stopped() {
                    return Err(ERR_CANCELLED);
                }
                let Ok(metadata) = target.metadata() else {
                    continue;
                };
                kind = metadata.file_type();
                path = target;
                path.clone()
            } else {
                directory_key.join(entry.file_name())
            };
            if kind.is_dir() {
                if seen.contains(&key) {
                    continue;
                }
                if stopped() {
                    return Err(ERR_CANCELLED);
                }
                if let Ok(children) = fs::read_dir(path) {
                    seen.insert(key.clone());
                    stack.push((key, children));
                }
            } else if kind.is_file()
                && matches!(
                    path.extension().and_then(|extension| extension.to_str()),
                    Some("ttf" | "otf" | "ttc" | "otc" | "TTF" | "OTF" | "TTC" | "OTC")
                )
                && seen.insert(key)
            {
                if stopped() {
                    return Err(ERR_CANCELLED);
                }
                load(&path);
            }
        }
    }
    if stopped() {
        Err(ERR_CANCELLED)
    } else {
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::mpsc::channel;
    use std::thread;

    struct FontDirectory(PathBuf);

    impl FontDirectory {
        fn new() -> Self {
            use std::sync::atomic::AtomicUsize;

            static NEXT_DIRECTORY: AtomicUsize = AtomicUsize::new(0);
            loop {
                let path = std::env::temp_dir().join(format!(
                    "wren-svg-fonts-{}-{}",
                    std::process::id(),
                    NEXT_DIRECTORY.fetch_add(1, Ordering::Relaxed)
                ));
                match fs::create_dir(&path) {
                    Ok(()) => return Self(path),
                    Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => continue,
                    Err(error) => panic!("create font test directory: {error}"),
                }
            }
        }
    }

    impl Drop for FontDirectory {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn visits_each_font_once_with_aliases_and_a_directory_cycle() {
        #[cfg(unix)]
        use std::os::unix::fs::{symlink as symlink_dir, symlink as symlink_file};
        #[cfg(windows)]
        use std::os::windows::fs::{symlink_dir, symlink_file};

        let directory = FontDirectory::new();
        let root = &directory.0;
        let subdirectory = root.join("fonts");
        fs::create_dir(&subdirectory).unwrap();
        let font = subdirectory.join("font.ttf");
        fs::write(&font, []).unwrap();
        let links = (|| {
            symlink_file(&font, root.join("first-link"))?;
            symlink_file(&font, root.join("second-link"))?;
            symlink_dir(root, subdirectory.join("cycle"))
        })();
        #[cfg(windows)]
        let links = links.or_else(|error| {
            // Windows without Developer Mode can refuse symlinks to an unprivileged user.
            const PRIVILEGE_NOT_HELD: i32 = 1314;
            match (error.kind(), error.raw_os_error()) {
                (std::io::ErrorKind::PermissionDenied | std::io::ErrorKind::Unsupported, _)
                | (_, Some(PRIVILEGE_NOT_HELD)) => Ok(()),
                _ => Err(error),
            }
        });
        links.unwrap();

        // A walk over this fixture needs only a few checks. Stop if a regression follows the cycle.
        const WALK_CHECK_LIMIT: usize = 128;
        let checks = Cell::new(0);
        let mut visited = Vec::new();
        visit_fonts(
            [root.clone()],
            || {
                checks.set(checks.get() + 1);
                checks.get() >= WALK_CHECK_LIMIT
            },
            |path| visited.push(path.canonicalize().unwrap()),
        )
        .unwrap();
        assert_eq!(visited, [font.canonicalize().unwrap()]);
    }

    #[test]
    fn cancelled_walk_retries_and_reuses_the_complete_database() {
        // The fixture directory has one TrueType file per family: Fira Code, Noto Sans JP and Roboto.
        const FIXTURE_FONT_COUNT: usize = 3;
        let cache = FontCache::new();
        let visited = Cell::new(0);
        let stopped = || visited.get() != 0;
        let roots = || [Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fonts")];
        let load = |db: &mut Database, path: &Path| {
            db.load_font_file(path).unwrap();
            visited.set(visited.get() + 1);
        };
        let cancelled = cache.get(&|_| false, || {
            let mut db = Database::new();
            visit_fonts(roots(), stopped, |path| load(&mut db, path))?;
            Ok(db)
        });
        assert!(matches!(cancelled, Err(ERR_CANCELLED)));
        assert_eq!(visited.get(), 1, "stop after the first font file");
        assert!(cache.ready.get().is_none());

        visited.set(0);
        let withdrawn = cache.get(&|collecting| !collecting, || {
            panic!("withdrawn before discovery")
        });
        assert!(matches!(withdrawn, Err(ERR_CANCELLED)));
        let complete = cache
            .get(&|_| false, || {
                let mut db = Database::new();
                visit_fonts(roots(), || false, |path| load(&mut db, path))?;
                Ok(db)
            })
            .unwrap();
        assert_eq!(visited.get(), FIXTURE_FONT_COUNT);
        assert!(complete
            .faces()
            .any(|face| face.families.iter().any(|(name, _)| name == "Roboto")));
        let reused = cache
            .get(&|_| false, || panic!("reload after publication"))
            .unwrap();
        assert!(Arc::ptr_eq(&complete, &reused));
    }

    #[test]
    fn stopping_a_waiter_leaves_the_synchronous_load_running() {
        // Allow several seconds for scheduling on a shared runner. Each channel normally wakes as soon as its peer sends.
        const DEADLINE: Duration = Duration::from_secs(5);
        // The second check happens with the cache lock held, just before the waiter sleeps.
        const CHECK_BEFORE_WAIT: usize = 2;
        let cache = FontCache::new();
        let stopping = AtomicBool::new(false);
        thread::scope(|scope| {
            let (entered, loading) = channel();
            let (release, released) = channel();
            let cache = &cache;
            let owner = scope.spawn(move || {
                cache.get(&|_| false, || {
                    entered.send(()).unwrap();
                    released.recv_timeout(DEADLINE).unwrap();
                    Ok(Database::new())
                })
            });
            loading.recv_timeout(DEADLINE).unwrap();

            let (waiting, before_wait) = channel();
            let (completed, result) = channel();
            let stopping = &stopping;
            scope.spawn(move || {
                let checks = Cell::new(0);
                let outcome = cache.get(
                    &|_| {
                        let stopped = stopping.load(Ordering::Acquire);
                        checks.set(checks.get() + 1);
                        if checks.get() == CHECK_BEFORE_WAIT {
                            waiting.send(()).unwrap();
                        }
                        stopped
                    },
                    || panic!("a second reader started discovery"),
                );
                completed
                    .send(matches!(outcome, Err(ERR_CANCELLED)))
                    .unwrap();
            });
            before_wait.recv_timeout(DEADLINE).unwrap();
            stopping.store(true, Ordering::Release);
            assert!(result.recv_timeout(DEADLINE).unwrap());
            assert!(cache.ready.get().is_none());
            release.send(()).unwrap();
            let complete = owner.join().unwrap().unwrap();
            assert!(Arc::ptr_eq(cache.ready.get().unwrap(), &complete));
        });
    }
}
