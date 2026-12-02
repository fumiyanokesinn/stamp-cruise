import { deepStrictEqual as equal, ok } from "node:assert";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { checkE032, NAMES } from "./e032_check.ts";
import { encodePng } from "./lib/png.ts";

const cli = fileURLToPath(new URL("./e032_check.ts", import.meta.url));
const decoder = new TextDecoder();
const kinds = Object.keys(NAMES) as (keyof typeof NAMES)[];
const FRONT = [
  "aquaris-jellyfish",
  "bubbleleaf-clione",
  "bubbleleaf-comb-jelly",
  "bubbleleaf-siphonophore",
];
// repo の雛形に依存しない固定の文（検査の必須の語句＋向きの語）。repo の実物は acceptance 側が見る。
const BASE: Record<keyof typeof NAMES, string> = {
  creature:
    "実在の生物。自然な骨格・目・口・比率。キャラクター化しない。既存作品に似せない。グロテスク・リアルすぎる質感は避ける。発光は被写体の内側だけ。少しだけ不思議な適応を加える。被写体を 1 体だけ中央に置き、周囲に余白を取る。画像の中に文字・ロゴを入れない。",
  background:
    "深いネイビー〜群青。真っ黒にはしない。シアン。ゴールド。紫。柔らかい発光。場面・色味・明るさは上の 1 つだけに従い描く。画面の下 40% は落ち着いた明るさにする。画像の中に文字・ロゴを入れない。",
  planet:
    "ガラス玉のように光る球体。発光は球体の内側だけ。既存作品に似せない。リング・衛星・ハミー・生物を入れない。背景は透過にする。画像の中に文字・ロゴを入れない。",
};

type Fixture = {
  dir: string;
  prompts: string;
  progress: string;
  ledger: string;
};
type Sidecar = Record<string, unknown>;

let tinyPng: Uint8Array | undefined;

function direction(name: string): string {
  if (FRONT.includes(name)) return "正面を向き、上が頭";
  if (name === "aquaris-garden-eel") return "砂から体を出す";
  return "頭を右に向ける";
}

function sidecar(
  kind: string,
  name: string,
  templateId: string,
): Sidecar {
  return {
    kind,
    name,
    prompt: `${BASE[kind as keyof typeof BASE]}\n題材：${name}\n${
      kind === "creature" ? direction(name) : ""
    }`,
    template_id: templateId,
    model: "gpt-image-2.5-sunburst",
    size: kind === "background" ? "1184x2560" : "1024x1024",
    quality: "high",
    background: kind === "background" ? "opaque" : "transparent",
    references: ["docs/slides/slide-01.jpg"],
    created_at: "2026-12-02T00:00:00Z",
    cost_usd: 0.05,
    cost_source: "reported",
  };
}

async function build(
  tweak?: (f: Fixture) => Promise<void>,
): Promise<Fixture> {
  tinyPng ??= await encodePng(1, 1, new Uint8Array([255, 255, 255, 255]));
  const dir = await Deno.makeTempDir();
  const prompts = await Deno.makeTempDir(); // 雛形を書き換えるテスト用の置き場（検査は読まない）
  const rows: string[] = [];
  const ledger: string[] = [];
  let n = 0;
  for (const kind of kinds) {
    await Deno.mkdir(join(dir, `source/${kind}`), { recursive: true });
    await Deno.mkdir(join(dir, `export/${kind}`), { recursive: true });
    const id = kind === "planet"
      ? "planet-v1"
      : kind === "creature"
      ? "creature-v2"
      : "background-v2";
    for (const name of NAMES[kind]) {
      await Deno.writeFile(join(dir, `source/${kind}/${name}.png`), tinyPng);
      await Deno.writeFile(join(dir, `export/${kind}/${name}.png`), tinyPng);
      await Deno.writeTextFile(
        join(dir, `source/${kind}/${name}.json`),
        JSON.stringify(sidecar(kind, name, id)),
      );
      n++;
      const t = `2026-12-02T00:00:${String(n).padStart(2, "0")}Z`;
      rows.push(
        `| ${n} | c${n} | ${t} | ${kind}/${name} | 採用 | 0.3 | 0.05 |`,
      );
      for (
        const [state, usd] of [["reserved", 0.3], ["settled", 0.05]] as const
      ) {
        ledger.push(JSON.stringify({
          at: t,
          call: `c${n}`,
          service: "openai-image",
          usd,
          state,
          rc: state === "settled" ? 0 : null,
        }));
      }
    }
  }
  const f = {
    dir,
    prompts,
    progress: join(dir, "E-032.progress.md"),
    ledger: join(dir, "ai-ledger.jsonl"),
  };
  await Deno.writeTextFile(f.progress, progressText(rows));
  await Deno.writeTextFile(f.ledger, ledger.join("\n") + "\n");
  if (tweak) await tweak(f);
  return f;
}

