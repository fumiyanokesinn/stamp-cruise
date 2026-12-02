// E-005 受入テスト（QA）。実装のテスト・testdata は使わず、入口（ios/tools/install-devices・check-reinstall）を
// 別プロセスで動かし、外部コマンドはここで作るスタブに差し替える。値は全部作り物。
// loop は一時ディレクトリの写し（origin も一時の bare リポジトリ）で、本物の loop には書かない。

import assert from "node:assert/strict";
import { resolve } from "node:path";

const ROOT = resolve(import.meta.dirname!, "../../..");
// 入口は sandbox に写したリポジトリから動かす（手元の ios/signing.local を読まないように）
const INSTALL = "ios/tools/install-devices";
const CHECK = "ios/tools/check-reinstall";

// 画面・human-gates に出てはいけない値（スタブがわざと stdout・stderr に出す）
const TEAM = "QAT3AM0042";
const APPLE_ID = "qa-apple-id@example.invalid";
const SECRETS = [
  TEAM,
  APPLE_ID,
  "QA-UDID-13",
  "QA-UDID-14",
  "QA-ID-13",
  "QA-ID-14",
  "QA Phone Thirteen",
  "QA Phone Fourteen",
];

// 期限（本物の loop に漏れたら分かるように遠い日付）
const EXPIRES = "2031-03-14T09:00:00Z"; // JST 2031-03-14 18:00
const EXPIRES_JST = "2031-03-14 18:00";
const NOT_DUE = "2031-03-07T09:00:00Z";

const STUB = `#!/bin/sh
dir=$(cd "$(dirname "$0")" && pwd)
name=$(basename "$0")
{ printf '%s' "$name"; for a in "$@"; do printf '\\t%s' "$a"; done; printf '\\n'; } >>"$dir/calls.log"
noise="${SECRETS.join(" ")}"
echo "$noise" >&2
[ "$name" = security ] || echo "$noise"
out=; dev=; prev=
for a in "$@"; do
  [ "$prev" = --json-output ] && out=$a
  [ "$prev" = --device ] && dev=$a
  prev=$a
done
case "$name $1 $2" in
  "devicectl list devices") cp "$dir/list.json" "$out" ;;
  "devicectl device info")
    if [ -f "$dir/lock-$dev.json" ]; then cp "$dir/lock-$dev.json" "$out"; else cp "$dir/lock-default.json" "$out"; fi ;;
  "devicectl device install")
    echo '{"info":{"outcome":"success"},"result":{}}' >"$out"
    if grep -qxF -- "$dev" "$dir/install-fail" 2>/dev/null; then exit 1; fi ;;
  "security cms -D") cat "$dir/profile.plist" ;;
  xcodebuild*) [ -f "$dir/xcodebuild-fail" ] && exit 65 ;;
esac
exit 0
`;

type Dev = {
  id: string;
  udid: string;
  name: string;
  model: string;
  type?: string;
  reality?: string;
  pairing?: string;
  transport?: string;
  tunnel?: string;
  devMode?: string;
};

const IPHONE13: Dev = {
  id: "QA-ID-13",
  udid: "QA-UDID-13",
  name: "QA Phone Thirteen",
  model: "iPhone 13",
  transport: "wired",
  tunnel: "connected",
};
const IPHONE14: Dev = {
  id: "QA-ID-14",
  udid: "QA-UDID-14",
  name: "QA Phone Fourteen",
  model: "iPhone 14",
  transport: "localNetwork",
  tunnel: "disconnected",
};

function deviceJson(d: Dev) {
  return {
    identifier: d.id,
    hardwareProperties: {
      deviceType: d.type ?? "iPhone",
      marketingName: d.model,
      platform: d.type === "appleWatch" ? "watchOS" : "iOS",
      reality: d.reality ?? "physical",
      udid: d.udid,
    },
    connectionProperties: {
      authenticationType: "manualPairing",
      pairingState: d.pairing ?? "paired",
      potentialHostnames: [`${d.udid}.coredevice.local`],
      transportType: d.transport ?? "wired",
      tunnelState: d.tunnel ?? "connected",
    },
    deviceProperties: {
      name: d.name,
      developerModeStatus: d.devMode ?? "enabled",
      bootState: "booted",
    },
    visibilityClass: "default",
  };
}

function listJson(devs: Dev[]) {
  return {
    info: { outcome: "success" },
    result: { devices: devs.map(deviceJson) },
  };
}

