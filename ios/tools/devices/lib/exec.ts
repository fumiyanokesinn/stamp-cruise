// 外部コマンドはこの Runner 経由だけで呼ぶ（テストはスタブに差し替える）

export type RunResult = { code: number; stdout: string; stderr: string };

export interface Runner {
  run(
    cmd: string[],
    opts?: { cwd?: string; stdin?: string; env?: Record<string, string> },
  ): Promise<RunResult>;
}

export function realRunner(): Runner {
  return {
    async run(cmd, opts = {}) {
      const child = new Deno.Command(cmd[0], {
        args: cmd.slice(1),
        cwd: opts.cwd,
        env: opts.env, // 親の環境変数に、渡した分だけ上書きで足す
        stdin: opts.stdin === undefined ? "null" : "piped",
        stdout: "piped",
        stderr: "piped",
      }).spawn();
      const [output] = await Promise.all([
        child.output(),
        opts.stdin === undefined
          ? undefined
          : writeStdin(child.stdin, opts.stdin),
      ]);
      const decoder = new TextDecoder();
      return {
        code: output.code,
        stdout: decoder.decode(output.stdout),
        stderr: decoder.decode(output.stderr),
      };
    },
  };
}

async function writeStdin(
  stdin: WritableStream<Uint8Array>,
  text: string,
): Promise<void> {
  const writer = stdin.getWriter();
  try {
    await writer.write(new TextEncoder().encode(text));
    await writer.close();
  } catch (error) {
    // 相手が stdin を読み切らずに終了した場合は、終了コードで判断する
    if (!(error instanceof Deno.errors.BrokenPipe)) throw error;
  }
}

const TOOLS = {
  devicectl: {
    variable: "STAMPCRUISE_DEVICECTL",
    command: ["xcrun", "devicectl"],
  },
  xcodebuild: { variable: "STAMPCRUISE_XCODEBUILD", command: ["xcodebuild"] },
  security: { variable: "STAMPCRUISE_SECURITY", command: ["security"] },
  xcodegen: { variable: "STAMPCRUISE_XCODEGEN", command: ["xcodegen"] },
};

export function tool(
  name: keyof typeof TOOLS,
  env: Record<string, string | undefined> = Deno.env.toObject(),
): string[] {
  const { variable, command } = TOOLS[name];
  const override = env[variable];
  return override ? [override] : [...command];
}
