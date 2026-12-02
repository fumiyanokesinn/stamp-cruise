import { deepStrictEqual as equal, ok, rejects } from "node:assert";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { publish, reportedCost } from "./generate.ts";
import { Kind, KINDS } from "./lib/kinds.ts";
import { decodePng, encodePng } from "./lib/png.ts";

const cli = fileURLToPath(new URL("./generate.ts", import.meta.url));
const prompts = fileURLToPath(new URL("../prompts/", import.meta.url));
const decoder = new TextDecoder();
const allKinds = Object.keys(KINDS) as Kind[];

// cache は子プロセスの deno のキャッシュ先。HOME の下に作らせないため base の外に置く。
type Sandbox = { base: string; home: string; root: string; cache: string };

async function sandbox(run: (box: Sandbox) => Promise<void>) {
  const base = await Deno.realPath(await Deno.makeTempDir());
  const temporary = Deno.env.get("DENO_DIR")
    ? undefined
    : await Deno.makeTempDir();
  const box = {
    base,
    home: join(base, "home"),
    root: join(base, "root"),
    cache: temporary ?? Deno.env.get("DENO_DIR")!,
  };
  try {
    const config = join(box.home, "Workspace/stamp-cruise-harness/config");
    await Deno.mkdir(config, { recursive: true });
    await Deno.writeTextFile(
      join(config, "ai-budget.json"),
      '{"monthly_usd":1000,"per_call_usd":1000}',
    );
    for (const dir of ["assets/prompts", "assets/source", "docs/slides"]) {
      await Deno.mkdir(join(box.root, dir), { recursive: true });
    }
    for (const kind of allKinds) {
      await Deno.copyFile(
        join(prompts, `${kind}.txt`),
        join(box.root, "assets/prompts", `${kind}.txt`),
      );
    }
    await run(box);
  } finally {
    await Deno.remove(base, { recursive: true });
    if (temporary) await Deno.remove(temporary, { recursive: true });
  }
}

type Behavior = "png" | "no-png" | "garbage" | "unreadable" | "symlink";

/** 受けた引数と回数を記録するスタブ。calls/<n>/ が 1 回の呼び出し。 */
async function stub(
  box: Sandbox,
  { behavior = "png" as Behavior, exit = 0, output = "COST_USD=0.123456\n" } =
    {},
) {
  const dir = await Deno.makeTempDir({ dir: box.base, prefix: "stub-" });
  const calls = join(dir, "calls");
  await Deno.mkdir(calls);
  for (const kind of allKinds) {
    const { width, height } = KINDS[kind];
    await Deno.writeFile(
      join(dir, `${width}x${height}.png`),
      await encodePng(width, height, new Uint8Array(width * height * 4)),
    );
  }
  await Deno.writeTextFile(join(dir, "output.txt"), output);
  const write: Record<Behavior, string> = {
    png: `cp "${dir}/$size.png" "$out"`,
    "no-png": ":",
    garbage: `printf 'not a png' > "$out"`,
    unreadable: `cp "${dir}/$size.png" "$out"; chmod 000 "$out"`,
    symlink: `ln -s "${dir}/$size.png" "$out"`,
  };
  const path = join(dir, "generator.sh");
  await Deno.writeTextFile(
    path,
    `#!/bin/sh
call=$(mktemp -d "${calls}/XXXXXX")
printf '%s\\0' "$@" > "$call/args"
while [ $# -gt 0 ]; do
  case "$1" in
    --out) out=$2 ;;
    --size) size=$2 ;;
    --prompt-file) cp "$2" "$call/prompt" ;;
  esac
  shift 2
done
${write[behavior]}
echo 'stub-stderr' >&2
cat "${dir}/output.txt"
exit ${exit}
`,
  );
  await Deno.chmod(path, 0o755);
  return {
    path,
    async calls() {
      const result: { args: string[]; prompt: string }[] = [];
      for await (const entry of Deno.readDir(calls)) {
        const call = join(calls, entry.name);
        result.push({
          args: (await Deno.readTextFile(join(call, "args"))).split("\0")
            .slice(0, -1),
          prompt: await Deno.readTextFile(join(call, "prompt")),
        });
      }
      return result;
    },
  };
}

