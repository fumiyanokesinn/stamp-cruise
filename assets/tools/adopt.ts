// 採用: assets/work の画像と sidecar を assets/source/<kind>/ へ移す（D-401）。
import { fileURLToPath } from "node:url";
import { dirname, join, resolve, sep } from "node:path";
import { KINDS, NAME_RE } from "./lib/kinds.ts";

const USAGE =
  "Usage: adopt.ts --work <assets/work/…png> --name <名前> [--root <dir>]";

async function exists(path: string): Promise<boolean> {
  try {
    await Deno.lstat(path);
    return true;
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) return false;
    throw error;
  }
}

/**
 * 画像と sidecar を対で置く。どちらも既存のファイルは上書きせず
 * （AlreadyExists を投げる）、失敗したら片方だけを残さない。
 */
export async function installPair(
  pngFrom: string,
  pngTo: string,
  jsonTo: string,
  json: string,
): Promise<void> {
  // rename は既存ファイルを黙って置き換えるので、link を使う。
  await Deno.link(pngFrom, pngTo);
  try {
    const file = await Deno.open(jsonTo, { write: true, createNew: true });
    file.close();
    try {
      await Deno.writeTextFile(jsonTo, json);
    } catch (error) {
      await Deno.remove(jsonTo);
      throw error;
    }
  } catch (error) {
    await Deno.remove(pngTo);
    throw error;
  }
}

export async function adopt(
  root: string,
  work: string,
  name: string,
): Promise<string> {
  if (!NAME_RE.test(name)) {
    throw new Error(`名前は ${NAME_RE.source} に合わせてください: ${name}`);
  }
  const rootReal = await Deno.realPath(root);
  const given = resolve(rootReal, work);
  if (!given.endsWith(".png")) {
    throw new Error(`.png ではありません: ${work}`);
  }
  const png = await Deno.realPath(given);
  if (!png.startsWith(join(rootReal, "assets", "work") + sep)) {
    throw new Error(`assets/work/ の外です: ${work}`);
  }
  const json = given.replace(/\.png$/, ".json");
  for (const path of [given, json]) {
    if (!(await Deno.lstat(path)).isFile) {
      throw new Error(`通常ファイルではありません: ${path}`);
    }
  }
  const sidecar = JSON.parse(await Deno.readTextFile(json));
  const kind = sidecar?.kind;
  if (typeof kind !== "string" || !Object.hasOwn(KINDS, kind)) {
    throw new Error(`sidecar の kind が不正です: ${String(kind)}`);
  }
  const destination = join(rootReal, "assets", "source", kind);
  const pngTo = join(destination, `${name}.png`);
  const jsonTo = join(destination, `${name}.json`);
  for (const path of [pngTo, jsonTo]) {
    if (await exists(path)) {
      throw new Error(`同名のファイルがあります: ${path}`);
    }
  }
  await Deno.mkdir(destination, { recursive: true });
  await installPair(
    given,
    pngTo,
    jsonTo,
    JSON.stringify({ ...sidecar, name }, null, 2) + "\n",
  );
  // 採用先は対でそろった。work 側の後片付けの失敗では巻き戻さない。
  for (const path of [given, json]) {
    try {
      await Deno.remove(path);
    } catch (error) {
      console.error(
        `警告: 採用は完了。work のファイルを消せません: ${path}: ${error}`,
      );
    }
  }
  return `assets/source/${kind}/${name}.png`;
}

export async function main(args: string[]): Promise<number> {
  const options = new Map<string, string>();
  for (let i = 0; i < args.length; i += 2) {
    const flag = args[i], value = args[i + 1];
    if (
      !["--work", "--name", "--root"].includes(flag) || options.has(flag) ||
      !value || value.startsWith("--")
    ) {
      console.error(USAGE);
      return 2;
    }
    options.set(flag, value);
  }
  const work = options.get("--work"), name = options.get("--name");
  if (work === undefined || name === undefined) {
    console.error(USAGE);
    return 2;
  }
  try {
    const root = options.get("--root") ??
      dirname(dirname(dirname(fileURLToPath(import.meta.url))));
    console.log(await adopt(root, work, name));
    return 0;
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    return 1;
  }
}

if (import.meta.main) Deno.exit(await main(Deno.args));
