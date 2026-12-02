"""scripts/ai/image-openai の単体テスト。鍵の取得と送信は必ず差し替える（本物の Keychain・ネットワークに触れない）。"""
import base64
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import pathlib
import socket
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.dont_write_bytecode = True  # 読み込んだ image-openai の pyc を scripts/ai/ に残さない

_loader = importlib.machinery.SourceFileLoader("image_openai", str(pathlib.Path(__file__).resolve().parent / "image-openai"))
cli = importlib.util.module_from_spec(importlib.util.spec_from_loader("image_openai", _loader))
_loader.exec_module(cli)

KEY = "-".join(["dummy", "key", "for", "test"])  # 実行時に組み立てる（鍵検査に掛からない形）
PNG = b"\x89PNG\r\n\x1a\n" + b"png-body"
JPEG = b"\xff\xd8\xff\xe0" + b"jpeg-body"
WEBP = b"RIFF\x00\x00\x00\x00WEBPVP8 "
USAGE = {"input_tokens_details": {"text_tokens": 100, "image_tokens": 200}, "output_tokens": 1000}
COST = "COST_USD=0.032100"
NO_COST = "COST_USD=0.000000"
CALL = "0123456789ab"
GATE_HINT = "scripts/ai/run"
RETRY_NOTE = "送信済みの可能性あり（run は見積もりで計上）。再実行するかは呼ぶ側が決める"


def row(state="reserved", call=CALL, service="openai-image"):
    return {"call": call, "service": service, "usd": 1.0, "state": state}


def ok_body(image=PNG, usage=USAGE):
    body = {"data": [{"b64_json": base64.b64encode(image).decode("ascii")}]}
    if usage is not None:
        body["usage"] = usage
    return body


class Result:
    def __init__(self, code, out, err, sent, key_reads):
        self.code, self.out, self.err, self.sent, self.key_reads = code, out, err, sent, key_reads

    @property
    def last(self):
        lines = [line for line in self.out.splitlines() if line.strip()]
        return lines[-1] if lines else ""


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = pathlib.Path(os.path.realpath(tmp.name))
        self.root = self.tmp / "repo"
        for d in ("assets/work", "assets/source", "docs/slides", "other"):
            (self.root / d).mkdir(parents=True)
        self.work = self.root / "assets/work"
        self.prompt = self.put("assets/work/prompt.txt", "ハムスターを描く".encode("utf-8"))
        self.out_path = self.work / "out.png"
        self.env = {"STAMPCRUISE_AI_CALL": CALL}  # 本物の環境変数と台帳は使わない
        self.ledger = self.tmp / "ledger.jsonl"
        self.write_ledger(row())

    def write_ledger(self, *rows):
        """dict は JSON の行に、str はそのままの行にする。"""
        self.ledger.write_text("".join((r if isinstance(r, str) else json.dumps(r)) + "\n" for r in rows))

    def put(self, rel, data):
        path = self.root / rel
        path.write_bytes(data)
        return path

    def options(self, **override):
        opts = {"--kind": "hammy", "--prompt-file": self.prompt, "--size": "1024x1024", "--background": "transparent",
                "--quality": "high", "--model": "gpt-image-2.5-sunburst", "--out": self.out_path}
        opts.update({"--" + k.replace("_", "-"): v for k, v in override.items()})
        return opts

    def argv(self, refs=(), **override):
        argv = []
        for name, value in self.options(**override).items():
            argv += [name, str(value)]
        for ref in refs:
            argv += ["--ref", str(ref)]
        return argv

    def run_cli(self, argv=None, status=200, body=None, headers=None, send_error=None, key=KEY, key_error=None, send_hook=None):
        sent, key_reads = [], []

        def read_key():
            key_reads.append(True)
            if key_error:
                raise key_error
            return key

        def send(path, req_headers, req_body):
            sent.append((path, req_headers, json.loads(req_body)))
            if send_hook:
                send_hook()
            if send_error:
                raise send_error
            raw = body if isinstance(body, bytes) else json.dumps(ok_body() if body is None else body).encode()
            return status, {"x-request-id": "req_123"} if headers is None else headers, raw

        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = cli.main(self.argv() if argv is None else argv, root=self.root, read_key=read_key, send=send,
                            env=self.env, ledger=self.ledger)
        self.assertNotIn(KEY, out.getvalue())
        self.assertNotIn(KEY, err.getvalue())
        return Result(code, out.getvalue(), err.getvalue(), sent, len(key_reads))

    def assert_no_output_files(self):
        self.assertEqual(sorted(p.name for p in self.work.iterdir()), ["prompt.txt"])


