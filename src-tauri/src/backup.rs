//! Kütüphane yedeği: kayıtlar, kayıt bilgileri (etiket, not, tür) ve
//! adlandırılmış yerler tek bir zip dosyasında. Geri yüklemede kayıtlar normal
//! açma yolundan geçer (kopyalar atlanır), bilgiler mevcut olanlarla
//! birleştirilir. Ayarlar (izlenen klasörler bilgisayara özgü) yedeklenmez.

use crate::bookmarks::{Bookmark, BookmarkStore};
use crate::library::{Library, LoadResult};
use crate::meta::{FileMeta, MetaStore};
use crate::places::{NamedPlace, PlacesStore};
use crate::{export, load_many, run_blocking};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};
use std::io::{Read, Write};
use std::path::Path;
use tauri::{AppHandle, Manager};

pub(crate) const RECORDS_DIR: &str = "kayitlar/";
const ATTACH_DIR: &str = "ekler/";
const META_FILE: &str = "bilgiler.json";
const PLACES_FILE: &str = "yerler.json";
const MANIFEST_FILE: &str = "gpxer-yedek.json";
const BOOKMARKS_FILE: &str = "yer-imleri.json";
const JOURNAL_FILE: &str = "gunluk.json";

#[derive(Serialize, Deserialize)]
struct Manifest {
    app: String,
    version: String,
    created: i64,
    records: usize,
    /// İçerik parolayla (AES-256) şifreli; bildirim dosyası açık kalır.
    #[serde(default)]
    encrypted: bool,
}

/// Arayüzün parola sorması için ayırt edici hata.
pub(crate) const NEED_PASSWORD: &str = "PAROLA_GEREKLI";

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct BackupInfo {
    records: usize,
    bytes: u64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct RestoreInfo {
    results: Vec<LoadResult>,
    meta_merged: usize,
    places_added: usize,
}

fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as i64)
}

/// Kütüphaneyi kaydetme penceresinde seçilen zip dosyasına yedekler.
#[tauri::command]
pub(crate) async fn backup_library(
    app: AppHandle,
    dest: String,
    password: Option<String>,
) -> Result<BackupInfo, String> {
    run_blocking(move || {
        export::take_approved(&app, &dest)?;
        let r = write_backup(
            Path::new(&dest),
            &BackupData {
                files: &app.state::<Library>().files(),
                meta: &app.state::<MetaStore>().all(),
                places: &app.state::<PlacesStore>().all(),
                bookmarks: &app.state::<BookmarkStore>().all(),
                journal: &app.state::<crate::journal::JournalStore>().all(),
                attachments: Some(&app.state::<crate::attachments::Attachments>().0),
            },
            password.as_deref().filter(|p| !p.is_empty()),
        )
        .map_err(|e| format!("Yedek yazılamadı: {e}"))?;
        app.state::<crate::health::Health>().note_backup(false);
        Ok(r)
    })
    .await?
}

/// Yedeğe girenler.
pub(crate) struct BackupData<'a> {
    pub files: &'a [String],
    pub meta: &'a HashMap<String, FileMeta>,
    pub places: &'a [NamedPlace],
    pub bookmarks: &'a [Bookmark],
    pub journal: &'a BTreeMap<String, String>,
    /// Eklerin klasörü (kayıtlara iliştirilen belgeler).
    pub attachments: Option<&'a Path>,
}