function progressText(rows: string[]): string {
  return `# E-032 進捗

## 生成の記録
| # | call | 時刻 | 対象 | 採否 | reserved usd | settled usd |
|---|---|---|---|---|---|---|
${rows.join("\n")}

## 次の節
| x | y |
`;
}

async function run(tweak?: (f: Fixture) => Promise<void>, withProgress = true) {
  const f = await build(tweak);
  try {
    const result = await checkE032({
      assets: f.dir,
      ...(withProgress ? { progress: f.progress, ledger: f.ledger } : {}),
    });
    return { ...result, f };
  } finally {
    await Deno.remove(f.dir, { recursive: true });
    await Deno.remove(f.prompts, { recursive: true });
  }
}

const rulesOf = (v: { rule: string }[]) => [...new Set(v.map((x) => x.rule))];

async function editSidecar(
  f: Fixture,
  target: string,
  fn: (s: Sidecar) => void,
) {
  const path = join(f.dir, `source/${target}.json`);
  const s = JSON.parse(await Deno.readTextFile(path));
  fn(s);
  await Deno.writeTextFile(path, JSON.stringify(s));
}

async function expectRule(
  tweak: (f: Fixture) => Promise<void>,
  rule: string,
  pathPart?: string,
) {
  const r = await run(tweak);
  ok(
    r.violations.some((v) =>
      v.rule === rule && (!pathPart || v.path.includes(pathPart))
    ),
    `${rule} が出ない: ${JSON.stringify(r.violations)}`,
  );
  return r;
}

Deno.test("fixture（26 名・台帳・表）は PASS", async () => {
  const r = await run();
  equal(r.violations, []);
  ok(r.info.some((l) => l.includes("file-set files=78/78")));
  ok(r.info.some((l) => l.includes("adopted=26/26")));
});

Deno.test("--progress なしでは条件 3 を見ない", async () => {
  const r = await run(async (f) => {
    await Deno.writeTextFile(f.progress, "壊れている");
  }, false);
  equal(r.violations, []);
});

Deno.test("file-set: 欠落・余計・非ファイル", async () => {
  await expectRule(
    (f) => Deno.remove(join(f.dir, "export/creature/aquaris-fish.png")),
    "file-set",
    "export/creature/aquaris-fish.png",
  );
  await expectRule(
    (f) => Deno.remove(join(f.dir, "source/planet/aquaris.json")),
    "file-set",
    "source/planet/aquaris.json",
  );
  await expectRule(
    (f) => Deno.writeTextFile(join(f.dir, "source/background/extra.png"), "x"),
    "file-set",
    "extra.png",
  );
  await expectRule(
    (f) =>
      Deno.writeTextFile(
        join(f.dir, "export/creature/aquaris-fish.json"),
        "{}",
      ),
    "file-set",
    "aquaris-fish.json",
  );
});

Deno.test("file-set: trial-・hammy・.DS_Store は無視", async () => {
  const r = await run(async (f) => {
    await Deno.writeTextFile(join(f.dir, "source/creature/trial-a.png"), "x");
    await Deno.writeTextFile(join(f.dir, "source/creature/trial-a.json"), "x");
    await Deno.writeTextFile(join(f.dir, "export/background/trial-b.png"), "x");
    await Deno.writeTextFile(join(f.dir, "source/planet/.DS_Store"), "x");
    await Deno.mkdir(join(f.dir, "source/hammy"));
    await Deno.writeTextFile(join(f.dir, "source/hammy/anything.txt"), "x");
    await Deno.mkdir(join(f.dir, "export/hammy"));
    await Deno.writeTextFile(join(f.dir, "export/hammy/nod.png"), "x");
  });
  equal(r.violations, []);
});

