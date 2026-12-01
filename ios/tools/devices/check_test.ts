// 本物の scripts/loop/commit.sh を、一時 HOME の loop の写し（origin はローカルの bare）で動かす
import assert from "node:assert/strict";
import { resolve } from "node:path";
import { runCheck } from "./check.ts";
import type { Runner } from "./lib/exec.ts";
import { recordInstall, signingPath } from "./lib/state.ts";

const REPO = resolve(import.meta.dirname!, "../../..");
const ID13 = "00000000-0000-0000-0000-000000000001";
const ID14 = "00000000-0000-0000-0000-000000000002";
const EXPIRES13 = new Date("2026-12-08T03:00:00Z");
const EXPIRES14 = new Date("2026-12-11T03:00:00Z");
const TEXT13 = "実機への入れ直し（iPhone 13、期限 2026-12-08 12:00）";
// iPhone 13 だけが期限の 1 日前を過ぎている / 2 台とも過ぎていない
const ONLY13 = new Date("2026-12-07T04:00:00Z");
const NONE = new Date("2026-12-07T02:00:00Z");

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

type Fixture = {
  env: Record<string, string>;
  loop: string;
  bare: string;
  git: (...args: string[]) => Promise<string>;
};

/** 一時 HOME を作って fn を動かし、本物の human-gates が変わっていないことを確かめる */
async function withFixture(fn: (f: Fixture) => Promise<void>) {
  const real = `${
    Deno.env.get("HOME")
  }/Workspace/stamp-cruise-loop/state/human-gates.md`;
  const realBefore = await sha256OrNull(real);
  const tmp = await Deno.makeTempDir();
  try {
    const home = `${tmp}/home`;
    const loop = `${home}/Workspace/stamp-cruise-loop`;
    const bare = `${tmp}/origin.git`;
    const env = { HOME: home, STAMPCRUISE_STATE_DIR: `${tmp}/state` };
    const git = async (...args: string[]) => {
      const out = await new Deno.Command("git", {
        args,
        env,
        stdout: "piped",
        stderr: "piped",
      }).output();
      assert.ok(
        out.success,
        `git ${args.join(" ")}: ${new TextDecoder().decode(out.stderr)}`,
      );
      return new TextDecoder().decode(out.stdout);
    };

    await Deno.mkdir(`${loop}/state`, { recursive: true });
    await git("init", "-q", "--bare", "-b", "loop", bare);
    await git("init", "-q", "-b", "loop", loop);
    await git("-C", loop, "config", "user.name", "Test User");
    await git("-C", loop, "config", "user.email", "test@example.com");
    await git("-C", loop, "config", "commit.gpgsign", "false");
    await Deno.copyFile(
      `${REPO}/ios/tools/devices/testdata/loop/state/human-gates.md`,
      `${loop}/state/human-gates.md`,
    );
    await Deno.writeTextFile(
      `${loop}/state/features.json`,
      `{"features":[]}\n`,
    );
    await git("-C", loop, "add", "state");
    await git("-C", loop, "commit", "-q", "-m", "init");
    await git("-C", loop, "remote", "add", "origin", bare);
    await git("-C", loop, "push", "-q", "origin", "loop");

    for (
      const [id, model, expiresAt] of [[ID13, "iPhone 13", EXPIRES13], [
        ID14,
        "iPhone 14",
        EXPIRES14,
      ]] as const
    ) {
      await recordInstall(signingPath(env), id, {
        model,
        expiresAt,
        installedAt: new Date("2026-12-01T03:00:00Z"),
      });
    }
    assert.ok(loop.startsWith(`${tmp}/`));
    await fn({ env, loop, bare, git });
  } finally {
    await Deno.remove(tmp, { recursive: true });
    assert.equal(
      await sha256OrNull(real),
      realBefore,
      "本物の human-gates が変わった",
    );
  }
}

const head = async (f: Fixture) =>
  (await f.git("-C", f.bare, "rev-parse", "loop")).trim();
const commits = async (f: Fixture) =>
  Number(await f.git("-C", f.bare, "rev-list", "--count", "loop"));

