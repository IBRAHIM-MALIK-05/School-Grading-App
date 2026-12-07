"""Exam rename vs. final marks submission: a DETERMINISTIC concurrency test.

The API checks the exam name of a final submission inside the same database transaction as
the marks write, under a row lock on school_settings that the VP's rename also takes
(PUT /api/assignments/{id}/marks and PUT /api/settings/exam-name). This test forces both
orderings with row locks held by the test itself, so the outcome never depends on timing:

  A) VP rename wins first:   the test locks the teaching assignment row, so the teacher's
     submission (for "Final Term") waits BEFORE its exam check. The VP renames the exam to
     "Pre-Board Exams" (answered at once). The lock is released: the submission sees the new
     name -> 409 "examChanged", and the database shows that NOTHING was written.

  B) Marks submission wins first:   the test locks one marks row, so the submission waits
     AFTER its exam check (it now holds the school_settings lock). The VP's rename is sent and
     has to wait for that lock (seen in information_schema.INNODB_TRX + a NOWAIT probe). The
     lock is released: the marks are committed for "Final Term" (200), then the rename (200).

  C) An older app that leaves out the exam name: its final submit is refused (400), nothing
     is written. Its Save Progress still works.

Waiting is done by watching the database (a request is "waiting" when its transaction is in
LOCK WAIT), never by sleeping a fixed time.

It needs the API running against a THROWAWAY database whose name starts with zz_ (it changes
data there; any other name is refused), with the seed users (usman@school.com, vp@school.com,
password 123). Example:
    dotnet ef database update --connection "server=127.0.0.1;port=3306;database=zz_exam_race;user=root;password=;"
    (run the API on http://localhost:5099 with that connection string)
    python exam_rename_race_test.py --db zz_exam_race --api http://localhost:5099/api
Needs: pip install pymysql
"""
import argparse
import json
import sys
import threading
import time
import urllib.error
import urllib.request

import pymysql

ap = argparse.ArgumentParser()
ap.add_argument("--api", default="http://localhost:5099/api")
ap.add_argument("--db", required=True, help="throwaway database, name must start with zz_")
ap.add_argument("--host", default="127.0.0.1")
ap.add_argument("--port", type=int, default=3306)
ap.add_argument("--user", default="root")
ap.add_argument("--password", default="")
args = ap.parse_args()
if not args.db.startswith("zz_"):
    sys.exit("Refusing to run: the database name must start with zz_ (this test changes its data).")

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok)))
    print(("  ok   " if ok else "  FAIL ") + name + (f"   [{detail}]" if detail != "" else ""), flush=True)


def connect(autocommit=True):
    return pymysql.connect(host=args.host, port=args.port, user=args.user, password=args.password,
                           database=args.db, autocommit=autocommit)


_monitor = None


def q(sql, params=None):
    """Reads / small changes on ONE long-lived autocommit connection (opening a new connection
    for every poll would flood the server and slow down the API's own connections)."""
    global _monitor
    if _monitor is None:
        _monitor = connect()
    with _monitor.cursor() as cur:
        cur.execute(sql, params)
        return cur.fetchall()


def call(method, path, body=None, token=None):
    """-> (status, json answer). Never raises for an HTTP error status."""
    req = urllib.request.Request(args.api + path, method=method,
                                 data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"null")


class Request(threading.Thread):
    """An API call running in the background (so the test can hold locks meanwhile)."""

    def __init__(self, method, path, body, token):
        super().__init__(daemon=True)
        self.args, self.status, self.answer = (method, path, body, token), None, None

    def run(self):
        self.status, self.answer = call(*self.args)


def lock_waits():
    """Transactions waiting for a row lock: [(thread id, the statement)]"""
    return [(r[0], r[1] or "") for r in
            q("SELECT trx_mysql_thread_id, trx_query FROM information_schema.INNODB_TRX WHERE trx_state = 'LOCK WAIT'")]


