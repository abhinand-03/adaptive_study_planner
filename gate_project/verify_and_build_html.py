"""Read-only verification of all review CSVs + independent answer-key re-check
+ standalone review.html generator.

Does NOT modify any existing review CSV or image file.
Outputs:
    verification_report.csv
    review.html
"""
import csv
import html
import json
import pathlib
import re

import pymupdf

BASE = pathlib.Path(__file__).parent
ANS_DIR = BASE / "ANS"
REVIEW_DIR = BASE / "review"

# -----------------------------------------------------------------------------
# Independent answer-key parser (written from scratch; does not import fill_answers.py)
# -----------------------------------------------------------------------------
def _norm_dashes(s):
    return re.sub(r"[\u2010\u2011\u2012\u2013\u2014\u2212]", "-", s)


def indep_parse_key_pdf(paper_name):
    """Independently re-read official key PDF(s) using PyMuPDF words/lines.
    Returns (dict[(session, section, qnum) -> (qtype, marks, ans, nmin, nmax, is_special)], status_note).
    """
    out = {}

    if paper_name == "GATE_CS1,2_2021":
        # Scanned key PDF (0 selectable text chars) — cannot be re-parsed as PDF text.
        return None, "SCANNED KEY PDF (verified visually from key_pages/key_p1..key_p6.png)"

    if paper_name in ("GATE_CS_2012", "GATE_CS_2013"):
        p = ANS_DIR / f"{paper_name}_key.pdf"
        with pymupdf.open(p) as doc:
            for pg in doc:
                # Re-extract by grouping words on the same y-baseline (independent of sort=True text)
                rows_y = {}
                for x0, y0, x1, y1, w, *_ in pg.get_text("words"):
                    yk = round(y0 / 4) * 4
                    rows_y.setdefault(yk, []).append((x0, w))
                for yk in sorted(rows_y):
                    toks = [w for _, w in sorted(rows_y[yk])]
                    if len(toks) >= 3 and toks[0].upper() == "CS" and toks[1].isdigit():
                        qn = int(toks[1])
                        rest = " ".join(toks[2:])
                        # Code A token is first field (either single letter A-D or "Marks to All")
                        sec = "GA" if qn >= 56 else "CS"
                        marks = "1" if ((1 <= qn <= 25) or (56 <= qn <= 60)) else "2"
                        if rest.lower().startswith("marks to all") or rest.lower().startswith("mta"):
                            out[("CS1", sec, qn)] = ("MCQ", marks, "", "", "", True)
                        elif re.match(r"^[A-D]\b", toks[2].upper()):
                            out[("CS1", sec, qn)] = ("MCQ", marks, toks[2].upper(), "", "", False)
        return out, "OK (word-level Code A re-parse)"

    if paper_name == "GATE_CS1,2,3_2014":
        for sess in ("CS1", "CS2", "CS3"):
            p = ANS_DIR / f"GATE_{sess}_2014_key.pdf"
            with pymupdf.open(p) as doc:
                for pg in doc:
                    txt = _norm_dashes(pg.get_text("text"))
                    # Split into left and right columns by word x0
                    mid = pg.rect.width / 2.0
                    for side in (0, 1):
                        rows_y = {}
                        for x0, y0, x1, y1, w, *_ in pg.get_text("words"):
                            if (side == 0 and x0 < mid) or (side == 1 and x0 >= mid):
                                yk = round(y0 / 4) * 4
                                rows_y.setdefault(yk, []).append((x0, _norm_dashes(w)))
                        for yk in sorted(rows_y):
                            toks = [w for _, w in sorted(rows_y[yk])]
                            if len(toks) >= 4 and toks[0].upper() in ("GA", "CS") and toks[1].isdigit():
                                sec = toks[0].upper()
                                qn = int(toks[1])
                                marks = toks[-1]
                                if marks not in ("1", "2"):
                                    continue
                                key_tok = " ".join(toks[2:-1]).strip()
                                if "to" in key_tok.lower():
                                    m = re.fullmatch(r"(-?\d+(?:\.\d+)?)\s+to\s+(-?\d+(?:\.\d+)?)", key_tok, re.I)
                                    if m:
                                        out[(sess, sec, qn)] = ("NAT", marks, "", m.group(1), m.group(2), False)
                                    else:
                                        out[(sess, sec, qn)] = ("NAT", marks, "", "", "", True)
                                elif key_tok.upper() in ("A", "B", "C", "D"):
                                    out[(sess, sec, qn)] = ("MCQ", marks, key_tok.upper(), "", "", False)
                                else:
                                    out[(sess, sec, qn)] = ("MCQ", marks, "", "", "", True)
        return out, "OK (x-split 2-column word-level re-parse)"

    # Single or split modern keys (2016, 2018, 2022, 2023, 2024, 2025, 2026)
    if paper_name == "GATE_CS1,2_2016":
        pairs = [("CS1", ANS_DIR / "GATE_CS1_2016_key.pdf"), ("CS2", ANS_DIR / "GATE_CS2_2016_key.pdf")]
    else:
        m = re.search(r"CS([123])", paper_name)
        sess = f"CS{m.group(1)}" if m else "CS1"
        pairs = [(sess, ANS_DIR / f"{paper_name}_key.pdf")]

    for sess, kp in pairs:
        if not kp.exists():
            continue
        with pymupdf.open(kp) as doc:
            for pg in doc:
                rows_y = {}
                for x0, y0, x1, y1, w, *_ in pg.get_text("words"):
                    yk = round(y0 / 4) * 4
                    rows_y.setdefault(yk, []).append((x0, _norm_dashes(w)))
                for yk in sorted(rows_y):
                    toks = [w for _, w in sorted(rows_y[yk])]
                    if len(toks) < 5 or not toks[0].isdigit():
                        continue
                    # Locate question type token (index 1 or 2 depending on Session column)
                    qt_idx = None
                    for i in (1, 2):
                        if i < len(toks) and toks[i].upper() in ("MCQ", "MSQ", "NAT"):
                            qt_idx = i
                            break
                    if qt_idx is None or qt_idx + 2 >= len(toks):
                        continue
                    qn = int(toks[0])
                    qtype = toks[qt_idx].upper()
                    sec_tok = toks[qt_idx + 1].upper()
                    if sec_tok not in ("GA", "CS", "CS-1", "CS-2", "CS-3"):
                        continue
                    sec = "GA" if sec_tok == "GA" else "CS"
                    marks = toks[-1]
                    if marks not in ("1", "2"):
                        continue
                    key_raw = " ".join(toks[qt_idx + 2:-1]).strip()
                    kl = key_raw.lower()
                    if "mta" in kl or "marks to all" in kl or "dropped" in kl or re.search(r"\bor\b", kl):
                        out[(sess, sec, qn)] = (qtype, marks, "", "", "", True)
                    elif qtype == "MCQ":
                        out[(sess, sec, qn)] = ("MCQ", marks, key_raw.upper(), "", "", False)
                    elif qtype == "MSQ":
                        lets = ";".join(sorted(set(re.findall(r"[A-D]", key_raw.upper()))))
                        out[(sess, sec, qn)] = ("MSQ", marks, lets, "", "", False)
                    elif qtype == "NAT":
                        m_r = re.fullmatch(r"(-?\d+(?:\.\d+)?)\s*(?:to|:)\s*(-?\d+(?:\.\d+)?)", key_raw, re.I)
                        if m_r:
                            out[(sess, sec, qn)] = ("NAT", marks, "", m_r.group(1), m_r.group(2), False)
                        else:
                            out[(sess, sec, qn)] = ("NAT", marks, "", "", "", True)
    return out, "OK (word-level re-parse)"


