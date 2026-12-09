import os
import sys

# Allow running `python scripts/seed_sample_questions.py` directly from the project root
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from app import create_app, db
from app.models import Question, Subject, Topic

# Original dummy questions for testing only (source='sample', verified=True).
# None of these are copied from real GATE exam papers.
SAMPLE_QUESTIONS = [
    # 1. Operating Systems -> Processes, Threads, and CPU Scheduling (5 questions)
    {
        "subject": "Operating Systems",
        "topic": "Processes, Threads, and CPU Scheduling",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which CPU scheduling policy always chooses the ready process with the smallest remaining CPU burst?",
        "options": {"A": "FCFS", "B": "Shortest Remaining Time First", "C": "Round Robin", "D": "Priority Non-Preemptive"},
        "answer": "B",
        "explanation": "Shortest Remaining Time First (SRTF) preempts the running process if a newly arrived process has a shorter remaining burst.",
    },
    {
        "subject": "Operating Systems",
        "topic": "Processes, Threads, and CPU Scheduling",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which resource is typically shared among all threads belonging to the same process?",
        "options": {"A": "Program Counter", "B": "CPU Registers", "C": "Thread Stack", "D": "Heap Memory"},
        "answer": "D",
        "explanation": "Threads in a process share code, global data, and heap memory, while each thread has its own stack and registers.",
    },
    {
        "subject": "Operating Systems",
        "topic": "Processes, Threads, and CPU Scheduling",
        "marks": 2,
        "qtype": "NAT",
        "question_text": "[Sample] Three processes P1, P2, and P3 arrive at time 0 with CPU bursts 3, 6, and 3 units respectively. Under non-preemptive SJF, what is the average waiting time (in units)?",
        "options": None,
        "answer": "3",
        "explanation": "Shortest bursts run first: wait times are 0, 3, and 6. Average waiting time = (0 + 3 + 6) / 3 = 3.",
    },
    {
        "subject": "Operating Systems",
        "topic": "Processes, Threads, and CPU Scheduling",
        "marks": 2,
        "qtype": "MSQ",
        "question_text": "[Sample] Which of the following scheduling algorithms can suffer from starvation without aging?",
        "options": {"A": "FCFS", "B": "Shortest Job First", "C": "Round Robin", "D": "Static Priority Scheduling"},
        "answer": "B,D",
        "explanation": "SJF and static priority scheduling can starve long or low-priority jobs when shorter or higher-priority jobs keep arriving.",
    },
    {
        "subject": "Operating Systems",
        "topic": "Processes, Threads, and CPU Scheduling",
        "marks": 2,
        "qtype": "MCQ",
        "question_text": "[Sample] In Round Robin scheduling, making the time quantum very large (larger than the longest CPU burst) causes it to behave like:",
        "options": {"A": "FCFS", "B": "SJF", "C": "SRTF", "D": "Multilevel Feedback Queue"},
        "answer": "A",
        "explanation": "If no process exceeds the time quantum, every process finishes within one turn in arrival order (FCFS).",
    },
    # 2. Databases -> Relational Algebra and SQL (5 questions)
    {
        "subject": "Databases",
        "topic": "Relational Algebra and SQL",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which SQL clause is used to filter groups after a GROUP BY aggregation?",
        "options": {"A": "WHERE", "B": "HAVING", "C": "DISTINCT", "D": "ORDER BY"},
        "answer": "B",
        "explanation": "WHERE filters individual rows before grouping, whereas HAVING filters grouped rows after aggregation.",
    },
    {
        "subject": "Databases",
        "topic": "Relational Algebra and SQL",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which relational algebra operator removes duplicate tuples and keeps only specified columns?",
        "options": {"A": "Select (sigma)", "B": "Project (pi)", "C": "Cartesian Product", "D": "Rename (rho)"},
        "answer": "B",
        "explanation": "Project (pi) selects specific attributes and eliminates duplicate tuples in pure relational algebra.",
    },
    {
        "subject": "Databases",
        "topic": "Relational Algebra and SQL",
        "marks": 2,
        "qtype": "NAT",
        "question_text": "[Sample] Table R has 4 columns and 5 rows. Table S has 3 columns and 6 rows. How many rows are in R CROSS JOIN S?",
        "options": None,
        "answer": "30",
        "explanation": "A Cartesian product (CROSS JOIN) produces 5 * 6 = 30 rows.",
    },
    {
        "subject": "Databases",
        "topic": "Relational Algebra and SQL",
        "marks": 2,
        "qtype": "MSQ",
        "question_text": "[Sample] Which SQL aggregate functions ignore NULL values in a column?",
        "options": {"A": "SUM(col)", "B": "AVG(col)", "C": "COUNT(*)", "D": "MAX(col)"},
        "answer": "A,B,D",
        "explanation": "SUM(col), AVG(col), and MAX(col) skip NULLs, while COUNT(*) counts all rows including NULLs.",
    },
    {
        "subject": "Databases",
        "topic": "Relational Algebra and SQL",
        "marks": 2,
        "qtype": "MCQ",
        "question_text": "[Sample] Which relational algebra operation is NOT considered a fundamental/basic operation (it can be derived from others)?",
        "options": {"A": "Union", "B": "Set Difference", "C": "Natural Join", "D": "Cartesian Product"},
        "answer": "C",
        "explanation": "Natural Join can be expressed using Cartesian Product, Selection, and Projection.",
    },
    # 3. Algorithms -> Asymptotic Analysis and Recurrences (5 questions)
    {
        "subject": "Algorithms",
        "topic": "Asymptotic Analysis and Recurrences",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] What is the tight asymptotic time complexity of binary search on a sorted array of n elements?",
        "options": {"A": "O(1)", "B": "O(log n)", "C": "O(n)", "D": "O(n log n)"},
        "answer": "B",
        "explanation": "Binary search halves the search range at each step, taking Theta(log n) time in the worst case.",
    },
    {
        "subject": "Algorithms",
        "topic": "Asymptotic Analysis and Recurrences",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which recurrence gives Theta(n log n) time complexity by the Master Theorem?",
        "options": {"A": "T(n) = T(n/2) + O(1)", "B": "T(n) = 2T(n/2) + O(n)", "C": "T(n) = 2T(n/2) + O(1)", "D": "T(n) = T(n-1) + O(n)"},
        "answer": "B",
        "explanation": "For T(n) = 2T(n/2) + O(n), a=2, b=2, n^(log_b a) = n, matching Case 2: Theta(n log n).",
    },
    {
        "subject": "Algorithms",
        "topic": "Asymptotic Analysis and Recurrences",
        "marks": 2,
        "qtype": "MSQ",
        "question_text": "[Sample] Which of the following functions are in O(n^2)?",
        "options": {"A": "5n + 10", "B": "n log n", "C": "3n^2 + 4n", "D": "2^n"},
        "answer": "A,B,C",
        "explanation": "Linear, n log n, and quadratic functions are bounded above by c*n^2, while 2^n grows exponentially faster.",
    },
    {
        "subject": "Algorithms",
        "topic": "Asymptotic Analysis and Recurrences",
        "marks": 2,
        "qtype": "NAT",
        "question_text": "[Sample] How many times does the inner print statement execute in: for(i=1; i<=5; i++) for(j=1; j<=i; j++) print(j); ?",
        "options": None,
        "answer": "15",
        "explanation": "Total executions = 1 + 2 + 3 + 4 + 5 = 15.",
    },
    {
        "subject": "Algorithms",
        "topic": "Asymptotic Analysis and Recurrences",
        "marks": 2,
        "qtype": "MCQ",
        "question_text": "[Sample] What is the solution to T(n) = T(n - 1) + 1 with T(1) = 1?",
        "options": {"A": "Theta(log n)", "B": "Theta(n)", "C": "Theta(n log n)", "D": "Theta(n^2)"},
        "answer": "B",
        "explanation": "Expanding the recurrence adds 1 a total of n times, giving Theta(n).",
    },
    # 4. Programming and Data Structures -> Arrays, Stacks, and Queues (5 questions)
    {
        "subject": "Programming and Data Structures",
        "topic": "Arrays, Stacks, and Queues",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which data structure follows the Last-In-First-Out (LIFO) order?",
        "options": {"A": "Queue", "B": "Stack", "C": "Min-Heap", "D": "Hash Table"},
        "answer": "B",
        "explanation": "A stack pops the most recently pushed element first (LIFO).",
    },
    {
        "subject": "Programming and Data Structures",
        "topic": "Arrays, Stacks, and Queues",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] In a circular array queue of capacity 6 using 1 empty slot to distinguish full from empty, what is the maximum number of elements it can hold?",
        "options": {"A": "4", "B": "5", "C": "6", "D": "7"},
        "answer": "B",
        "explanation": "Reserving 1 sentinel slot leaves capacity - 1 = 5 usable slots.",
    },
    {
        "subject": "Programming and Data Structures",
        "topic": "Arrays, Stacks, and Queues",
        "marks": 2,
        "qtype": "NAT",
        "question_text": "[Sample] Evaluate the postfix expression: 6 2 3 + - 4 * (where spaces separate tokens).",
        "options": None,
        "answer": "4",
        "explanation": "2 + 3 = 5; 6 - 5 = 1; 1 * 4 = 4.",
    },
    {
        "subject": "Programming and Data Structures",
        "topic": "Arrays, Stacks, and Queues",
        "marks": 2,
        "qtype": "MSQ",
        "question_text": "[Sample] Which operations take O(1) worst-case time on a standard array-based stack (without resizing)?",
        "options": {"A": "Push", "B": "Pop", "C": "Peek (Top)", "D": "Search arbitrary value"},
        "answer": "A,B,C",
        "explanation": "Push, Pop, and Peek access only the top index in O(1), whereas searching needs O(n).",
    },
    {
        "subject": "Programming and Data Structures",
        "topic": "Arrays, Stacks, and Queues",
        "marks": 2,
        "qtype": "MCQ",
        "question_text": "[Sample] Which traversal of a graph naturally uses a Queue?",
        "options": {"A": "Depth-First Search", "B": "Breadth-First Search", "C": "Postorder Traversal", "D": "Topological Sort via Recursion"},
        "answer": "B",
        "explanation": "Breadth-First Search visits vertices level by level using a FIFO queue.",
    },
    # 5. Computer Networks -> Network Layer, IP Addressing, and Routing (5 questions)
    {
        "subject": "Computer Networks",
        "topic": "Network Layer, IP Addressing, and Routing",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] How many bits are in an IPv4 address?",
        "options": {"A": "16", "B": "32", "C": "64", "D": "128"},
        "answer": "B",
        "explanation": "An IPv4 address is 32 bits (4 octets), whereas IPv6 is 128 bits.",
    },
    {
        "subject": "Computer Networks",
        "topic": "Network Layer, IP Addressing, and Routing",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] Which protocol maps an IPv4 address to a MAC address on a local network?",
        "options": {"A": "DNS", "B": "ARP", "C": "ICMP", "D": "DHCP"},
        "answer": "B",
        "explanation": "Address Resolution Protocol (ARP) resolves an IPv4 address to its link-layer MAC address.",
    },
    {
        "subject": "Computer Networks",
        "topic": "Network Layer, IP Addressing, and Routing",
        "marks": 2,
        "qtype": "NAT",
        "question_text": "[Sample] For a /26 IPv4 subnet, how many usable host addresses are available (excluding network and broadcast addresses)?",
        "options": None,
        "answer": "62",
        "explanation": "A /26 subnet leaves 32 - 26 = 6 host bits, giving 2^6 - 2 = 62 usable host addresses.",
    },
    {
        "subject": "Computer Networks",
        "topic": "Network Layer, IP Addressing, and Routing",
        "marks": 2,
        "qtype": "MSQ",
        "question_text": "[Sample] Which fields in an IPv4 header change at each router hop along the path?",
        "options": {"A": "Time to Live (TTL)", "B": "Header Checksum", "C": "Source IP Address", "D": "Protocol"},
        "answer": "A,B",
        "explanation": "Each router decrements TTL and recomputes the IPv4 header checksum.",
    },
    {
        "subject": "Computer Networks",
        "topic": "Network Layer, IP Addressing, and Routing",
        "marks": 2,
        "qtype": "MCQ",
        "question_text": "[Sample] Which routing algorithm is used by OSPF (Open Shortest Path First)?",
        "options": {"A": "Distance Vector", "B": "Link State (Dijkstra)", "C": "Path Vector", "D": "Flooding Only"},
        "answer": "B",
        "explanation": "OSPF is an intra-domain link-state routing protocol using Dijkstra's shortest-path algorithm.",
    },
    # 6. Digital Logic -> Boolean Algebra and Minimization (5 questions)
    {
        "subject": "Digital Logic",
        "topic": "Boolean Algebra and Minimization",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] According to De Morgan's law, (A + B)' is equal to:",
        "options": {"A": "A' + B'", "B": "A' . B'", "C": "A . B", "D": "(A . B)'"},
        "answer": "B",
        "explanation": "The complement of a sum equals the product of the complements: (A + B)' = A' . B'.",
    },
    {
        "subject": "Digital Logic",
        "topic": "Boolean Algebra and Minimization",
        "marks": 1,
        "qtype": "MCQ",
        "question_text": "[Sample] A Boolean expression simplifies to A + A'B. What is its minimal form?",
        "options": {"A": "A", "B": "B", "C": "A + B", "D": "A . B"},
        "answer": "C",
        "explanation": "By absorption/distributivity, A + A'B = (A + A')(A + B) = 1.(A + B) = A + B.",
    },
    {
        "subject": "Digital Logic",
        "topic": "Boolean Algebra and Minimization",
        "marks": 2,
        "qtype": "NAT",
        "question_text": "[Sample] How many cells are in a Karnaugh map (K-map) for 4 Boolean variables?",
        "options": None,
        "answer": "16",
        "explanation": "A 4-variable K-map has 2^4 = 16 cells.",
    },
    {
        "subject": "Digital Logic",
        "topic": "Boolean Algebra and Minimization",
        "marks": 2,
        "qtype": "MSQ",
        "question_text": "[Sample] Which logic gates are universal gates (any Boolean function can be built using only one type)?",
        "options": {"A": "NAND", "B": "NOR", "C": "AND", "D": "XOR"},
        "answer": "A,B",
        "explanation": "Both NAND and NOR are functionally complete (universal) gates.",
    },
    {
        "subject": "Digital Logic",
        "topic": "Boolean Algebra and Minimization",
        "marks": 2,
        "qtype": "MCQ",
        "question_text": "[Sample] What is the output of A XOR A for any Boolean variable A?",
        "options": {"A": "0", "B": "1", "C": "A", "D": "A'"},
        "answer": "A",
        "explanation": "XOR outputs 1 only when inputs differ, so A XOR A is always 0.",
    },
]


