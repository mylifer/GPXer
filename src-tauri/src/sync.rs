//! Cihazlar arası eşitleme: kullanıcının seçtiği bulut klasörü (Drive, iCloud,
//! Dropbox, OneDrive…) üzerinden kayıtlar, kayıt bilgileri (etiket, not, tür),
//! adlandırılmış yerler, yer imleri ve etiket kuralları.
//!
//! Klasörde `GPXer-esitleme/kayitlar/` (GPX dosyaları) ve `durum.json` (her
//! öğenin son hali ve zamanı) bulunur; etiket kuralları `kurallar.json`dadır. Her cihaz son eşitlemedeki durumu
//! (`esitleme.json`) saklar; üç yönlü karşılaştırmayla hangi tarafın neyi
//! değiştirdiği bulunur. Veri kaybına karşı:
//! - Bir kayıt öbür cihazda yalnızca açık bir silme işareti varsa silinir;
//!   durum dosyasında görünmeyen (henüz eşitlenmemiş, çakışan) kayıtlar silinmez.
//! - Bulut istemcisinin henüz indirmediği dosyalar sonraki eşitlemeye kalır.
//! - Aynı adla iki cihazda farklı içerik oluşmuşsa ikisine de dokunulmaz,
//!   çakışma olarak bildirilir.
//! - Uzaktan gelen içerik yereldekinin yerine yazılmadan önce eskisi çöp
//!   kutusunda saklanır.
//! - Yerel veri dosyası okunamadıysa boş liste "hepsi silindi" sayılmaz
//!   ([`forget_lost`]); kayıtların çoğu birden kaybolduysa sorulur.
//! - Eski kopyasını yazan bir cihaz yeni değişiklikleri geri alamaz: her
//!   öğenin zamanı izlenir.

use crate::bookmarks::{Bookmark, BookmarkStore};
use crate::library::{Library, LoadResult};
use crate::meta::{FileMeta, MetaStore};
use crate::places::{NamedPlace, PlacesStore};
use crate::run_blocking;
use crate::settings::SettingsStore;
use crate::tagrules::{TagRule, TagRuleStore};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use tauri::{AppHandle, Manager};

/// Bu sürümün okuyabildiği en yeni durum biçimi. Eski sürümler bilmedikleri
/// alanları durumu yeniden yazarken atar; `FileMeta`, `NamedPlace` ya da
/// `Bookmark`'a eklenen alan kaybolmasın diye o alan kullanıldığında biçim
/// yükseltilir ([`needed_version`]) ve eski sürümler "önce güncelleyin" der.
/// 2: harita notları (`FileMeta::pins`).
const VERSION: u32 = 2;
pub(crate) const DIR: &str = "GPXer-esitleme";
const RECORDS: &str = "kayitlar";
const ATTACHMENTS: &str = "ekler";
const STATE: &str = "durum.json";
/// Etiket kuralları ayrı dosyada: kuralları tanımayan sürümler (0.9.46 ve
/// öncesi) `durum.json`u yeniden yazarken bilmedikleri bölümü atardı.
const RULES_FILE: &str = "kurallar.json";
const RULES_VERSION: u32 = 1;

/// Kayıt dışı bölümlerin adları.
pub(crate) const META: &str = "meta";
pub(crate) const PLACES: &str = "places";
pub(crate) const BOOKMARKS: &str = "bookmarks";
pub(crate) const JOURNAL: &str = "journal";
pub(crate) const RULES: &str = "rules";
/// `Base::times` içinde kayıtların bölümü.
const FILES: &str = "records";

/// Yereldeki kayıtların çoğu birden kaybolmuş: kullanıcı onaylamadan öbür
/// cihazlardan silinmez. Arayüz bu öneki tanıyıp sorar.
const MASS_DELETE: &str = "TOPLU_SILME:";
/// Bu sayıdan az kayıp sorulmaz.
const MASS_DELETE_MIN: usize = 5;

/// Kararlı 64 bit özet (FNV-1a): Rust sürümünden bağımsız, cihazlar arasında aynı.
pub(crate) fn fnv(bytes: &[u8]) -> String {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x0000_0100_0000_01b3);
    }
    format!("{h:016x}")
}

