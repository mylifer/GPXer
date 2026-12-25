//! Telefondaki GPXer ile ortak bilgiler: yer adları, harita notları ve ulaşım
//! türü düzeltmeleri iki yönlü eşitlenir.
//!
//! Telefon günleri izlenen klasöre yazar; süren gün büyüdükçe yeniden yazılır
//! ve bitene dek işaretlidir ([`is_open`]). Aynı klasördeki
//! `GPXer-telefon/` içinde her cihazın kendi dosyası durur (`telefon.veri`,
//! `masaustu-<kimlik>.veri`). Herkes yalnızca kendi dosyasını yazar ve
//! ötekilerinkini okur: bulut klasöründe iki cihaz aynı dosyada çakışmaz. Her
//! öğede en son değişiklik geçerlidir. Telefondaki eşi `TrackerCore/Sync.swift`.

use crate::library::Library;
use crate::meta::{MetaStore, Pin};
use crate::places::{NamedPlace, PlacesStore};
use crate::run_blocking;
use crate::settings::SettingsStore;
use gpx_core::legs::Mode;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use tauri::{AppHandle, Manager};

const DIR: &str = "GPXer-telefon";
const PHONE_FILE: &str = "telefon.veri";
/// `.json` değil: izlenen klasördeki kayıt taraması bu dosyaları görmesin.
const EXT: &str = "veri";
const VERSION: u32 = 1;
/// Metni olmayan ses kaydı haritada böyle görünür.
const VOICE: &str = "🎙 Sesli not (telefonda)";

/// Zaman damgalı değer; `v` boşsa silinmiştir.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct Stamped<T> {
    pub v: Option<T>,
    /// Unix ms.
    pub t: i64,
}

type Section<T> = BTreeMap<String, Stamped<T>>;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct SharedNote {
    /// Yerel gün; `GPXer-<day>.gpx` kaydına bağlanır.
    pub day: String,
    pub time: i64,
    pub lat: f64,
    pub lon: f64,
    pub text: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub audio: Option<String>,
}