function lockJson(passcodeRequired: boolean) {
  return {
    info: { outcome: "success" },
    result: {
      deviceIdentifier: "x",
      passcodeRequired,
      unlockedSinceBoot: true,
    },
  };
}

function profilePlist(expires: string, udids: string[]) {
  const date = expires.replace(/\.\d+Z$/, "Z");
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>AppIDName</key><string>StampCruise</string>
  <key>CreationDate</key><date>2031-03-07T09:00:00Z</date>
  <key>ExpirationDate</key><date>${date}</date>
  <key>Name</key><string>iOS Team Provisioning Profile: io.github.fumiyanokesinn.stampcruise</string>
  <key>ProvisionedDevices</key>
  <array>${udids.map((u) => `<string>${u}</string>`).join("")}</array>
  <key>TeamIdentifier</key><array><string>${TEAM}</string></array>
  <key>TeamName</key><string>${APPLE_ID} (Personal Team)</string>
</dict>
</plist>
`;
}

const GATES_FIXTURE = `# 人の確認待ち

ループが機械的に検証できないもの。

確認が必要な種類:

- 実機への入れ直し（D-019。無料の Apple ID の署名は 7 日で切れる。Mac につないで \`make install-devices\`）

## 待ち一覧

（なし）

## 解消済み

- G-001 (2026-12-01) | user の手作業 | 例
`;

async function sh(
  cmd: string[],
  opts: { cwd?: string; env?: Record<string, string> } = {},
) {
  const out = await new Deno.Command(cmd[0], {
    args: cmd.slice(1),
    cwd: opts.cwd,
    env: opts.env,
    stdout: "piped",
    stderr: "piped",
  }).output();
  const d = new TextDecoder();
  return {
    code: out.code,
    stdout: d.decode(out.stdout),
    stderr: d.decode(out.stderr),
  };
}

async function git(cwd: string, ...args: string[]) {
  const r = await sh(["git", ...args], { cwd });
  if (r.code !== 0) throw new Error(`git ${args.join(" ")}: ${r.stderr}`);
  return r.stdout;
}

class Sandbox {
  constructor(
    readonly dir: string,
    readonly bin: string,
    readonly home: string,
    readonly state: string,
    readonly loop: string,
    readonly remote: string,
    readonly repo: string,
  ) {}

  static async create(gates = GATES_FIXTURE): Promise<Sandbox> {
    const dir = await Deno.makeTempDir({ prefix: "e005-qa-" });
    const bin = `${dir}/bin`;
    const home = `${dir}/home`;
    const state = `${dir}/state`;
    const loop = `${home}/Workspace/stamp-cruise-loop`;
    const remote = `${dir}/remote.git`;
    // 入口・本体・commit.sh を写す（実行の root は写しになり、本物の ios/signing.local は読まれない）
    const repo = `${dir}/repo`;
    await Deno.mkdir(`${repo}/ios`, { recursive: true });
    await Deno.mkdir(`${repo}/scripts`, { recursive: true });
    // 2 アカウントのファイル（有無だけ見られる。偽の値）
    await Deno.writeTextFile(
      `${repo}/ios/accounts.local.json`,
      JSON.stringify({
        supabase: {
          url: "https://example.invalid",
          publishableKey: "fake-key",
        },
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
      }),
    );
    for (const p of ["ios/tools", "scripts/loop", "scripts/lib"]) {
      const r = await sh(["cp", "-R", `${ROOT}/${p}`, `${repo}/${p}`]);
      if (r.code !== 0) throw new Error(`cp ${p}: ${r.stderr}`);
    }
    await Deno.mkdir(bin, { recursive: true });
    await Deno.mkdir(`${loop}/state`, { recursive: true });
    await Deno.writeTextFile(`${bin}/stub.sh`, STUB, { mode: 0o755 });
    for (const n of ["devicectl", "xcodebuild", "xcodegen", "security"]) {
      await Deno.symlink(`${bin}/stub.sh`, `${bin}/${n}`);
    }
    await Deno.writeTextFile(
      `${bin}/lock-default.json`,
      JSON.stringify(lockJson(false)),
    );
    await Deno.writeTextFile(
      `${bin}/profile.plist`,
      profilePlist(EXPIRES, ["QA-UDID-13", "QA-UDID-14"]),
    );
    // loop の写し（origin は一時の bare リポジトリ）
    await git(dir, "init", "-q", "--bare", "-b", "loop", remote);
    await git(loop, "init", "-q", "-b", "loop");
    await git(loop, "config", "user.name", "qa");
    await git(loop, "config", "user.email", "qa@example.invalid");
    await git(loop, "config", "commit.gpgsign", "false");
    await Deno.writeTextFile(`${loop}/state/human-gates.md`, gates);
    await Deno.writeTextFile(
      `${loop}/state/features.json`,
      JSON.stringify({ features: [] }),
    );
    await git(loop, "add", ".");
    await git(loop, "commit", "-q", "-m", "init");
    await git(loop, "remote", "add", "origin", remote);
    await git(loop, "push", "-q", "-u", "origin", "loop");
    return new Sandbox(dir, bin, home, state, loop, remote, repo);
  }

  async setList(devs: Dev[]) {
    await Deno.writeTextFile(
      `${this.bin}/list.json`,
      JSON.stringify(listJson(devs)),
    );
  }

  async setLocked(id: string) {
    await Deno.writeTextFile(
      `${this.bin}/lock-${id}.json`,
      JSON.stringify(lockJson(true)),
    );
  }

  async calls(name?: string): Promise<string[][]> {
    let text = "";
    try {
      text = await Deno.readTextFile(`${this.bin}/calls.log`);
    } catch {
      return [];
    }
    return text.split("\n").filter((l) => l !== "").map((l) => l.split("\t"))
      .filter((c) => name === undefined || c[0] === name);
  }

  env(extra: Record<string, string> = {}): Record<string, string> {
    return {
      PATH: Deno.env.get("PATH") ?? "/usr/bin:/bin",
      HOME: this.home,
      STAMPCRUISE_STATE_DIR: this.state,
      STAMPCRUISE_DEVICECTL: `${this.bin}/devicectl`,
      STAMPCRUISE_XCODEBUILD: `${this.bin}/xcodebuild`,
      STAMPCRUISE_XCODEGEN: `${this.bin}/xcodegen`,
      STAMPCRUISE_SECURITY: `${this.bin}/security`,
      ...extra,
    };
  }

  // clearEnv: 親の STAMPCRUISE_TEAM_ID などを持ち込まない
  async run(
    entry: string,
    extra: Record<string, string> = {},
    args: string[] = [],
  ) {
    const out = await new Deno.Command(`${this.repo}/${entry}`, {
      args,
      env: this.env(extra),
      clearEnv: true,
      stdout: "piped",
      stderr: "piped",
    }).output();
    const d = new TextDecoder();
    const r = {
      code: out.code,
      stdout: d.decode(out.stdout),
      stderr: d.decode(out.stderr),
    };
    console.log(
      `--- ${entry.split("/").pop()} ${
        args.join(" ")
      } → exit ${r.code}\n[stdout]\n${r.stdout}[stderr]\n${r.stderr}`,
    );
    for (const s of SECRETS) {
      assert.ok(!r.stdout.includes(s), `stdout に ${s} が出た`);
      assert.ok(!r.stderr.includes(s), `stderr に ${s} が出た`);
    }
    return r;
  }

  install(extra: Record<string, string> = {}) {
    return this.run(INSTALL, {
      STAMPCRUISE_TEAM_ID: TEAM,
      STAMPCRUISE_NOW: NOT_DUE,
      ...extra,
    });
  }

  async signing(): Promise<
    Record<string, { model: string; expiresAt: string }>
  > {
    const text = await Deno.readTextFile(`${this.state}/devices/signing.json`);
    return JSON.parse(text).devices;
  }

  gates(): Promise<string> {
    return Deno.readTextFile(`${this.loop}/state/human-gates.md`);
  }

  async remoteCommits(): Promise<number> {
    return Number(
      (await git(this.remote, "rev-list", "--count", "loop")).trim(),
    );
  }

  async cleanup() {
    await Deno.remove(this.dir, { recursive: true });
  }
}

async function withSandbox(
  fn: (s: Sandbox) => Promise<void>,
  gates?: string,
) {
  const s = await Sandbox.create(gates);
  try {
    await fn(s);
  } finally {
    await s.cleanup();
  }
}

function excluded(stdout: string): string[] {
  return stdout.split("\n").filter((l) => l.startsWith("除外:"));
}

// ---------- AC2 / F-0401: Team ID が無い ----------

Deno.test("AC2: Team ID が無いとビルドせず設定手順を出して 0 以外", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    const r = await s.run(INSTALL, { STAMPCRUISE_NOW: NOT_DUE });
    assert.notEqual(r.code, 0);
    for (
      const w of [
        "Xcode",
        "Apple ID",
        "Team ID",
        "STAMPCRUISE_TEAM_ID",
        "ios/signing.local",
      ]
    ) {
      assert.ok(
        r.stdout.includes(w) || r.stderr.includes(w),
        `手順に ${w} が無い`,
      );
    }
    assert.deepEqual(await s.calls("xcodebuild"), []);
    assert.deepEqual(await s.calls("xcodegen"), []);
    assert.deepEqual(await s.calls("security"), []);
  });
});

