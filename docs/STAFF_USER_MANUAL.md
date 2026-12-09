# School Grading Staff — User Manual

## 1. Purpose and Staff Roles

Teachers, class teachers, and the Principal or Vice Principal (VP) use the School Grading Staff Android app to record marks, track class progress, receive marks reminders, and prepare result cards. School administrators do not sign into this phone app; they manage user accounts, classes, and subjects in the separate Admin Dashboard on a school office PC.

| Role | What You Can Do in the App | What Is Restricted |
| --- | --- | --- |
| Subject Teacher | Enter draft marks, save progress, review and submit final marks, and read reminders and deadline alerts. | Cannot add or delete students, notify other teachers, print PDFs, or publish results. |
| Class Teacher | Do all Subject Teacher work for your own subjects, plus open My Class, tap Notify for pending subjects, see when reminders are read, add or delete students in your own class, generate result-card reviews, print or save completed result cards as PDFs, and publish or unpublish results. | Class management applies only to the class assigned to you. |
| Principal / VP | View school-wide counts and inspect any class and result card (read-only), generate or regenerate Performance Reviews, change the active exam name, and set, change, or clear the Result Date. | Cannot enter marks, send teacher reminders, print PDFs, or publish results. |

## 2. Installing the App, Signing In, and Appearance

### 2.1 Installing on Android

The release Android App Bundle (SchoolGradingStaff-v1.0.0+1-release-signed.aab) is signed and prepared for the supervising professor to upload to Google Play, so the app is not yet on the Play Store. Once it is published there, install School Grading Staff from Google Play (or use a school-provided test APK during campus testing). Your phone needs Android 7.0 or newer and internet access.

### 2.2 Signing In and First-Time Password Change

1. **Open School Grading Staff:** make sure the badge below the title says Teacher / Vice Principal Login.
2. **Enter your Login ID and password:** use the Login ID and password provided by the school Administrator. You cannot create your own account inside the app.
3. **Optional — choose Appearance:** tap the Appearance icon at the top right to pick System, Light, or Dark mode.
4. **Optional — read Privacy Policy:** tap Privacy Policy below the Login button to view a summary of what school and device data the app uses or to open the full public Privacy Policy page.
5. **Tap Login:** if you are using a temporary password created or reset by the Administrator, the Change Password screen opens immediately with no Back button.
6. **Set your own password:** enter the temporary password, enter a new password (at least 8 characters with at least one letter and one number), type it again to confirm, and tap Save new password.

### 2.3 Requesting a Password Reset

1. **Tap Forgot password?:** this button sits under the Password box on the login screen.
2. **Enter your Login ID:** type your Login ID in the Reset password box and tap Send request.
3. **Wait for the Administrator:** the request appears on the school office Admin Dashboard. Once the Administrator confirms your identity in person or through school records, they create a one-time temporary password and share it with you through a trusted school channel.

> **Login IDs Stay Fixed:** Your Login ID connects your account to your classes and marks in the database. Even if your name changes or your password is reset, your Login ID never changes.

### 2.4 Side Menu and Logging Out

Tap the menu button (three lines) in the top-left corner of your home screen to open the side drawer. Teachers see My Subjects (the VP sees School Overview), Appearance (System, Light, or Dark saved on the phone), Change Password, Privacy Policy, and Logout. Class Teachers also see My Class and Manage Students. On a shared phone, always tap Logout before handing the device over. Logging out clears the app's local alerts and attempts to unregister the phone from push alerts; if the phone is offline during logout, server removal may fail and a generic push alert can still arrive until the token is unregistered or another account signs in on that phone.

## 3. Teacher Dashboard, Marks Entry, and Submission

### 3.1 Reading Your Dashboard

Teachers open on My teaching subjects (shortened on very narrow phones). A banner at the top shows the active exam name and the Result Date if the Principal or VP has set one, along with how many days remain. Once every subject assigned to you is final-submitted, that banner turns green.

If you lead a class, a Class Teacher card appears above your subjects with an Open my class button. Below it, your subjects are grouped by subject name and class, each with a status chip: Not started, Saved draft, or Final submitted.

### 3.2 Entering, Saving, and Submitting Marks

1. **Tap a class card:** open Marks Entry for one subject and class. Check the Exam chip, student count, and Max marks at the top.
2. **Type each student's mark:** enter whole numbers from 0 up to the subject's Max marks. As soon as you edit a box, the status changes to Unsaved changes.
3. **Save unfinished work with Save Progress:** this saves your entered numbers as a Saved draft so you can return later. Draft marks are not treated as final submitted marks.
4. **Review before final submission:** once every student in the class has a valid mark, tap Review & Submit Marks to check the full list on a read-only summary screen.
5. **Confirm submission:** tap Confirm & Final Submit. The status turns to Final submitted, your Class Teacher sees the subject under Submitted, and any unread marks reminders for that section are marked read automatically.

If a Class Teacher or Administrator removed a student from the class earlier, a notice at the top of Marks Entry tells you who was removed so you know why that student is missing. If you tap Back while Unsaved changes is shown, the app asks you to pick Stay or Discard so typed marks are not lost.

## 4. Notifications and Pop-up Alerts

Tap the Notification Bell in the top bar (a red number shows unread messages) to open Notifications. On Android 13 and newer phones, the app asks for notification permission after you sign in; if pop-up alerts are still turned off, a card at the top of Notifications lets you tap Enable Pop-up Alerts. Turning pop-ups on is optional—if you decline, every message still arrives inside the Notifications inbox.