class InputTest(Base):
    def assert_rejected(self, argv):
        r = self.run_cli(argv)
        self.assertEqual((r.code, r.last, r.sent, r.key_reads), (2, NO_COST, [], 0), r.err)
        self.assertNotIn(GATE_HINT, r.err)  # 台帳検査ではなく入力検査で落ちている
        return r

    def test_missing_required(self):
        for name in self.options():
            with self.subTest(name):
                argv = self.argv()
                i = argv.index(name)
                self.assert_rejected(argv[:i] + argv[i + 2:])
        self.assert_rejected([])

    def test_duplicate_option(self):
        for name, value in self.options().items():
            with self.subTest(name):
                self.assert_rejected(self.argv() + [name, str(value)])

    def test_unknown_or_abbreviated_option(self):
        for extra in (["--host", "example.invalid"], ["--help"], ["-h"], ["extra"]):
            with self.subTest(extra):
                self.assert_rejected(self.argv() + extra)
        argv = self.argv()
        argv[argv.index("--model")] = "--mod"
        self.assert_rejected(argv)

    def test_bad_choices(self):
        for override in ({"quality": "auto"}, {"model": "gpt-image-1"}, {"kind": "x"},
                         {"kind": "Planet"}, {"kind": "planets"}, {"background": "auto"}):
            with self.subTest(override):
                self.assert_rejected(self.argv(**override))

    def test_bad_size(self):
        for size in ("auto", "1024", "1024x1024x1", "0x1024", "1030x1024", "3856x2048", "3840x1264",
                     "800x800", "3840x2176", "+1024x1024", "１０２４x1024", "01024x1024", "1024x01024"):
            with self.subTest(size):
                self.assert_rejected(self.argv(size=size))

    def test_size_boundaries_accepted(self):
        for size in ("1024x640", "3840x2160", "3840x1280"):
            with self.subTest(size):
                self.assertEqual(self.run_cli(self.argv(size=size)).code, 0)
                self.out_path.unlink()

    def test_too_many_refs(self):
        ref = self.put("assets/source/a.png", PNG)
        self.assert_rejected(self.argv(refs=[ref] * 17))
        self.assertEqual(self.run_cli(self.argv(refs=[ref] * 16)).code, 0)

    def test_bad_prompt_file(self):
        outside = self.put("other/prompt.txt", b"x")
        link = self.work / "link.txt"
        link.symlink_to(outside)
        cases = {
            "outside": outside,
            "dotdot": f"{self.work}/../../other/prompt.txt",
            "symlink": link,
            "empty": self.put("assets/work/empty.txt", b""),
            "not utf-8": self.put("assets/work/bin.txt", b"\xff\xfe\x00"),
            "too long": self.put("assets/work/long.txt", b"a" * 32001),
            "missing": self.work / "none.txt",
            "directory": self.work,
        }
        for name, path in cases.items():
            with self.subTest(name):
                self.assert_rejected(self.argv(prompt_file=path))
        longest = self.put("assets/work/max.txt", ("あ" * 32000).encode("utf-8"))
        self.assertEqual(self.run_cli(self.argv(prompt_file=longest)).code, 0)

    def test_symlinked_work_directory(self):
        self.prompt.unlink()
        self.work.rmdir()
        (self.root / "other/prompt.txt").write_bytes(b"x")
        self.work.symlink_to(self.root / "other")
        self.assert_rejected(self.argv())

    def test_bad_out(self):
        existing = self.put("assets/work/existing.png", b"keep")
        dangling = self.work / "dangling.png"
        dangling.symlink_to(self.work / "target.png")
        escape = self.work / "escape"
        escape.symlink_to(self.root / "other")
        cases = {
            "existing": existing,
            "dangling symlink": dangling,
            "extension": self.work / "out.jpg",
            "no parent": self.work / "none/out.png",
            "outside": self.root / "other/out.png",
            "symlinked parent": escape / "out.png",
        }
        for name, path in cases.items():
            with self.subTest(name):
                self.assert_rejected(self.argv(out=path))
        self.assertEqual(existing.read_bytes(), b"keep")

    def test_bad_ref(self):
        outside = self.put("other/a.png", PNG)
        link = self.root / "assets/source/link.png"
        link.symlink_to(outside)
        cases = {
            "outside": outside,
            "work": self.put("assets/work/ref.png", PNG),
            "symlink": link,
            "not image": self.put("assets/source/text.png", b"hello"),
            "too large": self.put("assets/source/big.png", PNG + b"0" * (15000001 - len(PNG))),
            "missing": self.root / "docs/slides/none.png",
            "directory": self.root / "docs/slides",
        }
        for name, path in cases.items():
            with self.subTest(name):
                self.assert_rejected(self.argv(refs=[path]))

    def test_ref_size_limit_accepted(self):
        ref = self.put("assets/source/max.png", PNG + b"0" * (15000000 - len(PNG)))
        self.assertEqual(self.run_cli(self.argv(refs=[ref])).code, 0)


    def test_error_shows_allowed_values(self):
        outside = self.put("other/a.png", PNG)
        size_rule = "--size は各辺 16 の倍数・3840 以下・長辺/短辺 3 以下・総画素 655360〜8294400"
        work_rule = "--prompt-file・--out は assets/work/ の下だけ"
        ref_rule = "--ref は docs/slides/ か assets/source/ の下の PNG・JPEG・WebP（15000000 バイト以下）"
        cases = (
            (self.argv(size="1030x1024"), size_rule),
            (self.argv(size="01024x1024"), size_rule),
            (self.argv(prompt_file=outside), work_rule),
            (self.argv(out=self.root / "other/out.png"), work_rule),
            (self.argv(refs=[outside]), ref_rule),
        )
        for argv, rule in cases:
            with self.subTest(argv=argv):
                r = self.assert_rejected(argv)
                self.assertEqual(len(r.err.splitlines()), 1, r.err)
                self.assertIn(rule, r.err)


