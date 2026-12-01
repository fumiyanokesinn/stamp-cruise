import { fileURLToPath } from "node:url";
import { join, resolve } from "node:path";
import { checkAssets } from "./check.ts";
import { KINDS } from "./lib/kinds.ts";

const USAGE = "Usage: import.ts --catalog <….xcassets> [--assets <dir>]";

type File = { path: string; data: Uint8Array };
type Imageset = { path: string; files: File[] };

function parseArgs(
  args: string[],
): { catalog: string; assets?: string } | undefined {
  const values = new Map<string, string>();
  for (let i = 0; i < args.length; i += 2) {
    const [flag, value] = [args[i], args[i + 1]];
    if (
      (flag !== "--catalog" && flag !== "--assets") || values.has(flag) ||
      !value || value.startsWith("--")
    ) return;
    values.set(flag, value);
  }
  const catalog = values.get("--catalog");
  if (!catalog) return;
  return { catalog, assets: values.get("--assets") };
}

async function lstatIfExists(
  path: string,
): Promise<Deno.FileInfo | undefined> {
  try {
    return await Deno.lstat(path);
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return;
    throw error;
  }
}

async function readImagesets(
  assetsDir: string,
  catalog: string,
): Promise<Imageset[]> {
  const imagesets: Imageset[] = [];
  for (const kind of Object.keys(KINDS)) {
    const directory = join(assetsDir, "export", kind);
    if (!await lstatIfExists(directory)) continue;
    const names = [];
    for await (const entry of Deno.readDir(directory)) {
      if (entry.isFile && entry.name.endsWith(".png")) names.push(entry.name);
    }
    for (const name of names.sort()) {
      const id = `${kind}-${name.slice(0, -4)}`;
      const path = join(catalog, `${id}.imageset`);
      const contents = {
        images: [{ filename: `${id}.png`, idiom: "universal" }],
        info: { author: "xcode", version: 1 },
      };
      imagesets.push({
        path,
        files: [
          {
            path: join(path, `${id}.png`),
            data: await Deno.readFile(join(directory, name)),
          },
          {
            path: join(path, "Contents.json"),
            data: new TextEncoder().encode(
              JSON.stringify(contents, null, 2) + "\n",
            ),
          },
        ],
      });
    }
  }
  return imagesets;
}

/** Returns the files that need writing. Throws before anything is written. */
async function plan(catalog: string, imagesets: Imageset[]): Promise<File[]> {
  const existing = new Map<string, string>();
  for await (const entry of Deno.readDir(catalog)) {
    existing.set(entry.name.toLowerCase(), entry.name);
  }
  const changed: File[] = [];
  for (const { path, files } of imagesets) {
    const target = path.slice(catalog.length + 1);
    // On a case-insensitive volume this would be another element's directory.
    const actual = existing.get(target.toLowerCase());
    if (actual !== undefined && actual !== target) {
      throw new Error(`大文字小文字だけが違う要素があります: ${actual}`);
    }
    const stat = await lstatIfExists(path);
    if (!stat) {
      changed.push(...files);
      continue;
    }
    if (!stat.isDirectory) {
      throw new Error(`imageset がディレクトリではありません: ${path}`);
    }
    const present = new Set<string>();
    for await (const entry of Deno.readDir(path)) {
      if (
        !entry.isFile || !files.some((f) => f.path === join(path, entry.name))
      ) {
        throw new Error(
          `imageset に想定外の要素があります: ${join(path, entry.name)}`,
        );
      }
      present.add(join(path, entry.name));
    }
    for (const file of files) {
      if (present.has(file.path)) {
        const current = await Deno.readFile(file.path);
        if (
          current.length === file.data.length &&
          current.every((value, i) => value === file.data[i])
        ) continue;
      }
      changed.push(file);
    }
  }
  return changed;
}

// Replace by rename so that a hard link to an outside file is not written through.
async function replace({ path, data }: File) {
  const temporary = `${path}.${crypto.randomUUID()}.tmp`;
  try {
    await Deno.writeFile(temporary, data, { createNew: true });
    await Deno.rename(temporary, path);
  } catch (error) {
    await Deno.remove(temporary).catch(() => {});
    throw error;
  }
}

async function main(args: string[]): Promise<number> {
  const options = parseArgs(args);
  if (!options) {
    console.error(USAGE);
    return 2;
  }
  // resolve() drops a trailing slash, which would make lstat follow a symlink.
  const catalog = resolve(options.catalog);
  if (!catalog.endsWith(".xcassets")) {
    console.error(`カタログの拡張子は .xcassets が必要です: ${catalog}`);
    console.error(USAGE);
    return 2;
  }
  if (!(await lstatIfExists(catalog))?.isDirectory) {
    console.error(
      `カタログは既存のディレクトリが必要です（リンク不可）: ${catalog}`,
    );
    return 1;
  }
  const assets = options.assets ??
    fileURLToPath(new URL("../", import.meta.url));
  const result = await checkAssets(assets);
  for (const issue of result.violations) {
    console.log(
      `NG ${issue.path} ${issue.rule} ${issue.message.replace(/[\r\n]/g, " ")}`,
    );
  }
  if (result.violations.length) return 1;
  if (!result.count) {
    console.log("対象なし");
    return 0;
  }
  const imagesets = await readImagesets(assets, catalog);
  const changed = await plan(catalog, imagesets);
  for (const { path } of imagesets) await Deno.mkdir(path, { recursive: true });
  for (const file of changed) await replace(file);
  console.log(`PASS ${imagesets.length}`);
  return 0;
}

if (import.meta.main) {
  try {
    Deno.exit(await main(Deno.args));
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    Deno.exit(1);
  }
}