fn note_key(time: i64, lat: f64, lon: f64) -> String {
    format!(
        "{time}-{}-{}",
        (lat * 1e5).round() as i64,
        (lon * 1e5).round() as i64
    )
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct SharedMode {
    pub from: i64,
    pub to: i64,
    pub mode: Mode,
}

impl SharedMode {
    fn key(&self) -> String {
        format!("{}-{}", self.from, self.to)
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq)]
#[serde(default)]
pub struct Doc {
    version: u32,
    places: Section<NamedPlace>,
    notes: Section<SharedNote>,
    modes: Section<SharedMode>,
    /// Bu masaüstü, telefonun yeniden yazdığı günü eskisinin yerine koyar.
    replaces: Option<bool>,
    /// Süren günün büyüyen dosyasını da alır.
    live: Option<bool>,
}

/// Yereldeki değişiklikleri damgalar.
fn stamp<T: Clone + PartialEq>(state: &mut Section<T>, known: &BTreeMap<String, T>, now: i64) {
    let keys: BTreeSet<String> = state.keys().chain(known.keys()).cloned().collect();
    for k in keys {
        let old = state.get(&k);
        if old.and_then(|s| s.v.as_ref()) == known.get(&k) {
            continue;
        }
        let t = now.max(old.map_or(0, |s| s.t + 1));
        let v = known.get(&k).cloned();
        state.insert(k, Stamped { v, t });
    }
}

/// Öbür cihazın daha yeni öğelerini alır; aynı damgada iki cihaz da aynı
/// sonuca varsın diye metni büyük olan kazanır.
fn merge<T: Clone + PartialEq + Serialize>(state: &mut Section<T>, other: &Section<T>) {
    // Alan sırası iki dilde de aynı olsun diye alfabetik (serde_json::Value).
    let text = |v: &Option<T>| {
        v.as_ref()
            .and_then(|v| serde_json::to_value(v).ok())
            .map_or(String::new(), |v| v.to_string())
    };
    for (k, o) in other {
        let take = match state.get(k) {
            None => true,
            Some(s) => o.t > s.t || (o.t == s.t && o.v != s.v && text(&o.v) > text(&s.v)),
        };
        if take {
            state.insert(k.clone(), o.clone());
        }
    }
}

fn live<T: Clone>(state: &Section<T>) -> BTreeMap<String, T> {
    state
        .iter()
        .filter_map(|(k, s)| Some((k.clone(), s.v.clone()?)))
        .collect()
}

/// Bu masaüstünün saklananı (`telefon.json`).
#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
struct Saved {
    device: String,
    doc: Doc,
}

pub struct PhoneStore {
    path: PathBuf,
    saved: Mutex<Saved>,
    locked: Option<String>,
    /// İlk eşitleme yapıldı (bkz. [`phone_sync`]).
    ran: std::sync::atomic::AtomicBool,
}

impl PhoneStore {
    pub fn open(root: &Path) -> Self {
        let path = root.join("telefon.json");
        let loaded = crate::store::load_json::<Saved>(&path, "Telefon eşitleme dosyası");
        let mut saved = loaded.value;
        if saved.device.is_empty() {
            use std::hash::{BuildHasher, Hasher};
            let h = std::collections::hash_map::RandomState::new().build_hasher();
            saved.device = format!("{:016x}", h.finish());
        }
        PhoneStore {
            path,
            saved: Mutex::new(saved),
            locked: loaded.locked,
            ran: false.into(),
        }
    }

    fn write(&self, next: &Saved) -> Result<(), String> {
        if let Some(why) = &self.locked {
            return Err(why.clone());
        }
        let bytes = serde_json::to_vec(next).map_err(|e| e.to_string())?;
        crate::store::write_atomic(&self.path, &bytes).map_err(|e| e.to_string())
    }

    fn modes(&self) -> Vec<SharedMode> {
        let mut out: Vec<SharedMode> = live(&self.saved.lock().unwrap().doc.modes)
            .into_values()
            .collect();
        out.sort_by_key(|m| m.from);
        out
    }

    /// Kullanıcı `path` kaydının notlarını değiştirdi (`only_pins`: başka
    /// bilgisi değişmedi).
    pub fn pins_changed(&self, path: &str, old: &[Pin], new: &[Pin], only_pins: bool) {
        let Some(day) = day_of(Path::new(path)).filter(|_| old != new) else {
            return;
        };
        let mut saved = self.saved.lock().unwrap();
        let mut next = saved.clone();
        user_change(day, old, new, only_pins, &mut next.doc.notes, now_ms());
        match self.write(&next) {
            Ok(()) => *saved = next,
            Err(e) => eprintln!("Not değişikliği telefona iletilemedi: {e}"),
        }
    }

    /// Aralığın türünü değiştirir; `None`: düzeltme kalkar.
    fn set_mode(&self, from: i64, to: i64, mode: Option<Mode>, now: i64) -> Result<(), String> {
        let mut saved = self.saved.lock().unwrap();
        let mut next = saved.clone();
        let mut known = live(&next.doc.modes);
        known.retain(|_, m| {
            let common = m.to.min(to) - m.from.max(from);
            2 * common <= (m.to - m.from).min(to - from)
        });
        if let Some(mode) = mode {
            let m = SharedMode { from, to, mode };
            known.insert(m.key(), m);
        }
        stamp(&mut next.doc.modes, &known, now);
        self.write(&next)?;
        *saved = next;
        Ok(())
    }
}

/// Telefonun gün dosyasının günü: `GPXer-2026-12-23.gpx` → `2026-12-23`.
pub fn day_of(path: &Path) -> Option<&str> {
    let day = path
        .file_name()?
        .to_str()?
        .strip_prefix("GPXer-")?
        .strip_suffix(".gpx")?;
    let ok = day.len() == 10
        && day.bytes().enumerate().all(|(i, c)| match i {
            4 | 7 => c == b'-',
            _ => c.is_ascii_digit(),
        });
    ok.then_some(day)
}

fn head_has(path: &Path, text: &str) -> bool {
    let mut head = Vec::new();
    std::fs::File::open(path)
        .and_then(|f| f.take(400).read_to_end(&mut head))
        .is_ok()
        && String::from_utf8_lossy(&head).contains(text)
}

/// Dosyayı telefondaki GPXer mi yazdı.
pub fn by_phone(path: &Path) -> bool {
    head_has(path, "creator=\"GPXer Tracker\"")
}

/// Telefonun daha bitmemiş günü (ya da kütüphanedeki kopyası): birkaç
/// dakikada bir uzayan haliyle yeniden gelir.
pub fn is_open(path: &Path) -> bool {
    path.file_name()
        .and_then(|n| n.to_str())
        .is_some_and(|n| n.starts_with("GPXer-"))
        && head_has(path, "gpxer:open=\"1\"")
}

/// Telefonun dosyasının durduğu klasörler: izlenen klasörde ya da onun bir
/// altındaki klasörde.
fn exchange_dirs(folders: &[String]) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for f in folders {
        let root = Path::new(f);
        let subs = std::fs::read_dir(root)
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path());
        for d in std::iter::once(root.to_path_buf()).chain(subs) {
            let d = d.join(DIR);
            if d.join(PHONE_FILE).is_file() && !out.contains(&d) {
                out.push(d);
            }
        }
    }
    out
}

