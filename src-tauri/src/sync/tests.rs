use super::*;

/// Testte "kütüphane": bir klasör; aynı içerik ikinci kez eklenmez.
struct Dir(PathBuf);

impl LocalRecords for Dir {
    fn list(&self) -> BTreeMap<String, (PathBuf, u64, i64)> {
        std::fs::read_dir(&self.0)
            .unwrap()
            .flatten()
            .filter_map(|e| {
                let p = e.path();
                let (s, m) = file_stat(&p)?;
                Some((p.file_name()?.to_string_lossy().into_owned(), (p, s, m)))
            })
            .collect()
    }
    fn stat(&self, name: &str) -> Option<(u64, i64)> {
        file_stat(&self.0.join(name))
    }
    fn add(&mut self, name: &str, bytes: &[u8]) -> Result<bool, String> {
        if self
            .list()
            .values()
            .any(|(p, _, _)| std::fs::read(p).unwrap() == bytes)
        {
            return Ok(false);
        }
        std::fs::write(self.0.join(name), bytes).map_err(|e| e.to_string())?;
        Ok(true)
    }
    fn replace(&mut self, name: &str, bytes: &[u8]) -> Result<(), String> {
        std::fs::write(self.0.join(name), bytes).map_err(|e| e.to_string())
    }
    fn remove(&mut self, name: &str) -> Result<(), String> {
        std::fs::remove_file(self.0.join(name)).map_err(|e| e.to_string())
    }
}

/// Bir cihaz: kütüphane klasörü, durum dosyası ve kayıt dışı veriler.
struct Device {
    lib: Dir,
    base: PathBuf,
    data: LocalData,
}

impl Device {
    fn new(root: &Path, name: &str) -> Self {
        let lib = root.join(name);
        std::fs::create_dir_all(&lib).unwrap();
        Device {
            lib: Dir(lib),
            base: root.join(format!("{name}-esitleme.json")),
            data: LocalData::default(),
        }
    }
    fn sync(&mut self, cloud: &Path, now: i64) -> SyncCounts {
        self.try_sync(cloud, now, false).unwrap()
    }
    fn try_sync(&mut self, cloud: &Path, now: i64, mass: bool) -> Result<SyncCounts, String> {
        let (c, base) = sync_core(cloud, &self.base, &mut self.lib, &mut self.data, now, mass)?;
        write_json(&self.base, &base)?;
        Ok(c)
    }
    fn write(&self, name: &str, text: &str) {
        std::fs::write(self.lib.0.join(name), text).unwrap();
    }
    fn read(&self, name: &str) -> Option<String> {
        std::fs::read_to_string(self.lib.0.join(name)).ok()
    }
    fn names(&self) -> Vec<String> {
        self.lib.list().into_keys().collect()
    }
}

