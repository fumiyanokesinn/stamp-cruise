# E-060-asset 最初の完成版の絵と音をアプリに入れる

Role: メンバー（素材の取り込み。PMO 直属。D-433 により PdM・QA・レビューなし）
目的: 最初の完成版（D-427〜D-433、D-538）の画面で使う絵と音を、アプリから名前で呼べるようにする。
参照: AGENTS.md、docs/architecture.md、assets/README.md、assets/tools/

## やること
1. 探検の背景 2 枚を採用する。元: /Users/user/Workspace/stamp-cruise/assets/work/explore-concepts/ の path.png・cave.png（同じ名前の .txt が指示文。費用は .log）。assets/source/background/ に explore-path.png・explore-cave.png と sidecar を、今の形式に合わせて置く。実際の作り方のまま正直に書く（雛形を使っていない、model・参照画像・費用は .log と .txt のとおり）。形式や検査に合わないときは、値を作らず ask
2. export を作り、アプリ用のアセットカタログ ios/StampCruise/Assets.xcassets に入れる: hammy 7 枚、planet aquaris、aquaris の生物 5 種、background の space・aquaris・explore-path・explore-cave。名前は `kind-name`（例: hammy-sit-tablet、creature-aquaris-fish、background-explore-path）
3. assets/audio のうち到着・発見・報告・UI 音を ios/StampCruise/Audio に入れる（ライセンスの記録を守る）

## 受入条件
- `make gen` のあと `make check A="assets app"` が PASS
- Ownership: assets/source/background/、assets/export/、ios/StampCruise/Assets.xcassets/、ios/StampCruise/Audio/ だけ。project.yml の変更が要るときは ask。Swift コード・テストは書かない。新しい画像生成をしない。シミュレーターは起動しない
- ブランチ epic/E-060-asset にコミット（E-060-asset を本文に。末尾に Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>）して push。PR は作らない。worker_done に SHA・make check の末尾・入れた名前の一覧・アプリの容量の増え方・未確認の点
- ガードに止められたら別の方法を試さず ask