Deno.test("AC2: 形式の違う Team ID も無いのと同じ扱い（ビルドしない）", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    const r = await s.run(INSTALL, { STAMPCRUISE_TEAM_ID: "abc" });
    assert.notEqual(r.code, 0);
    assert.deepEqual(await s.calls("xcodebuild"), []);
  });
});

// ---------- AC3 / F-0402: 使える iPhone が無い ----------

Deno.test("AC3: 一覧が空ならビルドせず「iPhone が見つかりません」で 0 以外", async () => {
  await withSandbox(async (s) => {
    await s.setList([]);
    const r = await s.install();
    assert.notEqual(r.code, 0);
    const all = r.stdout + r.stderr;
    assert.match(all, /iPhone が見つかりません/);
    assert.match(all, /ケーブル/);
    assert.match(all, /Wi-Fi/);
    assert.match(all, /ロックを解除/);
    assert.deepEqual(await s.calls("xcodebuild"), []);
    assert.deepEqual(await s.calls("xcodegen"), []);
  });
});

Deno.test("AC3: 使えない端末しか無いときも同じ（ビルドしない）", async () => {
  await withSandbox(async (s) => {
    await s.setList([
      { ...IPHONE13, tunnel: "unavailable" },
      { ...IPHONE14, pairing: "unpaired" },
    ]);
    const r = await s.install();
    assert.notEqual(r.code, 0);
    assert.match(r.stdout + r.stderr, /iPhone が見つかりません/);
    assert.equal(excluded(r.stdout).length, 2);
    assert.deepEqual(await s.calls("xcodebuild"), []);
  });
});

