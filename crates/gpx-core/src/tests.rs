use super::*;
use parse::Point;
use segments::HOUR_MS;

const SAMPLE: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
  <metadata><name>Sabah Koşusu &amp; Yürüyüş</name><time>2024-05-01T06:00:00Z</time></metadata>
  <wpt lat="41.0" lon="29.0"><ele>10</ele><name>Başlangıç</name></wpt>
  <trk>
    <name>İz 1</name>
    <trkseg>
      <trkpt lat="41.0000" lon="29.0000"><ele>10</ele><time>2024-05-01T06:00:00Z</time></trkpt>
      <trkpt lat="41.0010" lon="29.0000"><ele>20</ele><time>2024-05-01T06:00:30Z</time></trkpt>
      <trkpt lat="41.0020" lon="29.0000"><ele>30</ele><time>2024-05-01T06:01:00Z</time></trkpt>
      <trkpt lat="41.0020" lon="29.0000"><ele>31</ele><time>2024-05-01T06:05:00Z</time></trkpt>
      <trkpt lat="41.0030" lon="29.0000"><ele>15</ele><time>2024-05-01T06:05:30+00:00</time></trkpt>
    </trkseg>
    <trkseg>
      <trkpt lat="41.0100" lon="29.0000"/>
      <trkpt lat="41.0110" lon="29.0000"/>
    </trkseg>
  </trk>
</gpx>"#;

#[test]
fn parses_structure() {
    let gpx = parse_gpx(SAMPLE.as_bytes()).unwrap();
    assert_eq!(gpx.name.as_deref(), Some("Sabah Koşusu & Yürüyüş"));
    assert_eq!(gpx.tracks.len(), 1);
    assert_eq!(gpx.tracks[0].name.as_deref(), Some("İz 1"));
    assert_eq!(gpx.tracks[0].segments.len(), 2);
    assert_eq!(gpx.tracks[0].segments[0].len(), 5);
    assert_eq!(gpx.tracks[0].segments[1].len(), 2);
    assert_eq!(gpx.waypoints.len(), 1);
    assert_eq!(gpx.waypoints[0].name.as_deref(), Some("Başlangıç"));
    let p = gpx.tracks[0].segments[0][1];
    assert_eq!(p.ele, Some(20.0));
    assert_eq!(p.time, Some(1714543230000));
}

#[test]
fn computes_stats() {
    let gpx = parse_gpx(SAMPLE.as_bytes()).unwrap();
    let s = summarize(&gpx, "/tmp/a.gpx", 0, &StatsConfig::default()).unwrap();
    let st = &s.stats;
    // 0.001° enlem ≈ 111.2 m; ilk segment 3 adım, ikinci 1 adım.
    assert!(
        (st.distance_m - 4.0 * 111.2).abs() < 1.0,
        "{}",
        st.distance_m
    );
    assert_eq!(st.duration_ms, Some(330_000));
    // 4 dakikalık duraklama hareket süresine girmez.
    assert_eq!(st.moving_ms, Some(90_000));
    assert_eq!(st.elevation_gain_m, Some(20.0));
    assert_eq!(st.elevation_loss_m, Some(15.0));
    assert_eq!(st.min_ele_m, Some(10.0));
    assert_eq!(st.max_ele_m, Some(31.0));
    assert_eq!(st.segment_count, 2);
    assert_eq!(s.file_name, "a.gpx");
    assert!(st.max_speed_ms.unwrap() > 3.0);
    // Harita çizgileriyle aynı düzende zaman bilgisi gelir.
    assert_eq!(s.times.len(), s.lines.len());
    for (l, t) in s.lines.iter().zip(&s.times) {
        assert_eq!(l.len(), t.len());
    }
    assert_eq!(s.times[0][0], gpx.tracks[0].segments[0][0].time);
}

#[test]
fn routes_used_when_no_tracks() {
    let xml = r#"<gpx><rte><name>R</name>
        <rtept lat="0" lon="0"/><rtept lat="0" lon="0.01"/></rte></gpx>"#;
    let gpx = parse_gpx(xml.as_bytes()).unwrap();
    let s = summarize(&gpx, "r.gpx", 0, &StatsConfig::default()).unwrap();
    assert_eq!(s.route_count, 1);
    assert_eq!(s.name.as_deref(), Some("R"));
    assert!((s.stats.distance_m - 1112.0).abs() < 1.0);
    assert_eq!(s.lines.len(), 1);
    // Zaman bilgisi olmayan dosyada boş gönderilir.
    assert!(s.times.is_empty());
}

#[test]
fn rejects_non_gpx() {
    assert!(parse_gpx(b"<kml></kml>").is_err());
    assert!(parse_gpx(b"not xml <<").is_err());
    let gpx = parse_gpx(b"<gpx></gpx>").unwrap();
    assert!(matches!(
        summarize(&gpx, "x", 0, &StatsConfig::default()),
        Err(LoadError::Empty)
    ));
}

#[test]
fn simplify_keeps_shape() {
    // Düz bir çizgi üzerindeki ara noktalar atılmalı.
    let pts: Vec<Point> = (0..1000)
        .map(|i| Point {
            lat: 0.0,
            lon: i as f64 * 1e-5,
            ..Point::default()
        })
        .collect();
    let out = simplify::douglas_peucker(&pts, 1.0);
    assert_eq!(out.len(), 2);
}

#[test]
fn detail_downsamples() {
    let mut xml = String::from("<gpx><trk><trkseg>");
    for i in 0..20_000 {
        xml.push_str(&format!(
            r#"<trkpt lat="{}" lon="29"><ele>{}</ele><time>2024-01-01T{:02}:{:02}:{:02}Z</time></trkpt>"#,
            40.0 + i as f64 * 1e-5,
            (i % 100) as f32,
            i / 3600,
            (i / 60) % 60,
            i % 60
        ));
    }
    xml.push_str("</trkseg></trk></gpx>");
    let gpx = parse_gpx(xml.as_bytes()).unwrap();
    let d = build_detail(&gpx);
    // Seyreltilmiş örneklere 6 saatin her birinin ilk noktası eklenir.
    assert!((PROFILE_MAX_POINTS..=PROFILE_MAX_POINTS + 6).contains(&d.dist.len()));
    assert!(d.dist.windows(2).all(|w| w[0] <= w[1]));
    assert!(d.speed.iter().any(|s| s.is_some()));
}

#[test]
fn fingerprint_ignores_formatting_and_names() {
    let a = r#"<gpx><metadata><name>A</name></metadata><trk><trkseg>
        <trkpt lat="41.0" lon="29.0"><time>2024-05-01T06:00:00Z</time></trkpt>
        <trkpt lat="41.001" lon="29.0"><time>2024-05-01T06:00:30Z</time></trkpt>
        </trkseg></trk></gpx>"#;
    let b = r#"<?xml version="1.0"?><gpx creator="x"><trk><name>B</name><trkseg>
        <trkpt lon="29.000000" lat="41.000000"><ele>5</ele><time>2024-05-01T06:00:00Z</time></trkpt>
        <trkpt lon="29.000000" lat="41.001000"><time>2024-05-01T06:00:30Z</time></trkpt>
        </trkseg></trk></gpx>"#;
    let c = a.replace("06:00:30", "06:00:31");
    let fa = fingerprint(&parse_gpx(a.as_bytes()).unwrap());
    let fb = fingerprint(&parse_gpx(b.as_bytes()).unwrap());
    let fc = fingerprint(&parse_gpx(c.as_bytes()).unwrap());
    assert_eq!(fa, fb);
    assert_ne!(fa, fc);
}

const SENSORS: &str = r#"<gpx xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
<trk><trkseg>
<trkpt lat="41" lon="29"><ele>10</ele><time>2024-05-01T06:00:00Z</time>
  <extensions><power>200</power><gpxtpx:TrackPointExtension><gpxtpx:atemp>21.5</gpxtpx:atemp><gpxtpx:hr>120</gpxtpx:hr><gpxtpx:cad>80</gpxtpx:cad></gpxtpx:TrackPointExtension></extensions></trkpt>
<trkpt lat="41.001" lon="29"><ele>12</ele><time>2024-05-01T06:00:30Z</time>
  <extensions><power>300</power><gpxtpx:TrackPointExtension><gpxtpx:hr>140</gpxtpx:hr><gpxtpx:cad>90</gpxtpx:cad></gpxtpx:TrackPointExtension></extensions></trkpt>
<trkpt lat="41.002" lon="29"><ele>14</ele><time>2024-05-01T06:01:00Z</time></trkpt>
</trkseg></trk></gpx>"#;

#[test]
fn parses_sensor_extensions() {
    let gpx = parse_gpx(SENSORS.as_bytes()).unwrap();
    let p = gpx.tracks[0].segments[0][0];
    assert_eq!(
        (p.hr, p.cad, p.power, p.temp),
        (Some(120.0), Some(80.0), Some(200.0), Some(21.5))
    );
    let s = summarize(&gpx, "s.gpx", 0, &StatsConfig::default())
        .unwrap()
        .stats;
    assert_eq!(s.avg_hr, Some(130.0));
    assert_eq!(s.max_hr, Some(140.0));
    assert_eq!(s.avg_power, Some(250.0));
    let d = build_detail(&gpx);
    assert_eq!(d.hr, vec![Some(120.0), Some(140.0), None]);
    assert_eq!(d.idx, vec![0, 1, 2]);
    // Sensörsüz dosyada diziler boş gelir.
    assert!(build_detail(&parse_gpx(SAMPLE.as_bytes()).unwrap())
        .hr
        .is_empty());
}

#[test]
fn thresholds_are_configurable() {
    let gpx = parse_gpx(SAMPLE.as_bytes()).unwrap();
    let strict = StatsConfig {
        moving_speed_ms: 5.0,
        elevation_threshold_m: 50.0,
        ..StatsConfig::default()
    };
    let s = summarize(&gpx, "a", 0, &strict).unwrap().stats;
    // 111 m / 30 sn ≈ 3,7 m/s < 5 m/s: hiç hareket yok sayılır.
    assert_eq!(s.moving_ms, Some(0));
    assert_eq!(s.elevation_gain_m, Some(0.0));
}

#[test]
fn range_stats_and_ops() {
    let gpx = parse_gpx(SAMPLE.as_bytes()).unwrap();
    // 7 nokta: ilk segment 0..=4, ikinci 5..=6.
    let r = range_stats(&gpx, 1, 3, &StatsConfig::default());
    assert_eq!(r.point_count, 3);
    assert!((r.distance_m - 111.2).abs() < 1.0);
    let r = range_stats(&gpx, 4, 5, &StatsConfig::default());
    assert_eq!(r.segment_count, 2);
    assert_eq!(r.distance_m, 0.0);

    let t = ops::trim(&gpx, 1, 3).unwrap();
    assert_eq!(
        primary_segments(&t).iter().map(|s| s.len()).sum::<usize>(),
        3
    );
    assert!(t.name.unwrap().contains("kırpılmış"));
    // İşaret noktası ilk noktaya en yakın; kırpılan aralıkta değil.
    assert!(t.waypoints.is_empty());

    let (a, b) = ops::split(&gpx, 2).unwrap();
    assert_eq!(
        primary_segments(&a).iter().map(|s| s.len()).sum::<usize>(),
        3
    );
    assert_eq!(
        primary_segments(&b).iter().map(|s| s.len()).sum::<usize>(),
        5
    );
    assert_eq!(a.waypoints.len(), 1);
    assert!(ops::split(&gpx, 0).is_none());

    let m = ops::merge(vec![b, a], Some("Birleşik".into()));
    assert_eq!(m.tracks.len(), 2);
    // Başlangıç zamanına göre sıralanır.
    assert!(m.tracks[0].name.as_deref().unwrap().contains("1. kısım"));
}

#[test]
fn writer_round_trips() {
    for src in [SAMPLE, SENSORS] {
        let gpx = parse_gpx(src.as_bytes()).unwrap();
        let text = write::write_gpx(&gpx);
        let back = parse_gpx(text.as_bytes()).unwrap();
        assert_eq!(fingerprint(&gpx), fingerprint(&back));
        assert_eq!(back.name, gpx.name);
        assert_eq!(back.waypoints.len(), gpx.waypoints.len());
        let pts = |g: &parse::Gpx| {
            primary_segments(g)
                .iter()
                .flat_map(|s| s.to_vec())
                .collect::<Vec<_>>()
        };
        assert_eq!(pts(&back), pts(&gpx));
    }
}

fn pt(lat: f64, lon: f64, t: i64) -> Point {
    Point {
        lat,
        lon,
        time: Some(t * 1000),
        ..Point::default()
    }
}

#[test]
fn removes_gps_spikes() {
    // 5 m/s ile kuzeye giden iz; ortadaki nokta 500 m doğuya sıçramış.
    let mut seg: Vec<Point> = (0..10)
        .map(|i| pt(41.0 + i as f64 * 4.5e-5, 29.0, i))
        .collect();
    seg[5].lon += 0.006;
    // Bir de akla yatkın olmayan tek sıçrama (yaklaşık 50 km, 1 sn).
    seg.push(pt(41.5, 29.0, 10));
    seg.push(pt(41.0 + 11.0 * 4.5e-5, 29.0, 11));
    let removed = analysis::clean_segment(&mut seg);
    assert_eq!(removed, 2);
    assert!(seg
        .iter()
        .all(|p| (p.lon - 29.0).abs() < 1e-9 && p.lat < 41.1));
    // Düzgün bir viraj silinmez.
    let mut turn: Vec<Point> = (0..10)
        .map(|i| pt(41.0, 29.0 + i as f64 * 6e-5, i))
        .collect();
    turn.extend((1..10).map(|i| pt(41.0 + i as f64 * 4.5e-5, 29.0 + 9.0 * 6e-5, 9 + i)));
    assert_eq!(analysis::clean_segment(&mut turn), 0);
}