class GateTest(Base):
    """scripts/ai/run が予約した call でなければ、鍵を読む前に拒否する。"""

    def assert_refused(self, argv=None):
        r = self.run_cli(argv)
        self.assertEqual((r.code, r.last, r.sent, r.key_reads), (2, NO_COST, [], 0), r.err)
        self.assertIn("scripts/ai/run --service openai-image 経由で呼ぶ（直接起動は不可）", r.err)
        self.assert_no_output_files()

    def test_no_env(self):
        for env in ({}, {"STAMPCRUISE_AI_CALL": ""}):
            with self.subTest(env=env):
                self.env = env
                self.assert_refused()

    def test_call_not_in_ledger(self):
        self.write_ledger(row(call="ffffffffffff"))
        self.assert_refused()

    def test_other_service(self):
        for service in ("openai-image-stub", "t"):
            with self.subTest(service):
                self.write_ledger(row(service=service))
                self.assert_refused()

    def test_settled(self):
        self.write_ledger(row(), row("settled"))
        self.assert_refused()

    def test_no_reserved_row(self):
        self.write_ledger(row("other"))
        self.assert_refused()

    def test_no_ledger(self):
        self.ledger.unlink()
        self.assert_refused()
        self.assertFalse(self.ledger.exists())

    def test_unreadable_ledger(self):
        self.ledger.unlink()
        self.ledger.mkdir()
        self.assert_refused()

    def test_broken_ledger(self):
        for data in (b"", b"{broken\n", b"\xff\xfe\n", b"3\n[]\nnull\n", b"[" * 100000 + b"\n"):
            with self.subTest(data=data[:20]):
                self.ledger.write_bytes(data)
                self.assert_refused()

    def test_checked_before_paths(self):
        self.env = {}
        self.assert_refused(self.argv(prompt_file=self.root / "other/none.txt", size="1x1"))

    def test_broken_lines_are_skipped_and_ledger_is_not_written(self):
        self.ledger.write_bytes(b"{broken\n\xff\n[]\n" + b"".join(
            json.dumps(r).encode() + b"\n" for r in (row("settled", call="ffffffffffff"), row())))
        before = self.ledger.read_bytes()
        r = self.run_cli()
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(self.ledger.read_bytes(), before)

    def test_default_env_and_ledger_location(self):
        home = self.tmp / "home"
        state = home / ".local/state/stamp-cruise"
        state.mkdir(parents=True)
        (state / "ai-ledger.jsonl").write_text(json.dumps(row()) + "\n")
        send = mock.Mock(return_value=(200, {}, json.dumps(ok_body()).encode()))
        with mock.patch.dict(os.environ, {"HOME": str(home), "STAMPCRUISE_AI_CALL": CALL}), \
                contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            code = cli.main(self.argv(), root=self.root, read_key=lambda: KEY, send=send)
        self.assertEqual(code, 0)
        send.assert_called_once()


