// Team ID の読み込み（D-111・D-300）。値は画面にもログにも出さない

import { readFileSync } from "node:fs";
import { join } from "node:path";

const KEY = "STAMPCRUISE_TEAM_ID";

export function loadTeamId(
  env: Record<string, string | undefined>,
  repoRoot: string,
): string | null {
  const value = env[KEY] ||
    readSigningLocal(join(repoRoot, "ios", "signing.local"));
  return value && /^[A-Z0-9]{10}$/.test(value) ? value : null;
}

// shell としては解釈せず、KEY=<値> の行だけを文字列として読む
function readSigningLocal(path: string): string | null {
  let text: string;
  try {
    text = readFileSync(path, "utf8");
  } catch (error) {
    if ((error as { code?: string }).code === "ENOENT") return null;
    throw error;
  }
  for (const line of text.split(/\r?\n/)) {
    const match = line.match(/^\s*STAMPCRUISE_TEAM_ID\s*=(.*)$/);
    if (match) return match[1].trim().replace(/^["']+|["']+$/g, "").trim();
  }
  return null;
}

export const TEAM_ID_HELP =
  `Team ID が見つかりません。次の手順で用意してください。
1. Xcode を開き、Settings… の Apple Accounts（古い版は Accounts）で Apple ID にログインする（無料の Apple ID でよい。Developer Program は不要）
2. 同じ画面でチーム「(Personal Team)」を選び、Manage Certificates… の ＋ から Apple Development の証明書を作る
3. Team ID を確かめる: キーチェーンアクセスで「Apple Development:」で始まる証明書を開き、「部署（OU）」の 10 文字を見る。ターミナルなら次を実行して、OU= の値を見る
   security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject
4. Team ID を置く: 環境変数 STAMPCRUISE_TEAM_ID、または ios/signing.local に次の 1 行を書く（.gitignore 済みで git に入らない。チャット・コミットに貼らない）
   STAMPCRUISE_TEAM_ID=<Team ID>`;
