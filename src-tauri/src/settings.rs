//! Kalıcı ayarlar ve izlenen klasörler.

use crate::library::is_track_file;
use gpx_core::StatsConfig;
use notify_debouncer_mini::notify::{RecommendedWatcher, RecursiveMode};
use notify_debouncer_mini::{new_debouncer, DebounceEventResult, Debouncer};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub stats: StatsConfig,
    /// Yeni GPX dosyaları kendiliğinden kütüphaneye eklenen klasörler.
    pub watched_folders: Vec<String>,
    /// GPXer klasörü: telefonun ve öbür bilgisayarların ortak bulut klasörü.
    /// Telefonla eşitleme açıksa `watched_folders` içinde de durur,
    /// bilgisayarlarla eşitleme açıksa `sync_folder` da budur.
    pub main_folder: Option<String>,
    /// Bilgisayarlar arası eşitleme için bulut klasörü (Drive, iCloud, Dropbox…).
    pub sync_folder: Option<String>,
    /// Otomatik yedeklerin yazıldığı klasör (yoksa otomatik yedek kapalı).
    pub backup_folder: Option<String>,
    /// Otomatik yedek aralığı (gün); 0 ise 7.
    pub backup_days: u32,
    /// Otomatik yedeğin kopyalandığı ikinci klasör (ör. harici disk ya da
    /// bulut klasörü); yoksa tek kopya.
    pub backup_folder2: Option<String>,
    /// Otomatik yedeklerin parolası (AES-256); boşsa şifresiz. Yalnızca bu
    /// bilgisayarın ayar dosyasında durur, yedeğe ya da eşitlemeye girmez.
    pub backup_password: Option<String>,
}

/// İzlenen klasör: kullanıcının seçtiği yol ve gerçek (kanonik) yolu. macOS
/// FSEvents olayları kanonik yolla gelir (/private/var…, bağlantı hedefi).
#[derive(Clone, Debug)]
struct WatchedFolder {
    raw: PathBuf,
    canonical: Option<PathBuf>,
}

impl WatchedFolder {
    fn new(f: &str) -> Self {
        let raw = PathBuf::from(f);
        let canonical = canonical(&raw);
        WatchedFolder { raw, canonical }
    }
}

/// Bilgisayarlar arası eşitlemenin kendi alanları (`GPXer-esitleme`). GPXer
/// klasörü izlense de buradaki kayıtlar taranmaz: onları eşitleme getirir.
/// Taransaydı telefonun düzelttiği bir günün eski kopyası ikinci kayıt olurdu.
#[derive(Clone, Debug, Default)]
pub struct SyncAreas(Vec<WatchedFolder>);

impl SyncAreas {
    fn new(s: &Settings) -> Self {
        let mut roots: Vec<&String> = s.main_folder.iter().chain(&s.sync_folder).collect();
        roots.dedup();
        SyncAreas(
            roots
                .into_iter()
                .map(|f| WatchedFolder::new(&Path::new(f).join(crate::sync::DIR).to_string_lossy()))
                .collect(),
        )
    }

    fn contains(&self, path: &Path) -> bool {
        inside_any(path, &self.0)
    }

    /// `root` taranırken bu klasöre girilmesin mi. Eşitleme alanının kendisi
    /// (ya da içi) verildiyse kullanıcı onu istemiştir.
    pub fn skips(&self, root: &Path, dir: &Path) -> bool {
        dir.file_name() == Some(crate::sync::DIR.as_ref())
            && self.contains(dir)
            && !self.contains(root)
    }
}

/// Olaydaki dosya izlenen bir klasörden mi (eşitleme alanı dışında).
fn wanted(path: &Path, watched: &[WatchedFolder], areas: &SyncAreas) -> bool {
    if !areas.contains(path) {
        return inside_any(path, watched);
    }
    watched
        .iter()
        .any(|w| areas.contains(&w.raw) && inside_any(path, std::slice::from_ref(w)))
}

/// Yolun gerçek hali; yol (henüz/artık) yoksa var olan en yakın üst
/// klasörün gerçek hali ile kalan kısım.
fn canonical(path: &Path) -> Option<PathBuf> {
    if let Ok(c) = path.canonicalize() {
        return Some(c);
    }
    let mut rest = Vec::new();
    let mut cur = path;
    while let Some(parent) = cur.parent() {
        rest.push(cur.file_name()?);
        if let Ok(c) = parent.canonicalize() {
            return Some(rest.iter().rev().fold(c, |acc, n| acc.join(n)));
        }
        cur = parent;
    }
    None
}

