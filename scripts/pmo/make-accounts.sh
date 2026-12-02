#!/usr/bin/env bash
# 2 人分のアカウントのファイル ios/accounts.local.json を Keychain から作る（H-063、D-069・D-099・D-306 (a)）。
# usage: make-accounts.sh（引数なし。PMO の作業場所から 1 回）。値は表示しない・コマンド引数にも環境変数にも渡さない。
set +x
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 0 ] || die "usage: make-accounts.sh（引数なし）" 2
require_pmo_checkout
umask 077

REL="ios/accounts.local.json"
OUT="$MAIN_CHECKOUT/$REL"
[ -d "$MAIN_CHECKOUT/ios" ] || die "ios/ が無い（${MAIN_CHECKOUT}）"
# Keychain を読む前に、書き先が git 管理外であることを確かめる（--no-index は付けない）
git -C "$MAIN_CHECKOUT" check-ignore -q "$REL" || die "$REL が .gitignore に入っていない。何も読まず・書かずに止める"
if git -C "$MAIN_CHECKOUT" ls-files --error-unmatch "$REL" >/dev/null 2>&1; then die "$REL が追跡されている"; fi
[ ! -L "$OUT" ] || die "$REL がシンボリックリンク"
{ [ ! -e "$OUT" ] || [ -f "$OUT" ]; } || die "$REL が通常のファイルでない"

ref=$(cd "$MAIN_CHECKOUT" && release_env && printf '%s' "${SUPABASE_PROJECT_REF:-}")
[ -n "$ref" ] || die "SUPABASE_PROJECT_REF が空（config/release.env）"
[[ "$ref" =~ ^[A-Za-z0-9-]+$ ]] || die "SUPABASE_PROJECT_REF の形が不正"
url="https://${ref}.supabase.co"

mkdir -p "$STATE_DIR"
tmp=$(mktemp -d "$STATE_DIR/make-accounts.XXXXXX")
add_cleanup "rm -rf '$tmp'"

# 認証情報は load_cred だけで読み、1 件ごとに別の変数へ移す
load_cred stamp-cruise-adult1;               a1_email="${ADMIN_USER:-}"; a1_pass="${ADMIN_PASSWORD:-}"
load_cred stamp-cruise-adult2;               a2_email="${ADMIN_USER:-}"; a2_pass="${ADMIN_PASSWORD:-}"
load_cred stamp-cruise-supabase-publishable; pub_key="${ADMIN_PASSWORD:-}"
unset ADMIN_USER ADMIN_PASSWORD

# 値は標準入力（NUL 区切り）で python3 に渡す。検査に通ったときだけ一時ファイルを書く
rc=0
printf '%s\0' "$url" "$pub_key" "$a1_email" "$a1_pass" "$a2_email" "$a2_pass" \
  | python3 -I -c '
import base64, json, os, sys

def fail(item):
    sys.stderr.write("[make-accounts] REFUSED: " + item + "\n")
    sys.exit(1)

try:
    raw = sys.stdin.buffer.read().decode("utf-8")
    parts = raw.split("\0")
    if len(parts) != 7 or parts[6] != "":
        fail("入力の形が不正")
    url, key, e1, p1, e2, p2 = parts[:6]
    for name, v in (("URL", url), ("公開用キー", key), ("adult1 のメール", e1), ("adult1 のパスワード", p1),
                    ("adult2 のメール", e2), ("adult2 のパスワード", p2)):
        if not v.strip():
            fail(name + " が空")
    if e1.strip().lower() == e2.strip().lower():
        fail("2 人のメールが同じ")
    k = key.strip()
    if k.startswith("sb_secret_"):
        fail("公開用キーが秘密のキー")
    segs = k.split(".")
    if len(segs) == 3:
        try:
            payload = json.loads(base64.urlsafe_b64decode(segs[1] + "=" * (-len(segs[1]) % 4)))
            role = payload.get("role") if isinstance(payload, dict) else None
        except Exception:
            role = None
        if role == "service_role":
            fail("公開用キーが service_role のキー")
    data = {
        "supabase": {"url": url, "publishableKey": key},
        "adults": [
            {"slot": "adult1", "displayName": "パパ", "email": e1, "password": p1},
            {"slot": "adult2", "displayName": "ママ", "email": e2, "password": p2},
        ],
    }
    body = (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    fd = os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(body)
    os.chmod(sys.argv[1], 0o600)
except SystemExit:
    raise
except BaseException:
    sys.stderr.write("[make-accounts] REFUSED: 書き込みに失敗（値は表示しない）\n")
    sys.exit(1)
' "$tmp/accounts.json" || rc=$?
unset url pub_key a1_email a1_pass a2_email a2_pass
[ "$rc" = 0 ] || die "アカウントのファイルを作れなかった（既存のファイルは変えていない）" 6

mv -f "$tmp/accounts.json" "$OUT" || die "ファイルの置き換えに失敗" 6
echo "作った: $REL"
