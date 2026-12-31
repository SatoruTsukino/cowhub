#!/usr/bin/env python3
"""The hub's source is src/hub/*.lua. luascripts/preview.lua is those files joined in name order, one Luau chunk.

  hub.py build [--force]   join src/hub into preview.lua, regenerate the hub part of FUNCTIONS.md
  hub.py split [--force]   write an edited preview.lua back into src/hub (after merging a branch that edited it directly)
  hub.py find <name>       where a function, field, flag or file name is defined and used
  hub.py where <line> [cowhub]   the src/hub line behind a line number of preview.lua (or cowhub.lua)

In the built file, "-- @file NAME" starts each source file, and the last line, "-- @build HASH", covers everything above
it: build refuses to overwrite a preview.lua that was edited by hand, unless --force.
"""
import hashlib
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "src" / "hub"
OUT = ROOT / "luascripts" / "preview.lua"
DOC = ROOT / "FUNCTIONS.md"
MARK = re.compile(r"^-- @file (\d\d-[\w-]+\.lua)\n", re.M)
STAMP = re.compile(r"^-- @build ([0-9a-f]+)\n?\Z", re.M)

FUNC = re.compile(r"^(\s*)(?:local\s+)?function\s+([\w.:]+)\s*(\(.*?\))")
ASSIGNED = re.compile(r"^(\s*)(local\s+)?([\w.:]+)\s*=\s*function\s*(\(.*?\))")
TOP = re.compile(r"^(?:local\s+)?(?:function\s+)?([A-Za-z_][\w.:]*)\s*(?:\(|=|$)|^(do)\b")
FLAG = re.compile(r'\bFlag = "(\w+)"|optionDropdown\(\w+, "([^"]+)", "(\w+)"')
SAVED = re.compile(r'"([\w%]+\.(?:jsonl?|txt|log|rfld))"')


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()[:16]


def sources():
    return {p.name: p.read_text() for p in sorted(SRC.glob("*.lua"))}


def joined():
    return "".join(f"-- @file {name}\n{text}" for name, text in sources().items())


def parts(text):
    """{file name: content} of a built file."""
    text = STAMP.sub("", text)
    bits = MARK.split(text)
    names = bits[1::2]
    if bits[0].strip() or not names or names != sorted(set(names)):
        sys.exit("hub: the '-- @file' lines are missing, doubled or out of order")
    return dict(zip(names, bits[2::2]))


def edited_by_hand():
    if not OUT.exists():
        return False
    text = OUT.read_text()
    stamp = STAMP.search(text)
    return not stamp or digest(text[:stamp.start()]) != stamp[1]


def build(force):
    files = sources()
    if not files:
        sys.exit("hub: no files in src/hub")
    for name, text in files.items():
        if not re.fullmatch(r"\d\d-[\w-]+\.lua", name):
            sys.exit(f"hub: {name} must be named NN-name.lua")
        if not text.endswith("\n") or MARK.search(text) or STAMP.search(text):
            sys.exit(f"hub: {name} must end with a newline and hold no '-- @file' or '-- @build' line")
    if edited_by_hand() and not force:
        sys.exit("hub: preview.lua was edited directly. Keep those edits: hub.py split. Drop them: hub.py build --force")
    text = joined()
    text += f"-- @build {digest(text)}\n"
    if not OUT.exists() or OUT.read_text() != text:
        OUT.write_text(text)
    index()
    print(f"hub: built {OUT.name} from {len(files)} files, {text.count(chr(10))} lines")