#[test]
fn removes_multi_point_jumps_and_bad_edges() {
    // 1,4 m/s ile yürüyüş (doğuya).
    let walk = |i: i64| pt(41.0, 29.0 + i as f64 * 1.67e-5, i);
    // Ortada 3 nokta 400 m kuzeye kaymış.
    let mut seg: Vec<Point> = (0..60).map(walk).collect();
    for p in &mut seg[30..33] {
        p.lat += 0.0036;
    }
    // Başta uydu kilitlenmeden alınmış 2 nokta (2 km uzakta).
    seg[0].lat += 0.018;
    seg[1].lat += 0.018;
    seg[1].lon += 0.001;
    // Sonda kopuk 1 nokta.
    seg.push(pt(41.02, 29.02, 60));
    let removed = analysis::clean_segment(&mut seg);
    assert_eq!(removed, 6);
    assert!(seg.iter().all(|p| (p.lat - 41.0).abs() < 1e-9));

    // Yürüyüş içinde gerçek tren yolculuğu (30 m/s, 5 dk) ve tünelde 2 dk
    // sinyal kaybı silinmez.
    let mut trip: Vec<Point> = (0..60).map(walk).collect();
    let lon0 = trip.last().unwrap().lon;
    trip.extend((1..=300).map(|k| pt(41.0, lon0 + k as f64 * 3.58e-4, 59 + k)));
    let lon1 = trip.last().unwrap().lon;
    trip.push(pt(41.0, lon1 + 0.012, 359 + 120));
    trip.extend((1..30).map(|k| pt(41.0, lon1 + 0.012 + k as f64 * 1.67e-5, 479 + k)));
    let n = trip.len();
    assert_eq!(analysis::clean_segment(&mut trip), 0);
    assert_eq!(trip.len(), n);
}

#[test]
fn keeps_flights_and_bunched_updates() {
    // Yürüyüş, ardından segmentin ortasında 220 m/s uçuş, sonra yine yürüyüş.
    let mut seg: Vec<Point> = (0..30)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1.67e-5, i))
        .collect();
    let lon0 = seg.last().unwrap().lon;
    seg.extend((1..=200).map(|k| pt(41.0 + k as f64 * 1.98e-3, lon0, 29 + k)));
    let lat1 = seg.last().unwrap().lat;
    seg.extend((1..30).map(|k| pt(lat1, lon0 + k as f64 * 1.67e-5, 229 + k)));
    let n = seg.len();
    assert_eq!(analysis::clean_segment(&mut seg), 0);
    assert_eq!(seg.len(), n);

    // Telefonun konumu kümeler hâlinde güncellemesi: aynı konum, sonra 110 m ileri.
    let mut bunched: Vec<Point> = (0..40)
        .map(|i| pt(41.0, 29.0 + (i / 3) as f64 * 1.3e-3, i))
        .collect();
    assert_eq!(analysis::clean_segment(&mut bunched), 0);

    // Segmentin başında eski konum (2000 km uzakta, 1 sn önce) atılır.
    let mut stale: Vec<Point> = vec![pt(50.88, 7.12, 0)];
    stale.extend((1..30).map(|i| pt(40.88, 29.27 + i as f64 * 1e-4, i)));
    assert_eq!(analysis::clean_segment(&mut stale), 1);
    assert!(stale[0].lat < 41.0);
}

#[test]
fn detects_stops_and_activity() {
    // 3,5 m/s (12,6 km/sa).
    let mut seg: Vec<Point> = (0..60)
        .map(|i| pt(41.0 + i as f64 * 3.15e-5, 29.0, i))
        .collect();
    // 5 dakika aynı yerde (küçük titremelerle).
    let last = seg.last().unwrap().lat;
    for k in 1..=30 {
        seg.push(pt(
            last + if k % 2 == 0 { 2e-5 } else { 0.0 },
            29.0,
            59 + k * 10,
        ));
    }
    let t = 59 + 300;
    seg.extend((1..60).map(|i| pt(last + i as f64 * 3.15e-5, 29.0, t + i)));
    let stops = analysis::detect_stops([seg.as_slice()]);
    assert_eq!(stops.len(), 1);
    assert!(stops[0].duration_ms >= 290_000);

    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    // ~12,6 km/sa: koşu.
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert_eq!(s.activity, Activity::Run);
    assert_eq!(s.stops.len(), 1);
    let s = summarize_with(
        &gpx,
        "a.gpx",
        0,
        &StatsConfig::default(),
        Some(Activity::Bike),
    )
    .unwrap();
    assert_eq!(s.activity, Activity::Bike);
    assert!(s.activity_set);
    // Türe göre eşik: araçta 6 km/sa altı durma sayılır.
    let cfg = StatsConfig {
        per_type: true,
        ..StatsConfig::default()
    };
    let (eff, _) = effective_config(&gpx, &cfg, Some(Activity::Car));
    assert!((eff.moving_speed_ms - 6.0 / 3.6).abs() < 1e-9);
}

#[test]
fn reads_fit() {
    let bytes = include_bytes!("../testdata/garmin-fenix-5-bike.fit");
    let gpx = formats::parse_any("FIT", bytes).unwrap();
    let pts: Vec<_> = primary_segments(&gpx)
        .iter()
        .flat_map(|s| s.to_vec())
        .collect();
    assert!(pts.len() > 10, "{}", pts.len());
    assert!(pts
        .iter()
        .all(|p| p.lat.abs() <= 90.0 && p.lon.abs() <= 180.0));
    assert!(pts.iter().any(|p| p.time.is_some()));
    let s = summarize(&gpx, "x.fit", 0, &StatsConfig::default()).unwrap();
    assert!(
        s.stats.distance_m > 10.0,
        "{} m, {} nokta",
        s.stats.distance_m,
        pts.len()
    );
}

#[test]
fn tcx_and_kml_round_trip() {
    let gpx = parse_gpx(SENSORS.as_bytes()).unwrap();
    let pts = |g: &parse::Gpx| {
        primary_segments(g)
            .iter()
            .flat_map(|s| s.to_vec())
            .collect::<Vec<_>>()
    };
    let tcx = formats::parse_tcx(formats::write_tcx(&gpx).as_bytes()).unwrap();
    let (a, b) = (pts(&gpx), pts(&tcx));
    assert_eq!(a.len(), b.len());
    for (x, y) in a.iter().zip(&b) {
        assert_eq!(
            (x.lat, x.lon, x.ele, x.time, x.hr, x.cad, x.power),
            (y.lat, y.lon, y.ele, y.time, y.hr, y.cad, y.power)
        );
    }
    let kml = formats::parse_kml(formats::write_kml(&gpx).as_bytes()).unwrap();
    let k = pts(&kml);
    assert_eq!(k.len(), a.len());
    for (x, y) in a.iter().zip(&k) {
        assert_eq!((x.lat, x.lon, x.time), (y.lat, y.lon, y.time));
    }
    // Zamansız KML LineString ve işaret noktası.
    let simple = r#"<kml><Document><name>D</name><Placemark><name>P</name><Point><coordinates>29,41,5</coordinates></Point></Placemark>
        <Placemark><name>Yol</name><LineString><coordinates>29,41 29.01,41.01</coordinates></LineString></Placemark></Document></kml>"#;
    let g = formats::parse_kml(simple.as_bytes()).unwrap();
    assert_eq!(g.waypoints.len(), 1);
    assert_eq!(g.waypoints[0].name.as_deref(), Some("P"));
    assert_eq!(pts(&g).len(), 2);
    assert!(formats::parse_kml(b"<gpx/>").is_err());
}

#[test]
fn splits_lines_at_recording_gaps() {
    // Yürüyüş, 2 saat 1700 km boşluk (uçuş), yine yürüyüş.
    let mut seg: Vec<Point> = (0..20)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1.67e-5, i))
        .collect();
    seg.extend((0..20).map(|i| pt(50.2, 12.2 + i as f64 * 2.6e-5, 7500 + i)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert_eq!(s.lines.len(), 2);
    assert_eq!(s.times.len(), 2);
    assert_eq!(s.gaps.len(), 1);
    let g = &s.gaps[0];
    assert!(g.distance_m > 1_000_000.0);
    assert_eq!(g.end.unwrap() - g.start.unwrap(), 7481 * 1000);
}

#[test]
fn collapses_long_stays() {
    // Yürüyüş, 1 saat aynı yerde titreme (±100 m, arada 300 m sıçramalar), yürüyüş.
    let mut seg: Vec<Point> = (0..60)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1.67e-5, i))
        .collect();
    let (lat0, lon0) = (41.0, seg.last().unwrap().lon);
    let mut t = 60;
    for k in 0..360 {
        let a = k as f64 * 2.4;
        let r = if k % 37 == 0 {
            2.7e-3
        } else {
            8e-4 * ((k * 7 % 10) as f64 / 10.0)
        };
        seg.push(pt(lat0 + r * a.sin(), lon0 + r * a.cos(), t));
        t += 10;
    }
    seg.extend((1..60).map(|i| pt(41.0, lon0 + i as f64 * 1.67e-5, t + i)));
    let n = seg.len();
    let removed = analysis::collapse_segment_stays(&mut seg);
    assert!(removed > 350, "removed {removed} of {n}");
    // Duraklama iki noktaya indi ve süresi korundu.
    let stops = analysis::detect_stops([seg.as_slice()]);
    assert_eq!(stops.len(), 1);
    assert!(stops[0].duration_ms > 55 * 60 * 1000);

    // Sürekli yürüyüş dokunulmaz.
    let mut walk: Vec<Point> = (0..600)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1.67e-5, i))
        .collect();
    assert_eq!(analysis::collapse_segment_stays(&mut walk), 0);
}

/// Yürüyüş, 2 saat 1700 km boşluk (uçuş), yine yürüyüş.
fn gap_gpx() -> parse::Gpx {
    let mut seg: Vec<Point> = (0..20)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1.67e-5, i))
        .collect();
    seg.extend((0..20).map(|i| pt(50.2, 12.2 + i as f64 * 2.6e-5, 7500 + i)));
    parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    }
}

#[test]
fn gaps_are_not_counted() {
    let gpx = gap_gpx();
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    let st = &s.stats;
    // Yalnızca iki yürüyüş: 19 + 19 adım, ~1,4 + ~1,85 m.
    assert!(st.distance_m < 70.0, "{}", st.distance_m);
    assert!(st.max_speed_ms.unwrap() < 3.0, "{:?}", st.max_speed_ms);
    assert!(st.avg_moving_speed_ms.unwrap() < 3.0);
    assert_eq!(st.segment_count, 1);
    assert_eq!(st.point_count, 40);
    // Aralık istatistiği ve grafik de boşluğu atlar.
    let r = range_stats(&gpx, 0, 39, &StatsConfig::default());
    assert!((r.distance_m - st.distance_m).abs() < 1e-6);
    let d = build_detail(&gpx);
    assert!((d.dist.last().unwrap() - st.distance_m).abs() < 1e-6);
    assert!(d.speed.iter().flatten().all(|v| *v < 10.0), "{:?}", d.speed);
    assert_eq!(d.idx, (0..40).collect::<Vec<u32>>());
}

#[test]
fn detail_marks_gaps_between_samples() {
    // Seyreltilmemiş: boşluk 19. ile 20. örnek arasında.
    let d = build_detail(&gap_gpx());
    assert_eq!(d.gap_after, vec![19]);

    // Seyreltilmiş uzun kayıt: boşluğun uçları örneklere denk gelmese de
    // tek bir kesik, boşluğu kapsayan örnek çiftinde işaretlenir; örnekler
    // arası uzun ama boşluksuz adımlar işaretlenmez.
    let mut seg: Vec<Point> = (0..10_000)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1e-5, i))
        .collect();
    seg.extend((0..10_000).map(|i| pt(50.2, 12.2 + i as f64 * 1e-5, 20_000 + i)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let d = build_detail(&gpx);
    assert!((PROFILE_MAX_POINTS..=PROFILE_MAX_POINTS + 9).contains(&d.idx.len()));
    assert_eq!(d.gap_after.len(), 1);
    let k = d.gap_after[0] as usize;
    assert!(d.idx[k] < 10_000 && d.idx[k + 1] >= 10_000);

    // Boşluksuz kayıtta kesik yok.
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![(0..50)
                .map(|i| pt(41.0, 29.0 + i as f64 * 1e-5, i))
                .collect()],
        }],
        ..Default::default()
    };
    assert!(build_detail(&gpx).gap_after.is_empty());
}

#[test]
fn detail_speed_handles_equal_and_backward_times() {
    // Hepsi aynı zamanlı 60 000 nokta: pencere doğrusal kalmalı.
    let seg: Vec<Point> = (0..60_000)
        .map(|i| pt(41.0 + (i % 7) as f64 * 1e-6, 29.0, 100))
        .collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg.clone()],
        }],
        ..Default::default()
    };
    let t = std::time::Instant::now();
    let d = build_detail(&gpx);
    assert!(d.speed.iter().all(|s| s.is_none()));
    // Geriye giden zamanlar.
    let back: Vec<Point> = (0..60_000)
        .map(|i| pt(41.0 + i as f64 * 1e-6, 29.0, 100_000 - i))
        .collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![back],
        }],
        ..Default::default()
    };
    build_detail(&gpx);
    assert!(analysis::detect_stops([seg.as_slice()]).is_empty());
    assert!(t.elapsed().as_secs() < 5, "{:?}", t.elapsed());
}

/// 400 m'lik atletizm pistinde (84,39 m düzlük, 36,5 m viraj yarıçapı) `s`
/// metredeki nokta.
fn track_point(s: f64, t: i64) -> Point {
    let (straight, r) = (84.39, 36.5);
    let arc = std::f64::consts::PI * r;
    let len = 2.0 * straight + 2.0 * arc;
    let s = s % len;
    let (x, y) = if s < straight {
        (s, 0.0)
    } else if s < straight + arc {
        let a = (s - straight) / r;
        (straight + r * a.sin(), r - r * a.cos())
    } else if s < 2.0 * straight + arc {
        (straight - (s - straight - arc), 2.0 * r)
    } else {
        let a = (s - 2.0 * straight - arc) / r;
        (-r * a.sin(), r + r * a.cos())
    };
    pt(
        41.0 + y / 111_195.0,
        29.0 + x / (111_195.0 * 41f64.to_radians().cos()),
        t,
    )
}

