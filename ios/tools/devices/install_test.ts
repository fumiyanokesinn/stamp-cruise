// 外部コマンドは testdata/stubs/tool.sh に差し替え、本物の Runner で動かす（plutil だけ本物）
import assert from "node:assert/strict";
import { dirname, resolve } from "node:path";
import { runInstall } from "./install.ts";
import { realRunner, type Runner } from "./lib/exec.ts";
import { readState, recordInstall, signingPath } from "./lib/state.ts";

const REPO = resolve(import.meta.dirname!, "../../..");
const DATA = `${REPO}/ios/tools/devices/testdata`;
const TOOLS = ["devicectl", "xcodebuild", "xcodegen", "security"];
const ID13 = "00000000-0000-0000-0000-000000000011";
const ID14 = "00000000-0000-0000-0000-000000000021";
const NOW = new Date("2026-12-01T03:00:00Z");
// testdata の期限は NOW の 7 日後ではない値にする（記録がプロファイル由来だと区別するため）。
// DUE は testdata の期限（2026-12-07T18:42:00Z）の 1 日前を過ぎた時刻
const DUE = new Date("2026-12-07T04:00:00Z");
// 2 アカウントのファイル（D-306 (a) の書式の偽の値。有無だけ見られる）
const ACCOUNTS = JSON.stringify({
  supabase: { url: "https://example.invalid", publishableKey: "fake-key" },
  adults: [
    {
      slot: "adult1",
      displayName: "Fake One",
      email: "one@example.invalid",
      password: "fake-pass-1",
    },
    {
      slot: "adult2",
      displayName: "Fake Two",
      email: "two@example.invalid",
      password: "fake-pass-2",
    },
  ],
});
const NO_DEVICE =
  "iPhone が見つかりません。ケーブルか同じ Wi-Fi でつなぎ、ロックを解除してください";
const TRUST =
  "端末の設定 → 一般 → VPN とデバイス管理 で開発元を信頼してから起動してください";
const UNREGISTERED =
  "失敗 — プロファイルに未登録（ケーブルでつないで信頼・デベロッパモードを ON にしてからもう一度）";
const SECRETS = [
  "TESTTEAM01",
  "TEST-UDID",
  "00000000-0000",
  "Test Phone",
  "Test Tablet",
  "Test Watch",
  "Test Simulator",
  "test@example.com",
  "noise-",
];

type Fixture = {
  tmp: string;
  root: string;
  state: string;
  env: Record<string, string>;
  /** スタブの設定ファイルを書く */
  set: (file: string, text: string) => Promise<void>;
  list: (file: string) => Promise<void>;
  /** lines は stdout、errors は stderr に出した行 */
  run: (
    opts?: { args?: string[]; now?: Date; runner?: Runner },
  ) => Promise<{ code: number; lines: string[]; errors: string[] }>;
  /** スタブの呼び出し。[名前, cwd, ...引数] */
  calls: (name?: string) => Promise<string[][]>;
  installed: () => Promise<string[]>;
};

