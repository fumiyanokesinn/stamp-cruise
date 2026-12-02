// E-031 受入テスト（QA PM が実装と独立に書いたもの）。
// 実装の hammy_check.ts・lib/png.ts は使わない。PNG は node:zlib で自前に読む。
// ネットワークと API キーを使わない。台帳は読み取りだけ（書かない）。
// 実行: deno test --no-config --no-lock --no-remote --allow-all assets/tools/acceptance/
import { deepStrictEqual as equal, ok } from "node:assert";
import { inflateSync } from "node:zlib";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const TOOLS = fileURLToPath(new URL("..", import.meta.url));
const ASSETS = dirname(TOOLS);
const REPO = dirname(ASSETS);
const HOME = Deno.env.get("HOME") ?? "";
const LOOP = join(HOME, "Workspace/stamp-cruise-loop");
const PROGRESS = Deno.env.get("E031_PROGRESS") ??
  join(LOOP, "epics/E-031.progress.md");
const LEDGER = Deno.env.get("E031_LEDGER") ??
  join(HOME, ".local/state/stamp-cruise/ai-ledger.jsonl");
// QA の対象（brief の SHA）。HEAD は QA のコミットを含むので条件 7 はこの SHA で見る
const TARGET = "f8631a5ca43fc1c73857049d9977014e38fe9939";
// 差分の起点（QA 時の origin/main との merge-base）。マージ後に origin/main が動いても結果を変えない
const BASE = "cfacb1a0fec3799c0cefb17e6e5e1fdd1db135fc";
const dec = new TextDecoder();

// D-118
const NAMES = ["sit-tablet", "sofa", "doze", "watch-tank", "nod", "clap", "cheer"];
const REACTIONS = ["nod", "clap", "cheer"];
// D-401 の sidecar のキー
const KEYS = [
  "kind", "name", "prompt", "template_id", "model", "size", "quality",
  "background", "references", "created_at", "cost_usd", "cost_source",
];

function git(...args: string[]): string {
  const r = new Deno.Command("git", { args, cwd: REPO, stdout: "piped", stderr: "piped" })
    .outputSync();
  if (!r.success) throw new Error(`git ${args.join(" ")}: ${dec.decode(r.stderr)}`);
  return dec.decode(r.stdout);
}

// ---------- PNG（自前の decoder。8bit RGBA 非インターレースだけ） ----------
type Img = { w: number; h: number; rgba: Uint8Array };
function decodePng(b: Uint8Array): Img {
  const sig = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  sig.forEach((x, i) => ok(b[i] === x, "PNG の署名"));
  const v = new DataView(b.buffer, b.byteOffset, b.byteLength);
  let i = 8, w = 0, h = 0;
  const idat: Uint8Array[] = [];
  while (i < b.length) {
    const n = v.getUint32(i);
    const t = dec.decode(b.subarray(i + 4, i + 8));
    const d = b.subarray(i + 8, i + 8 + n);
    if (t === "IHDR") {
      w = v.getUint32(i + 8);
      h = v.getUint32(i + 12);
      equal([...d.subarray(8, 13)], [8, 6, 0, 0, 0], "8bit RGBA 非インターレース");
    } else if (t === "IDAT") idat.push(d);
    else if (t === "IEND") break;
    i += 12 + n;
  }
  const z = new Uint8Array(idat.reduce((s, x) => s + x.length, 0));
  let o = 0;
  for (const x of idat) (z.set(x, o), o += x.length);
  const raw = new Uint8Array(inflateSync(z));
  const stride = w * 4;
  equal(raw.length, (stride + 1) * h, "展開後の長さ");
  const out = new Uint8Array(stride * h);
  for (let y = 0; y < h; y++) {
    const f = raw[y * (stride + 1)];
    const src = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    const cur = out.subarray(y * stride, (y + 1) * stride);
    const prev = y ? out.subarray((y - 1) * stride, y * stride) : new Uint8Array(stride);
    for (let x = 0; x < stride; x++) {
      const a = x >= 4 ? cur[x - 4] : 0, up = prev[x], c = x >= 4 ? prev[x - 4] : 0;
      let p = 0;
      if (f === 0) p = 0;
      else if (f === 1) p = a;
      else if (f === 2) p = up;
      else if (f === 3) p = (a + up) >> 1;
      else if (f === 4) {
        const pp = a + up - c, pa = Math.abs(pp - a), pb = Math.abs(pp - up), pc = Math.abs(pp - c);
        p = pa <= pb && pa <= pc ? a : pb <= pc ? up : c;
      } else throw new Error(`filter ${f}`);
      cur[x] = (src[x] + p) & 0xff;
    }
  }
  return { w, h, rgba: out };
}

