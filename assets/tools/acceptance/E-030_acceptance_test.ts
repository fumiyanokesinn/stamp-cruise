// E-030 受入テスト（QA PM が実装と独立に書いたもの）。
// 実装の *_test.ts と lib/png.ts は使わない。CLI を外から呼び、PNG の fixture は自前で作る。
// ネットワークと API キーを使わない。生成部は scripts/ai/ の外のスタブ、台帳は一時 HOME の中。
// 実行: deno test --no-config --no-lock --no-remote --allow-all assets/tools/acceptance/
import { deepStrictEqual as equal, ok } from "node:assert";
import { deflateSync } from "node:zlib";
import { createHash } from "node:crypto";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const TOOLS = fileURLToPath(new URL("..", import.meta.url));
const REPO = dirname(dirname(TOOLS));
// 差分は HEAD と origin/main の分岐点で取る（固定 SHA に依存しない。出荷後は空の差分になり、それも合格）
async function mergeBase(): Promise<string> {
  const r = await sh("git", ["merge-base", "origin/main", "HEAD"]);
  equal(r.code, 0, `merge-base が取れない: ${r.stderr}`);
  return r.stdout.trim();
}
const LOOP = join(Deno.env.get("HOME") ?? "", "Workspace/stamp-cruise-loop");
const DENO_DIR = Deno.env.get("DENO_DIR") ??
  join(Deno.env.get("HOME") ?? "", "Library/Caches/deno");
const dec = new TextDecoder();

// D-100 の値（実装の kinds.ts とは独立に書く）
const SPEC = {
  hammy: { w: 1024, h: 1536, bg: "transparent" },
  creature: { w: 1024, h: 1024, bg: "transparent" },
  background: { w: 1184, h: 2560, bg: "opaque" },
} as const;
type Kind = keyof typeof SPEC;

// ---------- PNG（自前の encoder） ----------
const CRC = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
function crc32(b: Uint8Array): number {
  let c = 0xffffffff;
  for (const x of b) c = CRC[(c ^ x) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type: string, data: Uint8Array): Uint8Array {
  const out = new Uint8Array(12 + data.length);
  const v = new DataView(out.buffer);
  v.setUint32(0, data.length);
  out.set(new TextEncoder().encode(type), 4);
  out.set(data, 8);
  v.setUint32(8 + data.length, crc32(out.subarray(4, 8 + data.length)));
  return out;
}
function encode(w: number, h: number, rgba: Uint8Array): Uint8Array {
  const raw = new Uint8Array((w * 4 + 1) * h);
  for (let y = 0; y < h; y++) {
    raw.set(rgba.subarray(y * w * 4, (y + 1) * w * 4), y * (w * 4 + 1) + 1);
  }
  const ihdr = new Uint8Array(13);
  const v = new DataView(ihdr.buffer);
  v.setUint32(0, w);
  v.setUint32(4, h);
  ihdr.set([8, 6, 0, 0, 0], 8);
  const parts = [
    new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr),
    chunk("IDAT", new Uint8Array(deflateSync(raw))),
    chunk("IEND", new Uint8Array()),
  ];
  const out = new Uint8Array(parts.reduce((s, p) => s + p.length, 0));
  let at = 0;
  for (const p of parts) (out.set(p, at), at += p.length);
  return out;
}
type Img = { w: number; h: number; px: Uint8Array };
function canvas(w: number, h: number, fill: number[]): Img {
  const px = new Uint8Array(w * h * 4);
  for (let i = 0; i < w * h; i++) px.set(fill, i * 4);
  return { w, h, px };
}
function rect(img: Img, x0: number, y0: number, x1: number, y1: number, c: number[]) {
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) img.px.set(c, (y * img.w + x) * 4);
  }
  return img;
}
const setPx = (img: Img, x: number, y: number, c: number[]) =>
  (img.px.set(c, (y * img.w + x) * 4), img);
const png = (img: Img) => encode(img.w, img.h, img.px);
const CLEAR = [0, 0, 0, 0], BODY = [240, 240, 250, 255], NAVY = [20, 30, 90, 255];

/** 規則を満たす画像（透過 kind は中央 1/4 が不透明、四隅 alpha 0） */
function validImg(kind: Kind, scale = 1): Img {
  const { w, h } = SPEC[kind];
  const W = w * scale, H = h * scale;
  if (kind === "background") return canvas(W, H, NAVY);
  return rect(canvas(W, H, CLEAR), W / 4, H / 4, (W * 3) / 4, (H * 3) / 4, BODY);
}

