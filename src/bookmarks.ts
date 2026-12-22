import type { Bookmark, FileSummary } from "./api";
import { passesNear } from "./here";

/** Yer imine gidilmiş mi: herhangi bir iz `radiusM` yakınından geçtiyse
 * ilk geçiş anı (zamansızsa 0). */
export function visitedBookmarks(marks: Bookmark[], files: FileSummary[], radiusM = 300): Map<string, number> {
  const out = new Map<string, number>();
  for (const b of marks) {
    const passes = passesNear(files, b.lon, b.lat, radiusM);
    if (!passes.length) continue;
    // Zamansız geçiş (0) zamanlı bir geçişe yer bırakır.
    const timed = passes.flatMap((p) => (p.t ? [p.t] : []));
    out.set(
      b.id,
      timed.reduce((a, t) => Math.min(a, t), timed[0] ?? 0),
    );
  }
  return out;
}
