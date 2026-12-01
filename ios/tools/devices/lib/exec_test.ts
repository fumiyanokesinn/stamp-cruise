import assert from "node:assert/strict";
import { realRunner, tool } from "./exec.ts";

Deno.test("realRunner: 終了コードと stdout・stderr を返す", async () => {
  const result = await realRunner().run([
    "/bin/sh",
    "-c",
    "echo out; echo err >&2; exit 7",
  ]);
  assert.deepEqual(result, { code: 7, stdout: "out\n", stderr: "err\n" });
});

Deno.test("realRunner: stdin を渡せる（パイプより大きくても詰まらない）", async () => {
  const input = "x".repeat(1_000_000);
  const result = await realRunner().run(["/bin/cat"], { stdin: input });
  assert.equal(result.code, 0);
  assert.equal(result.stdout, input);
});

Deno.test("realRunner: stdin を読まずに終わるコマンドでも結果を返す", async () => {
  const result = await realRunner().run(["/bin/sh", "-c", "exit 3"], {
    stdin: "x".repeat(1_000_000),
  });
  assert.equal(result.code, 3);
});

Deno.test("realRunner: cwd で実行する", async () => {
  const dir = await Deno.realPath(await Deno.makeTempDir());
  try {
    const result = await realRunner().run(["/bin/pwd", "-P"], { cwd: dir });
    assert.equal(result.stdout, `${dir}\n`);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
});

Deno.test("realRunner: 出力を画面に出さない", async () => {
  const script = `
    import { realRunner } from ${
    JSON.stringify(new URL("./exec.ts", import.meta.url).href)
  };
    await realRunner().run(["/bin/sh", "-c", "echo secret-out; echo secret-err >&2"]);
  `;
  const result = await realRunner().run(
    [Deno.execPath(), "run", "--no-config", "--no-lock", "--allow-all", "-"],
    { stdin: script },
  );
  assert.deepEqual(result, { code: 0, stdout: "", stderr: "" });
});

Deno.test("tool: 既定のコマンド", () => {
  assert.deepEqual(tool("devicectl", {}), ["xcrun", "devicectl"]);
  assert.deepEqual(tool("xcodebuild", {}), ["xcodebuild"]);
  assert.deepEqual(tool("security", {}), ["security"]);
  assert.deepEqual(tool("xcodegen", {}), ["xcodegen"]);
});

Deno.test("tool: 環境変数の 1 つの実行ファイルに置き換える", () => {
  const env = {
    STAMPCRUISE_DEVICECTL: "/stub/device ctl",
    STAMPCRUISE_XCODEBUILD: "/stub/xcodebuild",
    STAMPCRUISE_SECURITY: "/stub/security",
    STAMPCRUISE_XCODEGEN: "/stub/xcodegen",
  };
  assert.deepEqual(tool("devicectl", env), ["/stub/device ctl"]);
  assert.deepEqual(tool("xcodebuild", env), ["/stub/xcodebuild"]);
  assert.deepEqual(tool("security", env), ["/stub/security"]);
  assert.deepEqual(tool("xcodegen", env), ["/stub/xcodegen"]);
});