async function generate(
  box: Sandbox,
  args: string[],
  permissions = ["--allow-read", "--allow-write", "--allow-run"],
) {
  // 本物の生成部と台帳に触れないための前提。
  ok(args.includes("--generator") || args.includes("--dry-run"));
  const output = await new Deno.Command(Deno.execPath(), {
    args: [
      "run",
      "--no-config",
      "--no-lock",
      "--no-prompt",
      ...permissions,
      cli,
      ...args,
      "--root",
      box.root,
    ],
    env: { HOME: box.home, DENO_DIR: box.cache },
    stdout: "piped",
    stderr: "piped",
  }).output();
  return {
    code: output.code,
    stdout: decoder.decode(output.stdout),
    stderr: decoder.decode(output.stderr),
  };
}

/** ディレクトリ以下のファイルとリンクの相対パス。 */
async function files(dir: string, prefix = ""): Promise<string[]> {
  const result: string[] = [];
  try {
    for await (const entry of Deno.readDir(join(dir, prefix))) {
      const path = prefix ? `${prefix}/${entry.name}` : entry.name;
      if (entry.isDirectory) result.push(...await files(dir, path));
      else result.push(path);
    }
  } catch (error) {
    if (!(error instanceof Deno.errors.NotFound)) throw error;
  }
  return result.sort();
}

async function entries(dir: string): Promise<string[]> {
  try {
    return (await Array.fromAsync(Deno.readDir(dir))).map((e) => e.name).sort();
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return [];
    throw error;
  }
}

async function ledger(box: Sandbox) {
  const path = join(box.home, ".local/state/stamp-cruise/ai-ledger.jsonl");
  try {
    return (await Deno.readTextFile(path)).trim().split("\n").map((line) =>
      JSON.parse(line)
    );
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return [];
    throw error;
  }
}

/** 成功した実行の出力（最後の行）から PNG と sidecar を読む。 */
async function product(
  box: Sandbox,
  result: { code: number; stdout: string; stderr: string },
) {
  equal(result.code, 0, result.stderr);
  const path = result.stdout.trimEnd().split("\n").at(-1)!;
  ok(
    /^assets\/work\/(hammy|creature|planet|background)-\d{8}-\d{6}-\d{6}\.png$/
      .test(
        path,
      ),
    path,
  );
  return {
    path,
    png: await Deno.readFile(join(box.root, path)),
    sidecar: JSON.parse(
      await Deno.readTextFile(join(box.root, path.replace(/png$/, "json"))),
    ),
  };
}

const base = (generator: string, kind = "creature", subject = "jellyfish") => [
  "--kind",
  kind,
  "--subject",
  subject,
  "--generator",
  generator,
];

Deno.test("every kind passes D-400 arguments in order; ledger and sidecar", () =>
  sandbox(async (box) => {
    const generator = await stub(box);
    const expected = {
      hammy: ["1024x1536", "transparent"],
      creature: ["1024x1024", "transparent"],
      planet: ["1024x1024", "transparent"],
      background: ["1184x2560", "opaque"],
    };
    const seen = new Set<string>();
    for (const kind of allKinds) {
      const result = await generate(box, base(generator.path, kind, "a $& $1"));
      const { path, png, sidecar } = await product(box, result);
      ok(result.stdout.includes("COST_USD=0.123456\n"));
      ok(result.stderr.includes("stub-stderr"));
      const [size, background] = expected[kind];
      const image = await decodePng(png);
      equal(`${image.width}x${image.height}`, size);

      const call = (await generator.calls()).find((c) => c.args[1] === kind)!;
      const promptFile = call.args[3];
      const runDir = dirname(promptFile);
      ok(/^assets\/work\/\.run-[^/]+$/.test(runDir), runDir);
      equal(call.args, [
        "--kind",
        kind,
        "--prompt-file",
        `${runDir}/prompt.txt`,
        "--size",
        size,
        "--background",
        background,
        "--quality",
        "high",
        "--model",
        "gpt-image-2.5-sunburst",
        "--out",
        `${runDir}/out.png`,
      ]);

      const template = await Deno.readTextFile(
        join(box.root, "assets/prompts", `${kind}.txt`),
      );
      const body = template.split("\n").slice(2).join("\n");
      equal(call.prompt, body.split("{{subject}}").join("a $& $1"));
      equal(Object.keys(sidecar).sort(), [
        "background",
        "cost_source",
        "cost_usd",
        "created_at",
        "kind",
        "model",
        "name",
        "prompt",
        "quality",
        "references",
        "size",
        "template_id",
      ]);
      equal(sidecar, {
        kind,
        name: null,
        prompt: call.prompt,
        template_id: `${kind}-${
          ({ hammy: "v4", creature: "v2", planet: "v1", background: "v3" })[
            kind
          ]
        }`,
        model: "gpt-image-2.5-sunburst",
        size,
        quality: "high",
        background,
        references: [],
        created_at: new Date(sidecar.created_at).toISOString(),
        cost_usd: 0.123456,
        cost_source: "reported",
      });
      seen.add(path);
      seen.add(path.replace(/png$/, "json"));
    }
    equal((await generator.calls()).length, allKinds.length);
    // 作業ディレクトリは残らない。
    equal(
      await entries(join(box.root, "assets/work")),
      [...seen].map((p) => p.slice("assets/work/".length)).sort(),
    );
    const rows = await ledger(box);
    equal(
      rows.map((r) => [r.service, r.state, r.usd]),
      allKinds.flatMap(() => [
        ["openai-image-stub", "reserved", 1],
        ["openai-image-stub", "settled", 0.123456],
      ]),
    );
  }));

