import assert from "node:assert/strict";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import type { Runner } from "./exec.ts";
import {
  applyLock,
  type Candidate,
  discover,
  excludedLines,
  labels,
  parseFilter,
  screen,
} from "./select.ts";

const DATA = new URL("../testdata/devicectl/", import.meta.url);
const LISTS = [
  "list-empty.json",
  "list-wired-1.json",
  "list-wifi-1-unusable-1.json",
  "list-non-iphone.json",
];

function load(file: string) {
  return JSON.parse(readFileSync(new URL(file, DATA), "utf8"));
}

// テストデータにある端末名・udid・identifier の全部
function secrets(): string[] {
  const values = LISTS.flatMap((file) =>
    load(file).result.devices.flatMap(
      (d: {
        identifier: string;
        hardwareProperties: { udid: string };
        deviceProperties: { name: string };
      }) => [d.identifier, d.hardwareProperties.udid, d.deviceProperties.name],
    )
  );
  values.push(load("lock-unlocked.json").result.deviceIdentifier);
  return values;
}

function assertNoSecrets(output: string[]): void {
  const text = output.join("\n");
  for (const secret of secrets()) {
    assert.ok(!text.includes(secret), `出力に ${secret} がある`);
  }
}

type Lock = "unlocked" | "locked" | "exit" | "no-file" | "broken" | "throw";

// 引数を記録し、--json-output のパスに testdata を書くスタブ
function stub(list: string, lock: (id: string) => Lock = () => "unlocked") {
  const calls: string[][] = [];
  const outputs: string[] = [];
  const runner: Runner = {
    run(cmd) {
      calls.push(cmd);
      const path = cmd[cmd.indexOf("--json-output") + 1];
      outputs.push(path);
      const ok = { code: 0, stdout: "", stderr: "" };
      if (cmd.includes("list")) {
        writeFileSync(path, readFileSync(new URL(list, DATA)));
        return Promise.resolve(ok);
      }
      const kind = lock(cmd[cmd.indexOf("--device") + 1]);
      if (kind === "throw") return Promise.reject(new Error("起動できない"));
      if (kind === "broken") writeFileSync(path, "{");
      else if (kind !== "no-file") {
        const file = kind === "locked"
          ? "lock-locked.json"
          : "lock-unlocked.json";
        writeFileSync(path, readFileSync(new URL(file, DATA)));
      }
      return Promise.resolve(kind === "exit" ? { ...ok, code: 1 } : ok);
    },
  };
  return { runner, calls, outputs };
}

function phone(
  n: number,
  model = "iPhone 13",
  over: Record<string, unknown> = {},
) {
  return {
    identifier: `00000000-0000-0000-0000-${String(n).padStart(12, "0")}`,
    hardwareProperties: {
      deviceType: "iPhone",
      marketingName: model,
      reality: "physical",
      udid: `TEST-UDID-INLINE-${n}`,
    },
    connectionProperties: {
      pairingState: "paired",
      transportType: "localNetwork",
      tunnelState: "disconnected",
      ...over,
    },
    deviceProperties: {
      name: `Test Phone ${n}`,
      developerModeStatus: "enabled",
    },
  };
}

function listOf(...devices: unknown[]) {
  return { info: { outcome: "success" }, result: { devices } };
}

const EXPECTED = [
  {
    file: "list-empty.json",
    selected: [],
    lines: ["シミュレーター 2 台は対象外"],
  },
  { file: "list-wired-1.json", selected: ["iPhone 13"], lines: [] },
  {
    file: "list-wifi-1-unusable-1.json",
    selected: ["iPhone 14"],
    lines: ["除外: iPhone 13 — 切断（unavailable）"],
  },
  {
    file: "list-non-iphone.json",
    selected: ["iPhone 14"],
    lines: [
      "除外: iPad Air — iPhone ではない（iPad）",
      "除外: Apple Watch SE — iPhone ではない（appleWatch）",
      "除外: iPhone 12 — 未ペアリング（unpaired）",
      "除外: iPhone 15 — デベロッパモード OFF（disabled）",
    ],
  },
];

for (const { file, selected, lines } of EXPECTED) {
  Deno.test(`discover: ${file} の機種名と除外の行`, async () => {
    const result = await discover(stub(file).runner, {}, null);
    assert.deepEqual(labels(result.selected), selected);
    assert.deepEqual(excludedLines(result), lines);
  });
}

