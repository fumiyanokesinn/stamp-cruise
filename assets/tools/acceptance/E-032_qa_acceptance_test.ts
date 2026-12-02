// E-032 受入テスト（QA PM が実装と独立に書いたもの）。
// 実装の e032_check.ts・species_check.ts・lib/png.ts・kinds.ts は import しない。名前と規則は D-124・D-120・D-100・D-065 から書き写した。
// コミットされた画像・sidecar・文言だけで判定する。ネットワークと API キーを使わない。
// 台帳・差分・今の雛形との照合（条件 3・10）は一回限りの証拠として loop の evidence/E-032/ に残す（D-092）。
// E032_QA_ASSETS で assets の場所を差し替えられる（壊したデータで落ちることを確かめるため）。
import { deepStrictEqual as equal, ok } from "node:assert";
import { inflateSync } from "node:zlib";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const TOOLS = fileURLToPath(new URL("..", import.meta.url));
const ASSETS = Deno.env.get("E032_QA_ASSETS") ?? dirname(TOOLS.replace(/\/$/, ""));
const dec = new TextDecoder();

// D-124 (2)(3)(4)、D-413 (1)。並びは図鑑の番号順（1〜18）
const SPECIES: Record<string, { rarity: string; names: string[]; habitat: string }[]> = {
  aquaris: [
    { rarity: "common", names: ["fish", "jellyfish", "shrimp"], habitat: "アクアリス浅海" },
    { rarity: "rare", names: ["garden-eel"], habitat: "アクアリス浅海" },
    { rarity: "super_rare", names: ["ray"], habitat: "アクアリス浅海" },
  ],
  sangorum: [
    { rarity: "common", names: ["clownfish", "butterflyfish", "crab", "nudibranch"], habitat: "サンゴルムサンゴ礁" },
    { rarity: "rare", names: ["seahorse"], habitat: "サンゴルムサンゴ礁" },
    { rarity: "super_rare", names: ["seadragon"], habitat: "サンゴルムサンゴ礁" },
  ],
  bubbleleaf: [
    { rarity: "common", names: ["pufferfish", "flyingfish", "clione", "shell"], habitat: "バブルリーフ浮遊水泡" },
    { rarity: "rare", names: ["comb-jelly", "man-o-war"], habitat: "バブルリーフ浮遊水泡" },
    { rarity: "super_rare", names: ["siphonophore"], habitat: "バブルリーフ浮遊水泡" },
  ],
};
const PLANETS = Object.keys(SPECIES);
const CREATURES = PLANETS.flatMap((p) => SPECIES[p].flatMap((g) => g.names.map((n) => `${p}-${n}`)));
const NAMES: Record<string, string[]> = {
  creature: CREATURES,
  background: ["aquaris", "sangorum", "bubbleleaf", "lounge", "space"],
  planet: PLANETS,
};
const SPEC: Record<string, { size: string; background: string; template: RegExp }> = {
  creature: { size: "1024x1024", background: "transparent", template: /^creature-v([2-9]|[1-9]\d+)$/ },
  planet: { size: "1024x1024", background: "transparent", template: /^planet-v1$/ },
  background: { size: "1184x2560", background: "opaque", template: /^background-v([2-9]|[1-9]\d+)$/ },
};
// D-401
const KEYS = [
  "kind", "name", "prompt", "template_id", "model", "size", "quality",
  "background", "references", "created_at", "cost_usd", "cost_source",
];
// E-030 の条件 10・D-065・D-124 から。prompt に無ければ違反
const MUST: Record<string, string[]> = {
  creature: [
    "実在の生物", "自然な骨格・目・口・比率", "キャラクター化しない", "既存作品に似せない", "グロテスク", "リアルすぎる質感",
    "発光は被写体の内側だけ",
  ],
  background: ["深いネイビー〜群青", "真っ黒にはしない", "シアン", "ゴールド", "紫", "柔らかい発光", "下 40%"],
  planet: ["ガラス玉のように光る球体", "球体の内側だけ", "既存作品に似せない"],
};
// 背景は 1 枚 1 場面。場面の語（D-124 (3)）と、場面の 1 行があること
const SCENE: Record<string, string[]> = {
  aquaris: ["浅い海", "サンゴ", "泡", "差し込む"],
  sangorum: ["サンゴ礁", "色とりどり", "水中"],
  bubbleleaf: ["大小の泡", "水中"],
  lounge: ["宇宙船", "ソファ", "観葉植物", "丸い水槽", "窓の外"],
  space: ["星空", "銀河"],
};
const PLANET_COLOR: Record<string, string[]> = {
  aquaris: ["浅い海の青"],
  sangorum: ["サンゴ", "ピンク〜オレンジ", "青緑"],
  bubbleleaf: ["淡い水色", "泡"],
};
// 向き（D-124 (2)）
const FRONT = ["aquaris-jellyfish", "bubbleleaf-clione", "bubbleleaf-comb-jelly", "bubbleleaf-siphonophore"];
function facing(name: string, prompt: string): boolean {
  if (FRONT.includes(name)) return prompt.includes("正面") && prompt.includes("上が頭");
  if (name === "aquaris-garden-eel") return /砂から(細長い)?体を出/.test(prompt);
  return /頭(（[^）]*）)?を右|（頭）を右/.test(prompt);
}
// D-124 (6)
const BANNED = [
  "クラゲ", "エビ", "アナゴ", "エイ", "サカナ", "ウオ", "クマノミ", "チョウチョウ", "カニ", "ウミウシ",
  "タツノオトシゴ", "シードラゴン", "ドラゴン", "フグ", "トビウオ", "クリオネ", "ガイ", "エボシ",
];
const WAMEI = [
  "ミズクラゲ", "チンアナゴ", "クマノミ", "チョウチョウウオ", "ウミウシ", "タツノオトシゴ", "リーフィーシードラゴン",
  "フグ", "トビウオ", "クリオネ", "クシクラゲ", "カツオノエボシ", "クダクラゲ",
];

