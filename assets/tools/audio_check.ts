// 効果音（CAF）と BGM（M4A）の検査（D-146・D-419・D-420）。macOS の afinfo・afconvert を呼ぶ。
import { basename, extname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { ngLine, Violation } from "./lib/report.ts";

// D-146 (1)
export const SE_RANGES: Record<string, [number, number]> = {
  "stamp.caf": [0.15, 0.8],
  "alldone.caf": [1.0, 3.0],
  "arrival.caf": [1.0, 4.0],
  "discovery.caf": [0.5, 3.0],
  "tap.caf": [0.03, 0.25],
};
export const BGM_NAMES = ["lounge.m4a", "voyage.m4a"] as const;
const BGM_RANGE: [number, number] = [60, 240];
// D-146 (2)
const SE_MAX_BYTES = 512 * 1024;
const BGM_MAX_BYTES = 6 * 1024 * 1024;
const SAMPLE_RATE = 44100;
const BGM_KBPS: [number, number] = [128, 192];
// D-146 (3)
const SE_PEAK_MAX = -1;
const SE_RMS: [number, number] = [-24, -12];
const SE_LEAD_SILENCE_MAX_MS = 20;
const BGM_PEAK_MAX = -3;
const BGM_RMS: [number, number] = [-30, -20];
const SILENCE_DB = -60;
// D-146 (4)
const LICENSE_KEYS = [
  "file",
  "title",
  "author",
  "source_url",
  "license",
  "license_url",
  "commercial_use",
  "redistribution",
  "attribution_required",
  "attribution_text",
  "downloaded_at",
  "modifications",
];
const LICENSES_OK = ["CC0", "CC BY 3.0", "CC BY 4.0"];

const GROUPS = ["format", "volume", "license", "file-set"] as const;
type Group = (typeof GROUPS)[number];
const RULE_GROUP: Record<string, Group> = {
  "file-set": "file-set",
  format: "format",
  size: "format",
  duration: "format",
  peak: "volume",
  rms: "volume",
  "lead-silence": "volume",
  "license-keys": "license",
  "license-value": "license",
  "license-attribution": "license",
  "license-files": "license",
};

const repoAssets = fileURLToPath(new URL("../", import.meta.url));

type Kind = "se" | "bgm";
type Info = {
  fileType: string;
  codec: string;
  bits: number | null;
  channels: number;
  sampleRate: number;
  duration: number;
  bitrateKbps: number;
};
type Volume = { peak: number; rms: number; leadMs: number };
type Measure = Record<string, number | undefined>;

class UsageError extends Error {}

async function run(cmd: string, args: string[]) {
  try {
    const out = await new Deno.Command(cmd, {
      args,
      stdout: "piped",
      stderr: "piped",
    }).output();
    const td = new TextDecoder();
    return {
      ok: out.success,
      stdout: td.decode(out.stdout),
      stderr: td.decode(out.stderr),
    };
  } catch (e) {
    if (
      e instanceof Deno.errors.NotFound ||
      e instanceof Deno.errors.PermissionDenied
    ) {
      throw new UsageError(`${cmd} を実行できない: ${e.message}`);
    }
    throw e;
  }
}

/** afinfo の出力を読む。読めなければ null。 */
export async function readInfo(path: string): Promise<Info | null> {
  const r = await run("afinfo", [path]);
  if (!r.ok) return null;
  const t = r.stdout;
  const type = t.match(/^File type ID:\s*(\S+)/m)?.[1];
  const fmt = t.match(/^Data format:\s*(\d+) ch,\s*(\d+) Hz,\s*(.+)$/m);
  const dur = t.match(/^estimated duration:\s*([\d.]+) sec/m)?.[1];
  const br = t.match(/^bit rate:\s*(\d+) bits per second/m)?.[1];
  if (!type || !fmt || !dur) return null;
  // LPCM 16 bit は "Int16, interleaved" または "lpcm (0x..) 16-bit little-endian signed integer"、AAC は "aac (0x..) ..."
  const rest = fmt[3].trim();
  const codec = rest.split(/[\s,]+/)[0];
  const bits = /^Int(\d+)\b/.exec(rest)?.[1] ??
    (/(\d+)-bit .*signed integer/.exec(rest)?.[1]);
  return {
    fileType: type,
    codec,
    bits: bits ? Number(bits) : null,
    channels: Number(fmt[1]),
    sampleRate: Number(fmt[2]),
    duration: Number(dur),
    bitrateKbps: br ? Number(br) / 1000 : 0,
  };
}

const toDb = (v: number) => (v <= 0 ? -Infinity : 20 * Math.log10(v));

/** WAV(LEI16) の data チャンクを読み、全チャンネルのサンプルをまとめて測る。 */
export function measurePcm(
  wav: Uint8Array,
  kind: Kind,
  sampleRate: number,
  channels: number,
): Volume {
  const dv = new DataView(wav.buffer, wav.byteOffset, wav.byteLength);
  let pos = 12;
  let start = -1;
  let len = 0;
  while (pos + 8 <= wav.length) {
    const id = String.fromCharCode(...wav.subarray(pos, pos + 4));
    const size = dv.getUint32(pos + 4, true);
    if (id === "data") {
      start = pos + 8;
      len = Math.min(size, wav.length - start);
      break;
    }
    pos += 8 + size + (size % 2);
  }
  if (start < 0) throw new Error("WAV に data が無い");
  const n = Math.floor(len / 2);
  const gate = 10 ** (SILENCE_DB / 20);
  let peak = 0;
  let firstLoud = -1;
  let lastLoud = -1;
  const abs = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const a = Math.abs(dv.getInt16(start + i * 2, true)) / 32768;
    abs[i] = a;
    if (a > peak) peak = a;
    if (a >= gate) {
      if (firstLoud < 0) firstLoud = i;
      lastLoud = i;
    }
  }
  const from = kind === "se" ? Math.max(firstLoud, 0) : 0;
  const to = kind === "se" ? lastLoud : n - 1;
  let sum = 0;
  let count = 0;
  if (kind === "se" ? firstLoud >= 0 : n > 0) {
    for (let i = from; i <= to; i++) {
      sum += abs[i] * abs[i];
      count++;
    }
  }
  const frames = firstLoud < 0 ? n : firstLoud;
  return {
    peak: toDb(peak),
    rms: count ? toDb(Math.sqrt(sum / count)) : -Infinity,
    leadMs: (Math.floor(frames / channels) / sampleRate) * 1000,
  };
}