// ---------- 実行の補助 ----------
type Out = { code: number; stdout: string; stderr: string };
async function deno(
  tool: string,
  allow: string[],
  args: string[],
  env: Record<string, string> = {},
  cwd = REPO,
): Promise<Out> {
  const o = await new Deno.Command(Deno.execPath(), {
    args: ["run", "--no-config", "--no-lock", "--no-remote", "--no-prompt", ...allow, join(TOOLS, tool), ...args],
    cwd,
    env: { DENO_DIR, ...env },
    stdout: "piped",
    stderr: "piped",
  }).output();
  return { code: o.code, stdout: dec.decode(o.stdout), stderr: dec.decode(o.stderr) };
}
async function sh(cmd: string, args: string[], cwd = REPO): Promise<Out> {
  const o = await new Deno.Command(cmd, { args, cwd, stdout: "piped", stderr: "piped" }).output();
  return { code: o.code, stdout: dec.decode(o.stdout), stderr: dec.decode(o.stderr) };
}
async function exists(p: string) {
  try {
    await Deno.lstat(p);
    return true;
  } catch {
    return false;
  }
}
async function listAll(dir: string): Promise<string[]> {
  const out: string[] = [];
  if (!(await exists(dir))) return out;
  async function walk(d: string) {
    for await (const e of Deno.readDir(d)) {
      const p = join(d, e.name);
      out.push(relative(dir, p));
      if (e.isDirectory) await walk(p);
    }
  }
  await walk(dir);
  return out.sort();
}
async function snapshot(dir: string): Promise<Record<string, string>> {
  const snap: Record<string, string> = {};
  for (const rel of await listAll(dir)) {
    const st = await Deno.lstat(join(dir, rel));
    snap[rel] = st.isFile
      ? createHash("sha256").update(await Deno.readFile(join(dir, rel))).digest("hex")
      : "dir";
  }
  return snap;
}
async function tmp(): Promise<string> {
  return await Deno.realPath(await Deno.makeTempDir({ prefix: "e030qa-" }));
}
async function put(path: string, data: Uint8Array | string) {
  await Deno.mkdir(dirname(path), { recursive: true });
  if (typeof data === "string") await Deno.writeTextFile(path, data);
  else await Deno.writeFile(path, data);
}

// ---------- 生成のサンドボックス（一時 root・一時 HOME・スタブ） ----------
const STUB = `#!/bin/bash
set -u
d="$STUB_DIR"; c="$d/calls/$$"; mkdir -p "$c"
printf '%s\\n' "$@" > "$c/args"
pf=""; out=""
while [ $# -gt 0 ]; do
  case "$1" in --prompt-file) pf="$2"; shift 2;; --out) out="$2"; shift 2;; *) shift;; esac
done
[ -n "$pf" ] && cp "$pf" "$c/prompt.txt"
mode="\${STUB_MODE:-png}"
case "$mode" in
  png) cp "$d/fixture.png" "$out"; echo "model=stub"; echo "COST_USD=0.123456"; exit 0;;
  nocost) cp "$d/fixture.png" "$out"; echo "model=stub"; exit 0;;
  fail-with-png) cp "$d/fixture.png" "$out"; echo "boom" >&2; exit 13;;
  no-png) echo "COST_USD=0.010000"; exit 0;;
  garbage) echo "not a png" > "$out"; echo "COST_USD=0.010000"; exit 0;;
  barrier)
    mkdir -p "$d/ready"; touch "$d/ready/$$"
    while [ "$(ls "$d/ready" | wc -l | tr -d ' ')" -lt "$STUB_N" ]; do sleep 0.02; done
    s=$(date +%s); while [ "$(date +%s)" = "$s" ]; do sleep 0.005; done
    cp "$d/fixture.png" "$out"; echo "COST_USD=0.123456"; exit 0;;
esac
exit 99
`;

type Box = { base: string; root: string; home: string; stubDir: string; stub: string };
async function box(fixture: Img): Promise<Box> {
  const base = await tmp();
  const b = {
    base,
    root: join(base, "root"),
    home: join(base, "home"),
    stubDir: join(base, "stub"),
    stub: join(base, "stub", "image-stub"),
  };
  await put(
    join(b.home, "Workspace/stamp-cruise-harness/config/ai-budget.json"),
    '{"monthly_usd":1000,"per_call_usd":1000}',
  );
  for (const k of Object.keys(SPEC)) {
    await put(
      join(b.root, "assets/prompts", `${k}.txt`),
      await Deno.readTextFile(join(REPO, "assets/prompts", `${k}.txt`)),
    );
  }
  await Deno.mkdir(join(b.root, "docs/slides"), { recursive: true });
  await Deno.mkdir(join(b.root, "assets/source"), { recursive: true });
  await put(b.stub, STUB);
  await Deno.chmod(b.stub, 0o755);
  await put(join(b.stubDir, "fixture.png"), png(fixture));
  await Deno.mkdir(join(b.stubDir, "calls"), { recursive: true });
  return b;
}
function gen(b: Box, args: string[], env: Record<string, string> = {}) {
  return deno(
    "generate.ts",
    ["--allow-read", "--allow-write", "--allow-run"],
    [...args, "--generator", b.stub, "--root", b.root],
    { HOME: b.home, STUB_DIR: b.stubDir, PATH: Deno.env.get("PATH") ?? "", ...env },
  );
}
async function calls(b: Box) {
  const ids = (await listAll(join(b.stubDir, "calls"))).filter((p) => !p.includes("/"));
  const out = [];
  for (const id of ids) {
    const dir = join(b.stubDir, "calls", id);
    out.push({
      args: (await Deno.readTextFile(join(dir, "args"))).split("\n").slice(0, -1),
      prompt: await exists(join(dir, "prompt.txt")) ? await Deno.readTextFile(join(dir, "prompt.txt")) : "",
    });
  }
  return out;
}
function argOf(args: string[], flag: string): string[] {
  const v: string[] = [];
  args.forEach((a, i) => a === flag && v.push(args[i + 1]));
  return v;
}
async function ledger(b: Box) {
  const p = join(b.home, ".local/state/stamp-cruise/ai-ledger.jsonl");
  if (!(await exists(p))) return [];
  return (await Deno.readTextFile(p)).split("\n").filter(Boolean).map((l) => JSON.parse(l));
}
const rm = (p: string) => Deno.remove(p, { recursive: true });

