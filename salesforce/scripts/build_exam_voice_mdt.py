#!/usr/bin/env python3
"""Builds the Exam_Voice__mdt records from the two source files.

Run from the salesforce/ folder:  python3 scripts/build_exam_voice_mdt.py

- data/exam_voice_rules.md: the text between "---- RULES" and "---- END RULES"
  becomes the Rules record (DeveloperName from RULES_NAME below; bump it when
  the rules change so the newest one wins).
- data/exam_voice_examples.txt: each "=== Name | style | count" block becomes
  an Example record.

Checks each example: option count matches, at least one correct option, a Why
line, and the correct option is not the single longest by more than 5%.
Writes force-app/main/default/customMetadata/Exam_Voice.*.md-meta.xml and
deletes stale Exam_Voice records it no longer produces.
"""
import glob
import os
import re
import sys
from xml.sax.saxutils import escape

RULES_NAME = "Rules_v3"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RULES_MD = os.path.join(ROOT, "data", "exam_voice_rules.md")
EXAMPLES_TXT = os.path.join(ROOT, "data", "exam_voice_examples.txt")
OUT_DIR = os.path.join(ROOT, "force-app", "main", "default", "customMetadata")
MAX_BODY = 32768


def rules_text():
    text = open(RULES_MD, encoding="utf-8").read()
    m = re.search(r"---- RULES[^\n]*\n(.*?)\n---- END RULES", text, re.S)
    if not m:
        sys.exit("RULES block not found in " + RULES_MD)
    return m.group(1).strip()


def examples():
    out = []
    cur = None
    for raw in open(EXAMPLES_TXT, encoding="utf-8").read().splitlines():
        if raw.startswith("#") and cur is None:
            continue
        if raw.startswith("==="):
            parts = [p.strip() for p in raw[3:].split("|")]
            if len(parts) != 3:
                sys.exit("Bad header: " + raw)
            cur = {"name": parts[0], "style": parts[1], "count": int(parts[2]), "lines": []}
            out.append(cur)
            continue
        if cur is not None:
            cur["lines"].append(raw)
    for e in out:
        while e["lines"] and not e["lines"][-1].strip():
            e["lines"].pop()
        e["body"] = "\n".join(e["lines"]).strip()
    return out


def check(e):
    problems = []
    opts = [l for l in e["lines"] if l.startswith("+ ") or l.startswith("- ")]
    correct = [l[2:].strip() for l in opts if l.startswith("+ ")]
    wrong = [l[2:].strip() for l in opts if l.startswith("- ")]
    if len(opts) != e["count"]:
        problems.append("expected %d options, found %d" % (e["count"], len(opts)))
    if not correct:
        problems.append("no correct option")
    if not any(l.startswith("Why: ") for l in e["lines"]):
        problems.append("missing Why line")
    if correct and wrong:
        longest_wrong = max(len(w) for w in wrong)
        for c in correct:
            if len(c) > longest_wrong * 1.05:
                problems.append("correct option is the longest (%d vs %d chars)" % (len(c), longest_wrong))
    if not re.match(r"^[A-Za-z][A-Za-z0-9_]{0,39}$", e["name"]) or "__" in e["name"] or e["name"].endswith("_"):
        problems.append("bad DeveloperName")
    return problems


def value(field, v, kind="string"):
    return (
        "    <values>\n"
        "        <field>%s</field>\n"
        '        <value xsi:type="xsd:%s">%s</value>\n'
        "    </values>\n" % (field, kind, escape(str(v)))
    )


def record(name, label, kind, body, style=None, count=None):
    if len(body) > MAX_BODY:
        sys.exit("%s body is %d chars, over %d" % (name, len(body), MAX_BODY))
    xml = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<CustomMetadata xmlns="http://soap.sforce.com/2006/04/metadata" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xmlns:xsd="http://www.w3.org/2001/XMLSchema">\n'
        "    <label>%s</label>\n"
        "    <protected>false</protected>\n" % escape(label[:40])
    )
    xml += value("Active__c", "true", "boolean")
    xml += value("Body__c", body)
    xml += value("Kind__c", kind)
    if count is not None:
        xml += value("Option_Count__c", count, "double")
    if style:
        xml += value("Style_Tag__c", style)
    xml += "</CustomMetadata>\n"
    path = os.path.join(OUT_DIR, "Exam_Voice.%s.md-meta.xml" % name)
    with open(path, "w", encoding="utf-8") as f:
        f.write(xml)
    return path


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    written = set()
    written.add(record(RULES_NAME, "Exam voice rules " + RULES_NAME[-2:], "Rules", rules_text()))
    failed = False
    exs = examples()
    for e in exs:
        problems = check(e)
        if problems:
            failed = True
            print("FIX %s: %s" % (e["name"], "; ".join(problems)))
            continue
        written.add(record(e["name"], e["name"].replace("_", " "), "Example", e["body"], e["style"], e["count"]))
    for old in glob.glob(os.path.join(OUT_DIR, "Exam_Voice.*.md-meta.xml")):
        if old not in written:
            os.remove(old)
            print("removed stale", os.path.basename(old))
    print("wrote %d records (%d examples)" % (len(written), len(written) - 1))
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