#[test]
fn keeps_running_on_a_track() {
    // 30 dakika 3,3 m/s ile pistte koşu (1 sn aralıkla, ±2 m gürültü).
    let mut seg: Vec<Point> = (0..1800)
        .map(|i| {
            let mut p = track_point(i as f64 * 3.3, i);
            p.lat += ((i * 37 % 11) as f64 - 5.0) * 4e-6;
            p
        })
        .collect();
    let n = seg.len();
    assert_eq!(analysis::collapse_segment_stays(&mut seg), 0);
    assert_eq!(seg.len(), n);
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let p = prepare(gpx, &StatsConfig::default());
    assert_eq!((p.removed, p.collapsed), (0, 0));
    let s = summarize(&p.gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert!(s.stats.distance_m > 5800.0, "{}", s.stats.distance_m);

    // Akıllı kayıtla (5 sn) aynı koşu da korunur.
    let mut sparse: Vec<Point> = (0..360)
        .map(|i| track_point(i as f64 * 16.5, i * 5))
        .collect();
    assert_eq!(analysis::collapse_segment_stays(&mut sparse), 0);
}

#[test]
fn prepared_maps_back_to_raw_points() {
    // prepare 1990 öncesi zamanları bozuk sayar: gerçekçi bir tarihten başlanır.
    let pt = |la: f64, lo: f64, t: i64| pt(la, lo, 1_700_000_000 + t);
    // Kuzeye yürüyüş; 5. nokta sıçrama, ardından 1 saat titreme, yine yürüyüş.
    let mut seg: Vec<Point> = (0..60)
        .map(|i| pt(41.0 + i as f64 * 4.5e-5, 29.0, i))
        .collect();
    seg[5].lon += 0.006;
    let (lat0, mut t) = (seg.last().unwrap().lat, 60);
    for k in 0..360 {
        let a = k as f64 * 2.4;
        let r = 8e-4 * ((k * 7 % 10) as f64 / 10.0);
        seg.push(pt(lat0 + r * a.sin(), 29.0 + r * a.cos(), t));
        t += 10;
    }
    seg.extend((1..20).map(|i| pt(lat0 + i as f64 * 4.5e-5, 29.0, t + i)));
    let raw = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![vec![pt(40.0, 28.0, 0), pt(40.0, 28.0001, 1)], seg.clone()],
        }],
        ..Default::default()
    };
    let p = prepare(raw.clone(), &StatsConfig::default());
    assert_eq!(p.removed, 1);
    assert!(p.collapsed > 300, "{}", p.collapsed);
    let raw_pts: Vec<Point> = primary_segments(&raw)
        .iter()
        .flat_map(|s| s.to_vec())
        .collect();
    let prep_pts: Vec<Point> = primary_segments(&p.gpx)
        .iter()
        .flat_map(|s| s.to_vec())
        .collect();
    assert_eq!(p.len(), prep_pts.len());
    for (i, q) in prep_pts.iter().enumerate() {
        let r = raw_pts[p.raw_index(i).unwrap()];
        // Zamanlar aynı; konum yalnızca duraklamanın iki noktasında farklı.
        assert_eq!(q.time, r.time);
    }
    assert_eq!(p.raw_index(1), Some(1));
    assert_eq!(p.raw_index(2), Some(2));
    // Sıçrama (ham 2 + 5) atlanır.
    assert_eq!(p.raw_index(2 + 5), Some(2 + 6));
    assert_eq!(p.raw_index(p.len()), None);
    // Ham kayıt eşlenen sırayla kırpılır: duraklama tümüyle korunur.
    let end = p.raw_index(p.len() - 1).unwrap();
    let t = ops::trim(&raw, p.raw_index(2).unwrap(), end).unwrap();
    assert_eq!(
        primary_segments(&t).iter().map(|s| s.len()).sum::<usize>(),
        seg.len()
    );
    // Sınırda taşma olmaz.
    assert!(ops::slice_segments(&primary_segments(&raw), 0, usize::MAX).len() == 2);
}

#[test]
fn kml_and_tcx_edge_cases() {
    // Geçersiz koordinatlar atılır; bozuk gx:coord sonraki zamanları kaydırmaz;
    // iz adı izin Placemark'ından gelir.
    let kml = r#"<kml><Document>
        <Placemark><name>Gezi</name><gx:Track>
          <when>2024-05-01T06:00:00Z</when><when>2024-05-01T06:00:10Z</when><when>2024-05-01T06:00:20Z</when>
          <gx:coord>29 41 5</gx:coord><gx:coord>NaN 41 5</gx:coord><gx:coord>29.001 41 inf</gx:coord>
        </gx:Track></Placemark>
        <Placemark><name>Nokta</name><Point><coordinates>29,41</coordinates></Point></Placemark>
        <Placemark><name>Kötü</name><Point><coordinates>nan,41</coordinates></Point></Placemark>
        </Document></kml>"#;
    let g = formats::parse_kml(kml.as_bytes()).unwrap();
    assert_eq!(g.tracks[0].name.as_deref(), Some("Gezi"));
    let seg = &g.tracks[0].segments[0];
    assert_eq!(seg.len(), 1);
    assert_eq!(seg[0].time, Some(1714543200000));
    assert_eq!(g.waypoints.len(), 1);
    let kml = kml.replace("29.001 41 inf", "29.001 41 7");
    let g = formats::parse_kml(kml.as_bytes()).unwrap();
    let seg = &g.tracks[0].segments[0];
    assert_eq!(seg.len(), 2);
    assert_eq!(seg[1].time, Some(1714543220000));

    // Yüksekliği olmayan nokta KML'de 0 m yazılmaz.
    let mut gpx = parse_gpx(SAMPLE.as_bytes()).unwrap();
    gpx.tracks[0].segments[0][1].ele = None;
    let text = formats::write_kml(&gpx);
    assert!(
        !text.contains(" 0</gx:coord>") && !text.contains(",0\n"),
        "{text}"
    );
    let back = formats::parse_kml(text.as_bytes()).unwrap();
    assert_eq!(back.tracks[0].segments[0][1].ele, None);
    assert_eq!(back.tracks[0].segments[0][0].ele, Some(10.0));

    // TCX: mesafe segmentler boyunca sürer; turda süre ve mesafe var.
    let tcx = formats::write_tcx(&parse_gpx(SAMPLE.as_bytes()).unwrap());
    assert!(
        tcx.contains("<TotalTimeSeconds>330.0</TotalTimeSeconds>"),
        "{tcx}"
    );
    let lap_m: f64 = tcx
        .split("<DistanceMeters>")
        .nth(1)
        .and_then(|s| s.split('<').next())
        .and_then(|s| s.parse().ok())
        .unwrap();
    let last_m: f64 = tcx
        .rsplit("<DistanceMeters>")
        .next()
        .and_then(|s| s.split('<').next())
        .and_then(|s| s.parse().ok())
        .unwrap();
    assert!((lap_m - 4.0 * 111.2).abs() < 1.0, "{lap_m}");
    assert!((last_m - lap_m).abs() < 0.2, "{last_m} {lap_m}");
    let bad = tcx.replacen("<LatitudeDegrees>41", "<LatitudeDegrees>NaN", 1);
    let g = formats::parse_tcx(bad.as_bytes()).unwrap();
    assert_eq!(
        primary_segments(&g).iter().map(|s| s.len()).sum::<usize>(),
        6
    );
}

#[test]
fn fit_round_trip() {
    let src = std::fs::read("testdata/garmin-fenix-5-bike.fit").unwrap();
    let gpx = formats::parse_fit(&src).unwrap();
    let bytes = formats::write_fit(&gpx, Activity::Bike);
    // Başlık ve CRC doğru, okuyucu (fitparser) kabul ediyor.
    let back = formats::parse_fit(&bytes).unwrap();
    let pts = |g: &parse::Gpx| -> Vec<Point> {
        g.tracks
            .iter()
            .flat_map(|t| t.segments.iter().flatten())
            .copied()
            .collect()
    };
    let (a, b) = (pts(&gpx), pts(&back));
    assert_eq!(a.len(), b.len());
    for (p, q) in a.iter().zip(&b) {
        assert!((p.lat - q.lat).abs() < 1e-6 && (p.lon - q.lon).abs() < 1e-6);
        assert_eq!(p.time.map(|t| t / 1000), q.time.map(|t| t / 1000));
        assert_eq!(p.hr, q.hr);
        match (p.ele, q.ele) {
            (Some(x), Some(y)) => assert!((x - y).abs() < 0.3),
            (x, y) => assert_eq!(x.is_some(), y.is_some()),
        }
    }
}

/// Yazılan FIT dosyasındaki `kind` mesajlarının `field` alanları.
fn fit_fields(bytes: &[u8], kind: fitparser::profile::MesgNum, field: &str) -> Vec<String> {
    fitparser::from_bytes(bytes)
        .unwrap()
        .iter()
        .filter(|r| r.kind() == kind)
        .filter_map(|r| {
            r.fields()
                .iter()
                .find(|f| f.name() == field)
                .map(|f| f.value().to_string())
        })
        .collect()
}

fn fpt(lat: f64, lon: f64, time: Option<i64>) -> Point {
    Point {
        lat,
        lon,
        time,
        ..Default::default()
    }
}

#[test]
fn fit_keeps_segments() {
    let t0 = 1_700_000_000_000;
    let seg = |lat: f64, t: i64| -> Vec<Point> {
        (0..5)
            .map(|i| fpt(lat + i as f64 * 0.0001, 29.0, Some(t + i * 1000)))
            .collect()
    };
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg(41.0, t0), seg(41.001, t0 + 600_000)],
        }],
        ..Default::default()
    };
    let bytes = formats::write_fit(&gpx, Activity::Walk);
    use fitparser::profile::MesgNum;
    // Her segment ayrı tur; arada zamanlayıcı durdu/başladı.
    assert_eq!(fit_fields(&bytes, MesgNum::Lap, "start_time").len(), 2);
    assert_eq!(
        fit_fields(&bytes, MesgNum::Session, "num_laps"),
        vec!["2".to_owned()]
    );
    assert_eq!(
        fit_fields(&bytes, MesgNum::Event, "event_type"),
        ["start", "stop_all", "start", "stop_all"]
    );
    let back = formats::parse_fit(&bytes).unwrap();
    let lens: Vec<usize> = back.tracks[0].segments.iter().map(Vec::len).collect();
    assert_eq!(lens, vec![5, 5]);
    assert_eq!(back.tracks[0].segments[1][0].time, Some(t0 + 600_000));
}

#[test]
fn fit_without_times_uses_now() {
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![vec![fpt(41.0, 29.0, None), fpt(41.0001, 29.0, None)]],
        }],
        ..Default::default()
    };
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis() as i64;
    let back = formats::parse_fit(&formats::write_fit(&gpx, Activity::Walk)).unwrap();
    let times: Vec<i64> = back.tracks[0].segments[0]
        .iter()
        .map(|p| p.time.unwrap())
        .collect();
    assert!((times[0] - now).abs() < 5_000, "{} {now}", times[0]);
    assert_eq!(times[1] - times[0], 1000);
}

#[test]
fn fit_clamps_long_durations() {
    // 60 gün süren, kopukluğu olmayan bir kayıt (49,7 günü aşar).
    let t0 = 1_700_000_000_000;
    let day = 86_400_000;
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![vec![
                fpt(41.0, 29.0, Some(t0)),
                fpt(41.0, 29.0, Some(t0 + 60 * day)),
            ]],
        }],
        ..Default::default()
    };
    let bytes = formats::write_fit(&gpx, Activity::Walk);
    use fitparser::profile::MesgNum;
    for field in ["total_elapsed_time", "total_timer_time"] {
        let v = fit_fields(&bytes, MesgNum::Session, field);
        assert_eq!(v.len(), 1, "{field}");
        let secs: f64 = v[0].parse().unwrap();
        assert!((secs - 4_294_967.294).abs() < 0.01, "{field} {secs}");
    }
}

#[test]
fn hourly_buckets_match_totals() {
    // 3 saat süren yürüyüş, arada 1678 km'lik bir uçuş boşluğu.
    let mut seg: Vec<Point> = (0..5400)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1.67e-5, i * 2))
        .collect();
    seg.extend((0..600).map(|i| pt(50.2, 12.2 + i as f64 * 1.67e-5, 20_000 + i * 2)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert!(s.hours.len() >= 4, "{:?}", s.hours.len());
    let d: f64 = s.hours.iter().map(|h| h[1]).sum();
    let m: f64 = s.hours.iter().map(|h| h[2]).sum();
    assert!(
        (d - s.stats.distance_m).abs() < 1.0,
        "{d} vs {}",
        s.stats.distance_m
    );
    assert_eq!(m as i64, s.stats.moving_ms.unwrap_or(0));
    assert!(s.hours.windows(2).all(|w| w[0][0] < w[1][0]));
}

#[test]
fn hour_first_points_follow_hours() {
    // Saat başından 30 dk önce başlayan, 2,5 saat süren kayıt.
    let seg: Vec<Point> = (0..9000)
        .map(|i| pt(41.0 + i as f64 * 1e-5, 29.0, 1800 + i))
        .collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert!(s.visits.is_empty());
    let firsts = hour_first_points(&gpx, &s.hours);
    assert_eq!(firsts.len(), s.hours.len());
    assert_eq!(firsts.len(), 3);
    assert_eq!(firsts[0], (0, [29.0, 41.0]));
    // İkinci saatin ilk noktası 3600. saniyedeki nokta.
    assert_eq!(firsts[1].0, HOUR_MS);
    assert!((firsts[1].1[1] - (41.0 + 1800.0 * 1e-5)).abs() < 1e-9);
    // Listede olmayan saat atlanır.
    assert!(hour_first_points(&gpx, &[[5.0 * HOUR_MS as f64, 0.0, 0.0]]).is_empty());
}

#[test]
fn hourly_buckets_include_last_point_hour() {
    // Son noktası tek başına bir sonraki saate düşen segment; ardından
    // boşluktan sonra yalnızca son noktası yeni saatte olan ikinci parça.
    let seg = vec![
        pt(41.0, 29.0, 3000),
        pt(41.0, 29.001, 3500),
        pt(41.0, 29.002, 3700),
    ];
    let seg2 = vec![
        pt(41.5, 29.5, 3 * 3600 + 3000),
        pt(41.5, 29.501, 4 * 3600 + 10),
    ];
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg, seg2],
        }],
        ..Default::default()
    };
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    let hours: Vec<i64> = s.hours.iter().map(|h| h[0] as i64).collect();
    assert_eq!(
        hours,
        [0, HOUR_MS, 3 * HOUR_MS, 4 * HOUR_MS],
        "{:?}",
        s.hours
    );
    // Yalnızca son noktanın düştüğü saatlerin mesafesi 0.
    assert_eq!(s.hours[1][1], 0.0);
    assert_eq!(s.hours[3][1], 0.0);
    let firsts = hour_first_points(&gpx, &s.hours);
    assert_eq!(firsts.len(), 4);
    assert_eq!(firsts[1], (HOUR_MS, [29.002, 41.0]));
}

