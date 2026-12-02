import { deepStrictEqual as equal, ok } from "node:assert";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { checkAssets } from "./check.ts";
import { Kind, KINDS } from "./lib/kinds.ts";
import { decodePng, encodePng } from "./lib/png.ts";

const cli = fileURLToPath(new URL("./export.ts", import.meta.url));
const decoder = new TextDecoder();

async function temporary(run: (dir: string) => Promise<void>) {
  const dir = await Deno.makeTempDir();
  try {
    await run(dir);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
}

// README に記載の最小の権限で起動する。
async function command(dir: string, args = ["--assets", dir]) {
  const output = await new Deno.Command(Deno.execPath(), {
    args: [
      "run",
      "--no-config",
      "--no-lock",
      "--no-prompt",
      "--allow-read",
      "--allow-write",
      "--allow-run=/usr/bin/sips",
      cli,
      ...args,
    ],
    stdout: "piped",
    stderr: "piped",
  }).output();
  return {
    code: output.code,
    text: decoder.decode(output.stdout) + decoder.decode(output.stderr),
  };
}

// 透過 kind は中央の矩形だけ不透明。
async function image(
  kind: Kind,
  width = KINDS[kind].width,
  height = KINDS[kind].height,
  transparent = KINDS[kind].transparent,
): Promise<Uint8Array> {
  const rgba = new Uint8Array(width * height * 4);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const inside = x >= width / 4 && x < width * 3 / 4 &&
        y >= height / 4 && y < height * 3 / 4;
      rgba.set(
        [x % 256, y % 256, 110, !transparent || inside ? 255 : 0],
        (y * width + x) * 4,
      );
    }
  }
  return await encodePng(width, height, rgba);
}

// path は source/ からの相対パス。
async function source(
  dir: string,
  path: string,
  data: Uint8Array,
  sidecar = true,
) {
  const file = join(dir, "source", path);
  await Deno.mkdir(join(file, ".."), { recursive: true });
  await Deno.writeFile(file, data);
  if (sidecar) {
    await Deno.writeTextFile(file.replace(/\.png$/i, ".json"), "{}");
  }
}

// 相対パスと中身の一覧。シンボリックリンクは辿らない。
async function tree(dir: string, prefix = ""): Promise<[string, string][]> {
  const result: [string, string][] = [];
  for await (const entry of Deno.readDir(join(dir, prefix))) {
    const path = join(prefix, entry.name);
    if (entry.isDirectory) {
      result.push([`${path}/`, ""], ...await tree(dir, path));
    } else if (entry.isSymlink) result.push([path, "symlink"]);
    else {
      result.push([path, (await Deno.readFile(join(dir, path))).join(",")]);
    }
  }
  return result.sort(([a], [b]) => a.localeCompare(b));
}

async function exists(path: string) {
  try {
    await Deno.lstat(path);
    return true;
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return false;
    throw error;
  }
}

async function git(dir: string, ...args: string[]) {
  const output = await new Deno.Command("git", {
    args: [
      "-c",
      "user.name=test",
      "-c",
      "user.email=test@example.com",
      "-c",
      "commit.gpgsign=false",
      "-c",
      "core.hooksPath=/dev/null",
      ...args,
    ],
    cwd: dir,
    env: { GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_NOSYSTEM: "1" },
    stdout: "piped",
    stderr: "piped",
  }).output();
  equal(output.code, 0, decoder.decode(output.stderr));
  return decoder.decode(output.stdout);
}