Deno.test("quality, model and estimate options reach the runner", () =>
  sandbox(async (box) => {
    const generator = await stub(box, { output: "no cost here" });
    const result = await generate(box, [
      ...base(generator.path),
      "--quality",
      "xhigh",
      "--model",
      "gpt-image-2.6-flare",
      "--estimate-usd",
      "2.5",
    ]);
    const { sidecar } = await product(box, result);
    // 改行なしで終わる出力でも、パスは独立した行になる。
    ok(result.stdout.includes("no cost here\nassets/work/"));
    const [call] = await generator.calls();
    equal(call.args.slice(8, 12), [
      "--quality",
      "xhigh",
      "--model",
      "gpt-image-2.6-flare",
    ]);
    equal(
      [sidecar.quality, sidecar.model, sidecar.cost_usd, sidecar.cost_source],
      ["xhigh", "gpt-image-2.6-flare", 2.5, "estimate"],
    );
    equal((await ledger(box)).map((r) => r.usd), [2.5, 2.5]);
  }));

Deno.test("cost is read only from the last non-blank line", () =>
  sandbox(async (box) => {
    const generator = await stub(box, { output: "COST_USD=0.5\ndone\n" });
    const { sidecar } = await product(
      box,
      await generate(box, base(generator.path)),
    );
    equal([sidecar.cost_usd, sidecar.cost_source], [1, "estimate"]);
    equal(reportedCost("x\r\nCOST_USD=0.000000 \n\n  \n"), 0);
    equal(reportedCost(" COST_USD=1\n"), undefined);
    equal(reportedCost("COST_USD=1e-3\n"), undefined);
    equal(reportedCost("COST_USD=1.2.3\n"), undefined);
    equal(reportedCost(""), undefined);
  }));

Deno.test("zero and two references reach the generator and sidecar", () =>
  sandbox(async (box) => {
    await Deno.mkdir(join(box.root, "assets/source/hammy"));
    await Deno.writeTextFile(join(box.root, "docs/slides/a.jpg"), "a");
    await Deno.writeTextFile(join(box.root, "assets/source/hammy/b.png"), "b");
    for (
      const [given, expected] of [
        [[], []],
        [
          // 2 枚目は絶対パス。指定順を保ち、root 相対で渡る。
          [
            "docs/slides/a.jpg",
            join(box.root, "assets/source/hammy/b.png"),
          ],
          ["docs/slides/a.jpg", "assets/source/hammy/b.png"],
        ],
      ]
    ) {
      const generator = await stub(box);
      const { sidecar } = await product(
        box,
        await generate(box, [
          ...base(generator.path),
          ...given.flatMap((ref) => ["--ref", ref]),
        ]),
      );
      const [call] = await generator.calls();
      equal(
        call.args.filter((_, i) => call.args[i - 1] === "--ref"),
        expected,
      );
      equal(call.args.at(-2), "--out");
      equal(sidecar.references, expected);
    }
  }));