async function withFixture(fn: (f: Fixture) => Promise<void>) {
  const tmp = await Deno.realPath(await Deno.makeTempDir());
  try {
    const bin = `${tmp}/bin`;
    const root = `${tmp}/repo`;
    const state = `${tmp}/state`;
    await Deno.mkdir(bin);
    await Deno.mkdir(`${root}/ios`, { recursive: true });
    await Deno.mkdir(`${tmp}/home`);
    // 2 アカウントのファイル（有無だけ見られる。中身は読まれない）
    await Deno.writeTextFile(`${root}/ios/accounts.local.json`, ACCOUNTS);
    const env: Record<string, string> = {
      HOME: `${tmp}/home`,
      STAMPCRUISE_STATE_DIR: state,
      STAMPCRUISE_TEAM_ID: "TESTTEAM01",
    };
    for (const name of TOOLS) {
      await Deno.symlink(`${DATA}/stubs/tool.sh`, `${bin}/${name}`);
      env[`STAMPCRUISE_${name.toUpperCase()}`] = `${bin}/${name}`;
    }
    const copy = (from: string, to: string) =>
      Deno.copyFile(`${DATA}/${from}`, `${bin}/${to}`);
    await copy("stubs/list-two.json", "list.json");
    await copy("devicectl/lock-unlocked.json", "lock.json");
    await copy("stubs/install-result.json", "install-result.json");
    await copy("profile/decoded.plist", "profile.plist");

    const calls = async (name?: string) => {
      let text = "";
      try {
        text = await Deno.readTextFile(`${bin}/calls.log`);
      } catch (e) {
        if (!(e instanceof Deno.errors.NotFound)) throw e;
      }
      return text.split("\n").filter(Boolean).map((l) => l.split("\t"))
        .filter((c) => !name || c[0] === name);
    };
    await fn({
      tmp,
      root,
      state,
      env,
      calls,
      set: (file, text) => Deno.writeTextFile(`${bin}/${file}`, text),
      list: (file) => copy(`devicectl/${file}`, "list.json"),
      async run(opts = {}) {
        const lines: string[] = [];
        const errors: string[] = [];
        const code = await runInstall({
          args: opts.args ?? [],
          env,
          repoRoot: root,
          runner: opts.runner ?? realRunner(),
          now: opts.now ?? NOW,
          out: (line) => lines.push(line),
          err: (line) => errors.push(line),
        });
        return { code, lines, errors };
      },
      async installed() {
        return (await calls("devicectl")).filter((c) => c[3] === "install")
          .map((c) => c[c.indexOf("--device") + 1]);
      },
    });
  } finally {
    await Deno.remove(tmp, { recursive: true });
  }
}

// TEAM_ID_HELP は環境変数名と手順だけで値を含まないので、そのまま調べてよい
function assertNoSecrets(lines: string[]) {
  const text = lines.join("\n");
  for (const secret of SECRETS) {
    assert.ok(!text.includes(secret), `出力に ${secret} がある: ${text}`);
  }
}

Deno.test("引数: --help は 0、それ以外は 64。どちらも外部コマンドを呼ばない", () =>
  withFixture(async (f) => {
    const help = await f.run({ args: ["--help"] });
    assert.equal(help.code, 0);
    assert.match(help.lines.join("\n"), /使い方/);
    assert.deepEqual(help.errors, []);
    for (const args of [["--now"], ["--help", "x"], [""]]) {
      const bad = await f.run({ args });
      assert.equal(bad.code, 64, JSON.stringify(args));
      assert.deepEqual(bad.lines, []);
      assert.deepEqual(bad.errors, help.lines);
    }
    assert.deepEqual(await f.calls(), []);
  }));

Deno.test("受入 2: Team ID が無ければ 2。手順を出し、何も呼ばない", () =>
  withFixture(async (f) => {
    delete f.env.STAMPCRUISE_TEAM_ID;
    const { code, lines, errors } = await f.run();
    assert.equal(code, 2);
    assert.deepEqual(lines, []);
    for (const step of ["\n1. ", "\n2. ", "\n3. ", "\n4. "]) {
      assert.ok(errors.join("\n").includes(step));
    }
    assert.deepEqual(await f.calls(), []);
  }));

Deno.test("2 アカウントのファイルが無ければ 2。案内は 1 行で、xcodegen・xcodebuild・security を呼ばない", () =>
  withFixture(async (f) => {
    await Deno.remove(`${f.root}/ios/accounts.local.json`);
    const { code, lines, errors } = await f.run();
    assert.equal(code, 2);
    assert.deepEqual(lines, []);
    assert.equal(errors.length, 1);
    assert.match(
      errors[0],
      /^ios\/accounts\.local\.json がありません。.+もう一度$/,
    );
    assert.deepEqual(await f.calls(), []);
  }));