# -----------------------------------------------------------------------------
# Checks
# -----------------------------------------------------------------------------
HEADER_NOISE_RE = re.compile(
    r"Organi[sz]ing\s+Institute|Page\s+\d+\s+of\s+\d+|END\s+OF\s+THE\s+QUESTION\s+PAPER|"
    r"GATE\s*20\d{2}\s+(?:SET|Examination|Computer)|CS\s*[-–]?\s*[A-D]\s+\d+\s*/\s*\d+|"
    r"Copyright\s*.*GATE\s*20\d{2}|^\s*SET\s*[-–]?\s*\d+\s*$",
    re.I | re.M,
)

# Likely broken/unmapped font symbols (PUA, replacement char, mojibake, Arabic/Cyrillic OCR leaks in 2014 equations)
BROKEN_SYM_RE = re.compile(r"[\ufffd\ue000-\uf8ff\u0600-\u06ff\u0700-\u074f\u0400-\u04ff]")

# Mentions of figure / table / diagram / circuit / automaton shown
FIG_TABLE_RE = re.compile(
    r"\b(?:figure|fig\.|diagram|circuit\s+(?:shown|below|given)|"
    r"(?:following|below|given)\s+(?:table|figure|graph|diagram|tree|automaton|circuit|flowchart|schedule|schema))\b|"
    r"\b(?:table|graph|automaton|tree)\s+(?:shown|given|below)\b",
    re.I,
)