Deno.test("screen: 候補は JSON の値を持つ", () => {
  assert.deepEqual(screen(load("list-wired-1.json"), null), {
    candidates: [{
      id: "00000000-0000-0000-0000-000000000011",
      udid: "TEST-UDID-0011",
      model: "iPhone 13",
      name: "Test Phone A",
      transport: "wired",
    }],
    excluded: [],
    simulators: 0,
  });
});

Deno.test("screen: 知らない値・欠けた値は生の値を理由に入れて除外する", () => {
  const noMode = phone(3);
  const noModel = phone(4);
  const result = screen(
    listOf(
      phone(1, "iPhone 13", { transportType: "carrierPigeon" }),
      phone(2, "iPhone 13", { tunnelState: "connecting" }),
      {
        ...noMode,
        deviceProperties: { name: "Test Phone 3", developerModeStatus: null },
      },
      {
        ...noModel,
        hardwareProperties: { reality: "physical", udid: "TEST-UDID-INLINE-4" },
      },
      { ...phone(5), identifier: undefined },
    ),
    null,
  );
  assert.deepEqual(result.candidates, []);
  assert.deepEqual(excludedLines(result), [
    "除外: iPhone 13 — 接続方法が対象外（carrierPigeon）",
    "除外: iPhone 13 — 切断（connecting）",
    "除外: iPhone 13 — デベロッパモード OFF（null）",
    "除外: 不明な端末 — iPhone ではない（値なし）",
    "除外: iPhone 13 — 端末の情報が足りない（identifier なし）",
  ]);
});

Deno.test("screen: 成功でない・形が違う一覧は例外", () => {
  for (
    const bad of [
      null,
      [],
      {},
      { info: { outcome: "failed" }, result: { devices: [] } },
      { result: { devices: [] } },
      { info: { outcome: "success" } },
      { info: { outcome: "success" }, result: { devices: {} } },
      listOf("device"),
    ]
  ) {
    assert.throws(() => screen(bad, null), Error, JSON.stringify(bad));
  }
});

Deno.test("screen: DEVICES=iPhone 13 で絞る（機種名は大文字小文字を無視した完全一致）", () => {
  const list = listOf(
    phone(1, "iPhone 13"),
    phone(2, "iPhone 14"),
    phone(3, "iPhone 13 mini"),
  );
  for (const value of ["iPhone 13", "iphone 13"]) {
    const result = screen(list, parseFilter(value));
    assert.deepEqual(labels(result.candidates), ["iPhone 13"]);
    assert.deepEqual(excludedLines(result), [
      "除外: iPhone 14 — DEVICES の対象外（iPhone 14）",
      "除外: iPhone 13 mini — DEVICES の対象外（iPhone 13 mini）",
    ]);
  }
});

Deno.test("screen: DEVICES は端末名・identifier・udid でも指定でき、出力には出ない", () => {
  const list = listOf(phone(1), phone(2, "iPhone 14"));
  for (
    const value of [
      "Test Phone 2",
      "00000000-0000-0000-0000-000000000002",
      "TEST-UDID-INLINE-2",
    ]
  ) {
    const result = screen(list, [value]);
    assert.deepEqual(labels(result.candidates), ["iPhone 14"], value);
    assert.deepEqual(excludedLines(result), [
      "除外: iPhone 13 — DEVICES の対象外（iPhone 13）",
    ]);
  }
});

Deno.test("parseFilter: カンマ区切り。空なら null", () => {
  assert.equal(parseFilter(undefined), null);
  assert.equal(parseFilter(""), null);
  assert.equal(parseFilter(" , "), null);
  assert.deepEqual(parseFilter("iPhone 13, iPhone 14,"), [
    "iPhone 13",
    "iPhone 14",
  ]);
});

Deno.test("applyLock: false だけ使える。true はロック中、ほかは応答なし", () => {
  const c = screen(load("list-wired-1.json"), null).candidates[0];
  assert.equal(applyLock(c, load("lock-unlocked.json")), null);
  assert.deepEqual(applyLock(c, load("lock-locked.json")), {
    label: "iPhone 13",
    reason: "ロック中",
    raw: "true",
  });
  for (
    const [json, raw] of [
      [null, "取得失敗"],
      [{}, "値なし"],
      [{ result: {} }, "値なし"],
      [{ result: { passcodeRequired: "false" } }, "false"],
      [{ result: { passcodeRequired: { x: 1 } } }, "形式違い"],
    ] as const
  ) {
    assert.deepEqual(applyLock(c, json), {
      label: "iPhone 13",
      reason: "応答なし",
      raw,
    });
  }
});