function bbox(img: Img) {
  let top = Infinity, bottom = -1, left = Infinity, right = -1;
  for (let y = 0; y < img.h; y++) {
    for (let x = 0; x < img.w; x++) {
      if (img.rgba[(y * img.w + x) * 4 + 3] >= 128) {
        if (y < top) top = y;
        if (y > bottom) bottom = y;
        if (x < left) left = x;
        if (x > right) right = x;
      }
    }
  }
  return { top, bottom, left, right, height: bottom - top + 1 };
}

function names(dir: string): string[] {
  return [...Deno.readDirSync(dir)].map((e) => e.name).filter((n) => n !== ".DS_Store").sort();
}
function sidecar(name: string): Record<string, unknown> {
  return JSON.parse(Deno.readTextFileSync(join(ASSETS, "source/hammy", `${name}.json`)));
}

// ======================= 条件 1 =======================
Deno.test("C1 F-0500: source に 7 名の PNG と sidecar、export に同じ 7 名の PNG だけ", () => {
  equal(names(join(ASSETS, "source/hammy")), NAMES.flatMap((n) => [`${n}.json`, `${n}.png`]).sort());
  equal(names(join(ASSETS, "export/hammy")), NAMES.map((n) => `${n}.png`).sort());
  // 規定寸法と同じなので export はバイト列のまま（D-401）
  for (const n of NAMES) {
    const s = Deno.readFileSync(join(ASSETS, "source/hammy", `${n}.png`));
    const e = Deno.readFileSync(join(ASSETS, "export/hammy", `${n}.png`));
    ok(s.length === e.length && s.every((x, i) => x === e[i]), `${n}: export が source と同じ`);
  }
});

Deno.test("C1 F-0500: README の検査コマンド（check.ts）が終了コード 0", () => {
  const r = new Deno.Command("deno", {
    args: ["run", "--no-config", "--no-lock", "--no-remote", "--allow-read", join(TOOLS, "check.ts"), "--assets", ASSETS],
    stdout: "piped", stderr: "piped",
  }).outputSync();
  const out = dec.decode(r.stdout) + dec.decode(r.stderr);
  console.log(out.trim());
  equal(r.code, 0, out);
  ok(!out.includes("対象なし"), "対象なしではない");
});

Deno.test("C1/C5 F-0500: 7 枚とも 1024x1536・四隅 alpha ≤ 8・不透明 5〜95%（自前の decoder で）", () => {
  for (const n of NAMES) {
    const img = decodePng(Deno.readFileSync(join(ASSETS, "export/hammy", `${n}.png`)));
    equal([img.w, img.h], [1024, 1536], n);
    const corners = [0, img.w - 1, (img.h - 1) * img.w, img.w * img.h - 1].map((i) => img.rgba[i * 4 + 3]);
    ok(corners.every((a) => a <= 8), `${n}: 四隅 ${corners}`);
    let cov = 0;
    for (let i = 3; i < img.rgba.length; i += 4) if (img.rgba[i] >= 128) cov++;
    const r = cov / (img.w * img.h);
    console.log(`${n}: corners=${corners} coverage=${(r * 100).toFixed(1)}%`);
    ok(r >= 0.05 && r <= 0.95, `${n}: coverage ${r}`);
  }
});

