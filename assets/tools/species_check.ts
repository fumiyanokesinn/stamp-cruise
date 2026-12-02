import { fileURLToPath } from "node:url";
import { join } from "node:path";
import { ngLine, Violation } from "./lib/report.ts";

type Planet = {
  prefix: string;
  habitat: string;
  rarities: [number, number, number];
  motifs: string[];
};

/** D-124 (1)(2)(5)・D-409 (5)。惑星の順、種は number 順（通常 → レア → 超レア）。 */
const PLANETS: Planet[] = [
  {
    prefix: "aquaris",
    habitat: "アクアリス浅海",
    rarities: [3, 1, 1],
    motifs: ["fish", "jellyfish", "shrimp", "garden-eel", "ray"],
  },
  {
    prefix: "sangorum",
    habitat: "サンゴルムサンゴ礁",
    rarities: [4, 1, 1],
    motifs: [
      "clownfish",
      "butterflyfish",
      "crab",
      "nudibranch",
      "seahorse",
      "seadragon",
    ],
  },
  {
    prefix: "bubbleleaf",
    habitat: "バブルリーフ浮遊水泡",
    rarities: [4, 2, 1],
    motifs: [
      "pufferfish",
      "flyingfish",
      "clione",
      "shell",
      "comb-jelly",
      "man-o-war",
      "siphonophore",
    ],
  },
];

const KEYS = [
  "asset",
  "number",
  "rarity",
  "display_name",
  "habitat",
  "size",
  "description",
];
const RARITY_ORDER = ["common", "rare", "super_rare"];
/** D-124 (6) display_name の禁止語 */
const BANNED_NAME_WORDS = [
  "クラゲ",
  "エビ",
  "アナゴ",
  "エイ",
  "サカナ",
  "ウオ",
  "クマノミ",
  "チョウチョウ",
  "カニ",
  "ウミウシ",
  "タツノオトシゴ",
  "シードラゴン",
  "ドラゴン",
  "フグ",
  "トビウオ",
  "クリオネ",
  "ガイ",
  "エボシ",
];
/** D-124 (6) description に書かない標準和名 */
const STANDARD_NAMES = [
  "ミズクラゲ",
  "チンアナゴ",
  "クマノミ",
  "チョウチョウウオ",
  "ウミウシ",
  "タツノオトシゴ",
  "リーフィーシードラゴン",
  "フグ",
  "トビウオ",
  "クリオネ",
  "クシクラゲ",
  "カツオノエボシ",
  "クダクラゲ",
];
/** D-120 性格・感情・セリフ */
const MOOD_WORDS = [
  "優しい",
  "やさしい",
  "怒り",
  "怒",
  "喜ぶ",
  "喜び",
  "楽しい",
  "楽しそう",
  "嬉しい",
  "うれしい",
  "悲しい",
  "さびしい",
  "寂しい",
  "恥ずかしがり",
  "人見知り",
  "臆病",
  "おくびょう",
  "いたずら",
  "きまぐれ",
  "気まぐれ",
  "好奇心",
  "性格",
  "「",
  "」",
];

const repoAssets = fileURLToPath(new URL("../", import.meta.url));
export const defaultContentDir = join(repoAssets, "content");

/** 18 種の asset 名（D-124）。一覧は PLANETS から作る */
export const SPECIES_ASSETS: string[] = PLANETS.flatMap((p) =>
  p.motifs.map((m) => `creature-${p.prefix}-${m}`)
);
const TOTAL = SPECIES_ASSETS.length;

type Json = Record<string, unknown>;

const chars = (s: string) => [...s].length;

/**
 * 種の文言 3 ファイルを検査する。違反の配列を返す。
 * PNG の存在検査は e032_check の仕事なので見ない。
 */
