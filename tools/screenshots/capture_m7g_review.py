"""Screenshots of the Performance Review on the result card.

  m7g_01  Class Teacher Maryam: Saad's result card with a saved review and the "AI Review" badge
  m7g_02  The same card while the review is being written again ("Writing review...", button disabled)
  m7g_03  A student added through the app (a real record): always the "Automated Summary", provisional
  m7g_04  The printable PDF with the "Performance Remarks" section (opened in the browser's PDF viewer)
New files only: m7g_*.png (existing screenshots are never overwritten).

Needs: the API with FRESH synthetic demo data and a web build pointed at it. Defaults: the API on
http://localhost:5080/api and the build served on http://127.0.0.1:8766/
    tools\\.venv\\Scripts\\python -I tools\\screenshots\\capture_m7g_review.py [--app URL] [--api URL]
For the "AI Review" badge the API must have external AI calls switched on (Ai:ExternalEnabled +
Ai:ApiKey, server side only) - only the seeded synthetic demo students are ever sent to the AI
service. The script refuses to save m7g_01 unless the API really answered with source "ai".
It adds a student to Class 9 - A (with two draft marks): reset the data afterwards.
"""

import argparse
import base64
import json
import sys
import tempfile
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).parent))
from flutter_driver import PHONE, FlutterApp  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs" / "screenshots"
WORK = Path(tempfile.gettempdir()) / "m7g_capture"  # error shots + the captured PDF (not in docs/)
NAMES = ["m7g_01_review_ai_badge.png", "m7g_02_review_regenerating.png",
         "m7g_03_review_automated_summary_real_student.png", "m7g_04_pdf_performance_remarks.png"]

parser = argparse.ArgumentParser()
parser.add_argument("--app", default="http://127.0.0.1:8766/")
parser.add_argument("--api", default="http://localhost:5080/api")
parser.add_argument("--out", default=str(OUT), help="folder for the screenshots (a trial run can use a temp folder)")
ARGS = parser.parse_args()
OUT = Path(ARGS.out)

# Keep every PDF the app creates (the printing package hands it to the browser as a Blob)
# and do not open the print dialog.
CAPTURE_PDF = """(() => {
  const original = URL.createObjectURL;
  window.__pdfs = [];
  URL.createObjectURL = function (blob) {
    try { if (blob && blob.type === 'application/pdf') window.__pdfs.push(blob); } catch (e) {}
    return original.apply(this, arguments);
  };
  window.print = function () {};
})();"""


def target(name: str) -> Path:
    path = OUT / name
    if not name.startswith("m7g_") or path.exists():
        raise RuntimeError(f"refusing to overwrite / misname {name}")
    return path


class SafeApp(FlutterApp):
    """Saves only new m7g_* files."""

    def shot(self, name: str):
        target(name)
        self.page.mouse.move(380, 830)  # park the mouse so no hover tooltip shows
        self.pause(600)
        super().shot(name)

    def to_review(self):
        """The review box is at the end of the result card: scroll to the end."""
        self.scroll(3000)
        self.pause(400)


def api(method, path, body=None, token=None):
    req = urllib.request.Request(ARGS.api + path, method=method,
                                 data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=90) as r:
        return json.loads(r.read() or b"null")


def token(login_id: str) -> str:
    return api("POST", "/auth/login", {"loginId": login_id, "password": "123"})["token"]


def login(app: FlutterApp, login_id: str, wait_for: str):
    app.wait_text("School Grading System")
    app.type_into("Login ID", login_id)
    app.type_into("Password", "123")
    app.tap("Login", last=False)
    app.wait_text(wait_for, timeout=60000)


def close_message_if_shown(app: FlutterApp):
    app.pause(1500)
    if app.page.locator("flt-semantics[role='button']").filter(has_text="Close").count():
        app.tap_label("Close")
        app.pause(600)


def open_card(app: SafeApp, button: str, last: bool):
    app.tap("Open my class")
    app.wait_text("2. Result cards")
    app.scroll(650)
    app.pause(500)
    if last:
        # scroll until the list stops moving (its last card is then on screen)
        before = None
        for _ in range(15):
            app.scroll(800)
            now = app.page.evaluate("() => document.querySelector('flt-semantics-host').textContent")
            if now == before:
                break
            before = now
        app.pause(500)
    app.tap(button, last=last)
    app.wait_text("Performance Review", timeout=30000)


