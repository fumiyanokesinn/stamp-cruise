import { deepStrictEqual as equal, rejects } from "node:assert";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { installPair } from "./adopt.ts";

const cli = fileURLToPath(new URL("./adopt.ts", import.meta.url));
const decoder = new TextDecoder();
const work = "assets/work/creature-20261201-120000-123456.png";

// cache は子プロセスの deno のキャッシュ先。HOME の下に作らせないため base の外に置く。
type Sandbox = { base: string; home: string; root: string; cache: string };

async function write(root: string, path: string, text: string) {
  await Deno.mkdir(dirname(join(root, path)), { recursive: true });
  await Deno.writeTextFile(join(root, path), text);
}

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
    await Deno.mkdir(box.home);
    await write(box.root, work, "image");
    await write(
      box.root,
      work.replace(/png$/, "json"),
      JSON.stringify({ kind: "creature", name: null, prompt: "p" }),
    );
    await run(box);
  } finally {
    await Deno.remove(base, { recursive: true });
    if (temporary) await Deno.remove(temporary, { recursive: true });
  }
}

/** パスと内容（リンクは行き先）。ディレクトリは末尾 /。 */
async function snapshot(dir: string, prefix = ""): Promise<string[]> {
  const result: string[] = [];
  for await (const entry of Deno.readDir(join(dir, prefix))) {
    const path = prefix ? `${prefix}/${entry.name}` : entry.name;
    if (entry.isDirectory) {
      result.push(`${path}/`, ...await snapshot(dir, path));
    } else if (entry.isSymlink) {
      result.push(`${path} -> ${await Deno.readLink(join(dir, path))}`);
    } else {
      result.push(`${path} = ${await Deno.readTextFile(join(dir, path))}`);
    }
  }
  return result.sort();
}