// ======================= 条件 1 =======================
Deno.test({
  name: "C1 F-0100: decisions.md の D-400 に生成部のインターフェース（引数・PNG・COST_USD 最終行・終了コード）がある",
  ignore: !(await exists(join(LOOP, "state/decisions.md"))),
  fn: async () => {
    const text = await Deno.readTextFile(join(LOOP, "state/decisions.md"));
    const start = text.indexOf("- D-400 (asset PM");
    ok(start >= 0, "D-400 (asset PM) が無い");
    const end = text.indexOf("\n- D-", start + 1);
    const d400 = text.slice(start, end);
    for (const s of ["--kind", "--prompt-file", "--size", "--background", "--quality", "--ref", "--out", "scripts/ai/image-openai", "COST_USD=", "終了コード", "PNG"]) {
      ok(d400.includes(s), `D-400 に ${s} が無い`);
    }
  },
});

// ======================= 条件 2 =======================
for (const kind of Object.keys(SPEC) as Kind[]) {
  Deno.test(`C2 F-0101: kind=${kind} でスタブが D-100 の寸法・透過と全引数を受け取る`, async () => {
    const b = await box(validImg(kind));
    try {
      const r = await gen(b, ["--kind", kind, "--subject", "テスト", "--quality", "medium"]);
      equal(r.code, 0, r.stderr);
      const cs = await calls(b);
      equal(cs.length, 1);
      const a = cs[0].args;
      equal(argOf(a, "--kind"), [kind]);
      equal(argOf(a, "--size"), [`${SPEC[kind].w}x${SPEC[kind].h}`]);
      equal(argOf(a, "--background"), [SPEC[kind].bg]);
      equal(argOf(a, "--quality"), ["medium"]);
      equal(argOf(a, "--model"), ["gpt-image-2.5-sunburst"]);
      equal(argOf(a, "--ref"), []);
      equal(argOf(a, "--prompt-file").length, 1);
      equal(argOf(a, "--out").length, 1);
      ok(argOf(a, "--out")[0].endsWith(".png"));
      // 台帳は一時 HOME のもので、service はスタブ用
      const rows = await ledger(b);
      equal(rows.map((x) => [x.service, x.state]), [["openai-image-stub", "reserved"], ["openai-image-stub", "settled"]]);
    } finally {
      await rm(b.base);
    }
  });
}

Deno.test("C2 F-0101: dry-run は本番のコマンド行（scripts/ai/run --service openai-image … -- scripts/ai/image-openai …）を表示し何も作らない", async () => {
  const before = await snapshot(join(REPO, "assets"));
  for (const kind of Object.keys(SPEC) as Kind[]) {
    const r = await deno("generate.ts", ["--allow-read"], ["--kind", kind, "--subject", "x", "--dry-run"]);
    equal(r.code, 0, r.stderr);
    const line = r.stdout.trim();
    ok(
      line.startsWith("scripts/ai/run --service openai-image --estimate-usd 1.00 -- scripts/ai/image-openai "),
      line,
    );
    ok(line.includes(`--kind ${kind}`), line);
    ok(line.includes(`--size ${SPEC[kind].w}x${SPEC[kind].h}`), line);
    ok(line.includes(`--background ${SPEC[kind].bg}`), line);
    for (const f of ["--prompt-file", "--quality", "--model", "--out"]) ok(line.includes(f), line);
  }
  // 見積もりは 0 より大きい値だけ
  const zero = await deno("generate.ts", ["--allow-read"], ["--kind", "creature", "--subject", "x", "--estimate-usd", "0", "--dry-run"]);
  ok(zero.code !== 0);
  equal(await snapshot(join(REPO, "assets")), before);
});

Deno.test("C2 F-0101 (D-050): assets/ に OpenAI の URL・鍵名が無く、E-030 の差分は assets/ の中だけ", async () => {
  const url = "api.open" + "ai.com", key = "stamp-cruise-" + "openai";
  const g = await sh("git", ["grep", "-n", "-e", url, "-e", key, "HEAD", "--", "assets/"]);
  equal(g.stdout, "", "assets/ に禁止文字列がある");
  equal(g.code, 1);
  const d = await sh("git", ["diff", "--name-only", await mergeBase(), "HEAD"]);
  equal(d.code, 0);
  const files = d.stdout.split("\n").filter(Boolean);
  equal(files.filter((f) => !f.startsWith("assets/")), [], "assets/ の外の変更");
});