// ---------- AC4 / F-0403: 端末の選び方（一覧 4 種 + ロック + DEVICES=） ----------

function installedIds(calls: string[][]): string[] {
  return calls.filter((c) => c[1] === "device" && c[2] === "install").map((c) =>
    c[c.indexOf("--device") + 1]
  );
}

Deno.test("AC4-1: 0 台（シミュレーターだけ）→ 選ばない", async () => {
  await withSandbox(async (s) => {
    await s.setList([
      {
        id: "SIM-1",
        udid: "SIM-U1",
        name: "sim",
        model: "iPhone 13",
        reality: "simulated",
        transport: "sameMachine",
        tunnel: "disconnected",
      },
    ]);
    const r = await s.install();
    assert.notEqual(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), []);
  });
});

Deno.test("AC4-2: ケーブル 1 台 → その 1 台を選んで入れる", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    const r = await s.install();
    assert.equal(r.code, 0);
    assert.deepEqual(excluded(r.stdout), []);
    assert.deepEqual(installedIds(await s.calls("devicectl")), ["QA-ID-13"]);
    assert.match(r.stdout, /iPhone 13: 成功/);
  });
});

Deno.test("AC4-3: Wi-Fi 1 台 + 使えない 1 台 → Wi-Fi だけ選び、使えない方は理由 1 行", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE14, {
      ...IPHONE13,
      transport: "localNetwork",
      tunnel: "unavailable",
    }]);
    const r = await s.install();
    assert.equal(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), ["QA-ID-14"]);
    const ex = excluded(r.stdout);
    assert.equal(ex.length, 1);
    assert.match(ex[0], /iPhone 13/);
    assert.match(ex[0], /切断/);
  });
});