def wait_until(condition, what, timeout=30):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        value = condition()
        if value:
            return value
        # Polling the database for the condition (not a fixed wait). Not faster than this:
        # InnoDB refreshes information_schema.INNODB_TRX only when it was not read for 100 ms.
        time.sleep(0.25)
    raise SystemExit(f"Timed out waiting for: {what}")


# ---------------------------------------------------------------- the data used
st, login = call("POST", "/auth/login", {"loginId": "usman@school.com", "password": "123"})
teacher = login["token"]
st, login = call("POST", "/auth/login", {"loginId": "vp@school.com", "password": "123"})
vp = login["token"]
st, mine = call("GET", "/assignments/mine", token=teacher)
physics9a = next(a for a in mine if a["className"] == "Class 9 - A")
AID, SUBJECT = physics9a["id"], physics9a["subjectId"]
st, start = call("GET", f"/assignments/{AID}/marks", token=teacher)
BASELINE = {r["studentId"]: r["obtained"] for r in start["rows"]}
STUDENTS = sorted(BASELINE)
FIRST = STUDENTS[0]
# Values no student has now (and not 0): a written mark can never be mistaken for an old one
A_VALUE, B_VALUE, C_VALUE, D_VALUE = [v for v in range(physics9a["maxMarks"], 0, -1) if v not in BASELINE.values()][:4]
print(f"Teacher Usman, Physics 9-A (assignment {AID}), {len(STUDENTS)} students, database {args.db}")
print(f"marks at the start: {[BASELINE[s] for s in STUDENTS]}; submitted values A={A_VALUE} B={B_VALUE} C={C_VALUE} D={D_VALUE}")


def reset():
    """Every scenario starts the same: exam "Final Term", baseline marks, NOT submitted."""
    q("UPDATE school_settings SET exam_name = 'Final Term' WHERE Id = 1")
    q("UPDATE teaching_assignments SET SubmittedAt = NULL WHERE Id = %s", (AID,))
    for sid, obtained in BASELINE.items():
        q("UPDATE marks SET Obtained = %s WHERE StudentId = %s AND SubjectId = %s", (obtained, sid, SUBJECT))


def db_state():
    marks = dict(q("SELECT StudentId, Obtained FROM marks WHERE SubjectId = %s AND StudentId IN %s",
                   (SUBJECT, tuple(STUDENTS))))
    submitted = q("SELECT SubmittedAt FROM teaching_assignments WHERE Id = %s", (AID,))[0][0]
    exam = q("SELECT exam_name FROM school_settings WHERE Id = 1")[0][0]
    return marks, submitted, exam


def new_marks(value):
    return {sid: value for sid in STUDENTS}


def submit_body(marks, exam):
    body = {"submit": True, "marks": [{"studentId": s, "obtained": m} for s, m in marks.items()]}
    if exam is not None:
        body["examName"] = exam
    return body


# ================================================================ A) the VP's rename wins first
print("A) VP rename wins first (the submission waits BEFORE its exam check)")
reset()
holder = connect(autocommit=False)
try:
    with holder.cursor() as cur:
        cur.execute("SELECT Id FROM teaching_assignments WHERE Id = %s FOR UPDATE", (AID,))
    submission = Request("PUT", f"/assignments/{AID}/marks", submit_body(new_marks(A_VALUE), "Final Term"), teacher)
    submission.start()
    waiting = wait_until(lambda: [w for w in lock_waits() if "teaching_assignments" in w[1]],
                         "the submission to wait for the teaching assignment row")
    check("the submission is waiting before its exam check", submission.is_alive() and len(waiting) == 1)

    st, renamed = call("PUT", "/settings/exam-name", {"examName": "Pre-Board Exams", "expectedExamName": "Final Term"}, token=vp)
    check("the VP's rename is answered at once (200) while the submission still waits",
          st == 200 and renamed["examName"] == "Pre-Board Exams" and submission.is_alive(), st)
    check("DB: the exam is renamed", db_state()[2] == "Pre-Board Exams")
finally:
    holder.rollback()  # release: the submission goes on
    holder.close()