/// Yol klasörlerden birinin içinde mi; iki taraf da hem verildiği gibi hem
/// kanonik haliyle karşılaştırılır.
fn inside_any(path: &Path, folders: &[WatchedFolder]) -> bool {
    let canon = canonical(path);
    let forms: Vec<&Path> = std::iter::once(path).chain(canon.as_deref()).collect();
    folders.iter().any(|f| {
        forms.iter().any(|p| {
            p.starts_with(&f.raw) || f.canonical.as_ref().is_some_and(|c| p.starts_with(c))
        })
    })
}

fn watched_folders(s: &Settings) -> Vec<WatchedFolder> {
    s.watched_folders
        .iter()
        .map(|f| WatchedFolder::new(f))
        .collect()
}

pub struct SettingsStore {
    path: PathBuf,
    pub current: Mutex<Settings>,
    /// `current.watched_folders`'ın kanonik halleriyle birlikte kopyası.
    watched: Mutex<Vec<WatchedFolder>>,
    watcher: Mutex<Option<Debouncer<RecommendedWatcher>>>,
    /// Dosya açılışta okunamadıysa kayıt reddedilir (bkz. [`crate::store`]).
    locked: Option<String>,
}

impl SettingsStore {
    pub fn open(root: &Path) -> Self {
        let path = root.join("settings.json");
        let loaded = crate::store::load_json(&path, "Ayar dosyası");
        let current: Settings = loaded.value;
        SettingsStore {
            locked: loaded.locked,
            path,
            watched: Mutex::new(watched_folders(&current)),
            current: Mutex::new(current),
            watcher: Mutex::new(None),
        }
    }

    /// Geçerli ayarların kopyası.
    pub fn current(&self) -> Settings {
        self.current.lock().unwrap().clone()
    }

    pub fn sync_areas(&self) -> SyncAreas {
        SyncAreas::new(&self.current.lock().unwrap())
    }

    pub fn stats(&self) -> StatsConfig {
        self.current.lock().unwrap().stats
    }

    pub fn save(&self, s: Settings) -> std::io::Result<()> {
        if let Some(why) = &self.locked {
            return Err(std::io::Error::other(why.clone()));
        }
        let bytes = serde_json::to_vec_pretty(&s).map_err(std::io::Error::other)?;
        crate::store::write_atomic(&self.path, &bytes)?;
        *self.watched.lock().unwrap() = watched_folders(&s);
        *self.current.lock().unwrap() = s;
        Ok(())
    }

