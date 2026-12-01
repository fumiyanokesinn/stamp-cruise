// human-gates.md の待ち一覧に入れ直しの 1 件を足す（D-112・D-300）

import { formatJst } from "./expiry.ts";

const HEADING = "## 待ち一覧";

export function gateText(model: string, expiresAt: Date): string {
  return `実機への入れ直し（${model}、期限 ${formatJst(expiresAt)}）`;
}

export function addReinstallGate(
  md: string,
  model: string,
  expiresAt: Date,
  now: Date,
): { md: string; added: boolean } {
  const lines = md.split("\n");
  const start = lines.findIndex((l) => l.trimEnd() === HEADING);
  if (start < 0) throw new Error(`human-gates に「${HEADING}」がありません`);
  const text = gateText(model, expiresAt);
  if (md.includes(text)) return { md, added: false };

  const next = lines.findIndex((l, i) => i > start && l.startsWith("## "));
  const end = next < 0 ? lines.length : next;
  const body = lines.slice(start + 1, end).filter((l) =>
    l.trim() !== "（なし）"
  );
  while (body.length > 0 && body[0].trim() === "") body.shift();
  while (body.length > 0 && body[body.length - 1].trim() === "") body.pop();

  const today = formatJst(now).slice(0, 10);
  const line =
    `- 入れ直し (${today}, E-005) | 実機への入れ直し | ${text}。Mac につないで \`make install-devices\``;
  // 末尾の "" は、次の見出しの前の空行（最後の節ならファイル末尾の改行）になる
  const result = [
    ...lines.slice(0, start + 1),
    "",
    ...body,
    line,
    "",
    ...lines.slice(end),
  ];
  return { md: result.join("\n"), added: true };
}