Deno.test("references outside the allowed directories never call the generator", () =>
  sandbox(async (box) => {
    const outside = join(box.base, "outside.png");
    await Deno.writeTextFile(outside, "x");
    await Deno.writeTextFile(join(box.root, "docs/slides/a.jpg"), "a");
    await Deno.writeTextFile(join(box.root, "assets/prompts/p.png"), "p");
    await Deno.mkdir(join(box.root, "docs/slides-extra"));
    await Deno.writeTextFile(join(box.root, "docs/slides-extra/a.jpg"), "a");
    await Deno.mkdir(join(box.root, "assets/source/dir"));
    await Deno.symlink(outside, join(box.root, "docs/slides/link.png"));
    await Deno.symlink(box.base, join(box.root, "assets/source/linkdir"));
    const generator = await stub(box);
    for (
      const ref of [
        outside,
        "docs/slides/../slides/a.jpg",
        "docs/slides/link.png",
        "assets/source/linkdir/outside.png",
        "assets/prompts/p.png",
        "docs/slides-extra/a.jpg",
        "assets/source/dir",
        "assets/source/missing.png",
        "",
      ]
    ) {
      const result = await generate(box, [
        ...base(generator.path),
        "--ref",
        "docs/slides/a.jpg",
        "--ref",
        ref,
      ]);
      equal(result.code, 1, `${ref}: ${result.stderr}`);
    }
    equal(await generator.calls(), []);
    equal(await ledger(box), []);
    equal(await entries(join(box.root, "assets/work")), []);
  }));

Deno.test("invalid input and usage stop before the generator", () =>
  sandbox(async (box) => {
    await Deno.writeTextFile(join(box.root, "docs/slides/a.jpg"), "a");
    const generator = await stub(box);
    const good = base(generator.path);
    const replace = (flag: string, value: string) =>
      good.map((v, i) => good[i - 1] === flag ? value : v);
    const invalid: string[][] = [
      replace("--kind", "other"),
      replace("--kind", "constructor"),
      replace("--subject", ""),
      replace("--subject", " \n\t"),
      replace("--subject", "x".repeat(32000)),
      [...good, "--quality", "auto"],
      [...good, "--model", "gpt-image-1"],
      ...["0", "-1", "NaN", "Infinity", "0x10", "9".repeat(400), ""].map(
        (value) => [...good, "--estimate-usd", value],
      ),
      [...good, ...Array(17).fill(["--ref", "docs/slides/a.jpg"]).flat()],
    ];
    for (const args of invalid) {
      const result = await generate(box, args);
      equal(result.code, 1, `${args.join(" ").slice(0, 200)}`);
    }
    const usage: string[][] = [
      [...good, "--unknown", "x"],
      [...good, "extra"],
      [...good, "--kind", "hammy"],
      [...good, "--quality"],
      ["--subject", "x", "--generator", generator.path],
      ["--kind", "creature", "--generator", generator.path],
    ];
    for (const args of usage) {
      equal((await generate(box, args)).code, 2, args.join(" "));
    }
    equal(await generator.calls(), []);
    equal(await ledger(box), []);
    equal(await entries(join(box.root, "assets/work")), []);

    // 上限ちょうどの枚数と文字数は通る。文字数はコードポイントで数える。
    const template = await Deno.readTextFile(
      join(box.root, "assets/prompts/creature.txt"),
    );
    const body = template.split("\n").slice(2).join("\n");
    const room = 32000 - ([...body].length - "{{subject}}".length);
    const result = await generate(box, [
      ...replace("--subject", "𩸽".repeat(room)),
      ...Array(16).fill(["--ref", "docs/slides/a.jpg"]).flat(),
    ]);
    equal([...(await product(box, result)).sidecar.prompt].length, 32000);
    const over = await generate(
      box,
      replace("--subject", "x".repeat(room + 1)),
    );
    equal(over.code, 1);
    equal((await generator.calls()).length, 1);
  }));

Deno.test("malformed templates stop before the generator", () =>
  sandbox(async (box) => {
    const generator = await stub(box);
    for (
      const template of [
        "creature-v1\n---\n{{subject}}\n",
        "id: hammy-v1\n---\n{{subject}}\n",
        "id: creature-vx\n---\n{{subject}}\n",
        "id: creature-v1\n{{subject}}\n",
        "id: creature-v1\n---\nnone\n",
        "id: creature-v1\n---\n{{subject}} {{subject}}\n",
      ]
    ) {
      await Deno.writeTextFile(
        join(box.root, "assets/prompts/creature.txt"),
        template,
      );
      equal((await generate(box, base(generator.path))).code, 1, template);
    }
    equal(await generator.calls(), []);
    equal(await entries(join(box.root, "assets/work")), []);
  }));

