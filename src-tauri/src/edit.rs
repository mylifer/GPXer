//! Kırpma, bölme ve birleştirme: sonuçlar yeni kayıt olarak kütüphaneye eklenir.

use crate::library::{Library, LoadResult};
use crate::meta::{FileMeta, MetaStore};
use crate::settings::SettingsStore;
use crate::{prepared, raw_index, read_raw, run_blocking};
use tauri::{AppHandle, Manager};

/// Yeni oluşturulan kaydı kütüphaneye yazıp özetler; kaynağın türü ve
/// etiketleri yeni kayda geçer. İçeriği kütüphanede zaten varsa yazılan
/// dosya silinir.
///
/// `kept`: özgün dosyalardan kurulmuş metin ([`gpx_core::keep`]); yoksa kayıt
/// baştan yazılır.
fn store_new(
    app: &AppHandle,
    gpx: &gpx_core::parse::Gpx,
    kept: Option<String>,
    fallback: &str,
    inherit: &FileMeta,
) -> LoadResult {
    let library = app.state::<Library>();
    let cfg = app.state::<SettingsStore>().stats();
    let name = gpx.name.clone().unwrap_or_else(|| fallback.to_owned());
    let text = kept.unwrap_or_else(|| gpx_core::write::write_gpx(gpx));
    let p = match library.write_new(&name, &text) {
        Ok(p) => p,
        Err(e) => {
            return LoadResult::Error {
                path: name,
                message: format!("Kaydedilemedi: {e}"),
            }
        }
    };
    let path = p.to_string_lossy().into_owned();
    // Harita notlarından yalnızca yeni kaydın zaman aralığına düşenler geçer.
    let (lo, hi) = gpx
        .tracks
        .iter()
        .chain(&gpx.routes)
        .flat_map(|t| t.segments.iter().flatten())
        .filter_map(|q| q.time)
        .fold((i64::MAX, i64::MIN), |(a, b), t| (a.min(t), b.max(t)));
    let meta = FileMeta {
        tags: inherit.tags.clone(),
        note: String::new(),
        activity: inherit.activity,
        people: inherit.people.clone(),
        attachments: inherit.attachments.clone(),
        pins: inherit
            .pins
            .iter()
            .filter(|n| n.time.is_none_or(|t| lo <= t && t <= hi))
            .cloned()
            .collect(),
    };
    if meta != FileMeta::default() {
        if let Err(e) = app.state::<MetaStore>().set(&path, meta) {
            eprintln!("Kayıt bilgileri kopyalanamadı: {e}");
        }
    }
    let res = library.load(path.clone(), &cfg, inherit.activity);
    if !matches!(res, LoadResult::Ok { .. }) {
        let _ = std::fs::remove_file(&p);
        let _ = app.state::<MetaStore>().set(&path, FileMeta::default());
    }
    res
}
/// GPX kaydının özgün metni (başka biçimlerde `None`).
fn gpx_text(path: &str) -> Option<String> {
    std::path::Path::new(path)
        .extension()
        .is_some_and(|e| e.eq_ignore_ascii_case("gpx"))
        .then(|| gpx_core::text::read(path.as_ref()).ok())
        .flatten()
}

/// Seçilen aralığı yeni bir kayıt olarak kütüphaneye ekler. Aralık grafikteki
/// (hazırlanmış) sıralarla gelir; ham dosyadan kesilir.
#[tauri::command]
pub(crate) async fn trim_file(
    app: AppHandle,
    path: String,
    start: usize,
    end: usize,
) -> Result<LoadResult, String> {
    run_blocking(move || {
        let cfg = app.state::<SettingsStore>().stats();
        let p = prepared(&app, &path, &cfg)?;
        if p.is_empty() || start > end || start >= p.len() {
            return Err("Geçersiz aralık".into());
        }
        let (a, b) = (raw_index(&p, start)?, raw_index(&p, end.min(p.len() - 1))?);
        let raw = read_raw(&app, &path)?;
        let out = gpx_core::ops::trim(&raw, a, b).ok_or("Geçersiz aralık")?;
        let kept = gpx_text(&path).and_then(|t| gpx_core::keep::slice(&t, a, b, &out));
        let meta = app.state::<MetaStore>().get(&path);
        Ok(store_new(&app, &out, kept, "Kırpılmış iz", &meta))
    })
    .await?
}

