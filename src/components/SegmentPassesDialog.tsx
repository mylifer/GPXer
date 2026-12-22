import { useMemo } from "react";
import type { FileEntry } from "../types";
import { fmtDateTime, fmtDistance, fmtDuration, fmtKmh, fmtNumber, tzOf } from "../format";
import { pathLength, segmentPasses } from "../segmentPasses";
import { Modal } from "./Modal";

interface Props {
  /** Seçilen parça [lon, lat]. */
  seg: [number, number][];
  /** Parçanın seçildiği kayıt (listede işaretlenir). */
  path: string;
  files: FileEntry[];
  onOpen(path: string): void;
  onClose(): void;
}

/** Seçilen parçadan aynı yönde geçilen bütün anlar: süre, hız, sıralama. */
export function SegmentPassesDialog({ seg, path, files, onOpen, onClose }: Props) {
  const byPath = useMemo(() => new Map(files.map((f) => [f.summary.path, f])), [files]);
  const passes = useMemo(() => segmentPasses(files.map((f) => f.summary), seg), [files, seg]);
  const lenM = useMemo(() => pathLength(seg), [seg]);
  const sorted = useMemo(() => passes.map((p) => p.durationMs).sort((a, b) => a - b), [passes]);
  const best = sorted[0];
  const median = sorted.length ? sorted[Math.floor((sorted.length - 1) / 2)] : null;
  const rank = (ms: number) => sorted.indexOf(ms) + 1;
  // Süreler zamana göre (soldan sağa eskiden yeniye) küçük grafik.
  const chart = useMemo(() => {
    if (passes.length < 2) return null;
    const list = [...passes].reverse();
    const t0 = list[0].start;
    const t1 = list[list.length - 1].start;
    const max = sorted[sorted.length - 1];
    const W = 600;
    const H = 90;
    return (
      <svg className="pass-chart" viewBox={`0 0 ${W} ${H}`} role="img" aria-label="Geçiş süreleri zamana göre">
        {list.map((p, i) => {
          const x = t1 > t0 ? ((p.start - t0) / (t1 - t0)) * (W - 10) + 5 : (i / (list.length - 1)) * (W - 10) + 5;
          const y = H - 5 - (p.durationMs / max) * (H - 15);
          return <circle key={`${p.path}-${p.start}`} cx={x} cy={y} r={p.durationMs === best ? 5 : 3.5} className={p.path === path ? "cur" : p.durationMs === best ? "best" : ""} />;
        })}
      </svg>
    );
  }, [passes, sorted, best, path]);

  return (
    <Modal title="Bu parçadan geçişler" onClose={onClose} wide>
      <p className="muted small-note">
        {`Seçilen ${fmtDistance(lenM)} uzunluğundaki parçadan aynı yönde geçilen bütün kayıtlar. Süre, parçanın başına ve sonuna en yakın olunan anlar arasındadır (yoldaki duraklamalar dahil).`}
      </p>
      {passes.length === 0 ? (
        <p className="muted">Bu parçadan zamanlı bir geçiş bulunamadı.</p>
      ) : (
        <>
          <div className="year-totals">
            <span className="chip">
              <strong>{fmtNumber(passes.length)}</strong> geçiş
            </span>
            <span className="chip">
              En hızlı <strong>{fmtDuration(best)}</strong> · {fmtKmh((lenM / (best / 1000)) * 3.6)}
            </span>
            {median != null && (
              <span className="chip">
                Ortanca <strong>{fmtDuration(median)}</strong>
              </span>
            )}
          </div>
          {chart}
          <div className="pass-table-wrap">
            <table className="dup-table pass-table">
              <thead>
                <tr>
                  <th>Sıra</th>
                  <th>Tarih</th>
                  <th>Süre</th>
                  <th>Ort. hız</th>
                  <th>Kayıt</th>
                </tr>
              </thead>
              <tbody>
                {passes.map((p) => {
                  const f = byPath.get(p.path);
                  const r = rank(p.durationMs);
                  return (
                    <tr key={`${p.path}-${p.start}`} className={p.path === path ? "current" : undefined}>
                      <td>{r === 1 ? "🥇" : r === 2 ? "🥈" : r === 3 ? "🥉" : fmtNumber(r)}</td>
                      <td>{fmtDateTime(p.start, f ? tzOf(f.summary) : undefined)}</td>
                      <td>{fmtDuration(p.durationMs)}</td>
                      <td>{fmtKmh((lenM / (p.durationMs / 1000)) * 3.6)}</td>
                      <td>
                        <button className="link" onClick={() => onOpen(p.path)} data-no-i18n>
                          {f?.summary.name || f?.summary.fileName || p.path}
                        </button>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </>
      )}
      <div className="modal-actions">
        <button className="btn" onClick={onClose}>
          Kapat
        </button>
      </div>
    </Modal>
  );
}