// ======================= 条件 3 =======================
Deno.test("C3 F-0102: 参照 0 枚・2 枚がスタブに順に渡り、sidecar の references に残る", async () => {
  const b = await box(validImg("hammy"));
  try {
    await put(join(b.root, "docs/slides/slide-01.jpg"), new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]));
    await put(join(b.root, "assets/source/hammy/nod.png"), png(validImg("hammy")));
    const r0 = await gen(b, ["--kind", "hammy", "--subject", "座る"]);
    equal(r0.code, 0, r0.stderr);
    const r2 = await gen(b, ["--kind", "hammy", "--subject", "座る", "--ref", "docs/slides/slide-01.jpg", "--ref", "assets/source/hammy/nod.png"]);
    equal(r2.code, 0, r2.stderr);
    const cs = await calls(b);
    const refsSeen = cs.map((c) => argOf(c.args, "--ref")).sort((x, y) => x.length - y.length);
    equal(refsSeen, [[], ["docs/slides/slide-01.jpg", "assets/source/hammy/nod.png"]]);
    const outs = [r0, r2].map((r) => r.stdout.trim().split("\n").at(-1)!);
    const j0 = JSON.parse(await Deno.readTextFile(join(b.root, outs[0].replace(/\.png$/, ".json"))));
    const j2 = JSON.parse(await Deno.readTextFile(join(b.root, outs[1].replace(/\.png$/, ".json"))));
    equal(j0.references, []);
    equal(j2.references, ["docs/slides/slide-01.jpg", "assets/source/hammy/nod.png"]);
  } finally {
    await rm(b.base);
  }
});

Deno.test("C3 F-0102: 範囲外の参照（外部の絶対パス・..・外を指すシンボリックリンク・許可外のディレクトリ）は生成部を呼ばずに止まる", async () => {
  const b = await box(validImg("hammy"));
  try {
    const outside = join(b.base, "outside.png");
    await put(outside, png(validImg("hammy")));
    await put(join(b.root, "docs/slides/ok.png"), png(validImg("hammy")));
    await Deno.mkdir(join(b.root, "assets/source/hammy"), { recursive: true });
    await Deno.symlink(outside, join(b.root, "assets/source/hammy/link.png"));
    const cases = [
      outside, // 絶対パスの外部ファイル
      "docs/slides/../slides/ok.png", // .. を含む（解決先は許可内でも拒否）
      "../outside.png", // .. でリポジトリ外
      "assets/source/hammy/link.png", // リポジトリ外を指すシンボリックリンク
      "assets/prompts/hammy.txt", // リポジトリ内でも許可外
    ];
    for (const ref of cases) {
      const r = await gen(b, ["--kind", "hammy", "--subject", "x", "--ref", ref]);
      ok(r.code !== 0, `拒否されない: ${ref}`);
    }
    equal((await calls(b)).length, 0, "生成部が呼ばれた");
    equal(await ledger(b), [], "台帳に予約が付いた");
    equal((await listAll(join(b.root, "assets/work"))).length, 0);
  } finally {
    await rm(b.base);
  }
});

// ======================= 条件 4 =======================
for (const mode of ["fail-with-png", "no-png", "garbage"]) {
  Deno.test(`C4 F-0103: 生成部が失敗（${mode}）したら 0 以外で止まり、work・source に途中のファイルを残さない`, async () => {
    const b = await box(validImg("creature"));
    try {
      const r = await gen(b, ["--kind", "creature", "--subject", "クラゲ"], { STUB_MODE: mode });
      ok(r.code !== 0, `終了コード 0: ${r.stdout}`);
      equal((await calls(b)).length, 1);
      equal(await listAll(join(b.root, "assets/work")), [], "assets/work に残骸（ドットファイル含む）");
      equal(await listAll(join(b.root, "assets/source")), []);
    } finally {
      await rm(b.base);
    }
  });
}

// ======================= 条件 5・6（検査） =======================
async function assetsDir(): Promise<string> {
  const a = join(await tmp(), "assets");
  await Deno.mkdir(a, { recursive: true });
  return a;
}
async function addAsset(
  a: string,
  kind: string,
  name: string,
  data: Uint8Array,
  { srcPng = true, srcJson = true } = {},
) {
  await put(join(a, "export", kind, name), data);
  const stem = name.replace(/\.png$/i, "");
  if (srcPng) await put(join(a, "source", kind, `${stem}.png`), data);
  if (srcJson) await put(join(a, "source", kind, `${stem}.json`), JSON.stringify({ kind, name: stem }) + "\n");
}
async function validTrio(a: string) {
  await addAsset(a, "hammy", "qa-hammy.png", png(validImg("hammy")));
  await addAsset(a, "creature", "qa-creature.png", png(validImg("creature")));
  await addAsset(a, "background", "qa-bg.png", png(validImg("background")));
}
const check = (a: string) => deno("check.ts", ["--allow-read"], ["--assets", a], { PATH: "/usr/bin:/bin" });
function ngFor(out: string, file: string, rule: string) {
  return out.split("\n").some((l) => l.startsWith("NG ") && l.includes(file) && l.includes(` ${rule}`));
}