Deno.test("runCheck: 2 回動かしても、期限の近い 1 台の 1 件とコミット 1 件だけが loop に増える", () =>
  withFixture(async (f) => {
    const before = await head(f);
    const opts = { now: ONLY13, env: f.env, repoRoot: REPO };

    const first = await runCheck(opts);
    assert.deepEqual(first, {
      added: [TEXT13],
      existing: [],
      notDue: ["iPhone 14 2026-12-11 12:00"],
    });
    const afterFirst = await head(f);

    const second = await runCheck(opts);
    assert.deepEqual(second, {
      added: [],
      existing: [TEXT13],
      notDue: ["iPhone 14 2026-12-11 12:00"],
    });
    const after = await head(f);

    console.log(
      `--- 2 回実行した後の差分: git diff ${before.slice(0, 8)} ${
        after.slice(0, 8)
      } -- state/human-gates.md`,
    );
    console.log(
      await f.git(
        "-C",
        f.bare,
        "diff",
        before,
        after,
        "--",
        "state/human-gates.md",
      ),
    );
    console.log(
      `--- 2 回目の実行だけの差分（${afterFirst.slice(0, 8)} → ${
        after.slice(0, 8)
      }）:`,
    );
    console.log(
      await f.git(
        "-C",
        f.bare,
        "diff",
        afterFirst,
        after,
        "--",
        "state/human-gates.md",
      ) || "（差分なし）",
    );

    assert.equal(after, afterFirst);
    assert.equal(await commits(f), 2);
    const gates = await f.git(
      "-C",
      f.bare,
      "show",
      "loop:state/human-gates.md",
    );
    assert.equal(gates.split(TEXT13).length - 1, 1);
    assert.equal(gates.split("- 入れ直し (").length - 1, 1);
    assert.ok(!gates.includes("iPhone 14"));
    assert.ok(!gates.includes("00000000"));
    assert.equal(
      (await f.git("-C", f.bare, "log", "-1", "--format=%s", "loop")).trim(),
      "loop: reinstall reminder iPhone 13",
    );
    assert.equal(await f.git("-C", f.loop, "status", "--porcelain"), "");
  }));

Deno.test("runCheck: 2 台とも期限の 1 日前より前なら何も増えない", () =>
  withFixture(async (f) => {
    const before = await head(f);
    for (let i = 0; i < 2; i++) {
      const result = await runCheck({ now: NONE, env: f.env, repoRoot: REPO });
      assert.deepEqual(result, {
        added: [],
        existing: [],
        notDue: ["iPhone 13 2026-12-08 12:00", "iPhone 14 2026-12-11 12:00"],
      });
    }
    assert.equal(await head(f), before);
    assert.equal(await f.git("-C", f.loop, "status", "--porcelain"), "");
  }));

Deno.test("runCheck: 2 台とも過ぎていれば 2 件を 1 回のコミットで積む", () =>
  withFixture(async (f) => {
    const result = await runCheck({
      now: new Date("2026-12-12T00:00:00Z"),
      env: f.env,
      repoRoot: REPO,
    });
    assert.equal(result.added.length, 2);
    assert.equal(await commits(f), 2);
    assert.equal(
      (await f.git("-C", f.bare, "log", "-1", "--format=%s", "loop")).trim(),
      "loop: reinstall reminder iPhone 13,iPhone 14",
    );
  }));

Deno.test("runCheck: 記録が無ければ human-gates を読み書きしない", () =>
  withFixture(async (f) => {
    await Deno.remove(signingPath(f.env));
    await Deno.remove(`${f.loop}/state/human-gates.md`);
    const result = await runCheck({ now: ONLY13, env: f.env, repoRoot: REPO });
    assert.deepEqual(result, { added: [], existing: [], notDue: [] });
    assert.equal(await commits(f), 1);
  }));

Deno.test("runCheck: HOME が無ければエラー", async () => {
  await assert.rejects(
    runCheck({ now: ONLY13, env: {}, repoRoot: REPO }),
    /HOME/,
  );
});

// commit.sh を呼ぶ Runner の差し替え（本物は上のテストが realRunner で動かす）
function recorder(code: number) {
  const calls: Parameters<Runner["run"]>[] = [];
  const runner: Runner = {
    run(...args) {
      calls.push(args);
      return Promise.resolve({ code, stdout: "out\n", stderr: "err\n" });
    },
  };
  return { runner, calls };
}