export async function checkSpecies(contentDir: string): Promise<Violation[]> {
  const out: Violation[] = [];
  const seenNumbers = new Map<number, string>();
  const seenNames = new Map<string, string>();
  const seenAssets = new Map<string, string>();
  let expectedStart = 1;

  for (const planet of PLANETS) {
    const file = `species-${planet.prefix}.json`;
    const add = (rule: string, message: string) =>
      out.push({ path: file, rule, message });
    const start = expectedStart;
    expectedStart += planet.motifs.length;

    let value: unknown;
    try {
      value = JSON.parse(await Deno.readTextFile(join(contentDir, file)));
    } catch (error) {
      add(
        "file",
        error instanceof Deno.errors.NotFound
          ? "ファイルがありません"
          : `JSON を読めません: ${
            error instanceof Error ? error.message : String(error)
          }`,
      );
      continue;
    }
    if (!Array.isArray(value)) {
      add("file", "JSON 配列が必要です");
      continue;
    }
    if (value.length !== planet.motifs.length) {
      add(
        "count",
        `件数は ${planet.motifs.length} が必要です: ${value.length}`,
      );
    }

    const counts = [0, 0, 0];
    let lastRank = -1;
    let lastNumber = 0;
    value.forEach((item, index) => {
      const at = `[${index}]`;
      const addItem = (rule: string, message: string) =>
        add(rule, `${at} ${message}`);
      if (item === null || typeof item !== "object" || Array.isArray(item)) {
        addItem("keys", "オブジェクトが必要です");
        return;
      }
      const s = item as Json;
      const keys = Object.keys(s);
      const missing = KEYS.filter((k) => !keys.includes(k));
      const extra = keys.filter((k) => !KEYS.includes(k));
      if (missing.length) {
        addItem("keys", `キーがありません: ${missing.join(", ")}`);
      }
      if (extra.length) addItem("keys", `余計なキー: ${extra.join(", ")}`);
      for (const k of KEYS) {
        if (!(k in s)) continue;
        const ok = k === "number"
          ? typeof s[k] === "number" && Number.isInteger(s[k])
          : typeof s[k] === "string";
        if (!ok) {
          addItem(
            "keys",
            `${k} の型が違います（${
              k === "number" ? "整数" : "文字列"
            }が必要）`,
          );
        }
      }

      // number
      if (typeof s.number === "number") {
        const n = s.number;
        if (n < 1 || n > TOTAL) {
          addItem("number", `1〜${TOTAL} の範囲外です: ${n}`);
        }
        const prev = seenNumbers.get(n);
        if (prev) addItem("number", `${n} が ${prev} と重なっています`);
        else seenNumbers.set(n, `${file}${at}`);
        if (n <= lastNumber) {
          addItem("number", `number の昇順ではありません: ${n}`);
        }
        lastNumber = n;
        if (n !== start + index) {
          addItem(
            "number",
            `この位置の number は ${start + index} が必要です: ${n}`,
          );
        }
      }

      // rarity
      if (typeof s.rarity === "string") {
        const rank = RARITY_ORDER.indexOf(s.rarity);
        if (rank < 0) {
          addItem(
            "rarity",
            `common|rare|super_rare のいずれかが必要です: ${s.rarity}`,
          );
        } else {
          counts[rank]++;
          if (rank < lastRank) {
            addItem("rarity", "通常 → レア → 超レアの順ではありません");
          }
          lastRank = Math.max(lastRank, rank);
        }
      }

      // asset
      if (typeof s.asset === "string") {
        const want = `creature-${planet.prefix}-${planet.motifs[index]}`;
        if (!s.asset.startsWith(`creature-${planet.prefix}-`)) {
          addItem(
            "asset",
            `接頭辞が creature-${planet.prefix}- ではありません: ${s.asset}`,
          );
        } else if (s.asset !== want) {
          addItem(
            "asset",
            `この位置の asset は ${want} が必要です: ${s.asset}`,
          );
        }
        const prev = seenAssets.get(s.asset);
        if (prev) addItem("asset", `${s.asset} が ${prev} と重なっています`);
        else seenAssets.set(s.asset, `${file}${at}`);
      }

      // habitat
      if (typeof s.habitat === "string" && s.habitat !== planet.habitat) {
        addItem("habitat", `${planet.habitat} が必要です: ${s.habitat}`);
      }

      // size
      if (
        typeof s.size === "string" && !/^約 \d+(\.\d+)? (cm|m)$/.test(s.size)
      ) {
        addItem("size", `「約 N cm」「約 N m」の形が必要です: ${s.size}`);
      }

      // display_name
      if (typeof s.display_name === "string") {
        const name = s.display_name;
        const len = chars(name);
        if (!/^[ァ-ヶー]+$/.test(name) || len < 3 || len > 10) {
          addItem("display-name", `カタカナ 3〜10 文字が必要です: ${name}`);
        }
        const word = BANNED_NAME_WORDS.find((w) => name.includes(w));
        if (word) {
          addItem("display-name", `禁止語「${word}」を含みます: ${name}`);
        }
        const prev = seenNames.get(name);
        if (prev) {
          addItem("display-name", `${name} が ${prev} と重なっています`);
        } else seenNames.set(name, `${file}${at}`);
      }

      // description
      if (typeof s.description === "string") {
        const d = s.description;
        const len = chars(d);
        if (len < 40 || len > 80) {
          addItem("description", `40〜80 文字が必要です: ${len} 文字`);
        }
        const sentences = d.split("。");
        const tail = sentences.pop();
        if (tail !== "") {
          addItem("description", "文が「。」で終わっていません");
        } else {
          if (sentences.length > 2) {
            addItem(
              "description",
              `2 文以内が必要です: ${sentences.length} 文`,
            );
          }
          if (!sentences.every((x) => /(です|ます)$/.test(x))) {
            addItem("description", "文末は「です。」「ます。」が必要です");
          }
        }
        const std = STANDARD_NAMES.find((w) => d.includes(w));
        if (std) addItem("description", `標準和名「${std}」を書けません`);
        const mood = MOOD_WORDS.find((w) => d.includes(w));
        if (mood) {
          addItem(
            "description",
            `性格・感情・セリフを示す語「${mood}」を書けません`,
          );
        }
      }
    });

    const want = planet.rarities;
    if (counts.some((c, i) => c !== want[i])) {
      add(
        "rarity-count",
        `通常・レア・超レアの件数は ${want.join("・")} が必要です: ${
          counts.join("・")
        }`,
      );
    }
  }

  // 3 ファイルを通した番号の欠け
  for (let n = 1; n <= TOTAL; n++) {
    if (!seenNumbers.has(n) && out.every((v) => v.rule !== "file")) {
      out.push({
        path: "species-*.json",
        rule: "number",
        message: `number ${n} がありません`,
      });
    }
  }
  return out;
}

const USAGE = "Usage: species_check.ts [--content <dir>]";

if (import.meta.main) {
  try {
    const args = Deno.args;
    let content = defaultContentDir;
    for (let i = 0; i < args.length; i += 2) {
      const value = args[i + 1];
      if (!value || value.startsWith("--")) {
        console.error(USAGE);
        Deno.exit(2);
      }
      if (args[i] === "--content") content = value;
      else {
        console.error(USAGE);
        Deno.exit(2);
      }
    }
    const violations = await checkSpecies(content);
    for (const v of violations) console.log(ngLine(v));
    if (!violations.length) console.log(`PASS ${TOTAL}`);
    Deno.exit(violations.length ? 1 : 0);
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    Deno.exit(2);
  }
}
