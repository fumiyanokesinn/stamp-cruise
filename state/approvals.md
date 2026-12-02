# 承認記録

記録のみ（承認の実体は GitHub の commit status `pmo/approval` と `~/.local/state/stamp-cruise/spend-approvals.jsonl`）。`scripts/pmo/approve.sh`・`approve-spend.sh` が追記する。手で書かない。

```
A-<連番> | kinds=<merge,db-push,functions,testflight> | epic=<E-xxx> | sha=<40桁> | by=PMO | <ISO8601>
S-<連番> | kind=spend | amount_usd=<数値> | epic=<E-xxx> | reason=<理由> | by=PMO | <ISO8601>
```

## 記録

A-001 | kinds=merge | epic=H-000 | sha=0cb9139b0c1a99b1f4728ac830a54ab23974bb0f | by=PMO | 2026-12-01T20:54:06+09:00
A-002 | kinds=merge | epic=H-012 | sha=7876f3316ac882e46a103da1077dd272390285aa | user=- | by=PMO | 2026-12-01T22:28:14+09:00
A-003 | kinds=merge | epic=H-012 | sha=1c4bbcdcdd4b180807c47fc6c3f6579269bce914 | user=- | by=PMO | 2026-12-01T22:34:45+09:00
A-004 | kinds=merge | epic=E-001 | sha=b321d0e120fa8be8695306e174e6f3248917298b | user=- | by=PMO | 2026-12-01T22:53:06+09:00
A-005 | kinds=merge | epic=E-000 | sha=1f65d1ebf74918ee6e768582a21acf4373d6542a | user=- | by=PMO | 2026-12-01T23:22:14+09:00
A-006 | kinds=merge | epic=E-030 | sha=cda4be0625f6208b97d8152e01e0fb99110f7187 | user=- | by=PMO | 2026-12-02T06:22:29+09:00
A-007 | kinds=merge | epic=H-044 | sha=fbab0ed1dc430d27a269ae995770a77111bf407f | user=- | by=PMO | 2026-12-02T06:29:59+09:00
A-008 | kinds=merge | epic=E-005 | sha=637bc2bf9beb3a116d03af7616f1eacb8db27c75 | user=- | by=PMO | 2026-12-02T06:45:29+09:00
A-009 | kinds=merge | epic=H-044 | sha=9e4fdf5825b2d6c79b231ad5df77046a1adbd4c4 | user=- | by=PMO | 2026-12-02T06:48:13+09:00
A-010 | kinds=merge | epic=H-030 | sha=2afec7827a31ef43e507142e77b1175ef240f1cf | user=- | by=PMO | 2026-12-02T07:06:08+09:00
A-011 | kinds=merge | epic=H-001 | sha=3f3e5399fa8cd82ef787a1f54647a98079ab2898 | user=- | by=PMO | 2026-12-02T07:12:41+09:00
A-012 | kinds=merge | epic=H-036 | sha=8a323abe0afa2fed9aac6e3b77bb1d68b74531e7 | user=- | by=PMO | 2026-12-02T08:09:02+09:00
A-013 | kinds=merge | epic=H-016 | sha=1d9f564e9447997424dd7c6ddca8c848ac45e3ce | user=D-060 | by=PMO | 2026-12-02T08:27:19+09:00
A-014 | kinds=merge | epic=H-061 | sha=7fa2dfe062614400c4ac12afd0460a2f7e16484a | user=D-061 | by=PMO | 2026-12-02T08:29:24+09:00
A-015 | kinds=merge | epic=H-016 | sha=6547b3a243e0d06fa18f48b5b7f689fe1eecc876 | user=D-062 | by=PMO | 2026-12-02T08:31:20+09:00
A-016 | kinds=merge | epic=H-054 | sha=970c9c53896544beb539542850bbff9adf007136 | user=D-063 | by=PMO | 2026-12-02T08:33:53+09:00
A-017 | kinds=merge | epic=H-025 | sha=ae648ac1532804fef4528edf5562f01f28fb18e9 | user=D-064 | by=PMO | 2026-12-02T08:38:00+09:00
A-018 | kinds=merge | epic=H-064 | sha=200ff861a63d567cd5a04184bf038af3507930bf | user=D-083 | by=PMO | 2026-12-02T10:13:00+09:00
A-019 | kinds=merge | epic=H-074 | sha=11e8ca3ef4eb6ca9a26e32bf982d4eb8f74e18ae | user=D-084 | by=PMO | 2026-12-02T11:32:23+09:00
A-020 | kinds=merge | epic=E-002-be | sha=9f6a570c856a7957392bf24da4f30b1d15972d3f | user=- | by=PMO | 2026-12-02T11:43:54+09:00
A-021 | kinds=merge | epic=H-056 | sha=7a049ba9e7c72e0bc558e21cb66e307dce9edc64 | user=- | by=PMO | 2026-12-02T11:48:16+09:00
A-022 | kinds=merge | epic=H-075 | sha=ece250437ea795685e8d140d335fcdfaf56974bd | user=D-088 | by=PMO | 2026-12-02T12:45:12+09:00
A-023 | kinds=merge | epic=E-010-be | sha=e96809f160abef79b02c79762014614b19b02a2d | user=- | by=PMO | 2026-12-02T13:16:55+09:00
A-024 | kinds=merge | epic=E-031 | sha=573b998e96f4e2729ed46128253ed55a0a0af813 | user=- | by=PMO | 2026-12-02T13:37:37+09:00
A-025 | kinds=merge | epic=H-076 | sha=61ae606392170b210c3606f36878251bff75c987 | user=D-094 | by=PMO | 2026-12-02T13:47:01+09:00
A-026 | kinds=merge | epic=E-002-ios | sha=499c2a306c5359711153f1542bb66931de59fde0 | user=- | by=PMO | 2026-12-02T14:06:35+09:00
A-027 | kinds=merge | epic=E-011-be | sha=96c9768993cbcb641c8c30085ac5c345d529dad8 | user=- | by=PMO | 2026-12-02T15:39:21+09:00
A-028 | kinds=merge | epic=H-057 | sha=79f1c55b5675a7f66acfa1bf63c422256f6f1e61 | user=D-511 | by=PMO | 2026-12-02T16:19:07+09:00
A-029 | kinds=merge | epic=E-032 | sha=97a51448d6e9ff9615da3b599835c561e409f2b1 | user=- | by=PMO | 2026-12-02T17:23:54+09:00
A-030 | kinds=merge | epic=H-200 | sha=2ddf5c454c84162d144da3caf9e83feffb38608e | user=D-529 | by=PMO | 2026-12-02T17:27:35+09:00
A-031 | kinds=merge | epic=E-010-ios | sha=94e86f34e4756a892e2c541f7135fb4e2eb38574 | user=- | by=PMO | 2026-12-02T17:31:31+09:00
A-032 | kinds=merge | epic=E-012-be | sha=927e2b4b30b97a659fd2dc73cbaceb903f6198a4 | user=- | by=PMO | 2026-12-02T17:50:31+09:00
A-033 | kinds=merge | epic=H-092 | sha=e9382ee8ecd5170bf097a0912d7012da1b4a83f1 | user=D-534 | by=PMO | 2026-12-02T17:55:16+09:00
A-034 | kinds=merge | epic=E-033 | sha=402292d50d7e6a1f63d58c46d5d9f46a901ffb37 | user=- | by=PMO | 2026-12-02T18:02:48+09:00
A-035 | kinds=merge | epic=E-020-be | sha=d5e0f35941927bdc2fdecf51a3a14ef8c82fa4f8 | user=- | by=PMO | 2026-12-02T18:12:02+09:00
A-036 | kinds=merge | epic=H-085 | sha=1985d6f520a0ff31e1784156b189e7ed7a1922ea | user=- | by=PMO | 2026-12-02T18:35:26+09:00
A-037 | kinds=merge | epic=E-066-audio | sha=25bd9911688c2387298edbe2ff70ca42e8e0c466 | user=- | by=PMO | 2026-12-02T21:23:58+09:00
A-038 | kinds=merge | epic=E-068-be | sha=46f67cb77cfee48a137abf0d6f2ae83ec29dabf2 | user=- | by=PMO | 2026-12-02T21:48:18+09:00
A-039 | kinds=merge | epic=E-064-ios | sha=9c2a1ae85ded8b32a4d9d15fcb4c1a5445821bab | user=- | by=PMO | 2026-12-02T22:36:20+09:00
A-040 | kinds=merge,db-push | epic=E-069-ios | sha=37667c7a451c0339018b3e480e2ea057557672ff | user=- | by=PMO | 2026-12-02T23:03:29+09:00
