import { deepStrictEqual as equal, ok } from "node:assert";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { checkHammy, NAMES, Options } from "./hammy_check.ts";
import { encodePng } from "./lib/png.ts";

const cli = fileURLToPath(new URL("./hammy_check.ts", import.meta.url));
const repoTemplate = fileURLToPath(
  new URL("../prompts/hammy.txt", import.meta.url),
);
const W = 1024;
const H = 1536;
const decoder = new TextDecoder();

/** 不透明の矩形（y が top〜bottom の全幅の中央 100px）だけを持つ画像 */
const pngCache = new Map<string, Uint8Array>();
async function image(top: number, bottom: number): Promise<Uint8Array> {
  const key = `${top}:${bottom}`;
  const cached = pngCache.get(key);
  if (cached) return cached;
  const rgba = new Uint8Array(W * H * 4);
  for (let y = top; y <= bottom; y++) {
    for (let x = 400; x < 500; x++) {
      const i = (y * W + x) * 4;
      rgba[i] = 255;
      rgba[i + 1] = 255;
      rgba[i + 2] = 255;
      rgba[i + 3] = 255;
    }
  }
  const data = await encodePng(W, H, rgba);
  pngCache.set(key, data);
  return data;
}

async function templateLines(): Promise<string[]> {
  const lines = (await Deno.readTextFile(repoTemplate)).split("\n");
  return lines.slice(lines.indexOf("---") + 1).filter((l) =>
    l.trim() && !l.includes("{{subject}}")
  );
}

type Sidecar = Record<string, unknown>;

async function sidecar(name: string): Promise<Sidecar> {
  return {
    kind: "hammy",
    name,
    prompt: `${(await templateLines()).join("\n")}\nポーズ：${name} のポーズ`,
    template_id: "hammy-v1",
    model: "gpt-image-2.5-sunburst",
    size: "1024x1536",
    quality: "high",
    background: "transparent",
    references: name === "sit-tablet"
      ? ["docs/slides/slide-01.jpg"]
      : ["assets/source/hammy/sit-tablet.png"],
    created_at: "2026-12-02T00:00:00Z",
    cost_usd: 0.05,
    cost_source: "reported",
  };
}

type Fixture = {
  dir: string;
  progress: string;
  ledger: string;
};

const REACTION_RECT: Record<string, [number, number]> = {
  nod: [200, 1400],
  clap: [200, 1400],
  cheer: [200, 1400],
};

async function build(
  tweak?: (f: Fixture) => Promise<void>,
  rects: Record<string, [number, number]> = REACTION_RECT,
): Promise<Fixture> {
  const dir = await Deno.makeTempDir();
  await Deno.mkdir(join(dir, "source/hammy"), { recursive: true });
  await Deno.mkdir(join(dir, "export/hammy"), { recursive: true });
  const rows: string[] = [];
  const ledger: string[] = [];
  let n = 0;
  for (const name of NAMES) {
    const [top, bottom] = rects[name] ?? [200, 1400];
    const data = await image(top, bottom);
    await Deno.writeFile(join(dir, `source/hammy/${name}.png`), data);
    await Deno.writeFile(join(dir, `export/hammy/${name}.png`), data);
    await Deno.writeTextFile(
      join(dir, `source/hammy/${name}.json`),
      JSON.stringify(await sidecar(name)),
    );
    n++;
    rows.push(
      `| ${n} | c${n} | 2026-12-02T0${n}:00:00Z | ${name} | 採用 | 0.3 | 0.05 |`,
    );
    for (
      const [state, usd] of [["reserved", 0.3], ["settled", 0.05]] as const
    ) {
      ledger.push(JSON.stringify({
        at: "2026-12-02T00:00:00Z",
        call: `c${n}`,
        service: "openai-image",
        usd,
        state,
        rc: state === "settled" ? 0 : null,
      }));
    }
  }
  const fixture = {
    dir,
    progress: join(dir, "E-031.progress.md"),
    ledger: join(dir, "ai-ledger.jsonl"),
  };
  await Deno.writeTextFile(fixture.progress, progressText(rows));
  await Deno.writeTextFile(fixture.ledger, ledger.join("\n") + "\n");
  if (tweak) await tweak(fixture);
  return fixture;
}

function progressText(rows: string[]): string {
  return `# E-031 進捗

## 生成の記録
| # | call | 時刻 | 対象 | 採否 | reserved usd | settled usd |
|---|---|---|---|---|---|---|
${rows.join("\n")}

## 次の節
| x | y |
`;
}

async function run(
  tweak?: (f: Fixture) => Promise<void>,
  options: { cost?: boolean; rects?: Record<string, [number, number]> } = {},
) {
  const f = await build(tweak, options.rects);
  try {
    const opts: Options = { assets: f.dir, template: repoTemplate };
    if (options.cost !== false) {
      opts.progress = f.progress;
      opts.ledger = f.ledger;
    }
    const result = await checkHammy(opts);
    return { ...result, rules: result.violations.map((v) => v.rule) };
  } finally {
    await Deno.remove(f.dir, { recursive: true });
  }
}

