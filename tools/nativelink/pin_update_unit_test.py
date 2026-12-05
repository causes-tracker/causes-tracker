"""Unit checks for pin_update.py.

argv[1] is pin_update.py, argv[2] the committed pin.bzl, argv[3] the output
to touch on success.
"""

import contextlib
import importlib.util
import io
import os
import sys
import tempfile

mod_path, pin_path, out = sys.argv[1:4]

spec = importlib.util.spec_from_file_location("pin_update", mod_path)
pin_update = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pin_update)

NEW = "0123456789abcdef" * 4


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def write(path, text):
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)


pin = read(pin_path)

with tempfile.TemporaryDirectory() as td:
    digest_file = os.path.join(td, "layer.digest")
    dest = os.path.join(td, "pin.bzl")
    argv = ["prog", digest_file, dest]

    # The committed pin.bzl and a digest file as make_layer.py writes it,
    # newline-terminated: only the digest line moves.
    write(digest_file, NEW + "\n")
    write(dest, pin)
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        assert pin_update.main(argv) == 0
    got = read(dest)
    want_line = 'WORKER_LAYER_DIGEST = "{}"'.format(NEW)
    old_lines, new_lines = pin.splitlines(), got.splitlines()
    assert len(old_lines) == len(new_lines), got
    changed = [(a, b) for a, b in zip(old_lines, new_lines) if a != b]
    assert [b for _, b in changed] == [want_line], changed
    assert got.endswith("\n"), got
    # The digest it replaced is reported: the README's validation step needs it.
    old = changed[0][0].split('"')[1]
    assert said.getvalue() == "WORKER_LAYER_DIGEST {} -> {}\n".format(old, NEW), said.getvalue()

    for text in ("OTHER = 1\n", pin + pin):
        write(dest, text)
        assert pin_update.main(argv) == 1
        assert read(dest) == text

    write(digest_file, "not-a-digest\n")
    write(dest, pin)
    assert pin_update.main(argv) == 1
    assert read(dest) == pin

with open(out, "w", encoding="utf-8") as fh:
    fh.write("ok")