// ======================= 条件 2 =======================
// 雛形の必須要素（E-030 条件 10 の hammy の項目。D-089 により原文の語句ではなく要素で照合する）
const ELEMENTS: [string, RegExp][] = [
  ["二足歩行のシュモクザメ", /二足歩行のシュモクザメ/],
  ["白い体", /白い体/],
  ["離れた黒い目", /離れた黒い目/],
  ["少し開いた口", /少し開いた[^。]*口/],
  ["離れた 2 本の歯", /(2 本[^。]*(すき間|離れ))|(離れた 2 本の歯)/],
  ["白・青・黄の宇宙服", /白・青・黄の宇宙服/],
  ["胸の星", /胸に星/],
  ["球形のガラスのヘルメット", /球形のガラス[^。]*ヘルメット/],
  ["先が黄色く光るアンテナ", /先が黄色く光るアンテナ/],
  ["黄色いバックパック", /黄色[^。]*バックパック/],
  ["無表情", /無表情/],
  ["ツヤのある柔らかい 3D レンダー風", /ツヤのある柔らかい 3D レンダー風/],
  ["文字・ロゴを入れない", /文字・ロゴを入れない/],
  ["背景は透過", /背景は透過/],
];
// D-118 のポーズと道具
const POSE: Record<string, RegExp[]> = {
  "sit-tablet": [/タブレット/, /座/],
  sofa: [/ソファ/, /(くつろ|座)/],
  doze: [/ハンモック/, /居眠り/],
  "watch-tank": [/丸い[^。]*水槽/, /眺め/],
  nod: [/うなず/],
  clap: [/拍手/],
  cheer: [/(両腕|両手)[^。]*上/],
};

Deno.test("C2 F-0501: 雛形 hammy.txt が必須要素を含み、id が hammy-v<n>", () => {
  const t = git("show", `${TARGET}:assets/prompts/hammy.txt`);
  const lines = t.split("\n");
  ok(/^id: hammy-v\d+$/.test(lines[0]), lines[0]);
  equal(lines[1], "---");
  const body = lines.slice(2).join("\n");
  equal(body.split("{{subject}}").length, 2, "{{subject}} がちょうど 1 回");
  for (const [k, re] of ELEMENTS) ok(re.test(body), `雛形に ${k}`);
});

Deno.test("C2 F-0501: 7 つの sidecar のキー・値・参照・prompt", () => {
  // 生成時の雛形と比べる（後で雛形を変えても、生成済みの 7 枚を違反にしない）
  const t = git("show", `${TARGET}:assets/prompts/hammy.txt`).split("\n");
  const id = t[0].slice("id: ".length);
  const [pre, post] = t.slice(2).join("\n").split("{{subject}}");
  for (const n of NAMES) {
    const s = sidecar(n);
    equal(Object.keys(s).sort(), [...KEYS].sort(), `${n}: キー`);
    equal([s.kind, s.name, s.size, s.background], ["hammy", n, "1024x1536", "transparent"], `${n}: 値`);
    equal(s.template_id, id, `${n}: 現在の雛形の id`);
    ok(typeof s.cost_usd === "number" && s.cost_usd > 0, `${n}: cost_usd`);
    ok(s.cost_source === "reported" || s.cost_source === "estimate", `${n}: cost_source`);
    ok(!Number.isNaN(Date.parse(String(s.created_at))), `${n}: created_at`);
    const refs = s.references as string[];
    ok(Array.isArray(refs) && refs.length > 0, `${n}: references`);
    for (const r of refs) {
      ok(/^(docs\/slides\/|assets\/source\/hammy\/)/.test(r) && !r.includes(".."), `${n}: ref ${r}`);
      ok(Deno.statSync(join(REPO, r)).isFile, `${n}: ref ${r} が存在`);
    }
    if (n === "sit-tablet") {
      ok(refs.some((r) => r.startsWith("docs/slides/")), "sit-tablet は docs/slides/ を参照");
    } else {
      ok(refs.includes("assets/source/hammy/sit-tablet.png"), `${n}: sit-tablet.png を参照`);
    }
    // prompt は雛形の本文に subject を入れたもの（全 7 枚が現在の雛形で生成されたこと）
    const p = String(s.prompt);
    ok(p.startsWith(pre) && p.endsWith(post) && p.length > pre.length + post.length, `${n}: prompt が雛形 ${id} の展開`);
    const subject = p.slice(pre.length, p.length - post.length);
    for (const [k, re] of ELEMENTS) ok(re.test(p), `${n}: prompt に ${k}`);
    for (const re of POSE[n]) ok(re.test(subject), `${n}: ポーズの記述 ${re}`);
  }
});

