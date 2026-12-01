import assert from "node:assert/strict";
import { addReinstallGate, gateText } from "./gates.ts";

const EXPIRES = new Date("2026-12-08T03:00:00Z");
const NOW = new Date("2026-12-07T15:30:00Z"); // JST では 12-08
const LINE =
  "- 入れ直し (2026-12-08, E-005) | 実機への入れ直し | 実機への入れ直し（iPhone 13、期限 2026-12-08 12:00）。Mac につないで `make install-devices`";

const REAL = await Deno.readTextFile(
  new URL("../testdata/loop/state/human-gates.md", import.meta.url),
);

const count = (s: string, part: string) => s.split(part).length - 1;

Deno.test("gateText: D-300 の文言", () => {
  assert.equal(
    gateText("iPhone 13", EXPIRES),
    "実機への入れ直し（iPhone 13、期限 2026-12-08 12:00）",
  );
});

Deno.test("addReinstallGate: （なし）だけの待ち一覧に D-300 の書式で足し、（なし）を消す", () => {
  const { md, added } = addReinstallGate(REAL, "iPhone 13", EXPIRES, NOW);
  assert.equal(added, true);
  assert.equal(md, REAL.replace("（なし）", LINE));
});

Deno.test("addReinstallGate: 既存の G 行（字下げの続きを含む）の後ろに足す", () => {
  const before =
    "# x\n\n## 待ち一覧\n\n- G-002 | a\n  - 続き\n\n\n## 解消済み\n\n- G-001\n";
  const { md } = addReinstallGate(before, "iPhone 13", EXPIRES, NOW);
  assert.equal(
    md,
    `# x\n\n## 待ち一覧\n\n- G-002 | a\n  - 続き\n${LINE}\n\n## 解消済み\n\n- G-001\n`,
  );
});

Deno.test("addReinstallGate: 空の節・最後の節でも空行を整える", () => {
  assert.equal(
    addReinstallGate("## 待ち一覧\n## 解消済み\n", "iPhone 13", EXPIRES, NOW)
      .md,
    `## 待ち一覧\n\n${LINE}\n\n## 解消済み\n`,
  );
  assert.equal(
    addReinstallGate("## 待ち一覧\n\n（なし）\n", "iPhone 13", EXPIRES, NOW).md,
    `## 待ち一覧\n\n${LINE}\n`,
  );
});

Deno.test("addReinstallGate: 同じ機種・同じ期限で 2 回足しても 1 件", () => {
  const first = addReinstallGate(REAL, "iPhone 13", EXPIRES, NOW);
  const second = addReinstallGate(
    first.md,
    "iPhone 13",
    EXPIRES,
    new Date("2026-12-09T00:00:00Z"),
  );
  assert.equal(second.added, false);
  assert.equal(second.md, first.md);
  assert.equal(count(second.md, gateText("iPhone 13", EXPIRES)), 1);
});

Deno.test("addReinstallGate: 解消済みにある同じ文言は足し直さない", () => {
  const before = `## 待ち一覧\n\n（なし）\n\n## 解消済み\n\n${LINE}\n`;
  assert.deepEqual(addReinstallGate(before, "iPhone 13", EXPIRES, NOW), {
    md: before,
    added: false,
  });
});

Deno.test("addReinstallGate: 期限や機種が違えば別の 1 件", () => {
  const later = new Date("2026-12-15T03:00:00Z");
  let md = addReinstallGate(REAL, "iPhone 13", EXPIRES, NOW).md;
  for (
    const [model, expires] of [["iPhone 13", later], [
      "iPhone 14",
      EXPIRES,
    ]] as const
  ) {
    const r = addReinstallGate(md, model, expires, NOW);
    assert.equal(r.added, true);
    md = r.md;
  }
  assert.equal(count(md, "- 入れ直し ("), 3);
});

Deno.test("addReinstallGate: 解消済みの節には足さず、そこの（なし）も残す", () => {
  const before = "## 待ち一覧\n\n（なし）\n\n## 解消済み\n\n（なし）\n";
  const { md } = addReinstallGate(before, "iPhone 13", EXPIRES, NOW);
  assert.equal(md, `## 待ち一覧\n\n${LINE}\n\n## 解消済み\n\n（なし）\n`);
});

Deno.test("addReinstallGate: 待ち一覧が無ければエラー", () => {
  assert.throws(
    () => addReinstallGate("## 解消済み\n", "iPhone 13", EXPIRES, NOW),
    /待ち一覧/,
  );
});
