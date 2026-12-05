"""Writes a built layer's digest over pin.bzl's WORKER_LAYER_DIGEST.

pin_update.py <digest file> <pin.bzl>
"""

import re
import sys

_PIN = re.compile('^WORKER_LAYER_DIGEST = "([^"]*)"$', re.MULTILINE)


def main(argv):
    digest_file, pin_path = argv[1:3]
    with open(digest_file, encoding="utf-8") as fh:
        digest = fh.read().strip()
    if not re.fullmatch("[0-9a-f]{64}", digest):
        sys.stderr.write("{} does not hold a sha256: {!r}\n".format(digest_file, digest))
        return 1
    with open(pin_path, encoding="utf-8") as fh:
        text = fh.read()
    old = _PIN.findall(text)
    if len(old) != 1:
        sys.stderr.write(
            "{} has {} WORKER_LAYER_DIGEST lines, expected 1\n".format(pin_path, len(old))
        )
        return 1
    with open(pin_path, "w", encoding="utf-8") as fh:
        fh.write(_PIN.sub('WORKER_LAYER_DIGEST = "{}"'.format(digest), text))
    sys.stdout.write("WORKER_LAYER_DIGEST {} -> {}\n".format(old[0], digest))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
