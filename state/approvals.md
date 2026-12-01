# 承認記録

記録のみ（承認の実体は GitHub の commit status `pmo/approval` と `~/.local/state/stamp-cruise/spend-approvals.jsonl`）。`scripts/pmo/approve.sh`・`approve-spend.sh` が追記する。手で書かない。

```
A-<連番> | kinds=<merge,db-push,functions,testflight> | epic=<E-xxx> | sha=<40桁> | by=PMO | <ISO8601>
S-<連番> | kind=spend | amount_usd=<数値> | epic=<E-xxx> | reason=<理由> | by=PMO | <ISO8601>
```

## 記録

A-001 | kinds=merge | epic=H-000 | sha=0cb9139b0c1a99b1f4728ac830a54ab23974bb0f | by=PMO | 2026-12-01T20:54:06+09:00
A-002 | kinds=merge | epic=H-012 | sha=7876f3316ac882e46a103da1077dd272390285aa | user=- | by=PMO | 2026-12-01T22:28:14+09:00
