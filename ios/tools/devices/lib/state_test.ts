import assert from "node:assert/strict";
import { readState, recordInstall, signingPath, stateRoot } from "./state.ts";

const ID1 = "00000000-0000-0000-0000-000000000001";
const ID2 = "00000000-0000-0000-0000-000000000002";

async function withTmp(fn: (dir: string) => Promise<void>) {
  const dir = await Deno.makeTempDir();
  try {
    await fn(dir);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
}

const rec = (model: string, expires: string) => ({
  model,
  expiresAt: new Date(expires),
  installedAt: new Date("2026-12-01T00:00:00Z"),
});

Deno.test("stateRoot / signingPath: 環境変数が優先、無ければ HOME の下", () => {
  assert.equal(stateRoot({ STAMPCRUISE_STATE_DIR: "/x", HOME: "/h" }), "/x");
  assert.equal(stateRoot({ HOME: "/h" }), "/h/.local/state/stamp-cruise");
  assert.equal(
    signingPath({ HOME: "/h" }),
    "/h/.local/state/stamp-cruise/devices/signing.json",
  );
  assert.throws(() => stateRoot({}), /HOME/);
});

Deno.test("readState: 無いファイルは空", () =>
  withTmp(async (dir) => {
    assert.deepEqual(await readState(`${dir}/none/signing.json`), {});
  }));

Deno.test("recordInstall: 記録 → 読み直し → 同じ id の上書き", () =>
  withTmp(async (dir) => {
    const path = `${dir}/devices/signing.json`;
    await recordInstall(path, ID1, rec("iPhone 13", "2026-12-08T00:00:00Z"));
    await recordInstall(path, ID2, rec("iPhone 14", "2026-12-09T00:00:00Z"));
    assert.equal(
      (await readState(path))[ID1].expiresAt,
      "2026-12-08T00:00:00.000Z",
    );

    await recordInstall(path, ID1, rec("iPhone 13", "2026-12-15T00:00:00Z"));
    const expected = {
      [ID1]: {
        model: "iPhone 13",
        expiresAt: "2026-12-15T00:00:00.000Z",
        installedAt: "2026-12-01T00:00:00.000Z",
      },
      [ID2]: {
        model: "iPhone 14",
        expiresAt: "2026-12-09T00:00:00.000Z",
        installedAt: "2026-12-01T00:00:00.000Z",
      },
    };
    assert.deepEqual(await readState(path), expected);
    assert.deepEqual(JSON.parse(await Deno.readTextFile(path)), {
      version: 1,
      devices: expected,
    });
    // 一時ファイルが残らない
    assert.deepEqual(
      [...Deno.readDirSync(`${dir}/devices`)].map((e) => e.name),
      ["signing.json"],
    );
  }));

Deno.test("readState: 壊れた記録はエラー。エラー文に中身を含めず、上書きもしない", () =>
  withTmp(async (dir) => {
    const path = `${dir}/signing.json`;
    const broken = [
      `{"version":1,"devices":{"${ID1}": oops`,
      `${ID1}`,
      `null`,
      `{"version":2,"devices":{}}`,
      `{"version":1,"devices":[]}`,
      `{"version":1,"devices":{"${ID1}":{"model":"iPhone 13","expiresAt":"soon","installedAt":"2026-12-01T00:00:00Z"}}}`,
    ];
    for (const text of broken) {
      await Deno.writeTextFile(path, text);
      await assert.rejects(readState(path), (e: Error) => {
        assert.match(e.message, /壊れています/);
        assert.ok(!e.message.includes("00000000"), e.message);
        return true;
      }, text);
      await assert.rejects(
        recordInstall(path, ID2, rec("iPhone 14", "2026-12-09T00:00:00Z")),
      );
      assert.equal(await Deno.readTextFile(path), text);
    }
  }));