// ---------- PNG（自前の decoder。8bit の RGB / RGBA、非インターレース） ----------
type Img = { w: number; h: number; alpha: Uint8Array };
function decodePng(b: Uint8Array): Img {
  [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a].forEach((x, i) => ok(b[i] === x, "PNG の署名"));
  const v = new DataView(b.buffer, b.byteOffset, b.byteLength);
  let i = 8, w = 0, h = 0, type = 0;
  const idat: Uint8Array[] = [];
  while (i < b.length) {
    const n = v.getUint32(i);
    const t = dec.decode(b.subarray(i + 4, i + 8));
    const d = b.subarray(i + 8, i + 8 + n);
    if (t === "IHDR") {
      w = v.getUint32(i + 8);
      h = v.getUint32(i + 12);
      type = d[9];
      ok(d[8] === 8 && (type === 2 || type === 6) && d[12] === 0, "8bit RGB/RGBA 非インターレース");
    } else if (t === "tRNS") throw new Error("tRNS は想定しない");
    else if (t === "IDAT") idat.push(d);
    else if (t === "IEND") break;
    i += 12 + n;
  }
  const z = new Uint8Array(idat.reduce((s, x) => s + x.length, 0));
  let o = 0;
  for (const x of idat) (z.set(x, o), o += x.length);
  const raw = new Uint8Array(inflateSync(z));
  const bpp = type === 6 ? 4 : 3, stride = w * bpp;
  equal(raw.length, (stride + 1) * h, "展開後の長さ");
  const out = new Uint8Array(stride * h);
  for (let y = 0; y < h; y++) {
    const f = raw[y * (stride + 1)];
    const src = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    const cur = out.subarray(y * stride, (y + 1) * stride);
    const prev = y ? out.subarray((y - 1) * stride, y * stride) : new Uint8Array(stride);
    for (let x = 0; x < stride; x++) {
      const a = x >= bpp ? cur[x - bpp] : 0, up = prev[x], c = x >= bpp ? prev[x - bpp] : 0;
      let p = 0;
      if (f === 1) p = a;
      else if (f === 2) p = up;
      else if (f === 3) p = (a + up) >> 1;
      else if (f === 4) {
        const q = a + up - c, pa = Math.abs(q - a), pb = Math.abs(q - up), pc = Math.abs(q - c);
        p = pa <= pb && pa <= pc ? a : pb <= pc ? up : c;
      } else if (f !== 0) throw new Error(`filter ${f}`);
      cur[x] = (src[x] + p) & 0xff;
    }
  }
  const alpha = new Uint8Array(w * h).fill(255);
  if (type === 6) for (let k = 0; k < alpha.length; k++) alpha[k] = out[k * 4 + 3];
  return { w, h, alpha };
}

