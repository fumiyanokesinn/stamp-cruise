import { deepStrictEqual as equal, ok } from "node:assert";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { Kind, KINDS } from "./lib/kinds.ts";
import { encodePng } from "./lib/png.ts";

const cli = fileURLToPath(new URL("./import.ts", import.meta.url));
const decoder = new TextDecoder();
const info = { author: "xcode", version: 1 };

async function temporary(run: (dir: string) => Promise<void>) {
  const dir = await Deno.makeTempDir();
  try {
    await run(dir);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
}

async function execute(program: string, args: string[], cwd?: string) {
  const output = await new Deno.Command(program, {
    args,
    cwd,
    stdout: "piped",
    stderr: "piped",
  }).output();
  return {
    code: output.code,
    stdout: decoder.decode(output.stdout),
    text: decoder.decode(output.stdout) + decoder.decode(output.stderr),
  };
}

function command(args: string[], cwd?: string) {
  return execute(Deno.execPath(), [
    "run",
    "--no-config",
    "--no-lock",
    "--no-prompt",
    "--allow-read",
    "--allow-write",
    cli,
    ...args,
  ], cwd);
}

function importInto(dir: string, catalog = join(dir, "Test.xcassets")) {
  return command(["--catalog", catalog, "--assets", join(dir, "assets")]);
}

async function image(kind: Kind, shade = 30): Promise<Uint8Array> {
  const { width, height, transparent } = KINDS[kind];
  const rgba = new Uint8Array(width * height * 4).fill(shade);
  for (let i = 0; i < width * height; i++) {
    rgba[i * 4 + 3] = !transparent || (i >= width && i < width * height / 2)
      ? 255
      : 0;
  }
  return await encodePng(width, height, rgba);
}

async function addAsset(
  dir: string,
  kind: Kind,
  name: string,
  data?: Uint8Array,
) {
  data ??= await image(kind);
  for (const area of ["export", "source"]) {
    const parent = join(dir, "assets", area, kind);
    await Deno.mkdir(parent, { recursive: true });
    await Deno.writeFile(join(parent, `${name}.png`), data);
  }
  await Deno.writeTextFile(
    join(dir, "assets", "source", kind, `${name}.json`),
    "{}",
  );
}

async function writeJson(path: string, value: unknown) {
  await Deno.writeTextFile(path, JSON.stringify(value));
}

async function square(size: number): Promise<Uint8Array> {
  return await encodePng(
    size,
    size,
    new Uint8Array(size * size * 4).fill(255),
  );
}

/** A catalog holding an imageset, a colorset and an app icon. */
async function makeCatalog(catalog: string) {
  for (const name of ["old.imageset", "Tint.colorset", "AppIcon.appiconset"]) {
    await Deno.mkdir(join(catalog, name), { recursive: true });
  }
  await writeJson(join(catalog, "Contents.json"), { info });
  await Deno.writeFile(join(catalog, "old.imageset/old.png"), await square(8));
  await writeJson(join(catalog, "old.imageset/Contents.json"), {
    images: [{ filename: "old.png", idiom: "universal" }],
    info,
  });
  await writeJson(join(catalog, "Tint.colorset/Contents.json"), {
    colors: [{
      idiom: "universal",
      color: {
        "color-space": "srgb",
        components: { red: "0", green: "1", blue: "1", alpha: "1" },
      },
    }],
    info,
  });
  await Deno.writeFile(
    join(catalog, "AppIcon.appiconset/icon.png"),
    await square(1024),
  );
  await writeJson(join(catalog, "AppIcon.appiconset/Contents.json"), {
    images: [{
      filename: "icon.png",
      idiom: "universal",
      platform: "ios",
      size: "1024x1024",
    }],
    info,
  });
}

type Entry = { type: string; mtime?: number; data?: string };

/** Every entry below root. mtime exposes rewrites with identical bytes. */
async function snapshot(root: string): Promise<Record<string, Entry>> {
  const entries: Record<string, Entry> = {};
  async function visit(relative: string) {
    const path = join(root, relative);
    const stat = await Deno.lstat(path);
    if (stat.isSymlink) {
      entries[relative] = { type: "link", data: await Deno.readLink(path) };
    } else if (stat.isDirectory) {
      entries[relative] = { type: "directory" };
      for await (const entry of Deno.readDir(path)) {
        await visit(join(relative, entry.name));
      }
    } else {
      entries[relative] = {
        type: "file",
        mtime: stat.mtime!.getTime(),
        data: (await Deno.readFile(path)).toBase64(),
      };
    }
  }
  await visit(".");
  return entries;
}

/** Backdates every file so that any later write changes its mtime. */
async function backdate(root: string) {
  for (const [path, entry] of Object.entries(await snapshot(root))) {
    if (entry.type === "file") await Deno.utime(join(root, path), 1000, 1000);
  }
}

/** The import must fail and leave everything in dir as it was. */
async function rejected(dir: string, code: number, catalog?: string) {
  await backdate(dir);
  const before = await snapshot(dir);
  const result = await importInto(dir, catalog);
  equal(result.code, code, result.text);
  equal(await snapshot(dir), before, result.text);
  return result.text;
}

Deno.test("import writes universal single-scale imagesets for every kind", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    const assets = [
      ["background", "sea"],
      ["creature", "fish"],
      ["hammy", "nod"],
      ["planet", "aquaris"],
    ] as const;
    for (const [kind, name] of assets) await addAsset(dir, kind, name);
    await Deno.writeTextFile(join(dir, "assets/export/.DS_Store"), "x");
    await Deno.writeTextFile(join(dir, "assets/export/hammy/.DS_Store"), "x");
    const result = await importInto(dir);
    equal(result.code, 0, result.text);
    for (const [kind, name] of assets) {
      const id = `${kind}-${name}`;
      const imageset = join(catalog, `${id}.imageset`);
      equal(
        Array.from(Deno.readDirSync(imageset), (e) => e.name).sort(),
        ["Contents.json", `${id}.png`],
      );
      equal(
        await Deno.readFile(join(imageset, `${id}.png`)),
        await Deno.readFile(join(dir, `assets/export/${kind}/${name}.png`)),
      );
      equal(
        await Deno.readTextFile(join(imageset, "Contents.json")),
        `{
  "images": [
    {
      "filename": "${id}.png",
      "idiom": "universal"
    }
  ],
  "info": {
    "author": "xcode",
    "version": 1
  }
}
`,
      );
    }
  }));

