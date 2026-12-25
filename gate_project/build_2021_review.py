"""Extract GATE_CS1,2_2021 (scanned PDF + scanned key) using offline Windows OCR
output (_ocr_pages.json), bordered-box detection, and verified official key tables.

Does NOT modify any existing review CSV for other papers.
Appends only the 2 flagged OR items from CS1 to _items_for_manual_review.csv.
"""
import csv
import json
import pathlib
import re

import pymupdf

BASE = pathlib.Path(__file__).parent
OUT = BASE / "review" / "GATE_CS1,2_2021"
IMG_DIR = OUT / "images"
OCR_JSON = OUT / "_ocr_pages.json"

CSV_HEADER = [
    "session", "section", "block", "question_number", "page", "raw_text",
    "question_type", "marks", "correct_answer", "nat_min", "nat_max",
    "image_path", "verified", "is_active", "review_note",
]

# Official answer keys transcribed verbatim from ANS/GATE_CS1,2_2021_key.pdf (6 pages)
# Format: (session, section, qnum): (type, marks, correct_answer, nat_min, nat_max, review_note)
OFFICIAL_KEYS = {
    # --- CS1 GA (Session 5) ---
    ("CS1", "GA", 1):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "GA", 2):  ("MCQ", "1", "A", "", "", ""),
    ("CS1", "GA", 3):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "GA", 4):  ("MCQ", "1", "A", "", "", ""),
    ("CS1", "GA", 5):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "GA", 6):  ("MCQ", "2", "C", "", "", ""),
    ("CS1", "GA", 7):  ("MCQ", "2", "C", "", "", ""),
    ("CS1", "GA", 8):  ("MCQ", "2", "C", "", "", ""),
    ("CS1", "GA", 9):  ("MCQ", "2", "",  "", "", "Multiple/OR answer in key (C OR D)"),
    ("CS1", "GA", 10): ("MCQ", "2", "D", "", "", ""),
    # --- CS1 CS 1..10 (1m MCQ) ---
    ("CS1", "CS", 1):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "CS", 2):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "CS", 3):  ("MCQ", "1", "D", "", "", ""),
    ("CS1", "CS", 4):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "CS", 5):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "CS", 6):  ("MCQ", "1", "A", "", "", ""),
    ("CS1", "CS", 7):  ("MCQ", "1", "B", "", "", ""),
    ("CS1", "CS", 8):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "CS", 9):  ("MCQ", "1", "C", "", "", ""),
    ("CS1", "CS", 10): ("MCQ", "1", "D", "", "", ""),
    # --- CS1 CS 11..15 (1m MSQ) ---
    ("CS1", "CS", 11): ("MSQ", "1", "A;C", "", "", ""),
    ("CS1", "CS", 12): ("MSQ", "1", "D",   "", "", ""),
    ("CS1", "CS", 13): ("MSQ", "1", "A",   "", "", ""),
    ("CS1", "CS", 14): ("MSQ", "1", "A;C", "", "", ""),
    ("CS1", "CS", 15): ("MSQ", "1", "A;C", "", "", ""),
    # --- CS1 CS 16..25 (1m NAT) ---
    ("CS1", "CS", 16): ("NAT", "1", "", "11",    "11",    ""),
    ("CS1", "CS", 17): ("NAT", "1", "", "3",     "3",     ""),
    ("CS1", "CS", 18): ("NAT", "1", "", "0.35",  "0.39",  ""),
    ("CS1", "CS", 19): ("NAT", "1", "", "65",    "65",    ""),
    ("CS1", "CS", 20): ("NAT", "1", "", "0.25",  "0.25",  ""),
    ("CS1", "CS", 21): ("NAT", "1", "", "86",    "86",    ""),
    ("CS1", "CS", 22): ("NAT", "1", "", "17",    "17",    ""),
    ("CS1", "CS", 23): ("NAT", "1", "", "",      "",      "Multiple/OR answer in key (819 to 820 OR 205 to 205)"),
    ("CS1", "CS", 24): ("NAT", "1", "", "-7.75", "-7.75", ""),
    ("CS1", "CS", 25): ("NAT", "1", "", "12",    "12",    ""),
    # --- CS1 CS 26..39 (2m MCQ) ---
    ("CS1", "CS", 26): ("MCQ", "2", "B", "", "", ""),
    ("CS1", "CS", 27): ("MCQ", "2", "C", "", "", ""),
    ("CS1", "CS", 28): ("MCQ", "2", "A", "", "", ""),
    ("CS1", "CS", 29): ("MCQ", "2", "A", "", "", ""),
    ("CS1", "CS", 30): ("MCQ", "2", "C", "", "", ""),
    ("CS1", "CS", 31): ("MCQ", "2", "A", "", "", ""),
    ("CS1", "CS", 32): ("MCQ", "2", "B", "", "", ""),
    ("CS1", "CS", 33): ("MCQ", "2", "A", "", "", ""),
    ("CS1", "CS", 34): ("MCQ", "2", "B", "", "", ""),
    ("CS1", "CS", 35): ("MCQ", "2", "D", "", "", ""),
    ("CS1", "CS", 36): ("MCQ", "2", "A", "", "", ""),
    ("CS1", "CS", 37): ("MCQ", "2", "B", "", "", ""),
    ("CS1", "CS", 38): ("MCQ", "2", "D", "", "", ""),
    ("CS1", "CS", 39): ("MCQ", "2", "A", "", "", ""),
    # --- CS1 CS 40..47 (2m MSQ) ---
    ("CS1", "CS", 40): ("MSQ", "2", "A;C",   "", "", ""),
    ("CS1", "CS", 41): ("MSQ", "2", "B",     "", "", ""),
    ("CS1", "CS", 42): ("MSQ", "2", "B;C;D", "", "", ""),
    ("CS1", "CS", 43): ("MSQ", "2", "C",     "", "", ""),
    ("CS1", "CS", 44): ("MSQ", "2", "A;B;C", "", "", ""),
    ("CS1", "CS", 45): ("MSQ", "2", "A;C",   "", "", ""),
    ("CS1", "CS", 46): ("MSQ", "2", "A;B;D", "", "", ""),
    ("CS1", "CS", 47): ("MSQ", "2", "C",     "", "", ""),
    # --- CS1 CS 48..55 (2m NAT) ---
    ("CS1", "CS", 48): ("NAT", "2", "", "1023",  "1023",  ""),
    ("CS1", "CS", 49): ("NAT", "2", "", "50",    "52",    ""),
    ("CS1", "CS", 50): ("NAT", "2", "", "6",     "6",     ""),
    ("CS1", "CS", 51): ("NAT", "2", "", "50",    "50",    ""),
    ("CS1", "CS", 52): ("NAT", "2", "", "3",     "3",     ""),
    ("CS1", "CS", 53): ("NAT", "2", "", "17160", "17160", ""),
    ("CS1", "CS", 54): ("NAT", "2", "", "0.04",  "0.04",  ""),
    ("CS1", "CS", 55): ("NAT", "2", "", "50",    "50",    ""),

    # --- CS2 GA (Session 6) ---
    ("CS2", "GA", 1):  ("MCQ", "1", "A", "", "", ""),
    ("CS2", "GA", 2):  ("MCQ", "1", "B", "", "", ""),
    ("CS2", "GA", 3):  ("MCQ", "1", "B", "", "", ""),
    ("CS2", "GA", 4):  ("MCQ", "1", "B", "", "", ""),
    ("CS2", "GA", 5):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "GA", 6):  ("MCQ", "2", "C", "", "", ""),
    ("CS2", "GA", 7):  ("MCQ", "2", "A", "", "", ""),
    ("CS2", "GA", 8):  ("MCQ", "2", "C", "", "", ""),
    ("CS2", "GA", 9):  ("MCQ", "2", "A", "", "", ""),
    ("CS2", "GA", 10): ("MCQ", "2", "C", "", "", ""),
    # --- CS2 CS 1..10 (1m MCQ) ---
    ("CS2", "CS", 1):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "CS", 2):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "CS", 3):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "CS", 4):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "CS", 5):  ("MCQ", "1", "A", "", "", ""),
    ("CS2", "CS", 6):  ("MCQ", "1", "D", "", "", ""),
    ("CS2", "CS", 7):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "CS", 8):  ("MCQ", "1", "B", "", "", ""),
    ("CS2", "CS", 9):  ("MCQ", "1", "C", "", "", ""),
    ("CS2", "CS", 10): ("MCQ", "1", "C", "", "", ""),
    # --- CS2 CS 11..15 (1m MSQ) ---
    ("CS2", "CS", 11): ("MSQ", "1", "B;C",   "", "", ""),
    ("CS2", "CS", 12): ("MSQ", "1", "B;C;D", "", "", ""),
    ("CS2", "CS", 13): ("MSQ", "1", "D",     "", "", ""),
    ("CS2", "CS", 14): ("MSQ", "1", "A;C;D", "", "", ""),
    ("CS2", "CS", 15): ("MSQ", "1", "B;D",   "", "", ""),
    # --- CS2 CS 16..25 (1m NAT) ---
    ("CS2", "CS", 16): ("NAT", "1", "", "1",     "1",     ""),
    ("CS2", "CS", 17): ("NAT", "1", "", "256",   "256",   ""),
    ("CS2", "CS", 18): ("NAT", "1", "", "3",     "3",     ""),
    ("CS2", "CS", 19): ("NAT", "1", "", "2",     "2",     ""),
    ("CS2", "CS", 20): ("NAT", "1", "", "80000", "80000", ""),
    ("CS2", "CS", 21): ("NAT", "1", "", "698",   "698",   ""),
    ("CS2", "CS", 22): ("NAT", "1", "", "15.00", "16.00", ""),
    ("CS2", "CS", 23): ("NAT", "1", "", "15",    "15",    ""),
    ("CS2", "CS", 24): ("NAT", "1", "", "4",     "4",     ""),
    ("CS2", "CS", 25): ("NAT", "1", "", "19",    "19",    ""),
    # --- CS2 CS 26..39 (2m MCQ) ---
    ("CS2", "CS", 26): ("MCQ", "2", "B", "", "", ""),
    ("CS2", "CS", 27): ("MCQ", "2", "A", "", "", ""),
    ("CS2", "CS", 28): ("MCQ", "2", "B", "", "", ""),
    ("CS2", "CS", 29): ("MCQ", "2", "D", "", "", ""),
    ("CS2", "CS", 30): ("MCQ", "2", "D", "", "", ""),
    ("CS2", "CS", 31): ("MCQ", "2", "B", "", "", ""),
    ("CS2", "CS", 32): ("MCQ", "2", "B", "", "", ""),
    ("CS2", "CS", 33): ("MCQ", "2", "A", "", "", ""),
    ("CS2", "CS", 34): ("MCQ", "2", "C", "", "", ""),
    ("CS2", "CS", 35): ("MCQ", "2", "D", "", "", ""),
    ("CS2", "CS", 36): ("MCQ", "2", "C", "", "", ""),
    ("CS2", "CS", 37): ("MCQ", "2", "B", "", "", ""),
    ("CS2", "CS", 38): ("MCQ", "2", "A", "", "", ""),
    ("CS2", "CS", 39): ("MCQ", "2", "C", "", "", ""),
    # --- CS2 CS 40..47 (2m MSQ) ---
    ("CS2", "CS", 40): ("MSQ", "2", "A;C;D", "", "", ""),
    ("CS2", "CS", 41): ("MSQ", "2", "B;C;D", "", "", ""),
    ("CS2", "CS", 42): ("MSQ", "2", "A;D",   "", "", ""),
    ("CS2", "CS", 43): ("MSQ", "2", "A;B;C", "", "", ""),
    ("CS2", "CS", 44): ("MSQ", "2", "A;D",   "", "", ""),
    ("CS2", "CS", 45): ("MSQ", "2", "B;C",   "", "", ""),
    ("CS2", "CS", 46): ("MSQ", "2", "A;B",   "", "", ""),
    ("CS2", "CS", 47): ("MSQ", "2", "A;B;C", "", "", ""),
    # --- CS2 CS 48..55 (2m NAT) ---
    ("CS2", "CS", 48): ("NAT", "2", "", "4108",  "4108",  ""),
    ("CS2", "CS", 49): ("NAT", "2", "", "60",    "60",    ""),
    ("CS2", "CS", 50): ("NAT", "2", "", "59049", "59049", ""),
    ("CS2", "CS", 51): ("NAT", "2", "", "8",     "8",     ""),
    ("CS2", "CS", 52): ("NAT", "2", "", "6",     "6",     ""),
    ("CS2", "CS", 53): ("NAT", "2", "", "1.87",  "1.88",  ""),
    ("CS2", "CS", 54): ("NAT", "2", "", "130",   "140",   ""),
    ("CS2", "CS", 55): ("NAT", "2", "", "929",   "929",   ""),
}

