import { deepStrictEqual as equal, ok } from "node:assert";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { NAMES } from "./e032_check.ts";
import { checkSpecies, SPECIES_ASSETS } from "./species_check.ts";

const realContent = fileURLToPath(new URL("../content", import.meta.url));
const cli = fileURLToPath(new URL("./species_check.ts", import.meta.url));
const PREFIXES = ["aquaris", "sangorum", "bubbleleaf"];

type Item = Record<string, unknown>;
type Data = Record<string, Item[]>;

async function loadReal(): Promise<Data> {
  const data: Data = {};
  for (const p of PREFIXES) {
    data[p] = JSON.parse(
      await Deno.readTextFile(join(realContent, `species-${p}.json`)),
    );
  }
  return data;
}

/** 本物のデータを mutate で壊して一時ディレクトリに書き、違反の rule 一覧を返す */
async function broken(mutate: (d: Data) => void): Promise<string[]> {
  const data = await loadReal();
  mutate(data);
  const dir = await Deno.makeTempDir();
  try {
    for (const p of PREFIXES) {
      await Deno.writeTextFile(
        join(dir, `species-${p}.json`),
        JSON.stringify(data[p]),
      );
    }
    return (await checkSpecies(dir)).map((v) => v.rule);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
}

async function expectRule(rule: string, mutate: (d: Data) => void) {
  const rules = await broken(mutate);
  ok(rules.includes(rule), `${rule} が出るはず: ${rules.join(",")}`);
}

Deno.test("本物の 3 ファイルは違反なし", async () => {
  equal(await checkSpecies(realContent), []);
});

Deno.test("本物のデータ: 18 種・number 1〜18・文言の長さ", async () => {
  const data = await loadReal();
  const all = PREFIXES.flatMap((p) => data[p]);
  equal(all.length, 18);
  equal(all.map((s) => s.number), Array.from({ length: 18 }, (_, i) => i + 1));
  equal(new Set(all.map((s) => s.display_name)).size, 18);
  for (const s of all) {
    const name = [...(s.display_name as string)].length;
    const desc = [...(s.description as string)].length;
    ok(
      name >= 3 && name <= 10 && /^[ァ-ヶー]+$/.test(s.display_name as string),
    );
    ok(desc >= 40 && desc <= 80);
  }
  const counts = PREFIXES.map((p) => {
    const c = { common: 0, rare: 0, super_rare: 0 } as Record<string, number>;
    for (const s of data[p]) c[s.rarity as string]++;
    return [c.common, c.rare, c.super_rare];
  });
  equal(counts, [[3, 1, 1], [4, 1, 1], [4, 2, 1]]);
});

Deno.test("file: ファイルなし・JSON 不正・配列でない", async () => {
  const dir = await Deno.makeTempDir();
  try {
    equal((await checkSpecies(dir)).map((v) => v.rule), [
      "file",
      "file",
      "file",
    ]);
    await Deno.writeTextFile(join(dir, "species-aquaris.json"), "{");
    await Deno.writeTextFile(join(dir, "species-sangorum.json"), "{}");
    const v = await checkSpecies(dir);
    equal(v.filter((x) => x.rule === "file").length, 3);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
});

Deno.test("keys: 余計なキー・欠け・型", async () => {
  await expectRule("keys", (d) => d.aquaris[0].extra = "x");
  await expectRule("keys", (d) => delete d.aquaris[0].size);
  await expectRule("keys", (d) => d.aquaris[0].number = "1");
  await expectRule("keys", (d) => d.aquaris[0].description = 5);
});

Deno.test("count: 件数", async () => {
  await expectRule("count", (d) => d.aquaris.pop());
});

Deno.test("number: 範囲外・重複・順序・欠け", async () => {
  await expectRule("number", (d) => d.bubbleleaf[6].number = 19);
  await expectRule("number", (d) => d.sangorum[0].number = 1);
  await expectRule("number", (d) => {
    const [a, b] = [d.aquaris[0], d.aquaris[1]];
    d.aquaris[0] = b;
    d.aquaris[1] = a;
  });
  await expectRule("number", (d) => d.sangorum[0].number = 7);
});

Deno.test("rarity: 値・順序・内訳", async () => {
  await expectRule("rarity", (d) => d.aquaris[0].rarity = "epic");
  await expectRule("rarity", (d) => {
    d.aquaris[0].rarity = "rare";
    d.aquaris[3].rarity = "common";
  });
  await expectRule(
    "rarity-count",
    (d) => d.bubbleleaf[4].rarity = "super_rare",
  );
});

Deno.test("asset: 接頭辞・名前・重複", async () => {
  await expectRule(
    "asset",
    (d) => d.aquaris[0].asset = "creature-sangorum-fish",
  );
  await expectRule(
    "asset",
    (d) => d.aquaris[0].asset = "creature-aquaris-tuna",
  );
  await expectRule("asset", (d) => d.aquaris[1].asset = d.aquaris[0].asset);
});

Deno.test("habitat: 惑星と違う値", async () => {
  await expectRule("habitat", (d) => d.sangorum[0].habitat = "アクアリス浅海");
});

Deno.test("size: 形式", async () => {
  await expectRule("size", (d) => d.aquaris[0].size = "6cm");
  await expectRule("size", (d) => d.aquaris[0].size = "約 六 cm");
});

Deno.test("display-name: 文字種・長さ・重複・禁止語", async () => {
  await expectRule(
    "display-name",
    (d) => d.aquaris[0].display_name = "ミルfin",
  );
  await expectRule("display-name", (d) => d.aquaris[0].display_name = "ミル");
  await expectRule(
    "display-name",
    (d) => d.aquaris[0].display_name = "ミルフィンミルフィンミ",
  );
  await expectRule(
    "display-name",
    (d) => d.aquaris[1].display_name = d.aquaris[0].display_name,
  );
  for (
    const w of ["ミルクラゲ", "ミルエビ", "ミルカニ", "ミルガイ", "ミルエボシ"]
  ) {
    await expectRule("display-name", (d) => d.aquaris[0].display_name = w);
  }
});

Deno.test("description: 長さ・文末・文数・標準和名・性格感情", async () => {
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = "短いです。",
  );
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = "あ".repeat(81) + "です。",
  );
  const base =
    "銀青色の体に、細く光るシアンの筋が一本通っています。泳ぐたびに、筋が水中でちらちらと瞬きます";
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = base + "。です",
  );
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = base + "よ。",
  );
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = base + "。さらに光ります。",
  );
  await expectRule(
    "description",
    (d) =>
      d.aquaris[1].description =
        "淡いシアン色の傘をもつミズクラゲです。傘のふちはやわらかく、ゆっくりと光りながら水中を漂います。",
  );
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = base + "。優しい性格です。",
  );
  await expectRule(
    "description",
    (d) => d.aquaris[0].description = base + "。「こんにちは」と言います。",
  );
});