Deno.test("existing elements stay byte-identical and the catalog compiles", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await addAsset(dir, "creature", "fish");
    await addAsset(dir, "background", "sea");
    await backdate(catalog);
    const before = await snapshot(catalog);
    const result = await importInto(dir);
    equal(result.code, 0, result.text);
    const after = await snapshot(catalog);
    for (const [path, entry] of Object.entries(before)) {
      equal(after[path], entry, path);
    }

    async function compile(out: string, extra: string[] = []) {
      await Deno.mkdir(out);
      const actool = await execute("xcrun", [
        "actool",
        catalog,
        "--compile",
        out,
        "--platform",
        "iphoneos",
        "--minimum-deployment-target",
        "26.0",
        ...extra,
      ]);
      console.log(`actool ${extra.join(" ")} exit=${actool.code}`);
      equal(actool.code, 0, actool.text);
      const assetutil = await execute("xcrun", [
        "assetutil",
        "--info",
        join(out, "Assets.car"),
      ]);
      equal(assetutil.code, 0, assetutil.text);
      const entries: { Name?: string }[] = JSON.parse(assetutil.stdout);
      const names = [...new Set(entries.flatMap((e) => e.Name ?? []))].sort();
      console.log(`assetutil Name: ${names.join(", ")}`);
      return names;
    }

    const names = await compile(join(dir, "out"));
    for (
      const name of ["background-sea", "creature-fish", "old", "Tint"]
    ) ok(names.includes(name), `${name} not in ${names}`);
    // actool lists an app icon only when it is named with --app-icon.
    const withIcon = await compile(join(dir, "out-icon"), [
      "--app-icon",
      "AppIcon",
      "--output-partial-info-plist",
      join(dir, "partial.plist"),
    ]);
    for (
      const name of [
        "AppIcon",
        "background-sea",
        "creature-fish",
        "old",
        "Tint",
      ]
    ) ok(withIcon.includes(name), `${name} not in ${withIcon}`);
  }));

