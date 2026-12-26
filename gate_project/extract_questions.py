"""Extract GATE CS questions from QP/ PDFs and create one review CSV per paper.

Folder layout (all inside this directory):
    QP/    Question paper PDFs
    ANS/   Official answer key PDFs
    review/<paper_name>/<paper_name>_review.csv
    review/<paper_name>/page_<n>.png
    review/<paper_name>/images/<cropped_question>.png

Usage:
    python extract_questions.py
"""
import csv
import pathlib
import re

import pymupdf

BASE = pathlib.Path(__file__).parent
PAPERS_DIR = BASE / "QP" if (BASE / "QP").is_dir() else BASE / "papers"
KEYS_DIR = BASE / "ANS" if (BASE / "ANS").is_dir() else BASE / "keys"

PAPER_NAME = re.compile(r"(.+?)_papers?\.pdf$|(\d{4}_CS)\.pdf$", re.IGNORECASE)
# "Q.7" starts a question; headings like "Q.1 - Q.5" or "Q. 26 to Q. 55" are skipped.
START = re.compile(r"(?m)^\s*Q\.\s*(\d+)(?!\d|\s*(?:[–-]|to\b))")
SESSION_RE = re.compile(r"\bCS\s*-?\s*([123])\b")
SET_2014_MAP = {
    "7": ("CS1", "GA"),
    "1": ("CS1", "CS"),
    "8": ("CS2", "GA"),
    "2": ("CS2", "CS"),
    "9": ("CS3", "GA"),
    "3": ("CS3", "CS"),
}

# Verified 1-to-1 Microsoft Symbol-font PUA -> Unicode mappings.
SYMBOL_MAP = {
    "\uf022": "∀", "\uf024": "∃", "\uf028": "(", "\uf029": ")",
    "\uf02b": "+", "\uf02d": "−", "\uf03d": "=", "\uf03e": ">",
    "\uf050": "Π", "\uf053": "Σ", "\uf057": "Ω", "\uf065": "ε",
    "\uf066": "∅", "\uf071": "θ", "\uf0a2": "′", "\uf0ae": "→",
    "\uf0b3": "≥", "\uf0b4": "×", "\uf0b7": "•", "\uf0b8": "÷",
    "\uf0b9": "≠", "\uf0c5": "⊕", "\uf0c6": "∅", "\uf0c7": "∩",
    "\uf0cd": "⊆", "\uf0ce": "∈", "\uf0d5": "Π", "\uf0d7": "·",
    "\uf0d9": "∧", "\uf0da": "∨", "\uf0e0": "→",
}

UNMAPPED_RE = re.compile(r"[\ufffd\ue000-\uf8ff\u0600-\u06ff\u0700-\u074f\u0400-\u04ff]")
FIG_CUE_RE = re.compile(
    r"\b(?:figure|fig\.|diagram|circuit|following\s+schema|following\s+table|"
    r"tree\s+shown|table\s+shown)\b",
    re.I,
)

# Recurring GATE header/footer/instruction lines to strip from question text.
NOISE_LINE_PATTERNS = [
    re.compile(r"^\s*GATE\s*20\d{2}\b.*$", re.I),
    re.compile(r"^\s*Organi[sz]ing\s+Institute\s*:.*$", re.I),
    re.compile(r"^\s*Page\s+\d+\s+of\s+\d+\s*$", re.I),
    re.compile(r"^\s*CS\s*[-–]?\s*[A-D1-3]?\s*\d+\s*/\s*\d+\s*$", re.I),
    re.compile(r"^\s*CS\s*[-–]?\s*[A-D]\s*$", re.I),
    re.compile(r"^\s*CS0[123]\s*$", re.I),
    re.compile(r"^\s*\d+\s*/\s*\d+\s*$"),
    re.compile(r"^\s*Computer\s+Science\s*(?:&|and)\s*Information\s+Tech.*$", re.I),
    re.compile(r"^\s*General\s+Aptitude\s*\(GA\)\s*$", re.I),
    re.compile(r"^\s*Q\.?\s*\d+\s*(?:[-–]|to)\s*Q\.?\s*\d+\s+carry\s+.*$", re.I),
    re.compile(r"^\s*SET\s*[-–]?\s*\d+\s*$", re.I),
    re.compile(r"^\s*SESSION\s*[-–]?\s*\d+\s*$", re.I),
    re.compile(r"^\s*END\s+OF\s+THE\s+QUESTION\s+PAPER.*$", re.I),
    re.compile(r"^\s*20\d{2}\s+COMPUTER\s+SCIENCE.*$", re.I),
    re.compile(r"^\s*(?:CS\d?|GA)\s*$", re.I),
]

