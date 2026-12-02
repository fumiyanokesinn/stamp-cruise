import { fileURLToPath } from "node:url";
import { join } from "node:path";
import { decodePng } from "./lib/png.ts";
import { ngLine, Violation } from "./lib/report.ts";

export const NAMES = [
  "sit-tablet",
  "sofa",
  "doze",
  "watch-tank",
  "nod",
  "clap",
  "cheer",
] as const;
const REACTIONS = ["nod", "clap", "cheer"] as const;
const KEYS = [
  "kind",
  "name",
  "prompt",
  "template_id",
  "model",
  "size",
  "quality",
  "background",
  "references",
  "created_at",
  "cost_usd",
  "cost_source",
];
const MAX_ROWS = 28;
const MAX_BOTTOM_DIFF = 32;
const MAX_HEIGHT_PERCENT = 15;
const HEADER = [
  "#",
  "call",
  "時刻",
  "対象",
  "採否",
  "reserved usd",
  "settled usd",
];

const repoAssets = fileURLToPath(new URL("../", import.meta.url));

export type Options = {
  assets: string;
  progress?: string;
  ledger?: string;
  /** 雛形 hammy の場所。既定は repo の assets/prompts/hammy.txt */
  template?: string;
};

type Json = Record<string, unknown>;

async function listDir(dir: string): Promise<Map<string, Deno.DirEntry>> {
  const found = new Map<string, Deno.DirEntry>();
  try {
    for await (const entry of Deno.readDir(dir)) {
      if (entry.name !== ".DS_Store") found.set(entry.name, entry);
    }
  } catch (error) {
    if (!(error instanceof Deno.errors.NotFound)) throw error;
  }
  return found;
}

async function fileSet(assets: string, out: Violation[]) {
  const groups: [string, string[]][] = [
    ["source/hammy", NAMES.flatMap((n) => [`${n}.png`, `${n}.json`])],
    ["export/hammy", NAMES.map((n) => `${n}.png`)],
  ];
  for (const [dir, expected] of groups) {
    const found = await listDir(join(assets, dir));
    for (const file of expected) {
      const entry = found.get(file);
      if (!entry || !entry.isFile) {
        out.push({
          path: `${dir}/${file}`,
          rule: "file-set",
          message: entry
            ? "通常ファイルではありません"
            : "ファイルがありません",
        });
      }
    }
    for (const file of [...found.keys()].sort()) {
      if (!expected.includes(file)) {
        out.push({
          path: `${dir}/${file}`,
          rule: "file-set",
          message: "余計なファイルです",
        });
      }
    }
  }
}

async function readTemplateLines(path: string): Promise<string[]> {
  const lines = (await Deno.readTextFile(path)).split(/\r?\n/);
  const start = lines.indexOf("---");
  return lines.slice(start + 1).map((l) => l.trim()).filter((l) =>
    l && !l.includes("{{subject}}")
  );
}

async function readSidecars(
  assets: string,
  out: Violation[],
): Promise<Map<string, Json>> {
  const sidecars = new Map<string, Json>();
  for (const name of NAMES) {
    const path = `source/hammy/${name}.json`;
    let text: string;
    try {
      text = await Deno.readTextFile(join(assets, path));
    } catch (error) {
      if (error instanceof Deno.errors.NotFound) continue; // file-set が報告
      throw error;
    }
    try {
      const value = JSON.parse(text);
      if (value === null || typeof value !== "object" || Array.isArray(value)) {
        throw new Error("JSON オブジェクトではありません");
      }
      sidecars.set(name, value as Json);
    } catch (error) {
      out.push({
        path,
        rule: "sidecar-keys",
        message: `JSON を読めません: ${
          error instanceof Error ? error.message : String(error)
        }`,
      });
    }
  }
  return sidecars;
}