def session(scenario):
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(viewport=PHONE, device_scale_factor=2)
        context.add_init_script(CAPTURE_PDF)
        page = context.new_page()
        app = SafeApp(page, OUT)
        app.open(ARGS.app)
        try:
            scenario(app)
        except Exception:
            page.screenshot(path=str(WORK / "_error_state.png"))
            raise
        finally:
            browser.close()


# ---------------------------------------------------------------- 1) Saad (demo student): AI review
def ai_review_scenario(app: SafeApp):
    login(app, "maryam@school.com", "Open my class")
    close_message_if_shown(app)
    open_card(app, "View / Print Result Card", last=False)  # Saad, roll 01
    app.wait_text("Generate Review")
    app.to_review()
    app.tap("Generate Review")
    app.wait_text("Performance review saved", timeout=60000)
    if "AI Review" not in app.page.evaluate("() => document.querySelector('flt-semantics-host').textContent"):
        raise RuntimeError("the API did not answer with an AI review (external AI off or unavailable)")
    app.wait_gone("Performance review saved", timeout=15000)
    app.to_review()
    app.shot(NAMES[0])

    # 2) regenerate: hold the request so the "Writing review..." state can be seen
    held = []
    app.page.route("**/api/students/*/ai-review", lambda route: held.append(route))
    app.tap("Regenerate Review")
    app.wait_text("Writing review...")
    app.pause(400)
    app.shot(NAMES[1])
    while not held:
        app.pause(100)
    held[0].continue_()
    app.wait_text("Performance review saved", timeout=60000)
    app.page.unroute("**/api/students/*/ai-review")
    app.wait_gone("Performance review saved", timeout=15000)

    # 4) the printable PDF of this card
    app.scroll(-3000)
    app.tap("Print / Save PDF")
    app.page.wait_for_function("() => window.__pdfs.length > 0", timeout=30000)
    data = app.page.evaluate("""async () => {
        const bytes = new Uint8Array(await window.__pdfs[window.__pdfs.length - 1].arrayBuffer());
        let s = '';
        for (const x of bytes) s += String.fromCharCode(x);
        return btoa(s);
    }""")
    (WORK / "result_card_with_review.pdf").write_bytes(base64.b64decode(data))


# ---------------------------------------------------------------- 3) a real (non-demo) student
def real_student_scenario(app: SafeApp):
    login(app, "maryam@school.com", "Open my class")
    close_message_if_shown(app)
    open_card(app, "View incomplete card", last=True)  # the new student, roll 06
    app.wait_text("Hamza Tariq")
    app.to_review()
    app.tap("Generate Review")
    app.wait_text("Performance review saved", timeout=60000)
    app.wait_text("Automated Summary")
    app.wait_gone("Performance review saved", timeout=15000)
    app.to_review()
    app.shot(NAMES[2])


def pdf_shot():
    pdf = WORK / "result_card_with_review.pdf"
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge", headless=True)
        page = browser.new_page(viewport={"width": 900, "height": 1100})
        page.goto(pdf.as_uri())
        page.wait_for_timeout(4000)
        path = target(NAMES[3])
        page.screenshot(path=str(path))
        print("saved", path.name)
        browser.close()


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    for name in NAMES:
        target(name)  # stop before anything is changed if one already exists

    # the data must be the fresh synthetic demo seed: Saad has no review yet
    maryam = token("maryam@school.com")
    card = api("GET", "/students/11/report-card", token=maryam)
    if card.get("aiReview") is not None or card.get("studentName") != "Saad":
        raise RuntimeError("expected the fresh demo data (Saad without a review)")

    session(ai_review_scenario)

    # a student added through the app is a REAL record (is_demo = 0): two draft marks
    admin = token("admin@school.com")
    new = api("POST", "/classes/3/students", {"fullName": "Hamza Tariq", "rollNo": "06"}, token=admin)
    api("PUT", "/assignments/11/marks", {"submit": False, "marks": [{"studentId": new["id"], "obtained": 81}]},
        token=token("ahsan@school.com"))  # English 9-A
    api("PUT", "/assignments/12/marks", {"submit": False, "marks": [{"studentId": new["id"], "obtained": 76}]},
        token=maryam)  # Maths 9-A
    session(real_student_scenario)

    pdf_shot()
    print("PDF kept in", WORK)


if __name__ == "__main__":
    main()