async function editSidecar(
  f: Fixture,
  name: string,
  change: (s: Sidecar) => void,
) {
  const path = join(f.dir, `source/hammy/${name}.json`);
  const s = JSON.parse(await Deno.readTextFile(path));
  change(s);
  await Deno.writeTextFile(path, JSON.stringify(s));
}

async function editRows(f: Fixture, change: (rows: string[]) => string[]) {
  const text = await Deno.readTextFile(f.progress);
  const rows = text.split("\n").filter((l) => /^\| \d+ \|/.test(l));
  await Deno.writeTextFile(f.progress, progressText(change(rows)));
}

Deno.test("合成の 7 名一式は PASS し、測った値を出す", async () => {
  const r = await run();
  equal(r.violations, []);
  ok(r.info.some((l) => l === "reaction nod top=200 bottom=1400 height=1201"));
  ok(r.info.some((l) => l.startsWith("reaction bottom-diff=0 ")));
});

Deno.test("file-set: 欠け・余計・export の過不足を 1 件ずつ NG にする", async () => {
  let r = await run(async (f) => {
    await Deno.remove(join(f.dir, "source/hammy/sofa.json"));
  });
  equal(r.violations.map((v) => `${v.path} ${v.rule}`), [
    "source/hammy/sofa.json file-set",
  ]);
  r = await run(async (f) => {
    await Deno.writeTextFile(join(f.dir, "export/hammy/extra.png"), "x");
    await Deno.writeTextFile(join(f.dir, "source/hammy/notes.txt"), "x");
    await Deno.writeTextFile(join(f.dir, "export/hammy/.DS_Store"), "x");
    await Deno.remove(join(f.dir, "export/hammy/doze.png"));
  });
  equal(r.violations.map((v) => `${v.path} ${v.rule}`).sort(), [
    "export/hammy/doze.png file-set",
    "export/hammy/extra.png file-set",
    "source/hammy/notes.txt file-set",
  ]);
});

Deno.test("sidecar-keys: キー欠け・name 不一致", async () => {
  let r = await run((f) =>
    editSidecar(f, "clap", (s) => {
      delete s.cost_source;
    })
  );
  equal(r.rules, ["sidecar-keys"]);
  r = await run((f) => editSidecar(f, "clap", (s) => (s.name = "nod")));
  equal(r.rules, ["sidecar-keys"]);
});

Deno.test("sidecar-value: kind・size・background・cost の値違い", async () => {
  for (
    const change of [
      (s: Sidecar) => (s.kind = "creature"),
      (s: Sidecar) => (s.size = "1024x1024"),
      (s: Sidecar) => (s.background = "opaque"),
      (s: Sidecar) => (s.cost_usd = "0.05"),
      (s: Sidecar) => (s.cost_usd = -1),
      (s: Sidecar) => (s.cost_source = "guess"),
    ]
  ) {
    const r = await run((f) => editSidecar(f, "sofa", change), { cost: false });
    equal(r.rules, ["sidecar-value"]);
  }
});

Deno.test("sidecar-refs: 参照違い", async () => {
  let r = await run((f) =>
    editSidecar(f, "sit-tablet", (s) => (s.references = []))
  );
  equal(r.rules, ["sidecar-refs"]);
  r = await run((f) =>
    editSidecar(f, "sit-tablet", (s) => (s.references = ["assets/x.png"]))
  );
  equal(r.rules, ["sidecar-refs"]);
  r = await run((f) =>
    editSidecar(f, "doze", (s) => (s.references = ["docs/slides/slide-01.jpg"]))
  );
  equal(r.rules, ["sidecar-refs"]);
});

Deno.test("sidecar-prompt: 雛形の行の欠けとポーズの欠け", async () => {
  let r = await run((f) =>
    editSidecar(f, "nod", (s) => {
      s.prompt = (s.prompt as string).replace("胸に星。\n", "");
    })
  );
  equal(r.rules, ["sidecar-prompt"]);
  ok(r.violations[0].message.includes("胸に星。"));
  r = await run((f) =>
    editSidecar(f, "nod", (s) => {
      s.prompt = (s.prompt as string).replace(/\nポーズ：.*$/, "\nポーズ：");
    })
  );
  equal(r.rules, ["sidecar-prompt"]);
});

Deno.test("reaction-bottom: 下端の差 32px は PASS、33px は NG（高さは同じ）", async () => {
  // 高さ 1000 を保ち、下端だけずらす
  let r = await run(undefined, {
    rects: { nod: [200, 1199], clap: [200, 1199], cheer: [232, 1231] },
  });
  equal(r.violations, []);
  ok(r.info.some((l) => l.includes("bottom-diff=32")));
  r = await run(undefined, {
    rects: { nod: [200, 1199], clap: [200, 1199], cheer: [233, 1232] },
  });
  equal(r.rules, ["reaction-bottom"]);
});

