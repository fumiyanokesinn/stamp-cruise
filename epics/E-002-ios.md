Role: ios PM
Epic: E-002-ios 縦切り（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
ホームに今日のタスクが並び、押印ボタンでローカル Supabase の stamp RPC を呼んで押印済みになることを、UI テストとスクリーンショットで示す

## 範囲
- やること: ホーム画面（今日のやること: アイコン・名前・担当者・押印ボタン、頻度は非表示）、Supabase Swift クライアントでローカルに接続、stamp RPC 呼び出し（client_id 付き）、UI テスト＋スクリーンショット。テストユーザーと家族はローカルの seed / テスト用の手順で用意
- やらないこと: ログイン画面・家族作成（E-010）、取消・演出（E-012）、航行表示（E-020）

## 受入条件
各条件の［ ］は検証方法と対応する features の id。要素は accessibilityIdentifier（`home.<要素>`）で探し、スクリーンショットは `XCTAttachment`（keepAlways、name `home-<状態>`）で残す（D-024 (ios PM)）。押印の状態（未押印／押印済み）は accessibilityValue で読めるようにし、UI テストはそれで判定する。前提データは E-002-be の seed（D-104）と契約（decisions の D-2xx (backend PM)）。

反映した決定: D-026・D-030・D-040・D-041・D-107（サーバーの「今日」）・D-025 のうち並び順の固定、provisional D-108〜D-110。後のエピックに回すもの（無いことを不合格にしない）: 家族フィルター・今日の達成度・航行ホログラム・「あと N スタンプ」・ゴールドの主ボタン・ハミーとラウンジ・下部タブ（E-012/E-020/E-031）、取消（長押し。E-012）、押印演出・効果音・振動（E-012）、ログイン画面（E-010）、他の端末の押印の即時反映（Realtime。E-012 以降。このエピックは起動時に読み直す）。

見た目の基準（visual-qa に渡す）: `state/design-mood.md` と main の `docs/slides/slide-01.jpg`・`slide-03.jpg` のホーム下半分「今日のやること」パネル。合格の目安は、深いネイビー〜群青の背景（真っ黒・真っ白でない）、角丸の大きいガラスのパネル（Liquid Glass、シアンの tint）に見出し「今日のやること」、各行にアイコン（線画）・名前・担当者のチップ（線画の人アイコン＋名前）・押印の丸、未押印はシアンの枠の空の丸、押印済みはゴールドの星で塗った丸、赤・×・減点・順位の表示が無い（D-026）、頻度（毎日など）の文字が無い、文字が日本語で切れていない。スライドの「早めに寝る」は「全員」のチップと丸が 1 つだが、このエピックは D-041 (PMO) により担当者ごとにチップと丸を並べる（意図した違い。不合格にしない）。

