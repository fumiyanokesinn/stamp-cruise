// 署名期限の判定と日時の表記（D-112・D-300）

const DAY_MS = 24 * 60 * 60 * 1000;
const JST_OFFSET_MS = 9 * 60 * 60 * 1000;
// 時刻帯を必須にする（無いと実行環境の TZ で解釈が変わる）
const ISO_RE =
  /^(\d{4}-\d{2}-\d{2})T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})$/;

export function isReinstallDue(expiresAt: Date, now: Date): boolean {
  return now.getTime() >= expiresAt.getTime() - DAY_MS;
}

export function formatJst(d: Date): string {
  // 日本は夏時間が無いので +9 時間で足りる
  return new Date(d.getTime() + JST_OFFSET_MS).toISOString().slice(0, 16)
    .replace("T", " ");
}

/** ISO 8601（時刻帯つき）を読む。読めなければ null */
export function parseIso(value: string): Date | null {
  const day = ISO_RE.exec(value)?.[1];
  if (!day) return null;
  // Date は 2 月 30 日を 3 月に繰り上げるので、日付が実在するかを別に確かめる
  const midnight = new Date(`${day}T00:00:00Z`);
  if (
    Number.isNaN(midnight.getTime()) || !midnight.toISOString().startsWith(day)
  ) return null;
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? null : d;
}

export function resolveNow(
  args: string[],
  env: Record<string, string | undefined>,
): Date {
  const i = args.indexOf("--now");
  const raw = i >= 0 ? args[i + 1] ?? "" : env.STAMPCRUISE_NOW || undefined;
  if (raw === undefined) return new Date();
  const d = parseIso(raw);
  if (!d) {
    const source = i >= 0 ? "--now" : "STAMPCRUISE_NOW";
    throw new Error(`${source} の日時が読めません（例: 2026-12-08T09:00:00Z）`);
  }
  return d;
}
