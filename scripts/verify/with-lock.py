#!/usr/bin/env python3
"""共有ローカル資源を全 worktree 共通のロックで直列化する: with-lock.py <name> <area> -- <cmd> [args...]"""
# 呼び出し元グループへの kill -9 は捕捉できず子に届かない（既知事項: ラッパーの SIGKILL と同じく、子が残ったままロックは解放される）
import fcntl
import os
import signal
import subprocess
import sys
import time


def emit(stream, line):
    # LC_ALL=C でも日本語の行を落とさず出す
    stream.buffer.write((line + "\n").encode("utf-8", "replace"))
    stream.flush()


def read_holder(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().strip() or "不明"
    except OSError:
        return "不明"


def main(argv):
    if len(argv) < 4 or argv[2] != "--":
        emit(sys.stderr, "usage: with-lock.py <name> <area> -- <cmd> [args...]")
        return 2
    name, area, cmd = argv[0], argv[1], argv[3:]
    lock_dir = os.environ.get("VERIFY_LOCK_DIR") or os.path.expanduser("~/.local/state/stamp-cruise/locks")
    timeout = float(os.environ.get("VERIFY_LOCK_TIMEOUT") or 1800)
    os.makedirs(lock_dir, exist_ok=True)
    holder = os.path.join(lock_dir, name + ".holder")
    # 待機中の Ctrl-C は traceback を出さずに終わる
    if signal.getsignal(signal.SIGINT) == signal.default_int_handler:
        signal.signal(signal.SIGINT, signal.SIG_DFL)

    # fd は既定で非継承。子が残ってもロックはこのプロセスの終了で解放される
    fd = os.open(os.path.join(lock_dir, name + ".lock"), os.O_RDWR | os.O_CREAT, 0o644)
    started = time.monotonic()
    deadline = started + timeout
    waiting = False
    while True:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            if not waiting:
                emit(sys.stderr, "lock {}: 待機中（holder: {}）".format(name, read_holder(holder)))
                waiting = True
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                emit(sys.stdout, "RESULT {} FAIL lock {} timeout（holder: {}） — 環境要因（共有資源の使用中）。holder の終了を待って再実行。実装の FAIL として扱わない".format(
                    area, name, read_holder(holder)))
                return 1
            time.sleep(min(1, remaining))
    if waiting:
        emit(sys.stderr, "lock {}: 取得（待ち {} 秒）".format(name, round(time.monotonic() - started)))

    child = None
    pending = []

    def send_group(signum):
        # 孫（supabase・xcodebuild）にも届ける。回収済みの子には送らない（pid の再利用）
        if child.returncode is None:
            try:
                os.killpg(child.pid, signum)
            except OSError:
                pass  # グループが先に終了した

    def forward(signum, _frame):
        if child is None:
            pending.append(signum)
        else:
            send_group(signum)

    for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        # nohup で無視されている SIGHUP は無視のままにする
        if signum != signal.SIGHUP or signal.getsignal(signum) != signal.SIG_IGN:
            signal.signal(signum, forward)

    info = "pid={} worktree={} started={}".format(os.getpid(), os.getcwd(), time.strftime("%Y-%m-%dT%H:%M:%S%z"))
    tmp = "{}.{}.tmp".format(holder, os.getpid())
    with open(tmp, "w", encoding="utf-8", errors="replace") as f:
        f.write(info.replace("\n", " ") + "\n")
    os.replace(tmp, holder)

    child = subprocess.Popen(cmd, start_new_session=True)
    for signum in pending:
        send_group(signum)
    rc = child.wait()
    return 128 - rc if rc < 0 else rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