/// Öbür cihazların dosyalarını birleştirir, değiştiyse kendininkini yazar.
fn exchange(dir: &Path, device: &str, doc: &mut Doc) -> Result<(), String> {
    let own = dir.join(format!("masaustu-{device}.{EXT}"));
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir)
        .map_err(|e| e.to_string())?
        .flatten()
        .map(|e| e.path())
        .filter(|p| *p != own && p.extension().is_some_and(|e| e == EXT))
        .collect();
    files.sort();
    for f in files {
        // Yarım inmiş ya da daha yeni sürümün yazdığı dosya sonraya kalır.
        let Some(o) = std::fs::read(&f)
            .ok()
            .and_then(|b| serde_json::from_slice::<Doc>(&b).ok())
            .filter(|o| o.version <= VERSION)
        else {
            continue;
        };
        merge(&mut doc.places, &o.places);
        merge(&mut doc.notes, &o.notes);
        merge(&mut doc.modes, &o.modes);
    }
    doc.version = VERSION;
    doc.replaces = Some(true);
    doc.live = Some(true);
    let current = std::fs::read(&own)
        .ok()
        .and_then(|b| serde_json::from_slice::<Doc>(&b).ok());
    if current.as_ref() != Some(doc) {
        let bytes = serde_json::to_vec(doc).map_err(|e| e.to_string())?;
        crate::store::write_atomic(&own, &bytes)
            .map_err(|e| format!("Telefon klasörüne yazılamadı: {e}"))?;
    }
    Ok(())
}

/// Kaydın zamanlı notları, ortak anahtarlarıyla. Aynı noktaya konan ikinci
/// not kaybolmasın diye zamanı birer ms ileri alınır.
fn keyed(pins: &[Pin]) -> BTreeMap<String, (i64, &Pin)> {
    let mut out = BTreeMap::new();
    for p in pins {
        let Some(mut time) = p.time else { continue };
        while out.contains_key(&note_key(time, p.lat, p.lon)) {
            time += 1;
        }
        out.insert(note_key(time, p.lat, p.lon), (time, p));
    }
    out
}

fn shared(day: &str, time: i64, p: &Pin, old: Option<&SharedNote>) -> SharedNote {
    let mut n = SharedNote {
        day: day.to_owned(),
        time,
        lat: p.lat,
        lon: p.lon,
        text: p.text.clone(),
        audio: old.and_then(|o| o.audio.clone()),
    };
    if n.audio.is_some() && n.text == VOICE {
        n.text.clear();
    }
    if let Some(o) = old {
        (n.lat, n.lon, n.day) = (o.lat, o.lon, o.day.clone());
    }
    n
}

/// Kayıtta olup ortak listede hiç bilinmeyen notlar eklenir. Bilinen notta
/// (silinmiş olsa da) ortak liste geçerlidir: notun kayıtta bulunmaması ya da
/// eski haliyle bulunması (çöpten dönen kayıt, öbür bilgisayardan gelen
/// bilgiler) kullanıcının değişikliği demek değildir; onu [`PhoneStore::pins_changed`]
/// bildirir.
fn add_unknown(day: &str, pins: &[Pin], notes: &mut Section<SharedNote>, now: i64) {
    for (k, (time, p)) in keyed(pins) {
        notes.entry(k).or_insert_with(|| Stamped {
            v: Some(shared(day, time, p, None)),
            t: now,
        });
    }
}