const list = (dir: string) => [...Deno.readDirSync(dir)].map((e) => e.name).filter((n) => n !== ".DS_Store").sort();
const read = (...p: string[]) => Deno.readFileSync(join(ASSETS, ...p));
// deno-lint-ignore no-explicit-any
const json = (...p: string[]): any => JSON.parse(Deno.readTextFileSync(join(ASSETS, ...p)));
const each = (f: (kind: string, name: string) => void) => {
  for (const kind of Object.keys(NAMES)) for (const name of NAMES[kind]) f(kind, name);
};

// ======================= 条件 1 =======================
Deno.test("QA C1 F-0570: 26 枚の PNG と sidecar がちょうどそろい、export はバイト列のまま同じ", () => {
  equal(CREATURES.length, 18);
  equal(new Set(CREATURES).size, 18);
  for (const kind of Object.keys(NAMES)) {
    const extra = list(join(ASSETS, "source", kind)).filter((n) => !n.startsWith("trial-"));
    equal(extra, NAMES[kind].flatMap((n) => [`${n}.json`, `${n}.png`]).sort(), `source/${kind}`);
    const exp = list(join(ASSETS, "export", kind)).filter((n) => !n.startsWith("trial-"));
    equal(exp, NAMES[kind].map((n) => `${n}.png`).sort(), `export/${kind}`);
  }
  equal(list(join(ASSETS, "source")), ["background", "creature", "hammy", "planet"]);
  equal(list(join(ASSETS, "export")), ["background", "creature", "hammy", "planet"]);
  each((kind, name) => {
    const s = read("source", kind, `${name}.png`), e = read("export", kind, `${name}.png`);
    ok(s.length === e.length && s.every((x, i) => x === e[i]), `${kind}/${name}: export が source と同じ`);
  });
});

Deno.test("QA C1/C6/C9 F-0570: 寸法・透過・不透明が自前の decoder で規格どおり", () => {
  each((kind, name) => {
    const img = decodePng(read("source", kind, `${name}.png`));
    const label = `${kind}/${name}`;
    equal(`${img.w}x${img.h}`, SPEC[kind].size, label);
    if (kind === "background") {
      ok(img.alpha.every((a) => a === 255), `${label}: 全画素 alpha 255`);
      return;
    }
    const at = (x: number, y: number) => img.alpha[y * img.w + x];
    for (const [x, y] of [[0, 0], [img.w - 1, 0], [0, img.h - 1], [img.w - 1, img.h - 1]]) {
      ok(at(x, y) <= 8, `${label}: 四隅 alpha ${at(x, y)}`);
    }
    const opaque = img.alpha.reduce((s, a) => s + (a >= 128 ? 1 : 0), 0) / img.alpha.length;
    ok(opaque >= 0.05 && opaque <= 0.95, `${label}: 不透明 ${opaque}`);
    // 全身が切れずに入る: 外周 1 列に alpha ≥ 128 の画素が無い
    for (let k = 0; k < img.w; k++) {
      for (const a of [at(k, 0), at(k, img.h - 1), at(0, k), at(img.w - 1, k)]) ok(a < 128, `${label}: 外周に不透明な画素`);
    }
  });
});