fn value_hash<T: Serialize>(v: &T) -> String {
    fnv(&serde_json::to_vec(v).unwrap_or_default())
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
struct RemoteRecord {
    hash: String,
    t: i64,
    #[serde(default)]
    deleted: bool,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
struct Stamped<T> {
    /// `None`: silindi.
    v: Option<T>,
    t: i64,
}

/// Klasördeki ortak durum.
#[derive(Serialize, Deserialize, Default, Debug)]
#[serde(default)]
struct Remote {
    version: u32,
    /// Ortak alanın kimliği: klasörün yolu değişse de aynı alan tanınır.
    id: String,
    records: BTreeMap<String, RemoteRecord>,
    meta: BTreeMap<String, Stamped<FileMeta>>,
    places: BTreeMap<String, Stamped<NamedPlace>>,
    bookmarks: BTreeMap<String, Stamped<Bookmark>>,
    journal: BTreeMap<String, Stamped<String>>,
}

/// Klasördeki etiket kuralları.
#[derive(Serialize, Deserialize, Default, Debug)]
#[serde(default)]
struct RemoteRules {
    version: u32,
    rules: BTreeMap<String, Stamped<TagRule>>,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
struct BaseRecord {
    hash: String,
    size: u64,
    mtime: i64,
    /// Yerelde bu adla duruyor mu. `false`: aynı içerik yerelde başka adla var
    /// (kopya); bu ad için ne çekilir ne silinir.
    present: bool,
}

/// Bu cihazın son eşitlemedeki durumu.
#[derive(Serialize, Deserialize, Default, Debug)]
#[serde(default)]
struct Base {
    /// Hangi klasörle eşitlendi (başka bir ortak alansa sıfırdan başlanır).
    folder: String,
    /// Ortak alanın kimliği (bkz. `Remote::id`).
    id: String,
    /// Bölüm → öğe → bilinen son değişikliğin zamanı. Uzaktaki daha eskiyse
    /// başka bir cihaz eski kopyasını yazmıştır.
    times: BTreeMap<String, BTreeMap<String, i64>>,
    records: BTreeMap<String, BaseRecord>,
    meta: BTreeMap<String, String>,
    places: BTreeMap<String, String>,
    bookmarks: BTreeMap<String, String>,
    journal: BTreeMap<String, String>,
    rules: BTreeMap<String, String>,
    last: i64,
}

/// Eklerin iki yönlü kopyası: `names` içinden bir tarafta olup öbüründe
/// olmayan her dosya kopyalanır (önce geçici adla, sonra yerine). Kopyalanan
/// sayı döner; kopyalanamayanlar sonraki eşitlemeye kalır.
fn sync_attachments(remote: &Path, local: &Path, names: &BTreeSet<String>) -> usize {
    let copy = |from: &Path, to: &Path| -> bool {
        let Some(dir) = to.parent() else { return false };
        let tmp = to.with_extension("gpxer-tmp");
        let ok = std::fs::create_dir_all(dir).is_ok()
            && std::fs::copy(from, &tmp).is_ok()
            && std::fs::rename(&tmp, to).is_ok();
        if !ok {
            let _ = std::fs::remove_file(&tmp);
        }
        ok
    };
    let mut n = 0;
    for name in names {
        let (Some(l), Some(r)) = (
            crate::attachments::path_in(local, name),
            crate::attachments::path_in(remote, name),
        ) else {
            continue;
        };
        match (l.is_file(), r.is_file()) {
            (true, false) if copy(&l, &r) => n += 1,
            (false, true) if copy(&r, &l) => n += 1,
            _ => {}
        }
    }
    n
}

/// Eşitleme sürerken burada değişen öğeler (eşitleme başındaki halinden
/// farklı olanlar) birleştirilmiş sonuçta şimdiki halleriyle kalır: uzun bir
/// eşitleme bu arada yazılan notu, yeri ya da yer imini ezmesin.
fn keep_local_edits<V: Clone + PartialEq>(
    merged: &mut BTreeMap<String, V>,
    before: &BTreeMap<String, V>,
    now: &BTreeMap<String, V>,
) {
    let keys: BTreeSet<&String> = now.keys().chain(before.keys()).collect();
    for k in keys {
        if now.get(k) != before.get(k) {
            match now.get(k) {
                Some(v) => merged.insert(k.clone(), v.clone()),
                None => merged.remove(k),
            };
        }
    }
}

/// Yerel kütüphaneye uygulanan işlemler (uygulamada [`Library`], testte klasör).
pub(crate) trait LocalRecords {
    /// Yereldeki kayıtlar: ad → (yol, boyut, değiştirilme zamanı).
    fn list(&self) -> BTreeMap<String, (PathBuf, u64, i64)>;
    /// Tek kaydın boyutu ve değiştirilme zamanı.
    fn stat(&self, name: &str) -> Option<(u64, i64)>;
    /// Yeni kayıt ekler; aynı içerik yerelde zaten varsa `false`.
    fn add(&mut self, name: &str, bytes: &[u8]) -> Result<bool, String>;
    /// Var olan kaydın içeriğini değiştirir.
    fn replace(&mut self, name: &str, bytes: &[u8]) -> Result<(), String>;
    /// Kaydı kaldırır (uygulamada çöp kutusuna).
    fn remove(&mut self, name: &str) -> Result<(), String>;
}

/// Kayıt dışı veriler (bilgiler, yerler, yer imleri) yerelde.
#[derive(Default, Debug, PartialEq)]
pub(crate) struct LocalData {
    /// Kayıt adı → bilgileri (yalnızca yereldeki kayıtlar).
    pub meta: BTreeMap<String, FileMeta>,
    pub places: BTreeMap<String, NamedPlace>,
    pub bookmarks: BTreeMap<String, Bookmark>,
    /// Günlük notları: gün → metin.
    pub journal: BTreeMap<String, String>,
    /// Etiket kuralları: kimlik → kural.
    pub rules: BTreeMap<String, TagRule>,
}

#[derive(Serialize, Default, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub(crate) struct SyncCounts {
    pub pushed: usize,
    pub pulled: usize,
    pub removed_local: usize,
    pub removed_remote: usize,
    pub conflicts: Vec<String>,
    /// İki cihazda da düzenlenmiş; buradaki hali gönderilen kayıtlar (öbür
    /// cihaz kendi halini çöp kutusunda saklar).
    pub kept_mine: Vec<String>,
    pub waiting: usize,
    pub meta_changed: bool,
    pub places_changed: bool,
    pub bookmarks_changed: bool,
    pub journal_changed: bool,
    pub rules_changed: bool,
    /// Cihazlar arasında kopyalanan ek (belge) sayısı.
    pub attachments_copied: usize,
}

fn read_json<T: DeserializeOwned + Default>(path: &Path) -> Result<T, String> {
    match std::fs::read(path) {
        Ok(b) => {
            serde_json::from_slice(&b).map_err(|e| format!("{} okunamadı: {e}", path.display()))
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(T::default()),
        Err(e) => Err(format!("{} okunamadı: {e}", path.display())),
    }
}

fn write_json<T: Serialize>(path: &Path, v: &T) -> Result<(), String> {
    let bytes = serde_json::to_vec_pretty(v).map_err(|e| e.to_string())?;
    crate::store::write_atomic(path, &bytes)
        .map_err(|e| format!("{} yazılamadı: {e}", path.display()))
}

/// Ad bir kayıt dosyası adı mı (klasör dışına çıkamaz).
fn safe_name(name: &str) -> bool {
    !name.is_empty()
        && !name.contains(['/', '\\', ':'])
        && name != "."
        && name != ".."
        && Path::new(name)
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("gpx"))
}

/// Durumdaki verinin gerektirdiği biçim sürümü.
fn needed_version(remote: &Remote) -> u32 {
    let pins = |m: &Stamped<FileMeta>| m.v.as_ref().is_some_and(|m| !m.pins.is_empty());
    if remote.meta.values().any(pins) {
        2
    } else {
        1
    }
}

/// Yeni değişikliğin zamanı: şimdi, ama bilinen her zamandan sonra (cihaz
/// saatleri farklı olsa da sonraki değişiklik eski sayılmaz).
fn next_time(now: i64, known: i64, remote: Option<i64>) -> i64 {
    now.max(known + 1).max(remote.map_or(0, |t| t + 1))
}

/// Açılışta dosyadan okunamayan bölümlerin eşitleme geçmişini siler: boş
/// yerel liste "hepsi silindi" değil "hiç eşitlenmemiş" sayılır ve veriler
/// ortak alandan geri gelir.
pub(crate) fn forget_lost(root: &Path, sections: &[(&str, bool)]) {
    let path = root.join("esitleme.json");
    let Ok(mut base) = read_json::<Base>(&path) else {
        return;
    };
    let mut changed = false;
    for (name, _) in sections.iter().filter(|(_, lost)| *lost) {
        let hashes = match *name {
            META => &mut base.meta,
            PLACES => &mut base.places,
            BOOKMARKS => &mut base.bookmarks,
            JOURNAL => &mut base.journal,
            RULES => &mut base.rules,
            _ => continue,
        };
        changed |= !hashes.is_empty() || base.times.contains_key(*name);
        hashes.clear();
        base.times.remove(*name);
    }
    if changed {
        if let Err(e) = write_json(&path, &base) {
            eprintln!("{e}");
        }
    }
}

/// Bilgi, yer ve yer imleri için üç yönlü birleştirme. Yerel değişiklik ve
/// uzaktaki değişiklik çakışırsa yerel kazanır; `remote_wins(yerel, uzak)`
/// doğruysa uzaktaki (yerel `None`: burada silinmiş).
/// `times`: öğelerin bilinen son değişiklik zamanları; uzaktaki daha eskiyse
/// (başka cihaz eski kopyasını yazmış) yereldeki yeniden gönderilir.
/// `applicable`: uzaktaki öğe yerelde uygulanabilir mi (bilgiler için kayıt yerelde var mı).
fn merge_values<T: Serialize + Clone>(
    local: &mut BTreeMap<String, T>,
    base: &mut BTreeMap<String, String>,
    remote: &mut BTreeMap<String, Stamped<T>>,
    times: &mut BTreeMap<String, i64>,
    now: i64,
    applicable: impl Fn(&str) -> bool,
    remote_wins: impl Fn(Option<&T>, &T) -> bool,
) -> (bool, bool) {
    let keys: BTreeSet<String> = local
        .keys()
        .chain(base.keys())
        .chain(remote.keys())
        .cloned()
        .collect();
    let (mut local_changed, mut remote_changed) = (false, false);
    for k in keys {
        let lh = local.get(&k).map(value_hash);
        let bh = base.get(&k).cloned();
        let r = remote.get(&k);
        let rh = r.and_then(|r| r.v.as_ref().map(value_hash));
        let l_changed = lh != bh;
        // Uzakta hiç olmayan öğe "değişmedi" sayılır (silme değil).
        let r_changed = r.is_some() && rh != bh;
        let known = times.get(&k).copied().unwrap_or(0);
        let rt = r.map(|r| r.t);
        let next = next_time(now, known, rt);
        let stale = r_changed && rt.is_some_and(|t| t < known);
        let yields = l_changed
            && r_changed
            && !stale
            && lh != rh
            && r.and_then(|r| r.v.as_ref())
                .is_some_and(|v| remote_wins(local.get(&k), v));
        if (l_changed || stale) && !yields {
            if lh == rh && r.is_some() {
                // İki taraf aynı sonuca varmış.
                times.insert(k.clone(), known.max(rt.unwrap_or(0)));
            } else {
                times.insert(k.clone(), next);
                remote.insert(
                    k.clone(),
                    Stamped {
                        v: local.get(&k).cloned(),
                        t: next,
                    },
                );
                remote_changed = true;
            }
            match lh {
                Some(h) => base.insert(k, h),
                None => base.remove(&k),
            };
        } else if r_changed {
            if !applicable(&k) {
                continue;
            }
            match r.and_then(|r| r.v.clone()) {
                Some(v) => {
                    local.insert(k.clone(), v);
                }
                None => {
                    local.remove(&k);
                }
            }
            local_changed = true;
            times.insert(k.clone(), rt.unwrap_or(0));
            match rh {
                Some(h) => base.insert(k, h),
                None => base.remove(&k),
            };
        } else if r.is_none() && lh.is_some() {
            // Uzakta kaybolmuş (durum dosyası başka cihazca ezilmiş): yeniden yaz.
            times.insert(k.clone(), next);
            remote.insert(
                k.clone(),
                Stamped {
                    v: local.get(&k).cloned(),
                    t: next,
                },
            );
            remote_changed = true;
        } else if let Some(t) = rt {
            times.insert(k, known.max(t));
        }
    }
    (local_changed, remote_changed)
}

/// Çekilen kaydı bu cihazın durumuna yazar (yereldeki boyut ve zamanla).
fn record_base(local: &dyn LocalRecords, base: &mut Base, name: &str, hash: &str, present: bool) {
    let (size, mtime) = local.stat(name).unwrap_or((0, 0));
    base.records.insert(
        name.to_owned(),
        BaseRecord {
            hash: hash.to_owned(),
            size,
            mtime,
            present,
        },
    );
}

/// Eşitlemenin çekirdeği: `root` klasördeki ortak alan, `base_path` bu cihazın
/// durumu. Bu cihazın yeni durumu döner; `data` kalıcı olarak yazıldıktan
/// sonra kaydedilmelidir (önce kaydedilirse yarıda kesilen eşitlemede eski
/// yerel bilgi "düzenleme" sayılıp uzaktakini ezerdi).
/// `allow_mass`: kayıtların çoğunun silinmesi onaylandı.
fn sync_core(
    root: &Path,
    base_path: &Path,
    local: &mut dyn LocalRecords,
    data: &mut LocalData,
    now: i64,
    allow_mass: bool,
) -> Result<(SyncCounts, Base), String> {
    let rec_dir = root.join(RECORDS);
    std::fs::create_dir_all(&rec_dir)
        .map_err(|e| format!("Eşitleme klasörü oluşturulamadı: {e}"))?;
    let state_path = root.join(STATE);
    let mut remote: Remote = read_json(&state_path)?;
    let rules_path = root.join(RULES_FILE);
    let mut remote_rules: RemoteRules = read_json(&rules_path)?;
    if remote.version > VERSION || remote_rules.version > RULES_VERSION {
        return Err(
            "Eşitleme klasörü GPXer'in daha yeni bir sürümüyle oluşturulmuş; önce güncelleyin"
                .into(),
        );
    }
    let mut base: Base = read_json(base_path)?;
    let mut remote_changed = false;
    let folder = root.to_string_lossy().into_owned();
    let same_area = !base.id.is_empty() && base.id == remote.id;
    if base.folder != folder && !same_area {
        // Başka bir klasörle eşitleniyordu: geçmiş geçersiz (silme yapılmaz).
        base = Base::default();
    }
    base.folder = folder;
    if remote.id.is_empty() {
        // Yeni alan ya da kimliği tanımayan eski bir sürüm durumu yeniden yazmış.
        remote.id = if base.id.is_empty() {
            fnv(format!("{now}-{}-{}", std::process::id(), base_path.display()).as_bytes())
        } else {
            base.id.clone()
        };
        remote_changed = true;
    }
    base.id = remote.id.clone();
    let mut times = base.times.remove(FILES).unwrap_or_default();
    let mut revived: Vec<String> = Vec::new();
    let mut c = SyncCounts::default();

    // ---------- Kayıtlar ----------
    let mut files = local.list();
    // Telefonun süren günü bitene dek gönderilmez: öbür bilgisayar onu telefondan
    // başka bir uzunlukta almış olabilir, iki hali çakışırdı.
    files.retain(|n, (p, ..)| {
        base.records.get(n).is_some_and(|b| b.present) || !crate::phone::is_open(p)
    });
    // Kütüphane klasörü uygulama dışında boşaltılmış ya da taşınmış olabilir.
    let expected = base.records.values().filter(|b| b.present).count();
    let lost = base
        .records
        .iter()
        .filter(|(n, b)| b.present && !files.contains_key(*n))
        .count();
    if !allow_mass && lost >= MASS_DELETE_MIN && lost * 2 > expected {
        return Err(format!("{MASS_DELETE}{lost}"));
    }
    let hash_of = |name: &str, path: &Path, size: u64, mtime: i64, base: &Base| -> Option<String> {
        match base.records.get(name) {
            Some(b) if b.present && b.size == size && b.mtime == mtime => Some(b.hash.clone()),
            _ => std::fs::read(path).ok().map(|b| fnv(&b)),
        }
    };
    let names: BTreeSet<String> = files
        .keys()
        .chain(base.records.keys())
        .chain(remote.records.keys())
        .cloned()
        .collect();
    let remote_file = |name: &str| rec_dir.join(name);
    for name in names {
        if !safe_name(&name) {
            continue;
        }
        let l = files.get(&name).and_then(|(p, size, mtime)| {
            hash_of(&name, p, *size, *mtime, &base).map(|h| (h, *size, *mtime, p.clone()))
        });
        // Dosya burada var ama okunamıyor (başka program kilitlemiş): silinmiş
        // sayılmaz; bir sonraki eşitlemeye bırakılır.
        if l.is_none() && files.contains_key(&name) {
            c.waiting += 1;
            continue;
        }
        let b = base.records.get(&name).cloned();
        let r = remote.records.get(&name).cloned();
        let r_live = r.as_ref().filter(|r| !r.deleted);
        let known = times.get(&name).copied().unwrap_or(0);
        let next = next_time(now, known, r.as_ref().map(|r| r.t));
        // Uzaktaki durum bizim bildiğimizden eski (başka cihaz eski kopyasını yazmış).
        let stale = r.as_ref().is_some_and(|r| r.t < known);
        times.insert(name.clone(), known.max(r.as_ref().map_or(0, |r| r.t)));
        let push = |c: &mut SyncCounts,
                    remote: &mut Remote,
                    times: &mut BTreeMap<String, i64>,
                    path: &Path,
                    hash: &str|
         -> Result<(), String> {
            let bytes = std::fs::read(path).map_err(|e| e.to_string())?;
            crate::store::write_atomic(&remote_file(&name), &bytes)
                .map_err(|e| format!("{name} gönderilemedi: {e}"))?;
            remote.records.insert(
                name.clone(),
                RemoteRecord {
                    hash: hash.to_owned(),
                    t: next,
                    deleted: false,
                },
            );
            times.insert(name.clone(), next);
            c.pushed += 1;
            Ok(())
        };
        // Uzaktaki dosya: indirilmemişse ya da içeriği durumla uyuşmuyorsa (yazılıyor) bekle.
        let fetch = |r: &RemoteRecord| -> Option<Vec<u8>> {
            let bytes = std::fs::read(remote_file(&name)).ok()?;
            (fnv(&bytes) == r.hash).then_some(bytes)
        };
        match (l, b.filter(|b| b.present)) {
            (Some((lh, size, mtime, path)), None) => {
                // Yerelde yeni (ya da önceden kopya sayılan ad şimdi yerelde var).
                match r_live {
                    Some(r) if r.hash == lh => {}
                    Some(_) => {
                        c.conflicts.push(name.clone());
                        continue;
                    }
                    None => push(&mut c, &mut remote, &mut times, &path, &lh)?,
                }
                base.records.insert(
                    name.clone(),
                    BaseRecord {
                        hash: lh,
                        size,
                        mtime,
                        present: true,
                    },
                );
            }
            (Some((lh, size, mtime, path)), Some(b)) => {
                let changed = lh != b.hash;
                match r.as_ref() {
                    // Eski kopya: yereldeki yeniden gönderilir.
                    Some(r) if stale && r.hash != lh => {
                        push(&mut c, &mut remote, &mut times, &path, &lh)?;
                    }
                    Some(r) if stale && r.deleted => {
                        push(&mut c, &mut remote, &mut times, &path, &lh)?;
                    }
                    // Öbür cihaz bu içeriği sildi; burada değişmemiş: sil.
                    Some(r) if r.deleted && !changed && r.hash == b.hash => {
                        local.remove(&name)?;
                        base.records.remove(&name);
                        c.removed_local += 1;
                        continue;
                    }
                    Some(r) if !r.deleted && r.hash != b.hash && !changed => {
                        // Uzakta düzenlenmiş, burada değişmemiş: çek.
                        let Some(bytes) = fetch(r) else {
                            c.waiting += 1;
                            continue;
                        };
                        local.replace(&name, &bytes)?;
                        c.pulled += 1;
                        let hash = r.hash.clone();
                        record_base(&*local, &mut base, &name, &hash, true);
                        continue;
                    }
                    Some(r) if !r.deleted && r.hash == lh => {}
                    Some(r) if !r.deleted && r.hash != b.hash && changed => {
                        // İki tarafta da değişmiş: bu cihazdaki kazanır.
                        c.kept_mine.push(name.clone());
                        push(&mut c, &mut remote, &mut times, &path, &lh)?;
                    }
                    _ if changed || r_live.is_none() => {
                        push(&mut c, &mut remote, &mut times, &path, &lh)?;
                    }
                    _ => {}
                }
                base.records.insert(
                    name.clone(),
                    BaseRecord {
                        hash: lh,
                        size,
                        mtime,
                        present: true,
                    },
                );
            }
            (None, Some(b)) => {
                // Burada silinmiş.
                match r_live {
                    Some(r) if r.hash == b.hash => {
                        let _ = std::fs::remove_file(remote_file(&name));
                        remote.records.insert(
                            name.clone(),
                            RemoteRecord {
                                hash: b.hash.clone(),
                                t: next,
                                deleted: true,
                            },
                        );
                        times.insert(name.clone(), next);
                        c.removed_remote += 1;
                        base.records.remove(&name);
                    }
                    Some(r) => {
                        // Öbür cihazda düzenlenmiş: düzenleme silmeye üstün, geri gelir.
                        let Some(bytes) = fetch(r) else {
                            c.waiting += 1;
                            continue;
                        };
                        let added = local.add(&name, &bytes)?;
                        c.pulled += added as usize;
                        let hash = r.hash.clone();
                        record_base(&*local, &mut base, &name, &hash, added);
                        revived.push(name.clone());
                    }
                    None => {
                        base.records.remove(&name);
                    }
                }
            }
            (None, None) => {
                // Yerelde yok; daha önce görülmemiş ya da kopya sayılmış.
                let b = base.records.get(&name).cloned();
                match r_live {
                    Some(r) if b.as_ref().is_some_and(|b| b.hash == r.hash) => {}
                    Some(r) => {
                        let Some(bytes) = fetch(r) else {
                            c.waiting += 1;
                            continue;
                        };
                        let added = local.add(&name, &bytes)?;
                        c.pulled += added as usize;
                        let hash = r.hash.clone();
                        record_base(&*local, &mut base, &name, &hash, added);
                    }
                    None => {
                        base.records.remove(&name);
                    }
                }
            }
        }
    }

    times.retain(|n, _| remote.records.contains_key(n));
    base.times.insert(FILES.into(), times);

    // ---------- Bilgiler, yerler, yer imleri ----------
    // Geri gelen kaydın bilgileri de geri gelir: burada silinirken giden
    // bilgiler "bilgisi silindi" sayılmaz.
    for n in &revived {
        base.meta.remove(n);
        if let Some(t) = base.times.get_mut(META) {
            t.remove(n);
        }
    }
    let present: BTreeSet<String> = local.list().into_keys().collect();
    let (lc, rc) = merge_values(
        &mut data.meta,
        &mut base.meta,
        &mut remote.meta,
        base.times.entry(META.into()).or_default(),
        now,
        |k| present.contains(k),
        |_, _| false,
    );
    c.meta_changed = lc;
    remote_changed |= rc;
    let (lc, rc) = merge_values(
        &mut data.places,
        &mut base.places,
        &mut remote.places,
        base.times.entry(PLACES.into()).or_default(),
        now,
        |_| true,
        |_, _| false,
    );
    c.places_changed = lc;
    remote_changed |= rc;
    let (lc, rc) = merge_values(
        &mut data.bookmarks,
        &mut base.bookmarks,
        &mut remote.bookmarks,
        base.times.entry(BOOKMARKS.into()).or_default(),
        now,
        |_| true,
        |_, _| false,
    );
    c.bookmarks_changed = lc;
    remote_changed |= rc;
    let (lc, rc) = merge_values(
        &mut data.journal,
        &mut base.journal,
        &mut remote.journal,
        base.times.entry(JOURNAL.into()).or_default(),
        now,
        |_| true,
        |_, _| false,
    );
    c.journal_changed = lc;
    remote_changed |= rc;
    // Kural iki cihazda da değiştiyse son düzenlenen geçerli olur; düzenleme
    // silmeye üstündür.
    let (lc, rules_remote_changed) = merge_values(
        &mut data.rules,
        &mut base.rules,
        &mut remote_rules.rules,
        base.times.entry(RULES.into()).or_default(),
        now,
        |_| true,
        |mine, theirs| mine.is_none_or(|m| theirs.updated > m.updated),
    );
    c.rules_changed = lc;
    if lc {
        // Atılan kopya sonraki eşitlemede "silindi" olarak bildirilir.
        crate::tagrules::drop_duplicates(&mut data.rules);
    }

    remote.version = remote.version.max(needed_version(&remote));
    if remote_changed || c.pushed > 0 || c.removed_remote > 0 || !state_path.exists() {
        write_json(&state_path, &remote)?;
    }
    if rules_remote_changed {
        remote_rules.version = RULES_VERSION;
        write_json(&rules_path, &remote_rules)?;
    }
    base.last = now;
    Ok((c, base))
}

/// Dosyanın boyutu ve değiştirilme zamanı (ms).
pub(crate) fn file_stat(path: &Path) -> Option<(u64, i64)> {
    let meta = std::fs::metadata(path).ok()?;
    let mtime = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map_or(0, |d| d.as_millis() as i64);
    Some((meta.len(), mtime))
}

// ---------- Uygulama tarafı ----------

/// Kütüphane üzerinde kayıt işlemleri; eklenen/değişen/kaldırılan kayıtlar arayüze bildirilir.
struct AppRecords<'a> {
    app: &'a AppHandle,
    added: Vec<LoadResult>,
    updated: Vec<LoadResult>,
    removed: Vec<String>,
}

impl AppRecords<'_> {
    fn library(&self) -> tauri::State<'_, Library> {
        self.app.state::<Library>()
    }
    fn load(&self, path: &Path) -> LoadResult {
        let cfg = self.app.state::<SettingsStore>().stats();
        let p = path.to_string_lossy().into_owned();
        let chosen = self.app.state::<MetaStore>().activity(&p);
        self.library().load(p, &cfg, chosen)
    }
}