class FailureTest(Base):
    def assert_failed(self, result, code, last):
        self.assertEqual((result.code, result.last), (code, last), result.err)
        self.assert_no_output_files()

    def test_key_unavailable(self):
        for kw in ({"key_error": RuntimeError(KEY)}, {"key": ""}):
            with self.subTest(list(kw)):
                r = self.run_cli(**kw)
                self.assert_failed(r, 10, NO_COST)
                self.assertEqual(r.sent, [])

    def test_bad_key_shape(self):
        for key in ("abc\r", "abc\n\r", "abc\n\n", "ab c", "abc\t", "ab\nc", "abc\x7f", "abc\u00e9", "鍵", "\n", "\r\n"):
            with self.subTest(key=key):
                r = self.run_cli(key=key)
                self.assert_failed(r, 10, NO_COST)
                self.assertEqual(r.sent, [])

    def test_key_trailing_newline_is_dropped(self):
        for end in ("\n", "\r\n"):
            with self.subTest(end=end):
                r = self.run_cli(key=KEY + end)
                self.assertEqual(r.code, 0, r.err)
                self.assertEqual(r.sent[0][1]["Authorization"], f"Bearer {KEY}")
                self.out_path.unlink()

    def test_auth_rejected(self):
        for status in (401, 403):
            with self.subTest(status):
                r = self.run_cli(status=status, body={"error": {"code": "invalid_api_key", "message": KEY}, "usage": USAGE})
                self.assert_failed(r, 11, NO_COST)
                self.assertIn(f"status={status} error.code=invalid_api_key request_id=req_123", r.err)

    def test_request_rejected(self):
        for status in (400, 404, 422):
            with self.subTest(status):
                r = self.run_cli(status=status, body={"error": {"code": "moderation_blocked", "message": "secret-body"},
                                                      "usage": USAGE})
                self.assert_failed(r, 12, "")
                self.assertIn("error.code=moderation_blocked", r.err)
                self.assertNotIn("secret-body", r.err)

    def test_response_identifiers_do_not_leak_key(self):
        r = self.run_cli(status=400, body={"error": {"code": KEY}}, headers={"x-request-id": KEY})
        self.assert_failed(r, 12, "")
        self.assertIn("error.code=- request_id=-", r.err)

    def test_rate_limit_and_server_error(self):
        for status in (429, 500, 503):
            with self.subTest(status):
                r = self.run_cli(status=status, body={"usage": USAGE})
                self.assert_failed(r, 13, "")
                self.assertEqual(len(r.sent), 1)
                self.assertIn(f"status={status} error.code=- request_id=req_123", r.err)
                self.assertIn(RETRY_NOTE, r.err)

    def test_send_raises(self):
        for exc in (ValueError(f"Invalid header value Bearer {KEY}"), ConnectionError(KEY), socket.timeout(KEY)):
            with self.subTest(type(exc).__name__):
                r = self.run_cli(send_error=exc)
                self.assert_failed(r, 13, "")
                self.assertEqual(len(r.sent), 1)
                self.assertIn(RETRY_NOTE, r.err)

    def test_overall_deadline(self):
        self.assertEqual(cli.TIMEOUT_SEC, 540)
        with mock.patch.object(cli, "TIMEOUT_SEC", 1):
            started = time.monotonic()
            r = self.run_cli(send_hook=lambda: time.sleep(5))
        self.assert_failed(r, 13, "")
        self.assertIn(RETRY_NOTE, r.err)
        self.assertLess(time.monotonic() - started, 4)

    def test_unexpected_status(self):
        for status in (201, 302):
            with self.subTest(status):
                self.assert_failed(self.run_cli(status=status), 14, COST)
                self.assert_failed(self.run_cli(status=status, body=b"<html>"), 14, "")

    def test_no_image(self):
        for body in ({"usage": USAGE}, {"data": [], "usage": USAGE}, {"data": [{}], "usage": USAGE},
                     {"data": [{"b64_json": "!!!"}], "usage": USAGE}, {"data": [{"b64_json": None}], "usage": USAGE}):
            with self.subTest(body=body):
                self.assert_failed(self.run_cli(body=body), 14, COST)
        for body in ({}, [], b"not json", {"data": [], "usage": {"output_tokens": 1}}):
            with self.subTest(body=body):
                self.assert_failed(self.run_cli(body=body), 14, "")

    def test_not_png(self):
        r = self.run_cli(body=ok_body(image=JPEG))
        self.assert_failed(r, 14, COST)
        self.assertNotIn(base64.b64encode(JPEG).decode(), r.out + r.err)

    def test_write_failure_leaves_nothing(self):
        with mock.patch.object(cli.os, "rename", side_effect=OSError(KEY)):
            self.assert_failed(self.run_cli(), 14, COST)

    def test_does_not_overwrite_file_created_during_send(self):
        r = self.run_cli(send_hook=lambda: self.out_path.write_bytes(b"keep"))
        self.assertEqual((r.code, r.last), (14, COST))
        self.assertEqual(self.out_path.read_bytes(), b"keep")
        self.assertEqual(sorted(p.name for p in self.work.iterdir()), ["out.png", "prompt.txt"])