async function measureVolume(
  path: string,
  kind: Kind,
  info: Info,
  tmp: string,
): Promise<Volume | null> {
  const out = join(tmp, `${crypto.randomUUID()}.wav`);
  const r = await run("afconvert", [
    "-f",
    "WAVE",
    "-d",
    "LEI16",
    "-c",
    String(info.channels),
    path,
    out,
  ]);
  if (!r.ok) return null;
  return measurePcm(
    await Deno.readFile(out),
    kind,
    info.sampleRate,
    info.channels,
  );
}

const fmtNum = (
  v: number,
  digits = 2,
) => (Number.isFinite(v) ? v.toFixed(digits) : v > 0 ? "inf" : "-inf");

function kindOf(path: string): Kind | null {
  const ext = extname(path).toLowerCase();
  return ext === ".caf" ? "se" : ext === ".m4a" ? "bgm" : null;
}

function durationRange(kind: Kind, path: string): [number, number] | null {
  return kind === "bgm" ? BGM_RANGE : SE_RANGES[basename(path)] ?? null;
}

export type Result = { violations: Violation[]; lines: string[] };

/** 1 ファイルの format・size・duration・volume。groups に無い群は出さない（測定は常に出す）。 */
async function checkFile(
  path: string,
  kind: Kind,
  tmp: string,
  v: Violation[],
  lines: string[],
) {
  const ng = (rule: string, message: string) => v.push({ path, rule, message });
  const info = await readInfo(path);
  const size = (await Deno.stat(path)).size;
  if (!info) {
    ng("format", "afinfo が読めない（音のファイルでない）");
    return;
  }
  const m: Measure = {
    duration_s: info.duration,
    size_bytes: size,
  };
  if (kind === "se") {
    if (info.fileType !== "caff") {
      ng("format", `コンテナが CAF でない（${info.fileType}）`);
    }
    if (info.bits !== 16) {
      ng(
        "format",
        `LPCM 16 bit でない（${info.codec}・${info.bits ?? "不明"} bit）`,
      );
    }
    if (info.channels !== 1) {
      ng("format", `モノラルでない（${info.channels} ch）`);
    }
    if (size > SE_MAX_BYTES) ng("size", `${size} バイトで 512 KB を超える`);
  } else {
    if (info.fileType !== "m4af") {
      ng("format", `コンテナが M4A でない（${info.fileType}）`);
    }
    if (info.codec !== "aac") ng("format", `AAC-LC でない（${info.codec}）`);
    if (info.channels !== 2) {
      ng("format", `ステレオでない（${info.channels} ch）`);
    }
    if (info.bitrateKbps < BGM_KBPS[0] || info.bitrateKbps > BGM_KBPS[1]) {
      ng(
        "format",
        `ビットレート ${
          fmtNum(info.bitrateKbps, 1)
        } kbps が 128〜192 kbps の外`,
      );
    }
    if (size > BGM_MAX_BYTES) ng("size", `${size} バイトで 6 MB を超える`);
  }
  if (info.sampleRate !== SAMPLE_RATE) {
    ng("format", `サンプルレート ${info.sampleRate} Hz が 44100 Hz でない`);
  }
  const range = durationRange(kind, path);
  if (range && (info.duration < range[0] || info.duration > range[1])) {
    ng(
      "duration",
      `長さ ${fmtNum(info.duration)} 秒が ${range[0]}〜${range[1]} 秒の外`,
    );
  }
  if (!range) {
    ng(
      "duration",
      "名前が D-146 の音（stamp・alldone・arrival・discovery・tap・lounge・voyage）でなく長さの範囲が決まらない",
    );
  }

  const containerOk = info.fileType === (kind === "se" ? "caff" : "m4af");
  const vol = containerOk ? await measureVolume(path, kind, info, tmp) : null;
  if (vol) {
    m.peak_dbfs = vol.peak;
    m.rms_dbfs = vol.rms;
    if (kind === "se") m.lead_silence_ms = vol.leadMs;
    const [peakMax, rmsR] = kind === "se"
      ? [SE_PEAK_MAX, SE_RMS]
      : [BGM_PEAK_MAX, BGM_RMS];
    if (!(vol.peak <= peakMax)) {
      ng("peak", `ピーク ${fmtNum(vol.peak)} dBFS が ${peakMax} dBFS を超える`);
    }
    if (!(vol.rms >= rmsR[0] && vol.rms <= rmsR[1])) {
      ng(
        "rms",
        `RMS ${fmtNum(vol.rms)} dBFS が ${rmsR[0]}〜${rmsR[1]} dBFS の外`,
      );
    }
    if (kind === "se" && !(vol.leadMs <= SE_LEAD_SILENCE_MAX_MS)) {
      ng(
        "lead-silence",
        `先頭の無音 ${
          fmtNum(vol.leadMs, 1)
        } ms が ${SE_LEAD_SILENCE_MAX_MS} ms を超える`,
      );
    }
  } else if (containerOk) {
    ng("format", "WAV に変換して音量を測れない");
  }
  m.bitrate_kbps = info.bitrateKbps;
  m.channels = info.channels;
  m.sample_rate = info.sampleRate;
  const order = [
    "duration_s",
    "size_bytes",
    "peak_dbfs",
    "rms_dbfs",
    "lead_silence_ms",
    "bitrate_kbps",
    "channels",
    "sample_rate",
  ];
  const body = order
    .filter((k) => m[k] !== undefined)
    .map((k) =>
      `${k}=${
        k.endsWith("_bytes") || k === "channels" || k === "sample_rate"
          ? m[k]
          : fmtNum(m[k]!, k === "duration_s" ? 3 : 2)
      }`
    )
    .join(" ");
  lines.push(`MEASURE ${path} ${body}`);
}