Deno.test("ファイルがあればビルドまで進み、security は Keychain の値を読まない", () =>
  withFixture(async (f) => {
    const { code } = await f.run();
    assert.equal(code, 0);
    assert.equal((await f.calls("xcodegen")).length, 1);
    assert.equal((await f.calls("xcodebuild")).length, 1);
    const security = await f.calls("security");
    assert.ok(security.length > 0);
    for (const call of security) {
      assert.ok(
        !call.some((a) =>
          /^(find|add|delete)-(generic|internet)-password$/.test(a)
        ),
        call.join(" "),
      );
    }
  }));

Deno.test("Team ID は ios/signing.local からも読み、xcodebuild に渡すが画面に出さない", () =>
  withFixture(async (f) => {
    delete f.env.STAMPCRUISE_TEAM_ID;
    await Deno.writeTextFile(
      `${f.root}/ios/signing.local`,
      "STAMPCRUISE_TEAM_ID=TESTTEAM01\n",
    );
    const { code, lines, errors } = await f.run();
    assert.equal(code, 0);
    assert.ok(
      (await f.calls("xcodebuild"))[0].includes("DEVELOPMENT_TEAM=TESTTEAM01"),
    );
    assertNoSecrets([...lines, ...errors]);
  }));

Deno.test("受入 3: 端末が無ければ 3。xcodegen・xcodebuild を呼ばない", () =>
  withFixture(async (f) => {
    await f.list("list-empty.json");
    const { code, errors } = await f.run();
    assert.equal(code, 3);
    assert.deepEqual(errors, [NO_DEVICE]);
    assert.deepEqual((await f.calls()).map((c) => c[0]), ["devicectl"]);
  }));

const LIST_FAILURES = [
  {
    name: "終了コードが 0 でない",
    file: "devicectl.exit",
    text: "1",
    reason: "devicectl が終了コード 1 で失敗しました",
  },
  {
    name: "JSON でない",
    file: "list.json",
    text: "TEST-UDID-0011 Test Phone A",
    reason: "devicectl の出力が JSON ではありません",
  },
  {
    name: "outcome が success でない",
    file: "list.json",
    text: '{"info":{"outcome":"failed"},"result":{"devices":[]}}',
    reason: "端末の一覧が成功していません（info.outcome）",
  },
];

for (const c of LIST_FAILURES) {
  Deno.test(`端末の一覧が取れない（${c.name}）は 3。0 台とは別の文で、内容はログにだけ書く`, () =>
    withFixture(async (f) => {
      await f.set(c.file, c.text);
      const { code, lines, errors } = await f.run();
      assert.equal(code, 3);
      const log = `${f.state}/devices/logs/20261201T030000-devices.log`;
      assert.deepEqual(lines, []);
      assert.deepEqual(errors, [
        `端末の一覧を取得できません（ログ: ${log}）。Xcode が入っていて \`xcode-select -p\` が Xcode を指しているか確かめてください`,
      ]);
      assert.equal(await Deno.readTextFile(log), `${c.reason}\n`);
      assert.deepEqual((await f.calls()).map((x) => x[0]), ["devicectl"]);
      assertNoSecrets(errors);
    }));
}

const SIMULATORS = "シミュレーター 2 台は対象外";
const UNUSABLE = "除外: iPhone 13 — 切断（unavailable）";
const NON_IPHONE = [
  "除外: iPad Air — iPhone ではない（iPad）",
  "除外: Apple Watch SE — iPhone ではない（appleWatch）",
  "除外: iPhone 12 — 未ペアリング（unpaired）",
  "除外: iPhone 15 — デベロッパモード OFF（disabled）",
];
const CASES: {
  list: string;
  devices?: string;
  lines: string[];
  ids: string[];
}[] = [
  { list: "list-empty.json", lines: [SIMULATORS], ids: [] },
  { list: "list-wired-1.json", lines: ["対象: iPhone 13"], ids: [ID13] },
  {
    list: "list-wifi-1-unusable-1.json",
    lines: [UNUSABLE, "対象: iPhone 14"],
    ids: [ID14],
  },
  {
    list: "list-non-iphone.json",
    lines: [...NON_IPHONE, "対象: iPhone 14"],
    ids: ["00000000-0000-0000-0000-000000000033"],
  },
  {
    list: "list-wired-1.json",
    devices: "iphone 13",
    lines: ["対象: iPhone 13"],
    ids: [ID13],
  },
  {
    list: "list-wired-1.json",
    devices: "iPhone 14",
    lines: ["除外: iPhone 13 — DEVICES の対象外（iPhone 13）"],
    ids: [],
  },
  {
    list: "list-wifi-1-unusable-1.json",
    devices: "Test Phone B",
    lines: [UNUSABLE, "対象: iPhone 14"],
    ids: [ID14],
  },
];

