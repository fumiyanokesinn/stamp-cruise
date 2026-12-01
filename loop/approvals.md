# 承認記録

PMO だけが追記する。`scripts/release/` はここに一致する行が無いと実行しない。1行 = 1承認。書式は厳守（スクリプトが解析する）。

```
A-<連番> | kind=<merge|db-push|functions|testflight|spend> | epic=<E-xxx> | sha=<40桁 or -> | amount_usd=<数値 or -> | by=PMO | <ISO8601>
```

- `merge` / `db-push` / `functions` / `testflight`: `sha` は QA PM が PASS を出した epic ブランチの HEAD
- `spend`: 1回上限を超える有料 AI 呼び出し。`sha` は `-`、`amount_usd` に上限額

## 記録