    /// İzlenen klasörler için dosya sistemi izleyicisini (yeniden) kurar.
    /// Klasörde oluşan ya da değişen .gpx dosyaları `on_files` ile bildirilir.
    /// Kurulamayan klasörlerin hata mesajları döndürülür.
    pub fn restart_watcher(&self, on_files: impl Fn(Vec<String>) + Send + 'static) -> Vec<String> {
        // Liste kilit alındıktan sonra okunur: eşzamanlı iki kurulumdan
        // sonra biten de en son kaydedilen listeyi izler.
        let mut slot = self.watcher.lock().unwrap();
        let folders = self.current.lock().unwrap().watched_folders.clone();
        let areas = self.sync_areas();
        let watched = self.watched.lock().unwrap().clone();
        *slot = None;
        if folders.is_empty() {
            return Vec::new();
        }
        // Senkronizasyon araçları dosyayı parça parça yazabilir; birkaç saniye
        // sessizlik beklenir.
        let debouncer = new_debouncer(Duration::from_secs(3), move |res: DebounceEventResult| {
            let Ok(events) = res else { return };
            let mut paths: Vec<String> = events
                .into_iter()
                .map(|e| e.path)
                // Olay yolları kanonik gelebilir (macOS); izlenen klasör
                // dışındakiler atlanır.
                .filter(|p| p.is_file() && is_track_file(p) && wanted(p, &watched, &areas))
                .map(|p| p.to_string_lossy().into_owned())
                .collect();
            paths.sort();
            paths.dedup();
            if !paths.is_empty() {
                on_files(paths);
            }
        });
        let mut debouncer = match debouncer {
            Ok(d) => d,
            Err(e) => return vec![format!("Klasör izleme başlatılamadı: {e}")],
        };
        let mut errors = Vec::new();
        for f in &folders {
            if let Err(e) = debouncer
                .watcher()
                .watch(Path::new(f), RecursiveMode::Recursive)
            {
                errors.push(format!("{f} izlenemiyor: {e}"));
            }
        }
        *slot = Some(debouncer);
        errors
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn watched_matches_canonical_paths() {
        let root = std::env::temp_dir().join(format!("gpxer-watch-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let real = root.join("gercek");
        std::fs::create_dir_all(real.join("alt")).unwrap();
        std::fs::write(real.join("alt").join("a.gpx"), "x").unwrap();
        // Klasör bağlantı üzerinden seçilmiş; olaylar gerçek yolla gelir.
        let link = root.join("baglanti");
        #[cfg(unix)]
        std::os::unix::fs::symlink(&real, &link).unwrap();
        #[cfg(not(unix))]
        let link = real.clone();
        let folders = vec![WatchedFolder::new(&link.to_string_lossy())];
        let canon = real.canonicalize().unwrap();
        assert!(inside_any(&canon.join("alt").join("a.gpx"), &folders));
        assert!(inside_any(&link.join("alt").join("a.gpx"), &folders));
        // Henüz olmayan dosya da üst klasörüyle eşleşir.
        assert!(inside_any(&canon.join("yeni").join("b.gpx"), &folders));
        assert!(!inside_any(&root.join("dis.gpx"), &folders));
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn sync_area_is_not_watched() {
        let root = std::env::temp_dir().join(format!("gpxer-area-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let main = root.join("Drive").join("GPXer");
        std::fs::create_dir_all(&main).unwrap();
        let s = |p: &Path| p.to_string_lossy().into_owned();
        let set = |watched: &Path, main: Option<&Path>, sync: Option<&Path>| Settings {
            watched_folders: vec![s(watched)],
            main_folder: main.map(s),
            sync_folder: sync.map(s),
            ..Default::default()
        };
        let sees = |c: &Settings, p: &Path| wanted(p, &watched_folders(c), &SyncAreas::new(c));
        let day = main.join("GPXer-2026-01-02.gpx");
        let records = main.join(crate::sync::DIR).join("kayitlar");
        let copy = records.join("GPXer-2026-01-02.gpx");
        // Alan henüz yokken de, oluştuktan sonra da; ayarın hangi
        // alanından bilinirse bilinsin; üst klasör izlense de.
        for made in [false, true] {
            if made {
                std::fs::create_dir_all(&records).unwrap();
                std::fs::write(&copy, "x").unwrap();
            }
            for c in [
                set(&main, Some(&main), None),
                set(&main, None, Some(&main)),
                set(&root, Some(&main), Some(&main)),
            ] {
                assert!(sees(&c, &day));
                assert!(!sees(&c, &copy));
                assert!(!sees(&c, &copy.canonicalize().unwrap_or(copy.clone())));
                let areas = SyncAreas::new(&c);
                assert!(areas.skips(&main, &main.join(crate::sync::DIR)));
                assert!(!areas.skips(&main, &main.join("alt")));
                // Alanın kendisi açılırsa girilir.
                assert!(!areas.skips(&records, &main.join(crate::sync::DIR)));
            }
        }
        // Eskiden yalnızca izlenen klasör ve bilerek izlenen alan değişmez.
        assert!(sees(&set(&main, None, None), &copy));
        assert!(sees(&set(&records, None, Some(&main)), &copy));
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn older_settings_keep_their_folders() {
        let s: Settings = serde_json::from_str(
            r#"{"watchedFolders":["/a","/b"],"syncFolder":"/c","backupFolder":"/d"}"#,
        )
        .unwrap();
        assert_eq!(s.watched_folders, ["/a", "/b"]);
        assert_eq!(s.sync_folder.as_deref(), Some("/c"));
        assert_eq!(s.backup_folder.as_deref(), Some("/d"));
        assert_eq!(s.main_folder, None);
    }
}
