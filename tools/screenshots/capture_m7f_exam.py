"""Screenshots of the Active Exam Name (one school-wide exam label set by the Principal / VP).

  m7f_01  VP: "Active Exam & Result Date" card with the exam list open
  m7f_02  VP: renaming the exam asks first (marks already exist, they are relabelled)
  m7f_03  Teacher Usman: Result Date banner with the exam + Marks Entry with "Exam: ..."
  m7f_04  Class Teacher Maryam: result card with "PRE-BOARD EXAMS - RESULT CARD"
  m7f_05  The printable PDF the app makes for that card (opened in the browser's PDF viewer)
New files only: m7f_*.png (existing screenshots are never overwritten).

Needs: the API with clean demo data and a web build pointed at it. Defaults: the API on
http://localhost:5080/api and the build served on http://127.0.0.1:8766/
    tools\\.venv\\Scripts\\python -I tools\\screenshots\\capture_m7f_exam.py [--app URL] [--api URL]
The script sets the Result Date (5 days ahead) and the exam "Pre-Board Exams"; reset the
data afterwards (the VP can set the exam back to "Final Term" and clear the Result Date).
"""

import argparse
import base64
import datetime as dt
import json
import sys
import tempfile
import urllib.request
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).parent))
from flutter_driver import PHONE, FlutterApp  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs" / "screenshots"
WORK = Path(tempfile.gettempdir()) / "m7f_capture"  # error shots + the captured PDF (not in docs/)

parser = argparse.ArgumentParser()
parser.add_argument("--app", default="http://127.0.0.1:8766/")
parser.add_argument("--api", default="http://localhost:5080/api")
ARGS = parser.parse_args()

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
    if not name.startswith("m7f_") or path.exists():
        raise RuntimeError(f"refusing to overwrite / misname {name}")
    return path


class SafeApp(FlutterApp):
    """Saves only new m7f_* files."""

    def shot(self, name: str):
        target(name)
        self.page.mouse.move(200, 30)  # park the mouse so no hover tooltip shows
        self.pause(600)
        super().shot(name)

    def shot_to(self, path: Path):
        self.page.mouse.move(200, 30)
        self.pause(600)
        self.page.screenshot(path=str(path))


def api(method, path, body=None, token=None):
    req = urllib.request.Request(ARGS.api + path, method=method,
                                 data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read() or b"null")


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


# ---------------------------------------------------------------- 1) Principal / VP
def vp_scenario(app: SafeApp):
    login(app, "vp@school.com", "Active Exam & Result Date")
    app.wait_text("Final Term")
    app.tap("Final Term")  # the exam list
    app.wait_text("Pre-Board Exams")
    app.shot("m7f_01_vp_exam_selector.png")

    app.tap("Pre-Board Exams", last=True)
    app.pause(500)
    app.tap("Save exam name")
    app.wait_text("Rename the active exam?")
    app.shot("m7f_02_vp_rename_confirmation.png")
    app.tap("Rename exam")
    app.wait_text("Saved. The active exam is now")


# ---------------------------------------------------------------- 2) Subject teacher Usman
def teacher_scenario(app: SafeApp):
    login(app, "usman@school.com", "Pre-Board Exams")
    close_message_if_shown(app)
    app.wait_text("Pre-Board Exams • Result Date:")
    left = WORK / "teacher_dashboard.png"
    app.shot_to(left)

    app.tap("Class 8 - B")  # Physics 8-B
    app.wait_text("Exam: Pre-Board Exams", timeout=30000)
    right = WORK / "teacher_marks_entry.png"
    app.shot_to(right)

    # two phone screens side by side, with a gap
    a, b = Image.open(left), Image.open(right)
    gap = 40
    both = Image.new("RGB", (a.width + gap + b.width, max(a.height, b.height)), (226, 232, 240))
    both.paste(a, (0, 0))
    both.paste(b, (a.width + gap, 0))
    path = target("m7f_03_teacher_banner_and_marks_entry.png")
    both.save(path)
    print("saved", path.name)


# ---------------------------------------------------------------- 3) Class Teacher Maryam (9-A)
def class_teacher_scenario(app: SafeApp):
    login(app, "maryam@school.com", "Pre-Board Exams")
    close_message_if_shown(app)
    app.tap("Open my class")
    app.wait_text("2. Result cards")
    app.scroll(650)
    app.tap("View / Print Result Card")
    app.wait_text("PRE-BOARD EXAMS - RESULT CARD")
    app.shot("m7f_04_report_card_exam_title.png")

    app.tap("Print / Save PDF")
    app.page.wait_for_function("() => window.__pdfs.length > 0", timeout=30000)
    data = app.page.evaluate("""async () => {
        const bytes = new Uint8Array(await window.__pdfs[window.__pdfs.length - 1].arrayBuffer());
        let s = '';
        for (const x of bytes) s += String.fromCharCode(x);
        return btoa(s);
    }""")
    (WORK / "result_card_pre_board.pdf").write_bytes(base64.b64decode(data))


# ---------------------------------------------------------------- 4) the PDF itself
def pdf_shot():
    pdf = WORK / "result_card_pre_board.pdf"
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge", headless=True)
        page = browser.new_page(viewport={"width": 900, "height": 1100})
        page.goto(pdf.as_uri())
        page.wait_for_timeout(4000)
        path = target("m7f_05_printable_pdf.png")
        page.screenshot(path=str(path))
        print("saved", path.name)
        browser.close()


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    for name in ["m7f_01_vp_exam_selector.png", "m7f_02_vp_rename_confirmation.png",
                 "m7f_03_teacher_banner_and_marks_entry.png", "m7f_04_report_card_exam_title.png",
                 "m7f_05_printable_pdf.png"]:
        target(name)  # stop before anything is changed if one already exists

    vp = api("POST", "/auth/login", {"loginId": "vp@school.com", "password": "123"})["token"]
    current = api("GET", "/settings/result-date", token=vp)
    today = dt.date.fromisoformat(current["today"])
    # expectedResultDate = the date now (null = not set): the API refuses a save made from an old view
    api("PUT", "/settings/result-date", {"resultDate": (today + dt.timedelta(days=5)).isoformat(),
                                         "expectedResultDate": current["resultDate"]}, token=vp)

    session(vp_scenario)
    session(teacher_scenario)
    session(class_teacher_scenario)
    pdf_shot()
    print("PDF kept in", WORK)


if __name__ == "__main__":
    main()