Deno.test("shrinks larger same-ratio sources and keeps transparent corners", () =>
  temporary(async (dir) => {
    // hammy と background は縦長なので、sips の幅と高さの取り違えも落ちる。
    const inputs = new Map<Kind, Uint8Array>();
    for (const kind of Object.keys(KINDS) as Kind[]) {
      const { width, height } = KINDS[kind];
      const data = await image(kind, width * 1.5, height * 1.5);
      inputs.set(kind, data);
      await source(dir, `${kind}/big.png`, data);
    }
    const result = await command(dir);
    equal(result.code, 0, result.text);
    equal(result.text.trim(), "PASS 4");
    equal(await checkAssets(dir), { violations: [], count: 4 });
    for (const [kind, input] of inputs) {
      const output = await decodePng(
        await Deno.readFile(join(dir, "export", kind, "big.png")),
      );
      const { width, height, transparent } = KINDS[kind];
      equal([output.width, output.height], [width, height]);
      const alpha = (x: number, y: number) =>
        output.rgba[(y * width + x) * 4 + 3];
      const corners = [
        alpha(0, 0),
        alpha(width - 1, 0),
        alpha(0, height - 1),
        alpha(width - 1, height - 1),
      ];
      equal(corners, Array(4).fill(transparent ? 0 : 255));
      // トリミングではなく縮小: 中央矩形の内外が同じ相対位置に残る。
      if (transparent) {
        equal(alpha(Math.floor(width * .3), Math.floor(height * .3)), 255);
        equal(alpha(Math.floor(width * .2), Math.floor(height * .2)), 0);
        equal(alpha(Math.floor(width * .7), Math.floor(height * .7)), 255);
        equal(alpha(Math.floor(width * .8), Math.floor(height * .8)), 0);
      }
      // source は書き換えない。
      equal(
        await Deno.readFile(join(dir, "source", kind, "big.png")),
        input,
      );
    }
  }));

Deno.test("rejects smaller and wrong-ratio sources without writing", async () => {
  const { width, height } = KINDS.hammy;
  for (
    const [label, w, h] of [
      ["small", width / 2, height / 2],
      ["ratio", width + 16, height + 16],
      ["wide", width + 16, height],
      ["tall", width, height + 16],
      ["swapped", height, width],
    ] as const
  ) {
    await temporary(async (dir) => {
      await source(dir, `hammy/${label}.png`, await image("hammy", w, h));
      const result = await command(dir);
      equal(result.code, 1, result.text);
      ok(
        result.text.includes(`NG source/hammy/${label}.png size-mismatch `),
        result.text,
      );
      equal(await exists(join(dir, "export")), false);
    });
  }
});

Deno.test("copies exact-size sources byte for byte and replaces changed ones", () =>
  temporary(async (dir) => {
    // 再エンコードすると落ちる ancillary chunk を IEND の前に足す。
    const base = await image("creature");
    const extra = new Uint8Array([0, 0, 0, 0, 112, 97, 68, 100, 0, 0, 0, 0]);
    // CRC32("paDd")
    new DataView(extra.buffer).setUint32(8, crc32(extra.subarray(4, 8)));
    const data = new Uint8Array([
      ...base.subarray(0, -12),
      ...extra,
      ...base.subarray(-12),
    ]);
    await source(dir, "creature/same.png", data);
    const target = join(dir, "export", "creature", "same.png");
    for (const input of [data, base]) {
      await Deno.writeFile(join(dir, "source", "creature", "same.png"), input);
      const result = await command(dir);
      equal(result.code, 0, result.text);
      equal(await Deno.readFile(target), input);
    }
    equal(
      (await Array.fromAsync(Deno.readDir(join(target, "..")))).map((e) =>
        e.name
      ),
      ["same.png"],
    );
  }));

function crc32(data: Uint8Array): number {
  let crc = -1;
  for (const value of data) {
    crc ^= value;
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ (0xedb88320 & -(crc & 1));
  }
  return (crc ^ -1) >>> 0;
}

Deno.test("second run rewrites nothing and leaves git clean", () =>
  temporary(async (dir) => {
    await source(dir, "creature/same.png", await image("creature"));
    await source(
      dir,
      "creature/big.png",
      await image("creature", 1536, 1536),
    );
    await source(
      dir,
      "background/big.png",
      await image("background", 1776, 3840),
    );
    equal((await command(dir)).code, 0);
    await git(dir, "init", "-q");
    await git(dir, "add", "-A");
    await git(dir, "commit", "-qm", "first");
    const paths = [
      "creature/same.png",
      "creature/big.png",
      "background/big.png",
    ].map((path) => join(dir, "export", path));
    const old = new Date("2000-01-01T00:00:00Z");
    for (const path of paths) await Deno.utime(path, old, old);
    // sips の出力に時刻が入る場合も検出できるように秒をまたぐ。
    await new Promise((resolve) => setTimeout(resolve, 1100));
    const result = await command(dir);
    equal(result.code, 0, result.text);
    for (const path of paths) {
      equal((await Deno.stat(path)).mtime, old, path);
    }
    equal(await git(dir, "status", "--porcelain", "-uall"), "");
  }));