fn setup(tag: &str) -> (PathBuf, PathBuf, Device, Device) {
    let root = std::env::temp_dir().join(format!("gpxer-sync-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    let cloud = root.join("bulut").join(DIR);
    let a = Device::new(&root, "a");
    let b = Device::new(&root, "b");
    (root, cloud, a, b)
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

/// Telefonun süren günü gönderilmez; iki bilgisayarda farklı uzunlukta olması
/// çakışma sayılmaz. Bitince bir kez gönderilir.
#[test]
fn open_phone_day_waits_until_finished() {
    let (root, cloud, mut a, mut b) = setup("suren");
    let name = "GPXer-2026-01-02.gpx";
    let open = |n: &str| format!("<gpx creator=\"GPXer Tracker\" gpxer:open=\"1\">{n}</gpx>");
    a.write(name, &open("uzun"));
    b.write(name, &open("kısa"));
    for now in 1..4 {
        assert_eq!(a.sync(&cloud, now), SyncCounts::default());
        assert_eq!(b.sync(&cloud, now), SyncCounts::default());
    }
    // A'ya biten gün geldi, B daha eski halde: B'ninki silinmez, ezilmez.
    let done = "<gpx creator=\"GPXer Tracker\">son</gpx>";
    a.write(name, done);
    assert_eq!(a.sync(&cloud, 5).pushed, 1);
    b.sync(&cloud, 6);
    b.write(name, done);
    let c = b.sync(&cloud, 7);
    assert!(c.conflicts.is_empty() && c.pushed == 0, "{c:?}");
    assert_eq!(a.sync(&cloud, 8), SyncCounts::default());
    assert_eq!(b.names(), vec![name]);
    assert_eq!(b.read(name).as_deref(), Some(done));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn records_and_data_flow_between_devices() {
    let (root, cloud, mut a, mut b) = setup("flow");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.write("y.gpx", "<gpx>y</gpx>");
    a.data.meta.insert(
        "x.gpx".into(),
        FileMeta {
            tags: vec!["tatil".into()],
            ..Default::default()
        },
    );
    a.data.places.insert("ev".into(), place("ev", "Ev"));
    let c = a.sync(&cloud, 1);
    assert_eq!(c.pushed, 2);

    let c = b.sync(&cloud, 2);
    assert_eq!(c.pulled, 2);
    assert!(c.meta_changed && c.places_changed);
    assert_eq!(b.read("x.gpx").as_deref(), Some("<gpx>x</gpx>"));
    assert_eq!(b.data.meta["x.gpx"].tags, vec!["tatil".to_string()]);
    assert_eq!(b.data.places["ev"].name, "Ev");

    // A düzenler, B siler; ardından iki taraf da eşitlenir.
    a.write("x.gpx", "<gpx>x2</gpx>");
    std::fs::remove_file(b.lib.0.join("y.gpx")).unwrap();
    b.data.places.get_mut("ev").unwrap().name = "Evim".into();
    let ca = a.sync(&cloud, 3);
    assert_eq!(ca.pushed, 1);
    let cb = b.sync(&cloud, 4);
    assert_eq!((cb.pulled, cb.removed_remote), (1, 1));
    assert_eq!(b.read("x.gpx").as_deref(), Some("<gpx>x2</gpx>"));
    let ca = a.sync(&cloud, 5);
    assert_eq!(ca.removed_local, 1);
    assert_eq!(a.names(), vec!["x.gpx"]);
    assert_eq!(a.data.places["ev"].name, "Evim");

    // Kararlı: değişiklik yoksa iki taraf da bir şey yapmaz.
    for _ in 0..2 {
        assert_eq!(a.sync(&cloud, 6), SyncCounts::default());
        assert_eq!(b.sync(&cloud, 7), SyncCounts::default());
    }
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn lost_state_file_never_deletes() {
    let (root, cloud, mut a, mut b) = setup("lost");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.sync(&cloud, 1);
    b.sync(&cloud, 2);
    // Ortak durum dosyası kayboldu (bulut çakışması): kimse silinmez, yeniden yazılır.
    std::fs::remove_file(cloud.join(STATE)).unwrap();
    let c = a.sync(&cloud, 3);
    assert_eq!(c.removed_local, 0);
    assert_eq!(c.pushed, 1);
    let c = b.sync(&cloud, 4);
    assert_eq!((c.removed_local, c.pulled), (0, 0));
    assert_eq!(b.names(), vec!["x.gpx"]);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn waits_for_files_not_yet_downloaded() {
    let (root, cloud, mut a, mut b) = setup("wait");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.sync(&cloud, 1);
    // Bulut istemcisi dosyayı henüz indirmedi.
    let file = cloud.join(RECORDS).join("x.gpx");
    let bytes = std::fs::read(&file).unwrap();
    std::fs::remove_file(&file).unwrap();
    let c = b.sync(&cloud, 2);
    assert_eq!((c.pulled, c.waiting), (0, 1));
    std::fs::write(&file, bytes).unwrap();
    let c = b.sync(&cloud, 3);
    assert_eq!(c.pulled, 1);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn same_content_under_other_name_is_not_duplicated() {
    let (root, cloud, mut a, mut b) = setup("dup");
    a.write("a.gpx", "<gpx>aynı</gpx>");
    b.write("b.gpx", "<gpx>aynı</gpx>");
    a.sync(&cloud, 1);
    b.sync(&cloud, 2);
    a.sync(&cloud, 3);
    assert_eq!(a.names(), vec!["a.gpx"]);
    assert_eq!(b.names(), vec!["b.gpx"]);
    // Sonraki eşitlemelerde de silme ya da çekme döngüsü yok.
    for t in 4..8 {
        let c = if t % 2 == 0 {
            a.sync(&cloud, t)
        } else {
            b.sync(&cloud, t)
        };
        assert_eq!((c.pulled, c.removed_local, c.removed_remote), (0, 0, 0));
    }
    assert_eq!(a.names(), vec!["a.gpx"]);
    assert_eq!(b.names(), vec!["b.gpx"]);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn same_name_different_content_is_a_conflict() {
    let (root, cloud, mut a, mut b) = setup("conf");
    a.write("k.gpx", "<gpx>A</gpx>");
    b.write("k.gpx", "<gpx>B</gpx>");
    a.sync(&cloud, 1);
    let c = b.sync(&cloud, 2);
    assert_eq!(c.conflicts, vec!["k.gpx".to_string()]);
    assert_eq!(b.read("k.gpx").as_deref(), Some("<gpx>B</gpx>"));
    assert_eq!(a.read("k.gpx").as_deref(), Some("<gpx>A</gpx>"));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn rejects_unsafe_names() {
    assert!(safe_name("a.gpx"));
    assert!(!safe_name("../x.gpx"));
    assert!(!safe_name("a\\b.gpx"));
    assert!(!safe_name("notes.txt"));
}

#[test]
fn journal_notes_merge_between_devices() {
    let (root, cloud, mut a, mut b) = setup("journal");
    a.data
        .journal
        .insert("2024-07-09".into(), "Babamla Datça'ya gittik".into());
    a.sync(&cloud, 1);
    b.data.journal.insert("2024-07-10".into(), "Knidos".into());
    let c = b.sync(&cloud, 2);
    assert!(c.journal_changed);
    assert_eq!(b.data.journal["2024-07-09"], "Babamla Datça'ya gittik");
    // B'de silinen not A'da da silinir; A'nın gördüğü yeni not gelir.
    b.data.journal.remove("2024-07-09");
    b.sync(&cloud, 3);
    let c = a.sync(&cloud, 4);
    assert!(c.journal_changed);
    assert_eq!(
        a.data.journal.keys().collect::<Vec<_>>(),
        vec!["2024-07-10"]
    );
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn edits_made_during_sync_are_kept() {
    let m = |v: &[(&str, &str)]| -> BTreeMap<String, String> {
        v.iter()
            .map(|(k, x)| (k.to_string(), x.to_string()))
            .collect()
    };
    let before = m(&[("a", "1"), ("b", "1"), ("c", "1")]);
    // Eşitleme a'yı uzaktan güncelledi, d'yi ekledi.
    let mut merged = m(&[("a", "2"), ("b", "1"), ("c", "1"), ("d", "1")]);
    // Bu arada burada b düzenlendi, c silindi, e eklendi.
    let now = m(&[("a", "1"), ("b", "yerel"), ("e", "yeni")]);
    keep_local_edits(&mut merged, &before, &now);
    assert_eq!(
        merged,
        m(&[("a", "2"), ("b", "yerel"), ("d", "1"), ("e", "yeni")])
    );
}

#[test]
fn attachments_are_copied_both_ways() {
    let root = std::env::temp_dir().join(format!("gpxer-sync-ekler-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    let (local, remote) = (root.join("yerel"), root.join("uzak"));
    std::fs::create_dir_all(&local).unwrap();
    std::fs::create_dir_all(&remote).unwrap();
    std::fs::write(local.join("1-bilet.pdf"), b"bilet").unwrap();
    std::fs::write(remote.join("2-fatura.pdf"), b"fatura").unwrap();
    let names: BTreeSet<String> = ["1-bilet.pdf", "2-fatura.pdf", "3-yok.pdf", "../kacak"]
        .iter()
        .map(|s| s.to_string())
        .collect();
    assert_eq!(sync_attachments(&remote, &local, &names), 2);
    assert_eq!(std::fs::read(remote.join("1-bilet.pdf")).unwrap(), b"bilet");
    assert_eq!(
        std::fs::read(local.join("2-fatura.pdf")).unwrap(),
        b"fatura"
    );
    // İkinci eşitlemede kopyalanacak bir şey yok.
    assert_eq!(sync_attachments(&remote, &local, &names), 0);
    let _ = std::fs::remove_dir_all(&root);
}

fn note(text: &str) -> FileMeta {
    FileMeta {
        note: text.into(),
        ..Default::default()
    }
}

#[test]
fn lost_local_store_is_restored_not_deleted_elsewhere() {
    let (root, cloud, mut a, mut b) = setup("kayip");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.data.meta.insert("x.gpx".into(), note("anı"));
    a.data.places.insert("ev".into(), place("ev", "Ev"));
    a.data.journal.insert("2024-05-01".into(), "güzeldi".into());
    a.sync(&cloud, 1);
    b.sync(&cloud, 2);
    // A'nın veri dosyaları bozuldu: açılışta boş başlar, geçmişi unutulur.
    a.data = LocalData::default();
    let base_dir = root.join("a-veri");
    std::fs::create_dir_all(&base_dir).unwrap();
    std::fs::copy(&a.base, base_dir.join("esitleme.json")).unwrap();
    forget_lost(
        &base_dir,
        &[
            (META, true),
            (PLACES, true),
            (BOOKMARKS, false),
            (JOURNAL, true),
        ],
    );
    a.base = base_dir.join("esitleme.json");
    a.sync(&cloud, 3);
    b.sync(&cloud, 4);
    for d in [&a, &b] {
        assert_eq!(d.data.meta["x.gpx"].note, "anı");
        assert_eq!(d.data.places["ev"].name, "Ev");
        assert_eq!(d.data.journal["2024-05-01"], "güzeldi");
    }
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn stale_state_does_not_revert_newer_values() {
    let (root, cloud, mut a, mut b) = setup("eski");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.data.meta.insert("x.gpx".into(), note("N1"));
    a.sync(&cloud, 10);
    b.sync(&cloud, 11);
    let old = std::fs::read(cloud.join(STATE)).unwrap();
    a.data.meta.insert("x.gpx".into(), note("N2"));
    a.write("x.gpx", "<gpx>x2</gpx>");
    a.sync(&cloud, 12);
    // B'nin bulutunda hâlâ eski durum var; başka bir değişiklikle üzerine yazar.
    std::fs::write(cloud.join(STATE), old).unwrap();
    b.data.places.insert("is".into(), place("is", "İş"));
    b.sync(&cloud, 13);
    a.sync(&cloud, 14);
    assert_eq!(a.data.meta["x.gpx"].note, "N2");
    assert_eq!(a.data.places["is"].name, "İş");
    b.sync(&cloud, 15);
    assert_eq!(b.data.meta["x.gpx"].note, "N2");
    assert_eq!(b.read("x.gpx").as_deref(), Some("<gpx>x2</gpx>"));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn later_edit_wins_even_if_that_clock_is_behind() {
    let (root, cloud, mut a, mut b) = setup("saat");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.data.meta.insert("x.gpx".into(), note("A"));
    a.sync(&cloud, 1000);
    b.sync(&cloud, 10);
    b.data.meta.insert("x.gpx".into(), note("B"));
    b.sync(&cloud, 20);
    a.sync(&cloud, 1001);
    assert_eq!(a.data.meta["x.gpx"].note, "B");
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn emptied_library_asks_before_deleting_elsewhere() {
    let (root, cloud, mut a, mut b) = setup("toplu");
    for i in 0..6 {
        a.write(&format!("{i}.gpx"), &format!("<gpx>{i}</gpx>"));
    }
    a.sync(&cloud, 1);
    b.sync(&cloud, 2);
    for i in 0..5 {
        std::fs::remove_file(a.lib.0.join(format!("{i}.gpx"))).unwrap();
    }
    let e = a.try_sync(&cloud, 3, false).unwrap_err();
    assert_eq!(e, format!("{MASS_DELETE}5"));
    b.sync(&cloud, 4);
    assert_eq!(b.names().len(), 6);
    // Onaylanırsa silmeler bildirilir.
    assert_eq!(a.try_sync(&cloud, 5, true).unwrap().removed_remote, 5);
    b.sync(&cloud, 6);
    assert_eq!(b.names(), vec!["5.gpx"]);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn moved_sync_folder_keeps_history() {
    let (root, cloud, mut a, mut b) = setup("tasindi");
    a.data.places.insert("ev".into(), place("ev", "Ev"));
    a.sync(&cloud, 1);
    b.sync(&cloud, 2);
    b.data.places.insert("ev".into(), place("ev", "Evim"));
    b.sync(&cloud, 3);
    // A'da aynı ortak alan artık başka yolda (sürücü harfi değişti).
    let moved = root.join("yeni-yol");
    std::fs::rename(cloud.parent().unwrap(), &moved).unwrap();
    a.sync(&moved.join(DIR), 4);
    assert_eq!(a.data.places["ev"].name, "Evim");
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn record_revived_by_an_edit_keeps_its_info() {
    let (root, cloud, mut a, mut b) = setup("diril");
    a.write("x.gpx", "<gpx>x</gpx>");
    a.data.meta.insert("x.gpx".into(), note("anı"));
    a.sync(&cloud, 1);
    b.sync(&cloud, 2);
    b.write("x.gpx", "<gpx>x düzenlendi</gpx>");
    b.sync(&cloud, 3);
    // A siler (bilgileri çöpteki yola taşınır), sonra eşitler.
    std::fs::remove_file(a.lib.0.join("x.gpx")).unwrap();
    a.data.meta.clear();
    a.sync(&cloud, 4);
    b.sync(&cloud, 5);
    assert_eq!(a.data.meta["x.gpx"].note, "anı");
    assert_eq!(b.data.meta["x.gpx"].note, "anı");
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn version_rises_only_when_pins_are_used() {
    let (root, cloud, mut a, _) = setup("surum");
    let version = |c: &Path| read_json::<Remote>(&c.join(STATE)).unwrap().version;
    a.write("x.gpx", "<gpx>x</gpx>");
    a.data.meta.insert("x.gpx".into(), note("n"));
    a.sync(&cloud, 1);
    assert_eq!(version(&cloud), 1);
    let mut m = note("n");
    m.pins.push(crate::meta::Pin {
        text: "mola".into(),
        ..Default::default()
    });
    a.data.meta.insert("x.gpx".into(), m);
    a.sync(&cloud, 2);
    assert_eq!(version(&cloud), 2);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn hashes_survive_a_restart() {
    // Diskten geri okunan koordinat aynı özeti vermeli (yoksa dokunulmamış
    // yer "düzenlenmiş" sayılıp öbür cihazdaki değişikliği eziyordu).
    let mut x = 0.123_456_789_f64;
    for _ in 0..2000 {
        x = (x * 997.013_7).fract();
        let mut p = place("a", "b");
        p.lat = x * 90.0;
        p.lon = x * 179.9;
        let back: NamedPlace = serde_json::from_slice(&serde_json::to_vec(&p).unwrap()).unwrap();
        assert_eq!(value_hash(&back), value_hash(&p));
    }
}

fn rule(id: &str, tag: &str, updated: i64) -> TagRule {
    TagRule {
        id: id.into(),
        tag: tag.into(),
        min_km: 1.5,
        updated,
        ..Default::default()
    }
}

fn rule_tags(d: &Device) -> Vec<&str> {
    d.data.rules.values().map(|r| r.tag.as_str()).collect()
}

#[test]
fn tag_rules_merge_and_follow_changes() {
    let (root, cloud, mut a, mut b) = setup("rules");
    // İki cihazda ayrı kurallar: ilk eşitlemede hiçbiri silinmez.
    a.data.rules.insert("1".into(), rule("1", "işe gidiş", 10));
    b.data.rules.insert("2".into(), rule("2", "tatil", 20));
    a.sync(&cloud, 100);
    assert!(b.sync(&cloud, 200).rules_changed);
    assert!(a.sync(&cloud, 300).rules_changed);
    assert_eq!(rule_tags(&a), ["işe gidiş", "tatil"]);
    assert_eq!(a.data.rules, b.data.rules);
    // Kurallar eski sürümlerin okuduğu durum dosyasına karışmaz.
    let state: Remote = read_json(&cloud.join(STATE)).unwrap();
    assert_eq!(state.version, 1);
    // Değişiklik ve silme öbürüne geçer; sonra her şey durulur.
    a.data.rules.insert("1".into(), rule("1", "iş", 310));
    a.data.rules.remove("2");
    a.sync(&cloud, 400);
    b.sync(&cloud, 500);
    assert_eq!(rule_tags(&b), ["iş"]);
    assert!(!a.sync(&cloud, 600).rules_changed && !b.sync(&cloud, 700).rules_changed);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn tag_rule_conflicts_newest_edit_wins() {
    let (root, cloud, mut a, mut b) = setup("rules-conflict");
    for id in ["1", "2", "3"] {
        a.data.rules.insert(id.into(), rule(id, id, 10));
    }
    a.sync(&cloud, 100);
    b.sync(&cloud, 200);
    // 1: A'daki yeni; 2: B'deki yeni; 3: B siler, A düzenler.
    a.data.rules.insert("1".into(), rule("1", "A yeni", 250));
    b.data.rules.insert("1".into(), rule("1", "B eski", 210));
    a.data.rules.insert("2".into(), rule("2", "A eski", 210));
    b.data.rules.insert("2".into(), rule("2", "B yeni", 250));
    a.data
        .rules
        .insert("3".into(), rule("3", "düzenlendi", 220));
    b.data.rules.remove("3");
    a.sync(&cloud, 300);
    b.sync(&cloud, 400);
    a.sync(&cloud, 500);
    assert_eq!(rule_tags(&a), ["A yeni", "B yeni", "düzenlendi"]);
    assert_eq!(a.data.rules, b.data.rules);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn same_rule_written_on_both_devices_is_kept_once() {
    let (root, cloud, mut a, mut b) = setup("rules-dup");
    a.data.rules.insert("x".into(), rule("x", "işe gidiş", 10));
    b.data.rules.insert("k".into(), rule("k", "işe gidiş", 20));
    for t in 1..=3 {
        a.sync(&cloud, t * 100);
        b.sync(&cloud, t * 100 + 50);
    }
    assert_eq!(a.data.rules.keys().collect::<Vec<_>>(), ["k"]);
    assert_eq!(a.data.rules, b.data.rules);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn lost_rules_file_is_not_a_deletion() {
    let (root, cloud, mut a, mut b) = setup("rules-lost");
    a.data.rules.insert("1".into(), rule("1", "iş", 10));
    a.sync(&cloud, 100);
    b.sync(&cloud, 200);
    // Cihazın kural dosyası okunamadı: boş başlar, geçmişi unutulur.
    let data = root.join("veri");
    std::fs::create_dir_all(&data).unwrap();
    std::fs::rename(&a.base, data.join("esitleme.json")).unwrap();
    a.base = data.join("esitleme.json");
    forget_lost(&data, &[(RULES, true)]);
    a.data.rules.clear();
    a.sync(&cloud, 300);
    b.sync(&cloud, 400);
    assert_eq!((rule_tags(&a), rule_tags(&b)), (vec!["iş"], vec!["iş"]));
    let _ = std::fs::remove_dir_all(&root);
}
