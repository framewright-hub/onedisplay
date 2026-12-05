#!/usr/bin/env python3
"""Checks the translations in Sources/OneDisplay/Strings.swift.

Every text the interface passes to L("...") must have a row with five non-empty translations
(Polish, German, Dutch, Japanese, Finnish), and each translation must keep the placeholders of
its key. Names shown through L(x.name), such as layouts and country themes, are checked too.
Exit code 0 when everything is complete.
"""
import glob, os, re, sys

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources", "OneDisplay")
literal = r'"((?:[^"\\]|\\.)*)"'
table_source = open(os.path.join(root, "Strings.swift"), encoding="utf-8").read()
table = {}
for match in re.finditer(literal + r"\s*:\s*\[(.*?)\]", table_source, re.S):
    table[match.group(1)] = re.findall(literal, match.group(2))

used = []
for path in sorted(glob.glob(os.path.join(root, "*.swift"))):
    if path.endswith(("Strings.swift", "Localization.swift")):
        continue
    for match in re.finditer(r"\bL\(" + literal, open(path, encoding="utf-8").read()):
        if match.group(1) not in used:
            used.append(match.group(1))
# Names that reach L() through a variable.
used += ["Halves", "Thirds", "Wide Centre", "Two Thirds", "Main + Stack", "Quarters", "Six", "Blank", "Custom",
         "Poland", "Germany", "Finland", "Netherlands", "Japan", "United States"]

languages = ["Polish", "German", "Dutch", "Japanese", "Finnish"]
problems = []
placeholders = lambda s: re.findall(r"%[@d]", s)
for key in used:
    row = table.get(key)
    if row is None:
        problems.append(f"missing row: {key!r}")
        continue
    if len(row) != 5:
        problems.append(f"{len(row)} translations instead of 5: {key!r}")
        continue
    for name, text in zip(languages, row):
        if not text.strip():
            problems.append(f"empty {name}: {key!r}")
        if placeholders(text) != placeholders(key):
            problems.append(f"placeholders differ in {name}: {key!r}")
        if key.startswith(" ") != text.startswith(" "):
            problems.append(f"leading space differs in {name}: {key!r}")
unused = [key for key in table if key not in used]
for key in unused:
    problems.append(f"row is never used: {key!r}")

if problems:
    print("\n".join(problems))
    print(f"FAIL: {len(problems)} problem(s)")
    sys.exit(1)
print(f"PASS: {len(set(used))} texts, {len(languages)} languages each")
