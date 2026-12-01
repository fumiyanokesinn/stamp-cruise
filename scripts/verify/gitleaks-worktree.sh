#!/usr/bin/env bash
set -uo pipefail
[ "$#" = 1 ] || { echo "usage: gitleaks-worktree.sh <repo-dir>" >&2; exit 2; }
repo=$(cd "$1" && pwd) || { echo "gitleaks-worktree: repo に移動できません" >&2; exit 2; }
tmp=$(mktemp -d) || { echo "gitleaks-worktree: 一時ディレクトリを作成できません" >&2; exit 2; }
trap 'rm -rf "$tmp"' EXIT
git -C "$repo" ls-files -c -o --exclude-standard -z > "$tmp/files" || {
  echo "gitleaks-worktree: git ls-files に失敗しました" >&2; exit 2;
}
mkdir "$tmp/tree" || { echo "gitleaks-worktree: コピー先を作成できません" >&2; exit 2; }
count=0
while IFS= read -r -d '' file; do
  [ -f "$repo/$file" ] && [ ! -L "$repo/$file" ] || continue
  mkdir -p "$tmp/tree/$(dirname "$file")" && cp "$repo/$file" "$tmp/tree/$file" || {
    echo "gitleaks-worktree: ファイルのコピーに失敗しました" >&2; exit 2;
  }
  count=$((count + 1))
done < "$tmp/files"
[ "$count" -gt 0 ] || { echo "gitleaks-worktree: 検査対象が 0 件です" >&2; exit 2; }
# bash 3.2（macOS 標準）は set -u 下の空配列展開で落ちるので、呼び出しを分ける
if [ -f "$repo/.gitleaks.toml" ]; then
  gitleaks dir --no-banner --redact -c "$repo/.gitleaks.toml" -i "$repo" "$tmp/tree"
else
  gitleaks dir --no-banner --redact -i "$repo" "$tmp/tree"
fi
exit $?