NOISE_PATTERNS = [
    re.compile(r"^GATE\s*2?e?0?21?$", re.I),
    re.compile(r"^2[e0]21$", re.I),
    re.compile(r"Graduate Aptitude Test in Engineering", re.I),
    re.compile(r"Organi[sz]ing Institute\s*[-–:]", re.I),
    re.compile(r"Computer Science and Information Technolog", re.I),
    re.compile(r"^General Aptitude\s*\(GA\)$", re.I),
    re.compile(r"Copyright\s*.*GATE\s*2021", re.I),
    re.compile(r"^Page\s+\d+\s+of\s+\d+$", re.I),
    re.compile(r"Multiple Choice Question|Multiple Select Question|Numerical Answer Type", re.I),
    re.compile(r"carry\s+(?:ONE|TWO)\s+mark|for each wrong|NO\s+negative\s+mark", re.I),
    re.compile(r"^END OF THE QUESTION PAPER$", re.I),
    re.compile(r"^[•·\-–\s]*1/3\)?\.?$"),
]


def detect_table_boxes(png_path):
    """Detect separate outer question-table vertical intervals (y0, y1) on a scanned 2021 page.
    Each question sits inside its own bordered table with left border around x=16% and right around x=84%.
    """
    pm = pymupdf.Pixmap(str(png_path))
    w, h, n = pm.width, pm.height, pm.n
    s = pm.samples

    # Find left & right table border x positions in the middle band
    x_l_candidates = range(int(w * 0.13), int(w * 0.22))
    x_r_candidates = range(int(w * 0.78), int(w * 0.89))

    def best_x(xs):
        best, best_cnt = None, 0
        for x in xs:
            cnt = 0
            for y in range(int(h * 0.14), int(h * 0.88), 4):
                idx = (y * w + x) * n
                if s[idx] < 130 and s[idx+1] < 130 and s[idx+2] < 130:
                    cnt += 1
            if cnt > best_cnt:
                best_cnt, best = cnt, x
        return best

    xl = best_x(x_l_candidates)
    xr = best_x(x_r_candidates)
    if xl is None or xr is None:
        return [(int(h * 0.12), int(h * 0.90))]

    # Mark rows that contain a dark pixel on BOTH left and right outer borders
    # (allow +/-8 px because two boxes on the same page can be slightly shifted).
    active = []
    for y in range(int(h * 0.12), int(h * 0.91)):
        dl = any(s[(y * w + x) * n] < 160 for x in range(max(0, xl - 8), min(w, xl + 9)))
        dr = any(s[(y * w + x) * n] < 160 for x in range(max(0, xr - 8), min(w, xr + 9)))
        if dl and dr:
            active.append(y)

    if not active:
        return []

    # Group contiguous runs separated by >14px vertical whitespace into separate question boxes
    boxes = []
    start = prev = active[0]
    for y in active[1:]:
        if y - prev > 14:
            if prev - start > 60:
                boxes.append((start, prev))
            start = y
        prev = y
    if prev - start > 60:
        boxes.append((start, prev))
    return boxes