CSV_HEADER = [
    "session", "section", "block", "question_number", "page", "raw_text",
    "question_type", "marks", "correct_answer", "nat_min", "nat_max",
    "image_path", "verified", "is_active", "review_note",
]


def find_keys(name):
    """Return list of matching official answer key PDFs in ANS/."""
    found = []
    for suffix in ("_key.pdf", "_keys.pdf"):
        p = KEYS_DIR / f"{name}{suffix}"
        if p.exists():
            found.append(p)
    if found:
        return found

    # Combined multi-session papers whose keys are split per session (e.g. 2014, 2016).
    m = re.match(r"GATE_CS([123,]+)_(\d{4})", name, re.I)
    if m:
        sessions = [s.strip() for s in m.group(1).split(",") if s.strip()]
        year = m.group(2)
        for s in sessions:
            p = KEYS_DIR / f"GATE_CS{s}_{year}_key.pdf"
            if p.exists():
                found.append(p)
    return found


def is_embedded_key_page(text):
    """Detect answer-key summary pages appended inside 2016/2018 QP PDFs."""
    return bool(re.search(r"Q\.\s*No\.?\s+Type\s+Section\s+Key\s+Marks", text, re.I)) or (
        len(re.findall(r"(?m)^\s*\d+\s+(?:MCQ|MSQ|NAT)\s+(?:GA|CS-?[12])\s+", text)) >= 8
    )


def is_instruction_page(text):
    """Detect cover / instruction / rough-work pages."""
    return bool(
        re.search(r"Read the following instructions carefully|Do not open the seal", text, re.I)
        or re.search(r"^\s*Space for rough work\s*$", text, re.I | re.M)
    )


def normalize_symbols(text):
    """Replace verified Symbol-font PUA codepoints with standard Unicode."""
    for old_ch, new_ch in SYMBOL_MAP.items():
        if old_ch in text:
            text = text.replace(old_ch, new_ch)
    return text


def clean_question_text(text):
    """Strip recurring headers, footers, section banners, and trailing key/end markers."""
    for stop in (r"END\s+OF\s+THE\s+QUESTION\s+PAPER", r"\bQ\.?\s*No\.?\s+Type\s+Section"):
        ms = re.search(stop, text, re.I)
        if ms:
            text = text[:ms.start()]

    text = re.sub(r"\(\s*GATE\s*2014\s*\)", "", text, flags=re.I)
    text = re.sub(r"\(\s*GATE\s*$", "", text, flags=re.M)
    text = re.sub(r"^\s*2014\s*\)\s*$", "", text, flags=re.M)

    cleaned = []
    for line in text.splitlines():
        s = re.sub(r"\s*Organi[sz]ing\s+Institute\s*:.*$", "", line, flags=re.I)
        s = re.sub(r"\s*Page\s+\d+\s+of\s+\d+\s*$", "", s, flags=re.I).strip()
        if not s:
            if cleaned and cleaned[-1] != "":
                cleaned.append("")
            continue
        if any(p.match(s) for p in NOISE_LINE_PATTERNS):
            continue
        cleaned.append(s)

    while cleaned and cleaned[0] == "":
        cleaned.pop(0)
    while cleaned and cleaned[-1] == "":
        cleaned.pop()

    return normalize_symbols("\n".join(cleaned))


def detect_default_session(paper_name):
    m = re.search(r"CS([123])(?!,)", paper_name, re.I)
    if m:
        return f"CS{m.group(1)}"
    return "CS1" if re.search(r"GATE_CS_\d{4}", paper_name) else ""


def detect_section(qnum, block, text_before_q, year, set_section=None):
    """Assign GA or CS section accurately using paper year and PDF markers."""
    if year in (2012, 2013):
        return "GA" if qnum >= 56 else "CS"
    if year == 2014 and set_section:
        return set_section
    if year in (2014, 2016, 2018):
        if re.search(r"Q\.\s*1\s*[-–]\s*Q\.\s*5\s+carry|SET-\s*[789]", text_before_q, re.I):
            return "GA"
        return "GA" if (block % 2 == 1) else "CS"
    return "GA" if qnum <= 10 else "CS"


