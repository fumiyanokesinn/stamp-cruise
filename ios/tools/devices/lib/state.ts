// 端末ごとの署名期限の記録（repo の外。D-300「状態の置き場所」）
// 中身に identifier があるので、エラー文には記録の内容を含めない。

import { dirname } from "node:path";
import { parseIso } from "./expiry.ts";

export function stateRoot(env: Record<string, string | undefined>): string {
  if (env.STAMPCRUISE_STATE_DIR) return env.STAMPCRUISE_STATE_DIR;
  if (!env.HOME) throw new Error("HOME がありません");
  return `${env.HOME}/.local/state/stamp-cruise`;
}

export function signingPath(env: Record<string, string | undefined>): string {
  return `${stateRoot(env)}/devices/signing.json`;
}

export type DeviceRecord = {
  model: string;
  expiresAt: string;
  installedAt: string;
};

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function isRecord(v: unknown): v is DeviceRecord {
  return isObject(v) && typeof v.model === "string" && v.model !== "" &&
    typeof v.expiresAt === "string" && parseIso(v.expiresAt) !== null &&
    typeof v.installedAt === "string" && parseIso(v.installedAt) !== null;
}

export async function readState(
  path: string,
): Promise<Record<string, DeviceRecord>> {
  let text: string;
  try {
    text = await Deno.readTextFile(path);
  } catch (e) {
    if (e instanceof Deno.errors.NotFound) return {};
    throw e;
  }
  const broken = () => new Error(`署名期限の記録が壊れています: ${path}`);
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch {
    throw broken(); // JSON.parse の文は中身を引用するので捨てる
  }
  if (!isObject(data) || data.version !== 1 || !isObject(data.devices)) {
    throw broken();
  }
  if (!Object.values(data.devices).every(isRecord)) throw broken();
  return data.devices as Record<string, DeviceRecord>;
}

export async function recordInstall(
  path: string,
  id: string,
  rec: { model: string; expiresAt: Date; installedAt: Date },
): Promise<void> {
  const devices = await readState(path);
  devices[id] = {
    model: rec.model,
    expiresAt: rec.expiresAt.toISOString(),
    installedAt: rec.installedAt.toISOString(),
  };
  await Deno.mkdir(dirname(path), { recursive: true });
  const tmp = `${path}.${crypto.randomUUID()}.tmp`;
  try {
    await Deno.writeTextFile(
      tmp,
      JSON.stringify({ version: 1, devices }, null, 2) + "\n",
    );
    await Deno.rename(tmp, path);
  } catch (e) {
    await Deno.remove(tmp).catch(() => {});
    throw e;
  }
}
