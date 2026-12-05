"""Builds and applies the worker layer's pin.

repin.py pin <digest file> <pin.bzl> <pin out>
    write a copy of pin.bzl carrying the built layer's digest
repin.py apply <tree> <directory in the checkout>
    copy the files :repin built over their sources
"""

import os
import re
import shutil
import sys

SHA256 = "[0-9a-f]{64}"
PIN = re.compile('^WORKER_LAYER_DIGEST = "{}"$'.format(SHA256), re.MULTILINE)


def _pin(digest_file, pin_path, pin_out):
    with open(digest_file, encoding="utf-8") as fh:
        digest = fh.read().strip()
    if not re.fullmatch(SHA256, digest):
        sys.stderr.write("{} does not hold a sha256: {!r}\n".format(digest_file, digest))
        return 1
    with open(pin_path, encoding="utf-8") as fh:
        text = fh.read()
    new, count = PIN.subn('WORKER_LAYER_DIGEST = "{}"'.format(digest), text)
    if count != 1:
        sys.stderr.write(
            "{} has {} WORKER_LAYER_DIGEST lines, expected 1\n".format(pin_path, count)
        )
        return 1
    with open(pin_out, "w", encoding="utf-8") as fh:
        fh.write(new)
    return 0


def _apply(tree, start):
    root = os.path.abspath(start)
    while not os.path.exists(os.path.join(root, ".buckroot")):
        if root == os.path.dirname(root):
            sys.stderr.write("{} is not inside a buck2 project\n".format(start))
            return 1
        root = os.path.dirname(root)

    # File contents only, so the checkout keeps its own modes and not the
    # read-only ones of build outputs.
    for parent, _, names in os.walk(tree):
        for name in names:
            src = os.path.join(parent, name)
            shutil.copyfile(src, os.path.join(root, os.path.relpath(src, tree)))
    return 0


def main(argv):
    if argv[1] == "pin":
        return _pin(argv[2], argv[3], argv[4])
    if argv[1] == "apply":
        return _apply(argv[2], argv[3])
    sys.stderr.write("unknown mode {!r}\n".format(argv[1]))
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