async function adopt(box: Sandbox, args: string[]) {
  const output = await new Deno.Command(Deno.execPath(), {
    args: [
      "run",
      "--no-config",
      "--no-lock",
      "--no-prompt",
      "--allow-read",
      "--allow-write",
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

Deno.test("adopt moves the pair and fills in the name", () =>
  sandbox(async (box) => {
    for (const given of [work, join(box.root, work)]) {
      const name = given === work ? "trial-a" : "trial-b";
      await write(box.root, work, "image");
      await write(
        box.root,
        work.replace(/png$/, "json"),
        JSON.stringify({ kind: "creature", name: null, prompt: "p" }),
      );
      const result = await adopt(box, ["--work", given, "--name", name]);
      equal(result.code, 0, result.stderr);
      equal(result.stdout, `assets/source/creature/${name}.png\n`);
      const read = (path: string) => Deno.readTextFile(join(box.root, path));
      equal(await read(`assets/source/creature/${name}.png`), "image");
      equal(JSON.parse(await read(`assets/source/creature/${name}.json`)), {
        kind: "creature",
        name,
        prompt: "p",
      });
      equal([...Deno.readDirSync(join(box.root, "assets/work"))], []);
    }
  }));

Deno.test("an existing png or json of the same name changes nothing", async () => {
  for (const extension of ["png", "json"]) {
    for (const link of [false, true]) {
      await sandbox(async (box) => {
        const taken = `assets/source/creature/trial.${extension}`;
        await write(box.root, taken, "old");
        if (link) {
          // 行き先の無いリンクも「ある」とみなす。
          await Deno.remove(join(box.root, taken));
          await Deno.symlink(join(box.base, "none"), join(box.root, taken));
        }
        const before = await snapshot(box.base);
        const result = await adopt(box, ["--work", work, "--name", "trial"]);
        equal(result.code, 1, result.stderr);
        equal(await snapshot(box.base), before);
      });
    }
  }
});

Deno.test("invalid work files, names and sidecars are rejected", () =>
  sandbox(async (box) => {
    const sidecar = JSON.stringify({ kind: "creature" });
    for (
      const path of [
        "assets/source/creature/x",
        "assets/workother/x",
        "outside/x",
      ]
    ) {
      await write(box.root, `${path}.png`, "image");
      await write(box.root, `${path}.json`, sidecar);
    }
    await write(box.root, "assets/work/nojson.png", "image");
    await write(box.root, "assets/work/text.txt", "image");
    await write(box.root, "assets/work/text.json", sidecar);
    for (
      const [name, json] of [
        ["badkind", '{"kind":"other"}'],
        ["protokind", '{"kind":"constructor"}'],
        ["nokind", "{}"],
        ["nullkind", "null"],
        ["broken", "{"],
      ]
    ) {
      await write(box.root, `assets/work/${name}.png`, "image");
      await write(box.root, `assets/work/${name}.json`, json);
    }
    await Deno.symlink(
      join(box.root, "outside"),
      join(box.root, "assets/work/dir"),
    );
    await Deno.symlink(
      join(box.root, "outside/x.png"),
      join(box.root, "assets/work/link.png"),
    );
    await write(box.root, "assets/work/link.json", sidecar);
    const before = await snapshot(box.base);
    const cases = [
      ...[
        "assets/source/creature/x.png",
        "assets/workother/x.png",
        "outside/x.png",
        "assets/work/../../outside/x.png",
        "assets/work/dir/x.png",
        "assets/work/link.png",
        "assets/work/nojson.png",
        "assets/work/missing.png",
        "assets/work/text.txt",
        "assets/work/badkind.png",
        "assets/work/protokind.png",
        "assets/work/nokind.png",
        "assets/work/nullkind.png",
        "assets/work/broken.png",
      ].map((path) => [path, "trial"]),
      ...["Trial", "1a", "a_b", "a b", "../a", "a/b", "あ", ""].map((name) => [
        work,
        name,
      ]),
    ];
    for (const [path, name] of cases) {
      const result = await adopt(box, ["--work", path, "--name", name]);
      // 空の名前は値の欠落（使い方の誤り）。
      equal(result.code, name ? 1 : 2, `${path} ${name}: ${result.stderr}`);
    }
    for (
      const args of [
        [],
        ["--work", work],
        ["--name", "trial"],
        ["--work", work, "--name", "trial", "--force", "x"],
        ["--work", work, "--name", "a", "--name", "b"],
      ]
    ) {
      equal((await adopt(box, args)).code, 2, args.join(" "));
    }
    equal(await snapshot(box.base), before);
  }));

Deno.test("installPair leaves neither half when one side fails", () =>
  sandbox(async ({ base }) => {
    const from = join(base, "from");
    const png = join(base, "to.png"), json = join(base, "to.json");
    await Deno.writeTextFile(from, "new");

    // JSON 側が失敗: 置いた PNG を取り消し、既存の JSON は変えない。
    await Deno.writeTextFile(json, "old");
    await rejects(
      installPair(from, png, json, "new"),
      Deno.errors.AlreadyExists,
    );
    await rejects(Deno.lstat(png), Deno.errors.NotFound);
    equal(await Deno.readTextFile(json), "old");
    await rejects(
      installPair(from, png, join(base, "none/to.json"), "new"),
      Deno.errors.NotFound,
    );
    await rejects(Deno.lstat(png), Deno.errors.NotFound);

    // PNG 側が失敗: JSON を作らず、既存の PNG は変えない。
    await Deno.remove(json);
    await Deno.writeTextFile(png, "old");
    await rejects(
      installPair(from, png, json, "new"),
      Deno.errors.AlreadyExists,
    );
    equal(await Deno.readTextFile(png), "old");
    await rejects(Deno.lstat(json), Deno.errors.NotFound);
    equal(await Deno.readTextFile(from), "new");
  }));

Deno.test("a failure midway through adopt keeps the work pair only", () =>
  sandbox(async (box) => {
    // 書き込めない採用先で、事前確認を通った後の配置を失敗させる。
    const destination = join(box.root, "assets/source/creature");
    await Deno.mkdir(destination, { recursive: true });
    await Deno.chmod(destination, 0o555);
    try {
      const before = await snapshot(box.base);
      const result = await adopt(box, ["--work", work, "--name", "trial"]);
      equal(result.code, 1, result.stderr);
      equal(await snapshot(box.base), before);
    } finally {
      await Deno.chmod(destination, 0o755);
    }
  }));
