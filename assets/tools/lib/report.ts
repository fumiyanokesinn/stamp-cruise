export type Violation = { path: string; rule: string; message: string };

/** `NG <path> <rule> <説明>`。path と説明の改行は空白にして 1 行にする。 */
export function ngLine({ path, rule, message }: Violation): string {
  const flat = (text: string) => text.replace(/[\r\n]/g, " ");
  return `NG ${flat(path)} ${rule} ${flat(message)}`;
}