async function listNames(dir: string): Promise<string[] | null> {
  try {
    const names: string[] = [];
    for await (const e of Deno.readDir(dir)) {
      if (e.name !== ".DS_Store") names.push(e.name);
    }
    return names.sort();
  } catch (e) {
    if (
      e instanceof Deno.errors.NotFound ||
      e instanceof Deno.errors.NotADirectory
    ) return null;
    throw e;
  }
}

async function checkFileSet(assets: string, audioDir: string, v: Violation[]) {
  const wantSe = Object.keys(SE_RANGES);
  const wantBgm = [...BGM_NAMES] as string[];
  for (const [sub, want] of [["se", wantSe], ["bgm", wantBgm]] as const) {
    const dir = join(audioDir, sub);
    const names = await listNames(dir);
    if (!names) {
      v.push({
        path: dir,
        rule: "file-set",
        message: `${sub} のディレクトリが無い`,
      });
      continue;
    }
    for (const w of want) {
      if (!names.includes(w)) {
        v.push({
          path: join(dir, w),
          rule: "file-set",
          message: "必要なファイルが無い",
        });
      }
    }
    for (const n of names) {
      if (!want.includes(n)) {
        v.push({
          path: join(dir, n),
          rule: "file-set",
          message: "余計なファイル",
        });
      }
    }
  }
  const top = (await listNames(audioDir)) ?? [];
  for (const n of top) {
    if (!["se", "bgm", "LICENSES.json"].includes(n)) {
      v.push({
        path: join(audioDir, n),
        rule: "file-set",
        message: "余計なファイル",
      });
    }
  }
  const exp = await listNames(join(assets, "export"));
  const stack: string[] = (exp ?? []).map((n) => join(assets, "export", n));
  while (stack.length) {
    const p = stack.pop()!;
    const st = await Deno.stat(p);
    if (st.isDirectory) {
      for (const n of (await listNames(p)) ?? []) stack.push(join(p, n));
    } else if (/\.(caf|m4a|wav|aiff?|mp3|ogg|flac)$/i.test(p)) {
      v.push({
        path: p,
        rule: "file-set",
        message: "音のファイルを assets/export/ に置かない",
      });
    }
  }
}