// ======================= 条件 2 =======================
Deno.test("QA C2 F-0571: sidecar 26 個のキー・寸法・透過・雛形 id", () => {
  const ids: Record<string, Set<string>> = {};
  each((kind, name) => {
    const label = `${kind}/${name}`;
    const s = json("source", kind, `${name}.json`);
    equal(Object.keys(s).sort(), [...KEYS].sort(), label);
    equal([s.kind, s.name], [kind, name], label);
    equal([s.size, s.background], [SPEC[kind].size, SPEC[kind].background], label);
    ok(SPEC[kind].template.test(s.template_id), `${label}: ${s.template_id}`);
    ok(s.cost_source === "reported" || s.cost_source === "estimate", `${label}: cost_source`);
    ok(typeof s.cost_usd === "number" && s.cost_usd > 0, `${label}: cost_usd`);
    ok(!Number.isNaN(Date.parse(s.created_at)), `${label}: created_at`);
    ok(Array.isArray(s.references) && s.references.every((r: string) => /^(docs\/slides|assets\/source)\/[\w./-]+$/.test(r) && !r.includes("..")), `${label}: references`);
    (ids[kind] ??= new Set()).add(s.template_id);
  });
  for (const kind of Object.keys(NAMES)) equal(ids[kind].size, 1, `${kind}: 雛形 id は 1 つ`);
});

Deno.test("QA C2 F-0571: prompt に必須項目・構図・向きがある", () => {
  each((kind, name) => {
    const label = `${kind}/${name}`;
    const prompt: string = json("source", kind, `${name}.json`).prompt;
    for (const w of MUST[kind]) ok(prompt.includes(w), `${label}: prompt に「${w}」`);
    ok(prompt.includes("文字・ロゴ") && prompt.includes("ハミー") || kind === "creature", `${label}: 文字・ロゴ・ハミーの記述`);
    ok(prompt.includes("画像の中に文字・ロゴを入れない"), `${label}: 文字・ロゴ`);
    if (kind === "creature") {
      ok(prompt.includes("1 体だけ中央"), `${label}: 1 体・中央`);
      ok(prompt.includes("全身が切れずに入") || prompt.includes("上から下まで切れずに入"), `${label}: 全身`);
      ok(prompt.includes("背景は透過"), `${label}: 透過`);
      ok(facing(name, prompt), `${label}: 向き`);
    } else if (kind === "background") {
      equal(prompt.split("場面：").length - 1, 1, `${label}: 場面は 1 つ`);
      for (const w of SCENE[name]) ok(prompt.includes(w), `${label}: 場面に「${w}」`);
      ok(/(生き物|生物|人・ハミー・生き物)[^。]*描かない/.test(prompt) || name === "space", `${label}: 生き物を描かない`);
    } else {
      for (const w of PLANET_COLOR[name]) ok(prompt.includes(w), `${label}: 色に「${w}」`);
      ok(prompt.includes("1 つだけ"), `${label}: 1 つだけ`);
    }
  });
});