def split(force):
    text = OUT.read_text()
    if re.search(r"^(<<<<<<<|>>>>>>>) ", text, re.M):
        sys.exit("hub: preview.lua still has merge conflicts")
    files = parts(text)
    if not force:
        dirty = subprocess.run(["git", "diff", "--name-only", "--", "src/hub"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
        new = subprocess.run(["git", "ls-files", "-o", "--exclude-standard", "--", "src/hub"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
        if dirty or new:
            sys.exit("hub: unstaged edits in src/hub would be overwritten (--force to do it anyway):\n" + dirty + new)
    SRC.mkdir(parents=True, exist_ok=True)
    for old in SRC.glob("*.lua"):
        if old.name not in files:
            print(f"hub: removing {old.name}, no longer in preview.lua")
            old.unlink()
    changed = [n for n, t in files.items() if not (SRC / n).exists() or (SRC / n).read_text() != t]
    for name in changed:
        (SRC / name).write_text(files[name])
    print(f"hub: {len(changed)} of {len(files)} files updated: {', '.join(changed)}")
    build(True)


def scan():
    """Every source line as (file, line number, text, enclosing top-level statement)."""
    for name, text in sources().items():
        top = ""
        for n, line in enumerate(text.splitlines(), 1):
            m = TOP.match(line)
            if m and not line.startswith("end"):
                top = m[1] or "do block"
                if top == "local":
                    top = line[6:]
            yield name, n, line, top


def find(query):
    q = re.escape(query)
    word = re.compile(rf"(?<![\w]){q}(?![\w])", re.I)
    lines = list(scan())
    if not any(word.search(l[2]) for l in lines):
        word = re.compile(q, re.I)
    owner, _, field = query.rpartition(".")
    declared = re.compile(rf"\b{re.escape(field)}\s*=(?!=)") if owner else None
    defs, uses = [], []
    for name, n, line, top in lines:
        m = FUNC.match(line) or ASSIGNED.match(line)
        flag = FLAG.search(line)
        inside = declared and top.lower() == owner.lower() and declared.search(line)
        if not (word.search(line) or inside):
            continue
        is_def = (inside or m and word.search(m[0]) or flag and word.search(flag[1] or flag[3])
                  or re.match(rf"\s*(local\s+)?{q}\s*=\s*\{{", line, re.I))
        code = line.split("--")[0]
        sets = re.search(rf"{q}\s*(?:[-+*/]|\.\.)?=(?!=)", code, re.I)
        row = f"src/hub/{name}:{n}  [{top}]{' SETS' if sets and not is_def else ''}  {line.strip()[:150]}"
        (defs if is_def else uses).append(row)
    if not defs and not uses:
        sys.exit(f"hub: nothing matches {query}")
    print("\n".join([f"defined ({len(defs)})", *defs, f"used ({len(uses)})", *uses]))


def where(number, which="preview"):
    lines = (ROOT / "luascripts" / f"{which}.lua").read_text().splitlines()
    if not 1 <= number <= len(lines):
        sys.exit(f"hub: {which}.lua has {len(lines)} lines")
    text = lines[number - 1]
    start = next((i for i in range(number - 1, -1, -1) if MARK.match(lines[i] + "\n")), None)
    if start is None:
        sys.exit(f"hub: {which}.lua was built before the split; no '-- @file' lines")
    name = MARK.match(lines[start] + "\n")[1]
    guess = max(number - 1 - start, 1)
    # cowhub.lua leaves out the staging blocks and may be older: take the nearest identical line
    rows = [r for r in scan() if r[0] == name]
    same = [r for r in rows if r[2] == text]
    if same:
        hit = min(same, key=lambda r: abs(r[1] - guess))
        print(f"src/hub/{name}:{hit[1]}  [{hit[3]}]  {text.strip()}")
    else:
        print(f"src/hub/{name}, near line {guess} (that line has changed since)  {text.strip()}")


def comment_above(lines, i):
    """First sentence of the comment block right above line i."""
    block = []
    while i > 0 and re.match(r"\s*-- ?[^=\-@]", lines[i - 1]):
        i -= 1
        block.insert(0, lines[i].strip().lstrip("-").strip())
    text = re.split(r"(?<=[a-z)])\. |(?<=[a-z)])\.$", " ".join(block))[0]
    return text[:160].replace("|", "\\|")


def index():
    """Regenerates the hub part of FUNCTIONS.md. Descriptions written there by hand stay; ones in _italics_ come from
    the comment above the function and are refreshed."""
    doc = DOC.read_text()
    begin, stop = doc.index("## Main Script Hub"), doc.index("## Trick or Treat Autofarm")
    kept = {}
    for name, about in re.findall(r"^\| \[[^\]]*\]\([^)]*\) \| `([\w.:]+)[^`]*` \| (.*) \|$", doc[begin:stop], re.M):
        if about and not re.fullmatch(r"_.*_", about):
            kept.setdefault(name, about)
    toc, body, flags, saved, total = [], [], [], {}, 0
    for name, text in sources().items():
        lines, rows = text.splitlines(), []
        for i, line in enumerate(lines):
            m, a = FUNC.match(line), ASSIGNED.match(line)
            if m:
                fn, args = m[2], m[3]
            elif a and (a[2] or not a[1] or re.search(r"[.:]", a[3])):
                fn, args = a[3], a[4]
            else:
                fn = None
            if fn:
                auto = comment_above(lines, i)
                about = kept.get(fn) or (f"_{auto}_" if auto else "")
                rows.append(f"| [{i + 1}](src/hub/{name}#L{i + 1}) | `{fn}{args}` | {about} |")
            f = FLAG.search(line)
            if f:
                label = f[2]
                for near in [] if label else lines[i:i + 1] + lines[max(0, i - 12):i][::-1]:
                    title = re.search(r'\bName = "([^"]+)"', near)
                    if title:
                        label = title[1]
                        break
                flags.append(f"| `{f[1] or f[3]}` | {(label or '').replace('|', '/')} | [{name}:{i + 1}](src/hub/{name}#L{i + 1}) |")
            for s in SAVED.findall(line):
                saved.setdefault(s, []).append(f"[{name}:{i + 1}](src/hub/{name}#L{i + 1})")
        total += len(rows)
        toc.append(f"| [`{name}`](src/hub/{name}) | {len(lines)} | {len(rows)} |")
        if rows:
            body += [f"### `{name}`", "", "| Line | Function | Description |", "| :--- | :--- | :--- |", *rows, ""]
    section = ["## Main Script Hub (`cowhub.lua` / `preview.lua`)", "",
               "Generated by `scripts/hub.py build`; edit only descriptions. Source: `src/hub/`, joined into `luascripts/preview.lua`;",
               "`luascripts/cowhub.lua` is promoted from that. `_Italic_` descriptions come from the comment above the function.", "",
               f"**Total Functions**: `{total}`", "",
               "| File | Lines | Functions |", "| :--- | :--- | :--- |", *toc, "", *body,
               "### UI flags", "", "| Flag | Control | Where |", "| :--- | :--- | :--- |", *sorted(flags), "",
               "### Saved files", "", "| File | Named in |", "| :--- | :--- |",
               *(f"| `{s}` | {', '.join(at)} |" for s, at in sorted(saved.items())), "", "---", ""]
    new = doc[:begin] + "\n".join(section) + "\n" + doc[stop:]
    if new != doc:
        DOC.write_text(new)


def main():
    args = [a for a in sys.argv[1:] if a != "--force"]
    force = "--force" in sys.argv
    if args == ["build"]:
        build(force)
    elif args == ["split"]:
        split(force)
    elif len(args) == 2 and args[0] == "find":
        find(args[1])
    elif len(args) in (2, 3) and args[0] == "where" and args[1].isdigit():
        where(int(args[1]), *args[2:])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
