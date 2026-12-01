import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { realRunner, type Runner } from "./exec.ts";
import { readProfile } from "./profile.ts";

const PLIST = readFileSync(
  new URL("../testdata/profile/decoded.plist", import.meta.url),
  "utf8",
);
const ENV = { STAMPCRUISE_SECURITY: "/stub/security" };

// security だけを差し替え、plutil は本物を動かす
function stub(plist: string, code = 0) {
  const calls: string[][] = [];
  const runner: Runner = {
    run(cmd, opts) {
      calls.push(cmd);
      if (cmd[0] !== "/stub/security") return realRunner().run(cmd, opts);
      return Promise.resolve({
        code,
        stdout: plist,
        stderr: "TESTTEAM01 TEST-UDID-0011",
      });
    },
  };
  return { runner, calls };
}

// エラー文に udid・Team ID が入らないことも確かめる
async function rejects(plist: string, message: RegExp, code = 0) {
  await assert.rejects(
    readProfile(stub(plist, code).runner, ENV, "/tmp/A.app"),
    (e: Error) => {
      assert.match(e.message, message);
      assert.doesNotMatch(e.message, /TEST-UDID|TESTTEAM01/);
      return true;
    },
  );
}

Deno.test("readProfile: 期限と登録済みの端末を読む（日付とバイナリを含む plist）", async () => {
  const { runner, calls } = stub(PLIST);
  assert.deepEqual(await readProfile(runner, ENV, "/tmp/A.app"), {
    expiresAt: new Date("2026-12-08T03:00:00Z"),
    provisionedDevices: ["TEST-UDID-0011", "TEST-UDID-0021", "TEST-UDID-0033"],
  });
  assert.deepEqual(calls[0], [
    "/stub/security",
    "cms",
    "-D",
    "-i",
    "/tmp/A.app/embedded.mobileprovision",
  ]);
  assert.ok(calls.slice(1).every((c) => c[0] === "/usr/bin/plutil"));
});

Deno.test("readProfile: security の失敗はエラー", () =>
  rejects(PLIST, /終了コード 1/, 1));

Deno.test("readProfile: plist でなければエラー", () =>
  rejects("TEST-UDID-0011 TESTTEAM01", /ExpirationDate/));

Deno.test("readProfile: ExpirationDate が無ければエラー", () =>
  rejects(
    PLIST.replace("<key>ExpirationDate</key>", "<key>Other</key>"),
    /ExpirationDate/,
  ));

Deno.test("readProfile: ExpirationDate が日付でなければエラー", () =>
  rejects(
    PLIST.replace(
      "<date>2026-12-08T03:00:00Z</date>",
      "<string>2026-12-08T03:00:00Z</string>",
    ),
    /ExpirationDate/,
  ));

Deno.test("readProfile: ProvisionedDevices が無ければエラー", () =>
  rejects(
    PLIST.replace("<key>ProvisionedDevices</key>", "<key>Other</key>"),
    /ProvisionedDevices/,
  ));

Deno.test("readProfile: ProvisionedDevices が文字列の配列でなければエラー", () =>
  rejects(
    PLIST.replace("<string>TEST-UDID-0011</string>", "<integer>1</integer>"),
    /ProvisionedDevices/,
  ));