def extract_question_image_regions(page, out_dir, name, session, section, qnum, y0, y1, clean_body):
    """Crop the question's vertical band if it contains images, drawings, cues, or unmapped glyphs."""
    rect = page.rect
    top = max(35.0, y0 - 8.0)
    bot = min(rect.height - 30.0, y1)
    if bot - top < 20.0:
        return ""

    clip = pymupdf.Rect(15.0, top, rect.width - 15.0, bot)

    has_image = any(
        r.intersects(clip) and r.width > 25 and r.height > 20
        for img in page.get_images(full=True)
        for r in page.get_image_rects(img[0])
    )

    drawings_in_clip = 0
    if not has_image:
        for d in page.get_drawings():
            r = d.get("rect")
            if r and r.intersects(clip) and (r.width > 12 or r.height > 12):
                drawings_in_clip += 1
                if drawings_in_clip >= 6:
                    break

    force_crop = (
        bool(UNMAPPED_RE.search(clean_body))
        or bool(FIG_CUE_RE.search(clean_body))
        or len(clean_body.strip()) < 25
    )

    if not has_image and drawings_in_clip < 6 and not force_crop:
        return ""

    img_dir = out_dir / "images"
    img_dir.mkdir(parents=True, exist_ok=True)
    fname = f"q_{session or 'S1'}_{section}_{qnum:02d}_p{page.number + 1}.png"
    page.get_pixmap(dpi=180, clip=clip).save(img_dir / fname)
    return f"review/{name}/images/{fname}"


def extract(paper, name, out, save_pages=True):
    """Return (rows, status_note) where rows match CSV_HEADER."""
    year_m = re.search(r"(20\d{2})", name)
    year = int(year_m.group(1)) if year_m else 0
    # GATE 2023 places Q.N labels after the question body in sort=False order.
    use_sort = year == 2023

    rows = []
    session = detect_default_session(name)
    set_section = None
    block = 0
    previous = 0
    seen_in_doc = False
    ended_section = False
    total_chars = 0
    key_pages_skipped = 0

    with pymupdf.open(paper) as doc:
        for page_number, page in enumerate(doc, start=1):
            raw_page_text = page.get_text(sort=use_sort)
            total_chars += len(raw_page_text.strip())

            if page_number == 5 and total_chars < 150:
                return [], f"SCANNED/IMAGE-ONLY PDF ({len(doc)} pages, minimal text layer)"

            # 2013 bundles Booklet Codes A-D; keep Code A (pages 2-16) matching ORS code A key.
            if year == 2013 and page_number >= 17:
                break

            if is_embedded_key_page(raw_page_text):
                key_pages_skipped += 1
                ended_section = True
                continue

            if is_instruction_page(raw_page_text):
                ended_section = True
                continue

            if save_pages:
                page.get_pixmap(dpi=130).save(out / f"page_{page_number}.png")

            # Detect session (and 2014 section) headers cleanly.
            if year == 2014:
                m_set = re.search(r"SET\s*[-–]?\s*([123789])\b", raw_page_text)
                if m_set:
                    session, set_section = SET_2014_MAP[m_set.group(1)]
            elif year == 2016:
                session = "CS1" if page_number <= 22 else "CS2"
            elif not detect_default_session(name):
                found = set(SESSION_RE.findall(page.get_text(sort=True)))
                if len(found) == 1:
                    session = "CS" + found.pop()

            parts = START.split(raw_page_text)
            if not parts[1:]:
                # Append continuation text only while inside an active question (never after end/cover).
                if rows and not ended_section:
                    cont = clean_question_text(parts[0])
                    if cont:
                        rows[-1][5] += "\n" + cont
                if re.search(r"END\s+OF\s+THE\s+QUESTION\s+PAPER", raw_page_text, re.I):
                    ended_section = True
                continue

            lead = clean_question_text(parts[0])
            if rows and not ended_section and lead and not re.search(r"carry\s+(?:one|two)\s+marks?\s+each", lead, re.I):
                rows[-1][5] += "\n" + lead
            ended_section = False

            # Locate y-positions of each question marker for accurate image cropping.
            q_positions = {}
            for blk in page.get_text("blocks"):
                for bm in START.finditer(blk[4]):
                    qn = int(bm.group(1))
                    if qn not in q_positions:
                        q_positions[qn] = blk[1]

            q_nums_on_page = [int(n) for n in parts[1::2]]
            for idx, (num_str, body) in enumerate(zip(parts[1::2], parts[2::2])):
                number = int(num_str)
                clean_body = clean_question_text(body)

                # Skip stray empty trailing heading labels (e.g. 2023 page 1 dangling "Q.1").
                if re.match(r"^\s*(?:to\b|[-–])\s*Q?\.", body, re.I):
                    continue
                if not clean_body and rows and any(
                    r[0] == session and r[3] == number and r[4] == page_number for r in rows
                ):
                    continue

                if not seen_in_doc or number <= previous:
                    # Preserve block number for minor out-of-order reading glitches in 2014 (e.g. Q.22 after Q.25).
                    if not (seen_in_doc and year == 2014 and 0 < (previous - number) <= 5 and number > 10):
                        block += 1
                seen_in_doc = True
                previous = number

                section = detect_section(number, block, parts[0], year, set_section)
                y0 = q_positions.get(number, 45.0)
                if idx + 1 < len(q_nums_on_page) and q_nums_on_page[idx + 1] in q_positions:
                    y1 = q_positions[q_nums_on_page[idx + 1]] - 4.0
                else:
                    y1 = page.rect.height - 32.0
                if y1 <= y0:
                    y1 = page.rect.height - 32.0

                img_path = extract_question_image_regions(
                    page, out, name, session, section, number, y0, y1, clean_body
                ) if save_pages else ""

                rows.append([
                    session, section, block, number, page_number, clean_body,
                    "", "", "", "", "", img_path, "no", "", "",
                ])

            if re.search(r"END\s+OF\s+THE\s+QUESTION\s+PAPER", raw_page_text, re.I):
                ended_section = True

    if year in (2014, 2016):
        sec_order = {"GA": 0, "CS": 1}
        sess_order = {"CS1": 1, "CS2": 2, "CS3": 3}
        rows.sort(key=lambda r: (sess_order.get(r[0], 9), sec_order.get(r[1], 9), r[3]))

    if not rows:
        return [], f"NO TEXT QUESTIONS FOUND (total_chars={total_chars}; likely image-based/scanned)"

    note = f"{len(rows)} questions extracted"
    if year == 2013:
        note += " (Booklet Code A; B/C/D are shuffled copies)"
    if key_pages_skipped:
        note += f", skipped {key_pages_skipped} embedded key pages"
    return rows, note


