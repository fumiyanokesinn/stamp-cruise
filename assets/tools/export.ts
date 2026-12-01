import { fileURLToPath } from "node:url";
import { join } from "node:path";
import { checkAssets, checkImage } from "./check.ts";
import { Kind, KINDS, NAME_RE } from "./lib/kinds.ts";
import { decodePng } from "./lib/png.ts";

type Violation = { path: string; rule: string; message: string };
// parts は source/ からの相対パス。
type Source = { parts: string[]; isFile: boolean };

async function lstat(path: string): Promise<Deno.FileInfo | undefined> {
  try {
    return await Deno.lstat(path);
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return;
    throw error;
  }
}

// source/ の PNG と、辿らないシンボリックリンクを集める。
async function findSources(
  root: string,
  failures: Violation[],
): Promise<Source[]> {
  const sources: Source[] = [];
  const fail = (parts: string[], rule: string, message: string) =>
    failures.push({
      path: ["source", ...parts].join("/"),
      rule,
      message,
    });
  async function walk(parts: string[]) {
    try {
      const entries = await Array.fromAsync(
        Deno.readDir(join(root, ...parts)),
      );
      entries.sort((a, b) => a.name.localeCompare(b.name));
      for (const entry of entries) {
        const child = [...parts, entry.name];
        if (entry.isDirectory) await walk(child);
        else if (/\.png$/i.test(entry.name)) {
          sources.push({ parts: child, isFile: entry.isFile });
        } else if (entry.isSymlink && !/\.json$/i.test(entry.name)) {
          fail(child, "extra-file", "シンボリックリンクは辿りません");
        }
      }
    } catch (error) {
      fail(
        parts,
        "read-failed",
        error instanceof Error ? error.message : String(error),
      );
    }
  }
  const stat = await lstat(root);
  if (!stat) return sources;
  if (stat.isDirectory) await walk([]);
  else fail([], "extra-file", "source は通常のディレクトリが必要です");
  return sources;
}

async function shrink(
  data: Uint8Array,
  width: number,
  height: number,
): Promise<Uint8Array> {
  const dir = await Deno.makeTempDir();
  try {
    const input = join(dir, "input.png"), output = join(dir, "output.png");
    await Deno.writeFile(input, data);
    // -z の引数は高さ、幅の順。--out が無いと入力を上書きする。
    const result = await new Deno.Command("/usr/bin/sips", {
      args: ["-z", String(height), String(width), input, "--out", output],
      stdout: "piped",
      stderr: "piped",
    }).output();
    if (!result.success) {
      throw new Error(
        `sips exit ${result.code}: ${new TextDecoder().decode(result.stderr)}`,
      );
    }
    return await Deno.readFile(output);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
}

// assets/export から書き込み先までにシンボリックリンクがあれば書かない。
async function write(assetsDir: string, parts: string[], data: Uint8Array) {
  let target = assetsDir;
  let stat: Deno.FileInfo | undefined;
  for (const part of ["export", ...parts]) {
    target = join(target, part);
    stat = await lstat(target);
    if (stat?.isSymlink) {
      throw new Error(`書き込み先がシンボリックリンクです: ${target}`);
    }
  }
  if (stat) {
    if (!stat.isFile) throw new Error("書き込み先が通常ファイルではありません");
    const current = await Deno.readFile(target);
    if (
      current.length === data.length && current.every((v, i) => v === data[i])
    ) return;
  }
  const dir = join(assetsDir, "export", ...parts.slice(0, -1));
  await Deno.mkdir(dir, { recursive: true });
  const temporary = join(dir, `.export-${crypto.randomUUID()}.tmp`);
  try {
    await Deno.writeFile(temporary, data, { createNew: true });
    await Deno.rename(temporary, target);
  } catch (error) {
    await Deno.remove(temporary).catch(() => {});
    throw error;
  }
}

async function exportOne(
  assetsDir: string,
  { parts, isFile }: Source,
): Promise<{ rule: string; message: string }[]> {
  const [kindName, file] = parts;
  const name = file?.replace(/\.png$/, "");
  if (
    parts.length !== 2 || !Object.hasOwn(KINDS, kindName) ||
    !file.endsWith(".png") || !NAME_RE.test(name)
  ) {
    return [{ rule: "bad-name", message: "<kind>/<名前>.png が必要です" }];
  }
  if (!isFile) {
    return [{ rule: "extra-file", message: "通常ファイルが必要です" }];
  }
  const sidecar = join(assetsDir, "source", kindName, `${name}.json`);
  if (!(await lstat(sidecar))?.isFile) {
    return [{
      rule: "missing-source",
      message: `通常ファイルの ${name}.json がありません`,
    }];
  }
  const kind = kindName as Kind;
  const spec = KINDS[kind];
  let data: Uint8Array = await Deno.readFile(
    join(assetsDir, "source", ...parts),
  );
  let size;
  try {
    size = await decodePng(data);
  } catch (error) {
    return [{
      rule: "not-png",
      message: error instanceof Error ? error.message : String(error),
    }];
  }
  const { width, height } = size;
  if (width !== spec.width || height !== spec.height) {
    if (
      width <= spec.width || height <= spec.height ||
      width * spec.height !== height * spec.width
    ) {
      return [{
        rule: "size-mismatch",
        message:
          `${width}x${height} は ${spec.width}x${spec.height} に縮小できません`,
      }];
    }
    data = await shrink(data, spec.width, spec.height);
  }
  const issues = await checkImage(kind, data);
  if (!issues.length) await write(assetsDir, parts, data);
  return issues;
}

async function exportAssets(
  assetsDir: string,
): Promise<{ violations: Violation[]; count: number }> {
  const violations: Violation[] = [];
  const sources = await findSources(join(assetsDir, "source"), violations);
  for (const source of sources) {
    const path = `source/${source.parts.join("/")}`;
    try {
      for (const issue of await exportOne(assetsDir, source)) {
        violations.push({ path, ...issue });
      }
    } catch (error) {
      violations.push({
        path,
        rule: "export-failed",
        message: error instanceof Error ? error.message : String(error),
      });
    }
  }
  return { violations, count: sources.length };
}

function report({ path, rule, message }: Violation) {
  console.log(
    `NG ${path.replace(/[\r\n]/g, " ")} ${rule} ${
      message.replace(/[\r\n]/g, " ")
    }`,
  );
}

if (import.meta.main) {
  const args = Deno.args;
  if (
    args.length !== 0 &&
    (args.length !== 2 || args[0] !== "--assets" || !args[1] ||
      args[1].startsWith("--"))
  ) {
    console.error("Usage: export.ts [--assets <dir>]");
    Deno.exit(2);
  }
  try {
    const assetsDir = args[1] ??
      fileURLToPath(new URL("../", import.meta.url));
    const exported = await exportAssets(assetsDir);
    exported.violations.forEach(report);
    // 書き出しに失敗があっても export 全体を検査する。
    const checked = await checkAssets(assetsDir);
    checked.violations.forEach(report);
    const failed = exported.violations.length + checked.violations.length > 0;
    if (!failed) {
      console.log(exported.count ? `PASS ${exported.count}` : "対象なし");
    }
    Deno.exit(failed ? 1 : 0);
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    Deno.exit(1);
  }
}
