import assert from "node:assert/strict";
import { formatJst, isReinstallDue, resolveNow } from "./expiry.ts";

const E = new Date("2026-12-08T03:00:00Z");
const at = (offsetMin: number) => new Date(E.getTime() + offsetMin * 60_000);

Deno.test("isReinstallDue: 期限の 24 時間と 1 分前は false", () => {
  assert.equal(isReinstallDue(E, at(-24 * 60 - 1)), false);
});

Deno.test("isReinstallDue: 期限の 24 時間前ちょうどは true", () => {
  assert.equal(isReinstallDue(E, at(-24 * 60)), true);
});

Deno.test("isReinstallDue: 期限の 24 時間前を 1 分過ぎたら true", () => {
  assert.equal(isReinstallDue(E, at(-24 * 60 + 1)), true);
});

Deno.test("isReinstallDue: 期限切れは true", () => {
  assert.equal(isReinstallDue(E, at(1)), true);
});

Deno.test("formatJst: UTC の入力を JST で出す", () => {
  assert.equal(formatJst(new Date("2026-12-08T03:04:59Z")), "2026-12-08 12:04");
});

Deno.test("formatJst: 日付・年の繰り上がりと 0 時台", () => {
  assert.equal(formatJst(new Date("2026-12-31T15:00:00Z")), "2027-01-01 00:00");
  assert.equal(formatJst(new Date("2026-12-08T23:30:00Z")), "2026-12-09 08:30");
});

Deno.test("resolveNow: --now が STAMPCRUISE_NOW より優先", () => {
  const env = { STAMPCRUISE_NOW: "2026-12-02T00:00:00Z" };
  const now = resolveNow(["--now", "2026-12-03T09:00:00+09:00"], env);
  assert.equal(now.toISOString(), "2026-12-03T00:00:00.000Z");
});

Deno.test("resolveNow: --now が無ければ STAMPCRUISE_NOW", () => {
  const now = resolveNow([], { STAMPCRUISE_NOW: "2026-12-02T00:00:00Z" });
  assert.equal(now.toISOString(), "2026-12-02T00:00:00.000Z");
});

Deno.test("resolveNow: どちらも無ければ現在時刻", () => {
  const before = Date.now();
  const now = resolveNow([], {}).getTime();
  assert.ok(now >= before && now <= Date.now());
});

Deno.test("resolveNow: 読めない値はエラー", () => {
  const bad = [
    "",
    "tomorrow",
    "1",
    "2026-12-02",
    "2026-12-02T00:00:00",
    "2026-02-30T00:00:00Z",
    "2026-13-01T00:00:00Z",
  ];
  for (const value of bad) {
    assert.throws(() => resolveNow(["--now", value], {}), /--now/, value);
  }
  assert.throws(
    () => resolveNow(["--now"], { STAMPCRUISE_NOW: "2026-12-02T00:00:00Z" }),
    /--now/,
  );
  assert.throws(
    () => resolveNow([], { STAMPCRUISE_NOW: "tomorrow" }),
    /STAMPCRUISE_NOW/,
  );
});
