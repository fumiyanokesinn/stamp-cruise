// ビルドした .app のプロビジョニングプロファイルから期限と登録済みの端末を読む（D-300）。
// security の出力には udid と Team ID があるので、エラー文に外部コマンドの出力を入れない（D-111）

import { join } from "node:path";
import { type Runner, tool } from "./exec.ts";
import { parseIso } from "./expiry.ts";

export async function readProfile(
  runner: Runner,
  env: Record<string, string | undefined>,
  appPath: string,
): Promise<{ expiresAt: Date; provisionedDevices: string[] }> {
  const decoded = await runner.run([
    ...tool("security", env),
    "cms",
    "-D",
    "-i",
    join(appPath, "embedded.mobileprovision"),
  ]);
  if (decoded.code !== 0) {
    throw new Error(`security が終了コード ${decoded.code} で失敗しました`);
  }

  // プロファイルは日付とバイナリを含み、全体は JSON に変換できないので、キーごとに取り出す
  const extract = async (
    key: string,
    format: "raw" | "json",
    type: "date" | "array",
  ) => {
    const { code, stdout } = await runner.run(
      [
        "/usr/bin/plutil",
        "-extract",
        key,
        format,
        "-expect",
        type,
        "-o",
        "-",
        "-",
      ],
      { stdin: decoded.stdout },
    );
    if (code !== 0) throw new Error(`プロファイルから ${key} を読めません`);
    return stdout;
  };

  const expiresAt = parseIso(
    (await extract("ExpirationDate", "raw", "date")).trim(),
  );
  if (!expiresAt) {
    throw new Error("プロファイルから ExpirationDate を読めません");
  }

  const json = await extract("ProvisionedDevices", "json", "array");
  let devices: unknown;
  try {
    devices = JSON.parse(json);
  } catch {
    devices = null; // JSON.parse の文は中身を引用するので捨てる
  }
  if (!Array.isArray(devices) || !devices.every((d) => typeof d === "string")) {
    throw new Error("プロファイルから ProvisionedDevices を読めません");
  }
  return { expiresAt, provisionedDevices: devices };
}
