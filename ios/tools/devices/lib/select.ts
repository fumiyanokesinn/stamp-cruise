// 端末の選択（D-300）。知っている値だけを通す許可リスト。
// 画面に出す文字列（label・reason・raw・例外）に端末名・udid・identifier を入れない（D-111）

import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { type Runner, tool } from "./exec.ts";

export type Candidate = {
  id: string;
  udid: string;
  model: string;
  name: string;
  transport: "wired" | "localNetwork";
};

export type Excluded = { label: string; reason: string; raw: string };

type Screened = {
  candidates: Candidate[];
  excluded: Excluded[];
  simulators: number;
};

type Json = Record<string, unknown>;

function isObject(v: unknown): v is Json {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function objectOf(v: unknown): Json {
  return isObject(v) ? v : {};
}

function textOf(v: unknown): string {
  return typeof v === "string" ? v : "";
}

function rawOf(v: unknown): string {
  if (v === undefined) return "値なし";
  return typeof v === "object" && v !== null ? "形式違い" : String(v);
}

export function screen(listJson: unknown, filter: string[] | null): Screened {
  const root = objectOf(listJson);
  if (objectOf(root.info).outcome !== "success") {
    throw new Error("端末の一覧が成功していません（info.outcome）");
  }
  const devices = objectOf(root.result).devices;
  if (!Array.isArray(devices) || !devices.every(isObject)) {
    throw new Error("端末の一覧の形が違います（result.devices）");
  }

  const result: Screened = { candidates: [], excluded: [], simulators: 0 };
  for (const device of devices) {
    const hardware = objectOf(device.hardwareProperties);
    const connection = objectOf(device.connectionProperties);
    const properties = objectOf(device.deviceProperties);
    if (hardware.reality !== "physical") {
      result.simulators += 1;
      continue;
    }

    const label = textOf(hardware.marketingName) ||
      textOf(hardware.deviceType) || "不明な端末";
    const exclude = (reason: string, raw: unknown) => {
      result.excluded.push({ label, reason, raw: rawOf(raw) });
    };
    const { deviceType, udid } = hardware;
    const { pairingState, transportType, tunnelState } = connection;
    const { developerModeStatus } = properties;
    const id = textOf(device.identifier);

    if (deviceType !== "iPhone") {
      exclude("iPhone ではない", deviceType);
    } else if (pairingState !== "paired") {
      exclude("未ペアリング", pairingState);
    } else if (transportType !== "wired" && transportType !== "localNetwork") {
      exclude("接続方法が対象外", transportType);
    } else if (tunnelState !== "connected" && tunnelState !== "disconnected") {
      exclude("切断", tunnelState);
    } else if (developerModeStatus !== "enabled") {
      exclude("デベロッパモード OFF", developerModeStatus);
    } else if (!id) {
      exclude("端末の情報が足りない", "identifier なし");
    } else if (!textOf(udid)) {
      exclude("端末の情報が足りない", "udid なし");
    } else {
      const candidate: Candidate = {
        id,
        udid: textOf(udid),
        model: label,
        name: textOf(properties.name),
        transport: transportType,
      };
      if (filter === null || matches(candidate, filter)) {
        result.candidates.push(candidate);
      } else exclude("DEVICES の対象外", label);
    }
  }
  return result;
}

// 機種名は大文字小文字を無視した完全一致。端末名・identifier・udid は完全一致
function matches(c: Candidate, filter: string[]): boolean {
  return filter.some((v) =>
    v.toLowerCase() === c.model.toLowerCase() || v === c.name || v === c.id ||
    v === c.udid
  );
}

export function applyLock(
  c: Candidate,
  lockJson: unknown | null,
): Excluded | null {
  const passcodeRequired = objectOf(objectOf(lockJson).result).passcodeRequired;
  if (passcodeRequired === false) return null;
  if (passcodeRequired === true) {
    return { label: c.model, reason: "ロック中", raw: "true" };
  }
  const raw = lockJson === null ? "取得失敗" : rawOf(passcodeRequired);
  return { label: c.model, reason: "応答なし", raw };
}

export async function discover(
  runner: Runner,
  env: Record<string, string | undefined>,
  filter: string[] | null,
): Promise<
  { selected: Candidate[]; excluded: Excluded[]; simulators: number }
> {
  const dir = await mkdtemp(join(tmpdir(), "stampcruise-devices-"));
  try {
    // 呼び出しごとに別のファイルにする（前の端末の結果を読まないように）
    const devicectl = async (
      args: string[],
      file: string,
    ): Promise<unknown> => {
      const path = join(dir, file);
      const { code } = await runner.run([
        ...tool("devicectl", env),
        ...args,
        "--json-output",
        path,
        "--quiet",
      ]);
      if (code !== 0) {
        throw new Error(`devicectl が終了コード ${code} で失敗しました`);
      }
      const text = await readFile(path, "utf8");
      try {
        return JSON.parse(text);
      } catch {
        // JSON.parse のメッセージは中身の一部を含むので引き継がない
        throw new Error("devicectl の出力が JSON ではありません");
      }
    };

    const screened = screen(
      await devicectl(["list", "devices"], "list.json"),
      filter,
    );
    const selected: Candidate[] = [];
    const excluded = [...screened.excluded];
    for (const [index, candidate] of screened.candidates.entries()) {
      let lock: unknown | null;
      try {
        lock = await devicectl(
          [
            "device",
            "info",
            "lockState",
            "--device",
            candidate.id,
            "--timeout",
            "10",
          ],
          `lock-${index}.json`,
        );
      } catch {
        lock = null;
      }
      const reason = applyLock(candidate, lock);
      if (reason) excluded.push(reason);
      else selected.push(candidate);
    }
    return { selected, excluded, simulators: screened.simulators };
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}

export function labels(selected: Candidate[]): string[] {
  const seen = new Map<string, number>();
  return selected.map(({ model }) => {
    if (selected.filter((c) => c.model === model).length === 1) return model;
    const n = (seen.get(model) ?? 0) + 1;
    seen.set(model, n);
    return `${model} (${n})`;
  });
}

export function excludedLines(
  r: { excluded: Excluded[]; simulators: number },
): string[] {
  const lines = r.excluded.map((e) =>
    `除外: ${e.label} — ${e.reason}（${e.raw}）`
  );
  if (r.simulators > 0) lines.push(`シミュレーター ${r.simulators} 台は対象外`);
  return lines;
}

export function parseFilter(v: string | undefined): string[] | null {
  const values = (v ?? "").split(",").map((s) => s.trim()).filter((s) =>
    s !== ""
  );
  return values.length > 0 ? values : null;
}
