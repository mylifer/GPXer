import { useEffect, useMemo, useState } from "react";
import type { NamedPlace } from "../api";
import type { FileEntry } from "../types";
import { fmtDistance, fmtNumber } from "../format";
import { loadDistricts, type DistrictFC } from "../regions";
import { visitedRegions } from "../regionsClient";
import { unvisitedDistricts, type DistrictTarget } from "../districts";
import { Modal } from "./Modal";

interface Props {
  files: FileEntry[];
  places: NamedPlace[];
  /** Haritanın ortası [lon, lat]. */
  center(): [number, number] | null;
  onShow(d: DistrictTarget): void;
  onClose(): void;
}

const SHOW = 150;

/** Gezilen ilçe sayısı ve gidilmemiş ilçeler: seçilen yere yakından uzağa. */
export function DistrictsDialog({ files, places, center, onShow, onClose }: Props) {
  const [fc, setFc] = useState<DistrictFC | null>(null);
  const [visited, setVisited] = useState<Set<string> | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Varsayılan çıkış noktası: "Ev" adlı yer, yoksa haritanın ortası.
  const [from, setFrom] = useState(() => places.find((p) => /^ev$|^home$/i.test(p.name.trim()))?.id ?? "center");
  const [query, setQuery] = useState("");
  const [mapAt] = useState(center);
  useEffect(() => {
    let live = true;
    Promise.all([loadDistricts(), visitedRegions(files.map((f) => f.summary), "district", "", "")])
      .then(([d, v]) => {
        if (!live) return;
        setFc(d);
        setVisited(new Set(v.map((x) => x.name)));
      })
      .catch((e) => live && setError(String(e)));
    return () => {
      live = false;
    };
  }, [files]);
  const origin = useMemo<[number, number] | null>(() => {
    const p = places.find((x) => x.id === from);
    return p ? [p.lon, p.lat] : mapAt;
  }, [from, places, mapAt]);
  const list = useMemo(() => (fc && visited && origin ? unvisitedDistricts(fc, visited, origin) : null), [fc, visited, origin]);
  const shown = useMemo(() => {
    const q = query.trim().toLocaleLowerCase("tr");
    return q ? (list ?? []).filter((d) => d.key.toLocaleLowerCase("tr").includes(q)) : (list ?? []);
  }, [list, query]);
  const total = fc?.features.length ?? 0;
  const done = visited?.size ?? 0;
  return (
    <Modal title="İlçeler" onClose={onClose}>
      {error ? (
        <p className="error">{error}</p>
      ) : !list ? (
        <p className="muted">Hesaplanıyor…</p>
      ) : (
        <div className="districts">
          <h3 className="chart-title">
            Gezilen ilçeler: {fmtNumber(done)} / {fmtNumber(total)}
          </h3>
          <div className="province-bar" aria-hidden>
            <div style={{ width: `${(done / Math.max(total, 1)) * 100}%` }} />
          </div>
          <div className="form-row districts-bar">
            <label>
              Uzaklık
              <select value={from} onChange={(e) => setFrom(e.target.value)} aria-label="Uzaklığın ölçüleceği yer">
                <option value="center">Haritanın ortasından</option>
                {places.map((p) => (
                  <option key={p.id} value={p.id} data-no-i18n>
                    {p.name}
                  </option>
                ))}
              </select>
            </label>
            <input type="search" placeholder="İlçe ya da il ara…" value={query} onChange={(e) => setQuery(e.target.value)} aria-label="İlçe ya da il ara" />
          </div>
          {!origin ? (
            <p className="muted">Uzaklık için harita konumu bilinmiyor.</p>
          ) : shown.length === 0 ? (
            <p className="muted">{list.length === 0 ? "Bütün ilçelerde bulunmuşsunuz!" : "Aramaya uyan gidilmemiş ilçe yok."}</p>
          ) : (
            <ol className="district-list">
              {shown.slice(0, SHOW).map((d) => (
                <li key={d.key}>
                  <button className="link" onClick={() => onShow(d)} title="Haritada göster">
                    <strong data-no-i18n>{d.ilce}</strong>
                    <span className="muted" data-no-i18n>
                      {d.il}
                    </span>
                    <span className="district-dist">{d.distM === 0 ? "buradasınız" : fmtDistance(d.distM)}</span>
                  </button>
                </li>
              ))}
            </ol>
          )}
          {shown.length > SHOW && <p className="muted small-note">{`İlk ${SHOW} ilçe gösteriliyor; ötekiler için arayın.`}</p>}
          <p className="muted small-note">
            Gösterilen kayıtlara göre (tarih filtresi uygulanmaz). Uzaklık ilçe sınırına kuş uçuşu. İlçe sınırları geoBoundaries, © OpenStreetMap katkıcıları.
          </p>
        </div>
      )}
    </Modal>
  );
}