for (const c of CASES) {
  Deno.test(`受入 4: ${c.list} DEVICES=${c.devices ?? "（なし）"} の対象と除外`, () =>
    withFixture(async (f) => {
      await f.list(c.list);
      if (c.devices) f.env.DEVICES = c.devices;
      const { code, lines, errors } = await f.run();
      assert.equal(code, c.ids.length > 0 ? 0 : 3);
      assert.deepEqual(lines.slice(0, c.lines.length), c.lines);
      if (c.ids.length === 0) assert.deepEqual(lines, c.lines);
      assert.deepEqual(errors, c.ids.length > 0 ? [] : [NO_DEVICE]);
      assert.deepEqual(await f.installed(), c.ids);
      assert.equal(
        (await f.calls("xcodebuild")).length,
        c.ids.length > 0 ? 1 : 0,
      );
      assertNoSecrets([...lines, ...errors]);
    }));
}

Deno.test("DEVICES で 2 台から 1 台に絞る", () =>
  withFixture(async (f) => {
    f.env.DEVICES = "iPhone 14";
    const { code, lines } = await f.run();
    assert.equal(code, 0);
    assert.deepEqual(lines.slice(0, 2), [
      "除外: iPhone 13 — DEVICES の対象外（iPhone 13）",
      "対象: iPhone 14",
    ]);
    assert.deepEqual(await f.installed(), [ID14]);
  }));

Deno.test("受入 5: 2 台成功は 0。コマンドの引数・順番・cwd と、画面の行", () =>
  withFixture(async (f) => {
    const { code, lines, errors } = await f.run();
    assert.equal(code, 0);
    assert.deepEqual(lines, [
      "対象: iPhone 13、iPhone 14",
      "iPhone 13: 成功（署名の期限 2026-12-08 03:42）",
      "iPhone 14: 成功（署名の期限 2026-12-08 03:42）",
      "期限まで: iPhone 13 2026-12-08 03:42",
      "期限まで: iPhone 14 2026-12-08 03:42",
      TRUST,
    ]);
    assert.deepEqual(errors, []);
    assertNoSecrets(lines);

    const calls = await f.calls();
    assert.deepEqual(calls.map((c) => c[0]), [
      "devicectl", // list
      "devicectl", // lockState
      "devicectl", // lockState
      "xcodegen",
      "xcodebuild",
      "security",
      "devicectl", // install
      "devicectl", // install
    ]);
    const ios = `${f.root}/ios`;
    assert.deepEqual(calls[3].slice(1), [ios, "generate", "--quiet"]);
    assert.deepEqual(calls[4].slice(1), [
      ios,
      "-project",
      "StampCruise.xcodeproj",
      "-scheme",
      "StampCruise",
      "-configuration",
      "Release",
      "-destination",
      "generic/platform=iOS",
      "-derivedDataPath",
      "build/devices",
      "-allowProvisioningUpdates",
      "-allowProvisioningDeviceRegistration",
      "DEVELOPMENT_TEAM=TESTTEAM01",
      "CODE_SIGN_STYLE=Automatic",
      "CODE_SIGNING_ALLOWED=YES",
      "build",
    ]);
    const app =
      `${ios}/build/devices/Build/Products/Release-iphoneos/StampCruise.app`;
    assert.deepEqual(calls[5].slice(2), [
      "cms",
      "-D",
      "-i",
      `${app}/embedded.mobileprovision`,
    ]);
    const install = calls[6].slice(2);
    assert.deepEqual(install.slice(0, -1), [
      "device",
      "install",
      "app",
      "--device",
      ID13,
      app,
      "--quiet",
      "--json-output",
    ]);
    // identifier が入る一時ファイルは残さない
    await assert.rejects(
      Deno.stat(dirname(install.at(-1)!)),
      Deno.errors.NotFound,
    );

    // 生の出力はログにだけある
    const logs = `${f.state}/devices/logs`;
    assert.match(
      await Deno.readTextFile(`${logs}/20261201T030000-build.log`),
      /noise-xcodegen[\s\S]*noise-xcodebuild/,
    );
    for (const n of [1, 2]) {
      assert.match(
        await Deno.readTextFile(`${logs}/20261201T030000-install-${n}.log`),
        /noise-devicectl/,
      );
    }
  }));