Deno.test("does not write images that fail checkImage but writes the rest", () =>
  temporary(async (dir) => {
    await source(
      dir,
      "creature/a-opaque.png",
      await image("creature", 1024, 1024, false),
    );
    await source(
      dir,
      "creature/b-opaque-big.png",
      await image("creature", 1536, 1536, false),
    );
    await source(
      dir,
      "creature/c-broken.png",
      new TextEncoder().encode("not png"),
    );
    await source(dir, "creature/z-good.png", await image("creature"));
    const result = await command(dir);
    equal(result.code, 1, result.text);
    for (
      const line of [
        "a-opaque.png corner-opaque",
        "b-opaque-big.png corner-opaque",
        "c-broken.png not-png",
      ]
    ) ok(result.text.includes(`NG source/creature/${line}`), result.text);
    equal(
      (await tree(join(dir, "export"))).map(([path]) => path),
      ["creature/", "creature/z-good.png"],
    );
  }));

Deno.test("reports missing sidecar, bad names, unknown kinds and nesting", () =>
  temporary(async (dir) => {
    const data = await image("creature");
    await source(dir, "creature/no-sidecar.png", data, false);
    const bad = [
      "creature/Upper.png",
      "creature/upper-ext.PNG",
      "creature/1st.png",
      "creature/deep/name.png",
      "unknown/name.png",
      "root.png",
    ];
    for (const path of bad) await source(dir, path, data);
    await source(dir, "creature/good.png", data);
    const result = await command(dir);
    equal(result.code, 1, result.text);
    ok(
      result.text.includes(
        "NG source/creature/no-sidecar.png missing-source ",
      ),
      result.text,
    );
    for (const path of bad) {
      ok(result.text.includes(`NG source/${path} bad-name `), result.text);
    }
    equal(
      (await tree(join(dir, "export"))).map(([path]) => path),
      ["creature/", "creature/good.png"],
    );
  }));

Deno.test("never writes through symlinks at or below export", async () => {
  const data = await image("creature");
  for (const level of ["export", "kind", "file", "dangling"]) {
    await temporary(async (dir) => {
      const assets = join(dir, "assets"), outside = join(dir, "outside");
      await source(assets, "creature/good.png", data);
      await Deno.mkdir(join(outside, "creature"), { recursive: true });
      const file = join(outside, "creature", "good.png");
      if (level !== "dangling") await Deno.writeTextFile(file, "keep");
      const links = {
        export: [outside, join(assets, "export")],
        kind: [join(outside, "creature"), join(assets, "export", "creature")],
        file: [file, join(assets, "export", "creature", "good.png")],
        dangling: [file, join(assets, "export", "creature", "good.png")],
      };
      const [target, link] = links[level as keyof typeof links];
      await Deno.mkdir(join(link, ".."), { recursive: true });
      await Deno.symlink(target, link);
      const before = await tree(outside);
      const result = await command(assets);
      equal(result.code, 1, result.text);
      ok(
        result.text.includes("NG source/creature/good.png export-failed "),
        result.text,
      );
      equal(await tree(outside), before, level);
      ok((await Deno.lstat(link)).isSymlink);
    });
  }
});