#[test]
fn streaming_writers_match_string_writers() {
    let gpx = parse::Gpx {
        name: Some("A & B".into()),
        tracks: vec![parse::Track {
            name: Some("iz".into()),
            segments: vec![vec![pt(41.0, 29.0, 0), pt(41.001, 29.0, 60)]],
        }],
        ..Default::default()
    };
    let mut buf = Vec::new();
    write::write_gpx_to(&gpx, &mut buf).unwrap();
    assert_eq!(String::from_utf8(buf).unwrap(), write::write_gpx(&gpx));
    let mut buf = Vec::new();
    formats::write_kml_to(&gpx, &mut buf).unwrap();
    assert_eq!(String::from_utf8(buf).unwrap(), formats::write_kml(&gpx));
    let mut buf = Vec::new();
    formats::write_tcx_to(&gpx, &mut buf).unwrap();
    assert_eq!(String::from_utf8(buf).unwrap(), formats::write_tcx(&gpx));
    // G/Ç hatası döndürülür.
    struct Full;
    impl std::io::Write for Full {
        fn write(&mut self, _: &[u8]) -> std::io::Result<usize> {
            Err(std::io::Error::other("dolu"))
        }
        fn flush(&mut self) -> std::io::Result<()> {
            Ok(())
        }
    }
    assert!(write::write_gpx_to(&gpx, &mut Full).is_err());
}

#[test]
fn macos_copy_suffixed_extensions() {
    use formats::{format_of_ext, is_supported_ext};
    assert_eq!(format_of_ext("gpx 2"), Some("gpx"));
    assert_eq!(format_of_ext("GPX 13"), Some("gpx"));
    assert_eq!(format_of_ext("fit 2"), Some("fit"));
    assert_eq!(format_of_ext("gpx"), Some("gpx"));
    assert_eq!(format_of_ext("gpx copy"), None);
    assert_eq!(format_of_ext("gpx "), None);
    assert!(!is_supported_ext("txt 2"));
}

#[test]
fn hour_points_skip_points_next_to_flight_gaps() {
    // Yerde 2 saat, 2 saatlik uçuş boşluğu, inişte boşluğun hemen ardından
    // havada tek nokta (ardından yine boşluk), sonra yerde.
    let mut seg: Vec<Point> = (0..24).map(|k| pt(40.9, 29.3, k * 300)).collect();
    let land = 4 * 3600;
    seg.push(pt(50.2, 12.2, land + 60)); // havada, iki uçuş boşluğu arasında
    seg.push(pt(50.97, 8.0, land + 1800)); // 117 km, 29 dk: yine uçuş hızı
    seg.extend((1..24).map(|k| pt(50.97, 8.0 + k as f64 * 1e-4, land + 1800 + k * 120)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let hours: Vec<[f64; 3]> = (0..6).map(|h| [(h * 3_600_000) as f64, 0.0, 0.0]).collect();
    let pts = hour_first_points(&gpx, &hours);
    // 4. saatte havadaki nokta değil, inişten sonraki yer noktası.
    let h4 = pts.iter().find(|(h, _)| *h == 4 * 3_600_000).unwrap().1;
    assert!((h4[1] - 50.97).abs() < 1e-6, "{h4:?}");
}

#[test]
fn hour_points_see_through_segment_boundaries() {
    // İnişte kayıt ikiye bölünmüş: ilk segment aynı noktada iki kez biter
    // (0 m), ikinci segment uçuş hızında sürer.
    let mut a: Vec<Point> = (0..10)
        .map(|k| pt(50.2, 12.0 - k as f64 * 0.02, 1800 + k))
        .collect();
    let last = *a.last().unwrap();
    a.push(Point {
        time: Some(last.time.unwrap() + 1000),
        ..last
    });
    let b: Vec<Point> = (0..60)
        .map(|k| pt(50.2, last.lon - (k + 1) as f64 * 0.003, 1811 + k))
        .collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![a, b],
        }],
        ..Default::default()
    };
    let hours = vec![[0.0, 0.0, 0.0]];
    assert!(hour_first_points(&gpx, &hours).is_empty());
}

#[test]
fn jumps_between_segments_are_gaps() {
    // Konum geçmişi gibi her parçası ayrı segment olan kayıt: uçuş iki
    // segmentin arasında.
    let a: Vec<Point> = (0..5).map(|k| pt(40.89, 29.29, k * 600)).collect();
    let b: Vec<Point> = (0..5).map(|k| pt(50.2, 12.2, 7600 + k * 600)).collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![a, b],
        }],
        ..Default::default()
    };
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert_eq!(s.gaps.len(), 1);
    assert!(s.gaps[0].distance_m > 1_600_000.0);
    // Mesafeye katılmaz.
    assert!(s.stats.distance_m < 1.0);
}

#[test]
fn removes_segments_teleported_far_away() {
    // prepare 1990 öncesi zamanları bozuk sayar: gerçekçi bir tarihten başlanır.
    let pt = |la: f64, lo: f64, t: i64| pt(la, lo, 1_700_000_000 + t);
    // İstanbul'da kayıt; 3 segment boyunca önce okyanusta, sonra Boston'da
    // (GPS hatası); sonra yine İstanbul.
    let ist = |k: i64| pt(41.06, 28.98 + k as f64 * 1e-4, k * 60);
    let a: Vec<Point> = (0..30).map(ist).collect();
    let pac: Vec<Point> = (0..3)
        .map(|k| pt(42.34, -175.59, 1800 + 120 + k * 10))
        .collect();
    let bos1: Vec<Point> = (0..2)
        .map(|k| pt(42.366, -71.02, 1800 + 135 + k * 30))
        .collect();
    let bos2: Vec<Point> = (0..150)
        .map(|k| pt(42.366, -71.019, 1800 + 200 + k * 60))
        .collect();
    let back: Vec<Point> = (0..30).map(|k| ist(200 + k)).collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![a, pac, bos1, bos2, back],
        }],
        ..Default::default()
    };
    let p = prepare(gpx, &StatsConfig::default());
    let segs = &p.gpx.tracks[0].segments;
    // Ortadaki üç segment atılır (uçtakiler duraklama sadeleştirmesiyle
    // kısalabilir ama boşalmaz).
    let lens: Vec<usize> = segs.iter().map(|s| s.len()).collect();
    assert_eq!(&lens[1..4], &[0, 0, 0], "{lens:?}");
    assert!(lens[0] > 0 && lens[4] > 0, "{lens:?}");
    assert_eq!(p.removed, 155);
    let s = summarize(&p.gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    let b = s.stats.bbox.unwrap();
    assert!(b[0] > 28.0, "{b:?}");

    // Gerçek uçuş (gidip orada kalınan) silinmez.
    let there: Vec<Point> = (0..30)
        .map(|k| pt(50.9, 7.0 + k as f64 * 1e-4, 9000 + k * 60))
        .collect();
    let fly = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![(0..30).map(ist).collect(), there],
        }],
        ..Default::default()
    };
    assert_eq!(prepare(fly, &StatsConfig::default()).removed, 0);
}

#[test]
fn sparse_records_get_a_longer_gap_threshold() {
    // 12 dakikada bir nokta alan konum geçmişi: her adım ~5 km'lik sürüş,
    // boşluk değil. Kayıt 3 saat kesilip 20 km ötede sürdüğünde boşluk var.
    let mut a: Vec<Point> = (0..20)
        .map(|k| pt(41.0, 29.0 + k as f64 * 0.06, k * 720))
        .collect();
    a.extend((0..20).map(|k| pt(41.0, 30.4 + k as f64 * 0.06, 19 * 720 + 3 * 3600 + k * 720)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![a],
        }],
        ..Default::default()
    };
    let s = summarize(&gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert_eq!(s.gaps.len(), 1);
    assert!(s.stats.distance_m > 180_000.0);
    // Ama haritada 12 dakikalık 5 km'lik adımlar düz çizgiyle birleştirilmez
    // (şehri kat eden çizgiler).
    assert!(s.lines.iter().all(|l| l.len() < 2), "{:?}", s.lines.len());
}

#[test]
fn detail_keeps_every_recorded_hour() {
    // Uzun duraklar ve seyrek günler: mesafeye göre seyreltme onları
    // atabilir; her kayıtlı saatin ilk noktası örneklerde kalır.
    let mut seg: Vec<Point> = (0..20_000)
        .map(|i| pt(41.0, 29.0 + i as f64 * 1e-5, i))
        .collect();
    // Sonraki 10 gün: günde bir kez yerinde tek nokta.
    seg.extend((1..=10).map(|k| pt(41.0, 29.2, 20_000 + k * 86_400)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let d = build_detail(&gpx);
    let days: std::collections::BTreeSet<i64> = d
        .time
        .iter()
        .flatten()
        .map(|t| t.div_euclid(86_400_000))
        .collect();
    assert_eq!(days.len(), 11);
}

#[test]
fn fit_running_cadence_round_trips() {
    // Kayıtta adım/dk (171); FIT'e tek bacak (85 + 0,5) yazılır, okununca
    // yine 171 olur.
    let seg: Vec<Point> = (0..5)
        .map(|k| Point {
            cad: Some(171.0),
            ..pt(41.0, 29.0 + k as f64 * 1e-4, 1_700_000_000 + k)
        })
        .collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let back = formats::parse_fit(&formats::write_fit(&gpx, Activity::Run)).unwrap();
    let cads: Vec<Option<f32>> = back.tracks[0].segments[0].iter().map(|p| p.cad).collect();
    assert!(cads.iter().all(|c| *c == Some(171.0)), "{cads:?}");
    // Bisiklette kadans olduğu gibi yazılır.
    let back = formats::parse_fit(&formats::write_fit(&gpx, Activity::Bike)).unwrap();
    assert_eq!(back.tracks[0].segments[0][0].cad, Some(171.0));
}

#[test]
fn fit_keeps_real_times_after_untimed_points() {
    let t = 1_700_000_000;
    let mut seg: Vec<Point> = (0..2)
        .map(|k| Point {
            time: None,
            ..pt(41.0, 29.0 + k as f64 * 1e-4, 0)
        })
        .collect();
    seg.extend((0..2).map(|k| pt(41.0, 29.0002 + k as f64 * 1e-4, t + k)));
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let back = formats::parse_fit(&formats::write_fit(&gpx, Activity::Bike)).unwrap();
    let times: Vec<i64> = back.tracks[0].segments[0]
        .iter()
        .map(|p| p.time.unwrap() / 1000 - t)
        .collect();
    assert_eq!(times, vec![-2, -1, 0, 1]);
}

#[test]
fn merge_and_trim_keep_tracks_and_routes() {
    let trk = |name: &str, t0: i64| parse::Track {
        name: Some(name.into()),
        segments: vec![(0..3)
            .map(|k| pt(41.0, 29.0 + k as f64 * 1e-4, t0 + k))
            .collect()],
    };
    let a = parse::Gpx {
        tracks: vec![trk("T1", 0), trk("T2", 100)],
        routes: vec![trk("R", 0)],
        ..Default::default()
    };
    let b = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            ..trk("", 1000)
        }],
        name: Some("B".into()),
        ..Default::default()
    };
    let cut = ops::trim(&a, 1, 4).unwrap();
    assert_eq!(cut.routes.len(), 1);
    let m = ops::merge(vec![b, a], None);
    let names: Vec<_> = m
        .tracks
        .iter()
        .map(|t| t.name.clone().unwrap_or_default())
        .collect();
    assert_eq!(names, vec!["T1", "T2", "B"]);
    assert_eq!(m.routes.len(), 1);
}

#[test]
fn tcx_gives_every_point_a_time_and_kml_writes_single_points() {
    let t = 1_700_000_000;
    let untimed = |lon: f64| Point {
        time: None,
        ..pt(41.0, lon, 0)
    };
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: Some("a<b".into()),
            segments: vec![
                vec![untimed(29.0), pt(41.0, 29.001, t), untimed(29.002)],
                vec![pt(41.0, 29.01, t + 100)],
            ],
        }],
        ..Default::default()
    };
    let tcx = formats::write_tcx(&gpx);
    assert_eq!(
        tcx.matches("<Trackpoint>").count(),
        tcx.matches("<Time>").count()
    );
    let back = formats::parse_tcx(tcx.as_bytes()).unwrap();
    let times: Vec<i64> = back
        .tracks
        .iter()
        .flat_map(|t| t.segments.iter().flatten())
        .map(|p| p.time.unwrap() / 1000 - t)
        .collect();
    assert_eq!(times, vec![-1, 0, 1, 100]);

    let kml = formats::write_kml(&gpx);
    assert!(kml.contains("<name>a&lt;b</name>"));
    assert!(kml.contains("<Point><coordinates>29.01,41</coordinates></Point>"));
}

#[test]
fn kml_keeps_sensor_data() {
    let mut seg: Vec<Point> = (0..3)
        .map(|k| Point {
            hr: Some(120.0 + k as f32),
            power: Some(200.0),
            ..pt(41.0, 29.0 + k as f64 * 1e-4, 1_700_000_000 + k)
        })
        .collect();
    seg[1].hr = None;
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let kml = formats::write_kml(&gpx);
    assert!(!kml.contains("cadence"), "{kml}");
    let back = formats::parse_kml(kml.as_bytes()).unwrap();
    let pts = &back.tracks[0].segments[0];
    let hr: Vec<_> = pts.iter().map(|p| p.hr).collect();
    assert_eq!(hr, vec![Some(120.0), None, Some(122.0)]);
    assert!(pts
        .iter()
        .all(|p| p.power == Some(200.0) && p.cad.is_none()));
}

#[test]
fn parses_iso_8601_variants() {
    let utc7 = parse::parse_time("2024-01-01T07:00:00Z");
    assert!(utc7.is_some());
    for s in [
        "2024-01-01T10:00:00+0300",
        "2024-01-01T10:00:00+03",
        "2024-01-01T10:00:00+03:00",
        "2024-01-01T10:00:00.000+0300",
        "2024-01-01T07:00:00 Z",
        "2024-01-01T07:00Z",
        "2024-01-01t07:00:00z",
        "2024-01-01 07:00:00",
    ] {
        assert_eq!(parse::parse_time(s), utc7, "{s}");
    }
    assert_eq!(parse::parse_time("2024-01-01T07:00"), utc7);
    assert_eq!(parse::parse_time("dün"), None);
}

#[test]
fn sparse_steps_count_as_moving_time() {
    // 15 dakikada bir nokta, adım başına ~1 km: yürüyüş.
    let seg: Vec<Point> = (0..20)
        .map(|k| pt(41.0 + k as f64 * 0.009, 29.0, k * 900))
        .collect();
    let s = track_stats(&[&seg], &StatsConfig::default());
    let moving_h = s.moving_ms.unwrap_or(0) as f64 / 3_600_000.0;
    assert!((moving_h - 4.75).abs() < 0.01, "{moving_h}");
    let v = s.avg_moving_speed_ms.unwrap() * 3.6;
    assert!((3.5..4.5).contains(&v), "{v}");
}

