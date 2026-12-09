import os
import sys

# Allow running `python scripts/seed_syllabus.py` directly from the project root
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from app import create_app, db
from app.models import Subject, Topic

# NOTE: All gate_weightage, difficulty, and est_hours values below are initial estimates
# to be replaced by actual PYQ analysis in a later build.
GATE_CSE_SYLLABUS = {
    "Engineering Mathematics": [
        ("Linear Algebra", 3.0, 3, 8.0),
        ("Calculus", 2.0, 3, 6.0),
        ("Probability and Statistics", 3.5, 4, 9.0),
    ],
    "Discrete Mathematics": [
        ("Propositional and First-Order Logic", 2.5, 3, 7.0),
        ("Sets, Relations, and Functions", 2.0, 2, 6.0),
        ("Graph Theory", 3.0, 4, 8.0),
        ("Combinatorics and Counting", 2.5, 4, 7.0),
    ],
    "Digital Logic": [
        ("Boolean Algebra and Minimization", 2.0, 2, 5.0),
        ("Combinational Circuits", 2.0, 3, 6.0),
        ("Sequential Circuits", 2.5, 4, 7.0),
        ("Number Representations and Computer Arithmetic", 1.5, 2, 4.0),
    ],
    "Computer Organization and Architecture": [
        ("Machine Instructions and Addressing Modes", 2.0, 3, 6.0),
        ("ALU, Data-Path, and Control Unit", 2.0, 3, 6.0),
        ("Instruction Pipelining", 3.5, 4, 8.0),
        ("Memory Hierarchy and Cache Mapping", 3.5, 4, 8.0),
        ("I/O Interface and Interrupts", 1.5, 3, 4.0),
    ],
    "Programming and Data Structures": [
        ("Programming in C and Recursion", 3.5, 3, 8.0),
        ("Arrays, Stacks, and Queues", 2.5, 2, 6.0),
        ("Linked Lists", 2.0, 2, 5.0),
        ("Trees and Binary Search Trees", 3.5, 3, 8.0),
        ("Heaps and Graphs", 3.0, 4, 7.0),
    ],
    "Algorithms": [
        ("Asymptotic Analysis and Recurrences", 2.5, 3, 6.0),
        ("Sorting and Searching", 2.0, 2, 5.0),
        ("Greedy Algorithms", 2.5, 3, 6.0),
        ("Dynamic Programming", 3.5, 5, 10.0),
        ("Graph Algorithms (BFS, DFS, Shortest Paths, MST)", 3.5, 4, 9.0),
    ],
    "Theory of Computation": [
        ("Regular Expressions and Finite Automata", 3.0, 3, 7.0),
        ("Context-Free Grammars and Pushdown Automata", 3.0, 4, 8.0),
        ("Turing Machines", 2.0, 4, 6.0),
        ("Undecidability and Complexity Classes", 2.5, 5, 7.0),
    ],
    "Compiler Design": [
        ("Lexical Analysis", 1.5, 2, 4.0),
        ("Parsing (LL, LR, SLR, LALR)", 3.0, 4, 8.0),
        ("Syntax-Directed Translation", 2.0, 3, 5.0),
        ("Intermediate Code Generation and Optimization", 2.0, 4, 6.0),
    ],
    "Operating Systems": [
        ("Processes, Threads, and CPU Scheduling", 3.0, 3, 7.0),
        ("Process Synchronization and Deadlocks", 3.5, 4, 8.0),
        ("Memory Management and Virtual Memory", 3.5, 4, 8.0),
        ("File Systems and Disk Scheduling", 1.5, 2, 4.0),
    ],
    "Databases": [
        ("ER Model and Relational Model", 2.0, 2, 5.0),
        ("Relational Algebra and SQL", 3.5, 3, 8.0),
        ("Normalization and Functional Dependencies", 2.5, 3, 6.0),
        ("Transactions and Concurrency Control", 3.0, 4, 7.0),
        ("Indexing and B/B+ Trees", 2.0, 4, 5.0),
    ],
    "Computer Networks": [
        ("Data Link Layer, Framing, and Error Control", 2.0, 3, 5.0),
        ("MAC Protocols and Ethernet", 2.0, 3, 5.0),
        ("Network Layer, IP Addressing, and Routing", 3.5, 4, 8.0),
        ("Transport Layer (TCP, UDP, Congestion Control)", 3.5, 4, 8.0),
        ("Application Layer Protocols (DNS, HTTP, SMTP)", 1.5, 2, 4.0),
    ],
    "General Aptitude": [
        ("Verbal Ability", 5.0, 2, 8.0),
        ("Quantitative Aptitude", 5.0, 3, 10.0),
        ("Analytical and Spatial Aptitude", 5.0, 3, 8.0),
    ],
}


def seed_syllabus():
    """Seed the 12 GATE CSE subjects and topics safely (no duplicates if re-run)."""
    app = create_app()
    with app.app_context():
        subjects_added = 0
        topics_added = 0

        for subject_name, topic_rows in GATE_CSE_SYLLABUS.items():
            subject = Subject.query.filter(
                db.func.lower(Subject.name) == subject_name.lower()
            ).first()
            if subject is None:
                subject = Subject(name=subject_name)
                db.session.add(subject)
                db.session.flush()
                subjects_added += 1

            for topic_name, weightage, difficulty, est_hours in topic_rows:
                existing_topic = Topic.query.filter(
                    Topic.subject_id == subject.id,
                    db.func.lower(Topic.name) == topic_name.lower(),
                ).first()
                if existing_topic is None:
                    db.session.add(
                        Topic(
                            subject_id=subject.id,
                            name=topic_name,
                            gate_weightage=weightage,
                            difficulty=difficulty,
                            est_hours=est_hours,
                        )
                    )
                    topics_added += 1

        db.session.commit()
        print(f"Syllabus seed complete: {subjects_added} subject(s) and {topics_added} topic(s) added.")
        return 0


if __name__ == "__main__":
    raise SystemExit(seed_syllabus())