Deno.test("受入 7: 成功すると signing.json に機種名とプロファイルの期限が入る", () =>
  withFixture(async (f) => {
    await f.run();
    const record = (model: string) => ({
      model,
      expiresAt: "2026-12-07T18:42:00.000Z",
      installedAt: "2026-12-01T03:00:00.000Z",
    });
    assert.deepEqual(await readState(signingPath(f.env)), {
      [ID13]: record("iPhone 13"),
      [ID14]: record("iPhone 14"),
    });
  }));

Deno.test("開発元の信頼の行は、記録に無い端末が入ったときだけ最後に出す", () =>
  withFixture(async (f) => {
    assert.equal((await f.run()).lines.at(-1), TRUST);
    assert.ok(!(await f.run()).lines.includes(TRUST));
  }));

Deno.test("受入 5: 1 台のインストール失敗は 5。残りは続け、成功した端末だけ記録する", () =>
  withFixture(async (f) => {
    await f.set("install-fails", `${ID13}\n`);
    const { code, lines, errors } = await f.run();
    assert.equal(code, 5);
    const log = `${f.state}/devices/logs/20261201T030000-install-1.log`;
    assert.deepEqual(lines, [
      "対象: iPhone 13、iPhone 14",
      "iPhone 14: 成功（署名の期限 2026-12-08 03:42）",
      "期限まで: iPhone 14 2026-12-08 03:42",
      TRUST,
    ]);
    assert.deepEqual(errors, [
      `iPhone 13: 失敗 — ロックを解除し、ケーブルか同じ Wi-Fi でつないでもう一度（ログ: ${log}）`,
    ]);
    assert.deepEqual(await f.installed(), [ID13, ID14]);
    assert.deepEqual(Object.keys(await readState(signingPath(f.env))), [ID14]);
    assert.match(await Deno.readTextFile(log), /noise-devicectl/);
    assertNoSecrets([...lines, ...errors]);
  }));

Deno.test("全台のインストール失敗は 5。入れ直しの確認も記録もしない", () =>
  withFixture(async (f) => {
    await f.set("install-fails", `${ID13}\n${ID14}\n`);
    await recordInstall(signingPath(f.env), "old", {
      model: "iPhone 13",
      expiresAt: NOW,
      installedAt: NOW,
    });
    const { code, lines, errors } = await f.run();
    assert.equal(code, 5);
    assert.deepEqual(lines, ["対象: iPhone 13、iPhone 14"]);
    assert.equal(errors.length, 2);
    assert.deepEqual(Object.keys(await readState(signingPath(f.env))), ["old"]);
  }));

Deno.test("受入 5: プロファイルに無い端末は未登録の行で、install を呼ばない", () =>
  withFixture(async (f) => {
    const plist = await Deno.readTextFile(`${DATA}/profile/decoded.plist`);
    await f.set(
      "profile.plist",
      plist.replace("<string>TEST-UDID-0011</string>", ""),
    );
    const { code, lines, errors } = await f.run();
    assert.equal(code, 5);
    assert.deepEqual(errors, [`iPhone 13: ${UNREGISTERED}`]);
    assert.deepEqual(await f.installed(), [ID14]);
    assert.deepEqual(Object.keys(await readState(signingPath(f.env))), [ID14]);
    assertNoSecrets([...lines, ...errors]);
  }));