def has_options_a_to_d(text):
    """Return True if text appears to contain options A, B, C, and D."""
    found = set()
    for ch in ("A", "B", "C", "D"):
        if re.search(rf"(?:^\s*\({ch}\)|\({ch}\)|\b{ch}\s*[\).])", text, re.M):
            found.add(ch)
    return found == {"A", "B", "C", "D"}, sorted({"A", "B", "C", "D"} - found)


def expected_sections_for(paper_name):
    if paper_name == "GATE_CS1,2,3_2014":
        return [("CS1", "GA", 1, 10), ("CS1", "CS", 1, 55),
                ("CS2", "GA", 1, 10), ("CS2", "CS", 1, 55),
                ("CS3", "GA", 1, 10), ("CS3", "CS", 1, 55)]
    if paper_name in ("GATE_CS1,2_2016", "GATE_CS1,2_2021"):
        return [("CS1", "GA", 1, 10), ("CS1", "CS", 1, 55),
                ("CS2", "GA", 1, 10), ("CS2", "CS", 1, 55)]
    if paper_name == "GATE_CS_2018":
        return [("CS1", "GA", 1, 10), ("CS1", "CS", 1, 55)]
    if paper_name in ("GATE_CS_2012", "GATE_CS_2013"):
        return [("CS1", "CS", 1, 55), ("CS1", "GA", 56, 65)]
    m = re.search(r"CS([123])", paper_name)
    sess = f"CS{m.group(1)}" if m else "CS1"
    return [(sess, "GA", 1, 10), (sess, "CS", 11, 65)]


def num_eq(a, b):
    if not a and not b:
        return True
    try:
        return float(a) == float(b)
    except ValueError:
        return a.strip() == b.strip()


