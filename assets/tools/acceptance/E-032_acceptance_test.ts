// E-032 条件 1・2: 実装（e032_check.ts の checkE032・NAMES）を使って、コミット済みの実物の assets/ が
// 受入条件 1・2 を満たすことを確かめる。QA PM が実装と独立に書く受入テストではない（QA は自分で書く）。
// 検査は固定の語句の一覧と実物の assets/ だけで決まり、雛形（assets/prompts）は読まない。progress・ledger は渡さない。ネットワークと API キーを使わない。
import { deepStrictEqual as equal } from "node:assert";
import { dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { checkE032, NAMES } from "../e032_check.ts";

const ASSETS = dirname(fileURLToPath(new URL("..", import.meta.url)));

Deno.test("E-032 条件 1・2: 実物の assets/ が file-set と sidecar の検査を通る", async () => {
  const { violations, info } = await checkE032({ assets: ASSETS });
  equal(violations, []);
  const total = Object.values(NAMES).reduce((n, l) => n + l.length, 0);
  equal(total, 26);
  equal(info.includes("file-set files=78/78"), true, info.join("\n"));
  equal(info.includes("sidecar count=26/26"), true, info.join("\n"));
});