impl LocalRecords for AppRecords<'_> {
    fn list(&self) -> BTreeMap<String, (PathBuf, u64, i64)> {
        self.library()
            .files()
            .into_iter()
            .filter_map(|p| {
                let path = PathBuf::from(&p);
                let (size, mtime) = file_stat(&path)?;
                Some((
                    path.file_name()?.to_string_lossy().into_owned(),
                    (path, size, mtime),
                ))
            })
            .collect()
    }

    fn stat(&self, name: &str) -> Option<(u64, i64)> {
        file_stat(&self.library().dir.join(name))
    }

    fn add(&mut self, name: &str, bytes: &[u8]) -> Result<bool, String> {
        let path = self.library().dir.join(name);
        if path.exists() {
            return Ok(false);
        }
        crate::store::write_atomic(&path, bytes).map_err(|e| format!("{name} alınamadı: {e}"))?;
        match self.load(&path) {
            r @ LoadResult::Ok { .. } => {
                self.added.push(r);
                Ok(true)
            }
            _ => {
                // Aynı içerik başka adla var (ya da okunamadı): eklenmez.
                let _ = std::fs::remove_file(&path);
                Ok(false)
            }
        }
    }

    fn replace(&mut self, name: &str, bytes: &[u8]) -> Result<(), String> {
        let path = self.library().dir.join(name);
        let p = path.to_string_lossy().into_owned();
        // Buradaki hal çöp kutusunda saklanır: iki cihazda ayrı ayrı oluşmuş
        // ya da düzenlenmiş bir kayıt geri alınabilsin.
        let kept = self.library().keep_previous(&p)?;
        crate::store::write_atomic(&path, bytes).map_err(|e| {
            let _ = std::fs::remove_file(&kept);
            format!("{name} güncellenemedi: {e}")
        })?;
        self.library().content_changed(&p);
        let r = self.load(&path);
        self.updated.push(r);
        Ok(())
    }

    fn remove(&mut self, name: &str) -> Result<(), String> {
        let p = self.library().dir.join(name).to_string_lossy().into_owned();
        // Bilgiler (etiket, not, ekler) çöpteki yola taşınır: aynı adla sonra
        // gelen başka bir kayda geçmesin (Dosya → Sil ile aynı).
        let items = self.library().trash(std::slice::from_ref(&p))?;
        let meta = self.app.state::<crate::meta::MetaStore>();
        for it in &items {
            meta.rename(&it.original, &it.trashed);
        }
        self.app
            .state::<crate::health::Health>()
            .forget(std::slice::from_ref(&p));
        self.removed.push(p);
        Ok(())
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct SyncReport {
    #[serde(flatten)]
    counts: SyncCounts,
    /// Bu eşitlemede eklenen ve içeriği değişen kayıtlar (arayüz listeye alır).
    added: Vec<LoadResult>,
    updated: Vec<LoadResult>,
    /// Çöp kutusuna taşınan kayıtlar.
    removed: Vec<String>,
    at: i64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct SyncInfo {
    folder: Option<String>,
    last: Option<i64>,
}

fn rule_map(list: Vec<TagRule>) -> BTreeMap<String, TagRule> {
    list.into_iter().map(|r| (r.id.clone(), r)).collect()
}

fn base_path(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(app
        .path()
        .app_data_dir()
        .map_err(|e| e.to_string())?
        .join("esitleme.json"))
}

/// Eşitleme klasörü ve son eşitleme zamanı.
#[tauri::command]
pub(crate) fn sync_info(app: AppHandle) -> SyncInfo {
    let folder = app
        .state::<SettingsStore>()
        .current
        .lock()
        .unwrap()
        .sync_folder
        .clone();
    let last = base_path(&app)
        .ok()
        .and_then(|p| read_json::<Base>(&p).ok())
        .filter(|b| b.last > 0)
        .map(|b| b.last);
    SyncInfo { folder, last }
}

/// Seçili klasörle şimdi eşitler. `allow_mass`: kayıtların çoğunun burada
/// bulunmaması bilerek (silmeler öbür cihazlara bildirilsin).
#[tauri::command]
pub(crate) async fn sync_now(
    app: AppHandle,
    allow_mass: Option<bool>,
) -> Result<SyncReport, String> {
    static RUNNING: Mutex<()> = Mutex::new(());
    run_blocking(move || {
        let Ok(_one) = RUNNING.try_lock() else {
            return Err("Eşitleme zaten sürüyor".into());
        };
        let folder = app
            .state::<SettingsStore>()
            .current
            .lock()
            .unwrap()
            .sync_folder
            .clone()
            .ok_or("Eşitleme klasörü seçilmemiş (Ayarlar → GPXer klasörü)")?;
        if !Path::new(&folder).is_dir() {
            return Err(format!("Eşitleme klasörü bulunamadı: {folder}"));
        }
        let root = Path::new(&folder).join(DIR);
        let library_dir = app.state::<Library>().dir.clone();
        // Okunamayan klasör ya da veri dosyası boş sayılmaz.
        std::fs::read_dir(&library_dir).map_err(|e| format!("Kütüphane klasörü okunamadı: {e}"))?;
        if let Some(why) = [
            app.state::<MetaStore>().problem(),
            app.state::<PlacesStore>().problem(),
            app.state::<BookmarkStore>().problem(),
            app.state::<crate::journal::JournalStore>().problem(),
            app.state::<TagRuleStore>().problem(),
        ]
        .into_iter()
        .flatten()
        .next()
        {
            return Err(format!("Eşitleme yapılmadı. {why}"));
        }
        // Yereldeki bilgiler kayıt adına göre.
        let meta_all = app.state::<MetaStore>().all();
        let mut data = LocalData {
            meta: meta_all
                .iter()
                .filter(|(p, _)| Path::new(p).parent() == Some(library_dir.as_path()))
                .filter_map(|(p, m)| {
                    Some((
                        Path::new(p).file_name()?.to_string_lossy().into_owned(),
                        m.clone(),
                    ))
                })
                .collect(),
            places: app
                .state::<PlacesStore>()
                .all()
                .into_iter()
                .map(|p| (p.id.clone(), p))
                .collect(),
            bookmarks: app
                .state::<BookmarkStore>()
                .all()
                .into_iter()
                .map(|b| (b.id.clone(), b))
                .collect(),
            journal: app.state::<crate::journal::JournalStore>().all(),
            rules: rule_map(app.state::<TagRuleStore>().all()),
        };
        let before_meta = data.meta.clone();
        let before_places = data.places.clone();
        let before_bookmarks = data.bookmarks.clone();
        let before_journal = data.journal.clone();
        let before_rules = data.rules.clone();
        let mut records = AppRecords {
            app: &app,
            added: Vec::new(),
            updated: Vec::new(),
            removed: Vec::new(),
        };
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_millis() as i64);
        let base_file = base_path(&app)?;
        let (counts, base) = sync_core(
            &root,
            &base_file,
            &mut records,
            &mut data,
            now,
            allow_mass.unwrap_or(false),
        )?;
        let (added, updated, removed) = (records.added, records.updated, records.removed);
        let _ = app.state::<Library>().flush_cache();
        if counts.meta_changed {
            // Eşitleme sürerken burada düzenlenen kayıt bilgileri ezilmez.
            let meta_now = app.state::<MetaStore>().all();
            let edited = |name: &str| {
                let p = library_dir.join(name).to_string_lossy().into_owned();
                meta_now.get(&p) != before_meta.get(name)
            };
            data.meta.retain(|name, _| !edited(name));
            let mut items: HashMap<String, FileMeta> = HashMap::new();
            for (name, m) in &data.meta {
                if before_meta.get(name) != Some(m) {
                    items.insert(
                        library_dir.join(name).to_string_lossy().into_owned(),
                        m.clone(),
                    );
                }
            }
            for name in before_meta
                .keys()
                .filter(|n| !data.meta.contains_key(*n) && !edited(n))
            {
                items.insert(
                    library_dir.join(name).to_string_lossy().into_owned(),
                    FileMeta::default(),
                );
            }
            app.state::<MetaStore>()
                .set_many(items.into_iter().collect())
                .map_err(|e| format!("Kayıt bilgileri yazılamadı: {e}"))?;
        }
        if counts.places_changed {
            let now: BTreeMap<String, NamedPlace> = app
                .state::<PlacesStore>()
                .all()
                .into_iter()
                .map(|p| (p.id.clone(), p))
                .collect();
            keep_local_edits(&mut data.places, &before_places, &now);
            app.state::<PlacesStore>()
                .set(data.places.into_values().collect())
                .map_err(|e| format!("Yerler yazılamadı: {e}"))?;
        }
        if counts.bookmarks_changed {
            let now: BTreeMap<String, Bookmark> = app
                .state::<BookmarkStore>()
                .all()
                .into_iter()
                .map(|b| (b.id.clone(), b))
                .collect();
            keep_local_edits(&mut data.bookmarks, &before_bookmarks, &now);
            let mut list: Vec<Bookmark> = data.bookmarks.into_values().collect();
            list.sort_by_key(|b| b.created);
            app.state::<BookmarkStore>()
                .set(list)
                .map_err(|e| format!("Yer imleri yazılamadı: {e}"))?;
        }
        if counts.journal_changed {
            // Eşitleme sürerken yazılan notlar ezilmez.
            let store = app.state::<crate::journal::JournalStore>();
            let mut merged = data.journal;
            keep_local_edits(&mut merged, &before_journal, &store.all());
            store
                .set_all(merged)
                .map_err(|e| format!("Günlük yazılamadı: {e}"))?;
        }
        if counts.rules_changed {
            let mut merged = data.rules;
            app.state::<TagRuleStore>()
                .edit(|list| {
                    let now = rule_map(std::mem::take(list));
                    keep_local_edits(&mut merged, &before_rules, &now);
                    list.extend(merged.into_values());
                })
                .map_err(|e| format!("Etiket kuralları yazılamadı: {e}"))?;
        }
        // Yerel veriler yazıldı: bu cihazın durumu ancak şimdi ilerler.
        write_json(&base_file, &base)?;
        // Ekler: kayıt bilgilerinin andığı belgeler, eksik olan tarafa kopyalanır.
        // Adları zaman damgalı ve değişmez olduğundan çakışma yoktur.
        let mut counts = counts;
        let names: BTreeSet<String> = app
            .state::<MetaStore>()
            .all()
            .into_values()
            .flat_map(|m| m.attachments)
            .collect();
        counts.attachments_copied = sync_attachments(
            &root.join(ATTACHMENTS),
            &app.state::<crate::attachments::Attachments>().0,
            &names,
        );
        Ok(SyncReport {
            counts,
            added,
            updated,
            removed,
            at: now,
        })
    })
    .await?
}

#[cfg(test)]
mod tests;
