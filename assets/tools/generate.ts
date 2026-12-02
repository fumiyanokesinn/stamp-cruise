// 生成: scripts/ai/run 経由で生成部を呼び、画像と sidecar を assets/work に残す（D-400・D-401）。
import { fileURLToPath } from "node:url";
import { basename, dirname, join, relative, resolve, sep } from "node:path";
import { installPair } from "./adopt.ts";
import { Kind, KINDS } from "./lib/kinds.ts";
import { decodePng } from "./lib/png.ts";

const USAGE =
  "Usage: generate.ts --kind <kind> --subject <文> [--ref <path>]... [--quality high] [--model gpt-image-2.5-sunburst] [--estimate-usd 1.00] [--generator <path>] [--dry-run] [--root <dir>]";
const QUALITIES = ["low", "medium", "high", "xhigh", "max"];
const MODELS = [
  "gpt-image-2.5-sunburst",
  "gpt-image-2.5-flare",
  "gpt-image-2.6-sunburst",
  "gpt-image-2.6-flare",
];
const MAX_REFS = 16;
const MAX_PROMPT_CHARS = 32000;
const PLACEHOLDER = "{{subject}}";
const REPO = dirname(dirname(dirname(fileURLToPath(import.meta.url))));

type Options = {
  kind: string;
  subject: string;
  refs: string[];
  quality: string;
  model: string;
  estimate: string;
  generator?: string;
  root?: string;
  dryRun: boolean;
};

function parseArgs(args: string[]): Options | undefined {
  const values = new Map<string, string>();
  const refs: string[] = [];
  let dryRun = false;
  const single = [
    "--kind",
    "--subject",
    "--quality",
    "--model",
    "--estimate-usd",
    "--generator",
    "--root",
  ];
  for (let i = 0; i < args.length; i++) {
    const flag = args[i];
    if (flag === "--dry-run") {
      if (dryRun) return;
      dryRun = true;
      continue;
    }
    const value = args[++i];
    // 空文字は引数の形としては正しい。内容の検査で失敗させる。
    if (value === undefined || value.startsWith("--")) return;
    if (flag === "--ref") refs.push(value);
    else if (single.includes(flag) && !values.has(flag)) {
      values.set(flag, value);
    } else return;
  }
  const kind = values.get("--kind"), subject = values.get("--subject");
  const generator = values.get("--generator"), root = values.get("--root");
  if (kind === undefined || subject === undefined) return;
  if (generator === "" || root === "") return;
  // --root はテスト用。本物の生成部を呼ぶ実行とは組み合わせない。
  if (root !== undefined && generator === undefined && !dryRun) return;
  return {
    kind,
    subject,
    refs,
    quality: values.get("--quality") ?? "high",
    model: values.get("--model") ?? "gpt-image-2.5-sunburst",
    estimate: values.get("--estimate-usd") ?? "1.00",
    generator,
    root,
    dryRun,
  };
}

/** 参照を検査し、生成部と sidecar に渡す root 相対パスを返す。 */
async function reference(root: string, ref: string): Promise<string> {
  if (ref.split("/").includes("..")) {
    throw new Error(`参照に .. は使えません: ${ref}`);
  }
  const real = await Deno.realPath(resolve(root, ref));
  const allowed = [
    join(root, "docs", "slides"),
    join(root, "assets", "source"),
  ];
  if (!ref || !allowed.some((dir) => real.startsWith(dir + sep))) {
    throw new Error(
      `参照は docs/slides/ か assets/source/ のファイルだけです: ${ref}`,
    );
  }
  if (!(await Deno.stat(real)).isFile) {
    throw new Error(`参照が通常ファイルではありません: ${ref}`);
  }
  return relative(root, real);
}