def main():
    papers = (
        [p for p in sorted(PAPERS_DIR.iterdir()) if p.is_file() and PAPER_NAME.fullmatch(p.name)]
        if PAPERS_DIR.is_dir() else []
    )
    if not papers:
        print(f"No papers found in '{PAPERS_DIR}'.")
        return

    for paper in papers:
        m = PAPER_NAME.fullmatch(paper.name)
        name = m.group(1) or m.group(2)
        keys = find_keys(name)
        key_note = f"keys={len(keys)}" if keys else "KEY MISSING"

        out = BASE / "review" / name
        target = out / f"{name}_review.csv"
        if target.exists():
            print(f"{name}: review file already exists, NOT overwritten ({key_note})")
            continue

        # Single open to detect scanned/image-only or image-body papers.
        with pymupdf.open(paper) as doc:
            pages = len(doc)
            sample_chars = sum(len(doc[i].get_text()) for i in range(min(6, pages)))
            qdot_total = 0 if sample_chars < 200 else sum(len(START.findall(pg.get_text(sort=False))) for pg in doc)

        if sample_chars < 200:
            print(f"{name}: SKIPPED (scanned/image-only, {pages} pages, chars_first6={sample_chars}, {key_note})")
            continue
        if qdot_total < 10:
            print(f"{name}: SKIPPED (image-body layout, {pages} pages, Qdot={qdot_total}, {key_note})")
            continue

        out.mkdir(parents=True, exist_ok=True)
        rows, extract_note = extract(paper, name, out)
        if not rows:
            print(f"{name}: {extract_note} ({key_note})")
            continue

        with target.open("w", newline="", encoding="utf-8-sig") as f:
            writer = csv.writer(f)
            writer.writerow(CSV_HEADER)
            writer.writerows(rows)

        print(f"{name}: {extract_note}, {key_note}")


if __name__ == "__main__":
    main()
