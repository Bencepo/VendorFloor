#!/usr/bin/env python3
"""Translations: writes tools/Locales.template.lua (every text, English = English) and prints
how complete each Locales.xxXX.lua is. Run from the repo root: python3 tools/locales.py

Keys are the texts in L["..."] in the code. A text in a table is marked there (L["..."] in the table), never
looked up later through L[variable]: this script could not see it (#173, found by Nafancheg). The two lists
that need their English text at run time are read here (INDIRECT); tests/locales_spec.lua allows no other.

--carry: an English text that changed a little keeps its translation (#173). The line gets the new key and the
note "-- review: was ...", which goes once a translator has looked at it. Only when the match is certain (CARRY)
and both texts hold the same placeholders; less certain ones are only listed."""
import difflib, glob, re, sys

LIT = r'"(?:[^"\\]|\\.)*"'
KEY = re.compile(r'L\[(' + LIT + r')\]')
ENTRY = re.compile(r'^\s*\[(' + LIT + r')\]\s*=', re.M)
HOLDER = re.compile(r'%[-+#0]*\d*(?:\.\d+)?[a-zA-Z%]')
CARRY, MAYBE = 0.9, 0.6
INDIRECT = [  # file, the list, its texts
    ("WaylaidData.lua", r"W\.TALENTS = \{(.*?)\n\}", r"name = (" + LIT + ")"),
    ("Libs/BencepoUI/BencepoUI.lua", r"local KIT_SOUNDS = \{(.*?)\n\}", r'\{ "\w+", (' + LIT + r") \}"),
]


def read(f):
    return open(f, encoding="utf-8", newline="").read()


code = {'"No sound"'}  # the first one of BencepoUI's list of sounds
for f in sorted(glob.glob("*.lua")):
    if not re.match(r"Locales\.....\.lua|WhatsNew", f):
        code |= set(KEY.findall(read(f)))
for f, block, texts in INDIRECT:
    found = re.search(block, read(f), re.S)
    if not found:
        sys.exit(f"{f}: the list of texts is gone, see INDIRECT")
    if texts:
        code |= set(re.findall(texts, found.group(1)))
keys = sorted(code, key=lambda k: (k.lower(), k))  # same order on every run

out = ["-- VendorFloor translation template. Copy this file to Locales.xxXX.lua (your client language,",
       "-- e.g. frFR), set the language in the line below and translate the right side of each line.",
       "-- Keep %s, %d, %% and the like in the same order. A line left in English stays English.",
       "-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE and CONTRIBUTING.md.",
       "local _, ns = ...",
       'if not ns or type(ns.L) ~= "table" or GetLocale() ~= "xxXX" then return end',
       "",
       "local tr = {"]
out += [f"\t[{k}] = {k}," for k in keys]
out += ["}", "", "for key, value in pairs(tr) do ns.L[key] = value end", ""]
open("tools/Locales.template.lua", "w", encoding="utf-8").write("\n".join(out))
print(f"{len(keys)} texts. Template: tools/Locales.template.lua")

for f in sorted(glob.glob("Locales.????.lua")):
    text = read(f)
    have = set(ENTRY.findall(text))
    missing, stale = [k for k in keys if k not in have], sorted(have - code)
    pairs = sorted(((difflib.SequenceMatcher(None, old, new, False).ratio(), old, new) for old in stale for new in missing), reverse=True)
    used, notes = set(), []
    for ratio, old, new in pairs:
        if ratio < MAYBE:
            break
        if old in used or new in used:
            continue
        used |= {old, new}
        if HOLDER.findall(old) != HOLDER.findall(new):
            notes.append(f"  placeholders differ, English until updated: {old} -> {new}")
        elif ratio < CARRY or "--carry" not in sys.argv:
            notes.append(f"  {'carry' if ratio >= CARRY else 'maybe the same'} ({ratio:.2f}): {old} -> {new}")
        else:
            # a note of the translator behind the line stays (#173: it made the line not match, yet it counted as carried)
            text, n = re.subn(r"^(\s*)\[" + re.escape(old) + r"\](\s*=\s*\"(?:[^\"\\]|\\.)*\",)[^\S\r\n]*(?:-- review: was .*?|(--.*?))?(\r?)$",
                              lambda m: f"{m[1]}[{new}]{m[2]} -- review: was {old}" + (f" {m[3]}" if m[3] else "") + m[4],
                              text, count=1, flags=re.M)
            if not n:
                notes.append(f"  not carried, the line has an unusual form: {old} -> {new}")
                continue
            have.add(new)
            have.discard(old)
    if "--carry" in sys.argv:
        open(f, "w", encoding="utf-8", newline="").write(text)
    missing, stale = [k for k in keys if k not in have], sorted(have - code)
    review = text.count("-- review: was ")
    print(f"{f[8:12]}: {len(keys) - len(missing)}/{len(keys)} translated" + (f", {review} to review" if review else "")
          + (f", {len(stale)} no longer used" if stale else ""))
    print("\n".join(notes + [f"  missing: {k}" for k in missing]))