async function prompt(root: string, kind: Kind, subject: string) {
  const path = join(root, "assets", "prompts", `${kind}.txt`);
  const lines = (await Deno.readTextFile(path)).split("\n");
  const id = lines[0].match(/^id: ([a-z]+)-v[0-9]+$/);
  const body = lines.slice(2).join("\n");
  if (
    id?.[1] !== kind || lines[1] !== "---" ||
    body.split(PLACEHOLDER).length !== 2
  ) {
    throw new Error(`雛形の形式が違います: ${path}`);
  }
  // 置換関数にすると subject の $& などは展開されない。
  const text = body.replace(PLACEHOLDER, () => subject);
  if ([...text].length > MAX_PROMPT_CHARS) {
    throw new Error(`プロンプトが ${MAX_PROMPT_CHARS} 文字を超えます`);
  }
  return { text, templateId: lines[0].slice("id: ".length) };
}

/** scripts/ai/run が台帳に使う判定と同じ: 最後の非空行の COST_USD。 */
export function reportedCost(stdout: string): number | undefined {
  const last = stdout.split(/\r\n|\r|\n/).filter((line) => line.trim()).at(-1);
  const match = last?.match(/^COST_USD=([0-9.]+)\s*$/);
  if (!match) return;
  const cost = Number(match[1]);
  return Number.isFinite(cost) ? cost : undefined;
}

function randomDigits(): string {
  const [value] = crypto.getRandomValues(new Uint32Array(1));
  return String(value % 1_000_000).padStart(6, "0");
}

/**
 * 生成物を <kind>-<YYYYMMDD-HHMMSS>-<乱数>.{png,json} にする。時刻は UTC
 * （sidecar の created_at と同じ）。同じ名前があれば乱数を引き直す。
 */
export async function publish(
  workDir: string,
  kind: Kind,
  created: Date,
  png: string,
  json: string,
  random: () => string = randomDigits,
): Promise<string> {
  const stamp = created.toISOString().slice(0, 19).replace(/[-:]/g, "")
    .replace("T", "-");
  for (let attempt = 0; attempt < 100; attempt++) {
    const name = `${kind}-${stamp}-${random()}`;
    try {
      await installPair(
        png,
        join(workDir, `${name}.png`),
        join(workDir, `${name}.json`),
        json,
      );
      return `${name}.png`;
    } catch (error) {
      if (!(error instanceof Deno.errors.AlreadyExists)) throw error;
    }
  }
  throw new Error("空いているファイル名がありません");
}

async function writeAll(data: Uint8Array) {
  for (let at = 0; at < data.length;) {
    at += await Deno.stdout.write(data.subarray(at));
  }
}

/** stdout を流しながら控える。stderr はそのまま引き継ぐ。 */
async function run(command: string, args: string[], cwd: string) {
  const child = new Deno.Command(command, {
    args,
    cwd,
    stdout: "piped",
    stderr: "inherit",
  }).spawn();
  const decoder = new TextDecoder();
  let stdout = "", last = 10;
  for await (const chunk of child.stdout) {
    await writeAll(chunk);
    stdout += decoder.decode(chunk, { stream: true });
    if (chunk.length) last = chunk[chunk.length - 1];
  }
  stdout += decoder.decode();
  // 最後に出すパスを独立した行にする。
  if (last !== 10) await writeAll(new Uint8Array([10]));
  return { code: (await child.status).code, stdout };
}