Deno.test("AC4-4: iPhone 以外（iPad・Apple Watch）を含む → iPhone だけ、ほかは理由 1 行ずつ", async () => {
  await withSandbox(async (s) => {
    await s.setList([
      {
        id: "QA-ID-PAD",
        udid: "QA-UDID-PAD",
        name: "QA Pad",
        model: "iPad Air",
        type: "iPad",
      },
      {
        id: "QA-ID-W",
        udid: "QA-UDID-W",
        name: "QA Watch",
        model: "Apple Watch",
        type: "appleWatch",
      },
      IPHONE13,
    ]);
    const r = await s.install();
    assert.equal(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), ["QA-ID-13"]);
    const ex = excluded(r.stdout);
    assert.equal(ex.length, 2);
    assert.ok(ex.some((l) => /iPad/.test(l) && /iPhone ではない/.test(l)));
    assert.ok(
      ex.some((l) => /Apple Watch/.test(l) && /iPhone ではない/.test(l)),
    );
  });
});

Deno.test("AC4: ロック中・未ペアリング・デベロッパモード OFF は選ばず理由を出す", async () => {
  await withSandbox(async (s) => {
    await s.setList([
      IPHONE13,
      IPHONE14,
      {
        id: "QA-ID-X",
        udid: "QA-UDID-X",
        name: "QA X",
        model: "iPhone 15",
        pairing: "unpaired",
      },
      {
        id: "QA-ID-Y",
        udid: "QA-UDID-Y",
        name: "QA Y",
        model: "iPhone 12",
        devMode: "disabled",
      },
    ]);
    await s.setLocked("QA-ID-14");
    const r = await s.install();
    assert.equal(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), ["QA-ID-13"]);
    const ex = excluded(r.stdout);
    assert.equal(ex.length, 3);
    assert.ok(ex.some((l) => /iPhone 14/.test(l) && /ロック/.test(l)));
    assert.ok(ex.some((l) => /iPhone 15/.test(l) && /ペアリング/.test(l)));
    assert.ok(ex.some((l) => /iPhone 12/.test(l) && /デベロッパ/.test(l)));
  });
});

Deno.test("AC4: DEVICES= で対象を絞れる（機種名）", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13, IPHONE14]);
    const r = await s.install({ DEVICES: "iPhone 14" });
    assert.equal(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), ["QA-ID-14"]);
    assert.ok(!/iPhone 13: 成功/.test(r.stdout));
  });
});

// ---------- AC5 / F-0404: 署名とインストール ----------

Deno.test("AC5: Personal Team の自動署名で Release を 1 回ビルドし、端末ごとに devicectl で入れる", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13, IPHONE14]);
    const r = await s.install();
    assert.equal(r.code, 0);
    const builds = await s.calls("xcodebuild");
    assert.equal(builds.length, 1);
    const argv = builds[0];
    for (
      const a of [
        "Release",
        "generic/platform=iOS",
        "-allowProvisioningUpdates",
        "-allowProvisioningDeviceRegistration",
        `DEVELOPMENT_TEAM=${TEAM}`,
        "CODE_SIGN_STYLE=Automatic",
        "CODE_SIGNING_ALLOWED=YES",
        "build",
      ]
    ) {
      assert.ok(argv.includes(a), `xcodebuild の引数に ${a} が無い`);
    }
    assert.equal(argv[argv.indexOf("-configuration") + 1], "Release");
    assert.deepEqual(installedIds(await s.calls("devicectl")).sort(), [
      "QA-ID-13",
      "QA-ID-14",
    ]);
    assert.match(r.stdout, /iPhone 13: 成功/);
    assert.match(r.stdout, /iPhone 14: 成功/);
  });
});

Deno.test("AC5: 1 台失敗 → 0 以外。成功した端末の結果と記録は残る", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13, IPHONE14]);
    await Deno.writeTextFile(`${s.bin}/install-fail`, "QA-ID-14\n");
    const r = await s.install();
    assert.notEqual(r.code, 0);
    assert.match(r.stdout, /iPhone 13: 成功/);
    assert.match(r.stderr, /iPhone 14: 失敗/);
    const rec = await s.signing();
    assert.deepEqual(Object.values(rec).map((v) => v.model), ["iPhone 13"]);
  });
});

Deno.test("AC5: ビルド失敗 → 0 以外で、インストールしない", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    await Deno.writeTextFile(`${s.bin}/xcodebuild-fail`, "");
    const r = await s.install();
    assert.notEqual(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), []);
  });
});

// ---------- AC7 / F-0406: 期限の記録と判定 ----------