/// Kaydı `at` noktasından ikiye bölüp iki yeni kayıt olarak ekler.
#[tauri::command]
pub(crate) async fn split_file(
    app: AppHandle,
    path: String,
    at: usize,
) -> Result<Vec<LoadResult>, String> {
    run_blocking(move || {
        let cfg = app.state::<SettingsStore>().stats();
        let p = prepared(&app, &path, &cfg)?;
        let at = raw_index(&p, at)?;
        let raw = read_raw(&app, &path)?;
        let (a, b) = gpx_core::ops::split(&raw, at).ok_or("Bu noktadan bölünemez")?;
        let text = gpx_text(&path);
        let last = gpx_core::primary_segments(&raw)
            .iter()
            .map(|s| s.len())
            .sum::<usize>()
            .saturating_sub(1);
        let ka = text
            .as_deref()
            .and_then(|t| gpx_core::keep::slice(t, 0, at, &a));
        let kb = text
            .as_deref()
            .and_then(|t| gpx_core::keep::slice(t, at, last, &b));
        let meta = app.state::<MetaStore>().get(&path);
        Ok(vec![
            store_new(&app, &a, ka, "1. kısım", &meta),
            store_new(&app, &b, kb, "2. kısım", &meta),
        ])
    })
    .await?
}

/// Kayıtları (ham halleriyle) tek dosyada birleştirip kütüphaneye ekler.
/// Etiketler birleşir; tür hepsinde aynıysa korunur.
#[tauri::command]
pub(crate) async fn merge_files(
    app: AppHandle,
    paths: Vec<String>,
    name: String,
) -> Result<LoadResult, String> {
    run_blocking(move || {
        let parts = paths
            .iter()
            .map(|p| read_raw(&app, p))
            .collect::<Result<Vec<_>, _>>()?;
        let store = app.state::<MetaStore>();
        let metas: Vec<FileMeta> = paths.iter().map(|p| store.get(p)).collect();
        let first = metas.first().and_then(|m| m.activity);
        let inherit = FileMeta {
            pins: {
                // Bölünüp yeniden birleştirilen kayıtta aynı not iki kez olmasın.
                let mut a: Vec<crate::meta::Pin> = Vec::new();
                for x in metas.iter().flat_map(|m| m.pins.iter()) {
                    if !a.contains(x) {
                        a.push(x.clone());
                    }
                }
                a
            },
            tags: metas.iter().flat_map(|m| m.tags.clone()).collect(),
            note: String::new(),
            activity: first.filter(|_| metas.iter().all(|m| m.activity == first)),
            people: metas.iter().flat_map(|m| m.people.clone()).collect(),
            attachments: {
                let mut a: Vec<String> = Vec::new();
                for x in metas.iter().flat_map(|m| m.attachments.iter()) {
                    if !a.contains(x) {
                        a.push(x.clone());
                    }
                }
                a
            },
        };
        // Özgün metinler birleştirme sırasıyla; biri GPX değilse baştan yazılır.
        let texts: Option<Vec<String>> = gpx_core::ops::merge_order(&parts)
            .into_iter()
            .map(|i| gpx_text(&paths[i]))
            .collect();
        let merged = gpx_core::ops::merge(parts, Some(name.clone()));
        let kept = texts.and_then(|t| {
            let t: Vec<&str> = t.iter().map(String::as_str).collect();
            gpx_core::keep::merge(&t, &merged)
        });
        Ok(store_new(&app, &merged, kept, &name, &inherit))
    })
    .await?
}

/// Arayüzün oluşturduğu GPX metnini (ör. fotoğraflardan iz) yeni kayıt olarak ekler.
#[tauri::command]
pub(crate) async fn add_gpx_record(
    app: AppHandle,
    name: String,
    gpx: String,
) -> Result<LoadResult, String> {
    run_blocking(move || {
        let parsed = gpx_core::parse::parse_gpx(gpx.as_bytes()).map_err(|e| e.to_string())?;
        Ok(store_new(&app, &parsed, None, &name, &FileMeta::default()))
    })
    .await?
}

/// Konumun saat dilimi (IANA adı); EXIF'teki dilimsiz saatleri çevirmek için.
#[tauri::command]
pub(crate) async fn time_zone_at(lon: f64, lat: f64) -> Result<Option<String>, String> {
    // İlk çağrıda dilim veritabanı kurulur; arayüz donmasın diye ayrı iş parçacığında.
    crate::run_blocking(move || crate::geo::time_zone_at(lon, lat)).await
}