#[test]
fn range_stats_use_the_whole_record_gap_rule() {
    // 1 sn'lik 300 nokta, 12 dk / 3 km'lik bir adım, sonra 5 dk'da bir 400
    // nokta: kaydın kuralında (15 dk) o adım boşluk değil; grafikle aynı.
    let mut seg: Vec<Point> = (0..300)
        .map(|k| pt(41.0, 29.0 + k as f64 * 1e-5, k))
        .collect();
    let last = seg[299];
    seg.push(pt(41.027, last.lon, 299 + 720));
    for k in 1..400 {
        seg.push(pt(41.027 + k as f64 * 1e-3, last.lon, 299 + 720 + k * 300));
    }
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let d = build_detail(&gpx);
    let k = d.idx.iter().position(|&i| i >= 310).unwrap();
    let chart = d.dist[k] - d.dist[0];
    let st = range_stats(&gpx, 0, d.idx[k] as usize, &StatsConfig::default());
    assert!(
        (st.distance_m - chart).abs() < 1.0,
        "{} {}",
        st.distance_m,
        chart
    );
}

#[test]
fn kml_keeps_times_of_partly_timed_segments() {
    let t = 1_700_000_000;
    let untimed = |lon: f64| Point {
        time: None,
        ..pt(41.0, lon, 0)
    };
    let seg = vec![
        pt(41.0, 29.000, t),
        pt(41.0, 29.001, t + 1),
        pt(41.0, 29.002, t + 2),
        untimed(29.003),
        untimed(29.004),
        pt(41.0, 29.005, t + 5),
        pt(41.0, 29.006, t + 6),
    ];
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let kml = formats::write_kml(&gpx);
    assert_eq!(kml.matches("<gx:Track>").count(), 2, "{kml}");
    assert_eq!(kml.matches("<LineString>").count(), 1);
    let back = formats::parse_kml(kml.as_bytes()).unwrap();
    let timed = back.tracks[0]
        .segments
        .iter()
        .flatten()
        .filter(|p| p.time.is_some())
        .count();
    assert_eq!(timed, 5);
}

#[test]
fn detail_speed_handles_sparse_points_and_jumps_after_stops() {
    // 12 dakikada bir nokta, adım başına 5 km (25 km/sa): her noktada hız var.
    let sparse: Vec<Point> = (0..10)
        .map(|k| pt(41.0 + k as f64 * 0.045, 29.0, k * 720))
        .collect();
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![sparse],
        }],
        ..Default::default()
    };
    let d = build_detail(&gpx);
    assert!(d.speed.iter().all(|v| v.is_some()), "{:?}", d.speed);
    let v = d.speed[5].unwrap();
    assert!((20.0..30.0).contains(&v), "{v}");

    // Durakta 40 dk nokta yok; sonra 1 sn'de 300 m'lik konum düzeltmesi ve
    // 10 m/sn sürüş: grafikte ~1000 km/sa'lik sıçrama olmamalı.
    let mut seg: Vec<Point> = (0..30)
        .map(|k| pt(41.0, 29.0 + k as f64 * 1e-4, k))
        .collect();
    let t0 = 29 + 2400;
    seg.push(pt(41.0, 29.0029, t0));
    seg.push(pt(41.0027, 29.0029, t0 + 1));
    for k in 1..40 {
        seg.push(pt(41.0027 + k as f64 * 9e-5, 29.0029, t0 + 1 + k));
    }
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let d = build_detail(&gpx);
    let max = d.speed.iter().flatten().fold(0.0f32, |m, v| m.max(*v));
    assert!(max < 200.0, "{max}");
}

#[test]
fn flight_altitude_is_not_an_elevation_record() {
    // Yerde 100 m; sonra 10 dk uçuş (10 km yükseklik, 800 km/sa), uçuşun
    // sonunda neredeyse duran bir nokta 6.600 m'de; sonra yine yerde.
    let ground = |k: i64, t: i64| Point {
        ele: Some(100.0 + (k % 3) as f32),
        ..pt(41.0, 29.0 + k as f64 * 1e-4, t)
    };
    let mut seg: Vec<Point> = (0..30).map(|k| ground(k, k * 10)).collect();
    for k in 0..20 {
        seg.push(Point {
            ele: Some(10_000.0),
            ..pt(41.0, 29.1 + k as f64 * 0.02, 300 + k * 9)
        });
    }
    let last = *seg.last().unwrap();
    seg.push(Point {
        ele: Some(6600.0),
        ..pt(41.0, last.lon + 1e-5, 300 + 20 * 9)
    });
    seg.extend((0..30).map(|k| Point {
        ele: Some(100.0),
        ..pt(41.0, last.lon + 0.01 + k as f64 * 1e-4, 2000 + k * 10)
    }));
    let s = track_stats(&[&seg], &StatsConfig::default());
    assert!(s.max_ele_m.unwrap() < 200.0, "{:?}", s.max_ele_m);
    assert!(
        s.elevation_gain_m.unwrap_or(0.0) < 50.0,
        "{:?}",
        s.elevation_gain_m
    );
}

#[test]
fn reads_google_location_history_formats() {
    use crate::google::{is_google_file_name, parse_google};
    // Eski Records.json: zaman ISO ya da ms; doğruluğu kötü nokta atılır.
    let records = r#"{"locations":[
        {"latitudeE7":410000000,"longitudeE7":290000000,"timestamp":"2019-06-04T08:00:00.000Z","accuracy":10,"altitude":50},
        {"latitudeE7":410100000,"longitudeE7":290100000,"timestampMs":"1559635260000","accuracy":20},
        {"latitudeE7":420000000,"longitudeE7":300000000,"timestamp":"2019-06-04T08:02:00Z","accuracy":5000}
    ]}"#;
    let g = parse_google(records.as_bytes()).unwrap();
    let pts = &g.tracks[0].segments[0];
    assert_eq!(pts.len(), 2);
    assert_eq!(pts[0].ele, Some(50.0));
    assert!(g
        .name
        .as_deref()
        .unwrap()
        .starts_with("Google konum geçmişi 2019-06-04"));

    // Anlamsal aylık dosya: yolculuk yolu ve durak.
    let semantic = r#"{"timelineObjects":[
        {"activitySegment":{"startLocation":{"latitudeE7":410000000,"longitudeE7":290000000},
          "endLocation":{"latitudeE7":410500000,"longitudeE7":290500000},
          "duration":{"startTimestamp":"2019-06-04T08:00:00Z","endTimestamp":"2019-06-04T09:00:00Z"},
          "waypointPath":{"waypoints":[{"latE7":410200000,"lngE7":290200000}]}}},
        {"placeVisit":{"location":{"latitudeE7":410500000,"longitudeE7":290500000,"name":"Ev"},
          "duration":{"startTimestamp":"2019-06-04T09:00:00Z","endTimestamp":"2019-06-04T18:00:00Z"}}}
    ]}"#;
    let g = parse_google(semantic.as_bytes()).unwrap();
    let pts = &g.tracks[0].segments[0];
    assert_eq!(pts.len(), 4, "{pts:?}");
    assert!(pts.windows(2).all(|w| w[0].time <= w[1].time));

    // Android Zaman Çizelgesi.
    let android = r#"[
        {"startTime":"2024-05-01T10:00:00.000+03:00","endTime":"2024-05-01T11:00:00.000+03:00",
         "activity":{"start":"geo:41.0,29.0","end":"geo:41.05,29.05"}},
        {"startTime":"2024-05-01T10:00:00.000+03:00","endTime":"2024-05-01T12:00:00.000+03:00",
         "timelinePath":[{"point":"geo:41.02,29.02","durationMinutesOffsetFromStartTime":"20"}]}
    ]"#;
    let g = parse_google(android.as_bytes()).unwrap();
    assert_eq!(g.tracks[0].segments[0].len(), 3);

    // iOS Zaman Çizelgesi.
    let ios = r#"{"semanticSegments":[{"startTime":"2024-05-01T10:00:00+03:00","endTime":"2024-05-01T11:00:00+03:00",
        "timelinePath":[{"point":"41.0°, 29.0°","time":"2024-05-01T10:05:00+03:00"}]}],
        "rawSignals":[{"position":{"LatLng":"41.01°, 29.01°","accuracyMeters":12,"timestamp":"2024-05-01T10:06:00+03:00"}}]}"#;
    let g = parse_google(ios.as_bytes()).unwrap();
    assert_eq!(g.tracks[0].segments[0].len(), 2);

    assert!(parse_google(br#"{"name":"baska bir json"}"#).is_err());
    // Bozuk zaman damgaları çökertmez, atılır.
    let bad = br#"{"locations":[{"latitudeE7":410000000,"longitudeE7":290000000,"timestampMs":"99999999999999999"},
        {"latitudeE7":410000000,"longitudeE7":290000000,"timestamp":"2019-06-04T08:00:00Z"}]}"#;
    assert_eq!(parse_google(bad).unwrap().tracks[0].segments[0].len(), 1);
    let huge = br#"[{"startTime":"2024-05-01T10:00:00Z","timelinePath":[{"point":"geo:41,29","durationMinutesOffsetFromStartTime":"153722867280912930"}]}]"#;
    assert!(parse_google(huge).is_err());
    assert!(is_google_file_name("Records.json"));
    assert!(is_google_file_name("2019_JUNE.json"));
    assert!(is_google_file_name("location-history.json"));
    assert!(!is_google_file_name("package.json"));
}

#[test]
fn splits_location_history_by_month() {
    use crate::google::{parse_google, split_by_month};
    // Telefonun yeni dışa aktarımı (Android 2024+ ve iOS aynı biçim): durak ve yol.
    let json = r#"{"semanticSegments":[
        {"startTime":"2024-05-31T20:00:00+00:00","endTime":"2024-05-31T22:00:00+00:00",
         "visit":{"topCandidate":{"placeLocation":{"latLng":"41.0°, 29.0°"}}}},
        {"startTime":"2024-06-01T08:00:00+00:00","endTime":"2024-06-01T09:00:00+00:00",
         "timelinePath":[{"point":"41.01°, 29.01°","time":"2024-06-01T08:10:00+00:00"},
                         {"point":"41.02°, 29.02°","time":"2024-06-01T08:20:00+00:00"}]},
        {"startTime":"2024-08-02T08:00:00+00:00","endTime":"2024-08-02T09:00:00+00:00",
         "activity":{"start":{"latLng":"40.0°, 30.0°"},"end":{"latLng":"40.1°, 30.1°"}}}
    ],"userLocationProfile":{}}"#;
    let months = split_by_month(parse_google(json.as_bytes()).unwrap(), |_, _| 0);
    let keys: Vec<&str> = months.iter().map(|(k, _)| k.as_str()).collect();
    assert_eq!(keys, ["2024-05", "2024-06", "2024-08"]);
    let len = |g: &crate::parse::Gpx| g.tracks[0].segments[0].len();
    let may = len(&months[0].1);
    assert_eq!(len(&months[1].1), 2);
    // İstanbul (UTC+3): 31 Mayıs 22:00 UTC yerelde 1 Haziran 01:00'dir.
    let local = split_by_month(parse_google(json.as_bytes()).unwrap(), |_, _| 3 * 3_600_000);
    let keys: Vec<&str> = local.iter().map(|(k, _)| k.as_str()).collect();
    assert_eq!(keys, ["2024-05", "2024-06", "2024-08"]);
    assert_eq!(len(&local[0].1), may - 1);
    assert_eq!(len(&local[1].1), 3);
    // Ay sınırından uzak noktalar için fark hiç sorulmaz.
    let asked = std::cell::Cell::new(0);
    split_by_month(parse_google(json.as_bytes()).unwrap(), |_, _| {
        asked.set(asked.get() + 1);
        0
    });
    assert_eq!(asked.get(), may + 2);
    assert_eq!(
        months[2].1.name.as_deref(),
        Some("Google konum geçmişi 2024-08")
    );
}

#[test]
fn dem_replaces_and_interpolates_elevation() {
    // 1 km düz yol, GPS yüksekliği gürültülü; arazi 100 m'den 200 m'ye çıkıyor.
    let seg: Vec<Point> = (0..=100)
        .map(|k| Point {
            ele: Some(if k % 2 == 0 { 50.0 } else { 300.0 }),
            ..pt(41.0, 29.0 + k as f64 * 0.000119, k)
        })
        .collect();
    let mut gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let mut asked = 0;
    let n = dem::apply_dem::<()>(&mut gpx, |coords| {
        asked += coords.len();
        Ok(coords
            .iter()
            .map(|&(_, lon)| Some(100.0 + (lon - 29.0) / 0.0119 * 100.0))
            .collect())
    })
    .unwrap();
    assert_eq!(n, 101);
    assert!(asked < 30, "{asked}");
    let pts = &gpx.tracks[0].segments[0];
    assert!((pts[0].ele.unwrap() - 100.0).abs() < 0.5);
    assert!((pts[100].ele.unwrap() - 200.0).abs() < 0.5);
    assert!((pts[50].ele.unwrap() - 150.0).abs() < 2.0);
    let s = track_stats(&[pts], &StatsConfig::default());
    assert!(
        (s.elevation_gain_m.unwrap() - 100.0).abs() < 5.0,
        "{:?}",
        s.elevation_gain_m
    );
}

