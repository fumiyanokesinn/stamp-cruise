import assert from "node:assert/strict";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadTeamId, TEAM_ID_HELP } from "./config.ts";

// content が null なら signing.local を作らない
function withRepo(
  content: string | null,
  body: (repoRoot: string) => void,
): void {
  const root = mkdtempSync(join(tmpdir(), "config-test-"));
  try {
    mkdirSync(join(root, "ios"));
    if (content !== null) {
      writeFileSync(join(root, "ios", "signing.local"), content);
    }
    body(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

Deno.test("loadTeamId: 環境変数があればその値（ファイルより優先）", () => {
  withRepo("STAMPCRUISE_TEAM_ID=TESTTEAM02\n", (root) => {
    assert.equal(
      loadTeamId({ STAMPCRUISE_TEAM_ID: "TESTTEAM01" }, root),
      "TESTTEAM01",
    );
  });
});

Deno.test("loadTeamId: 環境変数がなければファイルの値（ほかの行は無視）", () => {
  const content =
    "# comment\nOTHER=1\nSTAMPCRUISE_TEAM_ID=TESTTEAM02\nnot a line\n";
  withRepo(content, (root) => {
    assert.equal(loadTeamId({}, root), "TESTTEAM02");
    assert.equal(loadTeamId({ STAMPCRUISE_TEAM_ID: "" }, root), "TESTTEAM02");
  });
});

Deno.test("loadTeamId: 前後の空白と引用符を除く", () => {
  for (
    const line of [
      '  STAMPCRUISE_TEAM_ID = "TESTTEAM02"  ',
      "STAMPCRUISE_TEAM_ID='TESTTEAM02'",
      "STAMPCRUISE_TEAM_ID=  TESTTEAM02\r",
    ]
  ) {
    withRepo(
      `${line}\n`,
      (root) => assert.equal(loadTeamId({}, root), "TESTTEAM02", line),
    );
  }
});

Deno.test("loadTeamId: どちらも無ければ null", () => {
  withRepo(null, (root) => assert.equal(loadTeamId({}, root), null));
  withRepo("OTHER=TESTTEAM02\n# STAMPCRUISE_TEAM_ID=TESTTEAM02\n", (root) => {
    assert.equal(loadTeamId({}, root), null);
  });
});

Deno.test("loadTeamId: 形式違い（9 文字・11 文字・小文字・空）は null", () => {
  for (const value of ["TESTTEAM0", "TESTTEAM012", "testteam01", ""]) {
    withRepo(null, (root) => {
      assert.equal(
        loadTeamId({ STAMPCRUISE_TEAM_ID: value }, root),
        null,
        `env: ${value}`,
      );
    });
    withRepo(`STAMPCRUISE_TEAM_ID=${value}\n`, (root) => {
      assert.equal(loadTeamId({}, root), null, `file: ${value}`);
    });
  }
});

Deno.test("loadTeamId: ファイルを shell として実行しない", () => {
  withRepo(null, (root) => {
    const marker = join(root, "executed");
    const file = join(root, "ios", "signing.local");

    writeFileSync(file, `STAMPCRUISE_TEAM_ID=$(touch ${marker})\n`);
    assert.equal(loadTeamId({}, root), null);

    writeFileSync(file, `$(touch ${marker})\nSTAMPCRUISE_TEAM_ID=TESTTEAM02\n`);
    assert.equal(loadTeamId({}, root), "TESTTEAM02");

    assert.equal(existsSync(marker), false);
  });
});

Deno.test("TEAM_ID_HELP: 番号つきの手順と置き場所がある", () => {
  for (
    const part of [
      "1. ",
      "2. ",
      "3. ",
      "4. ",
      "Apple Accounts",
      "(Personal Team)",
      "Manage Certificates…",
      "部署（OU）",
      "openssl x509 -noout -subject",
      "STAMPCRUISE_TEAM_ID",
      "ios/signing.local",
    ]
  ) {
    assert.ok(TEAM_ID_HELP.includes(part), part);
  }
});