def main():
    report_rows = []
    html_items = []
    key_summary = []

    def add_issue(paper, sess, sec, qnum, page, severity, category, detail):
        report_rows.append([paper, sess, sec, qnum, page, severity, category, detail])

    for sub in sorted(REVIEW_DIR.iterdir()):
        if not sub.is_dir():
            continue
        cp = sub / f"{sub.name}_review.csv"
        if not cp.exists():
            continue

        paper = sub.name
        with cp.open("r", newline="", encoding="utf-8-sig") as f:
            rows = list(csv.DictReader(f))

        # Independent key re-read
        indep_keys, kstatus = indep_parse_key_pdf(paper)
        key_mismatches = 0
        if indep_keys is None:
            key_summary.append((paper, "SCANNED", 0, kstatus))
        else:
            key_summary.append((paper, len(indep_keys), 0, kstatus))

        # 1. Missing or duplicate question numbers
        counts = {}
        for r in rows:
            k = (r["session"].strip(), r["section"].strip().upper(), int(r["question_number"]))
            counts[k] = counts.get(k, 0) + 1
        for k, cnt in counts.items():
            if cnt > 1:
                add_issue(paper, k[0], k[1], k[2], "", "HIGH", "duplicate_question",
                          f"Appears {cnt} times")

        for sess, sec, lo, hi in expected_sections_for(paper):
            missing = [n for n in range(lo, hi + 1) if (sess, sec, n) not in counts]
            for mn in missing:
                add_issue(paper, sess, sec, mn, "", "HIGH", "missing_question",
                          f"Missing from expected range {lo}..{hi}")

        # 2. Row-level checks
        for r in rows:
            sess = r["session"].strip()
            sec = r["section"].strip().upper()
            qnum = int(r["question_number"])
            page = r["page"].strip()
            txt = r["raw_text"]
            qtype = r["question_type"].strip().upper()
            marks = r["marks"].strip()
            ans = r["correct_answer"].strip()
            nmin = r["nat_min"].strip()
            nmax = r["nat_max"].strip()
            img_path = r["image_path"].strip()
            is_active = r.get("is_active", "").strip().lower()
            review_note = r.get("review_note", "").strip()
            verified = r.get("verified", "").strip()

            row_issues = []

            def flag(sev, cat, det):
                add_issue(paper, sess, sec, qnum, page, sev, cat, det)
                row_issues.append((sev, cat, det))

            # Inactive / manually flagged
            if is_active == "false":
                flag("INFO", "inactive_flagged", review_note or "Marked is_active=false")

            # Answer-type validity
            if qtype == "MCQ":
                if not re.fullmatch(r"[A-D]", ans):
                    flag("HIGH", "invalid_mcq_answer",
                         f"Expected exactly 1 option A-D, got {ans!r}" + (f" ({review_note})" if review_note else ""))
            elif qtype == "MSQ":
                if not ans:
                    flag("HIGH", "missing_msq_answer", "MSQ has no answer")
                elif not re.fullmatch(r"[A-D](?:;[A-D])*", ans):
                    flag("MEDIUM", "unusual_msq_format", f"MSQ answer format: {ans!r}")
            elif qtype == "NAT":
                if not nmin or not nmax:
                    flag("HIGH", "missing_nat_bounds",
                         f"NAT missing bounds (min={nmin!r}, max={nmax!r})" + (f" ({review_note})" if review_note else ""))
                else:
                    try:
                        if float(nmin) > float(nmax):
                            flag("HIGH", "nat_min_gt_max", f"nat_min ({nmin}) > nat_max ({nmax})")
                    except ValueError:
                        flag("HIGH", "nat_non_numeric", f"Non-numeric NAT bounds ({nmin!r}, {nmax!r})")
            else:
                flag("HIGH", "invalid_question_type", f"Unexpected question_type={qtype!r}")

            # MCQ / MSQ options A..D presence in extracted text
            if qtype in ("MCQ", "MSQ"):
                ok_opts, miss_opts = has_options_a_to_d(txt)
                if not ok_opts:
                    flag("MEDIUM", "missing_options_a_to_d",
                         f"Missing option marker(s) in raw_text: {','.join(miss_opts)}")

            # Broken symbols
            bm = BROKEN_SYM_RE.findall(txt)
            if bm:
                uniq = sorted(set(f"U+{ord(c):04X}" for c in bm))
                flag("MEDIUM", "broken_symbols", f"Contains non-standard/broken font glyph(s): {', '.join(uniq[:8])}")

            # Remaining page headers / footers
            hm = HEADER_NOISE_RE.findall(txt)
            if hm:
                flag("MEDIUM", "page_header_footer", f"Possible header/footer text: {hm[0].strip()[:60]!r}")

            # Very short or unusually long text
            tlen = len(txt.strip())
            if tlen < 25:
                flag("MEDIUM", "very_short_text", f"raw_text length={tlen} chars")
            elif tlen > 1800:
                flag("LOW", "unusually_long_text", f"raw_text length={tlen} chars")

            # Mentions figure or table without image_path
            if not img_path and FIG_TABLE_RE.search(txt):
                m_cue = FIG_TABLE_RE.search(txt).group(0)
                flag("MEDIUM", "figure_or_table_no_image", f"Mentions {m_cue!r} but image_path is empty")

            # Independent answer-key comparison
            if indep_keys is not None:
                krec = indep_keys.get((sess, sec, qnum))
                if krec is None:
                    flag("HIGH", "key_row_missing_in_reparse", "Not matched in independent key re-parse")
                    key_mismatches += 1
                else:
                    kt, km, ka, knmin, knmax, kspec = krec
                    diffs = []
                    if kt != qtype:
                        diffs.append(f"type csv={qtype} vs key={kt}")
                    if km != marks:
                        diffs.append(f"marks csv={marks} vs key={km}")
                    if not kspec:
                        if ka != ans:
                            diffs.append(f"answer csv={ans!r} vs key={ka!r}")
                        if not num_eq(knmin, nmin):
                            diffs.append(f"nat_min csv={nmin!r} vs key={knmin!r}")
                        if not num_eq(knmax, nmax):
                            diffs.append(f"nat_max csv={nmax!r} vs key={knmax!r}")
                    else:
                        if ans or nmin or nmax:
                            diffs.append(f"key is MTA/OR but CSV has answer ({ans!r}, {nmin!r}, {nmax!r})")
                    if diffs:
                        key_mismatches += 1
                        flag("HIGH", "answer_key_mismatch", "; ".join(diffs))

            # Build display record for review.html
            display_img = img_path if img_path else f"review/{paper}/page_{page}.png"
            sev_rank = 0
            if any(s == "HIGH" for s, _, _ in row_issues):
                sev_rank = 3
            elif any(s == "MEDIUM" for s, _, _ in row_issues):
                sev_rank = 2
            elif any(s == "LOW" for s, _, _ in row_issues):
                sev_rank = 1
            elif any(s == "INFO" for s, _, _ in row_issues):
                sev_rank = 1

            html_items.append({
                "paper": paper,
                "session": sess,
                "section": sec,
                "qnum": qnum,
                "page": page,
                "qtype": qtype,
                "marks": marks,
                "ans": ans,
                "nmin": nmin,
                "nmax": nmax,
                "is_active": is_active,
                "review_note": review_note,
                "verified": verified,
                "img": display_img,
                "is_cropped": bool(img_path),
                "text": txt,
                "issues": [{"sev": s, "cat": c, "det": d} for s, c, d in row_issues],
                "sev_rank": sev_rank,
            })

        if indep_keys is not None:
            key_summary[-1] = (paper, len(indep_keys), key_mismatches, kstatus)

    # Write verification_report.csv
    rep_path = BASE / "verification_report.csv"
    with rep_path.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["paper", "session", "section", "question_number", "page", "severity", "category", "detail"])
        w.writerows(report_rows)

    # Sort review.html items: highest-severity flagged questions first!
    html_items.sort(key=lambda x: (-x["sev_rank"], -len(x["issues"]), x["paper"], x["session"], x["section"], x["qnum"]))

    # Stats for header
    cat_counts = {}
    for r in report_rows:
        cat_counts[r[6]] = cat_counts.get(r[6], 0) + 1

    print("=== INDEPENDENT KEY RE-READ SUMMARY ===")
    for p, cnt, mm, st in key_summary:
        print(f"  {p:20s}: parsed={str(cnt):>7s}  mismatches={mm:2d}  ({st})")

    print(f"\n=== VERIFICATION REPORT ({len(report_rows)} total rows) -> {rep_path} ===")
    for cat, cnt in sorted(cat_counts.items(), key=lambda x: -x[1]):
        print(f"  {cat:30s}: {cnt}")

    # Generate standalone review.html (lazy images + pagination for instant load)
    papers_list = sorted({x["paper"] for x in html_items})
    data_json = json.dumps(html_items, ensure_ascii=False).replace("</", "<\\/")
    papers_opts = "".join(f'<option value="{html.escape(p)}">{html.escape(p)}</option>' for p in papers_list)
    total_q = len(html_items)
    flagged_q = sum(1 for x in html_items if x["issues"])
    inactive_q = sum(1 for x in html_items if x["is_active"] == "false")
    mismatch_q = sum(1 for x in html_items if any(i["cat"] == "answer_key_mismatch" for i in x["issues"]))

    html_doc = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>GATE CS Review — {total_q} Questions ({flagged_q} Flagged)</title>