Deno.test("AC7: インストールのたびにプロファイルの ExpirationDate を端末ごとに git 管理外へ記録", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13, IPHONE14]);
    assert.equal((await s.install()).code, 0);
    let rec = await s.signing();
    assert.equal(Object.keys(rec).length, 2);
    for (const v of Object.values(rec)) {
      assert.equal(
        new Date(v.expiresAt).toISOString(),
        new Date(EXPIRES).toISOString(),
      );
    }
    // 入れ直すと新しい期限で上書き
    const next = "2031-03-21T09:00:00Z";
    await Deno.writeTextFile(
      `${s.bin}/profile.plist`,
      profilePlist(next, ["QA-UDID-13", "QA-UDID-14"]),
    );
    assert.equal(
      (await s.install({
        DEVICES: "iPhone 13",
        STAMPCRUISE_NOW: "2031-03-14T08:00:00Z",
      })).code,
      0,
    );
    rec = await s.signing();
    const by = Object.fromEntries(
      Object.values(rec).map((
        v,
      ) => [v.model, new Date(v.expiresAt).toISOString()]),
    );
    assert.equal(by["iPhone 13"], new Date(next).toISOString());
    assert.equal(by["iPhone 14"], new Date(EXPIRES).toISOString());
    // 記録はリポジトリの外
    assert.ok(!s.state.startsWith(ROOT));
  });
});

// 期限 2031-03-14T09:00Z の 24 時間前 = 2031-03-13T09:00Z
const POINTS: [string, string, boolean][] = [
  ["前日の前（24 時間前の 1 秒前）", "2031-03-13T08:59:59Z", false],
  ["ちょうど 24 時間前", "2031-03-13T09:00:00Z", true],
  ["24 時間前の 1 秒後", "2031-03-13T09:00:01Z", true],
  ["期限切れ", "2031-03-14T10:00:00Z", true],
];

for (const [label, now, due] of POINTS) {
  Deno.test(`AC7: 判定（現在時刻を差し替え）: ${label} → ${due ? "入れ直し" : "まだ"}`, async () => {
    await withSandbox(async (s) => {
      await s.setList([IPHONE13]);
      assert.equal((await s.install()).code, 0);
      const before = await s.gates();
      const r = await s.run(CHECK, {}, ["--now", now]);
      assert.equal(r.code, 0);
      if (due) {
        assert.match(r.stdout, /入れ直しを積みました/);
        assert.notEqual(await s.gates(), before);
      } else {
        assert.match(r.stdout, /期限まで/);
        assert.equal(await s.gates(), before);
      }
    });
  });
}

Deno.test("AC7: STAMPCRUISE_NOW でも現在時刻を差し替えられる", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    assert.equal((await s.install()).code, 0);
    const r = await s.run(CHECK, { STAMPCRUISE_NOW: "2031-03-13T09:00:01Z" });
    assert.equal(r.code, 0);
    assert.match(r.stdout, /入れ直しを積みました/);
  });
});

// ---------- AC8 / F-0407: human-gates に 1 件だけ ----------

async function diffAdded(loop: string, from: string): Promise<string[]> {
  const d = await git(loop, "diff", from, "HEAD", "--", "state/human-gates.md");
  console.log(`--- human-gates の差分（写し）\n${d}`);
  return d.split("\n").filter((l) => l.startsWith("+") && !l.startsWith("+++"));
}

Deno.test("AC8: 2 回動いても同じ機種・同じ期限は 1 件だけ。commit.sh で origin に 1 コミット", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    assert.equal((await s.install()).code, 0);
    const base = (await git(s.loop, "rev-parse", "HEAD")).trim();
    const commits0 = await s.remoteCommits();

    const now = "2031-03-13T12:00:00Z";
    const r1 = await s.run(CHECK, {}, ["--now", now]);
    assert.equal(r1.code, 0);
    const r2 = await s.run(CHECK, {}, ["--now", "2031-03-14T00:00:00Z"]);
    assert.equal(r2.code, 0);
    assert.match(r2.stdout, /積み済み/);

    assert.equal(await s.remoteCommits(), commits0 + 1);
    assert.equal((await git(s.loop, "status", "--porcelain")).trim(), "");
    const added = (await diffAdded(s.loop, base)).filter((l) =>
      l.trim() !== "+"
    );
    assert.equal(added.length, 1);
    assert.ok(
      added[0].includes(
        `実機への入れ直し（iPhone 13、期限 ${EXPIRES_JST}）。Mac につないで \`make install-devices\``,
      ),
      added[0],
    );
    assert.ok(added[0].startsWith("+- "), "箇条書きの 1 件ではない");
    const md = await s.gates();
    const waitStart = md.indexOf("## 待ち一覧");
    const doneStart = md.indexOf("## 解消済み");
    const pos = md.indexOf("実機への入れ直し（iPhone 13");
    assert.ok(waitStart < pos && pos < doneStart, "待ち一覧の中に無い");
    for (const sec of SECRETS) {
      assert.ok(!md.includes(sec), `human-gates に ${sec}`);
    }
    const log = await git(s.loop, "log", "-p", "--format=%B", `${base}..HEAD`);
    for (const sec of SECRETS) {
      assert.ok(!log.includes(sec), `loop のコミットに ${sec}`);
    }
  });
});

