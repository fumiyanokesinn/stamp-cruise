// 使える iPhone に Release ビルドを入れ、署名の期限を記録する（D-300・D-301）
// 画面に出すのはここと lib で組み立てた行だけ（失敗の文は stderr、ほかは stdout）。外部コマンドの出力はログのファイルにだけ書く。

import { existsSync } from "node:fs";
import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { runCheck } from "./check.ts";
import { loadTeamId, TEAM_ID_HELP } from "./lib/config.ts";
import { realRunner, type Runner, tool } from "./lib/exec.ts";
import { formatJst, resolveNow } from "./lib/expiry.ts";
import { readProfile } from "./lib/profile.ts";
import {
  type Candidate,
  discover,
  excludedLines,
  labels,
  parseFilter,
} from "./lib/select.ts";
import {
  readState,
  recordInstall,
  signingPath,
  stateRoot,
} from "./lib/state.ts";

const USAGE = `使い方: ios/tools/install-devices [--help]
ケーブルか同じ Wi-Fi の iPhone に Release ビルドを入れます。DEVICES=<機種名など,...> で絞れます。
手順は ios/tools/README.md`;
const NO_DEVICE =
  "iPhone が見つかりません。ケーブルか同じ Wi-Fi でつなぎ、ロックを解除してください";
const TRUST =
  "端末の設定 → 一般 → VPN とデバイス管理 で開発元を信頼してから起動してください";

// 案内の文は D-307 (3)
const NO_ACCOUNTS =
  "ios/accounts.local.json がありません。アカウントのファイル（ios/accounts.local.json）を用意してからもう一度";

type Env = Record<string, string | undefined>;

type Options = {
  args: string[];
  env: Env;
  repoRoot: string;
  runner: Runner;
  now: Date;
  /** stdout に出す行 */
  out: (line: string) => void;
  /** stderr に出す行（失敗の文） */
  err: (line: string) => void;
};

export async function runInstall(opts: Options): Promise<number> {
  const { args, env, repoRoot, runner, now, out, err } = opts;
  if (args.length > 0) {
    const help = args.every((a) => a === "--help");
    (help ? out : err)(USAGE);
    return help ? 0 : 64;
  }

  const teamId = loadTeamId(env, repoRoot);
  if (!teamId) {
    err(TEAM_ID_HELP);
    return 2;
  }

  // 有無だけを見る（中身は読まない）。ビルドの前に止める（D-306）
  if (!existsSync(join(repoRoot, "ios", "accounts.local.json"))) {
    err(NO_ACCOUNTS);
    return 2;
  }

  // 例: 20261201T030000
  const stamp = now.toISOString().slice(0, 19).replace(/[-:]/g, "");

  let found: Awaited<ReturnType<typeof discover>>;
  try {
    found = await discover(runner, env, parseFilter(env.DEVICES));
  } catch (e) {
    // 例外の内容は devicectl の出力を含みうるので、画面に出さずログにだけ書く
    const logDir = `${stateRoot(env)}/devices/logs`;
    await mkdir(logDir, { recursive: true });
    const log = `${logDir}/${stamp}-devices.log`;
    await writeFile(log, `${e instanceof Error ? e.message : e}\n`);
    err(
      `端末の一覧を取得できません（ログ: ${log}）。Xcode が入っていて \`xcode-select -p\` が Xcode を指しているか確かめてください`,
    );
    return 3;
  }
  for (const line of excludedLines(found)) out(line);
  if (found.selected.length === 0) {
    err(NO_DEVICE);
    return 3;
  }
  const names = labels(found.selected);
  out(`対象: ${names.join("、")}`);

  const logDir = `${stateRoot(env)}/devices/logs`;
  await mkdir(logDir, { recursive: true });

  const buildLog = `${logDir}/${stamp}-build.log`;
  const profile = await build(runner, env, repoRoot, teamId, buildLog);
  if (!profile) {
    err(
      `ビルドに失敗しました（ログ: ${buildLog}）。Xcode で Apple ID にログインしているか、Team ID が合っているかを確かめてください`,
    );
    return 4;
  }

  let succeeded = 0;
  let firstInstall = false;
  for (const [index, device] of found.selected.entries()) {
    const label = names[index];
    if (!profile.provisionedDevices.includes(device.udid)) {
      err(
        `${label}: 失敗 — プロファイルに未登録（ケーブルでつないで信頼・デベロッパモードを ON にしてからもう一度）`,
      );
      continue;
    }
    const log = `${logDir}/${stamp}-install-${index + 1}.log`;
    if (!await install(runner, env, device, profile.appPath, log)) {
      err(
        `${label}: 失敗 — ロックを解除し、ケーブルか同じ Wi-Fi でつないでもう一度（ログ: ${log}）`,
      );
      continue;
    }
    const path = signingPath(env);
    try {
      const isNew = !(device.id in await readState(path));
      await recordInstall(path, device.id, {
        model: device.model,
        expiresAt: profile.expiresAt,
        installedAt: now,
      });
      firstInstall ||= isNew;
    } catch {
      err(
        `${label}: 失敗 — インストール後に署名の期限を記録できません（記録: ${path}）`,
      );
      continue;
    }
    succeeded += 1;
    out(`${label}: 成功（署名の期限 ${formatJst(profile.expiresAt)}）`);
  }

  if (succeeded > 0) {
    try {
      const result = await runCheck({ now, env, repoRoot, runner });
      for (const text of result.added) out(`入れ直しを積みました: ${text}`);
      for (const text of result.existing) out(`積み済み: ${text}`);
      for (const text of result.notDue) out(`期限まで: ${text}`);
    } catch {
      err("入れ直しの確認に失敗しました");
    }
  }
  if (firstInstall) out(TRUST);
  return succeeded === found.selected.length ? 0 : 5;
}