Deno.test("second run leaves the whole catalog untouched", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await addAsset(dir, "creature", "fish");
    await addAsset(dir, "hammy", "nod");
    equal((await importInto(dir)).code, 0);
    await backdate(catalog);
    const before = await snapshot(catalog);
    const result = await importInto(dir);
    equal(result.code, 0, result.text);
    equal(await snapshot(catalog), before);
  }));

Deno.test("only files whose content differs are rewritten", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await addAsset(dir, "creature", "fish");
    await addAsset(dir, "creature", "crab");
    equal((await importInto(dir)).code, 0);
    await backdate(catalog);
    const before = await snapshot(catalog);
    const data = await image("creature", 200);
    await addAsset(dir, "creature", "fish", data);
    const result = await importInto(dir);
    equal(result.code, 0, result.text);
    const after = await snapshot(catalog);
    const changed = "creature-fish.imageset/creature-fish.png";
    equal(after[changed].data, data.toBase64());
    delete before[changed];
    delete after[changed];
    equal(after, before);
  }));

Deno.test("an imageset missing one file is completed", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await addAsset(dir, "creature", "fish");
    const imageset = join(catalog, "creature-fish.imageset");
    await Deno.mkdir(imageset);
    const result = await importInto(dir);
    equal(result.code, 0, result.text);
    equal(Array.from(Deno.readDirSync(imageset)).length, 2);
  }));

Deno.test("a hard link to an outside file is replaced, not written through", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await addAsset(dir, "creature", "fish");
    const imageset = join(catalog, "creature-fish.imageset");
    await Deno.mkdir(imageset);
    await Deno.writeTextFile(join(dir, "outside"), "keep");
    await Deno.link(join(dir, "outside"), join(imageset, "Contents.json"));
    const result = await importInto(dir);
    equal(result.code, 0, result.text);
    equal(await Deno.readTextFile(join(dir, "outside")), "keep");
  }));

Deno.test("a violating export changes nothing and reports each violation", () =>
  temporary(async (dir) => {
    await makeCatalog(join(dir, "Test.xcassets"));
    await addAsset(dir, "background", "sea");
    await addAsset(dir, "creature", "fish", new Uint8Array([1, 2, 3]));
    const text = await rejected(dir, 1);
    ok(/^NG creature\/fish\.png not-png .+$/m.test(text), text);
  }));

// Kinds are processed as hammy, creature, background. Good targets sit on both
// sides of the bad one, so writing before all targets are checked is visible.
const badTargets: Record<string, (target: string, dir: string) => unknown> = {
  "extra file": async (target) => {
    await Deno.mkdir(target);
    await Deno.writeTextFile(join(target, "user.txt"), "keep");
  },
  ".DS_Store": async (target) => {
    await Deno.mkdir(target);
    await Deno.writeTextFile(join(target, ".DS_Store"), "keep");
  },
  "subdirectory": async (target) => {
    await Deno.mkdir(join(target, "Contents.json"), { recursive: true });
  },
  "symlinked file": async (target, dir) => {
    await Deno.mkdir(target);
    await Deno.writeTextFile(join(dir, "outside"), "keep");
    await Deno.symlink(join(dir, "outside"), join(target, "Contents.json"));
  },
  "dangling symlinked file": async (target, dir) => {
    await Deno.mkdir(target);
    await Deno.symlink(
      join(dir, "outside"),
      join(target, "creature-fish.png"),
    );
  },
  "symlinked imageset": async (target, dir) => {
    await Deno.mkdir(join(dir, "outside"));
    await Deno.symlink(join(dir, "outside"), target);
  },
  "regular file": (target) => Deno.writeTextFile(target, "keep"),
  "name differing only in case": (target) =>
    Deno.mkdir(target.replace("creature-fish", "Creature-Fish")),
};

for (const [label, prepare] of Object.entries(badTargets)) {
  Deno.test(`bad target (${label}) changes nothing`, () =>
    temporary(async (dir) => {
      const catalog = join(dir, "Test.xcassets");
      await makeCatalog(catalog);
      await addAsset(dir, "hammy", "nod");
      await addAsset(dir, "creature", "fish");
      await addAsset(dir, "background", "sea");
      await prepare(join(catalog, "creature-fish.imageset"), dir);
      await rejected(dir, 1);
    }));
}

