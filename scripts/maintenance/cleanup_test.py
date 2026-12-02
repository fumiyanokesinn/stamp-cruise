#!/usr/bin/env python3
"""消してはいけないものを残すことだけを、一時リポジトリで確かめる（H-085）。Orca には触れない。"""
import collections, pathlib, subprocess, sys, tempfile, time, types, unittest
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import cleanup


def git(p, *a):
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *a], cwd=p, check=True, capture_output=True)


class KeepTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        root = pathlib.Path(self.tmp.name).resolve()
        for k, v in dict(HOME=root, BASE=root / "ws", _codex=collections.defaultdict(list)).items():
            old = getattr(cleanup, k); setattr(cleanup, k, v); self.addCleanup(setattr, cleanup, k, old)
        self.p = root / "ws/e-900-1"; self.p.mkdir(parents=True)
        git(root, "init", "-q", "--bare", "origin.git")
        git(self.p, "init", "-q", "-b", "work"); git(self.p, "remote", "add", "origin", str(root / "origin.git"))
        (self.p / ".gitignore").write_text("artifacts/\n*.local.json\n"); git(self.p, "add", "."); git(self.p, "commit", "-qm", "a")
        git(self.p, "push", "-q", "origin", "work")

    def judge(self, wts=None, full=False, **over):
        w = dict(path=str(self.p), worktreeId="id", worktreeInstanceId="i", agents=[], isPinned=False, createdAt=0)
        w.update(over)
        snap = types.SimpleNamespace(wts={"id": w, **(wts or {})})
        busy, keep, _ = cleanup.judge(w, snap, time.time())
        return (busy, keep) if full else busy + keep

    def has(self, keep, word): self.assertTrue(any(word in k for k in keep), keep)
    def test_baseline_is_removable(self): self.assertEqual(self.judge(), [])
    def test_named_unpushed_branch_is_removable(self):
        git(self.p, "commit", "-q", "--allow-empty", "-m", "b"); self.assertEqual(self.judge(), [])
    def test_uncommitted(self): (self.p / "x").write_text("x"); self.has(self.judge(), "未コミット")
    def test_pycache_is_removable(self):
        (self.p / "__pycache__").mkdir(); (self.p / "__pycache__/a.pyc").write_text("x"); self.assertEqual(self.judge(), [])
    def test_idle_with_uncommitted_closes_terminal_only(self):
        (self.p / "x").write_text("x"); busy, keep = self.judge(full=True); self.assertEqual(busy, []); self.has(keep, "未コミット")
    def test_stuck_agent_is_removable(self): self.assertEqual(self.judge(agents=[{"state": "waiting"}]), [])
    def test_parent_stays_while_child_moves(self):
        c = dict(path=str(self.p.parent / "c"), worktreeInstanceId="j", parentWorktreeInstanceId="i", createdAt=time.time() * 1000)
        self.has(self.judge(wts={"c": c}), "動きあり")
    def test_unknown_time_is_kept(self): self.has(self.judge(createdAt="x"), "確認できない")
    def test_same_failure_ignores_path_and_id(self):
        f = "Failed to delete worktree at /a/b/%s. fceef222-0f0a-4336-9afd-7d1bfc6ba3b%d"
        self.assertEqual(cleanup.failure_kind(f % ("x-1", 1)), cleanup.failure_kind(f % ("y-2", 2)))
    def test_detached_unpushed(self):
        git(self.p, "checkout", "-q", "--detach"); git(self.p, "commit", "-q", "--allow-empty", "-m", "c")
        self.has(self.judge(), "ブランチ名なし")
    def test_pinned(self): self.has(self.judge(isPinned=True), "ピン留め")
    def test_signing_local(self):
        (self.p / ".gitignore").write_text("ios/signing.local\n"); git(self.p, "commit", "-qam", "i"); git(self.p, "push", "-q", "origin", "work")
        (self.p / "ios").mkdir(); (self.p / "ios/signing.local").write_text("x"); self.has(self.judge(), "認証情報")
    def test_artifact_is_backed_up(self):
        (self.p / "artifacts").mkdir(); (self.p / "artifacts/a.png").write_text("x")
        self.assertEqual(self.judge(), []); run = self.p.parent.parent / "run"
        cleanup.backup({"path": str(self.p)}, ["artifacts/a.png"], run)
        self.assertEqual((run / self.p.name / "artifacts/a.png").read_text(), "x")
    def test_three_same_failures_stop(self):
        calls = []
        def boom(w, run, log): calls.append(w); raise RuntimeError(f"Failed at /x/{len(calls)}")
        snap = types.SimpleNamespace(wts={i: dict(path=str(self.p), worktreeId=i) for i in "abcde"}, terms=collections.defaultdict(list))
        for k, v in dict(Snapshot=lambda: snap, judge=lambda *a: ([], [], []), remove=boom, STATE=cleanup.HOME / "st", ARCHIVE=cleanup.HOME / "ar").items():
            old = getattr(cleanup, k); setattr(cleanup, k, v); self.addCleanup(setattr, cleanup, k, old)
        self.assertEqual(cleanup.run_once(["--apply"]), 2); self.assertEqual(len(calls), 3)
    def test_secret(self): (self.p / "accounts.local.json").write_text("x"); self.has(self.judge(), "認証情報")
    def test_recent(self): self.has(self.judge(lastActivityAt=time.time() * 1000), "動きあり")
    def test_out_of_scope(self):
        self.assertTrue(cleanup.in_scope(str(self.p)))
        for x in (cleanup.HOME / "Workspace/stamp-cruise", cleanup.BASE.parent / "other/a", cleanup.BASE / "a/b", cleanup.SELF):
            self.assertFalse(cleanup.in_scope(str(x)), x)


if __name__ == "__main__":
    unittest.main()