/** 外部コマンドを順に動かし、出力をログに書く。全部が終了コード 0 なら true */
async function runLogged(
  runner: Runner,
  commands: string[][],
  log: string,
  cwd?: string,
): Promise<boolean> {
  let text = "";
  let ok = true;
  for (const command of commands) {
    try {
      const { code, stdout, stderr } = await runner.run(command, { cwd });
      text += stdout + stderr;
      ok = code === 0;
      if (!ok) text += `\n終了コード ${code}\n`;
    } catch (e) {
      text += `\n起動できません: ${e instanceof Error ? e.message : e}\n`;
      ok = false;
    }
    if (!ok) break;
  }
  await writeFile(log, text);
  return ok;
}

async function build(
  runner: Runner,
  env: Env,
  repoRoot: string,
  teamId: string,
  log: string,
): Promise<
  { appPath: string; expiresAt: Date; provisionedDevices: string[] } | null
> {
  const ios = join(repoRoot, "ios");
  const built = await runLogged(
    runner,
    [
      [...tool("xcodegen", env), "generate", "--quiet"],
      [
        ...tool("xcodebuild", env),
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
        `DEVELOPMENT_TEAM=${teamId}`,
        "CODE_SIGN_STYLE=Automatic",
        "CODE_SIGNING_ALLOWED=YES",
        "build",
      ],
    ],
    log,
    ios,
  );
  if (!built) return null;
  const appPath = join(
    ios,
    "build/devices/Build/Products/Release-iphoneos/StampCruise.app",
  );
  try {
    return { appPath, ...await readProfile(runner, env, appPath) };
  } catch (e) {
    await writeFile(log, `\n${e instanceof Error ? e.message : e}\n`, {
      flag: "a",
    });
    return null;
  }
}

async function install(
  runner: Runner,
  env: Env,
  device: Candidate,
  appPath: string,
  log: string,
): Promise<boolean> {
  // --json-output の中身には identifier があるので、一時ディレクトリごと消す
  const dir = await mkdtemp(join(tmpdir(), "stampcruise-install-"));
  try {
    const command = [
      ...tool("devicectl", env),
      "device",
      "install",
      "app",
      "--device",
      device.id,
      appPath,
      "--quiet",
      "--json-output",
      join(dir, "install.json"),
    ];
    return await runLogged(runner, [command], log);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}

if (import.meta.main) {
  const env = Deno.env.toObject();
  let code = 1;
  try {
    let now: Date;
    try {
      now = resolveNow([], env);
    } catch (e) {
      console.error((e as Error).message); // 決まった文だけで、値は含まない
      Deno.exit(1);
    }
    code = await runInstall({
      args: Deno.args,
      env,
      repoRoot: resolve(import.meta.dirname!, "../../.."),
      runner: realRunner(),
      now,
      out: (line) => console.log(line),
      err: (line) => console.error(line),
    });
  } catch {
    // 想定外のエラー文には何が入るか分からないので出さない
    console.error("install-devices が失敗しました");
  }
  Deno.exit(code);
}
