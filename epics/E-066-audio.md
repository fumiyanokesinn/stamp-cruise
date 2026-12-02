# E-066-audio user が選んだ音をアプリに入れる

Role: メンバー（PMO 直属。D-433）
元の音（読むだけ）: /private/tmp/claude-501/-Users-user-Workspace-stamp-cruise/da62de71-a786-43a6-8922-ff65fdb3ba40/scratchpad/chosen/（make.py は自作音の作り方）

| 場面 | user の選択 | 元 | アプリの名前 |
|---|---|---|---|
| できた | 1E | s1b.wav（自作） | reportDone |
| できなかった | 2E | s2b.wav（自作） | reportNotDone |
| 惑星に着いた | 3D | s3.wav（自作） | arrive |
| 洞くつに着いた | 4E | s4b.wav（自作） | cave |
| 発見：ふつう | 5D | s5.wav（自作） | foundCommon |
| 発見：レア | 6D | s6.wav（自作） | foundRare |
| 発見：超レア | 7D | s7.wav（自作） | foundUltra |
| ボタン | 8A | tap-a.m4a（Pop sounds、ezduzziteh、CC0、OpenGameArt pop-sounds-0） | tap |
| BGM 惑星に向かう | 9D | s9.wav（自作、32 秒のループ） | bgmVoyage |
| BGM 探検・アクアリウム | 10C | lounge-c.m4a（The Chime 3、pro-sensory、CC0、OpenGameArt node 137464） | bgmSea |

## やること
1. ios/StampCruise/Audio/ に入れる（効果音 CAF 44.1kHz モノラル、BGM は継ぎ目なくループできる形）。音の高さ・長さ・感じは変えず、大きさだけそろえる。8A の元は圧縮した音しか無い。同じ音の CAF が assets/audio/se/tap.caf（pop4）か比べ、違えばそう書いて渡した音を使う
2. ios/StampCruise/Audio/LICENSES.json に出どころ（自作は「Claude が計算で作成。作り方 make-sounds.py」）を書き、make.py を assets/audio 以外の ios/tools/make-sounds.py に置く
3. SoundPlayer.swift: `play(.reportDone)` と `setBGM(.bgmVoyage / .bgmSea / nil)`。BGM はフェードで切り替え、ほかのアプリの音楽を止めない・消音スイッチに従う（ambient）、裏に回ったら止める、効果音と BGM の ON/OFF を保存。失敗しても画面を止めない。画面からの呼び出しは書かない
4. assets/audio は変えない（古い選択。使わない）

Ownership: ios/StampCruise/Audio/、ios/tools/make-sounds.py だけ。
Constraints: テストを書かない。新しい音を作らない・探さない。音を作るサービスを使わない。ガードに止められたら ask。
受入条件: `make gen` のあと `make check A="app"` が PASS。アプリの中に 10 個入ったことを確かめる。耳で聞いた確認は user（未確認と書く）。
完了: コミット（本文に E-066-audio、末尾に Co-Authored-By: 実際のモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/E-066-audio`（force なし、PR なし）。worker_done に SHA・make check の末尾・未確認の点。
