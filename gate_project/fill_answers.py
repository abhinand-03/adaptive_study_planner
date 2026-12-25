"""Parse official GATE CS answer key PDFs in ANS/ and fill review CSVs.

Rules:
  - Matches strictly by (session, section, question_number).
  - Never mixes CS1, CS2, CS3 or GA vs CS.
  - Never solves or guesses: MTA ("Marks to All"), ambiguous "OR" answers, or
    missing keys leave correct_answer/nat_min/nat_max blank and log the item to
    review/_items_for_manual_review.csv.
  - Always keeps verified = "no".
"""
import csv
import pathlib
import re

import pymupdf

BASE = pathlib.Path(__file__).parent
KEYS_DIR = BASE / "ANS"
REVIEW_DIR = BASE / "review"


def normalize_msq(raw):
    # Accept both "A;C;D" and "A, C, D"
    letters = re.findall(r"[A-D]", raw.upper())
    return ";".join(sorted(set(letters)))


def parse_range_or_answer(qtype, key_str):
    """Return (correct_answer, nat_min, nat_max, flag_reason)."""
    k = re.sub(r"\s+", " ", key_str.strip())
    kl = k.lower()

    if not k or "mta" in kl or "marks to all" in kl or "dropped" in kl:
        return "", "", "", f"MTA / Marks to All ({k})"

    if re.search(r"\bor\b", kl):
        return "", "", "", f"Multiple/OR answer in key ({k})"

    if qtype == "MCQ":
        m = re.fullmatch(r"([A-D])", k.upper())
        if m:
            return m.group(1), "", "", ""
        return "", "", "", f"Unclear MCQ key ({k})"

    if qtype == "MSQ":
        norm = normalize_msq(k)
        if norm:
            return norm, "", "", ""
        return "", "", "", f"Unclear MSQ key ({k})"

    if qtype == "NAT":
        m = re.fullmatch(r"(-?\d+(?:\.\d+)?)\s*(?:to|:)\s*(-?\d+(?:\.\d+)?)", k, re.I)
        if m:
            return "", m.group(1), m.group(2), ""
        m_single = re.fullmatch(r"(-?\d+(?:\.\d+)?)", k)
        if m_single:
            return "", m_single.group(1), m_single.group(1), ""
        return "", "", "", f"Unclear NAT key ({k})"

    return "", "", "", f"Unknown question type {qtype} ({k})"


def parse_2012_or_2013_key(path, year):
    """Parse Code A column from GATE 2012/2013 key PDFs (all MCQ; marks from PDF rules)."""
    answers = {}
    with pymupdf.open(path) as doc:
        txt = "\n".join(pg.get_text(sort=True) for pg in doc)
    # Normalize Unicode hyphens/minus signs (e.g. U+2010 in '‐2 to ‐2')
    txt = re.sub(r"[\u2010\u2011\u2012\u2013\u2014\u2212]", "-", txt)
    for line in txt.splitlines():
        m = re.match(r"^\s*CS\s+(\d+)\s+(Marks\s+to\s+All|[A-D]|MTA)", line, re.I)
        if not m:
            continue
        qnum = int(m.group(1))
        raw_k = m.group(2).strip()
        sec = "GA" if qnum >= 56 else "CS"
        marks = "1" if ((1 <= qnum <= 25) or (56 <= qnum <= 60)) else "2"
        ans, nmin, nmax, flag = parse_range_or_answer("MCQ", raw_k)
        answers[("CS1", sec, qnum)] = ("MCQ", marks, ans, nmin, nmax, flag)
    return answers


def parse_2014_key(path, session):
    """Parse two-column side-by-side GATE 2014 key PDF for one session (CS1/CS2/CS3)."""
    answers = {}
    with pymupdf.open(path) as doc:
        txt = "\n".join(pg.get_text(sort=True) for pg in doc)
    # Normalize Unicode hyphens/minus signs (e.g. U+2010 in '‐2 to ‐2')
    txt = re.sub(r"[\u2010\u2011\u2012\u2013\u2014\u2212]", "-", txt)
    entry_re = re.compile(
        r"\b(GA|CS)\s+(\d+)\s+((?:-?\d+(?:\.\d+)?\s+to\s+-?\d+(?:\.\d+)?)|MTA|Marks\s+to\s+All|[A-D])\s+([12])\b",
        re.I,
    )
    for m in entry_re.finditer(txt):
        sec = m.group(1).upper()
        qnum = int(m.group(2))
        key_raw = m.group(3).strip()
        marks = m.group(4)
        qtype = "NAT" if " to " in key_raw.lower() else "MCQ"
        ans, nmin, nmax, flag = parse_range_or_answer(qtype, key_raw)
        answers[(session, sec, qnum)] = (qtype, marks, ans, nmin, nmax, flag)
    return answers