Deno.test("sidecar-keys: キー欠落・余計・JSON 破損", async () => {
  await expectRule(
    (f) => editSidecar(f, "creature/aquaris-fish", (s) => delete s.cost_usd),
    "sidecar-keys",
    "aquaris-fish",
  );
  await expectRule(
    (f) => editSidecar(f, "planet/aquaris", (s) => s.extra = 1),
    "sidecar-keys",
    "planet/aquaris",
  );
  await expectRule(
    (f) =>
      Deno.writeTextFile(join(f.dir, "source/background/lounge.json"), "{"),
    "sidecar-keys",
    "lounge",
  );
});

Deno.test("sidecar-value: 各値の違反", async () => {
  const cases: [string, (s: Sidecar) => void][] = [
    ["creature/aquaris-fish", (s) => s.size = "1024x1536"],
    ["creature/aquaris-ray", (s) => s.background = "opaque"],
    ["background/space", (s) => s.size = "1024x1024"],
    ["background/space", (s) => s.background = "transparent"],
    ["planet/sangorum", (s) => s.kind = "creature"],
    ["planet/sangorum", (s) => s.name = "other"],
    ["creature/sangorum-crab", (s) => s.cost_usd = -1],
    ["creature/sangorum-crab", (s) => s.cost_usd = "0.1"],
    ["creature/sangorum-crab", (s) => s.cost_source = "guess"],
    ["creature/sangorum-crab", (s) => s.created_at = "昨日"],
    ["creature/sangorum-crab", (s) => s.created_at = "2026-12-02"],
    ["creature/sangorum-crab", (s) => s.references = "a.png"],
    ["creature/sangorum-crab", (s) => s.references = ["/etc/passwd"]],
    ["creature/sangorum-crab", (s) => s.references = ["../x.png"]],
  ];
  for (const [target, fn] of cases) {
    await expectRule(
      (f) => editSidecar(f, target, fn),
      "sidecar-value",
      target,
    );
  }
});

Deno.test("sidecar-template: 混在・v1・planet-v1 以外・kind 違い", async () => {
  const mixed = await expectRule(
    (f) =>
      editSidecar(
        f,
        "creature/aquaris-fish",
        (s) => s.template_id = "creature-v3",
      ),
    "sidecar-template",
    "source/creature",
  );
  ok(mixed.violations.some((v) => v.message.includes("混在")));
  await expectRule(
    async (f) => {
      for (const n of NAMES.creature) {
        await editSidecar(
          f,
          `creature/${n}`,
          (s) => s.template_id = "creature-v1",
        );
      }
    },
    "sidecar-template",
    "aquaris-fish",
  );
  await expectRule(
    (f) => editSidecar(f, "planet/aquaris", (s) => s.template_id = "planet-v2"),
    "sidecar-template",
    "planet/aquaris",
  );
  await expectRule(
    (f) =>
      editSidecar(f, "background/lounge", (s) => s.template_id = "creature-v2"),
    "sidecar-template",
    "background/lounge",
  );
});

Deno.test("sidecar-template: v3 は全員そろえば PASS（n ≥ 2）", async () => {
  const r = await run(async (f) => {
    for (const n of NAMES.background) {
      await editSidecar(
        f,
        `background/${n}`,
        (s) => s.template_id = "background-v3",
      );
    }
  });
  equal(r.violations, []);
});