#[test]
fn snap_fills_road_between_sparse_points() {
    // 250 seyrek nokta (her biri 1 dk arayla); "servis" her noktayı 0.0001°
    // kuzeye kaydırır ve aradaki yola iki ara nokta koyar.
    let seg: Vec<Point> = (0..250)
        .map(|k| Point {
            ele: Some(k as f32),
            ..pt(41.0, 29.0 + k as f64 * 0.01, k * 60)
        })
        .collect();
    let mut gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let mut calls = Vec::new();
    let n = snap::snap_to_roads::<()>(&mut gpx, |input| {
        calls.push(input.len());
        let snapped: Vec<_> = input
            .iter()
            .map(|&(la, lo, _)| Some((la + 0.0001, lo)))
            .collect();
        let legs = input
            .windows(2)
            .map(|w| {
                let (a, b) = (w[0], w[1]);
                Some(vec![
                    (a.0 + 0.0001, a.1),
                    (a.0 + 0.0011, a.1 + (b.1 - a.1) / 3.0),
                    (a.0 + 0.0011, a.1 + 2.0 * (b.1 - a.1) / 3.0),
                    (b.0 + 0.0001, b.1),
                ])
            })
            .collect();
        Ok(snap::Matched { snapped, legs })
    })
    .unwrap();
    assert_eq!(calls, vec![100, 100, 52]);
    assert_eq!(n, 250);
    let pts = &gpx.tracks[0].segments[0];
    // 250 asıl nokta + 249 arada iki nokta.
    assert_eq!(pts.len(), 250 + 249 * 2);
    assert!(pts.windows(2).all(|w| w[0].time < w[1].time));
    assert!((pts[0].lat - 41.0001).abs() < 1e-9);
    // İlk ara noktanın zamanı ve yüksekliği yol boyunca dağıtıldı.
    let t = pts[1].time.unwrap();
    assert!(t > 0 && t < 60_000, "{t}");
    assert!(pts[1].ele.unwrap() > 0.0 && pts[1].ele.unwrap() < 1.0);
    assert!(snap::median_step_m(&gpx).unwrap() < 400.0);
}

#[test]
fn delete_range_and_move_point() {
    let seg = |a: i64, n: i64| {
        (a..a + n)
            .map(|k| pt(41.0, 29.0 + k as f64 * 0.001, k))
            .collect::<Vec<_>>()
    };
    let mut gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg(0, 5), seg(5, 3)],
        }],
        ..Default::default()
    };
    // Birinci segmentin sonu ve ikincinin tamamı.
    assert_eq!(ops::delete_range(&mut gpx, 3, 7), 5);
    assert_eq!(gpx.tracks[0].segments.len(), 1);
    assert_eq!(gpx.tracks[0].segments[0].len(), 3);
    assert!(ops::move_point(&mut gpx, 1, 40.5, 30.5));
    assert_eq!(gpx.tracks[0].segments[0][1].lat, 40.5);
    assert!(!ops::move_point(&mut gpx, 3, 0.0, 0.0));
}

#[test]
fn mask_zones_cuts_segments_around_private_places() {
    let pts: Vec<Point> = (0..11)
        .map(|k| pt(41.0, 29.0 + k as f64 * 0.001, k))
        .collect();
    let mut gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![pts],
        }],
        ..Default::default()
    };
    // Ortadaki noktanın 200 m çevresi (± ~2 nokta).
    let n = ops::mask_zones(&mut gpx, &[(41.0, 29.005, 200.0)]);
    assert_eq!(n, 5);
    let segs = &gpx.tracks[0].segments;
    assert_eq!(segs.len(), 2);
    assert_eq!(segs[0].len() + segs[1].len(), 6);
    assert_eq!(ops::mask_zones(&mut gpx, &[]), 0);
}

#[test]
fn kml_tcx_entities_and_spaced_coordinates() {
    use crate::formats::parse_any;
    let kml = br#"<kml><Document><Placemark><name>Fish &amp; Chips</name><LineString><coordinates>29.0, 41.0, 10 29.1, 41.1, 12</coordinates></LineString></Placemark></Document></kml>"#;
    let g = parse_any("kml", kml).unwrap();
    assert_eq!(g.tracks[0].name.as_deref(), Some("Fish & Chips"));
    assert_eq!(g.tracks[0].segments[0].len(), 2);
    // Denetim karakteri yazılan GPX'e geçmez.
    assert_eq!(crate::write::esc("a\u{1}b & c"), "ab &amp; c");
}

#[test]
fn stops_across_antimeridian_stay_in_place() {
    // Fiji'de 180. boylamın iki yanında 40 dakikalık duraklama.
    let lons = [179.9998, 179.9999, -179.9999, 179.9998, -179.9998];
    let seg: Vec<Point> = lons
        .iter()
        .enumerate()
        .map(|(k, &lon)| Point {
            lat: -16.8,
            lon,
            time: Some(1_700_000_000_000 + k as i64 * 600_000),
            ..Default::default()
        })
        .collect();
    let stops = analysis::detect_stops([seg.as_slice()]);
    assert_eq!(stops.len(), 1);
    assert!(stops[0].lon.abs() > 179.99, "{}", stops[0].lon);
    let mut s2 = seg.clone();
    analysis::collapse_segment_stays(&mut s2);
    assert!(s2.iter().all(|p| p.lon.abs() > 179.99), "{s2:?}");
}

