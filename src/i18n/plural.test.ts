import { describe, expect, it } from "vitest";
import { translate } from "./index";
import { endsWithOne, singularUnit } from "./plural";

describe("English singulars", () => {
  it("uses the singular after 1 in templates", () => {
    expect(translate("1 gün")).toBe("1 day");
    expect(translate("2 gün")).toBe("2 days");
    expect(translate("21 gün")).toBe("21 days");
    expect(translate("1 ülke")).toBe("1 country");
    expect(translate("1 geçiş · 3 kayıt")).toBe("1 pass · 3 recordings");
    expect(translate("1 yeni kayıt kütüphaneye eklendi.")).toBe("1 new recording added to the library.");
    expect(translate("1 kayıt diskte bulunamadı")).toBe("1 recording is missing from disk");
    expect(translate("1 kayıt uyuyor, 1 kayıtta etiket eksik.")).toBe("1 recording matches, 1 is missing the tag.");
  });
  it("handles units whose number is in the previous node", () => {
    expect(singularUnit(" records shown")).toBe(" record shown");
    expect(singularUnit("active days ·")).toBe("active day ·");
    expect(singularUnit(" Days on the road")).toBeNull();
    expect([endsWithOne("1"), endsWithOne(" / 1 "), endsWithOne("21"), endsWithOne("0,1")]).toEqual([true, true, false, false]);
  });
});