Deno.test("sidecar-prompt: 雛形行・必須語・向きの欠落", async () => {
  const must = "自然な骨格・目・口・比率";
  const r1 = await expectRule(
    (f) =>
      editSidecar(f, "creature/aquaris-fish", (s) => {
        s.prompt = (s.prompt as string).replace(must, "");
      }),
    "sidecar-prompt",
    "aquaris-fish",
  );
  ok(r1.violations.some((v) => v.message.includes(must)));
  await expectRule(
    (f) =>
      editSidecar(f, "creature/aquaris-ray", (s) => {
        s.prompt = (s.prompt as string).replace("発光は被写体の内側だけ", "");
      }),
    "sidecar-prompt",
    "aquaris-ray",
  );
  await expectRule(
    (f) =>
      editSidecar(f, "background/space", (s) => {
        s.prompt = (s.prompt as string).replace(
          "画像の中に文字・ロゴを入れない",
          "",
        );
      }),
    "sidecar-prompt",
    "background/space",
  );
  await expectRule(
    (f) =>
      editSidecar(f, "planet/aquaris", (s) => {
        s.prompt = (s.prompt as string).replace(
          "ガラス玉",
          "",
        );
      }),
    "sidecar-prompt",
    "planet/aquaris",
  );
  // 向き
  const dirCases: [string, string][] = [
    ["aquaris-fish", "頭を右"],
    ["aquaris-jellyfish", "正面"],
    ["bubbleleaf-clione", "上が頭"],
    ["bubbleleaf-comb-jelly", "正面"],
    ["bubbleleaf-siphonophore", "上が頭"],
    ["aquaris-garden-eel", "砂から体を出"],
  ];
  for (const [name, word] of dirCases) {
    const r = await expectRule(
      (f) =>
        editSidecar(f, `creature/${name}`, (s) => {
          s.prompt = (s.prompt as string).replace(word, "");
        }),
      "sidecar-prompt",
      name,
    );
    ok(r.violations.some((v) => v.message.includes(word)));
  }
});

Deno.test("sidecar-prompt: 雛形ファイルを読まない（雛形を書き換えても結果が同じ）", async () => {
  const f = await build();
  try {
    const opts = { assets: f.dir, progress: f.progress, ledger: f.ledger };
    const before = await checkE032(opts);
    equal(before.violations, []);
    // creature.txt に 1 文足して id を creature-v3 にした版。sidecar は creature-v2 のまま。
    const tpl = `id: creature-v3\n---\n${BASE.creature}\n新しく足した 1 文。\n`;
    await Deno.writeTextFile(join(f.prompts, "creature.txt"), tpl);
    const withPrompts = { ...opts, prompts: f.prompts } as typeof opts;
    const after = await checkE032(withPrompts);
    equal(after.violations, []);
    equal(after.info, before.info);
    const id = JSON.parse(
      await Deno.readTextFile(join(f.dir, "source/creature/aquaris-fish.json")),
    ).template_id;
    equal(id, "creature-v2");
  } finally {
    await Deno.remove(f.dir, { recursive: true });
    await Deno.remove(f.prompts, { recursive: true });
  }
});

Deno.test("file-set: 3 kind 以外の kind フォルダ（decoration）は見ない", async () => {
  const r = await run(async (f) => {
    await Deno.mkdir(join(f.dir, "source/decoration"));
    await Deno.writeTextFile(join(f.dir, "source/decoration/a.png"), "x");
    await Deno.mkdir(join(f.dir, "export/decoration"));
    await Deno.writeTextFile(join(f.dir, "export/decoration/a.png"), "x");
  });
  equal(r.violations, []);
});

Deno.test("file-set: 3 kind の置き場の余計な PNG は NG", async () => {
  for (const dir of ["source/creature", "export/planet", "export/background"]) {
    await expectRule(
      (f) => Deno.writeTextFile(join(f.dir, `${dir}/extra.png`), "x"),
      "file-set",
      `${dir}/extra.png`,
    );
  }
});

Deno.test("progress-ledger: 台帳から reserved の行を消すと NG", async () => {
  const r = await expectRule(
    async (f) => {
      const l = (await Deno.readTextFile(f.ledger)).trim().split("\n").filter(
        (x) => !(x.includes('"c7"') && x.includes('"reserved"')),
      );
      await Deno.writeTextFile(f.ledger, l.join("\n") + "\n");
    },
    "progress-ledger",
    "call c7",
  );
  ok(r.violations.some((v) => v.message.includes("reserved がありません")));
});