type Case = { id: string; rule: string; file: string; build: (a: string) => Promise<void>; exclusive?: boolean };
const noise = (() => {
  const { w, h } = SPEC.background;
  const img = canvas(w, h, NAVY);
  const buf = new Uint8Array(65536);
  for (let i = 0; i < img.px.length; i += 4) {
    if ((i / 4) % 16384 === 0) crypto.getRandomValues(buf);
    const j = ((i / 4) % 16384) * 4;
    img.px[i] = buf[j], img.px[i + 1] = buf[j + 1], img.px[i + 2] = buf[j + 2], img.px[i + 3] = 255;
  }
  return png(img);
})();
const corner = (x: number, y: number) => png(setPx(validImg("creature"), x, y, [255, 255, 255, 255]));
const CASES: Case[] = [
  { id: "a", rule: "not-png", file: "creature/fake.png", build: (a) => addAsset(a, "creature", "fake.png", new TextEncoder().encode("this is not a png")) },
  { id: "b 左上", rule: "corner-opaque", file: "creature/c-tl.png", build: (a) => addAsset(a, "creature", "c-tl.png", corner(0, 0)) },
  { id: "b 右上", rule: "corner-opaque", file: "creature/c-tr.png", build: (a) => addAsset(a, "creature", "c-tr.png", corner(1023, 0)) },
  { id: "b 左下", rule: "corner-opaque", file: "creature/c-bl.png", build: (a) => addAsset(a, "creature", "c-bl.png", corner(0, 1023)) },
  { id: "b 右下", rule: "corner-opaque", file: "creature/c-br.png", build: (a) => addAsset(a, "creature", "c-br.png", corner(1023, 1023)) },
  { id: "b hammy", rule: "corner-opaque", file: "hammy/h-c.png", build: (a) => addAsset(a, "hammy", "h-c.png", png(setPx(validImg("hammy"), 1023, 1535, [1, 1, 1, 200]))) },
  { id: "c 空っぽ", rule: "coverage", file: "creature/empty.png", build: (a) => addAsset(a, "creature", "empty.png", png(rect(canvas(1024, 1024, CLEAR), 500, 500, 520, 520, BODY))) },
  {
    id: "c 抜けていない",
    rule: "coverage",
    file: "hammy/full.png",
    build: (a) => {
      const img = canvas(1024, 1536, BODY);
      for (const [x, y] of [[0, 0], [1023, 0], [0, 1535], [1023, 1535]]) setPx(img, x, y, CLEAR);
      return addAsset(a, "hammy", "full.png", png(img));
    },
  },
  { id: "d", rule: "bg-translucent", file: "background/semi.png", build: (a) => addAsset(a, "background", "semi.png", png(setPx(validImg("background"), 600, 1200, [20, 30, 90, 254]))) },
  { id: "e", rule: "size-mismatch", file: "creature/small.png", build: (a) => addAsset(a, "creature", "small.png", png(rect(canvas(1024, 1008, CLEAR), 256, 256, 768, 752, BODY))) },
  { id: "f", rule: "too-large-bytes", file: "background/heavy.png", build: (a) => addAsset(a, "background", "heavy.png", noise) },
  { id: "g", rule: "too-large-edge", file: "background/tall.png", build: (a) => addAsset(a, "background", "tall.png", png(canvas(1184, 4000, NAVY))), exclusive: false },
  { id: "h 大文字", rule: "bad-name", file: "creature/Bad.png", build: (a) => addAsset(a, "creature", "Bad.png", png(validImg("creature"))) },
  { id: "h 空白", rule: "bad-name", file: "creature/a b.png", build: (a) => addAsset(a, "creature", "a b.png", png(validImg("creature"))) },
  { id: "h 日本語", rule: "bad-name", file: "creature/くらげ.png", build: (a) => addAsset(a, "creature", "くらげ.png", png(validImg("creature"))) },
  { id: "h kind 外", rule: "bad-name", file: "monster/x.png", build: (a) => addAsset(a, "monster", "x.png", png(validImg("creature"))) },
  { id: "i", rule: "extra-file", file: "creature/notes.txt", build: (a) => put(join(a, "export/creature/notes.txt"), "memo"), exclusive: false }, // D-401: <kind>/<名前>.png でないので bad-name も出る
  { id: "j 画像なし", rule: "missing-source", file: "creature/nosrc.png", build: (a) => addAsset(a, "creature", "nosrc.png", png(validImg("creature")), { srcPng: false }) },
  { id: "j sidecar なし", rule: "missing-source", file: "creature/nojson.png", build: (a) => addAsset(a, "creature", "nojson.png", png(validImg("creature")), { srcJson: false }) },
];

Deno.test("C6 F-0105: 規則を満たす hammy・creature・background で終了コード 0（read 許可だけ・env なし）", async () => {
  const a = await assetsDir();
  try {
    await validTrio(a);
    const r = await check(a);
    equal(r.code, 0, r.stdout + r.stderr);
    ok(!r.stdout.includes("NG "), r.stdout);
  } finally {
    await rm(dirname(a));
  }
});

Deno.test("C6 F-0105: export が空・無いときは終了コード 0 で「対象なし」", async () => {
  const a = await assetsDir();
  try {
    const r1 = await check(a); // export/ が無い
    equal(r1.code, 0, r1.stdout + r1.stderr);
    ok(r1.stdout.includes("対象なし"), r1.stdout);
    await Deno.mkdir(join(a, "export"));
    const r2 = await check(a); // export/ が空
    equal(r2.code, 0, r2.stdout + r2.stderr);
    ok(r2.stdout.includes("対象なし"), r2.stdout);
  } finally {
    await rm(dirname(a));
  }
});