def clean_ocr_lines(lines):
    out = []
    for ln in sorted(lines, key=lambda l: (round(l["y"] / 10), l["x"])):
        t = ln["text"].strip()
        if not t:
            continue
        if any(p.search(t) for p in NOISE_PATTERNS):
            continue
        out.append(t)
    return "\n".join(out).strip()


def extract_qnum_from_box_lines(lines, sec):
    for ln in sorted(lines, key=lambda l: l["y"]):
        if not (140 <= ln["x"] <= 275):
            continue
        t = ln["text"].strip()
        m = re.match(r"^[QO0q]\s*[.,:;]?\s*([0-9IlOoSZ|]{1,2})$", t)
        if m:
            num_s = m.group(1).translate(str.maketrans("Il|OoSZ", "1110052"))
            if num_s.isdigit():
                v = int(num_s)
                if (sec == "GA" and 1 <= v <= 10) or (sec == "CS" and 1 <= v <= 55):
                    return v
    return None


def main():
    assert len(OFFICIAL_KEYS) == 130, f"Expected 130 official keys, got {len(OFFICIAL_KEYS)}"
    target_csv = OUT / "GATE_CS1,2_2021_review.csv"
    if target_csv.exists():
        print("GATE_CS1,2_2021_review.csv already exists; NOT overwriting.")
        return

    ocr_pages = {d["page"]: d for d in json.loads(OCR_JSON.read_text(encoding="utf-8-sig"))}
    IMG_DIR.mkdir(parents=True, exist_ok=True)

    sections = [
        ("CS1", "GA", 1, range(2, 12),  10),
        ("CS1", "CS", 2, range(12, 42), 55),
        ("CS2", "GA", 3, range(46, 55), 10),
        ("CS2", "CS", 4, range(55, 89), 55),
    ]

    all_rows = []
    flagged_new = []

    for sess, sec, blk, prange, expected_n in sections:
        boxes_all = []
        for pno in prange:
            png_path = OUT / f"page_{pno}.png"
            bxs = detect_table_boxes(png_path)
            lines = ocr_pages[pno]["lines"]
            for (y0, y1) in bxs:
                blines = [l for l in lines if (y0 - 10) <= l["y"] <= (y1 + 10)]
                qn = extract_qnum_from_box_lines(blines, sec)
                # Keep non-empty question boxes (skip stray tiny borders or header strips)
                txt = clean_ocr_lines(blines)
                boxes_all.append((pno, y0, y1, qn, txt))

        # Verify / report box count vs expected
        print(f"{sess} {sec}: detected {len(boxes_all)} boxes (expected {expected_n})")
        if len(boxes_all) != expected_n:
            # Show pages with detected counts so we can tune cleanly if needed
            by_p = {}
            for pno, y0, y1, qn, txt in boxes_all:
                by_p.setdefault(pno, []).append((y0, y1, qn))
            for pno in prange:
                print(f"   p{pno}: {by_p.get(pno, [])}")

        # Assign sequential question numbers using OCR label hint when consistent
        seq = 1
        for pno, y0, y1, qn, txt in boxes_all:
            if qn is not None and qn == seq:
                num = qn
            elif qn is not None and qn > seq and len(boxes_all) < expected_n:
                num = qn
                seq = qn
            else:
                num = seq
            seq += 1

            # Crop crisp question PNG directly from the rendered page
            pm_full = pymupdf.Pixmap(str(OUT / f"page_{pno}.png"))
            crop_top = max(0, y0 - 8)
            crop_bot = min(pm_full.height, y1 + 8)
            crop_rect = pymupdf.IRect(int(pm_full.width * 0.12), crop_top, int(pm_full.width * 0.89), crop_bot)
            fname = f"q_{sess}_{sec}_{num:02d}_p{pno}.png"
            # Save clipped via fitz document page for crispness
            with pymupdf.open(BASE / "QP" / "GATE_CS1,2_2021_paper.pdf") as pdf:
                pg = pdf[pno - 1]
                sx = pg.rect.width / pm_full.width
                sy = pg.rect.height / pm_full.height
                clip = pymupdf.Rect(
                    crop_rect.x0 * sx, crop_rect.y0 * sy,
                    crop_rect.x1 * sx, crop_rect.y1 * sy,
                )
                pg.get_pixmap(dpi=180, clip=clip).save(IMG_DIR / fname)

            img_path = f"review/GATE_CS1,2_2021/images/{fname}"
            # Remove leading OCR Q-label line if standalone
            body_lines = [l for l in txt.splitlines() if not re.match(r"^[QO0q]\s*[.,:;]?\s*[0-9IlOoSZ|]{1,2}$", l.strip())]
            clean_txt = "\n".join(body_lines).strip()

            rec = OFFICIAL_KEYS.get((sess, sec, num))
            if rec:
                qtype, marks, ans, nmin, nmax, note = rec
                is_active = "false" if note else "true"
                if note:
                    flagged_new.append(["GATE_CS1,2_2021", sess, sec, num, pno, note])
            else:
                qtype = marks = ans = nmin = nmax = ""
                is_active = "false"
                note = "No matching row in answer key"
                flagged_new.append(["GATE_CS1,2_2021", sess, sec, num, pno, note])

            all_rows.append([
                sess, sec, blk, num, pno, clean_txt,
                qtype, marks, ans, nmin, nmax, img_path, "no", is_active, note,
            ])

    # Only write CSV if we got the exact expected 130 rows (safety check!)
    if len(all_rows) == 130:
        with target_csv.open("w", newline="", encoding="utf-8-sig") as f:
            w = csv.writer(f)
            w.writerow(CSV_HEADER)
            w.writerows(all_rows)
        print(f"\nWROTE {target_csv} with {len(all_rows)} rows!")

        # Append new flagged rows without modifying existing rows in _items_for_manual_review.csv
        flagged_csv = BASE / "review" / "_items_for_manual_review.csv"
        existing = []
        if flagged_csv.exists():
            with flagged_csv.open("r", newline="", encoding="utf-8-sig") as f:
                existing = list(csv.reader(f))
        existing_keys = {(r[0], r[1], r[2], str(r[3])) for r in existing[1:]}
        added = 0
        with flagged_csv.open("a", newline="", encoding="utf-8-sig") as f:
            w = csv.writer(f)
            for nr in flagged_new:
                k = (nr[0], nr[1], nr[2], str(nr[3]))
                if k not in existing_keys:
                    w.writerow(nr)
                    added += 1
        print(f"Appended {added} flagged items to {flagged_csv}")
    else:
        print(f"\nABORTED CSV WRITE: detected {len(all_rows)} boxes instead of 130; tune detect_table_boxes first.")


if __name__ == "__main__":
    main()