Deno.test("progress-rows: 行数超過・採用の過不足・列違い・節なし", async () => {
  await expectRule(async (f) => {
    const extra = Array.from(
      { length: 75 },
      (_, i) =>
        `| ${
          100 + i
        } | x${i} | 2026-12-02T00:00:00Z | creature/aquaris-fish | 不採用 | 0.3 | 0.05 |`,
    );
    const text = await Deno.readTextFile(f.progress);
    await Deno.writeTextFile(
      f.progress,
      text.replace("\n## 次の節", `${extra.join("\n")}\n\n## 次の節`),
    );
  }, "progress-rows");
  const dup = await expectRule(async (f) => {
    const text = await Deno.readTextFile(f.progress);
    await Deno.writeTextFile(
      f.progress,
      text.replace(
        "\n\n## 次の節",
        "\n| 27 | c27 | 2026-12-02T00:00:00Z | planet/aquaris | 採用 | 0.3 | 0.05 |\n\n## 次の節",
      ),
    );
  }, "progress-rows");
  ok(dup.violations.some((v) => v.message.includes("planet/aquaris の採用")));
  await expectRule(async (f) => {
    const text = await Deno.readTextFile(f.progress);
    await Deno.writeTextFile(
      f.progress,
      text.replace("| call |", "| コール |"),
    );
  }, "progress-rows");
  await expectRule(
    (f) => Deno.writeTextFile(f.progress, "# 空\n"),
    "progress-rows",
  );
  await expectRule(async (f) => {
    const text = await Deno.readTextFile(f.progress);
    await Deno.writeTextFile(
      f.progress,
      text.replace("creature/aquaris-fish", "creature/unknown"),
    );
  }, "progress-rows");
});

Deno.test("progress-ledger: 台帳に無い call・金額・時刻・service・rc の不一致", async () => {
  const ledgerLines = async (f: Fixture) =>
    (await Deno.readTextFile(f.ledger)).trim().split("\n");
  await expectRule(
    async (f) => {
      const l = (await ledgerLines(f)).filter((x) => !x.includes('"c1"'));
      await Deno.writeTextFile(f.ledger, l.join("\n"));
    },
    "progress-ledger",
    "call c1",
  );
  await expectRule(
    async (f) => {
      const l = (await ledgerLines(f)).map((x) =>
        x.includes('"c2"') && x.includes('"settled"')
          ? x.replace('"usd":0.05', '"usd":0.07')
          : x
      );
      await Deno.writeTextFile(f.ledger, l.join("\n"));
    },
    "progress-ledger",
    "call c2",
  );
  await expectRule(
    async (f) => {
      const l = (await ledgerLines(f)).map((x) =>
        x.includes('"c3"') ? x.replace("openai-image", "other") : x
      );
      await Deno.writeTextFile(f.ledger, l.join("\n"));
    },
    "progress-ledger",
    "call c3",
  );
  await expectRule(
    async (f) => {
      const l = (await ledgerLines(f)).map((x) =>
        x.includes('"c4"') && x.includes('"settled"')
          ? x.replace('"rc":0', '"rc":1')
          : x
      );
      await Deno.writeTextFile(f.ledger, l.join("\n"));
    },
    "progress-ledger",
    "call c4",
  );
  const t = await expectRule(
    async (f) => {
      const l = (await ledgerLines(f)).map((x) =>
        x.includes('"c5"')
          ? x.replace(/"at":"[^"]*"/, '"at":"2026-01-01T00:00:00Z"')
          : x
      );
      await Deno.writeTextFile(f.ledger, l.join("\n"));
    },
    "progress-ledger",
    "call c5",
  );
  ok(t.violations.some((v) => v.message.includes("時刻")));
});

Deno.test("progress-cost: 採用行の settled と sidecar cost_usd の不一致", async () => {
  const r = await expectRule(
    (f) => editSidecar(f, "planet/bubbleleaf", (s) => s.cost_usd = 0.06),
    "progress-cost",
    "planet/bubbleleaf",
  );
  equal(rulesOf(r.violations), ["progress-cost"]);
});

