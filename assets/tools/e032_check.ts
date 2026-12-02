// E-032 受入条件 1〜3 の検査。
// 制約: sidecar の prompt は「検査時点の assets/prompts/<kind>.txt の全行」（{{subject}} を含む行を除く）と
// 突き合わせる。雛形を変えたら、既存の sidecar の prompt も同じ行を含むものでなければ NG になる。
import { fileURLToPath } from "node:url";
import { join } from "node:path";
import { ngLine, Violation } from "./lib/report.ts";

type KindName = "creature" | "background" | "planet";

export const NAMES: Record<KindName, string[]> = {
  creature: [
    "aquaris-fish",
    "aquaris-jellyfish",
    "aquaris-shrimp",
    "aquaris-garden-eel",
    "aquaris-ray",
    "sangorum-clownfish",
    "sangorum-butterflyfish",
    "sangorum-crab",
    "sangorum-nudibranch",
    "sangorum-seahorse",
    "sangorum-seadragon",
    "bubbleleaf-pufferfish",
    "bubbleleaf-flyingfish",
    "bubbleleaf-clione",
    "bubbleleaf-shell",
    "bubbleleaf-comb-jelly",
    "bubbleleaf-man-o-war",
    "bubbleleaf-siphonophore",
  ],
  background: ["aquaris", "sangorum", "bubbleleaf", "lounge", "space"],
  planet: ["aquaris", "sangorum", "bubbleleaf"],
};
const KIND_LIST = Object.keys(NAMES) as KindName[];
const TARGETS = KIND_LIST.flatMap((k) => NAMES[k].map((n) => `${k}/${n}`));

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
const SPEC: Record<KindName, { size: string; background: string }> = {
  creature: { size: "1024x1024", background: "transparent" },
  planet: { size: "1024x1024", background: "transparent" },
  background: { size: "1184x2560", background: "opaque" },
};
const MAX_ROWS = 100;
const HEADER = [
  "#",
  "call",
  "時刻",
  "対象",
  "採否",
  "reserved usd",
  "settled usd",
];
// E-030 acceptance の MUST と、雛形に必ずある文
const MUST: Record<"creature" | "background", string[]> = {
  creature: [
    "実在の生物",
    "自然な骨格・目・口・比率",
    "キャラクター化しない",
    "既存作品に似せない",
    "グロテスク",
    "リアルすぎる質感",
    "避ける",
    "発光は被写体の内側だけ",
    "画像の中に文字・ロゴを入れない",
  ],
  background: [
    "深いネイビー〜群青",
    "真っ黒にはしない",
    "シアン",
    "ゴールド",
    "紫",
    "柔らかい発光",
    "画像の中に文字・ロゴを入れない",
  ],
};
const FRONT = [
  "aquaris-jellyfish",
  "bubbleleaf-clione",
  "bubbleleaf-comb-jelly",
  "bubbleleaf-siphonophore",
];

const repoAssets = fileURLToPath(new URL("../", import.meta.url));

export type Options = {
  assets: string;
  progress?: string;
  ledger?: string;
  /** 雛形 <kind>.txt のあるディレクトリ。既定は repo の assets/prompts */
  prompts?: string;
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

async function fileSet(assets: string, out: Violation[], info: string[]) {
  let present = 0;
  for (const root of ["source", "export"]) {
    // 未知の kind ディレクトリ（hammy は対象外）
    for (const [name, entry] of await listDir(join(assets, root))) {
      if (name === "hammy" || name.startsWith("trial-")) continue;
      if (!(KIND_LIST as string[]).includes(name) || !entry.isDirectory) {
        out.push({
          path: `${root}/${name}`,
          rule: "file-set",
          message: "余計なファイルです",
        });
      }
    }
  }
  for (const kind of KIND_LIST) {
    const groups: [string, string[]][] = [
      [
        `source/${kind}`,
        NAMES[kind].flatMap((n) => [`${n}.png`, `${n}.json`]),
      ],
      [`export/${kind}`, NAMES[kind].map((n) => `${n}.png`)],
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
        } else present++;
      }
      for (const file of [...found.keys()].sort()) {
        if (file.startsWith("trial-") || expected.includes(file)) continue;
        out.push({
          path: `${dir}/${file}`,
          rule: "file-set",
          message: "余計なファイルです",
        });
      }
    }
  }
  const want = KIND_LIST.reduce((n, k) => n + NAMES[k].length * 3, 0);
  info.push(`file-set files=${present}/${want}`);
}

