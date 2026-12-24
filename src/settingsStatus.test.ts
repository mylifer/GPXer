import { describe, expect, it } from "vitest";
import { translate } from "./i18n";
import { backupState, fmtAgo, folderLabel, lastPhoneDay, warnings, type StatusInput } from "./settingsStatus";

const NOW = 1_800_000_000_000;
const DAY = 86_400_000;
const base: StatusInput = { records: 10, backupOn: true, backupDays: 7, lastBackup: NOW - DAY, problem: null };

describe("ayarlar panosu", () => {
  it("yedek durumunu bilir", () => {
    expect(backupState(base, NOW)).toBe("ok");
    expect(backupState({ ...base, lastBackup: NOW - 15 * DAY }, NOW)).toBe("ok");
    expect(backupState({ ...base, lastBackup: NOW - 16 * DAY }, NOW)).toBe("late");
    expect(backupState({ ...base, lastBackup: null }, NOW)).toBe("late");
    expect(backupState({ ...base, backupOn: false, lastBackup: null }, NOW)).toBe("none");
    expect(backupState({ ...base, lastBackup: undefined }, NOW)).toBe("unknown");
    expect(backupState({ ...base, backupOn: false, lastBackup: NOW - 29 * DAY }, NOW)).toBe("ok");
    expect(backupState({ ...base, backupOn: false, lastBackup: NOW - 31 * DAY }, NOW)).toBe("none");
  });

  it("yalnızca gerçek sorunda uyarır", () => {
    expect(warnings(base, NOW)).toEqual([]);
    expect(warnings({ ...base, lastBackup: undefined }, NOW)).toEqual([]);
    expect(warnings({ ...base, records: 0, backupOn: false, lastBackup: null }, NOW)).toEqual([]);
    expect(warnings({ ...base, problem: "x", lastBackup: null }, NOW)).toHaveLength(2);
  });

  it("süreyi yazar", () => {
    expect([-5 * DAY, 30_000, 60_000, 59 * 60_000, 3 * 3_600_000, 2 * DAY].map((d) => fmtAgo(NOW - d, NOW))).toEqual(["az önce", "az önce", "1 dakika önce", "59 dakika önce", "3 saat önce", "2 gün önce"]);
    expect(translate("1 gün önce")).toBe("1 day ago");
    expect(translate("3 saat önce")).toBe("3 h ago");
    expect(translate("1 saat önce")).toBe("1 h ago");
  });

  it("telefonun son gününü bulur", () => {
    expect(lastPhoneDay(["GPXer-2026-01-02.gpx", "GPXer-2026-02-01 (2).gpx", "GPXer-arsiv.gpx", "GPXer-2027-01-011.gpx", "x.gpx"])).toBe("2026-02-01");
    expect(lastPhoneDay([])).toBeNull();
  });

  it("klasör yolunu doğru sırayla gösterir", () => {
    const show = (p: string) => Object.values(folderLabel(p));
    expect(show("/iCloud/GPXer")).toEqual(["/iCloud/", "GPXer"]);
    expect(show("/garmin")).toEqual(["/", "garmin"]);
    expect(show("C:\\Users\\a\\iCloudDrive\\GPXer")).toEqual(["C:\\Users\\a\\iCloudDrive\\", "GPXer"]);
    expect(show("/Users/a/Library/Mobile Documents/com~apple~CloudDocs/GPXer")).toEqual(["iCloud Drive/", "GPXer"]);
    expect(show("/Users/a/Library/Mobile Documents/com~apple~CloudDocs")).toEqual(["", "iCloud Drive"]);
    expect(show("D:\\")).toEqual(["", "D:\\"]);
  });
});
