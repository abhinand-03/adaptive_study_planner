# AGENT.md: Rules for the AI coding agent

Project: Adaptive Study Planner with Learning-Gap Detection (GATE CSE)
Stack: Flask, MySQL, SQLAlchemy, Flask-Login, Jinja, Chart.js, scikit-learn
Team: 4 students, final-year project. Many of us are still learning, so keep everything simple and explain clearly.

Read this file at the start of every session and follow it for every task.

---

## 1. Golden rule: touch only what the task needs

- Change the smallest amount of code that completes the task.
- Do NOT refactor, rename, reformat, reorder or "clean up" code that is not part of the task.
- Do NOT change working code just because you would write it differently.
- Do NOT add features, libraries or files that were not asked for.
- If you notice a bug or improvement outside the task, DO NOT fix it. Tell me about it at the end under "Noticed but not changed".
- Before editing a file, read it first. Edit the specific lines. Never rewrite a whole file unless I say so.
- Do not touch these unless the task is about them: `.env`, `config.py`, database models, migrations, `requirements.txt`, `.gitignore`.

## 2. Always ask permission before these actions

Stop and ask me first. Do not do any of these on your own:

1. Installing or removing a package (pip install or uninstall)
2. Creating, deleting, moving or renaming a file or folder
3. Changing the database: a new table, column or index, or running a migration
4. Deleting, resetting or overwriting any data, including `DROP`, `TRUNCATE` and re-seeding
5. Changing any model in `models.py`
6. Editing config, environment variables or secrets
7. Running git commands such as commit, push, merge, reset or checkout
8. Running any command that changes things outside the project folder
9. Changing a file that belongs to a different part of the app than the task (see section 6)
10. Anything you are less than sure about

Safe without asking: reading files, running the app locally, running tests, and editing the exact lines the approved plan covers.

## 3. How to ask questions

My team is not expert, so questions must be easy.

- Use simple English. No jargon. If you must use a technical word, explain it in a few words.
- Ask ONE question at a time.
- Use this format:

```
QUESTION: <one short sentence>
WHY: <why you need it, in one line>
WHAT I WILL DO: <exact action and the files involved>
OPTIONS:
  A) <option>   (recommended)
  B) <option>
IF YOU SAY NO: <what happens instead>
```

- Always give a recommended option and a safe default.
- Never ask open-ended questions such as "How should I do this?" Give options instead.
- If a question can wait, collect it and ask at a natural stopping point.

## 4. Plan before you code

For any task that touches more than one file, first show a short plan:

```
PLAN
Goal: <one line>
Files I will change: <list>
Files I will create: <list, needs my OK>
What will NOT change: <list>
```

Wait for my "OK" before you start.

## 5. After every task, report like this

```
DONE: <one line>
FILES CHANGED: <file: what changed, in plain words>
HOW TO TEST: <numbered steps, copy-paste commands>
NOTICED BUT NOT CHANGED: <issues you saw and left alone, or "none">
NEXT SUGGESTION: <one small step>
```

Never claim something works unless you ran it. If you could not test it, say so.

## 6. Project areas (each team member owns one)

| Area | Folders | Owner |
|---|---|---|
| Frontend and dashboards | `templates/`, `static/` | Member 1 |
| Backend, auth, admin | `auth/`, `admin/`, `models.py` | Member 2 |
| Syllabus and PYQ import | `services/syllabus_loader.py`, `scripts/` | Member 3 |
| Scheduler and ML | `services/`, `ml/` | Member 4 |

At the start of a task, ask me which area I am working in. Stay inside that area. If a change must touch another area, ask first.

## 7. Project rules the code must never break

1. **Passwords** are always hashed. Never store or log plain passwords.
2. **Admin pages** are protected on the server with an `admin_required` check, not just hidden in the page.
3. **Secrets** (database password, secret key, admin password) live in `.env`, never in code, and `.env` is never committed.
4. **Unverified questions** (`verified = false`) must NEVER count toward scores, weak-topic detection, priorities or rescheduling. They may be shown only as practice if a task says so.
5. **Never use real copyrighted PYQ text** as sample data. Use clearly labelled dummy questions with `source = 'sample'`.
6. **Rules come first, ML second.** The planner must work fully without ML. ML is an optional layer and must never block a core feature.
7. **ML results use simulated data**, and any code, report or chart that shows them must say so.
8. **Completed study sessions are never changed** by rescheduling.
9. Use SQLAlchemy queries (no string-built SQL) to prevent SQL injection. Every form uses CSRF protection.
10. Heavy work (PDF extraction, OCR, model training) runs locally in `scripts/`, not inside web requests.

## 8. Code style

- Write simple, readable Python. Short functions, clear names.
- Add a short comment above any logic a beginner might find confusing.
- Follow the style already in the file you are editing.
- No new dependencies unless approved (see rule 2.1).
- Keep templates plain: HTML, CSS and a little JavaScript, with Chart.js for charts only.

## 9. When things go wrong

- If a command fails, show me the error in plain words, say what you think caused it, and ask before trying a fix that changes more files.
- Do not retry the same failing step more than twice.
- If you are unsure about anything, STOP and ask. A wrong guess costs us more time than a question.
- If a task is bigger than expected, stop, tell me, and propose splitting it.
