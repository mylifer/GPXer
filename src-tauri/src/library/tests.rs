use super::*;
use crate::geo::turkish;

fn temp_root(tag: &str) -> PathBuf {
    let root = std::env::temp_dir().join(format!("gpxer-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).unwrap();
    root
}

fn track(lat: &str) -> String {
    format!(
        r#"<gpx><trk><trkseg><trkpt lat="{lat}" lon="29"/><trkpt lat="41.01" lon="29"/></trkseg></trk></gpx>"#
    )
}

#[test]
fn library_copies_and_detects_duplicates() {
    let root = temp_root("lib");
    let src = root.join("src");
    std::fs::create_dir_all(src.join("alt")).unwrap();
    std::fs::write(src.join("a.gpx"), track("41.0")).unwrap();
    std::fs::write(src.join("a-kopya.gpx"), track("41.000")).unwrap();
    std::fs::write(src.join("alt").join("a.gpx"), track("41.002")).unwrap();
    let cfg = StatsConfig::default();
    let s = |p: &Path| p.to_string_lossy().into_owned();

    let lib = Library::open(&root).unwrap();
    let LoadResult::Ok { file } = lib.load(s(&src.join("a.gpx")), &cfg, None) else {
        panic!()
    };
    assert_eq!(Path::new(&file.path), lib.dir.join("a.gpx"));
    assert_eq!(file.file_name, "a.gpx");
    // Konumdan saat dilimi ve yer adı bulunur.
    assert_eq!(file.time_zone.as_deref(), Some("Europe/Istanbul"));
    assert!(file.start_place.is_some(), "{:?}", file.start_place);
    // Zamansız kayıt da geçtiği ülkede sayılır.
    assert!(file.hours.is_empty());
    assert_eq!(file.visits.len(), 1, "{:?}", file.visits);
    assert_eq!(file.visits[0].1, "TR");
    assert_eq!(lib.cached_activity(&file.path), Some(file.activity));
    assert_eq!(lib.cached_activity("/yok/boyle.gpx"), None);

    let LoadResult::Duplicate { existing, .. } = lib.load(s(&src.join("a-kopya.gpx")), &cfg, None)
    else {
        panic!()
    };
    assert_eq!(Path::new(&existing), lib.dir.join("a.gpx"));

    // Aynı adlı ama farklı içerikli dosya yeni adla kopyalanır.
    let LoadResult::Ok { file } = lib.load(s(&src.join("alt").join("a.gpx")), &cfg, None) else {
        panic!()
    };
    assert_eq!(Path::new(&file.path), lib.dir.join("a (2).gpx"));
    lib.flush_cache().unwrap();

    // Yeniden başlatma: önbellek diskten okunur, kopyalar yine yakalanır.
    let lib2 = Library::open(&root).unwrap();
    // Kütüphane kopyalarının tam özeti, kaynak dosyaların yalnızca parmak izi
    // önbellekte.
    {
        let cache = lib2.cache.lock().unwrap();
        assert_eq!((cache.entries.len(), cache.seen.len()), (2, 3));
    }
    for f in lib2.files() {
        assert!(matches!(lib2.load(f, &cfg, None), LoadResult::Ok { .. }));
    }
    // Değişmemiş kaynak dosya yeniden okunmadan kopya sayılır.
    let Some(LoadResult::Duplicate { existing, .. }) =
        lib2.quick_duplicate(&s(&src.join("a-kopya.gpx")), false)
    else {
        panic!()
    };
    assert_eq!(Path::new(&existing), lib2.dir.join("a.gpx"));
    assert!(lib2.quick_duplicate(&existing, false).is_none());
    assert!(matches!(
        lib2.load(s(&src.join("a.gpx")), &cfg, None),
        LoadResult::Duplicate { .. }
    ));
    assert_eq!(lib2.files().len(), 2);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn imports_fit_as_gpx() {
    let root = temp_root("fit");
    let lib = Library::open(&root).unwrap();
    let src = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../crates/gpx-core/testdata/garmin-fenix-5-bike.fit"
    );
    let cfg = StatsConfig::default();
    let LoadResult::Ok { file } = lib.load(src.to_owned(), &cfg, None) else {
        panic!()
    };
    assert_eq!(
        Path::new(&file.path),
        lib.dir.join("garmin-fenix-5-bike.gpx")
    );
    assert_eq!(file.activity, Activity::Bike);
    // Kütüphanedeki GPX kopyası aynı kayıt sayılır.
    assert!(matches!(
        lib.load(src.to_owned(), &cfg, None),
        LoadResult::Duplicate { .. }
    ));
    let lib2 = Library::open(&root).unwrap();
    assert!(matches!(
        lib2.load(file.path.clone(), &cfg, None),
        LoadResult::Ok { .. }
    ));
    assert!(matches!(
        lib2.load(src.to_owned(), &cfg, None),
        LoadResult::Duplicate { .. }
    ));
    assert_eq!(turkish("UEskuedar"), "Üsküdar");
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn cache_log_appends_and_replays() {
    let root = temp_root("cachelog");
    let cfg = StatsConfig::default();
    let log = root.join("summary-cache.log");
    let (pa, pb) = {
        let lib = Library::open(&root).unwrap();
        let pa = lib
            .write_new("a", &track("41.0"))
            .unwrap()
            .to_string_lossy()
            .into_owned();
        let pb = lib
            .write_new("b", &track("42.0"))
            .unwrap()
            .to_string_lossy()
            .into_owned();
        lib.summarize(&pa, &cfg, None).unwrap();
        lib.summarize(&pb, &cfg, None).unwrap();
        lib.flush_cache().unwrap();
        // Değişiklik yoksa yazılmaz; tek kayıt değişince yalnızca o satır eklenir.
        let n0 = std::fs::read_to_string(&log).unwrap().lines().count();
        lib.flush_cache().unwrap();
        assert_eq!(std::fs::read_to_string(&log).unwrap().lines().count(), n0);
        std::fs::write(&pa, track("40.0")).unwrap();
        // Aynı boyut, aynı saniye: değişiklik zamanı ilerletilmezse önbellek
        // dosyayı değişmemiş sayabilir.
        std::fs::File::options()
            .write(true)
            .open(&pa)
            .unwrap()
            .set_modified(std::time::SystemTime::now() + std::time::Duration::from_secs(5))
            .unwrap();
        lib.summarize(&pa, &cfg, None).unwrap();
        // Silinen dosya: silme satırı.
        std::fs::remove_file(&pb).unwrap();
        lib.flush_cache().unwrap();
        assert_eq!(
            std::fs::read_to_string(&log).unwrap().lines().count(),
            n0 + 2
        );
        (pa, pb)
    };
    // Yeniden açılınca son durum: a güncel, b yok.
    let lib = Library::open(&root).unwrap();
    {
        let c = lib.cache.lock().unwrap();
        assert!(c.entries.contains_key(&pa));
        assert!(!c.entries.contains_key(&pb));
    }
    // Yarım kalmış son satır (çökme) yok sayılır.
    let mut bytes = std::fs::read(&log).unwrap();
    bytes.extend_from_slice(b"{\"v\":1,\"p\":\"/x");
    std::fs::write(&log, &bytes).unwrap();
    drop(lib);
    let lib = Library::open(&root).unwrap();
    assert!(lib.cache.lock().unwrap().entries.contains_key(&pa));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn legacy_cache_is_migrated_to_log() {
    let root = temp_root("cachemig");
    let cfg = StatsConfig::default();
    let pa = {
        let lib = Library::open(&root).unwrap();
        let pa = lib
            .write_new("a", &track("41.0"))
            .unwrap()
            .to_string_lossy()
            .into_owned();
        lib.summarize(&pa, &cfg, None).unwrap();
        // Eski biçimde yaz.
        let c = lib.cache.lock().unwrap();
        let old =
            serde_json::json!({ "version": CACHE_VERSION, "entries": &c.entries, "seen": {} });
        std::fs::write(
            root.join("summary-cache.json"),
            serde_json::to_vec(&old).unwrap(),
        )
        .unwrap();
        pa
    };
    let lib = Library::open(&root).unwrap();
    assert!(lib.cache.lock().unwrap().entries.contains_key(&pa));
    lib.flush_cache().unwrap();
    assert!(root.join("summary-cache.log").exists());
    assert!(!root.join("summary-cache.json").exists());
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn cache_invalidates_on_change() {
    let root = temp_root("cache");
    let lib = Library::open(&root).unwrap();
    let p = lib.write_new("x/y:z", &track("41.0")).unwrap();
    assert_eq!(p.file_name().unwrap(), "x-y-z.gpx");
    let ps = p.to_string_lossy().into_owned();
    let cfg = StatsConfig::default();
    let (a, _) = lib.summarize(&ps, &cfg, None).unwrap();
    // Farklı ayarla yeniden hesaplanır.
    let strict = StatsConfig {
        moving_speed_ms: 9.0,
        ..cfg
    };
    lib.summarize(&ps, &strict, None).unwrap();
    assert_eq!(lib.cache.lock().unwrap().entries[&ps].cfg, strict);
    // İçerik değişince yeniden okunur.
    std::fs::write(&p, track("40.0")).unwrap();
    let (b, _) = lib.summarize(&ps, &cfg, None).unwrap();
    assert_ne!(a.stats.distance_m, b.stats.distance_m);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn trash_and_restore() {
    let root = temp_root("trash");
    let lib = Library::open(&root).unwrap();
    let cfg = StatsConfig::default();
    let p = lib.write_new("a", &track("41.0")).unwrap();
    let ps = p.to_string_lossy().into_owned();
    assert!(matches!(
        lib.load(ps.clone(), &cfg, None),
        LoadResult::Ok { .. }
    ));
    let items = lib.trash(std::slice::from_ref(&ps)).unwrap();
    assert_eq!(items.len(), 1);
    assert!(!p.exists());
    assert!(lib.files().is_empty());
    let back = lib.restore(&items);
    assert_eq!(back, vec![(items[0].trashed.clone(), ps.clone())]);
    assert!(matches!(lib.load(ps, &cfg, None), LoadResult::Ok { .. }));
    // Eski çöp dosyaları temizlenir.
    let items = lib.trash(&lib.files()).unwrap();
    lib.purge_trash(now_ms() + 1);
    assert!(!Path::new(&items[0].trashed).exists());
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn safe_names() {
    assert_eq!(safe_stem("CON"), "_CON");
    assert_eq!(safe_stem("lpt1.txt"), "_lpt1.txt");
    assert_eq!(safe_stem("COM0"), "COM0");
    assert_eq!(safe_stem("Konsol"), "Konsol");
    assert_eq!(safe_stem("iz. . "), "iz");
    assert_eq!(safe_stem(" .. "), "iz");
    let long = format!("{} x", "a".repeat(149));
    assert_eq!(safe_stem(&long), "a".repeat(149));
}

#[test]
fn dismissed_until_restored() {
    let root = temp_root("dismiss");
    let lib = Library::open(&root).unwrap();
    let cfg = StatsConfig::default();
    let src = root.join("izlenen");
    std::fs::create_dir_all(&src).unwrap();
    std::fs::write(src.join("a.gpx"), track("41.0")).unwrap();
    let sp = src.join("a.gpx").to_string_lossy().into_owned();
    let (_, fp) = lib.summarize(&sp, &cfg, None).unwrap();
    let LoadResult::Ok { file } = lib.load(sp.clone(), &cfg, None) else {
        panic!()
    };
    assert!(!lib.is_dismissed(fp));
    let items = lib.trash(std::slice::from_ref(&file.path)).unwrap();
    assert!(lib.is_dismissed(fp));
    // Yeniden başlatmada da hatırlanır.
    assert!(Library::open(&root).unwrap().is_dismissed(fp));
    let back = lib.restore(&items);
    assert_eq!(back.len(), 1);
    assert!(!lib.is_dismissed(fp));
    assert!(!Library::open(&root).unwrap().is_dismissed(fp));
    // Aynı ad doluysa geri gelen dosya yeni ad alır.
    let items = lib.trash(std::slice::from_ref(&back[0].1)).unwrap();
    lib.write_new("a", &track("40.0")).unwrap();
    let back = lib.restore(&items);
    assert_eq!(Path::new(&back[0].1), lib.dir.join("a (2).gpx"));
    // Silindikten sonra aynı içerik yeniden içe aktarıldıysa geri alma onu
    // ikinci kez getirmez (listede görünmeyen kopya kalıyordu).
    let items = lib.trash(std::slice::from_ref(&back[0].1)).unwrap();
    lib.undismiss(fp);
    assert!(matches!(
        lib.load(sp.clone(), &cfg, None),
        LoadResult::Ok { .. }
    ));
    assert!(lib.restore(&items).is_empty());
    // Kütüphane dışındaki yol reddedilir.
    assert!(lib.check(&sp).is_err());
    assert!(lib.check(&back[0].1).is_ok());
    let up = lib.dir.join("..").join("x.gpx");
    assert!(lib.check(&up.to_string_lossy()).is_err());
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn dismissal_blocks_only_implicit_loads() {
    let root = temp_root("explicit");
    let lib = Library::open(&root).unwrap();
    let cfg = StatsConfig::default();
    let src = root.join("izlenen");
    std::fs::create_dir_all(&src).unwrap();
    std::fs::write(src.join("a.gpx"), track("41.0")).unwrap();
    let sp = src.join("a.gpx").to_string_lossy().into_owned();
    let LoadResult::Ok { file } = lib.load(sp.clone(), &cfg, None) else {
        panic!()
    };
    let (_, fp) = lib.summarize(&sp, &cfg, None).unwrap();
    lib.trash(std::slice::from_ref(&file.path)).unwrap();
    // İzlenen klasörden kendiliğinden gelen yükleme atlanır, elle açılan
    // atlanmaz.
    assert!(lib.blocks(fp, &sp, false));
    assert!(!lib.blocks(fp, &sp, true));
    // Kütüphanedeki dosyalar hiçbir zaman atlanmaz.
    let inside = lib.dir.join("a.gpx").to_string_lossy().into_owned();
    assert!(!lib.blocks(fp, &inside, false));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn restoring_older_trash_copy_clears_dismissal() {
    let root = temp_root("twice");
    let lib = Library::open(&root).unwrap();
    let cfg = StatsConfig::default();
    let p = lib.write_new("a", &track("41.0")).unwrap();
    let ps = p.to_string_lossy().into_owned();
    let (_, fp) = lib.summarize(&ps, &cfg, None).unwrap();
    assert!(matches!(
        lib.load(ps.clone(), &cfg, None),
        LoadResult::Ok { .. }
    ));
    let first = lib.trash(std::slice::from_ref(&ps)).unwrap();
    // Aynı içerik yeniden eklenip yeniden silinir.
    std::thread::sleep(std::time::Duration::from_millis(5));
    let q = lib.write_new("a", &track("41.0")).unwrap();
    let qs = q.to_string_lossy().into_owned();
    assert!(matches!(
        lib.load(qs.clone(), &cfg, None),
        LoadResult::Ok { .. }
    ));
    let second = lib.trash(std::slice::from_ref(&qs)).unwrap();
    assert_ne!(first[0].trashed, second[0].trashed);
    assert_eq!(lib.dismissed.lock().unwrap()[&fp].len(), 2);
    // Eskisi geri getirilince de kayıt silinmiş sayılmaz.
    assert_eq!(lib.restore(&first).len(), 1);
    assert!(!lib.is_dismissed(fp));
    assert!(!Library::open(&root).unwrap().is_dismissed(fp));
    // Eski biçimdeki dismissed.json okunur.
    std::fs::write(
        root.join("dismissed.json"),
        format!(r#"{{"{fp}":"/x/1-a.gpx"}}"#),
    )
    .unwrap();
    assert!(Library::open(&root).unwrap().is_dismissed(fp));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn unique_names_and_prepared_cache() {
    let root = temp_root("unique");
    let lib = Library::open(&root).unwrap();
    let a = lib.write_new("b", "1").unwrap();
    let b = lib.write_new("b", "2").unwrap();
    assert_eq!(b.file_name().unwrap(), "b (2).gpx");
    assert_eq!(std::fs::read_to_string(&a).unwrap(), "1");
    // Aynı anda yazılan kayıtlar farklı adlar alır.
    let lib_ref = &lib;
    let names: Vec<PathBuf> = std::thread::scope(|s| {
        let hs: Vec<_> = (0..8)
            .map(|i| s.spawn(move || lib_ref.write_new("c", &i.to_string()).unwrap()))
            .collect();
        hs.into_iter().map(|h| h.join().unwrap()).collect()
    });
    let set: std::collections::HashSet<_> = names.iter().collect();
    assert_eq!(set.len(), 8);

    let p = lib.write_new("d", &track("41.0")).unwrap();
    let ps = p.to_string_lossy().into_owned();
    let cfg = StatsConfig::default();
    let x = lib.prepared(&ps, &cfg).unwrap();
    let y = lib.prepared(&ps, &cfg).unwrap();
    assert!(Arc::ptr_eq(&x, &y));
    let other = StatsConfig {
        clean_spikes: false,
        ..cfg
    };
    assert!(!Arc::ptr_eq(&x, &lib.prepared(&ps, &other).unwrap()));
    assert_eq!(lib.prepared.lock().unwrap().len(), 1);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn empty_files_are_skipped_not_errors() {
    let root = temp_root("empty");
    let f = root.join("bos.gpx");
    // Geo Tracker'da başlatılıp hemen durdurulmuş kayıt: yalnızca üst bilgi.
    std::fs::write(
        &f,
        r#"<gpx version="1.1"><metadata><name>9 Tem 2023</name></metadata><trk><trkseg/></trk></gpx>"#,
    )
    .unwrap();
    let lib = Library::open(&root).unwrap();
    let r = lib.load(
        f.to_string_lossy().into_owned(),
        &StatsConfig::default(),
        None,
    );
    assert!(matches!(r, LoadResult::Empty { .. }));
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn imports_macos_copy_suffixed_files() {
    let root = temp_root("suffix");
    let src = root.join("src");
    std::fs::create_dir_all(&src).unwrap();
    let f = src.join("yolculuk.gpx 2");
    std::fs::write(&f, track("41.3")).unwrap();
    assert!(is_track_file(&f));
    let lib = Library::open(&root).unwrap();
    let LoadResult::Ok { file } = lib.load(
        f.to_string_lossy().into_owned(),
        &StatsConfig::default(),
        None,
    ) else {
        panic!()
    };
    assert!(file.file_name.ends_with(".gpx"), "{}", file.file_name);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn long_names_fit_the_byte_limit() {
    let cyr = "д".repeat(120);
    assert!(safe_stem(&cyr).len() <= 150);
    let jp = "東".repeat(120);
    let s = safe_stem(&jp);
    assert!(s.len() <= 150 && s.chars().all(|c| c == '東'));
    let long = format!("{}.gpx", "д".repeat(120));
    let t = super::trash_name(1_759_000_000_000, &long);
    assert!(t.len() <= 240 && t.ends_with(".gpx") && t.starts_with("1759000000000-"));
}

#[test]
fn gps_glitch_abroad_is_not_a_visited_country_even_without_cleaning() {
    // İstanbul'da 3 saatlik kayıt; ortasında 20 dakika Boston'a sıçrayan
    // segmentler (GPS hatası). Temizlik kapalıyken de ABD sayılmamalı.
    let t = |s: i64| gpx_core::write::format_time((1_682_600_000 + s) * 1000);
    let pt = |lat: f64, lon: f64, s: i64| {
        format!(
            r#"<trkpt lat="{lat}" lon="{lon}"><time>{}</time></trkpt>"#,
            t(s)
        )
    };
    let seg = |pts: Vec<String>| format!("<trkseg>{}</trkseg>", pts.concat());
    let ist = |from: i64, to: i64| {
        seg((from..to)
            .step_by(60)
            .map(|s| pt(41.06, 28.98 + s as f64 * 1e-6, s))
            .collect())
    };
    // Gerçek kayıttaki gibi 3,5 saat (kısa süreli ülke ayıklamasına takılmaz).
    let boston = seg((0..158).map(|k| pt(42.39, -71.07, 3600 + k * 80)).collect());
    let gpx = format!(
        "<gpx><trk>{}{}{}</trk></gpx>",
        ist(0, 3590),
        boston,
        ist(16_300, 22_000)
    );
    let root = temp_root("glitch");
    let lib = Library::open(&root).unwrap();
    let src = root.join("g.gpx");
    std::fs::write(&src, gpx).unwrap();
    let cfg = StatsConfig {
        clean_spikes: false,
        ..Default::default()
    };
    let (s, _) = lib.summarize(&src.to_string_lossy(), &cfg, None).unwrap();
    assert!(!s.visits.is_empty());
    assert!(s.visits.iter().all(|v| v.1 == "TR"), "{:?}", s.visits);
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn imports_google_takeout_json() {
    let root = temp_root("google");
    let lib = Library::open(&root).unwrap();
    let src = root.join("Records.json");
    let locs: Vec<String> = (0..60)
        .map(|k| {
            format!(
                r#"{{"latitudeE7":{},"longitudeE7":290000000,"timestamp":"{}","accuracy":10}}"#,
                410_000_000 + k * 1000,
                gpx_core::write::format_time(1_559_635_200_000 + k * 60_000)
            )
        })
        .collect();
    std::fs::write(&src, format!(r#"{{"locations":[{}]}}"#, locs.join(","))).unwrap();
    assert!(is_track_file(&src));
    assert!(!is_track_file(&root.join("package.json")));
    let LoadResult::Ok { file } = lib.load(
        src.to_string_lossy().into_owned(),
        &StatsConfig::default(),
        None,
    ) else {
        panic!()
    };
    assert!(file.path.ends_with("Records.gpx"), "{}", file.path);
    assert!(file
        .name
        .as_deref()
        .unwrap()
        .starts_with("Google konum geçmişi"));
    assert_eq!(
        file.stats.point_count + file.removed_points + file.collapsed_points,
        60,
        "{} {} {}",
        file.stats.point_count,
        file.removed_points,
        file.collapsed_points
    );
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn keeps_and_puts_back_previous_version() {
    let root = temp_root("prev");
    let lib = Library::open(&root).unwrap();
    let p = lib.write_new("a", &track("41.0")).unwrap();
    let path = p.to_string_lossy().into_owned();
    let prev = lib.keep_previous(&path).unwrap();
    std::fs::write(&p, track("42.0")).unwrap();
    lib.put_back(&path, &prev).unwrap();
    assert_eq!(std::fs::read_to_string(&p).unwrap(), track("41.0"));
    assert!(!Path::new(&prev).exists());
    // Çöp kutusu dışından geri koyma reddedilir.
    assert!(lib
        .put_back(&path, &root.join("x.gpx").to_string_lossy())
        .is_err());
    let _ = std::fs::remove_dir_all(&root);
}

/// Ölçüm (elle çalıştırılır): 10 bin kayıtlık önbelleğin boyutu ve okuma/yazma süresi.
#[test]
#[ignore]
fn cache_scale_measure() {
    let root = temp_root("scale");
    let src = root.join("t.gpx");
    // ~30 km, 300 nokta, saatli.
    let mut pts = String::new();
    for i in 0..300 {
        pts += &format!(
            "<trkpt lat=\"{:.5}\" lon=\"{:.5}\"><ele>100</ele><time>2024-01-01T10:{:02}:{:02}Z</time></trkpt>",
            41.0 + i as f64 * 0.0009 + ((i * 7919) % 13) as f64 * 0.0004,
            29.0 + i as f64 * 0.0005 + ((i * 104729) % 17) as f64 * 0.0004,
            i / 5,
            (i % 5) * 12
        );
    }
    std::fs::write(
        &src,
        format!("<gpx><trk><trkseg>{pts}</trkseg></trk></gpx>"),
    )
    .unwrap();
    let cfg = StatsConfig::default();
    let lib = Library::open(&root.join("lib")).unwrap();
    let (summary, fp) = lib.summarize(src.to_str().unwrap(), &cfg, None).unwrap();
    let mut entries = HashMap::new();
    for i in 0..10_000 {
        let mut s = summary.clone();
        s.path = format!("/lib/{i}.gpx");
        entries.insert(
            s.path.clone(),
            CacheEntry {
                size: 1,
                mtime: 1,
                cfg,
                chosen: None,
                fingerprint: fp,
                summary: s,
            },
        );
    }
    let t = std::time::Instant::now();
    let mut bytes = Vec::new();
    for (p, e) in &entries {
        serde_json::to_writer(&mut bytes, &LogLineRef::entry(p, e)).unwrap();
        bytes.push(b'\n');
    }
    let ser = t.elapsed();
    let t = std::time::Instant::now();
    let (back, _, lines) = replay_log(&bytes);
    let de = t.elapsed();
    let mut one = Vec::new();
    let e = entries.values().next().unwrap();
    serde_json::to_writer(&mut one, &LogLineRef::entry("x", e)).unwrap();
    eprintln!(
        "MEASURE size={} MB, full write={:?}, replay={:?}, entries={} lines={}, one appended line={} KB",
        bytes.len() / 1_000_000,
        ser,
        de,
        back.len(),
        lines,
        one.len() / 1000
    );
    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn trash_is_listed_restored_and_purged() {
    let root = temp_root("trashlist");
    let lib = Library::open(&root).unwrap();
    let a = lib.write_new("a", &track("41.0")).unwrap();
    let b = lib.write_new("b", &track("42.0")).unwrap();
    let (a, b) = (
        a.to_string_lossy().into_owned(),
        b.to_string_lossy().into_owned(),
    );
    let items = lib.trash(&[a.clone(), b.clone()]).unwrap();
    assert_eq!(items.len(), 2);
    // Liste geri getirmenin istediği bilgiyi (eski yol) verir.
    let list = lib.trash_list();
    assert_eq!(list.len(), 2);
    for e in &list {
        assert!(items.contains(&e.item), "{:?}", e.item);
        assert!(e.deleted_at > 0 && e.size > 0);
    }
    let first = list.iter().find(|e| e.item.original == a).unwrap();
    let restored = lib.restore(std::slice::from_ref(&first.item));
    assert_eq!(restored.len(), 1);
    assert!(Path::new(&restored[0].1).exists());
    // Kalıcı silme yalnızca çöp kutusundaki dosyalara dokunur.
    let rest: Vec<String> = lib
        .trash_list()
        .into_iter()
        .map(|e| e.item.trashed)
        .collect();
    assert_eq!(rest.len(), 1);
    let gone = lib.purge(&[rest[0].clone(), restored[0].1.clone()]);
    assert_eq!(gone, rest);
    assert!(lib.trash_list().is_empty());
    assert!(Path::new(&restored[0].1).exists());
}

#[test]
fn phone_day_is_replaced_not_duplicated() {
    let root = temp_root("telefon-gun");
    let src = root.join("src").join("GPXer-2026-01-02.gpx");
    std::fs::create_dir_all(src.parent().unwrap()).unwrap();
    let phone = |lat: &str| track(lat).replace("<gpx>", "<gpx creator=\"GPXer Tracker\">");
    let cfg = StatsConfig::default();
    let s = |p: &Path| p.to_string_lossy().into_owned();
    let lib = Library::open(&root).unwrap();
    let path_of = |r: LoadResult| match r {
        LoadResult::Ok { file } => file.path,
        _ => panic!(),
    };

    std::fs::write(&src, phone("41.0")).unwrap();
    let first = path_of(lib.load(s(&src), &cfg, None));
    // Telefon günü düzeltip yeniden yazdı: aynı kayıt yenilenir, eskisi çöpte.
    std::fs::write(&src, phone("41.005")).unwrap();
    assert_eq!(path_of(lib.load(s(&src), &cfg, None)), first);
    assert_eq!(lib.files().len(), 1);
    assert_eq!(std::fs::read(&first).unwrap(), std::fs::read(&src).unwrap());
    assert_eq!(lib.trash_list().len(), 1);
    assert!(matches!(
        lib.load(s(&src), &cfg, None),
        LoadResult::Duplicate { .. }
    ));
    // Telefonda düzeltme geri alınırsa eski içerik de yenisinin yerine geçer.
    std::fs::write(&src, phone("41.0")).unwrap();
    assert_eq!(path_of(lib.load(s(&src), &cfg, None)), first);
    // Aktarma klasörü taşındı: eski klasördeki eski gün, yenisini ezmez.
    let old = root.join("eski").join("GPXer-2026-01-02.gpx");
    std::fs::create_dir_all(old.parent().unwrap()).unwrap();
    std::fs::copy(&src, &old).unwrap();
    let dup = |lib: &Library, p: &Path| {
        matches!(
            lib.load(s(p), &StatsConfig::default(), None),
            LoadResult::Duplicate { .. }
        )
    };
    assert!(dup(&lib, &old));
    std::fs::write(&src, phone("41.006")).unwrap();
    assert_eq!(path_of(lib.load(s(&src), &cfg, None)), first);
    assert!(dup(&lib, &old) && dup(&lib, &src));

    // Burada düzenlenen kayda dokunulmaz (yazan alanı değişmese de): ne
    // uygulama yeniden açılınca ne telefon günü yeniden yazınca.
    let mine = phone("41.03");
    std::fs::write(&first, &mine).unwrap();
    lib.content_changed(&first);
    lib.load(first.clone(), &cfg, None);
    let lib = Library::open(&root).unwrap();
    lib.load(first.clone(), &cfg, None);
    assert!(dup(&lib, &src) && dup(&lib, &old));
    std::fs::write(&src, phone("41.007")).unwrap();
    let second = path_of(lib.load(s(&src), &cfg, None));
    assert_ne!(second, first);
    assert_eq!(std::fs::read_to_string(&first).unwrap(), mine);
    // Sonraki yazılışlar ikinci kaydı yeniler, üçüncüsü açılmaz.
    std::fs::write(&src, phone("41.008")).unwrap();
    assert_eq!(path_of(lib.load(s(&src), &cfg, None)), second);
    assert_eq!(lib.files().len(), 2);

    // Silinen gün, telefon yeniden yazsa da kendiliğinden geri gelmez.
    let items = lib.trash(std::slice::from_ref(&second)).unwrap();
    std::fs::write(&src, phone("41.009")).unwrap();
    assert!(lib.blocks(1, &s(&src), false));
    assert!(!lib.blocks(1, &s(&src), true));
    let back = lib.restore(&items);
    assert!(!lib.blocks(1, &s(&src), false));
    lib.load(back[0].1.clone(), &cfg, None);
    assert_eq!(path_of(lib.load(s(&src), &cfg, None)), back[0].1);

    // Başka bir telefonun aynı günü ayrı kayıttır.
    let other = root.join("baska").join("GPXer-2026-01-02.gpx");
    std::fs::create_dir_all(other.parent().unwrap()).unwrap();
    std::fs::write(&other, phone("41.02")).unwrap();
    assert_eq!(lib.files().len(), 2);
    path_of(lib.load(s(&other), &cfg, None));
    assert_eq!(lib.files().len(), 3);
    let _ = std::fs::remove_dir_all(&root);
}

/// Telefonun süren günü gün boyunca uzar: tek kayıt kalır, ara halleri çöpte
/// birikmez; bitince işareti kalkar.
#[test]
fn open_phone_day_grows_in_place() {
    let root = temp_root("suren-gun");
    let src = root.join("src").join("GPXer-2026-01-02.gpx");
    std::fs::create_dir_all(src.parent().unwrap()).unwrap();
    let write = |lat: &str, open: bool| {
        let head = if open {
            "<gpx version=\"1.1\" creator=\"GPXer Tracker\" gpxer:open=\"1\" xmlns:gpxer=\"https://example.org/g\">"
        } else {
            "<gpx creator=\"GPXer Tracker\">"
        };
        std::fs::write(&src, track(lat).replace("<gpx>", head)).unwrap();
    };
    let lib = Library::open(&root).unwrap();
    let load = |lib: &Library| match lib.load(
        src.to_string_lossy().into_owned(),
        &StatsConfig::default(),
        None,
    ) {
        LoadResult::Ok { file } => (file.path.clone(), file.open),
        _ => panic!(),
    };
    write("41.0", true);
    let (first, open) = load(&lib);
    assert!(open && crate::phone::is_open(Path::new(&first)));
    for lat in ["41.001", "41.002", "41.003"] {
        write(lat, true);
        assert_eq!(load(&lib), (first.clone(), true));
    }
    assert!(lib.trash_list().is_empty());
    write("41.004", false);
    assert_eq!(load(&lib), (first.clone(), false));
    assert!(lib.trash_list().is_empty());
    assert_eq!(lib.files().len(), 1);
    // Biten günün sonraki düzeltmesinde önceki hali yine saklanır.
    write("41.005", false);
    assert_eq!(load(&lib), (first, false));
    assert_eq!(lib.trash_list().len(), 1);
    let _ = std::fs::remove_dir_all(&root);
}

/// Telefon ve öbür bilgisayarlar aynı GPXer klasörünü kullanırken: eşitleme
/// alanındaki kopya taranmaz, telefonun düzelttiği gün tek kayıt kalır.
#[test]
fn one_shared_folder_does_not_import_twice() {
    let root = temp_root("tek-klasor");
    let main = root.join("Drive").join("GPXer");
    let records = main.join(crate::sync::DIR).join("kayitlar");
    std::fs::create_dir_all(&records).unwrap();
    let phone = |lat: &str| track(lat).replace("<gpx>", "<gpx creator=\"GPXer Tracker\">");
    let day = main.join("GPXer-2026-01-02.gpx");
    std::fs::write(&day, phone("41.0")).unwrap();
    let folder = main.to_string_lossy().into_owned();
    let open = |main_folder: Option<String>| {
        let dir = root.join(if main_folder.is_some() {
            "yeni"
        } else {
            "eski"
        });
        std::fs::create_dir_all(&dir).unwrap();
        let store = crate::settings::SettingsStore::open(&dir);
        store
            .save(crate::settings::Settings {
                watched_folders: vec![folder.clone()],
                main_folder,
                ..Default::default()
            })
            .unwrap();
        (Library::open(&dir).unwrap(), store.sync_areas())
    };
    let cfg = StatsConfig::default();
    let scan = |lib: &Library, areas: &crate::settings::SyncAreas| {
        for p in crate::expand(vec![folder.clone()], areas) {
            assert!(!matches!(lib.load(p, &cfg, None), LoadResult::Error { .. }));
        }
    };
    let (lib, areas) = open(Some(folder.clone()));
    let (plain, none) = open(None);
    scan(&lib, &areas);
    scan(&plain, &none);
    assert_eq!((lib.files().len(), plain.files().len()), (1, 1));

    // Telefon günü düzeltti; öbür bilgisayarın gönderdiği kopya daha eski bir
    // hali. Koruma olmasaydı ikinci kayıt açılırdı.
    std::fs::write(records.join("GPXer-2026-01-02.gpx"), phone("41.003")).unwrap();
    std::fs::write(&day, phone("41.005")).unwrap();
    scan(&lib, &areas);
    scan(&lib, &areas);
    scan(&plain, &none);
    assert_eq!(plain.files().len(), 2);
    let files = lib.files();
    assert_eq!(files.len(), 1);
    assert_eq!(
        std::fs::read(&files[0]).unwrap(),
        std::fs::read(&day).unwrap()
    );
    let _ = std::fs::remove_dir_all(&root);
}