def seed_sample_questions():
    """Insert 30 original verified dummy questions safely (no duplicates if re-run)."""
    app = create_app()
    with app.app_context():
        added = 0
        skipped_missing_topic = 0

        for item in SAMPLE_QUESTIONS:
            subject = Subject.query.filter(
                db.func.lower(Subject.name) == item["subject"].lower()
            ).first()
            if subject is None:
                skipped_missing_topic += 1
                continue

            topic = Topic.query.filter(
                Topic.subject_id == subject.id,
                db.func.lower(Topic.name) == item["topic"].lower(),
            ).first()
            if topic is None:
                skipped_missing_topic += 1
                continue

            existing = Question.query.filter_by(
                topic_id=topic.id,
                question_text=item["question_text"],
            ).first()
            if existing is not None:
                continue

            db.session.add(
                Question(
                    topic_id=topic.id,
                    year=None,
                    marks=item["marks"],
                    qtype=item["qtype"],
                    question_text=item["question_text"],
                    options=item["options"],
                    answer=item["answer"],
                    explanation=item["explanation"],
                    verified=True,
                    source="sample",
                )
            )
            added += 1

        db.session.commit()
        if skipped_missing_topic:
            print(
                f"Warning: {skipped_missing_topic} question(s) skipped because subject/topic was missing. "
                "Run `python scripts/seed_syllabus.py` first."
            )
        print(f"Sample questions seed complete: {added} question(s) added.")
        return 0


if __name__ == "__main__":
    raise SystemExit(seed_sample_questions())
