# 承認記録

記録のみ（承認の実体は GitHub の commit status `pmo/approval` と `~/.local/state/stamp-cruise/spend-approvals.jsonl`）。`scripts/pmo/approve.sh`・`approve-spend.sh` が追記する。手で書かない。

```
A-<連番> | kinds=<merge,db-push,functions,testflight> | epic=<E-xxx> | sha=<40桁> | by=PMO | <ISO8601>
S-<連番> | kind=spend | amount_usd=<数値> | epic=<E-xxx> | reason=<理由> | by=PMO | <ISO8601>
```

## 記録