submission.join(120)
check("the submission is refused with 409", submission.status == 409, submission.status)
check("409 answer: code examChanged + the current exam name",
      submission.answer.get("code") == "examChanged" and submission.answer.get("examName") == "Pre-Board Exams",
      submission.answer)
check("409 answer: says nothing was saved", "Nothing was saved or submitted" in submission.answer.get("message", ""))
marks, submitted, exam = db_state()
check("DB: NO mark was written (all marks as before)", marks == BASELINE, marks)
check("DB: not submitted", submitted is None, submitted)
check("DB: the exam stays Pre-Board Exams", exam == "Pre-Board Exams", exam)

# ================================================================ B) the marks submission wins first
print("B) marks submission wins first (the rename waits for it)")
reset()
holder = connect(autocommit=False)
rename = None
try:
    with holder.cursor() as cur:
        cur.execute("SELECT Id FROM marks WHERE StudentId = %s AND SubjectId = %s FOR UPDATE", (FIRST, SUBJECT))
    submission = Request("PUT", f"/assignments/{AID}/marks", submit_body(new_marks(B_VALUE), "Final Term"), teacher)
    submission.start()
    wait_until(lambda: [w for w in lock_waits() if "marks" in w[1]],
               "the submission to wait while writing the marks")
    check("the submission passed its exam check and waits while writing", submission.is_alive())

    # the submission holds the school_settings lock now
    probe = connect(autocommit=False)
    try:
        with probe.cursor() as cur:
            cur.execute("SELECT exam_name FROM school_settings WHERE Id = 1 FOR UPDATE NOWAIT")
        locked = False
    except pymysql.err.OperationalError as e:
        locked = e.args[0] in (1205, 3572)  # MariaDB / MySQL "could not lock right now"
    finally:
        probe.rollback()
        probe.close()
    check("the school_settings row is locked by the submission (NOWAIT probe refused)", locked)

    rename = Request("PUT", "/settings/exam-name", {"examName": "Pre-Board Exams", "expectedExamName": "Final Term"}, vp)
    rename.start()
    wait_until(lambda: [w for w in lock_waits() if "school_settings" in w[1]],
               "the VP's rename to wait for the school_settings row")
    check("the VP's rename waits (both requests still running)", rename.is_alive() and submission.is_alive())
    check("DB: the exam is still Final Term while the submission is unfinished", db_state()[2] == "Final Term")
finally:
    holder.rollback()  # release: the submission commits, then the rename runs
    holder.close()
submission.join(120)
if rename:
    rename.join(120)
check("the submission succeeds (200 Marks submitted.)",
      submission.status == 200 and submission.answer.get("message") == "Marks submitted.", submission.answer)
check("the rename then succeeds (200)", rename.status == 200 and rename.answer["examName"] == "Pre-Board Exams",
      rename.status)
marks, submitted, exam = db_state()
check(f"DB: every mark written ({B_VALUE})", marks == new_marks(B_VALUE), marks)
check("DB: submitted", submitted is not None, submitted)
check("DB: renamed afterwards", exam == "Pre-Board Exams", exam)

# ================================================================ C) an older app without the exam name
print("C) older app: final submit without an exam name")
reset()
st, answer = call("PUT", f"/assignments/{AID}/marks", submit_body(new_marks(C_VALUE), None), token=teacher)
check("refused with 400 + asks to update the app",
      st == 400 and "update the app" in answer.get("message", ""), (st, answer))
marks, submitted, exam = db_state()
check("DB: NO mark written, not submitted", marks == BASELINE and submitted is None, (marks, submitted))
body = submit_body(new_marks(D_VALUE), None)
body["submit"] = False
st, answer = call("PUT", f"/assignments/{AID}/marks", body, token=teacher)
check("its Save Progress still works (200, no exam name needed)", st == 200 and db_state()[0] == new_marks(D_VALUE), st)

reset()  # leave it as it was
failed = [n for n, ok in results if not ok]
print(f"{len(results) - len(failed)}/{len(results)} checks passed" + (f"; FAILED: {failed}" if failed else ""))
sys.exit(1 if failed else 0)