def parse_modern_key(path, session):
    """Parse standard tabular keys for 2016, 2018, 2022, 2023, 2024, 2025, 2026."""
    answers = {}
    with pymupdf.open(path) as doc:
        txt = "\n".join(pg.get_text(sort=True) for pg in doc)
    # Normalize Unicode hyphens/minus signs (e.g. U+2010 in '‐2 to ‐2')
    txt = re.sub(r"[\u2010\u2011\u2012\u2013\u2014\u2212]", "-", txt)

    row_re = re.compile(
        r"^\s*(\d+)\s+(?:\d+\s+)?(MCQ|MSQ|NAT)\s+(GA|CS(?:-[123])?)\s+(.+?)\s+([12])\s*$",
        re.I,
    )
    for line in txt.splitlines():
        m = row_re.match(line.strip())
        if not m:
            continue
        qnum = int(m.group(1))
        qtype = m.group(2).upper()
        sec_raw = m.group(3).upper()
        sec = "GA" if sec_raw == "GA" else "CS"
        key_raw = m.group(4).strip()
        marks = m.group(5)
        ans, nmin, nmax, flag = parse_range_or_answer(qtype, key_raw)
        answers[(session, sec, qnum)] = (qtype, marks, ans, nmin, nmax, flag)
    return answers


def load_answers_for_paper(paper_name):
    """Load {(session, section, qnum): (qtype, marks, ans, nmin, nmax, flag)}."""
    if paper_name == "GATE_CS_2012":
        return parse_2012_or_2013_key(KEYS_DIR / "GATE_CS_2012_key.pdf", 2012)
    if paper_name == "GATE_CS_2013":
        return parse_2012_or_2013_key(KEYS_DIR / "GATE_CS_2013_key.pdf", 2013)
    if paper_name == "GATE_CS1,2,3_2014":
        out = {}
        for s in ("CS1", "CS2", "CS3"):
            out.update(parse_2014_key(KEYS_DIR / f"GATE_{s}_2014_key.pdf", s))
        return out
    if paper_name == "GATE_CS1,2_2016":
        out = {}
        for s in ("CS1", "CS2"):
            out.update(parse_modern_key(KEYS_DIR / f"GATE_{s}_2016_key.pdf", s))
        return out

    key_path = KEYS_DIR / f"{paper_name}_key.pdf"
    if not key_path.exists():
        return {}
    m = re.search(r"CS([123])", paper_name)
    session = f"CS{m.group(1)}" if m else "CS1"
    return parse_modern_key(key_path, session)


def main():
    flagged_all = []
    if not REVIEW_DIR.is_dir():
        print("No review/ folder found. Run extract_questions.py first.")
        return

    for sub in sorted(REVIEW_DIR.iterdir()):
        if not sub.is_dir():
            continue
        csv_path = sub / f"{sub.name}_review.csv"
        if not csv_path.exists():
            continue

        answers = load_answers_for_paper(sub.name)
        if not answers:
            print(f"{sub.name}: no parseable key loaded")
            continue

        with csv_path.open("r", newline="", encoding="utf-8-sig") as f:
            rows = list(csv.DictReader(f))
            fieldnames = list(rows[0].keys()) if rows else []

        filled = 0
        blanked_flagged = 0
        unmatched = 0

        for row in rows:
            sess = row["session"].strip() or "CS1"
            sec = row["section"].strip().upper()
            qnum = int(row["question_number"])
            rec = answers.get((sess, sec, qnum))
            if not rec:
                unmatched += 1
                flagged_all.append([sub.name, sess, sec, qnum, row["page"], "No matching row in answer key"])
                continue

            qtype, marks, ans, nmin, nmax, flag = rec
            row["question_type"] = qtype
            row["marks"] = marks
            row["correct_answer"] = ans
            row["nat_min"] = nmin
            row["nat_max"] = nmax
            row["verified"] = "no"

            if flag:
                blanked_flagged += 1
                flagged_all.append([sub.name, sess, sec, qnum, row["page"], flag])
            else:
                filled += 1

        with csv_path.open("w", newline="", encoding="utf-8-sig") as f:
            writer = csv.DictWriter(f, fieldnames=fieldnames)
            writer.writeheader()
            writer.writerows(rows)

        print(
            f"{sub.name}: total={len(rows)}, key_rows={len(answers)}, "
            f"filled={filled}, flagged_blank={blanked_flagged}, unmatched={unmatched}"
        )

    flagged_path = REVIEW_DIR / "_items_for_manual_review.csv"
    with flagged_path.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["paper", "session", "section", "question_number", "page", "reason"])
        w.writerows(flagged_all)
    print(f"\nTotal items flagged for manual review: {len(flagged_all)} -> {flagged_path}")


if __name__ == "__main__":
    main()