async function checkLicenses(audioDir: string, v: Violation[]) {
  const path = join(audioDir, "LICENSES.json");
  let data: unknown;
  try {
    data = JSON.parse(await Deno.readTextFile(path));
  } catch (e) {
    const msg = e instanceof Deno.errors.NotFound
      ? "LICENSES.json が無い"
      : "LICENSES.json が JSON として読めない";
    v.push({ path, rule: "license-files", message: msg });
    return;
  }
  const files = (data as { files?: unknown })?.files;
  if (!Array.isArray(files)) {
    v.push({
      path,
      rule: "license-keys",
      message: '{"files": [...]} の形でない',
    });
    return;
  }
  const seen = new Map<string, number>();
  files.forEach((item, i) => {
    const at = `${path}#${i}`;
    if (typeof item !== "object" || item === null || Array.isArray(item)) {
      v.push({
        path: at,
        rule: "license-keys",
        message: "項目がオブジェクトでない",
      });
      return;
    }
    const o = item as Record<string, unknown>;
    const keys = Object.keys(o);
    const missing = LICENSE_KEYS.filter((k) => !keys.includes(k));
    const extra = keys.filter((k) => !LICENSE_KEYS.includes(k));
    if (missing.length || extra.length) {
      v.push({
        path: at,
        rule: "license-keys",
        message: `キーの過不足（不足: ${missing.join(",") || "なし"} / 余分: ${
          extra.join(",") || "なし"
        }）`,
      });
    }
    if (typeof o.file === "string") {
      seen.set(o.file, (seen.get(o.file) ?? 0) + 1);
    }
    const nonEmpty = (x: unknown) => typeof x === "string" && x.trim() !== "";
    if (!LICENSES_OK.includes(o.license as string)) {
      v.push({
        path: at,
        rule: "license-value",
        message: "license が CC0・CC BY 3.0・CC BY 4.0 のどれでもない",
      });
    }
    for (const k of ["commercial_use", "redistribution"]) {
      if (o[k] !== true) {
        v.push({
          path: at,
          rule: "license-value",
          message: `${k} が true でない`,
        });
      }
    }
    for (const k of ["source_url", "license_url"]) {
      if (!nonEmpty(o[k])) {
        v.push({ path: at, rule: "license-value", message: `${k} が空` });
      }
    }
    const d = o.downloaded_at;
    if (
      typeof d !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(d) ||
      Number.isNaN(Date.parse(d))
    ) {
      v.push({
        path: at,
        rule: "license-value",
        message: "downloaded_at が YYYY-MM-DD の日付でない",
      });
    }
    if (typeof o.license === "string" && o.license.startsWith("CC BY")) {
      if (o.attribution_required !== true) {
        v.push({
          path: at,
          rule: "license-attribution",
          message: "CC BY なのに attribution_required が true でない",
        });
      }
      if (!nonEmpty(o.attribution_text)) {
        v.push({
          path: at,
          rule: "license-attribution",
          message: "CC BY なのに attribution_text が空",
        });
      }
    }
  });
  const want = [
    ...Object.keys(SE_RANGES).map((n) => `se/${n}`),
    ...BGM_NAMES.map((n) => `bgm/${n}`),
  ];
  for (const [f, c] of seen) {
    if (c > 1) {
      v.push({
        path,
        rule: "license-files",
        message: `${f} の項目が ${c} 件ある`,
      });
    }
    if (!want.includes(f)) {
      v.push({
        path,
        rule: "license-files",
        message: `${f} は音のファイルに無い`,
      });
    }
  }
  for (const w of want) {
    if (!seen.has(w)) {
      v.push({ path, rule: "license-files", message: `${w} の項目が無い` });
    }
  }
}