Deno.test("CLI: 終了コード 0 / 1 / 2", async () => {
  const run = async (args: string[]) => {
    const r = await new Deno.Command(Deno.execPath(), {
      args: ["run", "--no-config", "--no-lock", "--allow-read", cli, ...args],
      stdout: "piped",
      stderr: "piped",
    }).output();
    return { code: r.code, out: new TextDecoder().decode(r.stdout) };
  };
  equal((await run([])).code, 0);
  equal((await run(["--content", realContent])).code, 0);
  equal((await run(["--bogus", "x"])).code, 2);
  equal((await run(["--content"])).code, 2);
  const dir = await Deno.makeTempDir();
  try {
    const r = await run(["--content", dir]);
    equal(r.code, 1);
    ok(/^NG species-aquaris\.json file /m.test(r.out));
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
});

Deno.test("種ごとの割り当て: clione が通常・comb-jelly がレア（spec 05）", async () => {
  const data = await loadReal();
  const by = (m: string) =>
    data.bubbleleaf.find((s) => s.asset === `creature-bubbleleaf-${m}`)!;
  equal(
    [
      ["pufferfish", 12, "common"],
      ["flyingfish", 13, "common"],
      ["clione", 14, "common"],
      ["shell", 15, "common"],
      ["comb-jelly", 16, "rare"],
      ["man-o-war", 17, "rare"],
      ["siphonophore", 18, "super_rare"],
    ],
    [
      "pufferfish",
      "flyingfish",
      "clione",
      "shell",
      "comb-jelly",
      "man-o-war",
      "siphonophore",
    ]
      .map((m) => [m, by(m).number, by(m).rarity]),
  );
  // 逆の割り当て（clione がレア、comb-jelly が通常）。件数・順序は正しいまま asset だけ入れ替える
  await expectRule("asset", (d) => {
    const a = d.bubbleleaf[2].asset;
    d.bubbleleaf[2].asset = d.bubbleleaf[4].asset;
    d.bubbleleaf[4].asset = a;
  });
  // 旧割り当て（comb-jelly 15 通常・clione 16 レア）をそのまま書いても NG
  await expectRule("asset", (d) => {
    const [pf, ff, cl, sh, cj, mw, sp] = d.bubbleleaf;
    d.bubbleleaf = [pf, ff, sh, cj, cl, mw, sp];
    d.bubbleleaf.forEach((s, i) => s.number = 12 + i);
    d.bubbleleaf.forEach((s, i) =>
      s.rarity = i < 4 ? "common" : i < 6 ? "rare" : "super_rare"
    );
  });
});

Deno.test("asset 一覧は e032_check の NAMES.creature と同じ集合", () => {
  equal(
    [...SPECIES_ASSETS].sort(),
    NAMES.creature.map((n) => `creature-${n}`).sort(),
  );
});

Deno.test("境界: display_name 3・10 文字は通り 2・11 文字は落ちる", async () => {
  for (const len of [3, 10]) {
    equal(
      await broken((d) => d.aquaris[0].display_name = "ミ".repeat(len)),
      [],
    );
  }
  for (const len of [2, 11]) {
    await expectRule(
      "display-name",
      (d) => d.aquaris[0].display_name = "ミ".repeat(len),
    );
  }
});

Deno.test("境界: description 40・80 文字は通り 39・81 文字は落ちる", async () => {
  const desc = (len: number) => "あ".repeat(len - 5) + "あります。";
  for (const len of [40, 80]) {
    equal(await broken((d) => d.aquaris[0].description = desc(len)), []);
  }
  for (const len of [39, 81]) {
    await expectRule(
      "description",
      (d) => d.aquaris[0].description = desc(len),
    );
  }
});

// D-124 (6)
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

Deno.test("禁止語 18 個は 1 語ずつ display_name の違反になる", async () => {
  equal(BANNED_NAME_WORDS.length, 18);
  for (const w of BANNED_NAME_WORDS) {
    await expectRule(
      "display-name",
      (d) => d.aquaris[0].display_name = `ミル${w}ン`,
    );
  }
});

Deno.test("標準和名 13 個は 1 語ずつ description の違反になる", async () => {
  equal(STANDARD_NAMES.length, 13);
  for (const w of STANDARD_NAMES) {
    await expectRule("description", (d) => {
      d.aquaris[0].description =
        `銀青色の体に細く光る筋が通る${w}です。泳ぐたびに筋が水中でちらちらと瞬きます。`;
    });
  }
});