pub(crate) fn write_backup(
    dest: &Path,
    data: &BackupData,
    password: Option<&str>,
) -> std::io::Result<BackupInfo> {
    let BackupData {
        files,
        meta,
        places,
        bookmarks,
        journal,
        attachments,
    } = *data;
    use zip::write::SimpleFileOptions;
    // Aynı anda iki yedek (açılıştaki otomatik yedek ve "Şimdi yedekle")
    // aynı dosyaya karışık yazmasın: yedekler sırayla alınır.
    static ONE_AT_A_TIME: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _turn = ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    // Yarım yedek kalmasın: geçici dosyaya yazılıp yerine taşınır.
    let tmp = dest.with_extension("zip.tmp");
    let res = (|| {
        let mut zip = zip::ZipWriter::new(std::fs::File::create(&tmp)?);
        let plain =
            SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
        let opts = match password {
            Some(pw) => plain.with_aes_encryption(zip::AesMode::Aes256, pw),
            None => plain,
        };
        let mut by_name: HashMap<String, &FileMeta> = HashMap::new();
        for f in files {
            let p = Path::new(f);
            let Some(name) = p.file_name().map(|n| n.to_string_lossy().into_owned()) else {
                continue;
            };
            zip.start_file(format!("{RECORDS_DIR}{name}"), opts)?;
            zip.write_all(&std::fs::read(p)?)?;
            if let Some(m) = meta.get(f) {
                by_name.insert(name, m);
            }
        }
        // Kayıtlara iliştirilen belgeler (bu bilgisayarda olanlar).
        if let Some(dir) = attachments {
            let mut done = std::collections::HashSet::new();
            for name in meta.values().flat_map(|m| m.attachments.iter()) {
                // Yalnızca ekler klasöründeki düz dosya adları (yabancı bir
                // yedekten gelen "../x" ya da mutlak yol okunmaz).
                let Some(p) = crate::attachments::path_in(dir, name) else {
                    continue;
                };
                if done.insert(name.clone()) && p.is_file() {
                    zip.start_file(format!("{ATTACH_DIR}{name}"), opts)?;
                    std::io::copy(&mut std::fs::File::open(&p)?, &mut zip)?;
                }
            }
        }
        zip.start_file(META_FILE, opts)?;
        zip.write_all(&serde_json::to_vec_pretty(&by_name).map_err(std::io::Error::other)?)?;
        zip.start_file(PLACES_FILE, opts)?;
        zip.write_all(&serde_json::to_vec_pretty(places).map_err(std::io::Error::other)?)?;
        zip.start_file(BOOKMARKS_FILE, opts)?;
        zip.write_all(&serde_json::to_vec_pretty(bookmarks).map_err(std::io::Error::other)?)?;
        zip.start_file(JOURNAL_FILE, opts)?;
        zip.write_all(&serde_json::to_vec_pretty(journal).map_err(std::io::Error::other)?)?;
        let manifest = Manifest {
            app: "GPXer".into(),
            version: env!("CARGO_PKG_VERSION").into(),
            created: now_ms(),
            records: files.len(),
            encrypted: password.is_some(),
        };
        zip.start_file(MANIFEST_FILE, plain)?;
        zip.write_all(&serde_json::to_vec_pretty(&manifest).map_err(std::io::Error::other)?)?;
        zip.finish()?.sync_all()
    })();
    if let Err(e) = res {
        let _ = std::fs::remove_file(&tmp);
        return Err(e);
    }
    std::fs::rename(&tmp, dest)?;
    Ok(BackupInfo {
        records: files.len(),
        bytes: std::fs::metadata(dest).map_or(0, |m| m.len()),
    })
}

/// Yedekten geri yükler. Kayıtlar kütüphaneye eklenir (zaten olanlar kopya
/// sayılır), bilgiler ve yerler mevcut olanlarla birleştirilir.
#[tauri::command]
pub(crate) async fn restore_library(
    app: AppHandle,
    src: String,
    password: Option<String>,
) -> Result<RestoreInfo, String> {
    run_blocking(move || {
        let root = app.path().app_data_dir().map_err(|e| e.to_string())?;
        let tmp = root.join(format!("geri-yukleme-{}", now_ms()));
        let res = restore_into(&app, Path::new(&src), &tmp, password.as_deref());
        let _ = std::fs::remove_dir_all(&tmp);
        res
    })
    .await?
}

struct Extracted {
    paths: Vec<(String, String)>,
    /// Açılan ekler (geçici yol, ad).
    attachments: Vec<(std::path::PathBuf, String)>,
    meta: HashMap<String, FileMeta>,
    places: Vec<NamedPlace>,
    bookmarks: Vec<Bookmark>,
    journal: BTreeMap<String, String>,
}

