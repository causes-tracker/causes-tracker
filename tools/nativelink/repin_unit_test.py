"""Unit checks for repin.py.

argv[1] is repin.py, argv[2] the committed pin.bzl, argv[3] the output to
touch on success.
"""

import importlib.util
import os
import sys
import tempfile

mod_path, pin_path, out = sys.argv[1:4]

spec = importlib.util.spec_from_file_location("repin", mod_path)
repin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(repin)

NEW = "0123456789abcdef" * 4


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)


pin = read(pin_path)

with tempfile.TemporaryDirectory() as td:
    digest_file = os.path.join(td, "layer.digest")
    pin_src = os.path.join(td, "pin.bzl")
    pin_out = os.path.join(td, "pin.out")
    argv = ["prog", "pin", digest_file, pin_src, pin_out]

    # The committed pin.bzl and a digest file as make_layer.py writes it,
    # newline-terminated: only the digest line moves.
    write(digest_file, NEW + "\n")
    write(pin_src, pin)
    assert repin.main(argv) == 0
    got = read(pin_out)
    want_line = 'WORKER_LAYER_DIGEST = "{}"'.format(NEW)
    old_lines, new_lines = pin.splitlines(), got.splitlines()
    assert len(old_lines) == len(new_lines), got
    changed = [b for a, b in zip(old_lines, new_lines) if a != b]
    assert changed == [want_line], changed
    assert got.endswith("\n"), got

    write(pin_src, "OTHER = 1\n")
    assert repin.main(argv) == 1
    write(pin_src, pin + pin)
    assert repin.main(argv) == 1

    write(digest_file, "not-a-digest\n")
    write(pin_src, pin)
    assert repin.main(argv) == 1

    # apply overwrites the files the tree holds, with the checkout's own
    # modes, and leaves the checkout's other files.
    tree = os.path.join(td, "tree")
    root = os.path.join(td, "root")
    write(os.path.join(tree, "a/pin"), "new pin\n")
    os.chmod(os.path.join(tree, "a/pin"), 0o444)
    os.chmod(os.path.join(tree, "a"), 0o555)
    write(os.path.join(root, ".buckroot"), "")
    write(os.path.join(root, "a/pin"), "old pin\n")
    write(os.path.join(root, "a/kept"), "kept\n")
    try:
        # From a directory below the project root, as buck2 run may start it.
        assert repin.main(["prog", "apply", tree, os.path.join(root, "a")]) == 0
    finally:
        os.chmod(os.path.join(tree, "a"), 0o755)
    assert read(os.path.join(root, "a/pin")) == "new pin\n"
    assert read(os.path.join(root, "a/kept")) == "kept\n"
    assert os.stat(os.path.join(root, "a/pin")).st_mode & 0o200
    assert os.stat(os.path.join(root, "a")).st_mode & 0o200

    assert repin.main(["prog", "aply", tree, root]) == 1

    # Outside any project there is nowhere to copy to.
    assert repin.main(["prog", "apply", tree, td]) == 1

with open(out, "w", encoding="utf-8") as fh:
    fh.write("ok")
