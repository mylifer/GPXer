/** Açık pencere (aynı anda en fazla biri). */
export type Dialog = "settings" | "summary" | "merge" | "tag" | "help" | "goto" | "duplicates" | "day" | "video" | "route" | "bookmarks" | "streets" | "search" | "mileage" | "trash" | null;

export type SetDialog = (d: Dialog) => void;