Deno.test("does not read symlinked sources", async () => {
  const data = await image("creature");
  for (const level of ["source", "kind", "file", "sidecar"]) {
    await temporary(async (dir) => {
      const assets = join(dir, "assets"), outside = join(dir, "outside");
      await source(outside, "creature/good.png", data);
      const path = {
        source: "source",
        kind: "source/creature",
        file: "source/creature/good.png",
        sidecar: "source/creature/good.json",
      }[level]!;
      if (level === "file" || level === "sidecar") {
        await source(assets, "creature/good.png", data);
        await Deno.remove(join(assets, path));
      }
      await Deno.mkdir(join(assets, path, ".."), { recursive: true });
      await Deno.symlink(join(outside, path), join(assets, path));
      const result = await command(assets);
      equal(result.code, 1, `${level}: ${result.text}`);
      ok(result.text.includes("NG source"), result.text);
      equal(await exists(join(assets, "export")), false);
    });
  }
});

Deno.test("a write failure does not stop other files", () =>
  temporary(async (dir) => {
    const data = await image("creature");
    await source(dir, "creature/a-blocked.png", data);
    await source(dir, "creature/b-good.png", data);
    await Deno.mkdir(join(dir, "export", "creature", "a-blocked.png"), {
      recursive: true,
    });
    const result = await command(dir);
    equal(result.code, 1, result.text);
    ok(
      result.text.includes("NG source/creature/a-blocked.png export-failed "),
      result.text,
    );
    equal(
      await Deno.readFile(join(dir, "export", "creature", "b-good.png")),
      data,
    );
  }));

Deno.test("runs checkAssets over the whole export", () =>
  temporary(async (dir) => {
    await Deno.mkdir(join(dir, "export", "creature"), { recursive: true });
    await Deno.writeFile(
      join(dir, "export", "creature", "orphan.png"),
      await image("creature"),
    );
    const result = await command(dir);
    equal(result.code, 1, result.text);
    ok(
      result.text.startsWith("NG creature/orphan.png missing-source "),
      result.text,
    );
    ok(!result.text.includes("対象なし"), result.text);
  }));

Deno.test("absent or empty source succeeds with 対象なし", () =>
  temporary(async (dir) => {
    for (const path of [null, "source", "source/creature"]) {
      if (path) await Deno.mkdir(join(dir, path), { recursive: true });
      const result = await command(dir);
      equal(result.code, 0, result.text);
      equal(result.text.trim(), "対象なし");
    }
    equal(await exists(join(dir, "export")), false);
  }));

Deno.test("usage errors exit 2 and internal errors exit 1", () =>
  temporary(async (dir) => {
    for (
      const args of [
        ["--what"],
        ["--assets"],
        ["--assets", ""],
        [
          "--assets",
          "--other",
        ],
        ["--assets", dir, "extra"],
        [dir],
      ]
    ) {
      equal((await command(dir, args)).code, 2, args.join(" "));
    }
    const file = join(dir, "file");
    await Deno.writeTextFile(file, "not a directory");
    equal((await command(file)).code, 1);
  }));

Deno.test("a missing or non-directory --assets fails and creates nothing", () =>
  temporary(async (dir) => {
    await Deno.writeTextFile(join(dir, "file"), "not a directory");
    const before = await tree(dir);
    for (const name of ["missing", "file"]) {
      const result = await command(join(dir, name));
      equal(result.code, 1, result.text);
      ok(!result.text.includes("対象なし"), result.text);
      equal(await tree(dir), before);
    }
  }));

Deno.test("keeps each NG line on one line for names with newlines", () =>
  temporary(async (dir) => {
    await Deno.mkdir(join(dir, "export/creature"), { recursive: true });
    await Deno.writeTextFile(join(dir, "export/creature/c\nd\re.txt"), "x");
    await Deno.mkdir(join(dir, "source/creature"), { recursive: true });
    await Deno.writeTextFile(join(dir, "source/creature/f\ng\rh.png"), "x");
    const result = await command(dir);
    equal(result.code, 1, result.text);
    const lines = result.text.split(/[\r\n]/).filter(Boolean);
    // source の bad-name 1 件と export の 2 件。
    equal(lines.length, 3, result.text);
    for (const line of lines) ok(line.startsWith("NG "), result.text);
    ok(result.text.includes("source/creature/f g h.png"), result.text);
    ok(result.text.includes("creature/c d e.txt"), result.text);
  }));