<style>
  :root {{
    --bg: #0f172a; --card: #1e293b; --border: #334155; --text: #f1f5f9;
    --muted: #94a3b8; --high: #ef4444; --med: #f59e0b; --low: #38bdf8;
    --info: #a78bfa; --ok: #22c55e;
  }}
  * {{ box-sizing: border-box; }}
  body {{ margin: 0; font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; background: var(--bg); color: var(--text); }}
  header {{ position: sticky; top: 0; z-index: 10; background: #020617e8; backdrop-filter: blur(8px); border-bottom: 1px solid var(--border); padding: 12px 20px; }}
  h1 {{ margin: 0 0 8px 0; font-size: 18px; }}
  .stats {{ display: flex; flex-wrap: wrap; gap: 10px; font-size: 13px; color: var(--muted); margin-bottom: 10px; }}
  .stats b {{ color: var(--text); }}
  .controls {{ display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }}
  select, input, button {{ background: var(--card); color: var(--text); border: 1px solid var(--border); border-radius: 6px; padding: 6px 10px; font-size: 13px; }}
  button {{ cursor: pointer; }}
  button:hover {{ border-color: #60a5fa; }}
  main {{ max-width: 1480px; margin: 16px auto; padding: 0 16px 40px; }}
  .qcard {{ background: var(--card); border: 1px solid var(--border); border-radius: 10px; margin-bottom: 16px; overflow: hidden; }}
  .qcard.sev-3 {{ border-left: 5px solid var(--high); }}
  .qcard.sev-2 {{ border-left: 5px solid var(--med); }}
  .qcard.sev-1 {{ border-left: 5px solid var(--info); }}
  .qcard.sev-0 {{ border-left: 5px solid var(--ok); }}
  .qhead {{ display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 8px; padding: 10px 14px; background: #0f172a80; border-bottom: 1px solid var(--border); font-size: 13px; }}
  .badges {{ display: flex; flex-wrap: wrap; gap: 6px; padding: 8px 14px 0; }}
  .badge {{ font-size: 11px; padding: 2px 8px; border-radius: 999px; font-weight: 600; }}
  .b-HIGH {{ background: #7f1d1d; color: #fecaca; }}
  .b-MEDIUM {{ background: #78350f; color: #fde68a; }}
  .b-LOW {{ background: #0c4a6e; color: #bae6fd; }}
  .b-INFO {{ background: #4c1d95; color: #ddd6fe; }}
  .b-OK {{ background: #14532d; color: #bbf7d0; }}
  .grid {{ display: grid; grid-template-columns: minmax(320px, 1.15fr) minmax(320px, 1fr); gap: 14px; padding: 14px; }}
  @media (max-width: 900px) {{ .grid {{ grid-template-columns: 1fr; }} }}
  .imgbox {{ background: #fff; border-radius: 6px; padding: 6px; text-align: center; overflow: auto; max-height: 620px; }}
  .imgbox img {{ max-width: 100%; height: auto; display: block; margin: 0 auto; }}
  .imgcap {{ font-size: 11px; color: var(--muted); margin-top: 6px; text-align: left; }}
  .txtbox pre {{ margin: 0; white-space: pre-wrap; word-wrap: break-word; font-family: ui-monospace, SFMono-Regular, Consolas, monospace; font-size: 12.5px; line-height: 1.5; background: #0b1220; border: 1px solid var(--border); border-radius: 6px; padding: 10px; max-height: 440px; overflow: auto; }}
  .meta {{ margin-top: 10px; display: grid; grid-template-columns: repeat(auto-fit, minmax(120px, 1fr)); gap: 8px; font-size: 12px; }}
  .meta div {{ background: #0b1220; border: 1px solid var(--border); border-radius: 6px; padding: 6px 8px; }}
  .meta span {{ display: block; color: var(--muted); font-size: 10.5px; text-transform: uppercase; }}
  .pager {{ display: flex; gap: 10px; align-items: center; justify-content: center; margin: 16px 0; font-size: 13px; color: var(--muted); }}
</style>
</head>
<body>
<header>
  <h1>GATE CS Extraction Verification &amp; Review</h1>
  <div class="stats">
    <span>Total: <b>{total_q}</b></span>
    <span>Flagged: <b>{flagged_q}</b></span>
    <span>Inactive: <b>{inactive_q}</b></span>
    <span>Key mismatches: <b>{mismatch_q}</b></span>
    <span id="showingCount"></span>
  </div>
  <div class="controls">
    <select id="filterMode">
      <option value="all">All questions (flagged first)</option>
      <option value="flagged">Flagged only</option>
      <option value="high">HIGH severity only</option>
      <option value="inactive">is_active = false only</option>
      <option value="clean">Clean only</option>
    </select>
    <select id="filterPaper">
      <option value="">All papers (14)</option>
      {papers_opts}
    </select>
    <input id="searchBox" type="search" placeholder="Search text, Q#, issue..." style="min-width:220px">
    <button id="prevBtn">&larr; Prev</button>
    <span id="pageInfo"></span>
    <button id="nextBtn">Next &rarr;</button>
  </div>
</header>
<main id="list"></main>
<div class="pager">
  <button id="prevBtn2">&larr; Prev</button>
  <span id="pageInfo2"></span>
  <button id="nextBtn2">Next &rarr;</button>
</div>
<script>
const ITEMS = {data_json};
const PAGE_SIZE = 40;
let curPage = 0;

function esc(s) {{
  return String(s ?? '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
}}

function filtered() {{
  const mode = document.getElementById('filterMode').value;
  const paper = document.getElementById('filterPaper').value;
  const q = document.getElementById('searchBox').value.trim().toLowerCase();
  return ITEMS.filter(x => {{
    if (paper && x.paper !== paper) return false;
    if (mode === 'flagged' && x.issues.length === 0) return false;
    if (mode === 'high' && !x.issues.some(i => i.sev === 'HIGH')) return false;
    if (mode === 'inactive' && x.is_active !== 'false') return false;
    if (mode === 'clean' && x.issues.length > 0) return false;
    if (q) {{
      const hay = (x.paper + ' ' + x.session + ' ' + x.section + ' Q.' + x.qnum + ' ' + x.text + ' ' + x.issues.map(i=>i.cat+' '+i.det).join(' ')).toLowerCase();
      if (!hay.includes(q)) return false;
    }}
    return true;
  }});
}}

function render() {{
  const rows = filtered();
  const maxPage = Math.max(0, Math.ceil(rows.length / PAGE_SIZE) - 1);
  if (curPage > maxPage) curPage = maxPage;
  const slice = rows.slice(curPage * PAGE_SIZE, (curPage + 1) * PAGE_SIZE);
  document.getElementById('showingCount').innerHTML = 'Matching: <b>' + rows.length + '</b>';
  const pi = 'Page ' + (curPage + 1) + ' / ' + (maxPage + 1);
  document.getElementById('pageInfo').textContent = pi;
  document.getElementById('pageInfo2').textContent = pi;
  document.getElementById('list').innerHTML = slice.map(x => {{
    const badges = x.issues.length
      ? x.issues.map(i => `<span class="badge b-${{esc(i.sev)}}">${{esc(i.sev)}}: ${{esc(i.cat)}} — ${{esc(i.det)}}</span>`).join('')
      : '<span class="badge b-OK">CLEAN</span>';
    const ansDisp = x.qtype === 'NAT' ? ((x.nmin || x.nmax) ? `${{x.nmin}} to ${{x.nmax}}` : '(blank)') : (x.ans || '(blank)');
    return `
      <section class="qcard sev-${{x.sev_rank}}">
        <div class="qhead">
          <div><b>${{esc(x.paper)}}</b> · ${{esc(x.session)}} · ${{esc(x.section)}} · <b>Q.${{x.qnum}}</b> (p.${{esc(x.page)}})</div>
          <div>${{esc(x.qtype)}} · ${{esc(x.marks)}} mark(s) · active: <b>${{esc(x.is_active)}}</b> · verified: <b>${{esc(x.verified)}}</b></div>
        </div>
        <div class="badges">${{badges}}</div>
        <div class="grid">
          <div>
            <div class="imgbox"><img loading="lazy" src="${{esc(x.img)}}" alt="${{esc(x.paper)}} Q.${{x.qnum}}"></div>
            <div class="imgcap">${{x.is_cropped ? 'Cropped image' : 'Full page image (no crop saved)'}}: <code>${{esc(x.img)}}</code></div>
          </div>
          <div class="txtbox">
            <pre>${{esc(x.text)}}</pre>
            <div class="meta">
              <div><span>Answer</span><b>${{esc(ansDisp)}}</b></div>
              <div><span>Type</span><b>${{esc(x.qtype)}}</b></div>
              <div><span>Marks</span><b>${{esc(x.marks)}}</b></div>
              <div><span>Active</span><b>${{esc(x.is_active)}}</b></div>
              ${{x.review_note ? `<div><span>Review Note</span><b>${{esc(x.review_note)}}</b></div>` : ''}}
            </div>
          </div>
        </div>
      </section>`;
  }}).join('') || '<p style="text-align:center;color:#94a3b8;padding:40px">No matching questions.</p>';
}}

['filterMode','filterPaper'].forEach(id => document.getElementById(id).addEventListener('change', () => {{ curPage = 0; render(); }}));
document.getElementById('searchBox').addEventListener('input', () => {{ curPage = 0; render(); }});
['prevBtn','prevBtn2'].forEach(id => document.getElementById(id).addEventListener('click', () => {{ if (curPage > 0) {{ curPage--; render(); window.scrollTo(0,0); }} }}));
['nextBtn','nextBtn2'].forEach(id => document.getElementById(id).addEventListener('click', () => {{ curPage++; render(); window.scrollTo(0,0); }}));
render();
</script>
</body>
</html>
"""

    html_path = BASE / "review.html"
    html_path.write_text(html_doc, encoding="utf-8")
    print(f"WROTE {html_path} ({total_q} cards, {flagged_q} flagged first)")


if __name__ == "__main__":
    main()
