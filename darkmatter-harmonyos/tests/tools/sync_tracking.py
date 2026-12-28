#!/usr/bin/env python3
"""Sync TEST-EXECUTION-TRACKING.csv from the test case documents.

The markdown documents are the single source of truth. This script only
copies ID / category / priority / name / prerequisites into the tracking
sheet and keeps any execution results already recorded there.

Usage:
    python3 tests/tools/sync_tracking.py
"""
import csv
import glob
import os
import re
import sys

DOCS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs")
CSV_PATH = os.path.normpath(os.path.join(DOCS, "templates", "TEST-EXECUTION-TRACKING.csv"))
HEADERS = [
    "Test Case ID", "Category", "Priority", "Test Name",
    "Estimated Time (min)", "Prerequisites", "Status",
    "Result", "Bug ID", "Execution Date", "Executed By",
    "Notes", "Screenshot/Log",
]
MINUTES = {"P0": 5, "P1": 3, "P2": 2, "P3": 1}
CATEGORY = {
    "HOST": "主机连接", "TUN": "隧道与映射", "WEB": "网页服务", "KEY": "密钥管理",
    "SET": "设置与外观", "STB": "稳定性与适配", "SEC": "安全",
}


def clean(text):
    text = re.sub(r"<br\s*/?>", "；", text)
    text = re.sub(r"&lt;", "<", text)
    text = re.sub(r"&gt;", ">", text)
    return text.replace("✅ ", "").strip()


def load_cases():
    cases = []
    for path in sorted(glob.glob(os.path.join(DOCS, "0[1-7]-*-TEST-CASES.md"))):
        with open(path, encoding="utf-8") as f:
            for line in f:
                if not line.startswith("| TC-"):
                    continue
                cells = [c.strip() for c in line.strip().strip("|").split("|")]
                if len(cells) < 6:
                    continue
                case_id, name, priority, prereq = cells[0], cells[1], cells[2], cells[3]
                cases.append([
                    case_id, CATEGORY.get(case_id.split("-")[1], ""), priority, name,
                    MINUTES.get(priority, ""), clean(prereq), "Not Started",
                    "", "", "", "", "", "",
                ])
    return cases


def load_existing():
    done = {}
    if not os.path.exists(CSV_PATH):
        return done
    with open(CSV_PATH, encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            if row.get("Test Case ID", "").startswith("TC-") and row.get("Status") != "Not Started":
                done[row["Test Case ID"]] = row
    return done


def main():
    cases = load_cases()
    if not cases:
        print("no test cases found")
        sys.exit(1)
    done = load_existing()
    kept = 0
    for row in cases:
        old = done.get(row[0])
        if old:
            for index in range(6, len(HEADERS)):
                row[index] = old.get(HEADERS[index], "") or ""
            kept += 1
    with open(CSV_PATH, "w", newline="", encoding="utf-8-sig") as f:
        writer = csv.writer(f)
        writer.writerow(HEADERS)
        writer.writerows(cases)
    print("test cases: %d, execution records kept: %d -> %s" % (len(cases), kept, CSV_PATH))


if __name__ == "__main__":
    main()
