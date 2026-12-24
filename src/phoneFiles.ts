/** iPhone'daki GPXer'ın gün dosyası: "GPXer-2026-12-23.gpx". Kütüphaneye aynı
 * adla (çakışırsa "… (2)") alınır; kırpılan ve bölünen parçalar da adı korur. */
const PHONE_DAY = /^GPXer-(\d{4}-\d{2}-\d{2})(?!\d)/;

/** Dosyanın telefondaki günü; telefondan gelmediyse null. */
export const phoneDayOf = (fileName: string): string | null => PHONE_DAY.exec(fileName)?.[1] ?? null;
export const isPhoneFile = (fileName: string) => PHONE_DAY.test(fileName);