Deno.test("AC8: 2 機種が期限前日 → 機種ごとに 1 件。再実行で増えない", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13, IPHONE14]);
    assert.equal((await s.install()).code, 0);
    const base = (await git(s.loop, "rev-parse", "HEAD")).trim();
    for (let i = 0; i < 2; i++) {
      assert.equal(
        (await s.run(CHECK, {}, ["--now", "2031-03-13T12:00:00Z"])).code,
        0,
      );
    }
    const added = (await diffAdded(s.loop, base)).filter((l) =>
      l.trim() !== "+"
    );
    assert.equal(added.length, 2);
    assert.ok(added.some((l) => l.includes("実機への入れ直し（iPhone 13、")));
    assert.ok(added.some((l) => l.includes("実機への入れ直し（iPhone 14、")));
  });
});

Deno.test("AC8: install-devices が期限前日の時刻で動くとその場で 1 件積む（2 回でも 1 件）", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    const base = (await git(s.loop, "rev-parse", "HEAD")).trim();
    // 新しいプロファイルの期限が既に 24 時間以内（例: 時刻を進めた検証）
    for (let i = 0; i < 2; i++) {
      const r = await s.install({ STAMPCRUISE_NOW: "2031-03-13T12:00:00Z" });
      assert.equal(r.code, 0);
    }
    const added = (await diffAdded(s.loop, base)).filter((l) =>
      l.trim() !== "+"
    );
    assert.equal(added.length, 1);
  });
});

Deno.test("AC8: 期限前（まだ）なら human-gates もコミットも変わらない", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    assert.equal((await s.install()).code, 0);
    const c0 = await s.remoteCommits();
    const before = await s.gates();
    assert.equal(
      (await s.run(CHECK, {}, ["--now", "2031-03-10T00:00:00Z"])).code,
      0,
    );
    assert.equal(await s.gates(), before);
    assert.equal(await s.remoteCommits(), c0);
  });
});

// ---------- 本物の loop を汚していない ----------

Deno.test("本物の loop の human-gates にテストの期限が無い", async () => {
  const real = `${
    Deno.env.get("HOME")
  }/Workspace/stamp-cruise-loop/state/human-gates.md`;
  let md: string;
  try {
    md = await Deno.readTextFile(real);
  } catch {
    return; // loop が無い環境（CI）では確かめようがない
  }
  assert.ok(
    !md.includes("2031-03-"),
    "本物の human-gates にテストの値が入った",
  );
});

// ---------- AC1 / F-0400: Team ID の置き場所 ----------

Deno.test("AC1: ios/signing.local は .gitignore で git に入らない", async () => {
  const r = await sh([
    "git",
    "check-ignore",
    "-q",
    "--no-index",
    "ios/signing.local",
  ], { cwd: ROOT });
  assert.equal(r.code, 0, "ios/signing.local が ignore されていない");
});

Deno.test("AC1: Team ID を git 管理外の ios/signing.local から読んでビルドに渡す（画面には出さない）", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    await Deno.writeTextFile(
      `${s.repo}/ios/signing.local`,
      `STAMPCRUISE_TEAM_ID=${TEAM}\n`,
    );
    const r = await s.run(INSTALL, { STAMPCRUISE_NOW: NOT_DUE });
    assert.equal(r.code, 0);
    const builds = await s.calls("xcodebuild");
    assert.equal(builds.length, 1);
    assert.ok(builds[0].includes(`DEVELOPMENT_TEAM=${TEAM}`));
  });
});

// ---------- 再 QA（15bdc142）で足したもの ----------

async function repoFiles(repo: string): Promise<string[]> {
  const r = await sh(["find", ".", "-print"], { cwd: repo });
  return r.stdout.split("\n").filter((l) => l !== "").sort();
}