for (const failing of ["xcodegen", "xcodebuild", "security"]) {
  Deno.test(`受入 5: ${failing} の失敗は 4。インストールも記録もしない`, () =>
    withFixture(async (f) => {
      await f.set(`${failing}.exit`, "65");
      const { code, lines, errors } = await f.run();
      assert.equal(code, 4);
      const log = `${f.state}/devices/logs/20261201T030000-build.log`;
      assert.deepEqual(lines, ["対象: iPhone 13、iPhone 14"]);
      assert.deepEqual(errors, [
        `ビルドに失敗しました（ログ: ${log}）。Xcode で Apple ID にログインしているか、Team ID が合っているかを確かめてください`,
      ]);
      assert.deepEqual(await f.installed(), []);
      assert.deepEqual(await readState(signingPath(f.env)), {});
      assert.match(
        await Deno.readTextFile(log),
        new RegExp(`noise-${failing}|security が終了コード 65`),
      );
      if (failing === "xcodegen") {
        assert.deepEqual(await f.calls("xcodebuild"), []);
      }
      assertNoSecrets([...lines, ...errors]);
    }));
}

Deno.test("起動できないコマンドは 4", () =>
  withFixture(async (f) => {
    f.env.STAMPCRUISE_XCODEBUILD = `${f.tmp}/missing`;
    const { code, lines, errors } = await f.run();
    assert.equal(code, 4);
    assert.deepEqual(await f.installed(), []);
    assert.match(errors.join("\n"), /^ビルドに失敗しました/);
    assertNoSecrets([...lines, ...errors]);
  }));

Deno.test("記録が壊れていれば端末ごとに失敗の行で 5。中身は出さない", () =>
  withFixture(async (f) => {
    await Deno.mkdir(`${f.state}/devices`, { recursive: true });
    await Deno.writeTextFile(signingPath(f.env), `{"${ID13}": oops`);
    const { code, lines, errors } = await f.run();
    assert.equal(code, 5);
    assert.deepEqual(lines, ["対象: iPhone 13、iPhone 14"]);
    assert.equal(errors.length, 2);
    assert.equal(
      errors[1],
      `iPhone 14: 失敗 — インストール後に署名の期限を記録できません（記録: ${
        signingPath(f.env)
      }）`,
    );
    assert.deepEqual(await f.installed(), [ID13, ID14]);
    assertNoSecrets([...lines, ...errors]);
  }));

async function sha256OrNull(path: string): Promise<string | null> {
  try {
    const hash = await crypto.subtle.digest(
      "SHA-256",
      await Deno.readFile(path),
    );
    return [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, "0"))
      .join("");
  } catch (e) {
    if (e instanceof Deno.errors.NotFound) return null;
    throw e;
  }
}

Deno.test("loop の写しが無ければ確認の失敗の行だけで 0。本物の human-gates は変わらない", async () => {
  const real = `${
    Deno.env.get("HOME")
  }/Workspace/stamp-cruise-loop/state/human-gates.md`;
  const before = await sha256OrNull(real);
  await withFixture(async (f) => {
    const { code, lines, errors } = await f.run({ now: DUE });
    assert.equal(code, 0);
    assert.deepEqual(errors, ["入れ直しの確認に失敗しました"]);
    assert.equal(lines.at(-1), TRUST);
    assertNoSecrets([...lines, ...errors]);
  });
  assert.equal(
    await sha256OrNull(real),
    before,
    "本物の human-gates が変わった",
  );
});