for (const c of CASES) {
  Deno.test(`C5 F-0104 (${c.id}): ${c.file} が ${c.rule} で FAIL`, async () => {
    const a = await assetsDir();
    try {
      await validTrio(a);
      await c.build(a);
      const r = await check(a);
      ok(r.code !== 0, `終了コード 0:\n${r.stdout}`);
      ok(ngFor(r.stdout, c.file, c.rule), `NG ${c.file} ${c.rule} が無い:\n${r.stdout}`);
      // 正常な 3 枚には違反が出ない（違反の原因が 1 か所であることの確認）
      for (const good of ["qa-hammy.png", "qa-creature.png", "qa-bg.png"]) {
        ok(!r.stdout.includes(good), `正常な ${good} に NG:\n${r.stdout}`);
      }
      if (c.exclusive !== false) {
        const lines = r.stdout.split("\n").filter((l) => l.startsWith("NG "));
        ok(lines.every((l) => l.includes(` ${c.rule}`)), `別の rule も出た:\n${r.stdout}`);
      }
    } finally {
      await rm(dirname(a));
    }
  });
}

// ======================= 条件 7 =======================
Deno.test("C7 F-0106: assets/work は git 管理外", async () => {
  const r = await sh("git", ["check-ignore", "assets/work/x.png"]);
  equal(r.code, 0);
  equal(r.stdout.trim(), "assets/work/x.png");
});

Deno.test("C7 F-0106: 同じ秒の生成で上書きせず、sidecar に全項目が値つきで入り、採用で source へ移る", async () => {
  const b = await box(validImg("creature"));
  const N = 4;
  try {
    const subject = "ミズクラゲ $& {{x}}";
    const rs = await Promise.all(
      Array.from({ length: N }, () => gen(b, ["--kind", "creature", "--subject", subject], { STUB_MODE: "barrier", STUB_N: String(N) })),
    );
    for (const r of rs) equal(r.code, 0, r.stderr);
    const outs = rs.map((r) => r.stdout.trim().split("\n").at(-1)!);
    equal(new Set(outs).size, N, "出力パスが重なった");
    const work = await listAll(join(b.root, "assets/work"));
    equal(work.filter((f) => f.endsWith(".png")).length, N);
    equal(work.filter((f) => f.endsWith(".json")).length, N);
    equal(work.filter((f) => f.startsWith(".")), []);
    const seconds = outs.map((o) => o.match(/creature-(\d{8}-\d{6})-\d{6}\.png$/)?.[1]);
    ok(seconds.every(Boolean), `命名が違う: ${outs}`);
    ok(new Set(seconds).size < N, `同じ秒の生成が起きなかった（テスト条件不成立）: ${seconds}`);

    const template = await Deno.readTextFile(join(REPO, "assets/prompts/creature.txt"));
    const templateId = template.split("\n")[0].replace(/^id: /, "");
    const cs = await calls(b);
    for (const out of outs) {
      const j = JSON.parse(await Deno.readTextFile(join(b.root, out.replace(/\.png$/, ".json"))));
      equal(Object.keys(j).sort(), ["background", "cost_source", "cost_usd", "created_at", "kind", "model", "name", "prompt", "quality", "references", "size", "template_id"]);
      equal(j.kind, "creature");
      equal(j.name, null);
      ok(j.prompt.includes(subject) && !j.prompt.includes("{{subject}}"), j.prompt);
      ok(cs.some((c) => c.prompt === j.prompt), "sidecar の prompt が生成部に渡した全文と一致しない");
      equal(j.template_id, templateId);
      equal(j.model, "gpt-image-2.5-sunburst");
      equal(j.size, "1024x1024");
      equal(j.quality, "high");
      equal(j.background, "transparent");
      equal(j.references, []);
      ok(!Number.isNaN(Date.parse(j.created_at)) && /^\d{4}-\d{2}-\d{2}T/.test(j.created_at), j.created_at);
      equal(j.cost_usd, 0.123456);
    }

    // 採用
    const first = outs[0];
    const ad = await deno("adopt.ts", ["--allow-read", "--allow-write"], ["--work", first, "--name", "qa-jelly", "--root", b.root]);
    equal(ad.code, 0, ad.stderr);
    const src = join(b.root, "assets/source/creature");
    equal(await listAll(src), ["qa-jelly.json", "qa-jelly.png"]);
    const sj = JSON.parse(await Deno.readTextFile(join(src, "qa-jelly.json")));
    equal(sj.name, "qa-jelly");
    equal(sj.kind, "creature");
    ok(!(await exists(join(b.root, first))), "work に残った");
    // 同名の採用は上書きしない
    const pngBefore = await Deno.readFile(join(src, "qa-jelly.png"));
    const ad2 = await deno("adopt.ts", ["--allow-read", "--allow-write"], ["--work", outs[1], "--name", "qa-jelly", "--root", b.root]);
    ok(ad2.code !== 0);
    equal(await Deno.readFile(join(src, "qa-jelly.png")), pngBefore);
    ok(await exists(join(b.root, outs[1])), "失敗した採用で work の画像が消えた");
  } finally {
    await rm(b.base);
  }
});