type Args = { assets: string; only: Group[]; files: string[] | null };

function parseArgs(argv: string[]): Args {
  const a: Args = { assets: repoAssets, only: [], files: null };
  let mode: "only" | "files" | null = null;
  for (let i = 0; i < argv.length; i++) {
    const t = argv[i];
    if (t === "--assets") {
      const v = argv[++i];
      if (!v || v.startsWith("--")) {
        throw new UsageError("--assets に path が要る");
      }
      a.assets = v;
      mode = null;
    } else if (t === "--only" || t === "--files") {
      mode = t === "--only" ? "only" : "files";
      if (mode === "files") a.files ??= [];
      if (!argv[i + 1] || argv[i + 1].startsWith("--")) {
        throw new UsageError(`${t} に値が要る`);
      }
    } else if (t.startsWith("--")) {
      throw new UsageError(`未知の引数 ${t}`);
    } else if (mode === "only") {
      if (!(GROUPS as readonly string[]).includes(t)) {
        throw new UsageError(`--only は ${GROUPS.join("・")} のどれか（${t}）`);
      }
      a.only.push(t as Group);
    } else if (mode === "files") {
      a.files!.push(t);
    } else {
      throw new UsageError(`未知の引数 ${t}`);
    }
  }
  return a;
}

export async function main(argv: string[]): Promise<number> {
  let args: Args;
  const violations: Violation[] = [];
  const lines: string[] = [];
  let tmp = "";
  try {
    args = parseArgs(argv);
    for (const t of ["afinfo", "afconvert"]) await run(t, ["-h"]);
    tmp = await Deno.makeTempDir({ prefix: "audio_check_" });
    const on = (g: Group) => args.only.length === 0 || args.only.includes(g);
    if (args.files) {
      for (const f of args.files) {
        const kind = kindOf(f);
        if (!kind) throw new UsageError(`拡張子が .caf・.m4a でない: ${f}`);
        try {
          if (!(await Deno.stat(f)).isFile) throw new Error();
        } catch {
          throw new UsageError(`読めない path: ${f}`);
        }
      }
      for (const f of args.files) {
        const v: Violation[] = [];
        await checkFile(f, kindOf(f)!, tmp, v, lines);
        violations.push(...v.filter((x) => on(RULE_GROUP[x.rule])));
      }
    } else {
      const audioDir = join(args.assets, "audio");
      if ((await listNames(audioDir)) === null) {
        violations.push({
          path: "assets/audio",
          rule: "file-set",
          message: "音のディレクトリが無い",
        });
      } else {
        if (on("file-set")) {
          await checkFileSet(args.assets, audioDir, violations);
        }
        for (
          const [sub, names] of [["se", Object.keys(SE_RANGES)], ["bgm", [
            ...BGM_NAMES,
          ]]] as const
        ) {
          for (const n of names) {
            const p = join(audioDir, sub, n);
            try {
              await Deno.stat(p);
            } catch {
              continue; // 無いことは file-set が言う
            }
            const v: Violation[] = [];
            await checkFile(p, sub, tmp, v, lines);
            violations.push(...v.filter((x) => on(RULE_GROUP[x.rule])));
          }
        }
        if (on("license")) await checkLicenses(audioDir, violations);
      }
    }
  } catch (e) {
    if (e instanceof UsageError) {
      console.error(`使い方の誤り: ${e.message}`);
      return 2;
    }
    throw e;
  } finally {
    if (tmp) await Deno.remove(tmp, { recursive: true }).catch(() => {});
  }
  for (const l of lines) console.log(l);
  for (const x of violations) console.log(ngLine(x));
  console.log(violations.length ? `FAIL ${violations.length}` : "PASS");
  return violations.length ? 1 : 0;
}

if (import.meta.main) Deno.exit(await main(Deno.args));