Deno.test("CLI: PASS は 0、違反は 1、使い方の誤りは 2", async () => {
  const f = await build();
  try {
    const exec = async (...args: string[]) => {
      const out = await new Deno.Command(Deno.execPath(), {
        args: ["run", "--no-config", "--no-lock", "--allow-all", cli, ...args],
        stdout: "piped",
        stderr: "piped",
      }).output();
      return {
        code: out.code,
        stdout: decoder.decode(out.stdout),
        stderr: decoder.decode(out.stderr),
      };
    };
    const pr: string[] = [];
    const pass = await exec("--assets", f.dir, ...pr);
    equal(pass.code, 0, pass.stdout + pass.stderr);
    equal(pass.stdout.trim().split("\n").at(-1), "PASS 26");
    ok(pass.stdout.includes("progress 未検査（--progress と --ledger なし）"));
    const withProgress = await exec(
      "--assets",
      f.dir,
      ...pr,
      "--progress",
      f.progress,
      "--ledger",
      f.ledger,
    );
    equal(withProgress.code, 0, withProgress.stdout);
    equal(withProgress.stdout.trim().split("\n").at(-1), "PASS 26");
    ok(!withProgress.stdout.includes("未検査"));
    await Deno.writeTextFile(f.ledger, "");
    const ledgerNg = await exec(
      "--assets",
      f.dir,
      ...pr,
      "--progress",
      f.progress,
      "--ledger",
      f.ledger,
    );
    equal(ledgerNg.code, 1);
    ok(ledgerNg.stdout.includes("progress-ledger"));
    equal((await exec("--bogus", "x")).code, 2);
    equal((await exec("--progress", f.progress)).code, 2);
    equal((await exec("--assets", join(f.dir, "nowhere"))).code, 2);
    const empty = await Deno.makeTempDir();
    const bad = await exec("--assets", empty);
    equal(bad.code, 1);
    ok(bad.stdout.includes("NG source/creature/aquaris-fish.png file-set"));
    await Deno.remove(empty, { recursive: true });
  } finally {
    await Deno.remove(f.dir, { recursive: true });
    await Deno.remove(f.prompts, { recursive: true });
  }
});

Deno.test("sidecar-prompt: 頭を右 は括弧つきの言い方も通り、頭を左は NG", async () => {
  const ok4 = [
    "頭（前）を右に向ける",
    "頭（顔）を右に向け",
    "貝の口の側（頭）を右に",
    "頭（浮き袋の前）を右に向ける",
  ];
  for (const phrase of ok4) {
    const r = await run((f) =>
      editSidecar(f, "creature/aquaris-fish", (s) => {
        s.prompt = (s.prompt as string).replace("頭を右", phrase);
      })
    );
    equal(r.violations, [], phrase);
  }
  const r = await expectRule(
    (f) =>
      editSidecar(f, "creature/aquaris-fish", (s) => {
        s.prompt = (s.prompt as string).replace("頭を右", "頭を左");
      }),
    "sidecar-prompt",
    "aquaris-fish",
  );
  ok(r.violations.some((v) => v.message.includes("頭を右")));
});

Deno.test("progress-rows: 同じ call を複数行に書くと NG", async () => {
  const r = await expectRule(async (f) => {
    const text = await Deno.readTextFile(f.progress);
    await Deno.writeTextFile(
      f.progress,
      text.replace(
        "\n\n## 次の節",
        "\n| 27 | c1 | 2026-12-02T00:00:01Z | creature/aquaris-fish | 不採用 | 0.3 | 0.05 |\n\n## 次の節",
      ),
    );
  }, "progress-rows");
  ok(r.violations.some((v) => v.message.includes("call c1 が複数行")));
});

Deno.test("progress 未検査の行は --progress なしでだけ出る", async () => {
  const without = await run(undefined, false);
  ok(without.info.includes("progress 未検査（--progress と --ledger なし）"));
  const withP = await run();
  ok(!withP.info.some((l) => l.includes("未検査")));
});