function quote(arg: string): string {
  return /^[A-Za-z0-9_./=:-]+$/.test(arg)
    ? arg
    : `'${arg.replaceAll("'", `'\\''`)}'`;
}

async function generate(options: Options): Promise<void> {
  const { subject, quality, model, refs } = options;
  if (!Object.hasOwn(KINDS, options.kind)) {
    throw new Error(`kind が不正です: ${options.kind}`);
  }
  const kind = options.kind as Kind;
  if (!subject.trim()) throw new Error("subject が空です");
  if (!QUALITIES.includes(quality)) {
    throw new Error(`quality は ${QUALITIES.join(" / ")} のどれかです`);
  }
  if (!MODELS.includes(model)) {
    throw new Error(`model は ${MODELS.join(" / ")} のどれかです`);
  }
  // Number と scripts/ai/run で解釈が割れる表記（0x10 など）は受けない。
  const estimate = Number(options.estimate);
  if (
    !/^([0-9]+(\.[0-9]*)?|\.[0-9]+)$/.test(options.estimate) ||
    !Number.isFinite(estimate) || estimate <= 0
  ) {
    throw new Error("estimate-usd は正の有限の値にしてください");
  }
  if (refs.length > MAX_REFS) {
    throw new Error(`参照は ${MAX_REFS} 枚までです`);
  }

  const root = await Deno.realPath(options.root ?? REPO);
  const references: string[] = [];
  for (const ref of refs) references.push(await reference(root, ref));
  const { text, templateId } = await prompt(root, kind, subject);
  const { width, height, transparent } = KINDS[kind];
  const size = `${width}x${height}`;
  const background = transparent ? "transparent" : "opaque";

  // scripts/ai/ は常に本物の repo のもの。root が repo なら D-400 の相対形で呼ぶ。
  const inRepo = root === await Deno.realPath(REPO);
  const script = (name: string) =>
    inRepo ? `scripts/ai/${name}` : join(REPO, "scripts", "ai", name);
  const runner = script("run");
  const service = options.generator ? "openai-image-stub" : "openai-image";
  const generator = options.generator
    ? resolve(options.generator)
    : script("image-openai");
  const command = (runDir: string) => [
    "--service",
    service,
    "--estimate-usd",
    options.estimate,
    "--",
    generator,
    "--kind",
    kind,
    "--prompt-file",
    `${runDir}/prompt.txt`,
    "--size",
    size,
    "--background",
    background,
    "--quality",
    quality,
    "--model",
    model,
    ...references.flatMap((ref) => ["--ref", ref]),
    "--out",
    `${runDir}/out.png`,
  ];

  if (options.dryRun) {
    console.log(
      [runner, ...command("assets/work/.run-XXXXXX")].map(quote).join(" "),
    );
    return;
  }

  const workDir = join(root, "assets", "work");
  await Deno.mkdir(workDir, { recursive: true });
  const temporary = await Deno.makeTempDir({ dir: workDir, prefix: ".run-" });
  let result: string;
  try {
    const runDir = `assets/work/${basename(temporary)}`;
    await Deno.writeTextFile(join(temporary, "prompt.txt"), text);
    const { code, stdout } = await run(
      resolve(root, runner),
      command(runDir),
      root,
    );
    if (code !== 0) throw new Error(`生成に失敗しました（終了コード ${code}）`);
    const out = join(temporary, "out.png");
    try {
      if (!(await Deno.lstat(out)).isFile) {
        throw new Error("通常ファイルではありません");
      }
      await decodePng(await Deno.readFile(out));
    } catch (error) {
      throw new Error(
        `出力に復号できる PNG がありません: ${
          error instanceof Error ? error.message : error
        }`,
      );
    }
    const reported = reportedCost(stdout);
    const created = new Date();
    const sidecar = {
      kind,
      name: null,
      prompt: text,
      template_id: templateId,
      model,
      size,
      quality,
      background,
      references,
      created_at: created.toISOString(),
      cost_usd: reported ?? estimate,
      cost_source: reported === undefined ? "estimate" : "reported",
    };
    result = await publish(
      workDir,
      kind,
      created,
      out,
      JSON.stringify(sidecar, null, 2) + "\n",
    );
  } finally {
    await Deno.remove(temporary, { recursive: true });
  }
  console.log(`assets/work/${result}`);
}

export async function main(args: string[]): Promise<number> {
  const options = parseArgs(args);
  if (!options) {
    console.error(USAGE);
    return 2;
  }
  try {
    await generate(options);
    return 0;
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    return 1;
  }
}

// Deno.exit は finally を飛ばすので、後片付けを終えた main の外で呼ぶ。
if (import.meta.main) Deno.exit(await main(Deno.args));
