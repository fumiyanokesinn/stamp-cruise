import { fileURLToPath } from "node:url";
import { join } from "node:path";
import {
  Kind,
  KINDS,
  MAX_BYTES,
  MAX_COVERAGE,
  MAX_EDGE,
  MIN_COVERAGE,
  NAME_RE,
} from "./lib/kinds.ts";
import { decodePng } from "./lib/png.ts";
import { ngLine, Violation } from "./lib/report.ts";

/** 透過 kind の四隅に許す alpha の上限（D-065。発光の裾の 1 画素で落とさない） */
const CORNER_MAX_ALPHA = 8;

type Issue = { rule: string; message: string };

function headerDimensions(
  data: Uint8Array,
): { width: number; height: number } | undefined {
  if (
    data.length >= 24 &&
    [137, 80, 78, 71, 13, 10, 26, 10].every((v, i) => data[i] === v) &&
    new TextDecoder().decode(data.subarray(12, 16)) === "IHDR"
  ) {
    const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
    return { width: view.getUint32(16), height: view.getUint32(20) };
  }
}

export async function checkImage(
  kind: Kind,
  data: Uint8Array,
): Promise<Issue[]> {
  const issues: Issue[] = [];
  const add = (rule: string, message: string) => issues.push({ rule, message });
  if (data.length > MAX_BYTES) {
    add("too-large-bytes", `${data.length} bytes > ${MAX_BYTES}`);
  }
  // Read an available IHDR even if later chunks or pixel data are damaged.
  const header = headerDimensions(data);
  if (header) {
    const { width, height } = header;
    if (width !== KINDS[kind].width || height !== KINDS[kind].height) {
      add(
        "size-mismatch",
        `${width}x${height}, expected ${KINDS[kind].width}x${
          KINDS[kind].height
        }`,
      );
    }
    if (Math.max(width, height) > MAX_EDGE) {
      add("too-large-edge", `${width}x${height} > ${MAX_EDGE}px`);
    }
  }
  let image;
  try {
    image = await decodePng(data);
  } catch (error) {
    add("not-png", error instanceof Error ? error.message : String(error));
    return issues;
  }
  const { width, height, rgba } = image;
  if (KINDS[kind].transparent) {
    const corners = [0, width - 1, (height - 1) * width, width * height - 1];
    if (corners.some((i) => rgba[i * 4 + 3] > CORNER_MAX_ALPHA)) {
      add("corner-opaque", "四隅は alpha 8 以下が必要です");
    }
    let covered = 0;
    for (let i = 3; i < rgba.length; i += 4) if (rgba[i] >= 128) covered++;
    const coverage = covered / (width * height);
    if (coverage < MIN_COVERAGE || coverage > MAX_COVERAGE) {
      add(
        "coverage",
        `coverage ${coverage}, expected ${MIN_COVERAGE}–${MAX_COVERAGE}`,
      );
    }
  } else {
    for (let i = 3; i < rgba.length; i += 4) {
      if (rgba[i] < 255) {
        add("bg-translucent", "background は全画素 alpha 255 が必要です");
        break;
      }
    }
  }
  return issues;
}

export async function checkAssets(
  assetsDir: string,
): Promise<{ violations: Violation[]; count: number }> {
  // 指定の誤りを「対象なし」にしない。
  let assets: Deno.FileInfo;
  try {
    assets = await Deno.stat(assetsDir);
  } catch (error) {
    if (!(error instanceof Deno.errors.NotFound)) throw error;
    throw new Error(`assets のディレクトリがありません: ${assetsDir}`);
  }
  if (!assets.isDirectory) {
    throw new Error(`assets がディレクトリではありません: ${assetsDir}`);
  }
  const violations: Violation[] = [];
  let count = 0;
  const root = join(assetsDir, "export");
  try {
    const stat = await Deno.lstat(root);
    if (!stat.isDirectory || stat.isSymlink) {
      return {
        violations: [{
          path: "export",
          rule: "extra-file",
          message: "export must be a directory",
        }],
        count: 1,
      };
    }
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return { violations, count };
    throw error;
  }
  async function walk(relative: string) {
    const entries = [];
    for await (const entry of Deno.readDir(join(root, relative))) {
      entries.push(entry);
    }
    entries.sort((a, b) => a.name.localeCompare(b.name));
    for (const entry of entries) {
      if (entry.name === ".DS_Store") continue;
      const path = relative ? `${relative}/${entry.name}` : entry.name;
      if (entry.isDirectory && !entry.isSymlink) {
        await walk(path);
        continue;
      }
      count++;
      const add = (rule: string, message: string) =>
        violations.push({ path, rule, message });
      const parts = path.split("/");
      const kind = parts[0];
      const knownKind = Object.hasOwn(KINDS, kind);
      const name = entry.name.replace(/\.png$/i, "");
      if (
        parts.length !== 2 || !knownKind || !entry.name.endsWith(".png") ||
        !NAME_RE.test(name)
      ) {
        add("bad-name", "<kind>/<名前>.png が必要です");
      }
      if (entry.isSymlink || !entry.isFile || !/\.png$/i.test(entry.name)) {
        add("extra-file", "PNG の通常ファイルだけを置いてください");
        continue;
      }
      const data = await Deno.readFile(join(root, path));
      if (knownKind) {
        for (const issue of await checkImage(kind as Kind, data)) {
          violations.push({ path, ...issue });
        }
      } else {
        if (data.length > MAX_BYTES) {
          add("too-large-bytes", `${data.length} bytes > ${MAX_BYTES}`);
        }
        const header = headerDimensions(data);
        if (header && Math.max(header.width, header.height) > MAX_EDGE) {
          add("too-large-edge", `> ${MAX_EDGE}px`);
        }
        try {
          await decodePng(data);
        } catch {
          add("not-png", "PNG を復号できません");
        }
      }
      const missing: string[] = [];
      for (const extension of ["png", "json"]) {
        const source = join(
          assetsDir,
          "source",
          relative,
          `${name}.${extension}`,
        );
        try {
          if (!(await Deno.stat(source)).isFile) missing.push(extension);
        } catch (error) {
          if (error instanceof Deno.errors.NotFound) missing.push(extension);
          else throw error;
        }
      }
      if (missing.length) {
        add("missing-source", `source の ${missing.join(", ")} がありません`);
      }
    }
  }
  await walk("");
  return { violations, count };
}

if (import.meta.main) {
  try {
    const args = Deno.args;
    if (
      args.length !== 0 &&
      (args.length !== 2 || args[0] !== "--assets" || !args[1] ||
        args[1].startsWith("--"))
    ) {
      console.error("Usage: check.ts [--assets <dir>]");
      Deno.exit(2);
    }
    const result = await checkAssets(
      args[1] ?? fileURLToPath(new URL("../", import.meta.url)),
    );
    for (const issue of result.violations) console.log(ngLine(issue));
    if (!result.count) console.log("対象なし");
    else if (!result.violations.length) console.log(`PASS ${result.count}`);
    Deno.exit(result.violations.length ? 1 : 0);
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    Deno.exit(2);
  }
}