Deno.test("generator failures leave nothing in work or source", () =>
  sandbox(async (box) => {
    await Deno.mkdir(join(box.root, "assets/work"));
    await Deno.writeTextFile(join(box.root, "assets/work/keep.txt"), "k");
    await Deno.writeTextFile(join(box.root, "assets/source/keep.txt"), "k");
    const cases = [
      { exit: 1 }, // PNG を書いた上で失敗
      { exit: 5 },
      { behavior: "no-png" as const },
      { behavior: "garbage" as const },
      { behavior: "symlink" as const },
      { behavior: "unreadable" as const },
    ];
    for (const options of cases) {
      const generator = await stub(box, options);
      const result = await generate(box, base(generator.path));
      equal(result.code, 1, JSON.stringify(options) + result.stderr);
      equal((await generator.calls()).length, 1);
      equal(await entries(join(box.root, "assets/work")), ["keep.txt"]);
      equal(await files(join(box.root, "assets/source")), ["keep.txt"]);
    }
  }));

Deno.test("an exception while starting the runner removes the work directory", () =>
  sandbox(async (box) => {
    const generator = await stub(box);
    // run の許可を外すと、作業ディレクトリを作った後の起動が例外になる。
    const result = await generate(box, base(generator.path), [
      "--allow-read",
      "--allow-write",
    ]);
    equal(result.code, 1, result.stderr);
    equal(await generator.calls(), []);
    equal(await entries(join(box.root, "assets/work")), []);
  }));

Deno.test("two runs in the same second keep both results", () =>
  sandbox(async (box) => {
    const generator = await stub(box);
    let sameSecond = false;
    let runs = 0;
    for (let attempt = 0; attempt < 5 && !sameSecond; attempt++) {
      const results = await Promise.all([
        generate(box, base(generator.path)),
        generate(box, base(generator.path)),
      ]);
      const [a, b] = await Promise.all(results.map((r) => product(box, r)));
      runs += 2;
      ok(a.path !== b.path);
      const second = (path: string) => path.split("-").slice(1, 3).join("-");
      sameSecond = second(a.path) === second(b.path);
    }
    ok(sameSecond, "同じ秒の実行を再現できない");
    equal((await files(join(box.root, "assets/work"))).length, runs * 2);
  }));

Deno.test("publish never overwrites an existing png or json", () =>
  sandbox(async ({ base }) => {
    const created = new Date("2026-12-01T01:02:03.456Z");
    const taken = "creature-20261201-010203";
    await Deno.writeTextFile(join(base, `${taken}-000001.png`), "old png");
    await Deno.writeTextFile(join(base, `${taken}-000002.json`), "old json");
    const png = join(base, "new");
    await Deno.writeTextFile(png, "new png");
    const digits = ["000001", "000002", "000003"];
    equal(
      await publish(
        base,
        "creature",
        created,
        png,
        "new json",
        () => digits.shift()!,
      ),
      `${taken}-000003.png`,
    );
    const read = (name: string) => Deno.readTextFile(join(base, name));
    equal(await read(`${taken}-000001.png`), "old png");
    equal(await read(`${taken}-000002.json`), "old json");
    equal(await read(`${taken}-000003.png`), "new png");
    equal(await read(`${taken}-000003.json`), "new json");
    await rejects(read(`${taken}-000001.json`), Deno.errors.NotFound);
    await rejects(read(`${taken}-000002.png`), Deno.errors.NotFound);
  }));