// ======================= 条件 4 =======================
Deno.test("C4 F-0503: 反応 3 枚の下端の差 ≤ 32px・高さの差 ≤ 15%", () => {
  const m = REACTIONS.map((n) => ({ n, ...bbox(decodePng(Deno.readFileSync(join(ASSETS, "export/hammy", `${n}.png`)))) }));
  for (const b of m) console.log(`${b.n}: top=${b.top} bottom=${b.bottom} height=${b.height} left=${b.left} right=${b.right}`);
  const bottoms = m.map((b) => b.bottom), heights = m.map((b) => b.height);
  const db = Math.max(...bottoms) - Math.min(...bottoms);
  const dh = Math.max(...heights) - Math.min(...heights);
  console.log(`bottom diff=${db}px height diff=${dh}px (/max=${(dh / Math.max(...heights) * 100).toFixed(2)}% /min=${(dh / Math.min(...heights) * 100).toFixed(2)}%)`);
  ok(db <= 32, `下端の差 ${db}`);
  // 分母を小さいほう（厳しいほう）にしても 15% 以内であること
  ok(dh / Math.min(...heights) <= 0.15, `高さの差 ${dh}`);
});

// ======================= 条件 3 =======================
type Row = { at: string; call: string; service: string; usd: number; state: string; cwd?: string };
function table(): string[][] {
  const md = Deno.readTextFileSync(PROGRESS);
  const sec = md.split(/^## /m).find((s) => s.startsWith("生成の記録"));
  ok(sec, "progress に ## 生成の記録");
  const rows = sec.split("\n").filter((l) => l.startsWith("|")).map((l) => l.split("|").slice(1, -1).map((c) => c.trim()));
  equal(rows[0], ["#", "call", "時刻", "対象", "採否", "reserved usd", "settled usd"]);
  return rows.slice(2);
}

Deno.test("C3 F-0509: progress の表と台帳と sidecar が一致", () => {
  const rows = table();
  const ledger: Row[] = Deno.readTextFileSync(LEDGER).split("\n").filter((l) => l.trim()).map((l) => JSON.parse(l));
  console.log(`表 ${rows.length} 行`);
  ok(rows.length <= 28, `表の行数 ${rows.length}`);
  const calls = new Set<string>();
  for (const [num, call, at, target, verdict, reserved, settled] of rows) {
    ok(!calls.has(call), `call ${call} の重複`);
    calls.add(call);
    ok(NAMES.includes(target), `#${num} 対象 ${target}`);
    ok(["採用", "不採用", "未判定"].includes(verdict), `#${num} 採否 ${verdict}`);
    const r = ledger.filter((x) => x.call === call && x.state === "reserved");
    const s = ledger.filter((x) => x.call === call && x.state === "settled");
    equal([r.length, s.length], [1, 1], `#${num} ${call}: reserved と settled が 1 行ずつ`);
    equal([r[0].service, s[0].service], ["openai-image", "openai-image"], `#${num} service`);
    equal(Date.parse(r[0].at), Date.parse(at), `#${num} 時刻`);
    equal([r[0].usd, s[0].usd], [Number(reserved), Number(settled)], `#${num} 金額`);
    console.log(`#${num} ${call} ${target} ${verdict} reserved ${r[0].at} ${r[0].usd} settled ${s[0].at} ${s[0].usd}`);
  }
  // 逆方向: E-031 の作業場所から呼んだ openai-image の call はすべて表にある
  const e031 = ledger.filter((x) => x.state === "reserved" && x.service === "openai-image" && /e-031/.test(x.cwd ?? ""));
  for (const x of e031) ok(calls.has(x.call), `台帳の call ${x.call}（${x.at}）が表に無い`);
  // 採用はちょうど 7 名に 1 行ずつで、sidecar の cost_usd と created_at が該当 call と一致
  const adopted = rows.filter((r) => r[4] === "採用");
  equal(adopted.map((r) => r[3]).sort(), [...NAMES].sort(), "採用の対象が 7 名に 1 行ずつ");
  for (const [num, call, , target] of adopted) {
    const sc = sidecar(target);
    const r = ledger.find((x) => x.call === call && x.state === "reserved")!;
    const s = ledger.find((x) => x.call === call && x.state === "settled")!;
    equal(sc.cost_usd, s.usd, `#${num} ${target}: cost_usd と settled usd`);
    const c = Date.parse(String(sc.created_at));
    // 台帳の時刻は秒単位なので settled に 2 秒の幅を取る
    ok(c >= Date.parse(r.at) && c <= Date.parse(s.at) + 2000, `#${num} ${target}: created_at ${sc.created_at} が ${r.at}〜${s.at} の外`);
  }
});

// ======================= 条件 7 =======================
const ALLOWED_MODIFIED = new Set([
  // D-065 (PMO)・D-403・D-404 (asset PM)・D-089 (PMO) で認めた既存ファイル
  "assets/README.md",
  "assets/prompts/hammy.txt",
  "assets/prompts/creature.txt",
  "assets/prompts/background.txt",
  "assets/tools/check.ts",
  "assets/tools/check_test.ts",
  "assets/tools/export_test.ts",
  "assets/tools/generate_test.ts",
  "assets/tools/acceptance/E-030_acceptance_test.ts",
]);
Deno.test("C7 F-0510: 変更の範囲", () => {
  const lines = git("diff", "--name-status", "--no-renames", `${BASE}...${TARGET}`).trim().split("\n");
  for (const l of lines) {
    const [st, path] = l.split("\t");
    if (st === "A") {
      ok(
        /^assets\/(source|export)\/hammy\//.test(path) ||
          /^assets\/tools\/[a-z_]+\.ts$/.test(path) && !path.includes("/lib/"),
        `追加 ${path}`,
      );
    } else {
      equal(st, "M", `${path} の状態 ${st}`);
      ok(ALLOWED_MODIFIED.has(path), `変更 ${path}`);
    }
    ok(!/^(ios|scripts)\//.test(path), `ios/・scripts/ の差分 ${path}`);
  }
  // 雛形 hammy を直したので id の n が上がっている
  const before = git("show", `${BASE}:assets/prompts/hammy.txt`).split("\n")[0];
  const after = git("show", `${TARGET}:assets/prompts/hammy.txt`).split("\n")[0];
  ok(Number(after.split("-v")[1]) > Number(before.split("-v")[1]), `${before} → ${after}`);
  // 探す文字列をこのファイルに直接書くと E-030 の受入テスト（HEAD の assets/ を検索）に当たるので分割して書く
  const g = new Deno.Command("git", {
    args: ["grep", "-n", "-e", ["api", "openai", "com"].join("."), "-e", ["stamp", "cruise", "openai"].join("-"), TARGET, "--", "assets/"],
    cwd: REPO, stdout: "piped",
  }).outputSync();
  equal(dec.decode(g.stdout), "", "assets/ に送信先・鍵の名前が無い");
});
