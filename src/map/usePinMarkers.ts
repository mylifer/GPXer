import { useEffect } from "react";
import * as maplibregl from "maplibre-gl";
import type { Pin } from "../api";
import type { MapRefs } from "./context";

/** Seçili kaydın harita notları: 📍 işaretleri; üzerine gelince not görünür,
 * tıklayınca düzenlenir. */
export function usePinMarkers(r: MapRefs, pins: Pin[] | undefined) {
  const { mapRef, live } = r;
  const key = JSON.stringify(pins ?? []);
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !pins?.length) return;
    const made = pins.map((p, i) => {
      const el = document.createElement("button");
      el.type = "button";
      el.className = "pin-note";
      el.textContent = "📍";
      el.title = p.text;
      el.setAttribute("aria-label", `Harita notu: ${p.text}`);
      el.setAttribute("data-no-i18n", "");
      el.addEventListener("click", (e) => {
        e.stopPropagation();
        live.current?.onPinClick?.(i);
      });
      return new maplibregl.Marker({ element: el, anchor: "bottom" }).setLngLat([p.lon, p.lat]).addTo(map);
    });
    return () => made.forEach((m) => m.remove());
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, mapRef.current]);
}