class SuccessTest(Base):
    def test_kinds_do_not_change_request_body(self):
        expected = {"model": "gpt-image-2.5-sunburst", "prompt": "ハムスターを描く", "size": "1024x1024",
                    "background": "transparent", "quality": "high", "n": 1, "output_format": "png"}
        for kind in ("hammy", "creature", "background", "planet"):
            with self.subTest(kind=kind):
                r = self.run_cli(self.argv(kind=kind, size="1024x1024", background="transparent"))
                self.assertEqual(r.code, 0, r.err)
                self.assertEqual(len(r.sent), 1)
                self.assertNotIn("kind", r.sent[0][2])
                self.assertEqual(r.sent[0][2], expected)
                self.out_path.unlink()

    def test_generations(self):
        r = self.run_cli()
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(r.out.splitlines(), [
            "model=gpt-image-2.5-sunburst size=1024x1024 text_tokens=100 image_tokens=200 output_tokens=1000 request_id=req_123",
            COST])
        self.assertEqual(r.key_reads, 1)
        self.assertEqual(r.sent, [(
            "/v1/images/generations",
            {"Authorization": f"Bearer {KEY}", "Content-Type": "application/json"},
            {"model": "gpt-image-2.5-sunburst", "prompt": "ハムスターを描く", "size": "1024x1024",
             "background": "transparent", "quality": "high", "n": 1, "output_format": "png"})])
        self.assertEqual(self.out_path.read_bytes(), PNG)
        self.assertEqual(sorted(p.name for p in self.work.iterdir()), ["out.png", "prompt.txt"])

    def test_edits_keeps_ref_order(self):
        first = self.put("docs/slides/a.webp", WEBP)
        second = self.put("assets/source/b.jpg", JPEG)
        r = self.run_cli(self.argv(refs=[first, second]))
        self.assertEqual(r.code, 0, r.err)
        path, _, body = r.sent[0]
        self.assertEqual(path, "/v1/images/edits")
        self.assertEqual(sorted(body), ["background", "images", "model", "n", "output_format", "prompt", "quality", "size"])
        self.assertEqual(body["images"], [
            {"image_url": "data:image/webp;base64," + base64.b64encode(WEBP).decode()},
            {"image_url": "data:image/jpeg;base64," + base64.b64encode(JPEG).decode()}])

    def test_unreadable_usage_has_no_cost_line(self):
        bad = (None, {}, {"output_tokens": 1},
               {"input_tokens_details": {"text_tokens": 1}, "output_tokens": 1},
               {"input_tokens_details": {"text_tokens": -1, "image_tokens": 0}, "output_tokens": 1},
               {"input_tokens_details": {"text_tokens": True, "image_tokens": 0}, "output_tokens": 1},
               {"input_tokens_details": {"text_tokens": "1", "image_tokens": 0}, "output_tokens": 1})
        for usage in bad:
            with self.subTest(usage=usage):
                r = self.run_cli(body=ok_body(usage=usage))
                self.assertEqual(r.code, 0, r.err)
                self.assertNotIn("COST_USD", r.out)
                self.out_path.unlink()

    def test_zero_usage_never_cancels_reservation(self):
        usage = {"input_tokens_details": {"text_tokens": 0, "image_tokens": 0}, "output_tokens": 0}
        for body, code in ((ok_body(usage=usage), 0), ({"data": [], "usage": usage}, 14)):
            with self.subTest(code):
                r = self.run_cli(body=body)
                self.assertEqual(r.code, code, r.err)
                self.assertNotIn("COST_USD", r.out)
                self.out_path.unlink(missing_ok=True)

    def test_cost_is_fixed_point(self):
        for counts, expected in (((1, 0, 0), "COST_USD=0.000005"), ((0, 0, 100000), "COST_USD=3.000000")):
            with self.subTest(counts):
                usage = {"input_tokens_details": {"text_tokens": counts[0], "image_tokens": counts[1]},
                         "output_tokens": counts[2]}
                self.assertEqual(self.run_cli(body=ok_body(usage=usage)).last, expected)
                self.out_path.unlink()