1. ホームの一覧: seed のママでサインインして起動すると、日付の見出しと「今日のやること」に seed のルーティン 4 件が並び順（sort_order）どおり（水を飲む・ストレッチ・早めに寝る・絵本を読む）に出る。各行にアイコン・名前・担当者・押印の丸があり、頻度は出ない。複数担当の「早めに寝る」は担当者ごと（パパ・ママ・こども、メンバーの固定順）にチップと丸が並ぶ（D-041）［UI テストで行の順・各行の要素・丸の数を確認 + スクリーンショット `home-before` + visual-qa／F-0009, F-0300］
2. 押印: 未押印の丸を 1 つ押すと、その丸だけが押印済みになり、他の丸と行の並びは変わらない（D-025）。呼び出しは `stamp` RPC（client_id 付き）で、date はサーバーの「今日」（D-107）［UI テスト + スクリーンショット `home-after` + visual-qa／F-0009, F-0301］
3. サーバーが正: 押印後にアプリを終了して起動し直すと、押した丸が押印済みのまま（サーバーから読み直している）［UI テスト（terminate → launch）／F-0302］
4. 代理押印: ママでサインインして、ママ以外（パパかこども）の丸も押せる（D-030）［UI テストで、未押印のママ以外の丸を 1 つ以上押して押印済みになる／F-0301］
5. 日付の見出し: 家族の「今日」（サーバーの `family_today`）を「12月1日(火)」の形（スライド 01）（月・日・曜日）で出し、端末の時計で日付を作らない（D-107）［UI テスト: 見出しの値と、テストコードがサーバーから取った family_today の値を比べる／F-0303］
6. 空の状態: ルーティン 0 件の家族（seed の「からっぽ家族」）のユーザーで起動すると「今日のやることはまだありません」を出し、クラッシュ・空白画面にならない（D-109）［UI テスト + スクリーンショット `home-empty` + visual-qa／F-0304］
7. つながらないとき（D-040）: 接続先に届かない設定で起動すると、一覧の代わりに「つながらないみたい。つながったらもう一度ためしてね」と「もう一度」ボタンを出す（赤・×・警告の言い方をしない）。未送信キューは作らない［UI テスト（launch environment で届かない URL を渡す）+ スクリーンショット `home-offline` + visual-qa／F-0305］
8. 押印のロジック（StampCore、swift test）: (a) 1 回の押す操作で client_id を 1 つ作り、通信失敗からの再試行では同じ client_id を使う (b) 呼び出し中の連打で RPC は 1 回だけ (c) 失敗したら丸は未押印に戻り、7 と同じ文言の短い案内を出す状態になる (d) 押印済みの丸を押しても RPC を呼ばない（取消は E-012）［StampCore の単体テスト（RPC はモック）／F-0306］
9. サインインと接続先（D-108）: テストユーザーでのサインインは DEBUG ビルドで launch environment から渡されたときだけ行い、Release ビルドにはその経路が無い。資格情報が無いときは「ログインは準備中です」を出す（E-010 でログイン画面に置き換える）。Supabase の URL・キーとテストユーザーのパスワードをアプリのソースに直書きしない（扱いは ios PM が decisions に書く）［コードレビュー（orca-review）+ `make verify-static`（gitleaks）PASS／F-0307］
10. 繰り返し実行: UI テストは押す丸を固定せず、未押印の丸を選んで押す。`make verify`（db reset の後に e2e）で毎回 PASS し、続けて `make e2e` を単独でもう一度回しても PASS する。1 回の e2e で押す丸は seed の 6 つのうち 2 つまで（ママの丸 1・ママ以外の丸 1）にし、2 回続けて回せるようにする。未押印の丸が無ければ「make verify-db で seed に戻す」と出して FAIL（D-110）［`make verify` の後に `make e2e` を続けて実行した出力／F-0308］
11. `make verify` の summary で static・db・core・app・e2e PASS、FAIL 行なし、`screenshots:` が 4 枚以上（home-before・home-after・home-empty・home-offline）［`artifacts/verify.log` と `artifacts/screenshots/`／F-0309］
12. 人の確認: 見た目の好みは未確認として報告する（押印演出が入る E-012 でまとめて human-gates に積むかは PMO が判断）

## 参照
- 目標の見た目: 完成図 https://claude.ai/artifact/8HfeWCfXKDdu8HHxT1L9RJ （D-074 (user)。絵と見本の名前・数字は仮）
- RPC・テーブルの契約: decisions.md の D-200・D-201 (backend PM)。E-002-be は実装中（epic/E-002-be）。契約と実装が食い違ったら ask で PMO に返す。ローカルで RPC を呼ぶ受入は E-002-be が main に入ってから取り込んで確かめる
- E-001 からの申し送り（UI テストがリテラル比較で StampCore の利用を判別しない）
- シミュレーター・ローカル Supabase は共有（H-035・H-030）。落ちたら 1 回だけ再実行
- ~/Workspace/stamp-cruise-loop/state/design-mood.md と main の docs/slides/ の画像（ホームの見た目の基準）
- features.json: F-0009
- RPC・テーブルの契約: decisions.md の E-002-be の契約（by: backend PM）
- 依存: epic/E-001、E-002-be
- 決定済み: ~/Workspace/stamp-cruise-loop/state/decisions.md（D 番号は D-047 (PMO) の範囲を使う）

## 進め方（user 指示 2026-12-01）
- タスクは触るファイルが重ならない単位に分け、同じ wave で最大 4 本同時にメンバーへ出す
- 横断的な判断は、メンバーを並列に起動する前に decisions.md に書く

## ブランチと worktree
- 作業ブランチ: epic/E-002-ios（この worktree で作成。base は PMO が起動時に指定）。仕上げに origin/main を取り込んで push
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA（push 済み）、`make verify` の出力末尾、orca-review の `$R gate` 結果と指摘件数、スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの、ハーネスが手順どおりに動かなかった箇所（回避で押し切らず、そのまま書く）
