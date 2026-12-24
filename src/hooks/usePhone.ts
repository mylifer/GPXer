import { useCallback, useEffect, useRef, useState } from "react";
import { getModes, getPlaces, phoneSync, setMode, type Mode, type NamedPlace, type SharedMode } from "../api";
import { t } from "../i18n";
import { setLegModes } from "../legs";

const EVERY_MS = 2 * 60_000;

/** Telefondaki GPXer ile ortak bilgiler: elle verilen ulaşım türleri burada
 * tutulur; yer, not ve türler izlenen klasör üzerinden eşitlenir. */
export function usePhone({
  watching,
  setPlacesState,
  refreshMeta,
  say,
  fail,
}: {
  /** İzlenen klasör var mı (yoksa telefon aranmaz). */
  watching: boolean;
  setPlacesState(p: NamedPlace[]): void;
  refreshMeta(): Promise<void>;
  say(msg: string): void;
  fail(message: string): void;
}) {
  const [modes, setModes] = useState<SharedMode[]>([]);
  setLegModes(modes);

  const refresh = useCallback(
    () =>
      getModes()
        .then((m) => Array.isArray(m) && setModes(m))
        .catch(() => {}),
    [],
  );
  useEffect(() => void refresh(), [refresh]);

  const changeMode = useCallback(
    (from: number, to: number, mode: Mode | null) =>
      setMode(from, to, mode)
        .then((m) => Array.isArray(m) && setModes(m))
        .catch((e) => fail(`Ulaşım türü kaydedilemedi: ${e}`)),
    [fail],
  );

  const busy = useRef(false);
  const warned = useRef(false);
  const run = useCallback(async () => {
    if (busy.current) return;
    busy.current = true;
    try {
      const r = await phoneSync();
      if (!r?.found) return;
      if (r.places) await getPlaces().then((p) => Array.isArray(p) && setPlacesState(p));
      if (r.notes) await refreshMeta();
      if (r.modes) await refresh();
      const parts = [r.places && "yer adları", r.notes && "notlar", r.modes && "ulaşım türleri"].filter((x): x is string => !!x).map(t);
      if (parts.length) say(`${t("Telefondan güncellendi:")} ${parts.join(", ")}.`);
      warned.current = false;
    } catch (e) {
      // Aynı sorun iki dakikada bir yinelenmez.
      if (!warned.current) fail(`Telefonla eşitlenemedi: ${e}`);
      warned.current = true;
    } finally {
      busy.current = false;
    }
  }, [setPlacesState, refreshMeta, refresh, say, fail]);
  const runRef = useRef(run);
  runRef.current = run;

  // Açılıştan biraz sonra, iki dakikada bir ve pencere öne gelince.
  useEffect(() => {
    if (!watching) return;
    const go = () => void runRef.current();
    const first = setTimeout(go, 6000);
    const every = setInterval(go, EVERY_MS);
    window.addEventListener("focus", go);
    return () => {
      clearTimeout(first);
      clearInterval(every);
      window.removeEventListener("focus", go);
    };
  }, [watching]);

  return { changeMode };
}