// ======================= 条件 4・5 =======================
Deno.test("QA C4 F-0573: 種の文言 3 ファイルの件数・キー・番号・レア度・生息地", () => {
  let number = 1;
  for (const p of PLANETS) {
    const rows = json("content", `species-${p}.json`);
    const want = SPECIES[p].flatMap((g) => g.names.map((n) => ({ name: `${p}-${n}`, rarity: g.rarity, habitat: g.habitat })));
    equal(rows.length, want.length, p);
    rows.forEach((r: Record<string, unknown>, i: number) => {
      equal(Object.keys(r).sort(), ["asset", "description", "display_name", "habitat", "number", "rarity", "size"], `${p}[${i}]`);
      equal([r.asset, r.rarity, r.habitat, r.number], [`creature-${want[i].name}`, want[i].rarity, want[i].habitat, number], `${p}[${i}]`);
      ok(/^約 \d+(\.\d+)? c?m$/.test(String(r.size)), `${p}[${i}]: size ${r.size}`);
      number++;
    });
  }
  equal(number, 19);
  equal(list(join(ASSETS, "content")), PLANETS.map((p) => `species-${p}.json`).sort(), "content に余計なファイルが無い");
});

Deno.test("QA C4/C5 F-0573・F-0574: display_name と description の書式・禁止語・標準和名", () => {
  const all = PLANETS.flatMap((p) => json("content", `species-${p}.json`));
  equal(all.length, 18);
  equal(new Set(all.map((r) => r.display_name)).size, 18, "名前が重ならない");
  equal(new Set(all.map((r) => r.asset)).size, 18, "asset が重ならない");
  for (const r of all) {
    ok(/^[ァ-ヶー]{3,10}$/u.test(r.display_name), `名前: ${r.display_name}`);
    for (const w of BANNED) ok(!r.display_name.includes(w), `${r.display_name} に禁止語「${w}」`);
    const n = [...r.description].length;
    ok(n >= 40 && n <= 80, `${r.display_name}: description ${n} 文字`);
    for (const w of WAMEI) ok(!r.description.includes(w), `${r.display_name}: 標準和名「${w}」`);
    const sentences = r.description.split("。").filter(Boolean);
    ok(r.description.endsWith("。") && sentences.length <= 2, `${r.display_name}: 2 文以内`);
    ok(sentences.every((s: string) => /(です|ます)$/.test(s)), `${r.display_name}: です・ます調`);
    ok(!/[「」『』]/.test(r.description), `${r.display_name}: セリフを書かない`);
  }
});

// ======================= 条件 9（機械で見える部分） =======================
Deno.test("QA C9 F-0578: 検査コマンドが planet を含む 33 枚を PASS にする", () => {
  const r = new Deno.Command("deno", {
    args: ["run", "--no-config", "--no-lock", "--no-remote", "--allow-read", join(TOOLS, "check.ts"), "--assets", ASSETS],
    stdout: "piped", stderr: "piped",
  }).outputSync();
  const out = dec.decode(r.stdout) + dec.decode(r.stderr);
  equal(r.code, 0, out);
  ok(!out.includes("対象なし"), out);
  equal(out.trim().split("\n").at(-1), `PASS ${[...Object.keys(NAMES), "hammy"].reduce((n, k) => n + list(join(ASSETS, "export", k)).length, 0)}`);
});

Deno.test("QA C9 F-0578: 検査コマンドが planet の透過の崩れを落とす（creature と同じ規則）", () => {
  // 背景 1184x2560 の不透明な画像を planet の名前で置くと、寸法と透過の両方で落ちる
  const dir = Deno.makeTempDirSync();
  try {
    for (const k of ["source", "export"]) {
      Deno.mkdirSync(join(dir, k, "planet"), { recursive: true });
      Deno.copyFileSync(join(ASSETS, "export/background/space.png"), join(dir, k, "planet/x.png"));
    }
    const r = new Deno.Command("deno", {
      args: ["run", "--no-config", "--no-lock", "--no-remote", "--allow-read", join(TOOLS, "check.ts"), "--assets", dir],
      stdout: "piped", stderr: "piped",
    }).outputSync();
    const out = dec.decode(r.stdout) + dec.decode(r.stderr);
    equal(r.code, 1, out);
    ok(out.includes("planet/x.png"), out);
    ok(out.includes("corner-opaque"), out);
    ok(out.includes("size-mismatch"), out);
  } finally {
    Deno.removeSync(dir, { recursive: true });
  }
});