/// Yedeği `tmp` klasörüne açar; (geçici yol, yedekteki ad) çiftleri döner.
fn extract(src: &Path, tmp: &Path, password: Option<&str>) -> Result<Extracted, String> {
    let file = std::fs::File::open(src).map_err(|e| format!("Yedek açılamadı: {e}"))?;
    let mut zip =
        zip::ZipArchive::new(file).map_err(|_| "Bu dosya bir GPXer yedeği değil".to_string())?;
    let manifest: Manifest = {
        let mut b = Vec::new();
        zip.by_name(MANIFEST_FILE)
            .ok()
            .and_then(|mut f| f.read_to_end(&mut b).ok())
            .and_then(|_| serde_json::from_slice(&b).ok())
            .filter(|m: &Manifest| m.app == "GPXer")
            .ok_or("Bu dosya bir GPXer yedeği değil")?
    };
    let pw = if manifest.encrypted {
        Some(
            password
                .filter(|p| !p.is_empty())
                .ok_or(NEED_PASSWORD)?
                .as_bytes(),
        )
    } else {
        None
    };
    // Parolanın doğruluğu ilk şifreli dosyada denenir.
    if let Some(pw) = pw {
        let manifest_at = zip.index_for_name(MANIFEST_FILE);
        if let Some(i) = (0..zip.len()).find(|&i| Some(i) != manifest_at) {
            let mut f = zip.by_index_decrypt(i, pw).map_err(|e| match e {
                zip::result::ZipError::InvalidPassword => "Parola yanlış".to_string(),
                e => e.to_string(),
            })?;
            let mut sink = Vec::new();
            f.read_to_end(&mut sink)
                .map_err(|_| "Parola yanlış".to_string())?;
        }
    }
    // Eski yedeklerde olmayan dosya boş sayılır; var ama okunamıyorsa geri
    // yükleme durur (etiketler, notlar sessizce kaybolmasın).
    fn parse<T: serde::de::DeserializeOwned + Default>(
        zip: &mut zip::ZipArchive<std::fs::File>,
        pw: Option<&[u8]>,
        name: &str,
    ) -> Result<T, String> {
        if zip.index_for_name(name).is_none() {
            return Ok(T::default());
        }
        let bad = || format!("Yedekteki {name} okunamadı; yedek bozuk olabilir");
        let mut f = match pw {
            Some(pw) => zip.by_name_decrypt(name, pw),
            None => zip.by_name(name),
        }
        .map_err(|_| bad())?;
        let mut b = Vec::new();
        f.read_to_end(&mut b).map_err(|_| bad())?;
        serde_json::from_slice(&b).map_err(|_| bad())
    }
    let meta: HashMap<String, FileMeta> = parse(&mut zip, pw, META_FILE)?;
    let places: Vec<NamedPlace> = parse(&mut zip, pw, PLACES_FILE)?;
    let bookmarks: Vec<Bookmark> = parse(&mut zip, pw, BOOKMARKS_FILE)?;
    let journal: BTreeMap<String, String> = parse(&mut zip, pw, JOURNAL_FILE)?;
    std::fs::create_dir_all(tmp).map_err(|e| e.to_string())?;
    let mut attachments = Vec::new();
    let attach_tmp = tmp.join("ekler");
    for i in 0..zip.len() {
        let Some(name) = zip
            .name_for_index(i)
            .and_then(Result::ok)
            .and_then(|n| n.strip_prefix(ATTACH_DIR).map(str::to_owned))
        else {
            continue;
        };
        // Yalnızca düz dosya adı (klasör dışına çıkamaz).
        if Path::new(&name).file_name().and_then(|n| n.to_str()) != Some(name.as_str())
            || name.starts_with('.')
        {
            continue;
        }
        let mut f = match pw {
            Some(pw) => zip.by_index_decrypt(i, pw),
            None => zip.by_index(i),
        }
        .map_err(|e| e.to_string())?;
        std::fs::create_dir_all(&attach_tmp).map_err(|e| e.to_string())?;
        let out = attach_tmp.join(&name);
        let mut w = std::fs::File::create(&out).map_err(|e| e.to_string())?;
        std::io::copy(&mut f, &mut w).map_err(|e| e.to_string())?;
        attachments.push((out, name));
    }
    let mut paths = Vec::new();
    for i in 0..zip.len() {
        let Some(name) = zip
            .name_for_index(i)
            .and_then(Result::ok)
            .and_then(|n| n.strip_prefix(RECORDS_DIR).map(str::to_owned))
        else {
            continue;
        };
        let mut f = match pw {
            Some(pw) => zip.by_index_decrypt(i, pw),
            None => zip.by_index(i),
        }
        .map_err(|e| e.to_string())?;
        // Yalnızca düz dosya adı (yedekteki yol klasör dışına çıkamaz).
        let Some(base) = Path::new(&name)
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
        else {
            continue;
        };
        if base != name || !crate::library::is_gpx(Path::new(&base)) {
            continue;
        }
        let out = tmp.join(&base);
        let mut w = std::fs::File::create(&out).map_err(|e| e.to_string())?;
        std::io::copy(&mut f, &mut w).map_err(|e| e.to_string())?;
        paths.push((out.to_string_lossy().into_owned(), base));
    }
    Ok(Extracted {
        paths,
        attachments,
        meta,
        places,
        bookmarks,
        journal,
    })
}