function checkSidecar(
  name: string,
  s: Json,
  templateLines: string[],
  out: Violation[],
) {
  const path = `source/hammy/${name}.json`;
  const add = (rule: string, message: string) =>
    out.push({ path, rule, message });
  const missing = KEYS.filter((k) => !Object.hasOwn(s, k));
  if (missing.length) {
    add("sidecar-keys", `キーがありません: ${missing.join(", ")}`);
  }
  if (Object.hasOwn(s, "name") && s.name !== name) {
    add(
      "sidecar-keys",
      `name が ${name} と一致しません: ${JSON.stringify(s.name)}`,
    );
  }
  const expect = (key: string, ok: boolean, want: string) => {
    if (Object.hasOwn(s, key) && !ok) {
      add(
        "sidecar-value",
        `${key} は ${want} が必要です: ${JSON.stringify(s[key])}`,
      );
    }
  };
  expect("kind", s.kind === "hammy", "hammy");
  expect("size", s.size === "1024x1536", "1024x1536");
  expect("background", s.background === "transparent", "transparent");
  expect(
    "cost_usd",
    typeof s.cost_usd === "number" && Number.isFinite(s.cost_usd) &&
      s.cost_usd >= 0,
    "0 以上の数値",
  );
  expect(
    "cost_source",
    s.cost_source === "reported" || s.cost_source === "estimate",
    "reported か estimate",
  );

  if (Object.hasOwn(s, "references")) {
    const refs = Array.isArray(s.references) &&
        s.references.every((r) => typeof r === "string")
      ? s.references as string[]
      : undefined;
    if (!refs) {
      add("sidecar-refs", "references は文字列の配列が必要です");
    } else if (name === "sit-tablet") {
      if (!refs.some((r) => r.startsWith("docs/slides/") && r.length > 12)) {
        add("sidecar-refs", "docs/slides/ 配下の参照が 1 つ以上必要です");
      }
    } else if (!refs.includes("assets/source/hammy/sit-tablet.png")) {
      add(
        "sidecar-refs",
        "assets/source/hammy/sit-tablet.png が参照に必要です",
      );
    }
  }

  if (Object.hasOwn(s, "prompt")) {
    const prompt = typeof s.prompt === "string" ? s.prompt : "";
    const lost = templateLines.filter((l) => !prompt.includes(l));
    if (lost.length) {
      add(
        "sidecar-prompt",
        `雛形の行がありません: ${lost.map((l) => `「${l}」`).join(" ")}`,
      );
    }
    if (!/ポーズ：[ \t]*\S/.test(prompt)) {
      add("sidecar-prompt", "ポーズの記述（ポーズ：…）がありません");
    }
  }
}

type Measure = { top: number; bottom: number; height: number };

async function reactions(
  assets: string,
  out: Violation[],
  info: string[],
) {
  const measures = new Map<string, Measure>();
  for (const name of REACTIONS) {
    const path = `export/hammy/${name}.png`;
    let data: Uint8Array;
    try {
      data = await Deno.readFile(join(assets, path));
    } catch (error) {
      if (error instanceof Deno.errors.NotFound) continue; // file-set が報告
      throw error;
    }
    let image;
    try {
      image = await decodePng(data);
    } catch (error) {
      out.push({
        path,
        rule: "reaction-bottom",
        message: `PNG を復号できません: ${
          error instanceof Error ? error.message : String(error)
        }`,
      });
      continue;
    }
    const { width, height, rgba } = image;
    let top = -1;
    let bottom = -1;
    for (let y = 0; y < height && top < 0; y++) {
      for (let x = 0; x < width; x++) {
        if (rgba[(y * width + x) * 4 + 3] >= 128) {
          top = y;
          break;
        }
      }
    }
    for (let y = height - 1; y >= 0 && bottom < 0; y--) {
      for (let x = 0; x < width; x++) {
        if (rgba[(y * width + x) * 4 + 3] >= 128) {
          bottom = y;
          break;
        }
      }
    }
    if (top < 0) {
      out.push({
        path,
        rule: "reaction-bottom",
        message: "alpha 128 以上の画素がありません",
      });
      continue;
    }
    const m = { top, bottom, height: bottom - top + 1 };
    measures.set(name, m);
    info.push(
      `reaction ${name} top=${m.top} bottom=${m.bottom} height=${m.height}`,
    );
  }
  if (measures.size < REACTIONS.length) return;
  const all = [...measures.values()];
  const bottoms = all.map((m) => m.bottom);
  const heights = all.map((m) => m.height);
  const bottomDiff = Math.max(...bottoms) - Math.min(...bottoms);
  const heightDiff = Math.max(...heights) - Math.min(...heights);
  const maxHeight = Math.max(...heights);
  info.push(
    `reaction bottom-diff=${bottomDiff} (limit ${MAX_BOTTOM_DIFF}) height-diff=${heightDiff} (limit ${MAX_HEIGHT_PERCENT}% of ${maxHeight})`,
  );
  if (bottomDiff > MAX_BOTTOM_DIFF) {
    out.push({
      path: "export/hammy",
      rule: "reaction-bottom",
      message: `下端の差 ${bottomDiff}px > ${MAX_BOTTOM_DIFF}px`,
    });
  }
  if (heightDiff * 100 > maxHeight * MAX_HEIGHT_PERCENT) {
    out.push({
      path: "export/hammy",
      rule: "reaction-height",
      message:
        `高さの差 ${heightDiff}px > 最大の高さ ${maxHeight}px の ${MAX_HEIGHT_PERCENT}%`,
    });
  }
}