async function readTemplateLines(
  path: string,
): Promise<string[] | undefined> {
  let text: string;
  try {
    text = await Deno.readTextFile(path);
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return undefined;
    throw error;
  }
  const lines = text.split(/\r?\n/);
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
  for (const target of TARGETS) {
    const path = `source/${target}.json`;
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
      sidecars.set(target, value as Json);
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

const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/;

function relativeRepoPath(p: string): boolean {
  return p !== "" && !p.startsWith("/") && !p.includes("\\") &&
    !/^[a-z][a-z0-9+.-]*:/i.test(p) && !p.split("/").includes("..");
}

function checkSidecar(
  kind: KindName,
  name: string,
  s: Json,
  templateLines: string[] | undefined,
  out: Violation[],
) {
  const path = `source/${kind}/${name}.json`;
  const add = (rule: string, message: string) =>
    out.push({ path, rule, message });
  const missing = KEYS.filter((k) => !Object.hasOwn(s, k));
  if (missing.length) {
    add("sidecar-keys", `キーがありません: ${missing.join(", ")}`);
  }
  const extra = Object.keys(s).filter((k) => !KEYS.includes(k));
  if (extra.length) {
    add("sidecar-keys", `余計なキーがあります: ${extra.join(", ")}`);
  }
  const expect = (key: string, ok: boolean, want: string) => {
    if (Object.hasOwn(s, key) && !ok) {
      add(
        "sidecar-value",
        `${key} は ${want} が必要です: ${JSON.stringify(s[key])}`,
      );
    }
  };
  expect("kind", s.kind === kind, kind);
  expect("name", s.name === name, name);
  expect("size", s.size === SPEC[kind].size, SPEC[kind].size);
  expect(
    "background",
    s.background === SPEC[kind].background,
    SPEC[kind].background,
  );
  for (const key of ["model", "quality"]) {
    expect(key, typeof s[key] === "string" && s[key] !== "", "空でない文字列");
  }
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
  expect(
    "created_at",
    typeof s.created_at === "string" && ISO.test(s.created_at) &&
      !Number.isNaN(Date.parse(s.created_at)),
    "ISO 8601 の日時",
  );
  expect(
    "references",
    Array.isArray(s.references) &&
      s.references.every((r) => typeof r === "string" && relativeRepoPath(r)),
    "repo 相対パスの配列",
  );

  if (Object.hasOwn(s, "template_id")) {
    const id = s.template_id;
    let ok = typeof id === "string";
    if (ok) {
      const m = /^(creature|background)-v(\d+)$/.exec(id as string);
      if (kind === "planet") ok = id === "planet-v1";
      else ok = !!m && m[1] === kind && Number(m[2]) >= 2;
    }
    if (!ok) {
      add(
        "sidecar-template",
        `template_id は ${
          kind === "planet" ? "planet-v1" : `${kind}-v<n>（n ≥ 2）`
        } が必要です: ${JSON.stringify(id)}`,
      );
    }
  }

  if (Object.hasOwn(s, "prompt")) {
    const prompt = typeof s.prompt === "string" ? s.prompt : "";
    if (typeof s.prompt !== "string" || prompt === "") {
      add("sidecar-value", "prompt は空でない文字列が必要です");
    }
    if (templateLines === undefined) {
      add("sidecar-prompt", `雛形 ${kind}.txt がありません`);
    } else {
      const lines = kind === "planet"
        ? templateLines
        : [...new Set([...templateLines, ...MUST[kind]])];
      const lost = lines.filter((l) => !prompt.includes(l));
      if (lost.length) {
        add(
          "sidecar-prompt",
          `雛形の必須項目がありません: ${
            lost.map((l) => `「${l}」`).join(" ")
          }`,
        );
      }
    }
    if (kind === "creature") {
      const words = (list: string[]): [string, RegExp][] =>
        list.map((w) => [w, new RegExp(w)]);
      const need: [string, RegExp][] = FRONT.includes(name)
        ? words(["正面", "上が頭"])
        : name === "aquaris-garden-eel"
        ? words(["砂から体を出"])
        : [["頭を右", /頭(（[^）]*）)?を右|（頭）を右/]];
      const lost = need.filter(([, re]) => !re.test(prompt)).map(([w]) => w);
      if (lost.length) {
        add(
          "sidecar-prompt",
          `向きの語がありません: ${lost.map((l) => `「${l}」`).join(" ")}`,
        );
      }
    }
  }
}

function checkTemplates(
  sidecars: Map<string, Json>,
  out: Violation[],
  info: string[],
) {
  for (const kind of KIND_LIST) {
    const ids = new Map<string, number>();
    for (const name of NAMES[kind]) {
      const id = sidecars.get(`${kind}/${name}`)?.template_id;
      if (typeof id === "string") ids.set(id, (ids.get(id) ?? 0) + 1);
    }
    info.push(
      `template ${kind} ${
        [...ids].map(([id, n]) => `${id}×${n}`).join(" ") || "なし"
      }`,
    );
    if (ids.size > 1) {
      out.push({
        path: `source/${kind}`,
        rule: "sidecar-template",
        message: `template_id が混在しています: ${[...ids.keys()].join(", ")}`,
      });
    }
  }
}

type Row = {
  call: string;
  time: string;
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
    const [, call, time, target, verdict, reservedText, settledText] = c;
    const reserved = reservedText === "" ? NaN : Number(reservedText);
    const settled = settledText === "" ? NaN : Number(settledText);
    let ok = true;
    if (!call.replace(/`/g, "")) ok = false;
    if (!TARGETS.includes(target)) ok = false;
    if (!["採用", "不採用", "未判定"].includes(verdict)) ok = false;
    if (!Number.isFinite(reserved) || !Number.isFinite(settled)) ok = false;
    if (!ok) {
      add(`${i + 1} 行目の値が不正です: ${c.join(" | ")}`);
      return;
    }
    rows.push({
      call: call.replace(/`/g, ""),
      time,
      target,
      verdict,
      reserved,
      settled,
    });
  });
  const seen = new Set<string>();
  const dup = new Set<string>();
  for (const r of rows) (seen.has(r.call) ? dup : seen).add(r.call);
  for (const call of dup) add(`call ${call} が複数行にあります`);
  for (const target of TARGETS) {
    const n = rows.filter((r) => r.target === target && r.verdict === "採用")
      .length;
    if (n !== 1) add(`${target} の採用は 1 行が必要です（${n} 行）`);
  }
  return rows;
}