Deno.test("AC7: STAMPCRUISE_STATE_DIR 無しでは記録は HOME の下（リポジトリの外）で、リポジトリの写しに何も増えない", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13]);
    const before = await repoFiles(s.repo);
    const env = { STAMPCRUISE_TEAM_ID: TEAM, STAMPCRUISE_NOW: NOT_DUE };
    // env() は STATE_DIR を入れるので、ここでは外して動かす
    const out = await new Deno.Command(`${s.repo}/${INSTALL}`, {
      env: Object.fromEntries(
        Object.entries(s.env(env)).filter(([k]) =>
          k !== "STAMPCRUISE_STATE_DIR"
        ),
      ),
      clearEnv: true,
      stdout: "piped",
      stderr: "piped",
    }).output();
    assert.equal(out.code, 0, new TextDecoder().decode(out.stderr));
    const path = `${s.home}/.local/state/stamp-cruise/devices/signing.json`;
    const rec = JSON.parse(await Deno.readTextFile(path)).devices;
    assert.deepEqual(
      Object.values(rec).map((v) => (v as { model: string }).model),
      [
        "iPhone 13",
      ],
    );
    const after = await repoFiles(s.repo);
    assert.deepEqual(after, before, "リポジトリの写しにファイルが増えた");
  });
});

Deno.test("AC5: プロファイルに UDID が無い端末は入れずに失敗、ほかの端末は入る（0 以外）", async () => {
  await withSandbox(async (s) => {
    await s.setList([IPHONE13, IPHONE14]);
    await Deno.writeTextFile(
      `${s.bin}/profile.plist`,
      profilePlist(EXPIRES, ["QA-UDID-13"]),
    );
    const r = await s.install();
    assert.notEqual(r.code, 0);
    assert.deepEqual(installedIds(await s.calls("devicectl")), ["QA-ID-13"]);
    assert.match(r.stdout, /iPhone 13: 成功/);
    assert.match(r.stderr, /iPhone 14: 失敗/);
    const rec = await s.signing();
    assert.deepEqual(Object.values(rec).map((v) => v.model), ["iPhone 13"]);
  });
});

// 本物の loop の human-gates を読み取りだけで写し、その写しに積む
const REAL_GATES = `${
  Deno.env.get("HOME")
}/Workspace/stamp-cruise-loop/state/human-gates.md`;
let realGates: string | null = null;
try {
  realGates = Deno.readTextFileSync(REAL_GATES);
} catch {
  realGates = null; // loop が無い環境（CI）
}

Deno.test({
  name:
    "AC8: 今の本物の human-gates の写しに 2 回動かして 1 件だけ（待ち一覧の中、ほかの行は変わらない）",
  ignore: realGates === null,
  fn: async () => {
    await withSandbox(async (s) => {
      await s.setList([IPHONE13]);
      assert.equal((await s.install()).code, 0);
      const base = (await git(s.loop, "rev-parse", "HEAD")).trim();
      for (const now of ["2031-03-13T12:00:00Z", "2031-03-14T00:00:00Z"]) {
        assert.equal((await s.run(CHECK, {}, ["--now", now])).code, 0);
      }
      const d = await git(
        s.loop,
        "diff",
        base,
        "HEAD",
        "--",
        "state/human-gates.md",
      );
      console.log(`--- 本物の写しへの差分\n${d}`);
      const added = d.split("\n").filter((l) =>
        l.startsWith("+") && !l.startsWith("+++") && l.trim() !== "+"
      );
      const removed = d.split("\n").filter((l) =>
        l.startsWith("-") && !l.startsWith("---") && l.trim() !== "-"
      );
      assert.equal(added.length, 1, added.join("\n"));
      assert.ok(
        added[0].startsWith("+- ") &&
          added[0].includes(
            `実機への入れ直し（iPhone 13、期限 ${EXPIRES_JST}）。Mac につないで \`make install-devices\``,
          ),
        added[0],
      );
      // 消えてよいのは「（なし）」だけ
      for (const l of removed) assert.equal(l.trim(), "-（なし）", l);
      const md = await s.gates();
      const lines = md.split("\n");
      const wait = lines.findIndex((l) => l.trimEnd() === "## 待ち一覧");
      const next = lines.findIndex((l, i) => i > wait && l.startsWith("## "));
      const pos = lines.findIndex((l) =>
        l.includes("実機への入れ直し（iPhone 13")
      );
      assert.ok(
        wait >= 0 && pos > wait && (next < 0 || pos < next),
        "待ち一覧の中に無い",
      );
    }, realGates!);
  },
});
