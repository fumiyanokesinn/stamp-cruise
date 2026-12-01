# ハーネスの指摘

監査役・評価役が追記し、ハーネス PMO が処理する。書式:

```
H-<連番> | source=<audit|eval|pmo> | axis=<...> | severity=<high|mid> | status=<open|in_progress|ready_for_approval|done|rejected> | pr=<#n|-> | <要約> — 根拠: <報告ファイル#番号、source=pmo は backlog の E-xxx>
（done の行にはマージ後に merged=<sha> と effect=<ok|ng|unmeasurable|n/a> が付く）
```

## 一覧

H-001 | source=pmo | axis=consistency | severity=mid | status=in_progress | pr=- | docs/architecture.md が Sign in with Apple・Widget・Push・TestFlight・RealityKit/USDZ 前提のまま、scripts/verify/assets.sh が USDZ を検査している。D-015（2D のみ）・D-019・D-020 と食い違う。E-030（2D 素材）の前に 2D 画像の検査へ直す — 根拠: backlog の E-006（E-000/E-001 PdM の報告）