// 一時 HOME の loop の写しと、一時 repo の commit.sh の差し替え（本物は check_test.ts で動かす）
async function fakeLoop(f: Fixture, commitExit: number) {
  const gates =
    `${f.env.HOME}/Workspace/stamp-cruise-loop/state/human-gates.md`;
  await Deno.mkdir(dirname(gates), { recursive: true });
  await Deno.writeTextFile(gates, "## 待ち一覧\n\n（なし）\n");
  await Deno.mkdir(`${f.root}/scripts/loop`, { recursive: true });
  const commit = `${f.root}/scripts/loop/commit.sh`;
  await Deno.writeTextFile(
    commit,
    `#!/bin/sh\necho 'TESTTEAM01 test@example.com'\nexit ${commitExit}\n`,
  );
  await Deno.chmod(commit, 0o755);
}

Deno.test("期限が近ければ、入れ直しの確認の行（積んだ・積み済み）を出す", () =>
  withFixture(async (f) => {
    await fakeLoop(f, 0);
    const first = await f.run({ now: DUE });
    const text = (model: string) =>
      `実機への入れ直し（${model}、期限 2026-12-08 03:42）`;
    assert.equal(first.code, 0);
    assert.deepEqual(first.lines.slice(-3, -1), [
      `入れ直しを積みました: ${text("iPhone 13")}`,
      `入れ直しを積みました: ${text("iPhone 14")}`,
    ]);
    const second = await f.run({ now: DUE });
    assert.deepEqual(second.lines.slice(-2), [
      `積み済み: ${text("iPhone 13")}`,
      `積み済み: ${text("iPhone 14")}`,
    ]);
    assert.deepEqual([...first.errors, ...second.errors], []);
    assertNoSecrets([...first.lines, ...second.lines]);
  }));

Deno.test("install-devices は入れ直しの確認にも自分の Runner を渡す", () =>
  withFixture(async (f) => {
    await fakeLoop(f, 0);
    const commands: string[] = [];
    const runner: Runner = {
      run(cmd, opts) {
        commands.push(cmd[0]);
        return realRunner().run(cmd, opts);
      },
    };
    assert.equal((await f.run({ now: DUE, runner })).code, 0);
    assert.equal(commands.at(-1), `${f.root}/scripts/loop/commit.sh`);
  }));

Deno.test("commit.sh が失敗しても終了コードはインストールの結果で決める", () =>
  withFixture(async (f) => {
    await fakeLoop(f, 4);
    await f.set("install-fails", `${ID13}\n`);
    const { code, lines, errors } = await f.run({ now: DUE });
    assert.equal(code, 5);
    assert.ok(errors.includes("入れ直しの確認に失敗しました"));
    assertNoSecrets([...lines, ...errors]);
  }));

// 入口の bash は本物の repo を自分の場所から決める。環境は空から作り、4 つの道具は必ず差し替える
async function entry(
  f: Fixture,
  script: string,
  args: string[],
  env: Record<string, string>,
  root = REPO,
) {
  const out = await new Deno.Command(`${root}/ios/tools/${script}`, {
    args,
    clearEnv: true,
    env,
    cwd: f.tmp,
    stdin: "null",
    stdout: "piped",
    stderr: "piped",
  }).output();
  const text = (b: Uint8Array) => new TextDecoder().decode(b);
  return { code: out.code, stdout: text(out.stdout), stderr: text(out.stderr) };
}

// ios/tools を一時フォルダに写し、偽の ios/accounts.local.json を置く（本物のリポジトリにはファイルを作らない）
async function copiedRoot(f: Fixture): Promise<string> {
  const root = `${f.tmp}/entry-repo`;
  await Deno.mkdir(`${root}/ios`, { recursive: true });
  const r = await new Deno.Command("cp", {
    args: ["-R", `${REPO}/ios/tools`, `${root}/ios/tools`],
  }).output();
  assert.equal(r.code, 0);
  await Deno.writeTextFile(`${root}/ios/accounts.local.json`, ACCOUNTS);
  return root;
}

const PATH = `${dirname(Deno.execPath())}:/usr/bin:/bin`;