const close = (a: number, b: number) => Math.abs(a - b) < 1e-9;

function sameTime(a: unknown, b: string): boolean {
  if (typeof a !== "string") return false;
  if (a === b) return true;
  const x = Date.parse(a);
  const y = Date.parse(b);
  return !Number.isNaN(x) && x === y;
}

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
    if (mine.length && !mine.some((e) => sameTime(e.at, row.time))) {
      add(`時刻が表（${row.time}）と台帳で一致しません`);
    }
  }
}

function checkCost(rows: Row[], sidecars: Map<string, Json>, out: Violation[]) {
  for (const row of rows.filter((r) => r.verdict === "採用")) {
    const s = sidecars.get(row.target);
    if (!s) continue; // file-set / sidecar-keys が報告
    if (typeof s.cost_usd !== "number" || !close(s.cost_usd, row.settled)) {
      out.push({
        path: `source/${row.target}.json`,
        rule: "progress-cost",
        message: `cost_usd ${
          JSON.stringify(s.cost_usd)
        } が表の settled usd ${row.settled}（call ${row.call}）と一致しません`,
      });
    }
  }
}

export async function checkE032(
  options: Options,
): Promise<{ violations: Violation[]; info: string[] }> {
  const { assets } = options;
  const violations: Violation[] = [];
  const info: string[] = [];
  const stat = await Deno.stat(assets).catch(() => undefined);
  if (!stat?.isDirectory) {
    throw new Error(`assets のディレクトリがありません: ${assets}`);
  }
  await fileSet(assets, violations, info);
  const prompts = options.prompts ?? join(repoAssets, "prompts");
  const templates = new Map<KindName, string[] | undefined>();
  for (const kind of KIND_LIST) {
    templates.set(kind, await readTemplateLines(join(prompts, `${kind}.txt`)));
  }
  const sidecars = await readSidecars(assets, violations);
  for (const [target, s] of sidecars) {
    const [kind, name] = target.split("/") as [KindName, string];
    checkSidecar(kind, name, s, templates.get(kind), violations);
  }
  info.push(`sidecar count=${sidecars.size}/${TARGETS.length}`);
  checkTemplates(sidecars, violations, info);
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
    const adopted = rows.filter((r) => r.verdict === "採用").length;
    const total = rows.reduce((n, r) => n + r.settled, 0);
    info.push(
      `progress rows=${rows.length} (limit ${MAX_ROWS}) adopted=${adopted}/${TARGETS.length} settled-usd=${
        Math.round(total * 1e6) / 1e6
      }`,
    );
  } else {
    info.push("progress 未検査（--progress と --ledger なし）");
  }
  return { violations, info };
}

const USAGE =
  "Usage: e032_check.ts [--assets <dir>] [--progress <file>] [--ledger <file>] [--prompts <dir>]";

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
      else if (args[i] === "--prompts") opts.prompts = value;
      else {
        console.error(USAGE);
        Deno.exit(2);
      }
    }
    if ((opts.progress === undefined) !== (opts.ledger === undefined)) {
      console.error("--progress と --ledger は両方渡してください");
      Deno.exit(2);
    }
    const result = await checkE032(opts);
    for (const line of result.info) console.log(line);
    for (const v of result.violations) console.log(ngLine(v));
    if (!result.violations.length) console.log(`PASS ${TARGETS.length}`);
    Deno.exit(result.violations.length ? 1 : 0);
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    Deno.exit(2);
  }
}
