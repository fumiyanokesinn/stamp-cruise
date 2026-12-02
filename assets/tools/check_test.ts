import { deepStrictEqual as equal, ok, rejects } from "node:assert";
import { deflateSync } from "node:zlib";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { checkAssets, checkImage } from "./check.ts";
import { Kind, KINDS, MAX_BYTES } from "./lib/kinds.ts";
import { decodePng, encodePng } from "./lib/png.ts";

const cli = fileURLToPath(new URL("./check.ts", import.meta.url));
const decoder = new TextDecoder();

async function temporary(run: (dir: string) => Promise<void>) {
  const dir = await Deno.makeTempDir();
  try {
    await run(dir);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
}

async function command(dir: string, args = ["--assets", dir]) {
  const output = await new Deno.Command(Deno.execPath(), {
    args: ["run", "--no-config", "--no-lock", "--allow-read", cli, ...args],
    stdout: "piped",
    stderr: "piped",
  }).output();
  return {
    code: output.code,
    text: decoder.decode(output.stdout) + decoder.decode(output.stderr),
  };
}

function pixels(
  width: number,
  height: number,
  transparent: boolean,
): Uint8Array {
  const rgba = new Uint8Array(width * height * 4);
  for (let i = 0; i < width * height; i++) {
    rgba[i * 4] = 30;
    rgba[i * 4 + 1] = 70;
    rgba[i * 4 + 2] = 110;
    rgba[i * 4 + 3] = !transparent || (i >= width && i < width * height / 2)
      ? 255
      : 0;
  }
  return rgba;
}

async function valid(kind: Kind): Promise<Uint8Array> {
  const { width, height, transparent } = KINDS[kind];
  return await encodePng(width, height, pixels(width, height, transparent));
}

async function fixture(
  dir: string,
  path: string,
  data: Uint8Array,
  source = true,
) {
  const parts = path.split("/");
  parts.pop();
  await Deno.mkdir(join(dir, "export", ...parts), { recursive: true });
  await Deno.writeFile(join(dir, "export", path), data);
  if (source) {
    await Deno.mkdir(join(dir, "source", ...parts), { recursive: true });
    await Deno.writeFile(
      join(dir, "source", path.replace(/\.png$/i, ".png")),
      data,
    );
    await Deno.writeTextFile(
      join(dir, "source", path.replace(/\.png$/i, ".json")),
      "{}",
    );
  }
}

async function violation(dir: string, path: string, rules: string[]) {
  const result = await command(dir);
  equal(result.code, 1, result.text);
  const lines = result.text.trim().split("\n").filter((line) =>
    line.startsWith("NG ")
  );
  equal(
    lines.map((line) => line.split(" ")[2]).sort(),
    [...rules].sort(),
    result.text,
  );
  for (const line of lines) ok(line.startsWith(`NG ${path} `), result.text);
}

// Independent PNG fixture writer: chooses each row's filter and supports RGB.
function chunk(type: string, data: Uint8Array): Uint8Array {
  const result = new Uint8Array(data.length + 12),
    view = new DataView(result.buffer);
  view.setUint32(0, data.length);
  result.set(new TextEncoder().encode(type), 4);
  result.set(data, 8);
  let crc = -1;
  for (const value of result.subarray(4, data.length + 8)) {
    crc ^= value;
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ (0xedb88320 & -(crc & 1));
  }
  view.setUint32(data.length + 8, (crc ^ -1) >>> 0);
  return result;
}

function assemble(parts: Uint8Array[]): Uint8Array {
  const result = new Uint8Array(
    parts.reduce((sum, item) => sum + item.length, 0),
  );
  let offset = 0;
  for (const item of parts) {
    result.set(item, offset);
    offset += item.length;
  }
  return result;
}

function png(
  width: number,
  height: number,
  rgb: Uint8Array,
  channels = 4,
  filter = 0,
  extras: Uint8Array[] = [],
  interlace = 0,
  rawOverride?: Uint8Array,
): Uint8Array {
  const header = new Uint8Array(13), view = new DataView(header.buffer);
  view.setUint32(0, width);
  view.setUint32(4, height);
  header[8] = 8;
  header[9] = channels === 4 ? 6 : 2;
  header[12] = interlace;
  const stride = width * channels, raw = new Uint8Array((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = filter;
    for (let x = 0; x < stride; x++) {
      const i = y * stride + x;
      const a = x < channels ? 0 : rgb[i - channels];
      const b = y === 0 ? 0 : rgb[i - stride];
      const c = x < channels || y === 0 ? 0 : rgb[i - stride - channels];
      const p = a + b - c,
        distances = [Math.abs(p - a), Math.abs(p - b), Math.abs(p - c)];
      const paeth = [a, b, c][distances.indexOf(Math.min(...distances))];
      const predictor = [0, a, b, Math.floor((a + b) / 2), paeth][filter] ?? 0;
      raw[y * (stride + 1) + x + 1] = rgb[i] - predictor;
    }
  }
  return assemble([
    new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", header),
    ...extras,
    chunk("IDAT", deflateSync(rawOverride ?? raw)),
    chunk("IEND", new Uint8Array()),
  ]);
}

Deno.test("CLI accepts every kind with read permission only", async () => {
  await temporary(async (dir) => {
    for (const kind of Object.keys(KINDS) as Kind[]) {
      await fixture(dir, `${kind}/good.png`, await valid(kind));
    }
    const result = await command(dir);
    equal(result.code, 0, result.text);
    equal(result.text.trim(), "PASS 4");
    equal((await checkAssets(dir)).count, 4);
  });
});

Deno.test("CLI absent and empty export, DS_Store, usage and internal errors", async () => {
  await temporary(async (dir) => {
    for (let state = 0; state < 3; state++) {
      const result = await command(dir);
      equal(result.code, 0, result.text);
      ok(result.text.includes("対象なし"));
      await Deno.mkdir(join(dir, "export"), { recursive: true });
      if (state === 1) {
        await Deno.writeTextFile(join(dir, "export", ".DS_Store"), "ignore");
      }
    }
    for (
      const args of [["--what"], ["--assets"], ["--assets", dir, "extra"], [
        "--assets",
        "--other",
      ], [dir]]
    ) {
      equal((await command(dir, args)).code, 2);
    }
    await Deno.remove(join(dir, "export"), { recursive: true });
    await Deno.writeTextFile(join(dir, "export"), "bad root");
    equal((await command(dir)).code, 1);
    // A file used as assetsDir triggers an internal filesystem error.
    equal((await command(join(dir, "export"))).code, 2);
    // Default assets directory is derived from the module, not cwd.
    const result = await command(dir, []);
    equal(result.code, 0, result.text);
  });
});

Deno.test("(a) not-png", () =>
  temporary(async (dir) => {
    await fixture(dir, "creature/bad.png", new TextEncoder().encode("not png"));
    await violation(dir, "creature/bad.png", ["not-png"]);
  }));

for (const [alpha, rules] of [[0, []], [8, []], [9, ["corner-opaque"]]] as const) {
  Deno.test(`(b) corner alpha ${alpha} ${rules.length ? "fails" : "passes"}`, () =>
    temporary(async (dir) => {
      const { width, height } = KINDS.creature;
      const rgba = pixels(width, height, true);
      rgba[3] = alpha;
      await fixture(
        dir,
        "creature/corner.png",
        await encodePng(width, height, rgba),
      );
      if (rules.length) {
        await violation(dir, "creature/corner.png", [...rules]);
      } else {
        equal(await checkAssets(dir), { violations: [], count: 1 });
      }
    }));
}

Deno.test("(b) corner-opaque checks each of the four corners", () =>
  temporary(async (dir) => {
    const { width, height } = KINDS.creature;
    const corners = [0, width - 1, (height - 1) * width, width * height - 1];
    for (const [n, corner] of corners.entries()) {
      const rgba = pixels(width, height, true);
      rgba[corner * 4 + 3] = 9;
      await fixture(
        dir,
        `creature/c${n}.png`,
        await encodePng(width, height, rgba),
      );
      await violation(dir, `creature/c${n}.png`, ["corner-opaque"]);
      await Deno.remove(join(dir, "source", "creature", `c${n}.png`));
      await Deno.remove(join(dir, "export", "creature", `c${n}.png`));
    }
  }));

Deno.test("(c) coverage", () =>
  temporary(async (dir) => {
    await fixture(
      dir,
      "creature/empty.png",
      await encodePng(1024, 1024, new Uint8Array(1024 * 1024 * 4)),
    );
    await violation(dir, "creature/empty.png", ["coverage"]);
  }));

Deno.test("(d) one translucent background pixel", () =>
  temporary(async (dir) => {
    const { width, height } = KINDS.background;
    const rgba = pixels(width, height, false);
    rgba[width * 4 + 3] = 254;
    await fixture(
      dir,
      "background/translucent.png",
      await encodePng(width, height, rgba),
    );
    await violation(dir, "background/translucent.png", ["bg-translucent"]);
  }));

Deno.test("(e) size-mismatch", () =>
  temporary(async (dir) => {
    await fixture(
      dir,
      "creature/small.png",
      await encodePng(20, 20, pixels(20, 20, true)),
    );
    await violation(dir, "creature/small.png", ["size-mismatch"]);
  }));

Deno.test("(f) too-large-bytes without malformed data", () =>
  temporary(async (dir) => {
    const data = await valid("creature");
    const padded = assemble([
      data.subarray(0, 33),
      chunk("paDd", new Uint8Array(MAX_BYTES)),
      data.subarray(33),
    ]);
    await fixture(dir, "creature/large.png", padded);
    await violation(dir, "creature/large.png", ["too-large-bytes"]);
  }));

Deno.test("(g) too-large-edge", () =>
  temporary(async (dir) => {
    // An edge above 3840 necessarily also differs from every kind's fixed size.
    await fixture(
      dir,
      "creature/wide.png",
      await encodePng(3841, 4, pixels(3841, 4, true)),
    );
    await violation(dir, "creature/wide.png", [
      "too-large-edge",
      "size-mismatch",
    ]);
  }));

Deno.test("(h) bad-name variants", async () => {
  const data = await valid("creature");
  for (
    const path of [
      "creature/Upper.png",
      "creature/with space.png",
      "creature/日本語.png",
      "unknown/name.png",
      "creature/deep/name.png",
      "root.png",
      "creature/name.PNG",
    ]
  ) {
    await temporary(async (dir) => {
      await fixture(dir, path, data);
      const result = await command(dir);
      equal(result.code, 1, result.text);
      ok(result.text.includes(`NG ${path} bad-name`), result.text);
      equal((await checkAssets(dir)).violations.map((v) => v.rule), [
        "bad-name",
      ]);
    });
  }
});

Deno.test("(i) extra-file and symlinks", async () => {
  await temporary(async (dir) => {
    // Non-PNG extensions also violate the required <name>.png shape.
    await fixture(dir, "creature/note.txt", new Uint8Array(), false);
    await violation(dir, "creature/note.txt", ["extra-file", "bad-name"]);
  });
  for (const directory of [false, true]) {
    await temporary(async (dir) => {
      await Deno.mkdir(join(dir, "export", "creature"), { recursive: true });
      const target = join(dir, "target");
      if (directory) await Deno.mkdir(target);
      else await Deno.writeTextFile(target, "not read");
      await Deno.symlink(target, join(dir, "export", "creature", "link.png"));
      await violation(dir, "creature/link.png", ["extra-file"]);
    });
  }
});

Deno.test("(j) missing-source image and sidecar", async () => {
  for (const missing of ["png", "json"]) {
    await temporary(async (dir) => {
      await fixture(dir, "creature/source.png", await valid("creature"));
      await Deno.remove(join(dir, "source", "creature", `source.${missing}`));
      await violation(dir, "creature/source.png", ["missing-source"]);
    });
  }
});

Deno.test("fully opaque RGBA creature fails corners and coverage", () =>
  temporary(async (dir) => {
    await fixture(
      dir,
      "creature/opaque.png",
      await encodePng(1024, 1024, pixels(1024, 1024, false)),
    );
    await violation(dir, "creature/opaque.png", ["corner-opaque", "coverage"]);
  }));

Deno.test("coverage inclusive boundaries and alpha 128 threshold", async () => {
  // 20x20 gives integer counts at exactly 5% and 95%; size-mismatch is expected.
  for (
    const [count, fails] of [[19, true], [20, false], [380, false], [
      381,
      true,
    ]] as const
  ) {
    const rgba = new Uint8Array(20 * 20 * 4);
    // Fill exactly count noncorner pixels, avoiding top/bottom corners.
    let filled = 0;
    for (let i = 0; i < 400; i++) {
      if ([0, 19, 380, 399].includes(i)) continue;
      rgba[i * 4 + 3] = filled++ < count ? 128 : 127;
    }
    const issues = await checkImage("creature", await encodePng(20, 20, rgba));
    equal(
      issues.map((v) => v.rule).sort(),
      fails ? ["coverage", "size-mismatch"] : ["size-mismatch"],
    );
  }
});

Deno.test("checks every file and reports dimensions/bytes even when decoding fails", () =>
  temporary(async (dir) => {
    const base = png(1, 1, new Uint8Array(4));
    const header = base.slice(16, 29);
    new DataView(header.buffer).setUint32(0, 0xffffffff);
    const broken = assemble([
      base.subarray(0, 8),
      chunk("IHDR", header),
      base.subarray(33),
    ]);
    const padded = new Uint8Array(MAX_BYTES + 1);
    padded.set(broken);
    await fixture(dir, "creature/a.png", padded);
    await fixture(dir, "creature/z.png", new Uint8Array());
    const result = await checkAssets(dir);
    equal(result.count, 2);
    equal(
      result.violations.filter((v) => v.path === "creature/a.png").map((v) =>
        v.rule
      ).sort(),
      ["not-png", "size-mismatch", "too-large-bytes", "too-large-edge"],
    );
    ok(
      result.violations.some((v) =>
        v.path === "creature/z.png" && v.rule === "not-png"
      ),
    );
    const cliResult = await command(dir);
    equal(cliResult.code, 1);
    ok(cliResult.text.includes("creature/z.png not-png"));
  }));

Deno.test("PNG RGB/RGBA filters 0–4 reconstruct exact pixels", async () => {
  for (const channels of [3, 4]) {
    const input = new Uint8Array(7 * 5 * channels);
    for (let i = 0; i < input.length; i++) {
      input[i] = (i * 73 + Math.floor(i / 7) * 29) % 256;
    }
    const expected = new Uint8Array(7 * 5 * 4);
    for (let i = 0; i < 35; i++) {
      expected.set(input.subarray(i * channels, i * channels + 3), i * 4);
      expected[i * 4 + 3] = channels === 3 ? 255 : input[i * channels + 3];
    }
    for (let filter = 0; filter <= 4; filter++) {
      const decoded = await decodePng(png(7, 5, input, channels, filter));
      equal(decoded, { width: 7, height: 5, rgba: expected });
    }
  }
});

Deno.test("PNG encode roundtrip and sips-produced image", () =>
  temporary(async (dir) => {
    const rgba = pixels(7, 5, true), data = await encodePng(7, 5, rgba);
    equal((await decodePng(data)).rgba, rgba);
    const input = join(dir, "input.png"), output = join(dir, "output.png");
    await Deno.writeFile(input, data);
    const result = await new Deno.Command("/usr/bin/sips", {
      args: ["-s", "format", "png", input, "--out", output],
      stdout: "piped",
      stderr: "piped",
    }).output();
    equal(result.code, 0, decoder.decode(result.stderr));
    equal(await decodePng(await Deno.readFile(output)), {
      width: 7,
      height: 5,
      rgba,
    });
  }));

Deno.test("PNG rejects unsupported formats, corruption and unsafe allocations", async () => {
  const rgba = pixels(7, 5, true), data = png(7, 5, rgba);
  const cases = [
    new Uint8Array(),
    data.subarray(1),
    data.subarray(0, 20),
    data.subarray(0, data.length - 1),
    png(7, 5, rgba, 4, 0, [], 1),
    png(7, 5, rgba, 4, 0, [chunk("tRNS", new Uint8Array(6))]),
    png(7, 5, new Uint8Array(7 * 5 * 3), 3, 0, [
      chunk("tRNS", new Uint8Array(6)),
    ]),
    png(7, 5, rgba, 4, 5),
    png(7, 5, rgba, 4, 0, [chunk("PLTE", new Uint8Array(2))]),
    png(7, 5, rgba, 4, 0, [chunk("bad!", new Uint8Array())]),
    png(7, 5, rgba, 4, 0, [chunk("ABCD", new Uint8Array())]),
    png(7, 5, rgba, 4, 0, [], 0, new Uint8Array(2)),
    png(7, 5, rgba, 4, 0, [], 0, new Uint8Array(1000)),
    png(0, 0, new Uint8Array()),
    assemble([data, new Uint8Array([0])]),
  ];
  const damaged = data.slice();
  damaged[40] ^= 1;
  cases.push(damaged);
  // IDAT's declared length must not extend past the input.
  const badLength = data.slice();
  new DataView(badLength.buffer).setUint32(33, 0xffffffff);
  cases.push(badLength);
  const header = data.slice(16, 29);
  new DataView(header.buffer).setUint32(0, 0xffffffff);
  cases.push(
    assemble([data.subarray(0, 8), chunk("IHDR", header), data.subarray(33)]),
  );
  for (const [index, field] of [[8, 16], [9, 0], [9, 3], [10, 1], [11, 1]]) {
    const header = data.slice(16, 29);
    header[index] = field;
    cases.push(
      assemble([data.subarray(0, 8), chunk("IHDR", header), data.subarray(33)]),
    );
  }
  for (const bad of cases) await rejects(() => decodePng(bad));
  await rejects(() => encodePng(7, 5, new Uint8Array(3)));
});

Deno.test("CLI rejects a missing or non-directory --assets with exit 2", () =>
  temporary(async (dir) => {
    const file = join(dir, "file");
    await Deno.writeTextFile(file, "not a directory");
    for (const path of [join(dir, "missing"), file]) {
      const output = await new Deno.Command(Deno.execPath(), {
        args: [
          "run",
          "--no-config",
          "--no-lock",
          "--allow-read",
          cli,
          "--assets",
          path,
        ],
        stdout: "piped",
        stderr: "piped",
      }).output();
      equal(output.code, 2, path);
      equal(decoder.decode(output.stdout), "");
      ok(decoder.decode(output.stderr).includes(path));
    }
    const empty = join(dir, "empty");
    await Deno.mkdir(empty);
    const result = await command(empty);
    equal(result.code, 0, result.text);
    equal(result.text, "対象なし\n");
  }));

Deno.test("CLI keeps each NG line on one line for names with newlines", () =>
  temporary(async (dir) => {
    await Deno.mkdir(join(dir, "export/creature"), { recursive: true });
    await Deno.writeTextFile(join(dir, "export/creature/a\nb\rc.txt"), "x");
    const result = await command(dir);
    equal(result.code, 1, result.text);
    // bad-name と extra-file の 2 件。
    const lines = result.text.split(/[\r\n]/).filter(Boolean);
    equal(lines.length, 2, result.text);
    for (const line of lines) {
      ok(line.startsWith("NG creature/a b c.txt "), result.text);
    }
  }));

Deno.test("planet is 1024x1024 transparent and checked like creature", async () => {
  equal(KINDS.planet, { width: 1024, height: 1024, transparent: true });
  equal(await checkImage("planet", await valid("planet")), []);
  const opaque = await encodePng(1024, 1024, pixels(1024, 1024, false));
  const rules = (await checkImage("planet", opaque)).map((i) => i.rule);
  ok(rules.includes("corner-opaque"), rules.join());
  ok(rules.includes("coverage"), rules.join());
});