- **Class Teacher reminders (Class Teacher badge):** sent by a Class Teacher when your marks for a subject are still pending. Any optional note they typed appears inside a highlighted Note box.
- **Seven-day reminder (Result Date badge):** sent automatically when 7 days remain before the Result Date and you still have unsubmitted marks.
- **Urgent reminder (URGENT badge):** red alert sent automatically when 2 days or fewer remain before the Result Date and marks are still unsubmitted. (Older 6-to-3-day daily reminders were retired in this version.)
- **Read receipts (Marked read badge):** shown to a Class Teacher after a subject teacher marks their reminder as read.

Tap Mark as read on one card, tap Mark all read in the top bar (shown as a double-tick icon on narrow screens), or tap Open marks / My class to jump straight to that screen.

## 5. Managing Your Class (Class Teachers Only)

### 5.1 Class Progress, Reminders, and Read Status

Open My Class from your dashboard card or the side menu. The top card shows whether your class is Pending or Ready, how many subjects are submitted, how many student result cards are ready, and the last refresh time.

1. **Check Needs action subjects:** unsubmitted subjects appear at the top above Submitted subjects.
2. **Send a reminder:** tap Notify beside a pending subject, type an optional short note, and tap Send. To avoid duplicate alerts, the app blocks sending another reminder for the same subject for 60 minutes while the first one is still unread.
3. **Check if it was read:** under a notified subject, the app shows Waiting to be marked read until the teacher reads or submits it, and then shows when it was read.

### 5.2 Adding or Deleting Students

Open Manage Students from the side menu to add or remove students in your own class. Tap Add student, enter Student name and Roll number, and save. If you mistype a name or roll number, delete that entry and add the student again—deleting a student also removes their marks and notifies subject teachers on their Marks Entry screen. Student changes are locked once results are published.

### 5.3 Result Cards, Performance Reviews, Printing PDFs, and Publishing

Further down on My Class, students are listed under Waiting (missing at least one submitted subject) and Ready (all subjects submitted). Tap View / Print Result Card (or View incomplete card for a waiting student) to open Result Card.

1. **Check marks and totals:** complete cards list every subject's maximum and obtained marks, overall total, percentage, and grade (A+ 80%+, A 70%–79.9%, B 60%–69.9%, C 50%–59.9%, D 40%–49.9%, F below 40%). Waiting cards stay marked incomplete without a total grade.
2. **Generate or update the Performance Review:** tap Generate Review (or Regenerate Review). Complete cards get a three-sentence summary; incomplete or draft cards get an early draft notice without a percentage or grade. If marks, subjects, or the exam name change later, the old review clears automatically.
3. **Print or save a PDF:** only you, as Class Teacher of that class, have the Print / Save PDF button, and it unlocks only when every subject is entered and submitted. Before printing, the app reloads the card; if marks, the exam name, or the Result Date changed while it was open, it asks you to confirm before opening the PDF dialog.
4. **Publish or unpublish results:** when every subject is submitted, tap Publish results at the bottom of My Class to lock marks and student edits. If a correction is needed later, tap Unpublish results (unlock marks).

## 6. Principal / Vice Principal Overview

The Principal / VP account opens on Principal / VP Overview (labeled VP Overview on narrow phones so the full title stays readable). The top card controls the Active Exam & Result Date, followed by four school totals (Sections, Students, Teachers, Cards Ready) and a list of every class.

### 6.1 Changing the Active Exam Name or Result Date

- **Active exam name:** pick an exam from the Exam dropdown (such as Final Term, Mid-Term, or Pre-Board Exams) or select Custom... (up to 100 characters), then tap Save exam name. Because one exam label applies to all current marks and result cards, the app asks you to confirm before renaming if marks or published results already exist. Saving the exam name leaves the Result Date untouched.
- **Result Date:** tap Set / Change Result Date to choose today or a future date on the calendar (past dates are not allowed), or tap Clear to remove it. Teachers with unsubmitted marks receive automatic reminders 7 days before and during the final 2–0 days.

### 6.2 Viewing Classes and Result Cards

Tap any class card to open Class Status (read-only). You can inspect subject readiness, tap View Result Card on any student, and tap Generate Review / Regenerate Review. Printing PDFs and publishing results remain with the Class Teacher.

## 7. Handling Pending Screens, Failed Saves, and Conflicts

| What You See on Screen | Why It Happened | What to Do Next |
| --- | --- | --- |
| Class or student status shows Pending | At least one subject in that class has not been final-submitted yet (either Not started or Saved draft). | Wait for the subject teacher to submit final marks, or tap Notify next to that subject if you are the Class Teacher. |
| First login or button tap takes 20–30 seconds | The free Azure cloud server goes idle between sessions and needs ~20–30 seconds to wake up on the first request. | Wait a few seconds without closing the app; the next screen opens normally once awake. |
| Save failed or network error message | The server could not be reached or rejected the save. Your typed numbers stay inside the boxes on screen. | Check your internet connection and tap Save Progress or Review & Submit Marks again. |
| Marks not saved popup (class was published) | The Class Teacher published that class while you were entering marks, so your unsaved edits were not applied. | Read or tap Copy list on the popup to keep a note of your numbers, then ask the Class Teacher to unpublish the class before submitting again. |
| Warning that the active exam name changed | The Principal or VP renamed the active exam while your Marks Entry or Review screen was open, so nothing was submitted. | Check the updated exam name shown at the top. Your typed marks are still on screen; tap Confirm & Final Submit again if they match the new exam. |
| Result Date or exam name conflict on VP screen | Another VP device or tab changed the Result Date or exam name after your screen loaded it. | Read the refreshed current value shown on the card, then apply your update again if still needed. |
| Performance Review did not save because inputs changed | A teacher edited marks or the VP renamed the exam while the review was being generated. | Wait for the card to reload cleanly, then tap Generate Review once updates finish. |
