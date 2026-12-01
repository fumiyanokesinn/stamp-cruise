import { strictEqual as equal } from "node:assert";
import { ngLine } from "./report.ts";

Deno.test("ngLine replaces CR and LF in both path and message", () => {
  equal(
    ngLine({ path: "a\nb\rc", rule: "bad-name", message: "d\r\ne" }),
    "NG a b c bad-name d  e",
  );
});