Deno.test("C7 F-0106: COST_USD が無い成功は見積もり額を cost_source estimate で記録", async () => {
  const b = await box(validImg("background"));
  try {
    const r = await gen(b, ["--kind", "background", "--subject", "宇宙", "--estimate-usd", "0.75"], { STUB_MODE: "nocost" });
    equal(r.code, 0, r.stderr);
    const out = r.stdout.trim().split("\n").at(-1)!;
    const j = JSON.parse(await Deno.readTextFile(join(b.root, out.replace(/\.png$/, ".json"))));
    equal([j.cost_usd, j.cost_source], [0.75, "estimate"]);
    equal([j.size, j.background], ["1184x2560", "opaque"]);
  } finally {
    await rm(b.base);
  }
});

// ======================= 条件 8 =======================
async function sipsSize(p: string): Promise<[number, number]> {
  const r = await sh("/usr/bin/sips", ["-g", "pixelWidth", "-g", "pixelHeight", p]);
  const w = Number(r.stdout.match(/pixelWidth: (\d+)/)?.[1]);
  const h = Number(r.stdout.match(/pixelHeight: (\d+)/)?.[1]);
  return [w, h];
}
const exportCmd = (a: string) =>
  deno("export.ts", ["--allow-read", "--allow-write", "--allow-run=/usr/bin/sips"], ["--assets", a], { PATH: "/usr/bin:/bin" });
async function srcOnly(a: string, kind: string, name: string, img: Img) {
  await put(join(a, "source", kind, `${name}.png`), png(img));
  await put(join(a, "source", kind, `${name}.json`), JSON.stringify({ kind, name }) + "\n");
}

Deno.test("C8 F-0107: 大きい source は縦横比を保って縮小、検査を通り、再実行で git の差分が出ない", async () => {
  const repo = await tmp();
  const a = join(repo, "assets");
  try {
    await srcOnly(a, "hammy", "big-hammy", validImg("hammy", 2));
    await srcOnly(a, "creature", "big-creature", validImg("creature", 2));
    await srcOnly(a, "creature", "exact", validImg("creature"));
    await srcOnly(a, "background", "space", validImg("background"));
    const r1 = await exportCmd(a);
    equal(r1.code, 0, r1.stdout + r1.stderr);
    equal(await sipsSize(join(a, "export/hammy/big-hammy.png")), [1024, 1536]);
    equal(await sipsSize(join(a, "export/creature/big-creature.png")), [1024, 1024]);
    equal(await sipsSize(join(a, "export/creature/exact.png")), [1024, 1024]);
    equal(await sipsSize(join(a, "export/background/space.png")), [1184, 2560]);
    const c = await check(a);
    equal(c.code, 0, c.stdout);
    for (const args of [["init", "-q"], ["add", "-A"], ["-c", "user.name=qa", "-c", "user.email=qa@example.invalid", "commit", "-qm", "1"]]) {
      equal((await sh("git", args, repo)).code, 0);
    }
    const r2 = await exportCmd(a);
    equal(r2.code, 0, r2.stdout + r2.stderr);
    equal((await sh("git", ["status", "--porcelain"], repo)).stdout, "");
  } finally {
    await rm(repo);
  }
});

for (const [label, img] of [["比率違い", rect(canvas(2048, 1536, CLEAR), 512, 384, 1536, 1152, BODY)], ["規定より小さい", validImg("creature", 0.5)]] as const) {
  Deno.test(`C8 F-0107: ${label} の source は FAIL で止まり、拡大・トリミングした export を作らない`, async () => {
    const a = join(await tmp(), "assets");
    try {
      await srcOnly(a, "creature", "odd", img);
      const r = await exportCmd(a);
      ok(r.code !== 0, r.stdout);
      ok(!(await exists(join(a, "export/creature/odd.png"))), "export が作られた");
    } finally {
      await rm(dirname(a));
    }
  });
}

Deno.test("C8 F-0107: 書き出しの最後に検査を通す（export に違反が残っていれば終了コード 0 以外）", async () => {
  const a = join(await tmp(), "assets");
  try {
    await srcOnly(a, "creature", "fine", validImg("creature"));
    await put(join(a, "export/creature/notes.txt"), "memo");
    const r = await exportCmd(a);
    ok(r.code !== 0, r.stdout);
    ok(ngFor(r.stdout, "creature/notes.txt", "extra-file"), r.stdout);
  } finally {
    await rm(dirname(a));
  }
});