Deno.test("runCheck: commit.sh は渡した Runner で、loop を cwd・HOME を指定して呼ぶ", () =>
  withFixture(async (f) => {
    const { runner, calls } = recorder(0);
    await runCheck({ now: ONLY13, env: f.env, repoRoot: REPO, runner });
    assert.deepEqual(calls, [[
      [
        `${REPO}/scripts/loop/commit.sh`,
        "reinstall reminder iPhone 13",
        "state/human-gates.md",
      ],
      { cwd: f.loop, env: { HOME: f.env.HOME } },
    ]]);
    assert.equal(await commits(f), 1);
  }));

Deno.test("runCheck: Runner の終了コードが 0 でなければエラー。出力はログにだけ書く", () =>
  withFixture(async (f) => {
    const { runner } = recorder(7);
    const log =
      `${f.env.STAMPCRUISE_STATE_DIR}/devices/logs/check-reinstall.log`;
    await assert.rejects(
      runCheck({ now: ONLY13, env: f.env, repoRoot: REPO, runner }),
      {
        message: `commit.sh が失敗しました（終了コード 7）。ログ: ${log}`,
      },
    );
    assert.equal(await Deno.readTextFile(log), "out\nerr\n");
  }));

async function checkReinstall(f: Fixture, now: string) {
  const out = await new Deno.Command(`${REPO}/ios/tools/check-reinstall`, {
    args: ["--now", now],
    env: f.env,
    cwd: f.env.HOME, // 入口はどこから呼んでも repo を自分の場所から決める
    stdout: "piped",
    stderr: "piped",
  }).output();
  const text = (b: Uint8Array) => new TextDecoder().decode(b);
  return { code: out.code, stdout: text(out.stdout), stderr: text(out.stderr) };
}

Deno.test("check-reinstall: 終了コード 0 と、決まった行だけの出力", () =>
  withFixture(async (f) => {
    const first = await checkReinstall(f, ONLY13.toISOString());
    assert.equal(first.code, 0, first.stderr);
    assert.equal(
      first.stdout,
      `入れ直しを積みました: ${TEXT13}\n期限まで: iPhone 14 2026-12-11 12:00\n`,
    );
    assert.equal(first.stderr, "");

    const second = await checkReinstall(f, ONLY13.toISOString());
    assert.equal(second.code, 0, second.stderr);
    assert.equal(
      second.stdout,
      `積み済み: ${TEXT13}\n期限まで: iPhone 14 2026-12-11 12:00\n`,
    );
    assert.equal(await commits(f), 2);
  }));

Deno.test("check-reinstall: 壊れた記録は終了コード 1。中身を出さず、何も積まない", () =>
  withFixture(async (f) => {
    await Deno.writeTextFile(
      signingPath(f.env),
      `{"version":1,"devices":{"${ID13}": oops`,
    );
    const r = await checkReinstall(f, ONLY13.toISOString());
    assert.equal(r.code, 1);
    assert.equal(r.stdout, "");
    assert.match(r.stderr, /壊れています/);
    assert.ok(!r.stderr.includes("00000000"), r.stderr);
    assert.equal(await commits(f), 1);
  }));

Deno.test("check-reinstall: human-gates を書けなければ終了コード 1", () =>
  withFixture(async (f) => {
    await Deno.chmod(`${f.loop}/state/human-gates.md`, 0o400);
    const r = await checkReinstall(f, ONLY13.toISOString());
    assert.equal(r.code, 1);
    assert.equal(r.stdout, "");
    assert.equal(await commits(f), 1);
  }));

Deno.test("check-reinstall: commit.sh の失敗は終了コード 1。出力は画面でなくログへ", () =>
  withFixture(async (f) => {
    await f.git(
      "-C",
      f.loop,
      "remote",
      "set-url",
      "origin",
      `${f.bare}-missing`,
    );
    const r = await checkReinstall(f, ONLY13.toISOString());
    assert.equal(r.code, 1);
    assert.equal(r.stdout, "");
    assert.match(r.stderr, /commit\.sh が失敗しました（終了コード 4）/);
    assert.ok(!r.stderr.includes("REFUSED"), r.stderr);
    const log = await Deno.readTextFile(
      `${f.env.STAMPCRUISE_STATE_DIR}/devices/logs/check-reinstall.log`,
    );
    assert.match(log, /REFUSED/);
  }));