fn restore_into(
    app: &AppHandle,
    src: &Path,
    tmp: &Path,
    password: Option<&str>,
) -> Result<RestoreInfo, String> {
    let x = extract(src, tmp, password)?;
    // Ekler: bu bilgisayarda olmayanlar ekler klasörüne kopyalanır.
    let dir = &app.state::<crate::attachments::Attachments>().0;
    if !x.attachments.is_empty() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    for (p, name) in &x.attachments {
        let dest = dir.join(name);
        if !dest.exists() {
            std::fs::copy(p, &dest).map_err(|e| format!("Ek geri yüklenemedi: {e}"))?;
        }
    }
    let results = load_many(app, x.paths.iter().map(|(p, _)| p.clone()).collect(), true);
    // Bilgiler yedekteki dosya adına göre (sonuçlar girişle aynı sırada): yeni
    // eklenen kayda ya da zaten kütüphanede olan aynı içeriğe taşınır.
    let mut items = Vec::new();
    for (r, (_, name)) in results.iter().zip(&x.paths) {
        let to = match r {
            LoadResult::Ok { file } => file.path.clone(),
            LoadResult::Duplicate { existing, .. } => existing.clone(),
            _ => continue,
        };
        if let Some(m) = x.meta.get(name) {
            items.push((to, m.clone()));
        }
    }
    let meta_merged = app
        .state::<MetaStore>()
        .merge_many(items)
        .map_err(|e| format!("Kayıt bilgileri yazılamadı: {e}"))?;
    let store = app.state::<PlacesStore>();
    let mut all = store.all();
    let before = all.len();
    for p in x.places {
        if !all.iter().any(|q| q.id == p.id) {
            all.push(p);
        }
    }
    let places_added = all.len() - before;
    if places_added > 0 {
        store
            .set(all)
            .map_err(|e| format!("Yerler yazılamadı: {e}"))?;
    }
    let bm = app.state::<BookmarkStore>();
    let mut marks = bm.all();
    let n = marks.len();
    for b in x.bookmarks {
        if !marks.iter().any(|m| m.id == b.id) {
            marks.push(b);
        }
    }
    if marks.len() > n {
        bm.set(marks)
            .map_err(|e| format!("Yer imleri yazılamadı: {e}"))?;
    }
    // Günlük: yerelde notu olmayan günler eklenir (var olan not ezilmez).
    let js = app.state::<crate::journal::JournalStore>();
    let mut days = js.all();
    let n = days.len();
    for (d, t) in x.journal {
        days.entry(d).or_insert(t);
    }
    if days.len() > n {
        js.set_all(days)
            .map_err(|e| format!("Günlük yazılamadı: {e}"))?;
    }
    Ok(RestoreInfo {
        results,
        meta_merged,
        places_added,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_round_trips_records_meta_and_places() {
        let root = std::env::temp_dir().join(format!("gpxer-backup-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        let a = root.join("a.gpx");
        std::fs::write(
            &a,
            "<gpx><trk><trkseg><trkpt lat=\"41\" lon=\"29\"/></trkseg></trk></gpx>",
        )
        .unwrap();
        let meta = HashMap::from([(
            a.to_string_lossy().into_owned(),
            FileMeta {
                tags: vec!["iş".into()],
                attachments: vec!["1-bilet.pdf".into(), "2-yok.pdf".into()],
                ..Default::default()
            },
        )]);
        let ekler = root.join("ekler");
        std::fs::create_dir_all(&ekler).unwrap();
        std::fs::write(ekler.join("1-bilet.pdf"), b"%PDF bilet").unwrap();
        let places = vec![NamedPlace {
            id: "ev".into(),
            name: "Ev".into(),
            lat: 41.0,
            lon: 29.0,
            radius_m: 150.0,
            private: false,
        }];
        let dest = root.join("yedek.zip");
        let info = write_backup(
            &dest,
            &BackupData {
                files: &[a.to_string_lossy().into_owned()],
                meta: &meta,
                places: &places,
                bookmarks: &[],
                journal: &BTreeMap::from([("2024-07-09".to_owned(), "Datça".to_owned())]),
                attachments: Some(&ekler),
            },
            None,
        )
        .unwrap();
        assert_eq!(info.records, 1);
        assert!(!root.join("yedek.zip.tmp").exists());
        let x = extract(&dest, &root.join("ac"), None).unwrap();
        assert_eq!(x.paths.len(), 1);
        assert_eq!(x.paths[0].1, "a.gpx");
        assert_eq!(
            std::fs::read(&x.paths[0].0).unwrap(),
            std::fs::read(&a).unwrap()
        );
        assert_eq!(x.meta["a.gpx"].tags, vec!["iş"]);
        assert_eq!(x.places.len(), 1);
        assert_eq!(x.journal["2024-07-09"], "Datça");
        // Diskte olan ek yedeğe girer, olmayan atlanır.
        assert_eq!(x.attachments.len(), 1);
        assert_eq!(x.attachments[0].1, "1-bilet.pdf");
        assert_eq!(std::fs::read(&x.attachments[0].0).unwrap(), b"%PDF bilet");
        // Yedek olmayan zip reddedilir.
        let other = root.join("baska.zip");
        let mut z = zip::ZipWriter::new(std::fs::File::create(&other).unwrap());
        z.start_file("x.txt", zip::write::SimpleFileOptions::default())
            .unwrap();
        z.finish().unwrap();
        assert!(extract(&other, &root.join("ac2"), None).is_err());
        // Parolalı yedek: parolasız açılmaz, yanlış parolayla açılmaz, doğruyla açılır.
        let locked = root.join("sifreli.zip");
        write_backup(
            &locked,
            &BackupData {
                files: &[a.to_string_lossy().into_owned()],
                meta: &meta,
                places: &places,
                bookmarks: &[],
                journal: &BTreeMap::new(),
                attachments: None,
            },
            Some("gizli123"),
        )
        .unwrap();
        assert_eq!(
            extract(&locked, &root.join("ac3"), None).err().as_deref(),
            Some(NEED_PASSWORD)
        );
        assert_eq!(
            extract(&locked, &root.join("ac4"), Some("yanlis"))
                .err()
                .as_deref(),
            Some("Parola yanlış")
        );
        let x = extract(&locked, &root.join("ac5"), Some("gizli123")).unwrap();
        assert_eq!(x.paths.len(), 1);
        assert_eq!(x.meta["a.gpx"].tags, vec!["iş"]);
        assert_eq!(
            std::fs::read(&x.paths[0].0).unwrap(),
            std::fs::read(&a).unwrap()
        );
        let _ = std::fs::remove_dir_all(&root);
    }
}