Deno.test("labels: 同じ機種が複数あれば通し番号", () => {
  const { candidates } = screen(
    listOf(phone(1), phone(2, "iPhone 14"), phone(3)),
    null,
  );
  assert.deepEqual(labels(candidates), [
    "iPhone 13 (1)",
    "iPhone 14",
    "iPhone 13 (2)",
  ]);
  assert.deepEqual(labels([] as Candidate[]), []);
});

Deno.test("discover: 引数どおりに呼び、lockState は許可リストを通った端末だけ", async () => {
  const { runner, calls, outputs } = stub("list-non-iphone.json");
  await discover(runner, { STAMPCRUISE_DEVICECTL: "/stub/devicectl" }, null);
  assert.deepEqual(calls, [
    [
      "/stub/devicectl",
      "list",
      "devices",
      "--json-output",
      outputs[0],
      "--quiet",
    ],
    [
      "/stub/devicectl",
      "device",
      "info",
      "lockState",
      "--device",
      "00000000-0000-0000-0000-000000000033",
      "--timeout",
      "10",
      "--json-output",
      outputs[1],
      "--quiet",
    ],
  ]);
});

Deno.test("discover: 既定は xcrun devicectl。DEVICES の対象外には lockState を呼ばない", async () => {
  const { runner, calls } = stub("list-wired-1.json");
  const result = await discover(runner, {}, ["iPhone 14"]);
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0].slice(0, 4), [
    "xcrun",
    "devicectl",
    "list",
    "devices",
  ]);
  assert.deepEqual(result.selected, []);
});

Deno.test("discover: ロック中は理由の行になる", async () => {
  const result = await discover(
    stub("list-wired-1.json", () => "locked").runner,
    {},
    null,
  );
  assert.deepEqual(result.selected, []);
  assert.deepEqual(excludedLines(result), [
    "除外: iPhone 13 — ロック中（true）",
  ]);
});

for (const kind of ["exit", "no-file", "broken", "throw"] as const) {
  Deno.test(`discover: lockState の失敗（${kind}）は応答なし`, async () => {
    const result = await discover(
      stub("list-wired-1.json", () => kind).runner,
      {},
      null,
    );
    assert.deepEqual(result.selected, []);
    assert.deepEqual(excludedLines(result), [
      "除外: iPhone 13 — 応答なし（取得失敗）",
    ]);
  });
}

Deno.test("discover: 前の端末の lockState の結果を使い回さず、一時ファイルを消す", async () => {
  const list = listOf(phone(1), phone(2, "iPhone 14"));
  const { runner, outputs } = stub(
    "list-empty.json",
    (id) => id.endsWith("1") ? "unlocked" : "no-file",
  );
  const inline: Runner = {
    async run(cmd) {
      const result = await runner.run(cmd);
      if (cmd.includes("list")) {
        writeFileSync(
          cmd[cmd.indexOf("--json-output") + 1],
          JSON.stringify(list),
        );
      }
      return result;
    },
  };
  const result = await discover(inline, {}, null);
  assert.deepEqual(labels(result.selected), ["iPhone 13"]);
  assert.deepEqual(excludedLines(result), [
    "除外: iPhone 14 — 応答なし（取得失敗）",
  ]);
  assert.equal(new Set(outputs).size, 3);
  for (const path of outputs) assert.equal(existsSync(path), false);
  assert.equal(existsSync(new URL(".", `file://${outputs[0]}`)), false);
});

Deno.test("discover: list の失敗は例外。生の出力を含めず、一時ファイルを消す", async () => {
  const secret = "Test Phone A";
  for (
    const [code, content] of [
      [1, JSON.stringify(load("list-wired-1.json"))],
      [0, secret],
      [0, null],
    ] as const
  ) {
    let path = "";
    const runner: Runner = {
      run(cmd) {
        path = cmd[cmd.indexOf("--json-output") + 1];
        if (content !== null) writeFileSync(path, content);
        return Promise.resolve({ code, stdout: secret, stderr: secret });
      },
    };
    await assert.rejects(discover(runner, {}, null), (error: Error) => {
      assert.ok(!error.message.includes("Test Phone"), error.message);
      return true;
    });
    assert.equal(existsSync(path), false);
  }
});

Deno.test("excludedLines・labels の出力に端末名・udid・identifier が含まれない", async () => {
  const filters = [null, ["TEST-UDID-0011"], ["Test Phone B"], ["該当なし"]];
  for (const file of LISTS) {
    for (const filter of filters) {
      for (const lock of ["unlocked", "locked", "exit"] as const) {
        const result = await discover(
          stub(file, () => lock).runner,
          {},
          filter,
        );
        assertNoSecrets([...labels(result.selected), ...excludedLines(result)]);
      }
    }
  }
});
