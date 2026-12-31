#!/usr/bin/env python3
"""preview.lua is exactly what src/hub builds, splits back into it, and its line numbers lead back to the source.

Usage: python3 scripts/test_hub.py
"""
import contextlib
import io

import hub

built = hub.OUT.read_text()
assert not hub.edited_by_hand(), "preview.lua was edited directly"
assert hub.STAMP.sub("", built) == hub.joined(), "preview.lua is out of date: run hub.py build"
assert hub.parts(built) == hub.sources(), "split doesn't give the source files back"
for wanted in ("function autopilot.nextUp()", "function rafting.runVoyage(o)"):
    line = next(i for i, l in enumerate(built.splitlines(), 1) if l.startswith(wanted))
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        hub.where(line)
    path, n = out.getvalue().split()[0].split(":")
    assert (hub.ROOT / path).read_text().splitlines()[int(n) - 1].startswith(wanted), wanted
print("hub ok")