Deno.test("progress-rows: ちょうど 100 行（26 採用＋74 不採用）は PASS", async () => {
  const r = await run(async (f) => {
    const rows: string[] = [];
    const ledger: string[] = [];
    for (let i = 0; i < 74; i++) {
      const t = "2026-12-02T01:00:00Z";
      rows.push(
        `| ${
          100 + i
        } | x${i} | ${t} | creature/aquaris-fish | 不採用 | 0.3 | 0.05 |`,
      );
      for (
        const [state, usd] of [["reserved", 0.3], ["settled", 0.05]] as const
      ) {
        ledger.push(JSON.stringify({
          at: t,
          call: `x${i}`,
          service: "openai-image",
          usd,
          state,
          rc: state === "settled" ? 0 : null,
        }));
      }
    }
    const text = await Deno.readTextFile(f.progress);
    await Deno.writeTextFile(
      f.progress,
      text.replace("\n\n## 次の節", `\n${rows.join("\n")}\n\n## 次の節`),
    );
    const old = await Deno.readTextFile(f.ledger);
    await Deno.writeTextFile(f.ledger, old + ledger.join("\n") + "\n");
  });
  equal(r.violations, []);
  ok(r.info.some((l) => l.includes("rows=100 (limit 100)")));
});

Deno.test("sidecar-prompt: 1 枚 1 場面などの必須の語句の欠落は NG", async () => {
  const cases: [string, string][] = [
    ["background/space", "場面・色味・明るさは上の 1 つだけに従い"],
    ["planet/aquaris", "リング・衛星・ハミー・生物を入れない"],
    ["planet/aquaris", "背景は透過にする"],
    ["planet/aquaris", "既存作品に似せない"],
  ];
  for (const [target, word] of cases) {
    const r = await expectRule(
      (f) =>
        editSidecar(f, target, (s) => {
          s.prompt = (s.prompt as string).replace(word, "");
        }),
      "sidecar-prompt",
      target,
    ).catch((e) => {
      throw new Error(`${target} ${word}: ${e.message}`);
    });
    ok(r.violations.some((v) => v.message.includes(word)));
  }
});

// 受入条件 2 の根拠に合わせた固定リスト（e032_check.ts の MUST は import しない）
const REQUIRED: Record<keyof typeof NAMES, string[]> = {
  creature: [
    // E-030 条件 10
    "実在の生物",
    "自然な骨格・目・口・比率",
    "キャラクター化しない",
    "既存作品に似せない",
    "グロテスク",
    "リアルすぎる質感",
    "避ける",
    // D-065
    "発光は被写体の内側だけ",
    // D-124
    "不思議な適応",
    "1 体だけ中央に置き",
    "余白を取る",
    "画像の中に文字・ロゴを入れない",
  ],
  background: [
    "深いネイビー〜群青",
    "真っ黒にはしない",
    "シアン",
    "ゴールド",
    "紫",
    "柔らかい発光",
    // D-065
    "場面・色味・明るさは上の 1 つだけに従い",
    // D-124
    "下 40%",
    "画像の中に文字・ロゴを入れない",
  ],
  planet: [
    "ガラス玉",
    "発光は球体の内側だけ",
    "既存作品に似せない",
    "リング・衛星・ハミー・生物を入れない",
    "背景は透過にする",
    "画像の中に文字・ロゴを入れない",
  ],
};

Deno.test("sidecar-prompt: 必ず検査される語句は、消すと NG になり message に入る", async () => {
  for (const kind of Object.keys(REQUIRED) as (keyof typeof REQUIRED)[]) {
    const target = `${kind}/${NAMES[kind][0]}`;
    for (const word of REQUIRED[kind]) {
      const r = await expectRule(
        (f) =>
          editSidecar(f, target, (s) => {
            const before = s.prompt as string;
            s.prompt = before.replaceAll(word, "");
            ok(before !== s.prompt, `fixture の prompt に「${word}」が無い`);
          }),
        "sidecar-prompt",
        target,
      ).catch((e) => {
        throw new Error(`${target} 「${word}」: ${e.message}`);
      });
      ok(
        r.violations.some((v) =>
          v.rule === "sidecar-prompt" && v.message.includes(`「${word}」`)
        ),
        `${target} 「${word}」`,
      );
    }
  }
});