Deno.test("install-devices（入口）: 終了コード 0・3・4・5・64 と、stdout・stderr の出力", () =>
  withFixture(async (f) => {
    const root = await copiedRoot(f);
    const run = (args: string[] = []) =>
      entry(f, "install-devices", args, {
        ...f.env,
        PATH,
        STAMPCRUISE_NOW: NOW.toISOString(),
      }, root);

    const help = await run(["--help"]);
    assert.equal(help.code, 0, help.stderr);
    assert.match(help.stdout, /^使い方/);
    assert.equal(help.stderr, "");
    const bad = await run(["--bad"]);
    assert.equal(bad.code, 64, bad.stderr);
    assert.equal(bad.stdout, "");
    assert.equal(bad.stderr, help.stdout);
    assert.deepEqual(await f.calls(), []);

    const ok = await run();
    assert.equal(ok.code, 0, ok.stderr);
    assert.match(ok.stdout, /^対象: iPhone 13、iPhone 14\n/);
    assert.ok(ok.stdout.endsWith(`${TRUST}\n`), ok.stdout);
    assert.equal(ok.stderr, "");
    assertNoSecrets([ok.stdout]);

    await f.set("install-fails", `${ID13}\n`);
    const partial = await run();
    assert.equal(partial.code, 5);
    assert.match(partial.stderr, /^iPhone 13: 失敗 — [^\n]*\n$/);
    assert.match(partial.stdout, /\niPhone 14: 成功/);
    assertNoSecrets([partial.stdout, partial.stderr]);

    await f.set("xcodebuild.exit", "65");
    const failed = await run();
    assert.equal(failed.code, 4);
    assert.equal(failed.stdout, "対象: iPhone 13、iPhone 14\n");
    assert.match(failed.stderr, /^ビルドに失敗しました/);
    assertNoSecrets([failed.stdout, failed.stderr]);

    await f.list("list-empty.json");
    const none = await run();
    assert.equal(none.code, 3);
    assert.equal(none.stderr, `${NO_DEVICE}\n`);
    assertNoSecrets([none.stdout, none.stderr]);
  }));

Deno.test("install-devices（入口）: STAMPCRUISE_NOW が読めなければ 1 で、何も呼ばない", () =>
  withFixture(async (f) => {
    const r = await entry(f, "install-devices", [], {
      ...f.env,
      PATH,
      STAMPCRUISE_NOW: "x",
    });
    assert.equal(r.code, 1);
    assert.match(r.stderr, /STAMPCRUISE_NOW の日時が読めません/);
    assert.deepEqual(await f.calls(), []);
  }));

// 本物の deno test を呼ぶと再帰するので、deno を差し替える
Deno.test("test.sh（入口）: check・fmt・test を順に呼び、失敗の終了コードを返す", () =>
  withFixture(async (f) => {
    const log = `${f.tmp}/deno.log`;
    const deno = `${f.tmp}/deno`;
    const run = async (failing: string) => {
      await Deno.writeTextFile(log, "");
      await Deno.writeTextFile(
        deno,
        `#!/bin/sh\necho "$*" >>'${log}'\n[ "$1" != '${failing}' ] || exit 1\n`,
      );
      await Deno.chmod(deno, 0o755);
      const { code } = await entry(f, "test.sh", [], {
        PATH: `${f.tmp}:/usr/bin:/bin`,
      });
      return { code, calls: (await Deno.readTextFile(log)).trim().split("\n") };
    };

    const ok = await run("none");
    assert.equal(ok.code, 0);
    assert.equal(ok.calls.length, 3);
    assert.match(
      ok.calls[0],
      /^check --no-config --no-lock .*ios\/tools\/devices\/install\.ts/,
    );
    assert.equal(
      ok.calls[1],
      "fmt --no-config --check --ignore=ios/tools/devices/testdata ios/tools/devices",
    );
    assert.equal(
      ok.calls[2],
      "test --no-config --no-lock --allow-all ios/tools/",
    );

    const check = await run("check");
    assert.notEqual(check.code, 0);
    assert.equal(check.calls.length, 1);
    const fmt = await run("fmt");
    assert.notEqual(fmt.code, 0);
    assert.equal(fmt.calls.length, 2);
    assert.notEqual((await run("test")).code, 0);
  }));