type Row = {
  call: string;
  target: string;
  verdict: string;
  reserved: number;
  settled: number;
};

function cells(line: string): string[] {
  return line.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map((c) =>
    c.trim()
  );
}

function parseProgress(text: string, path: string, out: Violation[]): Row[] {
  const add = (message: string) =>
    out.push({ path, rule: "progress-rows", message });
  const lines = text.split(/\r?\n/);
  const start = lines.findIndex((l) => /^##\s+生成の記録\s*$/.test(l));
  if (start < 0) {
    add("`## 生成の記録` 節がありません");
    return [];
  }
  const table: string[] = [];
  for (const line of lines.slice(start + 1)) {
    if (/^#{1,6}\s/.test(line)) break;
    if (line.trim().startsWith("|")) table.push(line);
  }
  if (!table.length) {
    add("表がありません");
    return [];
  }
  const header = cells(table[0]);
  if (header.join("|") !== HEADER.join("|")) {
    add(`表の列が違います: ${header.join(" | ")}`);
    return [];
  }
  const rows: Row[] = [];
  const body = table.slice(1).filter((l) =>
    !cells(l).every((c) => /^:?-+:?$/.test(c))
  );
  if (body.length > MAX_ROWS) add(`行数 ${body.length} > ${MAX_ROWS}`);
  body.forEach((line, i) => {
    const c = cells(line);
    if (c.length !== HEADER.length) {
      add(`${i + 1} 行目の列数が ${c.length}（${HEADER.length} が必要）です`);
      return;
    }
    const [, call, , target, verdict, reservedText, settledText] = c;
    const reserved = reservedText === "" ? NaN : Number(reservedText);
    const settled = settledText === "" ? NaN : Number(settledText);
    let ok = true;
    if (!call.replace(/`/g, "")) ok = false;
    if (!(NAMES as readonly string[]).includes(target)) ok = false;
    if (!["採用", "不採用", "未判定"].includes(verdict)) ok = false;
    if (!Number.isFinite(reserved) || !Number.isFinite(settled)) ok = false;
    if (!ok) {
      add(`${i + 1} 行目の値が不正です: ${c.join(" | ")}`);
      return;
    }
    rows.push({
      call: call.replace(/`/g, ""),
      target,
      verdict,
      reserved,
      settled,
    });
  });
  for (const name of NAMES) {
    const n = rows.filter((r) => r.target === name && r.verdict === "採用")
      .length;
    if (n !== 1) add(`${name} の採用は 1 行が必要です（${n} 行）`);
  }
  return rows;
}

const close = (a: number, b: number) => Math.abs(a - b) < 1e-9;

function checkLedger(
  rows: Row[],
  ledgerText: string,
  ledgerPath: string,
  out: Violation[],
) {
  const entries: Json[] = [];
  ledgerText.split(/\r?\n/).forEach((line, i) => {
    if (!line.trim()) return;
    try {
      const v = JSON.parse(line);
      if (v === null || typeof v !== "object" || Array.isArray(v)) {
        throw new Error("オブジェクトではありません");
      }
      entries.push(v as Json);
    } catch (error) {
      out.push({
        path: ledgerPath,
        rule: "progress-ledger",
        message: `${i + 1} 行目を読めません: ${
          error instanceof Error ? error.message : String(error)
        }`,
      });
    }
  });
  for (const row of rows) {
    const add = (message: string) =>
      out.push({
        path: `call ${row.call}`,
        rule: "progress-ledger",
        message,
      });
    const mine = entries.filter((e) =>
      String(e.call) === row.call && e.service === "openai-image"
    );
    const reserved = mine.filter((e) => e.state === "reserved");
    const settled = mine.filter((e) => e.state === "settled" && e.rc === 0);
    if (!reserved.length) add("台帳に reserved がありません");
    else if (
      !reserved.some((e) =>
        typeof e.usd === "number" && close(e.usd, row.reserved)
      )
    ) {
      add(`reserved の金額が表（${row.reserved}）と一致しません`);
    }
    if (!settled.length) add("台帳に settled（rc=0）がありません");
    else if (
      !settled.some((e) =>
        typeof e.usd === "number" && close(e.usd, row.settled)
      )
    ) {
      add(`settled の金額が表（${row.settled}）と一致しません`);
    }
  }
}

function checkCost(rows: Row[], sidecars: Map<string, Json>, out: Violation[]) {
  for (const row of rows.filter((r) => r.verdict === "採用")) {
    const s = sidecars.get(row.target);
    if (!s) continue; // file-set / sidecar-keys が報告
    if (typeof s.cost_usd !== "number" || !close(s.cost_usd, row.settled)) {
      out.push({
        path: `source/hammy/${row.target}.json`,
        rule: "progress-cost",
        message: `cost_usd ${
          JSON.stringify(s.cost_usd)
        } が表の settled usd ${row.settled}（call ${row.call}）と一致しません`,
      });
    }
  }
}

export async function checkHammy(
  options: Options,
): Promise<{ violations: Violation[]; info: string[] }> {
  const { assets } = options;
  const violations: Violation[] = [];
  const info: string[] = [];
  const stat = await Deno.stat(assets).catch(() => undefined);
  if (!stat?.isDirectory) {
    throw new Error(`assets のディレクトリがありません: ${assets}`);
  }
  await fileSet(assets, violations);
  const template = options.template ?? join(repoAssets, "prompts", "hammy.txt");
  const templateLines = await readTemplateLines(template);
  const sidecars = await readSidecars(assets, violations);
  for (const [name, s] of sidecars) {
    checkSidecar(name, s, templateLines, violations);
  }
  await reactions(assets, violations, info);
  if (options.progress !== undefined && options.ledger !== undefined) {
    const rows = parseProgress(
      await Deno.readTextFile(options.progress),
      "progress",
      violations,
    );
    checkLedger(
      rows,
      await Deno.readTextFile(options.ledger),
      "ledger",
      violations,
    );
    checkCost(rows, sidecars, violations);
  }
  return { violations, info };
}

const USAGE =
  "Usage: hammy_check.ts [--assets <dir>] [--progress <file>] [--ledger <file>]";

if (import.meta.main) {
  try {
    const args = Deno.args;
    const opts: Options = { assets: repoAssets };
    for (let i = 0; i < args.length; i += 2) {
      const value = args[i + 1];
      if (!value || value.startsWith("--")) {
        console.error(USAGE);
        Deno.exit(2);
      }
      if (args[i] === "--assets") opts.assets = value;
      else if (args[i] === "--progress") opts.progress = value;
      else if (args[i] === "--ledger") opts.ledger = value;
      else {
        console.error(USAGE);
        Deno.exit(2);
      }
    }
    if ((opts.progress === undefined) !== (opts.ledger === undefined)) {
      console.error("--progress と --ledger は両方渡してください");
      Deno.exit(2);
    }
    const result = await checkHammy(opts);
    for (const line of result.info) console.log(line);
    for (const v of result.violations) console.log(ngLine(v));
    if (!result.violations.length) console.log(`PASS ${NAMES.length}`);
    Deno.exit(result.violations.length ? 1 : 0);
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    Deno.exit(2);
  }
}