Deno.test("catalog must be an existing real .xcassets directory", () =>
  temporary(async (dir) => {
    await makeCatalog(join(dir, "Real.xcassets"));
    await makeCatalog(join(dir, "Plain"));
    await Deno.writeTextFile(join(dir, "File.xcassets"), "keep");
    await Deno.symlink(join(dir, "Real.xcassets"), join(dir, "Link.xcassets"));
    await addAsset(dir, "creature", "fish");
    await rejected(dir, 2, join(dir, "Plain"));
    for (
      const name of [
        "Missing.xcassets",
        "File.xcassets",
        "Link.xcassets",
        "Link.xcassets/",
      ]
    ) await rejected(dir, 1, `${dir}/${name}`);
    // An empty export does not excuse a bad catalog.
    await Deno.remove(join(dir, "assets"), { recursive: true });
    await rejected(dir, 1, join(dir, "Missing.xcassets"));
  }));

Deno.test("relative paths and a trailing slash are accepted", () =>
  temporary(async (dir) => {
    await makeCatalog(join(dir, "Test.xcassets"));
    await addAsset(dir, "creature", "fish");
    const result = await command(
      ["--assets", "assets", "--catalog", "Test.xcassets/"],
      dir,
    );
    equal(result.code, 0, result.text);
    await Deno.stat(join(dir, "Test.xcassets/creature-fish.imageset"));
  }));

Deno.test("usage errors exit 2 and change nothing", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await addAsset(dir, "creature", "fish");
    await backdate(dir);
    const before = await snapshot(dir);
    const assets = join(dir, "assets");
    for (
      const args of [
        [],
        ["--assets", assets],
        ["--catalog"],
        ["--catalog", ""],
        ["--catalog", "--assets", assets],
        [catalog],
        ["--catalog", catalog, "--assets"],
        ["--catalog", catalog, "--assets", ""],
        ["--catalog", catalog, "--catalog", catalog],
        ["--catalog", catalog, "--assets", assets, "--assets", assets],
        ["--catalog", catalog, "--unknown", assets],
        ["--catalog", catalog, "extra"],
      ]
    ) {
      const result = await command(args, dir);
      equal(result.code, 2, `${args}: ${result.text}`);
      ok(result.text.includes("Usage:"), result.text);
    }
    equal(await snapshot(dir), before);
  }));

Deno.test("empty or absent export succeeds with 対象なし", () =>
  temporary(async (dir) => {
    await makeCatalog(join(dir, "Test.xcassets"));
    for (const path of ["assets", "assets/export/creature"]) {
      await Deno.mkdir(join(dir, path), { recursive: true });
      await backdate(dir);
      const before = await snapshot(dir);
      const result = await importInto(dir);
      equal(result.code, 0, result.text);
      equal(result.stdout, "対象なし\n");
      equal(await snapshot(dir), before);
    }
  }));

Deno.test("a missing or non-directory --assets fails and changes nothing", () =>
  temporary(async (dir) => {
    const catalog = join(dir, "Test.xcassets");
    await makeCatalog(catalog);
    await Deno.writeTextFile(join(dir, "file"), "not a directory");
    await backdate(dir);
    const before = await snapshot(dir);
    for (const name of ["missing", "file"]) {
      const result = await command([
        "--catalog",
        catalog,
        "--assets",
        join(dir, name),
      ]);
      equal(result.code, 1, result.text);
      ok(!result.text.includes("対象なし"), result.text);
      equal(await snapshot(dir), before, result.text);
    }
  }));

Deno.test("keeps each NG line on one line for names with newlines", () =>
  temporary(async (dir) => {
    await makeCatalog(join(dir, "Test.xcassets"));
    const parent = join(dir, "assets/export/creature");
    await Deno.mkdir(parent, { recursive: true });
    await Deno.writeTextFile(join(parent, "a\nb\rc.txt"), "x");
    const text = await rejected(dir, 1);
    // bad-name と extra-file の 2 件。
    const lines = text.split(/[\r\n]/).filter(Boolean);
    equal(lines.length, 2, text);
    for (const line of lines) {
      ok(line.startsWith("NG creature/a b c.txt "), text);
    }
  }));
