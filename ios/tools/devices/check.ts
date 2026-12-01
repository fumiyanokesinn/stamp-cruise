// 署名期限の確認。期限の 24 時間前を過ぎた端末を loop の human-gates に積む（D-112・D-300）
// 画面に出すのはここで組み立てた行だけ。identifier と外部コマンドの出力は出さない。

import { resolve } from "node:path";
import { realRunner, type Runner } from "./lib/exec.ts";
import { formatJst, isReinstallDue, resolveNow } from "./lib/expiry.ts";
import { addReinstallGate, gateText } from "./lib/gates.ts";
import { readState, signingPath, stateRoot } from "./lib/state.ts";

const GATES = "state/human-gates.md";

type Env = Record<string, string | undefined>;

export async function runCheck(
  opts: { now: Date; env: Env; repoRoot: string; runner?: Runner },
): Promise<{ added: string[]; existing: string[]; notDue: string[] }> {
  const { now, env, repoRoot, runner = realRunner() } = opts;
  // commit.sh は HOME から loop の場所を決めて push するので、渡された HOME が無ければ何もしない
  const home = env.HOME;
  if (!home) throw new Error("HOME がありません");

  const due: { model: string; expiresAt: Date }[] = [];
  const notDue: string[] = [];
  for (const rec of Object.values(await readState(signingPath(env)))) {
    const expiresAt = new Date(rec.expiresAt);
    if (isReinstallDue(expiresAt, now)) {
      due.push({ model: rec.model, expiresAt });
    } else notDue.push(`${rec.model} ${formatJst(expiresAt)}`);
  }

  const added: string[] = [];
  const existing: string[] = [];
  if (due.length === 0) return { added, existing, notDue };

  const loopDir = `${home}/Workspace/stamp-cruise-loop`;
  const gatesPath = `${loopDir}/${GATES}`;
  let md = await Deno.readTextFile(gatesPath);
  const addedModels = new Set<string>();
  for (const { model, expiresAt } of due) {
    const result = addReinstallGate(md, model, expiresAt, now);
    md = result.md;
    (result.added ? added : existing).push(gateText(model, expiresAt));
    if (result.added) addedModels.add(model);
  }
  if (added.length === 0) return { added, existing, notDue };

  await Deno.writeTextFile(gatesPath, md);
  await commit(
    runner,
    repoRoot,
    loopDir,
    `reinstall reminder ${[...addedModels].join(",")}`,
    env,
  );
  return { added, existing, notDue };
}

async function commit(
  runner: Runner,
  repoRoot: string,
  loopDir: string,
  message: string,
  env: Env,
): Promise<void> {
  const { code, stdout, stderr } = await runner.run(
    [resolve(repoRoot, "scripts/loop/commit.sh"), message, GATES],
    { cwd: loopDir, env: { HOME: env.HOME! } },
  );
  if (code === 0) return;
  const logDir = `${stateRoot(env)}/devices/logs`;
  const log = `${logDir}/check-reinstall.log`;
  await Deno.mkdir(logDir, { recursive: true });
  await Deno.writeTextFile(log, stdout + stderr);
  throw new Error(
    `commit.sh が失敗しました（終了コード ${code}）。ログ: ${log}`,
  );
}

if (import.meta.main) {
  try {
    const env = Deno.env.toObject();
    const result = await runCheck({
      now: resolveNow(Deno.args, env),
      env,
      repoRoot: resolve(import.meta.dirname!, "../../.."),
    });
    for (const text of result.added) {
      console.log(`入れ直しを積みました: ${text}`);
    }
    for (const text of result.existing) console.log(`積み済み: ${text}`);
    for (const text of result.notDue) console.log(`期限まで: ${text}`);
  } catch (e) {
    console.error(
      `入れ直しの確認に失敗しました: ${e instanceof Error ? e.message : e}`,
    );
    Deno.exit(1);
  }
}