// ======================= 条件 9 =======================
Deno.test("C9 F-0108: カタログに <kind>-<名前>.imageset を作り、actool が通り Assets.car に名前が載り、既存要素と再実行で差分なし", async () => {
  const base = await tmp();
  const a = join(base, "assets");
  const cat = join(base, "QA.xcassets");
  try {
    await validTrio(a);
    await put(join(cat, "Contents.json"), '{"info":{"author":"xcode","version":1}}\n');
    await put(join(cat, "Existing.imageset/e.png"), png(canvas(64, 64, NAVY)));
    await put(join(cat, "Existing.imageset/Contents.json"), JSON.stringify({ images: [{ filename: "e.png", idiom: "universal" }], info: { author: "xcode", version: 1 } }));
    await put(join(cat, "Accent.colorset/Contents.json"), JSON.stringify({ colors: [{ color: { "color-space": "srgb", components: { red: "0.0", green: "0.8", blue: "1.0", alpha: "1.0" } }, idiom: "universal" }], info: { author: "xcode", version: 1 } }));
    await put(join(cat, "AppIcon.appiconset/icon.png"), png(canvas(1024, 1024, NAVY)));
    await put(join(cat, "AppIcon.appiconset/Contents.json"), JSON.stringify({ images: [{ filename: "icon.png", idiom: "universal", platform: "ios", size: "1024x1024" }], info: { author: "xcode", version: 1 } }));
    const before = await snapshot(cat);

    const imp = () => deno("import.ts", ["--allow-read", "--allow-write"], ["--catalog", cat, "--assets", a], { PATH: "/usr/bin:/bin" });
    const r1 = await imp();
    equal(r1.code, 0, r1.stdout + r1.stderr);
    const after1 = await snapshot(cat);
    for (const [k, v] of Object.entries(before)) equal(after1[k], v, `既存の ${k} が変わった`);
    for (const name of ["hammy-qa-hammy", "creature-qa-creature", "background-qa-bg"]) {
      const dir = join(cat, `${name}.imageset`);
      equal(await listAll(dir), ["Contents.json", `${name}.png`]);
      const cj = JSON.parse(await Deno.readTextFile(join(dir, "Contents.json")));
      equal(cj.images.length, 1, "単一スケールでない");
      equal(cj.images[0].idiom, "universal");
      equal(cj.images[0].filename, `${name}.png`);
    }
    const r2 = await imp();
    equal(r2.code, 0, r2.stdout + r2.stderr);
    equal(await snapshot(cat), after1, "再実行で差分");

    const out = join(base, "compiled");
    await Deno.mkdir(out);
    const act = await sh("xcrun", ["actool", "--compile", out, "--platform", "iphonesimulator", "--minimum-deployment-target", "26.0", "--app-icon", "AppIcon", "--output-partial-info-plist", join(base, "partial.plist"), "--output-format", "human-readable-text", cat]);
    equal(act.code, 0, act.stdout + act.stderr);
    const info = await sh("xcrun", ["assetutil", "--info", join(out, "Assets.car")]);
    equal(info.code, 0, info.stderr);
    const names = new Set((JSON.parse(info.stdout) as { Name?: string }[]).map((x) => x.Name));
    for (const n of ["hammy-qa-hammy", "creature-qa-creature", "background-qa-bg", "Existing"]) ok(names.has(n), `Assets.car に ${n} が無い`);
  } finally {
    await rm(base);
  }
});

Deno.test("C9/C11: E-030 の差分は ios/・scripts/verify/・scripts/ai/ に無い", async () => {
  const d = await sh("git", ["diff", "--stat", await mergeBase(), "HEAD", "--", "ios/", "scripts/verify/", "scripts/ai/"]);
  equal(d.code, 0);
  equal(d.stdout, "");
});

// ======================= 条件 10 =======================
const MUST: Record<Kind, string[]> = {
  hammy: ["白い体", "離れた黒い目", "少し開いた口と離れた 2 本の歯", "白・青・黄の宇宙服", "胸に星", "球形のガラスのヘルメット", "先が黄色く光るアンテナ", "黄色いバックパック", "無表情", "ツヤのある柔らかい 3D レンダー風"],
  creature: ["実在の生物", "自然な骨格・目・口・比率", "キャラクター化しない", "既存作品に似せない", "グロテスク", "リアルすぎる質感", "避ける"],
  background: ["深いネイビー〜群青", "真っ黒にはしない", "シアン", "ゴールド", "紫", "柔らかい発光"],
};
for (const kind of Object.keys(SPEC) as Kind[]) {
  Deno.test(`C10 F-0109: kind=${kind} の生成部に渡る最終プロンプトに design-mood の必須項目と「文字・ロゴを入れない」がある`, async () => {
    const b = await box(validImg(kind));
    try {
      const r = await gen(b, ["--kind", kind, "--subject", "QA題材"]);
      equal(r.code, 0, r.stderr);
      const [c] = await calls(b);
      for (const s of [...MUST[kind], "画像の中に文字・ロゴを入れない", "QA題材"]) ok(c.prompt.includes(s), `${kind} のプロンプトに「${s}」が無い`);
      ok(!c.prompt.includes("{{subject}}"));
      ok(!c.prompt.startsWith("id:"), "雛形のヘッダが本文に混入");
    } finally {
      await rm(b.base);
    }
  });
}

Deno.test("C10/C13: assets/README.md に雛形と design-mood の対応表、検査コマンドの名前・引数・終了コード・ネットワーク不使用がある", async () => {
  const md = await Deno.readTextFile(join(REPO, "assets/README.md"));
  for (const s of ["design-mood.md", "### hammy", "### creature", "### background", "assets/tools/check.ts", "--assets", "0 = PASS／対象なし、それ以外 = FAIL", "ネットワークと API キーを使わない"]) {
    ok(md.includes(s), `README に「${s}」が無い`);
  }
});
