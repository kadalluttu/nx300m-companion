#!/usr/bin/env python3
"""Rewrite absolute symlinks in an extracted rootfs tree to relative
in-tree ones (UBIFS/rootfs images are full of absolute symlinks that only
resolve when booted as /). Repeat to fixpoint because links can chain."""
import os
import sys

root = os.path.abspath(sys.argv[1])
changed = 0
for _ in range(5):
    fixed = 0
    for dirpath, dirnames, filenames in os.walk(root):
        for name in filenames + dirnames:
            p = os.path.join(dirpath, name)
            if not os.path.islink(p):
                continue
            target = os.readlink(p)
            if not target.startswith("/"):
                continue
            in_tree = os.path.normpath(root + target)
            if not os.path.exists(in_tree):
                continue  # dangling even in-tree: leave it
            rel = os.path.relpath(in_tree, os.path.dirname(p))
            os.unlink(p)
            os.symlink(rel, p)
            fixed += 1
    changed += fixed
    if fixed == 0:
        break
print(f"fixed {changed} absolute symlinks")