class DefaultTransportTest(unittest.TestCase):
    """差し替え前の既定の実装。HTTPSConnection と subprocess.run を偽物にして確かめる。"""

    def test_send_posts_once_to_fixed_host_without_following_redirect(self):
        with mock.patch.object(cli.http.client, "HTTPSConnection") as connection:
            res = connection.return_value.getresponse.return_value
            res.status = 302
            res.getheaders.return_value = [("X-Request-Id", "req_1"), ("Location", "https://example.invalid/")]
            res.read.return_value = b"moved"
            got = cli.send_https("/v1/images/generations", {"A": "b"}, b"{}")
        connection.assert_called_once_with("api.openai.com", timeout=540)
        connection.return_value.request.assert_called_once_with(
            "POST", "/v1/images/generations", body=b"{}", headers={"A": "b"})
        self.assertEqual(got, (302, {"x-request-id": "req_1", "location": "https://example.invalid/"}, b"moved"))

    def test_read_key(self):
        done = mock.Mock(returncode=0, stdout=(KEY + "\n").encode())
        with mock.patch.object(cli.subprocess, "run", return_value=done) as run:
            self.assertEqual(cli.read_keychain_key(), KEY + "\n")  # 改行の除去と形の検査は main
        run.assert_called_once_with(
            ["/usr/bin/security", "find-generic-password", "-s", "user-creds/stamp-cruise-openai", "-a", "password", "-w"],
            capture_output=True)

    def test_read_key_failure(self):
        failed = mock.Mock(returncode=44, stdout=b"partial", stderr=b"message")
        with mock.patch.object(cli.subprocess, "run", return_value=failed):
            with self.assertRaises(RuntimeError):
                cli.read_keychain_key()


if __name__ == "__main__":
    unittest.main()