/// Kullanıcının kayıt notlarındaki değişikliği ortak listeye işlenir.
fn user_change(
    day: &str,
    old: &[Pin],
    new: &[Pin],
    only_pins: bool,
    notes: &mut Section<SharedNote>,
    now: i64,
) {
    let (o, n) = (keyed(old), keyed(new));
    let mut changes = Vec::new();
    for (k, (time, p)) in &n {
        if o.get(k).is_none_or(|(_, q)| q.text != p.text) {
            changes.push((k, *time, *p));
        }
    }
    // Arayüzde notlar tek tek silinir. Başka bilgiler de değişmişse arayüz
    // notları henüz görmemiş olabilir: eksik not silinmiş sayılmaz.
    if only_pins && o.len() == n.len() + 1 {
        for k in o.keys().filter(|k| !n.contains_key(*k)) {
            let t = now.max(notes.get(k).map_or(0, |s| s.t + 1));
            notes.insert(k.clone(), Stamped { v: None, t });
        }
    }
    for (k, time, p) in changes {
        let was = notes.get(k).and_then(|s| s.v.clone());
        let v = shared(day, time, p, was.as_ref());
        let t = now.max(notes.get(k).map_or(0, |s| s.t + 1));
        notes.insert(k.clone(), Stamped { v: Some(v), t });
    }
}

/// Günün ortak notlarını kaydın notlarına işler (zamansız notlar kalır).
fn pins_with(day: &str, pins: &[Pin], doc: &Doc) -> Vec<Pin> {
    let mut out: Vec<Pin> = pins.iter().filter(|p| p.time.is_none()).cloned().collect();
    let mut dated: Vec<Pin> = live(&doc.notes)
        .into_values()
        .filter(|n| n.day == day)
        .map(|n| Pin {
            lat: n.lat,
            lon: n.lon,
            time: Some(n.time),
            text: if n.text.trim().is_empty() && n.audio.is_some() {
                VOICE.to_owned()
            } else {
                n.text
            },
        })
        .collect();
    dated.sort_by_key(|p| p.time);
    out.extend(dated);
    out
}

#[derive(Serialize, Default)]
#[serde(rename_all = "camelCase")]
pub(crate) struct PhoneReport {
    /// İzlenen klasörde telefonun dosyası var.
    found: bool,
    places: bool,
    notes: bool,
    modes: bool,
}

fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as i64)
}

/// Telefonla yer, not ve ulaşım türlerini eşitler; neyin değiştiğini döner.
#[tauri::command]
pub(crate) async fn phone_sync(app: AppHandle) -> Result<PhoneReport, String> {
    run_blocking(move || {
        let store = app.state::<PhoneStore>();
        let folders = app
            .state::<SettingsStore>()
            .current
            .lock()
            .unwrap()
            .watched_folders
            .clone();
        let dirs = exchange_dirs(&folders);
        if dirs.is_empty() {
            return Ok(PhoneReport::default());
        }
        let places = app.state::<PlacesStore>();
        let meta = app.state::<MetaStore>();
        if let Some(why) = [store.locked.as_deref(), places.problem(), meta.problem()]
            .into_iter()
            .flatten()
            .next()
        {
            return Err(why.to_owned());
        }
        let mut saved = store.saved.lock().unwrap();
        let mut next = saved.clone();
        let now = now_ms();
        // Dosyası kaybolmuş (bozulmuş) liste "hepsi silindi" demek değildir.
        let first = !store.ran.swap(true, std::sync::atomic::Ordering::Relaxed);

        let before_places = places.all();
        let mut known: BTreeMap<String, NamedPlace> = before_places
            .iter()
            .map(|p| (p.id.clone(), p.clone()))
            .collect();
        if first && places.fresh {
            for (k, v) in live(&next.doc.places) {
                known.entry(k).or_insert(v);
            }
        }
        stamp(&mut next.doc.places, &known, now);

        let records: Vec<(String, String)> = app
            .state::<Library>()
            .files()
            .into_iter()
            .filter_map(|p| Some((day_of(Path::new(&p))?.to_owned(), p)))
            .collect();
        let all_meta = meta.all();
        let pins = |path: &String| all_meta.get(path).map_or(&[][..], |m| &m.pins[..]);
        for (day, path) in &records {
            add_unknown(day, pins(path), &mut next.doc.notes, now);
        }

        let before_modes = live(&next.doc.modes);
        for d in &dirs {
            exchange(d, &next.device, &mut next.doc)?;
        }

        let mut report = PhoneReport {
            found: true,
            modes: live(&next.doc.modes) != before_modes,
            ..Default::default()
        };
        // Var olanların sırası korunur, yeniler sona eklenir.
        let mut merged = live(&next.doc.places);
        let mut list: Vec<NamedPlace> = before_places
            .iter()
            .filter_map(|p| merged.remove(&p.id))
            .collect();
        list.extend(merged.into_values());
        if list != before_places {
            // Bu sırada arayüzden değiştiyse sonraki eşitlemeye kalır.
            if places.all() != before_places {
                return Ok(report);
            }
            places.set(list).map_err(|e| e.to_string())?;
            report.places = true;
        }
        for (day, path) in &records {
            let old = pins(path);
            let new = pins_with(day, old, &next.doc);
            if new != old {
                meta.update(path, |m| {
                    // Bu sırada arayüzden değiştiyse sonraki eşitlemeye kalır.
                    if m.pins == old {
                        m.pins = new;
                        report.notes = true;
                    }
                })
                .map_err(|e| e.to_string())?;
            }
        }
        store.write(&next)?;
        *saved = next;
        Ok(report)
    })
    .await?
}