Deno.test("reaction-height: 15% 以内は PASS、超えると NG（下端はそろえる）", async () => {
  // 最大の高さ 1000 → 差 150 まで
  let r = await run(undefined, {
    rects: { nod: [200, 1199], clap: [350, 1199], cheer: [200, 1199] },
  });
  equal(r.violations, []);
  r = await run(undefined, {
    rects: { nod: [200, 1199], clap: [351, 1199], cheer: [200, 1199] },
  });
  equal(r.rules, ["reaction-height"]);
});

Deno.test("reaction: 画素が無い画像は NG", async () => {
  const r = await run(async (f) => {
    const blank = await encodePng(W, H, new Uint8Array(W * H * 4));
    await Deno.writeFile(join(f.dir, "export/hammy/cheer.png"), blank);
  });
  equal(r.violations.map((v) => `${v.path} ${v.rule}`), [
    "export/hammy/cheer.png reaction-bottom",
  ]);
});

Deno.test("progress-rows: 行数 29 と採用の過不足", async () => {
  let r = await run((f) =>
    editRows(f, (rows) => {
      const extra = Array.from(
        { length: 22 },
        (_, i) => `| ${i + 8} | x${i} | t | nod | 不採用 | 0.3 | 0.05 |`,
      );
      return [...rows, ...extra];
    })
  );
  // 追加行は台帳にも無いので progress-ledger も出る。行数の NG だけを見る。
  const rowNg = r.violations.filter((v) => v.rule === "progress-rows");
  equal(rowNg.length, 1);
  ok(rowNg[0].message.includes("29"));
  r = await run((f) =>
    editRows(f, (rows) => [...rows, "| 8 | c8 | t | nod | 採用 | 0.3 | 0.05 |"])
  );
  ok(r.rules.includes("progress-rows"));
  r = await run((f) => editRows(f, (rows) => rows.slice(1)));
  ok(r.rules.includes("progress-rows"));
});

Deno.test("progress-ledger: 台帳の欠けと金額の不一致", async () => {
  let r = await run(async (f) => {
    const lines = (await Deno.readTextFile(f.ledger)).trim().split("\n");
    await Deno.writeTextFile(
      f.ledger,
      lines.filter((l) => !(l.includes('"c3"') && l.includes("settled"))).join(
        "\n",
      ),
    );
  });
  equal(r.rules, ["progress-ledger"]);
  r = await run(async (f) => {
    const text = await Deno.readTextFile(f.ledger);
    await Deno.writeTextFile(
      f.ledger,
      text.replace(
        /\{"at":"[^"]*","call":"c2","service":"openai-image","usd":0.3,/,
        (m) => m.replace("0.3", "0.4"),
      ),
    );
  });
  equal(r.rules, ["progress-ledger"]);
  r = await run(async (f) => {
    const text = await Deno.readTextFile(f.ledger);
    await Deno.writeTextFile(
      f.ledger,
      text.replaceAll("openai-image", "openai-image-stub"),
    );
  });
  ok(r.rules.every((x) => x === "progress-ledger") && r.rules.length === 14);
});

Deno.test("progress-cost: 採用の sidecar の cost_usd が settled と違うと NG", async () => {
  const r = await run((f) =>
    editSidecar(f, "cheer", (s) => (s.cost_usd = 0.06))
  );
  equal(r.rules, ["progress-cost"]);
});

Deno.test("--progress と --ledger なしでは費用を検査しない", async () => {
  const r = await run(async (f) => {
    await Deno.writeTextFile(f.progress, "broken");
  }, { cost: false });
  equal(r.violations, []);
});

async function cli_(args: string[]) {
  const out = await new Deno.Command(Deno.execPath(), {
    args: ["run", "--no-config", "--no-lock", "--allow-read", cli, ...args],
    stdout: "piped",
    stderr: "piped",
  }).output();
  return {
    code: out.code,
    text: decoder.decode(out.stdout) + decoder.decode(out.stderr),
  };
}

Deno.test("CLI: 終了コード 0・1・2 と NG 行の形式", async () => {
  const f = await build();
  try {
    let r = await cli_([
      "--assets",
      f.dir,
      "--progress",
      f.progress,
      "--ledger",
      f.ledger,
    ]);
    equal(r.code, 0);
    ok(r.text.includes("reaction nod top=200"));
    ok(r.text.trimEnd().endsWith("PASS 7"));
    await Deno.remove(join(f.dir, "source/hammy/sofa.png"));
    r = await cli_(["--assets", f.dir]);
    equal(r.code, 1);
    ok(r.text.includes("NG source/hammy/sofa.png file-set "));
    r = await cli_(["--assets", join(f.dir, "none")]);
    equal(r.code, 2);
    r = await cli_(["--bogus", "x"]);
    equal(r.code, 2);
    r = await cli_(["--assets"]);
    equal(r.code, 2);
    r = await cli_(["--assets", f.dir, "--progress", f.progress]);
    equal(r.code, 2);
  } finally {
    await Deno.remove(f.dir, { recursive: true });
  }
});
