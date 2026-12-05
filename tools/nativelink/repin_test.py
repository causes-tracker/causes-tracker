"""Checks the tree :repin builds against the committed pin.

argv[1] is the committed pin.bzl, argv[2] the committed rootfs.manifest,
argv[3] the tree :repin built, argv[4] the output to touch on success.
"""

import os
import sys

pin_path, manifest_path, tree, out = sys.argv[1:5]

PIN = "tools/nativelink/pin.bzl"
MANIFEST = "tools/nativelink/rootfs.manifest"
STALE = "the committed pin is stale; see tools/nativelink/README.md"


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


found = sorted(
    os.path.relpath(os.path.join(parent, name), tree)
    for parent, _, names in os.walk(tree)
    for name in names
)
assert found == [PIN, MANIFEST], found
assert read(os.path.join(tree, PIN)) == read(pin_path), STALE
assert read(os.path.join(tree, MANIFEST)) == read(manifest_path), STALE

with open(out, "w", encoding="utf-8") as fh:
    fh.write("ok")
