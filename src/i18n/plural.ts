/** İngilizcede sayı 1 ise ad tekil olur ("1 days" değil "1 day"). Çeviriler
 * çoğul yazılır; tekili buradan üretilir. */

const NOUNS =
  "recordings|records|days|tiles|streets|points|photos|trips|times|stops|regions|passes|flights|files|documents|waypoints|tracks|roads|provinces|places|periods|parts|nights|neighbourhoods|districts|deletions|countries|notes";
const VERBS: Record<string, string> = { are: "is", were: "was", have: "has", match: "matches" };
const UNIT = `((?: [a-z-]+)?) (${NOUNS})\\b(?: (are|were|have|match)\\b)?`;

const single = (noun: string) => (noun.endsWith("ies") ? `${noun.slice(0, -3)}y` : noun.endsWith("sses") ? noun.slice(0, -2) : noun.slice(0, -1));
const join = (adj: string, noun: string, verb?: string) => `${adj} ${single(noun)}${verb ? ` ${VERBS[verb]}` : ""}`;

const IN_TEMPLATE = new RegExp(`\\{(\\d+)\\}${UNIT}`, "g");
/** Kalıpta değeri 1 olan yer tutucudan sonraki adı (ve fiili) tekil yapar. */
export function singularTemplate(en: string, vals: readonly string[]): string {
  if (!vals.includes("1")) return en;
  return en
    .replace(IN_TEMPLATE, (all, n: string, adj: string, noun: string, verb?: string) => (vals[Number(n)] === "1" ? `{${n}}${join(adj, noun, verb)}` : all))
    .replace(/\{(\d+)\} are\b/g, (all, n: string) => (vals[Number(n)] === "1" ? `{${n}} is` : all));
}

const ALONE = new RegExp(`^\\s*${UNIT.replace("((?: [a-z-]+)?) ", "((?:[a-z-]+ )?)")}`);
/** Sayısı önceki düğümde duran birim ("days ·") tekil haliyle; birim değilse null. */
export function singularUnit(text: string): string | null {
  const m = ALONE.exec(text);
  if (!m) return null;
  const lead = /^\s*/.exec(text)![0];
  return `${lead}${m[1]}${join("", m[2], m[3]).trimStart()}${text.slice(m[0].length)}`;
}

/** Metin tek başına 1 sayısıyla bitiyor mu ("21", "0,1" değil). */
export const endsWithOne = (s: string) => /(^|[^\d.,:])1\s*$/.test(s);