Deno.test("dry-run prints the command with read permission and creates nothing", () =>
  sandbox(async (box) => {
    await Deno.writeTextFile(join(box.root, "docs/slides/a b.jpg"), "a");
    const before = await files(box.base);
    const result = await generate(
      box,
      [
        "--kind",
        "background",
        "--subject",
        "space",
        "--ref",
        "docs/slides/a b.jpg",
        "--dry-run",
      ],
      ["--allow-read"],
    );
    equal(result.code, 0, result.stderr);
    for (
      const part of [
        "scripts/ai/run --service openai-image --estimate-usd 1.00 -- ",
        "scripts/ai/image-openai --kind background ",
        " --size 1184x2560 --background opaque ",
        " --ref 'docs/slides/a b.jpg' --out ",
      ]
    ) ok(result.stdout.includes(part), result.stdout);
    equal(await files(box.base), before);
    equal(await entries(join(box.root, "assets")), ["prompts", "source"]);
    equal(await ledger(box), []);

    // dry-run でも入力の検査はする。
    const bad = await generate(
      box,
      ["--kind", "background", "--subject", "", "--dry-run"],
      ["--allow-read"],
    );
    equal(bad.code, 1);
  }));

Deno.test("--root without --generator or --dry-run is a usage error", () =>
  sandbox(async (box) => {
    // 直す前の実装でも本物の生成部に届かないよう、生成部の無い repo の写しで動かす。
    const repo = join(box.base, "repo");
    const tools = fileURLToPath(new URL("./", import.meta.url));
    await Deno.mkdir(join(repo, "assets/tools/lib"), { recursive: true });
    await Deno.mkdir(join(repo, "scripts/ai"), { recursive: true });
    for (const dir of ["", "lib/"]) {
      for await (const entry of Deno.readDir(join(tools, dir))) {
        if (!entry.isFile) continue;
        await Deno.copyFile(
          join(tools, dir, entry.name),
          join(repo, "assets/tools", dir, entry.name),
        );
      }
    }
    const runner = join(repo, "scripts/ai/run");
    await Deno.copyFile(join(tools, "../../scripts/ai/run"), runner);
    await Deno.chmod(runner, 0o755);
    const output = await new Deno.Command(Deno.execPath(), {
      args: [
        "run",
        "--no-config",
        "--no-lock",
        "--no-prompt",
        "--allow-read",
        "--allow-write",
        "--allow-run",
        join(repo, "assets/tools/generate.ts"),
        "--kind",
        "creature",
        "--subject",
        "fish",
        "--root",
        box.root,
      ],
      env: { HOME: box.home, DENO_DIR: box.cache },
      stdout: "piped",
      stderr: "piped",
    }).output();
    const stderr = decoder.decode(output.stderr);
    equal(await ledger(box), [], stderr);
    equal(await entries(join(box.root, "assets")), ["prompts", "source"]);
    equal(await entries(join(repo, "assets")), ["tools"]);
    equal(output.code, 2, stderr);
    ok(stderr.includes("Usage:"), stderr);
  }));

Deno.test("planet-v1 and background-v3 templates: format, subject once, background has no scene words", async () => {
  for (
    const [kind, id] of [["planet", "planet-v1"], [
      "background",
      "background-v3",
    ]]
  ) {
    const text = await Deno.readTextFile(join(prompts, `${kind}.txt`));
    const lines = text.split("\n");
    equal(lines[0], `id: ${id}`);
    equal(lines[1], "---");
    equal(text.split("{{subject}}").length - 1, 1);
    ok(text.includes("画像の中に文字・ロゴを入れない"));
  }
  const bg = await Deno.readTextFile(join(prompts, "background.txt"));
  const common = bg.split("\n").slice(2).filter((l) =>
    !l.includes("{{subject}}")
  ).join("\n");
  for (const word of ["室内", "水槽", "生き物", "建物", "宇宙", "海", "部屋"]) {
    ok(!common.includes(word), `common text has ${word}`);
  }
  for (
    const word of [
      "深いネイビー〜群青",
      "真っ黒にはしない",
      "シアン",
      "ゴールド",
      "紫",
      "柔らかい発光",
    ]
  ) {
    ok(bg.includes(word), word);
  }
});

Deno.test("planet dry-run builds a planet command", () =>
  sandbox(async (box) => {
    const result = await generate(box, [
      "--kind",
      "planet",
      "--subject",
      "x",
      "--dry-run",
      "--estimate-usd",
      "0.30",
    ]);
    equal(result.code, 0, result.stderr);
    const line = result.stdout.trim();
    ok(line.includes("--kind planet"), line);
    ok(line.includes("--size 1024x1024"), line);
    ok(line.includes("--background transparent"), line);
  }));