#[test]
fn in_place_edits_keep_the_rest_of_the_file() {
    use crate::patch::patch_gpx;
    let text = r#"<?xml version="1.0"?>
<gpx version="1.1" creator="Garmin" xmlns:gpxx="http://www.garmin.com/xmlschemas/GpxExtensions/v3">
  <metadata><name>Sabah</name><desc>Kuşlarla dolu &amp; sisli</desc><link href="https://ornek.com"><text>Fotoğraflar</text></link></metadata>
  <wpt lat="41.0" lon="29.0"><name>Çeşme</name><sym>Water Source</sym><cmt>soğuk</cmt></wpt>
  <rte><name>Plan</name><rtept lat="41.0" lon="29.0"><name>Sola dön</name></rtept><rtept lat="41.1" lon="29.1"><name>Varış</name></rtept></rte>
  <trk><name>Sabah</name><type>hiking</type>
    <trkseg>
      <trkpt lat="41.0" lon="29.0"><ele>10</ele><time>2024-05-01T08:00:00Z</time><extensions><gpxx:Speed>1.2</gpxx:Speed></extensions></trkpt>
      <trkpt lat="41.001" lon="29.001"><ele>11</ele><time>2024-05-01T08:01:00Z</time></trkpt>
      <trkpt lat="41.002" lon="29.002"><time>2024-05-01T08:02:00Z</time></trkpt>
      <trkpt lat="41.003" lon="29.003"/>
    </trkseg>
  </trk>
</gpx>"#;
    let base = parse::parse_gpx(text.as_bytes()).unwrap();
    let keeps = |out: &str| {
        for s in [
            "<desc>Kuşlarla dolu &amp; sisli</desc>",
            "<sym>Water Source</sym>",
            "<cmt>soğuk</cmt>",
            "<name>Sola dön</name>",
            "<type>hiking</type>",
            "<gpxx:Speed>1.2</gpxx:Speed>",
            "https://ornek.com",
        ] {
            assert!(out.contains(s), "{s} kayboldu:\n{out}");
        }
    };
    // Nokta taşıma.
    let mut g = base.clone();
    g.tracks[0].segments[0][1].lat = 41.0015;
    let out = patch_gpx(text, &g).unwrap();
    keeps(&out);
    assert!(out.contains(r#"<trkpt lat="41.0015" lon="29.001">"#));
    assert_eq!(
        parse::parse_gpx(out.as_bytes()).unwrap().tracks[0].segments[0][1].lat,
        41.0015
    );
    // Yükseklik: var olan değişir, olmayana eklenir (boş öğe de açılır).
    let mut g = base.clone();
    for p in g.tracks[0].segments[0].iter_mut() {
        p.ele = Some(20.5);
    }
    let out = patch_gpx(text, &g).unwrap();
    keeps(&out);
    let back = parse::parse_gpx(out.as_bytes()).unwrap();
    assert!(
        back.tracks[0].segments[0]
            .iter()
            .all(|p| p.ele == Some(20.5)),
        "{out}"
    );
    // Silme: kalan noktaların metni (eklentisi) korunur.
    let mut g = base.clone();
    g.tracks[0].segments[0].remove(2);
    g.tracks[0].segments[0].remove(1);
    let out = patch_gpx(text, &g).unwrap();
    keeps(&out);
    assert_eq!(
        parse::parse_gpx(out.as_bytes()).unwrap().tracks[0].segments[0].len(),
        2
    );
    // Geometri baştan değişti (yola oturtma): segment yeniden yazılır, gerisi kalır.
    let mut g = base.clone();
    g.tracks[0].segments[0] = (0..6)
        .map(|k| Point {
            lat: 41.0 + k as f64 * 0.0005,
            lon: 29.0,
            time: Some(1_714_550_400_000 + k * 30_000),
            ..Default::default()
        })
        .collect();
    let out = patch_gpx(text, &g).unwrap();
    assert!(
        out.contains("<desc>Kuşlarla dolu &amp; sisli</desc>")
            && out.contains("<type>hiking</type>")
            && out.contains("<name>Sola dön</name>")
    );
    assert_eq!(
        parse::parse_gpx(out.as_bytes()).unwrap().tracks[0].segments[0].len(),
        6
    );
    // Yapı değiştiyse (işaret noktası silindi) yama yapılmaz.
    let mut g = base.clone();
    g.waypoints.clear();
    assert!(patch_gpx(text, &g).is_none());
}

#[test]
fn implausible_point_times_are_ignored() {
    let text = r#"<gpx><trk><trkseg>
      <trkpt lat="41" lon="29"><time>1970-01-01T00:00:00Z</time></trkpt>
      <trkpt lat="41.001" lon="29.001"><time>2024-05-01T08:00:00Z</time></trkpt>
      <trkpt lat="41.002" lon="29.002"><time>2024-05-01T08:05:00Z</time></trkpt>
    </trkseg></trk></gpx>"#;
    let p = prepare(
        parse::parse_gpx(text.as_bytes()).unwrap(),
        &StatsConfig::default(),
    );
    let s = summarize(&p.gpx, "a.gpx", 0, &StatsConfig::default()).unwrap();
    assert_eq!(s.stats.start_time, Some(1_714_550_400_000));
    assert_eq!(s.stats.end_time, Some(1_714_550_700_000));
}

#[test]
fn walk_after_long_stay_is_kept() {
    // 15 dakika bir kapının önünde (±8 m titreme), ardından yakındaki sokak
    // bloğunun çevresinde 1,3 m/sn yürüyüş, sonra uzaklaşma.
    let m = 1.0 / 111_320.0;
    let lon_m = m / (41.0f64).to_radians().cos();
    let at = |x: f64, y: f64| (41.0 + y * m, 29.0 + x * lon_m);
    let mut seg = Vec::new();
    let mut t = 1_700_000_000_000i64;
    for k in 0..90 {
        let (la, lo) = at(((k * 7) % 17) as f64 - 8.0, ((k * 5) % 13) as f64 - 6.0);
        seg.push(Point {
            lat: la,
            lon: lo,
            time: Some(t),
            ..Default::default()
        });
        t += 10_000;
    }
    // Blok: 150 m doğu, 80 m kuzey, 150 m batı, 80 m güney (5 sn'de 6,5 m).
    let corners: [(f64, f64); 5] = [
        (0.0, 0.0),
        (150.0, 0.0),
        (150.0, 80.0),
        (0.0, 80.0),
        (0.0, 0.0),
    ];
    let mut walk = Vec::new();
    for w in corners.windows(2) {
        let (a, b) = (w[0], w[1]);
        let len = (b.0 - a.0).hypot(b.1 - a.1);
        let n = (len / 6.5).round() as usize;
        for s in 0..n {
            let f = s as f64 / n as f64;
            walk.push((a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f));
        }
    }
    for (x, y) in &walk {
        let (la, lo) = at(*x, *y);
        seg.push(Point {
            lat: la,
            lon: lo,
            time: Some(t),
            ..Default::default()
        });
        t += 5_000;
    }
    for k in 1..60 {
        let (la, lo) = at(0.0, -(k as f64) * 6.5);
        seg.push(Point {
            lat: la,
            lon: lo,
            time: Some(t),
            ..Default::default()
        });
        t += 5_000;
    }
    let mut s2 = seg.clone();
    analysis::collapse_segment_stays(&mut s2);
    // Bloğun uzak köşesi (150 m doğu, 80 m kuzey) izde kalmalı.
    let (la, lo) = at(150.0, 80.0);
    let far = Point {
        lat: la,
        lon: lo,
        ..Default::default()
    };
    let nearest = s2
        .iter()
        .map(|p| stats::haversine_m(p, &far))
        .fold(f64::INFINITY, f64::min);
    assert!(
        nearest < 15.0,
        "blok yürüyüşü silindi: en yakın nokta {nearest:.0} m, {} nokta kaldı",
        s2.len()
    );
    // Bekleme yine de sadeleşir.
    assert!(s2.len() < seg.len() - 50, "{} / {}", s2.len(), seg.len());
}

#[test]
fn sparse_walk_around_block_is_kept() {
    // Telefon/konum geçmişi gibi seyrek kayıt (dakikada bir nokta): 120×80 m
    // bloğun çevresinde iki tur yürüyüş (1,2 m/sn), sonra uzaklaşma.
    let m = 1.0 / 111_320.0;
    let lon_m = m / (41.0f64).to_radians().cos();
    let at = |x: f64, y: f64| Point {
        lat: 41.0 + y * m,
        lon: 29.0 + x * lon_m,
        ..Default::default()
    };
    let perim = [(0.0, 0.0), (120.0, 0.0), (120.0, 80.0), (0.0, 80.0)];
    let pos = |d: f64| {
        let d = d % 400.0;
        let lens = [120.0, 80.0, 120.0, 80.0];
        let mut acc = 0.0;
        for i in 0..4 {
            if d <= acc + lens[i] {
                let f = (d - acc) / lens[i];
                let (a, b) = (perim[i], perim[(i + 1) % 4]);
                return (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f);
            }
            acc += lens[i];
        }
        perim[0]
    };
    let mut seg = Vec::new();
    let mut t = 1_700_000_000_000i64;
    for k in 0..=12 {
        let (x, y) = pos(k as f64 * 72.0);
        seg.push(Point {
            time: Some(t),
            ..at(x, y)
        });
        t += 60_000;
    }
    for k in 1..10 {
        seg.push(Point {
            time: Some(t),
            ..at(0.0, -(k as f64) * 70.0)
        });
        t += 60_000;
    }
    let mut s2 = seg.clone();
    analysis::collapse_segment_stays(&mut s2);
    let far = at(120.0, 80.0);
    let nearest = s2
        .iter()
        .map(|p| stats::haversine_m(p, &far))
        .fold(f64::INFINITY, f64::min);
    assert!(
        nearest < 40.0,
        "blok yürüyüşü silindi: en yakın nokta {nearest:.0} m, {} / {} nokta kaldı",
        s2.len(),
        seg.len()
    );
}

#[test]
fn walk_into_long_stay_is_kept() {
    // Gerçek kayıttaki gibi: 1 sn'de 1,3 m hızla 240 m yürüyüp bir kapının
    // önünde 10 dakika durmak. Duraklamanın merkezi noktalarla kayarken
    // varış yolunu da yutmamalı; yoksa iz binaların içinden kestirir.
    let m = 1.0 / 111_320.0;
    let lon_m = m / (41.0f64).to_radians().cos();
    let at = |x: f64, y: f64| (41.0 + y * m, 29.0 + x * lon_m);
    let mut seg = Vec::new();
    let mut t = 1_700_000_000_000i64;
    for k in 0..185 {
        let (la, lo) = at(0.0, k as f64 * 1.3);
        seg.push(Point {
            lat: la,
            lon: lo,
            time: Some(t),
            ..Default::default()
        });
        t += 1_000;
    }
    for k in 0..600 {
        let (la, lo) = at(
            ((k * 7) % 17) as f64 - 8.0,
            240.0 + ((k * 5) % 13) as f64 - 6.0,
        );
        seg.push(Point {
            lat: la,
            lon: lo,
            time: Some(t),
            ..Default::default()
        });
        t += 1_000;
    }
    let mut s2 = seg.clone();
    let removed = analysis::collapse_segment_stays(&mut s2);
    assert!(removed > 500, "duraklama sadeleşmeli: {removed}");
    // Yürüyüşün ortası (120 m kuzey) izde kalmalı.
    let (la, lo) = at(0.0, 120.0);
    let mid = Point {
        lat: la,
        lon: lo,
        ..Default::default()
    };
    let nearest = s2
        .iter()
        .map(|p| stats::haversine_m(p, &mid))
        .fold(f64::INFINITY, f64::min);
    assert!(
        nearest < 5.0,
        "varış yolu silindi: en yakın nokta {nearest:.0} m"
    );
}

#[test]
fn slow_drive_and_walk_around_long_stay_are_kept() {
    // Gerçek kayıttaki gibi (1 sn aralık): park yeri ararken bloğun çevresinde
    // 3 m/sn tur, park, bekleme yerine 100 m yürüyüş, 90 dakika bekleme,
    // arabaya dönüş. Bekleme penceresi tura ve yürüyüşe taşmamalı.
    let m = 1.0 / 111_320.0;
    let lon_m = m / (41.0f64).to_radians().cos();
    let at = |x: f64, y: f64| Point {
        lat: 41.0 + y * m,
        lon: 29.0 + x * lon_m,
        ..Default::default()
    };
    let mut seg = Vec::new();
    let mut t = 1_700_000_000_000i64;
    let go = |seg: &mut Vec<Point>, t: &mut i64, from: (f64, f64), to: (f64, f64), v: f64| {
        let n = ((to.0 - from.0).hypot(to.1 - from.1) / v).round().max(1.0) as usize;
        for s in 0..n {
            let f = s as f64 / n as f64;
            seg.push(Point {
                time: Some(*t),
                ..at(from.0 + (to.0 - from.0) * f, from.1 + (to.1 - from.1) * f)
            });
            *t += 1_000;
        }
    };
    // Bekleme yeri (0, 0); blok 100 m kuzeyde, 150 m x 100 m.
    let block = [
        (0.0, 100.0),
        (0.0, 200.0),
        (-150.0, 200.0),
        (-150.0, 100.0),
        (0.0, 100.0),
    ];
    go(&mut seg, &mut t, (0.0, 0.0), block[0], 3.0);
    for w in block.windows(2) {
        go(&mut seg, &mut t, w[0], w[1], 3.0);
    }
    // 3 dakika park, sonra bekleme yerine yürüyüş.
    for _ in 0..180 {
        seg.push(Point {
            time: Some(t),
            ..at(0.0, 100.0)
        });
        t += 1_000;
    }
    go(&mut seg, &mut t, (0.0, 100.0), (0.0, 0.0), 1.2);
    let mut s = 0;
    while s < 90 * 60 {
        let p = at(((s * 7) % 9) as f64 - 4.0, ((s * 5) % 7) as f64 - 3.0);
        seg.push(Point { time: Some(t), ..p });
        t += 1_000;
        s += 1;
    }
    go(&mut seg, &mut t, (0.0, 0.0), (0.0, 100.0), 1.2);
    let n = seg.len();
    let removed = analysis::collapse_segment_stays(&mut seg);
    assert!(removed > 5000, "bekleme sadeleşmeli: {removed} / {n}");
    // Bloğun uzak köşesi ve yürüyüşün ortası izde kalmalı.
    for (x, y) in [(-150.0, 200.0), (0.0, 50.0)] {
        let q = at(x, y);
        let nearest = seg
            .iter()
            .map(|p| stats::haversine_m(p, &q))
            .fold(f64::INFINITY, f64::min);
        assert!(
            nearest < 5.0,
            "({x}, {y}) silindi: en yakın nokta {nearest:.0} m"
        );
    }
}

const RICH_GPX: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Garmin" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
  <metadata><name>Sabah</name><desc>Kuşlarla dolu &amp; sisli</desc><author><name>Ayşe</name></author><time>2024-05-01T07:00:00Z</time></metadata>
  <wpt lat="41.0" lon="29.0"><name>Çeşme</name><sym>Water Source</sym><desc>soğuk</desc></wpt>
  <wpt lat="41.004" lon="29.004"><name>Tepe</name><sym>Summit</sym></wpt>
  <trk><name>Sabah</name><desc>Orman yolu</desc><type>hiking</type><extensions><gpxx:TrackExtension xmlns:gpxx="http://www.garmin.com/xmlschemas/GpxExtensions/v3"><gpxx:DisplayColor>Red</gpxx:DisplayColor></gpxx:TrackExtension></extensions>
    <trkseg>
      <trkpt lat="41.0" lon="29.0"><ele>10</ele><time>2024-05-01T08:00:00Z</time><sat>7</sat><extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>120</gpxtpx:hr><gpxtpx:speed>1.4</gpxtpx:speed></gpxtpx:TrackPointExtension></extensions></trkpt>
      <trkpt lat="41.001" lon="29.001"><ele>11</ele><time>2024-05-01T08:01:00Z</time><hdop>0.9</hdop></trkpt>
      <trkpt lat="41.002" lon="29.002"><ele>12</ele><time>2024-05-01T08:02:00Z</time><sat>9</sat></trkpt>
    </trkseg>
    <trkseg>
      <trkpt lat="41.003" lon="29.003"><ele>13</ele><time>2024-05-01T08:10:00Z</time><sat>8</sat></trkpt>
      <trkpt lat="41.004" lon="29.004"><ele>14</ele><time>2024-05-01T08:11:00Z</time><sat>6</sat></trkpt>
    </trkseg>
  </trk>
</gpx>"#;

#[test]
fn trim_and_split_keep_the_original_fields() {
    let g = parse::parse_gpx(RICH_GPX.as_bytes()).unwrap();
    // Kırpma: 2. noktadan 4. noktaya (iki segmente yayılır).
    let new = ops::trim(&g, 1, 3).unwrap();
    let out = keep::slice(RICH_GPX, 1, 3, &new).expect("özgün metinden kırpılmalı");
    for s in [
        "<desc>Kuşlarla dolu &amp; sisli</desc>",
        "<author><name>Ayşe</name></author>",
        "<desc>Orman yolu</desc>",
        "<type>hiking</type>",
        "<gpxx:DisplayColor>Red</gpxx:DisplayColor>",
        "<hdop>0.9</hdop>",
        "<sat>9</sat>",
        "<sat>8</sat>",
        "xmlns:gpxtpx",
        "<name>Sabah (kırpılmış)</name>",
        "<time>2024-05-01T08:01:00Z</time></metadata>",
    ] {
        assert!(out.contains(s), "{s} yok:\n{out}");
    }
    // Aralık dışındaki noktalar ve işaret noktası gitti.
    for s in ["<sat>7</sat>", "<sat>6</sat>", "Çeşme", "<gpxtpx:hr>"] {
        assert!(!out.contains(s), "{s} kalmamalıydı:\n{out}");
    }
    let back = parse::parse_gpx(out.as_bytes()).unwrap();
    assert_eq!(back.tracks, new.tracks);
    assert_eq!(back.tracks[0].segments.len(), 2);
    assert_eq!(back.waypoints, new.waypoints);
    assert_eq!(back.name.as_deref(), Some("Sabah (kırpılmış)"));

    // Bölme: iki parça da kendi noktalarını ve alanlarını taşır.
    let (a, b) = ops::split(&g, 2).unwrap();
    let oa = keep::slice(RICH_GPX, 0, 2, &a).unwrap();
    let ob = keep::slice(RICH_GPX, 2, 4, &b).unwrap();
    assert!(oa.contains("<gpxtpx:hr>120</gpxtpx:hr>") && oa.contains("<sat>9</sat>"));
    assert!(!oa.contains("<sat>8</sat>") && oa.contains("Çeşme") && !oa.contains("Summit"));
    assert!(ob.contains("<sat>9</sat>") && ob.contains("<sat>6</sat>") && ob.contains("Summit"));
    assert!(ob.contains("<name>Sabah (2. kısım)</name>") && ob.contains("<type>hiking</type>"));
    assert_eq!(parse::parse_gpx(ob.as_bytes()).unwrap().tracks, b.tracks);

    // BOM'lu ve CRLF satır sonlu dosya (Windows'ta kaydedilmiş).
    let bom = format!("\u{feff}{}", RICH_GPX.replace('\n', "\r\n"));
    let out = keep::slice(&bom, 1, 3, &new).expect("BOM'lu dosya da korunmalı");
    assert!(out.contains("<hdop>0.9</hdop>") && !out.starts_with('\u{feff}'));
}

#[test]
fn merge_keeps_the_original_fields() {
    // İkinci dosya aynı uzantı için başka önek kullanır ve daha erken başlar.
    let other = r#"<?xml version="1.0"?>
<gpx version="1.1" creator="Strava" xmlns="http://www.topografix.com/GPX/1/1" xmlns:ns3="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
 <trk>
  <type>cycling</type>
  <trkseg>
   <trkpt lat="40.0" lon="28.0"><time>2024-04-30T08:00:00Z</time><extensions><ns3:TrackPointExtension><ns3:cad>80</ns3:cad></ns3:TrackPointExtension></extensions></trkpt>
   <trkpt lat="40.001" lon="28.001"><time>2024-04-30T08:01:00Z</time></trkpt>
  </trkseg>
 </trk>
</gpx>"#;
    let parts = vec![
        parse::parse_gpx(RICH_GPX.as_bytes()).unwrap(),
        parse::parse_gpx(other.as_bytes()).unwrap(),
    ];
    let order = ops::merge_order(&parts);
    assert_eq!(order, vec![1, 0]);
    let texts: Vec<&str> = order.iter().map(|&i| [RICH_GPX, other][i]).collect();
    let new = ops::merge(parts, Some("Hafta sonu".into()));
    let out = keep::merge(&texts, &new).expect("özgün metinlerden birleşmeli");
    for s in [
        "xmlns:ns3=\"http://www.garmin.com/xmlschemas/TrackPointExtension/v1\"",
        "<ns3:cad>80</ns3:cad>",
        "<type>cycling</type>",
        "<gpxtpx:hr>120</gpxtpx:hr>",
        "<desc>Orman yolu</desc>",
        "<sym>Summit</sym>",
        "<hdop>0.9</hdop>",
        "<name>Hafta sonu</name>",
    ] {
        assert!(out.contains(s), "{s} yok:\n{out}");
    }
    let back = parse::parse_gpx(out.as_bytes()).unwrap();
    assert_eq!(back.tracks, new.tracks);
    assert_eq!(back.tracks[0].segments[0][0].cad, Some(80.0));

    // Aynı önek iki farklı adrese bağlıysa taşınan öğe kendi bildirimini alır.
    let clash = other.replace(
        "xmlns:ns3=\"http://www.garmin.com/xmlschemas/TrackPointExtension/v1\"",
        "xmlns:ns3=\"http://www.garmin.com/xmlschemas/TrackPointExtension/v1\" xmlns:gpxtpx=\"urn:baska\"",
    );
    let parts = vec![
        parse::parse_gpx(RICH_GPX.as_bytes()).unwrap(),
        parse::parse_gpx(clash.as_bytes()).unwrap(),
    ];
    let new = ops::merge(parts, None);
    let out = keep::merge(&[clash.as_str(), RICH_GPX], &new).expect("çakışan önekle birleşmeli");
    assert!(out.contains("<trk xmlns:gpxtpx=\"http"), "{out}");
    assert!(out.contains("<desc>Orman yolu</desc>"));
    // Tamamen başka bir öneksiz ad alanı birleştirilemez.
    let foreign = other.replace("http://www.topografix.com/GPX/1/1", "urn:baska");
    let parts = vec![
        parse::parse_gpx(RICH_GPX.as_bytes()).unwrap(),
        parse::parse_gpx(foreign.as_bytes()).unwrap(),
    ];
    let new = ops::merge(parts, None);
    assert!(keep::merge(&[foreign.as_str(), RICH_GPX], &new).is_none());
}

#[test]
fn keep_falls_back_when_structure_differs() {
    // Yalnızca rota: ops rotayı ize çevirir, özgün metinden kurulamaz.
    let route = r#"<gpx version="1.1"><rte><name>Plan</name><rtept lat="41" lon="29"/><rtept lat="41.1" lon="29.1"/><rtept lat="41.2" lon="29.2"/></rte></gpx>"#;
    let g = parse::parse_gpx(route.as_bytes()).unwrap();
    let new = ops::trim(&g, 0, 1).unwrap();
    assert!(keep::slice(route, 0, 1, &new).is_none());
    // GPX 1.0: ad ve zaman kökte.
    let v10 = r#"<gpx version="1.0"><name>Eski</name><time>2020-01-01T00:00:00Z</time><trk><trkseg><trkpt lat="41" lon="29"><time>2020-01-01T10:00:00Z</time><course>90</course></trkpt><trkpt lat="41.1" lon="29.1"><time>2020-01-01T10:01:00Z</time><course>91</course></trkpt></trkseg></trk></gpx>"#;
    let g = parse::parse_gpx(v10.as_bytes()).unwrap();
    let new = ops::trim(&g, 1, 1).unwrap();
    let out = keep::slice(v10, 1, 1, &new).expect("GPX 1.0 de korunmalı");
    assert!(out.contains("<course>91</course>") && !out.contains("<course>90</course>"));
    assert!(out.contains("<name>Eski (kırpılmış)</name>"), "{out}");
}

/// Kuzeye doğru, saniyede bir nokta: (süre sn, hız m/s) parçaları.
fn north_track(parts: &[(i64, f64)]) -> Vec<Point> {
    let mut out = Vec::new();
    let (mut t, mut y) = (0i64, 0.0f64);
    for &(secs, v) in parts {
        for _ in 0..secs {
            out.push(pt(41.0 + y / 111_195.0, 29.0, t));
            t += 1;
            y += v;
        }
    }
    out
}

#[test]
fn legs_split_walk_bus_walk() {
    use crate::legs::{detect_legs, Mode};
    // 5 dk yürüyüş, 2 dk durakta bekleme, trafik ışıklarında duran 10 dk
    // otobüs (her 2 dakikada 30 sn durur), 4 dk yürüyüş.
    let mut parts = vec![(300, 1.3), (120, 0.0)];
    for _ in 0..5 {
        parts.push((90, 9.0));
        parts.push((30, 0.0));
    }
    parts.push((240, 1.3));
    let seg = north_track(&parts);
    let legs = detect_legs(&[&seg], Activity::Unknown);
    let modes: Vec<Mode> = legs.iter().map(|l| l.mode).collect();
    assert_eq!(modes, [Mode::Foot, Mode::Vehicle, Mode::Foot], "{legs:?}");
    // Otobüs bölümü ~4 km.
    assert!((legs[1].distance_m - 4050.0).abs() < 200.0, "{legs:?}");
    // Bölümler kaydı uç uca kaplar.
    assert_eq!(legs[0].start, 0);
    assert_eq!(legs[2].end, seg.last().unwrap().time.unwrap());
    assert!(legs.windows(2).all(|w| w[0].end == w[1].start));
}

#[test]
fn legs_keep_runs_and_rides_whole() {
    use crate::legs::{detect_legs, Mode};
    // Koşu: 3,5 m/s araç sayılmaz; kısa yürüme molası ayrı bölüm olmaz.
    let run = north_track(&[(600, 3.5), (60, 1.2), (600, 3.6)]);
    let legs = detect_legs(&[&run], Activity::Run);
    assert_eq!(legs.len(), 1, "{legs:?}");
    assert_eq!(legs[0].mode, Mode::Foot);
    // Bisiklet: yokuşta kısa yavaşlama bölmez; sonda bisikleti itme yürüyüşü ayrı.
    let ride = north_track(&[(900, 6.0), (60, 2.0), (900, 6.0), (400, 1.2)]);
    let legs = detect_legs(&[&ride], Activity::Bike);
    let modes: Vec<Mode> = legs.iter().map(|l| l.mode).collect();
    assert_eq!(modes, [Mode::Bike, Mode::Foot], "{legs:?}");
    // Yerinde titreyen GPS (±6 m) ve ardından yürüyüş: araç sayılmaz.
    let mut jitter: Vec<Point> = (0..600)
        .map(|k| {
            let (dx, dy) = (((k * 7) % 13) as f64 - 6.0, ((k * 5) % 11) as f64 - 5.0);
            pt(41.0 + dy / 111_195.0, 29.0 + dx / 84_000.0, k)
        })
        .collect();
    jitter.extend(north_track(&[(300, 1.3)]).into_iter().map(|p| Point {
        time: p.time.map(|t| t + 600_000),
        ..p
    }));
    let legs = detect_legs(&[&jitter], Activity::Unknown);
    assert!(legs.iter().all(|l| l.mode == Mode::Foot), "{legs:?}");
    // Zamansız kayıt: bölüm yok.
    let timeless: Vec<Point> = run.iter().map(|p| Point { time: None, ..*p }).collect();
    assert!(detect_legs(&[&timeless], Activity::Unknown).is_empty());
}

#[test]
fn legs_stay_ordered_and_fast_on_odd_input() {
    use crate::legs::detect_legs;
    // Dosyada zamanı geriye giden parçalar: bölüm sonu başından önce olmaz.
    let late: Vec<Point> = north_track(&[(600, 1.3)])
        .into_iter()
        .map(|p| Point {
            time: p.time.map(|t| t + 10_000_000),
            ..p
        })
        .collect();
    let early = north_track(&[(600, 1.3)]);
    for l in detect_legs(&[&late, &early], Activity::Unknown) {
        assert!(l.end > l.start, "{l:?}");
    }
    // Her bölümün zayıf olduğu seyrek, iniş çıkışlı kayıt: birleştirme
    // kare zamanlı olmasın (eskiden 200 bin noktada ~23 sn).
    let mut y = 0.0;
    let sparse: Vec<Point> = (0..60_000i64)
        .map(|k| {
            y += if (k / 2) % 2 == 0 { 100.0 } else { 900.0 };
            pt(41.0 + y / 111_195.0, 29.0, k * 60)
        })
        .collect();
    let t0 = std::time::Instant::now();
    let legs = detect_legs(&[&sparse], Activity::Unknown);
    assert!(!legs.is_empty());
    assert!(t0.elapsed().as_secs_f64() < 5.0, "{:?}", t0.elapsed());
}

#[test]
fn merge_carries_waypoint_files_descriptions_and_extensions() {
    let a = r#"<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><metadata><desc>Birinci</desc><bounds minlat="1" minlon="1" maxlat="2" maxlon="2"/></metadata><trk><name>A</name><trkseg><trkpt lat="41" lon="29"><time>2024-05-01T08:00:00Z</time></trkpt></trkseg></trk><extensions><x>1</x></extensions></gpx>"#;
    let b = r#"<gpx version="1.0" xmlns="http://www.topografix.com/GPX/1/0"><desc>İkinci</desc><wpt lat="41" lon="29"><name>Çeşme</name><sym>Water</sym></wpt></gpx>"#;
    let parts: Vec<_> = [a, b]
        .iter()
        .map(|t| parse::parse_gpx(t.as_bytes()).unwrap())
        .collect();
    let order = ops::merge_order(&parts);
    let texts: Vec<&str> = order.iter().map(|&i| [a, b][i]).collect();
    let new = ops::merge(parts, Some("M".into()));
    let out = keep::merge(&texts, &new).expect("birleşmeli");
    for s in [
        "Birinci",
        "İkinci",
        "<sym>Water</sym>",
        "<extensions><x>1</x></extensions>",
    ] {
        assert!(out.contains(s), "{s} yok:\n{out}");
    }
    assert!(!out.contains("bounds"), "{out}");
}

const NOTED: &str = "<gpx version=\"1.1\"><trk><trkseg>\n\
  <trkpt lat=\"41\" lon=\"29\"><time>2024-05-01T08:00:00Z</time><desc>bir</desc></trkpt>\n\
  <trkpt lat=\"boş\" lon=\"29\"><desc>konumsuz</desc></trkpt>\n\
  <trkpt lat=\"41.001\" lon=\"29\"><time>2024-05-01T08:01:00Z</time><desc>iki</desc></trkpt>\n\
</trkseg><trkseg>\n\
  <trkpt lat=\"41.002\" lon=\"29\"><time>2024-05-01T08:02:00Z</time><desc>üç</desc></trkpt>\n\
</trkseg></trk></gpx>";

#[test]
fn patch_keeps_notes_when_points_or_whole_segments_go() {
    // Konumu okunamayan nokta yamayı engellemez.
    let g = parse::parse_gpx(NOTED.as_bytes()).unwrap();
    assert_eq!(g.tracks[0].segments[0].len(), 2);
    let mut one = g.clone();
    one.tracks[0].segments[0].remove(0);
    let out = patch::patch_gpx(NOTED, &one).expect("nokta silme yamanmalı");
    assert!(!out.contains("bir") && out.contains("iki") && out.contains("konumsuz"));
    // Bir segmentin tamamı silinince öbürünün bilgileri kalır.
    let mut seg = g.clone();
    seg.tracks[0].segments.remove(0);
    let out = patch::patch_gpx(NOTED, &seg).expect("segment silme yamanmalı");
    assert!(
        !out.contains("iki") && out.contains("<desc>üç</desc>"),
        "{out}"
    );
    let back = parse::parse_gpx(out.as_bytes()).unwrap();
    assert_eq!(
        back.tracks[0].segments.concat(),
        seg.tracks[0].segments.concat()
    );
    // Baştaki BOM konumları kaydırmaz.
    assert!(patch::patch_gpx(&format!("\u{feff}{NOTED}"), &one).is_some());
}

#[test]
fn patch_handles_routes_and_prefixed_tags() {
    let rte = r#"<gpx><rte><rtept lat="41" lon="29"><sym>Flag</sym></rtept><rtept lat="41.1" lon="29.1"><sym>Food</sym></rtept></rte></gpx>"#;
    let mut g = parse::parse_gpx(rte.as_bytes()).unwrap();
    g.routes[0].segments[0][0].ele = Some(12.0);
    let out = patch::patch_gpx(rte, &g).expect("rota yamanmalı");
    assert!(out.contains("Flag") && out.contains("Food"), "{out}");
    let pre = r#"<g:gpx xmlns:g="http://www.topografix.com/GPX/1/1"><g:trk><g:trkseg><g:trkpt lat="41" lon="29"/><g:trkpt lat="41.1" lon="29.1"><g:sym>X</g:sym></g:trkpt></g:trkseg></g:trk></g:gpx>"#;
    let mut g = parse::parse_gpx(pre.as_bytes()).unwrap();
    for p in &mut g.tracks[0].segments[0] {
        p.ele = Some(5.0);
    }
    let out = patch::patch_gpx(pre, &g).expect("önekli dosya yamanmalı");
    assert_eq!(out.matches("<g:ele>5").count(), 2, "{out}");
    assert_eq!(out.matches("</g:trkpt>").count(), 2, "{out}");
}

#[test]
fn cut_off_files_keep_their_points() {
    let full = r#"<gpx><trk><name>T</name><trkseg><trkpt lat="41" lon="29"><ele>1</ele></trkpt><trkpt lat="42" lon="30"><ele>2</ele></trkpt><trkpt lat="43" lon="31"><ele>3</ele></trkpt>"#;
    let last = full.rfind("<trkpt").unwrap();
    for cut in last..=full.len() {
        let g =
            parse::parse_gpx(&full.as_bytes()[..cut]).unwrap_or_else(|e| panic!("{cut}: {e:?}"));
        let n = g.tracks[0].segments[0].len();
        assert_eq!(n, if cut == full.len() { 3 } else { 2 }, "{cut}");
    }
    // Ortadaki bozulma yarım dosya sayılmaz.
    let broken = full.replace(r#"<trkpt lat="43""#, r#"<!bozuk><trkpt lat="43""#);
    assert!(parse::parse_gpx(broken.as_bytes()).is_err());
}

#[test]
fn other_encodings_and_bare_ampersands_are_read() {
    let xml = |enc: &str| {
        format!("<?xml version=\"1.0\" encoding=\"{enc}\"?><gpx><trk><name>Şişli & Ağrı</name><trkseg><trkpt lat=\"41\" lon=\"29\"/></trkseg></trk></gpx>")
    };
    let name = |b: &[u8]| parse::parse_gpx(b).unwrap().tracks[0].name.clone().unwrap();
    let want = "Şişli & Ağrı";
    assert_eq!(name(xml("UTF-8").as_bytes()), want);
    let latin5 = encoding_rs::WINDOWS_1254
        .encode(&xml("ISO-8859-9"))
        .0
        .into_owned();
    assert_eq!(name(&latin5), want);
    assert!(text::decode(&latin5).starts_with("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"));
    let mut utf16 = vec![0xff, 0xfe];
    utf16.extend(xml("UTF-16").encode_utf16().flat_map(u16::to_le_bytes));
    assert_eq!(name(&utf16), want);
}

#[test]
fn clock_set_back_does_not_create_huge_speed() {
    // 10 m/sn ile 20 dk; ortada saat 1 saat geri alınır.
    let mut seg = Vec::new();
    for k in 0..1200i64 {
        let back = if k >= 600 { 3600 } else { 0 };
        seg.push(pt(
            41.0 + k as f64 * 10.0 / 111_195.0,
            29.0,
            1_700_000_000 + k - back,
        ));
    }
    let s = track_stats(&[&seg], &StatsConfig::default());
    assert!(s.max_speed_ms.unwrap() < 12.0, "{:?}", s.max_speed_ms);
}

#[test]
fn average_speed_ignores_untimed_distance() {
    let mut seg: Vec<Point> = (0..600)
        .map(|k| pt(41.0 + k as f64 * 5.0 / 111_195.0, 29.0, 1_700_000_000 + k))
        .collect();
    for k in 600..1200 {
        seg.push(Point {
            time: None,
            ..pt(41.0 + k as f64 * 5.0 / 111_195.0, 29.0, 0)
        });
    }
    let s = track_stats(&[&seg], &StatsConfig::default());
    assert!(
        (s.avg_moving_speed_ms.unwrap() - 5.0).abs() < 0.2,
        "{:?}",
        s.avg_moving_speed_ms
    );
}

#[test]
fn long_straight_route_legs_are_not_gaps() {
    let text = r#"<gpx><rte><rtept lat="39" lon="32"/><rtept lat="39.5" lon="32"/><rtept lat="40" lon="32"/></rte></gpx>"#;
    let g = parse::parse_gpx(text.as_bytes()).unwrap();
    let s = summarize(&g, "r.gpx", 0, &StatsConfig::default()).unwrap();
    assert!(s.stats.distance_m > 110_000.0, "{}", s.stats.distance_m);
    assert!(s.gaps.is_empty());
}

#[test]
fn fit_ignores_one_future_timestamp() {
    let t = 1_700_000_000;
    let mut seg: Vec<Point> = (0..5)
        .map(|k| pt(41.0 + k as f64 * 1e-4, 29.0, t + k))
        .collect();
    seg[1].time = Some(4_000_000_000_000);
    let gpx = parse::Gpx {
        tracks: vec![parse::Track {
            name: None,
            segments: vec![seg],
        }],
        ..Default::default()
    };
    let back = formats::parse_fit(&formats::write_fit(&gpx, Activity::Bike)).unwrap();
    let last = back.tracks[0].segments[0].last().unwrap().time.unwrap() / 1000;
    assert_eq!(last, t + 4);
}

#[test]
fn many_points_with_one_timestamp_stay_fast() {
    let mut seg: Vec<Point> = (0..60_000)
        .map(|k| pt(41.0 + (k % 7) as f64 * 1e-6, 29.0, 1_700_000_000))
        .collect();
    let t = std::time::Instant::now();
    analysis::collapse_segment_stays(&mut seg);
    assert!(t.elapsed().as_secs() < 10, "{:?}", t.elapsed());
}