/// Elle verilen (telefonda ya da burada) ulaşım türleri.
#[tauri::command]
pub(crate) fn get_modes(store: tauri::State<'_, PhoneStore>) -> Vec<SharedMode> {
    store.modes()
}

#[tauri::command]
pub(crate) async fn set_mode(
    app: AppHandle,
    from: i64,
    to: i64,
    mode: Option<Mode>,
) -> Result<Vec<SharedMode>, String> {
    run_blocking(move || {
        let store = app.state::<PhoneStore>();
        store.set_mode(from, to, mode, now_ms())?;
        Ok(store.modes())
    })
    .await?
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("gpxer-phone-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    fn place(id: &str, name: &str) -> NamedPlace {
        NamedPlace {
            id: id.into(),
            name: name.into(),
            lat: 41.0,
            lon: 29.0,
            radius_m: 150.0,
            private: false,
        }
    }

    /// Telefonun yazdığı biçim (aynı metin Swift testinde de okunur).
    const PHONE: &str = r#"{"version":1,"places":{"ev":{"v":{"id":"ev","name":"Ev","lat":41,"lon":29,"radiusM":150,"private":true},"t":100},"eski":{"v":null,"t":90}},"notes":{"5000-4100000-2900000":{"v":{"day":"2026-01-02","time":5000,"lat":41,"lon":29,"text":"","audio":"a.m4a"},"t":100}},"modes":{"1000-2000":{"v":{"from":1000,"to":2000,"mode":"train"},"t":100}}}"#;

    #[test]
    fn two_way_exchange() {
        let root = temp("degis");
        let dir = root.join("Kayitlar").join(DIR);
        std::fs::create_dir_all(&dir).unwrap();
        let folders = [root.to_string_lossy().into_owned()];
        assert!(exchange_dirs(&folders).is_empty());
        std::fs::write(dir.join(PHONE_FILE), PHONE).unwrap();
        assert_eq!(exchange_dirs(&folders), std::slice::from_ref(&dir));

        let mut a = Doc::default();
        let known = BTreeMap::from([("is".to_owned(), place("is", "İş"))]);
        stamp(&mut a.places, &known, 50);
        exchange(&dir, "a", &mut a).unwrap();
        assert_eq!(live(&a.places).len(), 2);
        assert!(live(&a.places)["ev"].private);
        assert_eq!(live(&a.modes)["1000-2000"].mode, Mode::Train);

        // Sesli not haritada görünür; geri dönüşte metni boş, sesi yerindedir.
        let pins = pins_with("2026-01-02", &[], &a);
        assert_eq!(pins.len(), 1);
        assert_eq!(pins[0].text, VOICE);
        let before = a.notes.clone();
        add_unknown("2026-01-02", &pins, &mut a.notes, 999);
        assert_eq!(a.notes, before);
        assert!(pins_with("2026-01-03", &[], &a).is_empty());

        // İkinci bilgisayar birincinin öğelerini de alır; silme yayılır.
        let mut b = Doc::default();
        exchange(&dir, "b", &mut b).unwrap();
        assert_eq!(live(&b.places), live(&a.places));
        let mut left = live(&b.places);
        left.remove("ev");
        stamp(&mut b.places, &left, 60);
        exchange(&dir, "b", &mut b).unwrap();
        exchange(&dir, "a", &mut a).unwrap();
        assert_eq!(live(&a.places), known);
        // Saati geri kalmış cihazda da yeni değişiklik eskisini geçer.
        assert_eq!(a.places["ev"].t, 101);
        // Değişiklik yoksa dosya yeniden yazılmaz.
        let own = dir.join("masaustu-a.veri");
        let t = std::fs::metadata(&own).unwrap().modified().unwrap();
        std::thread::sleep(std::time::Duration::from_millis(20));
        exchange(&dir, "a", &mut a).unwrap();
        assert_eq!(std::fs::metadata(&own).unwrap().modified().unwrap(), t);
        // Bozuk dosya ötekileri durdurmaz.
        std::fs::write(dir.join(PHONE_FILE), "{yarım").unwrap();
        exchange(&dir, "a", &mut a).unwrap();
        assert_eq!(live(&a.places), known);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn modes_are_kept_and_replaced() {
        let root = temp("tur");
        let s = PhoneStore::open(&root);
        s.set_mode(0, 1000, Some(Mode::Train), 5).unwrap();
        s.set_mode(2000, 3000, Some(Mode::Ferry), 5).unwrap();
        // Büyük ölçüde örtüşen yeni düzeltme eskisinin yerine geçer.
        s.set_mode(10, 1010, Some(Mode::Bike), 6).unwrap();
        let again = PhoneStore::open(&root);
        assert_eq!(
            again.modes().iter().map(|m| m.mode).collect::<Vec<_>>(),
            [Mode::Bike, Mode::Ferry]
        );
        assert_eq!(
            again.saved.lock().unwrap().device,
            s.saved.lock().unwrap().device
        );
        again.set_mode(0, 1000, None, 7).unwrap();
        assert_eq!(again.modes().len(), 1);
        let _ = std::fs::remove_dir_all(&root);
    }

    fn pin(time: i64, text: &str) -> Pin {
        Pin {
            lat: 41.0,
            lon: 29.0,
            time: Some(time),
            text: text.into(),
        }
    }

    #[test]
    fn note_changes_come_only_from_the_user() {
        let day = "2026-01-02";
        let texts = |n: &Section<SharedNote>| {
            let d = Doc {
                notes: n.clone(),
                ..Default::default()
            };
            pins_with(day, &[], &d)
                .into_iter()
                .map(|p| p.text)
                .collect::<Vec<_>>()
        };
        // Aynı noktaya konan iki not da kalır.
        let mut n = Section::new();
        let two = [pin(5, "bir"), pin(5, "iki")];
        add_unknown(day, &two, &mut n, 100);
        assert_eq!(texts(&n), ["bir", "iki"]);
        user_change(
            day,
            &two,
            &[two[0].clone(), two[1].clone(), pin(5, "üç")],
            true,
            &mut n,
            110,
        );
        assert_eq!(texts(&n), ["bir", "iki", "üç"]);

        // Kullanıcının sildiği not silinir; çöpten eski haliyle dönen kayıt
        // onu geri getirmez.
        let mut n = Section::new();
        let old = [pin(5, "bir"), pin(9, "iki")];
        add_unknown(day, &old, &mut n, 100);
        user_change(day, &old, &old[1..], true, &mut n, 120);
        add_unknown(day, &old, &mut n, 200);
        assert_eq!(texts(&n), ["iki"]);
        // Kayıtta eksik olması ya da bayat bilgiyle etiket eklenmesi silme değildir.
        add_unknown(day, &[], &mut n, 210);
        user_change(day, &old[1..], &[], false, &mut n, 220);
        user_change(day, &old[1..], &[pin(30, "yeni")], true, &mut n, 230);
        assert_eq!(texts(&n), ["iki", "yeni"]);
        // Metin değişikliği damgayı ilerletir (saat geri kalsa da).
        let t = n[&note_key(9, 41.0, 29.0)].t;
        user_change(day, &old[1..], &[pin(9, "2")], true, &mut n, 1);
        assert_eq!(n[&note_key(9, 41.0, 29.0)].t, t + 1);
        assert_eq!(texts(&n), ["2", "yeni"]);
    }

    #[test]
    fn phone_day_files() {
        assert_eq!(
            day_of(Path::new("/a/GPXer-2026-12-23.gpx")),
            Some("2026-12-23")
        );
        assert_eq!(day_of(Path::new("GPXer-2026-12-23 (2).gpx")), None);
        assert_eq!(day_of(Path::new("GPXer-yedek-01.gpx")), None);
    }
}
