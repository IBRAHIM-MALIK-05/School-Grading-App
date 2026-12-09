# School Grading Admin — School Office PC User Manual

## 1. Package Contents and Office PC Setup

School administrators use a separate web dashboard on an office PC rather than the Staff phone app. You do not need Flutter, Visual Studio, or a database server installed on the office computer—just Windows 10 or Windows 11, Microsoft Edge (or Chrome), and internet access.

### 1.1 Extracting SchoolGradingAdmin-web.zip

1. **Copy SchoolGradingAdmin-web.zip:** save the ZIP file onto the school office Windows PC.
2. **Extract the entire folder:** unzip all files together into a permanent folder such as C:\SchoolGradingAdmin\. Keep web\, Launch-SchoolGradingAdmin.ps1, Launch-SchoolGradingAdmin.bat, SchoolGradingAdmin.ico, Create-DesktopShortcut.ps1, and README_SCHOOL_PC.txt in the same folder.
3. **Create the Desktop shortcut:** right-click Create-DesktopShortcut.ps1 and choose Run with PowerShell (or run .\Create-DesktopShortcut.ps1 inside PowerShell). This puts a School Grading Admin shortcut on the PC Desktop.

> **Keep Package Files Together:** Do not copy only Launch-SchoolGradingAdmin.bat or the Desktop shortcut without web\ and Launch-SchoolGradingAdmin.ps1. Every launcher script looks for those files in the extracted folder.

### 1.2 Launching and Signing In

1. **Double-click School Grading Admin on the Desktop:** a local launcher starts in the background (127.0.0.1 on port 8765–8799) and opens the Admin Dashboard in its own Microsoft Edge window (or Chrome if Edge is missing).
2. **Check the login screen:** make sure the Admin Login badge is visible under School Grading System.
3. **Sign in as Admin:** enter your Admin Login ID and password, then click Login to Admin Dashboard. Teacher and VP accounts cannot log in here.

> **What Protects Admin Access:** Putting the shortcut on an office PC does not by itself restrict access to one computer. Access is controlled by your Admin login password and server-side role checks.

## 2. Navigating the Admin Dashboard

When the window is 900 px or wider, a dark-navy sidebar stays on the left with Users, Classes, Subjects, and Manage Students, plus Change Password and Logout at the bottom. On narrower windows, Users, Classes, and Subjects appear as top tabs, and Manage Students, Change Password, and Logout move into the top-left menu.

## 3. Managing User Accounts

Open Users to list active staff accounts, search by name, login ID, or class, and filter with the All, Teachers, and Principal / VP chips.

### 3.1 Creating or Editing a Staff Account

1. **Click Create account:** the button sits in the bottom-right corner of Users.
2. **Enter Account details:** type the person's Full name, an optional Contact email (used only when opening an email draft), and choose Teacher or Principal / VP.
3. **Optional — assign a Class Teacher:** for a teacher, pick an available class if they will serve as its Class Teacher.
4. **Optional — assign teaching subjects:** choose a subject and select the classes where that teacher teaches it.
5. **Click Create account to save:** a Credentials popup opens right away showing the new Login ID and one-time temporary password (follow Section 4.3 carefully before closing it).
6. **Edit duties later:** click the pencil icon on any user's row to update their name, contact email, Class Teacher role, or assigned subjects.

### 3.2 Removing an Account

Click the red trash icon on a user's row to remove them. Removing an account hides it from every list and blocks login, while keeping any marks that teacher already entered in the database. The dashboard will not remove a teacher who still leads a class or teaches subjects—reassign their class or subjects first. You also cannot delete your own Admin account.

## 4. Password Reset Requests, Identity Verification, and Temporary Passwords

### 4.1 Checking Pending Requests

When a teacher or VP taps Forgot password? on the mobile login screen, their request shows up in the Password reset requests box at the top of Users. Click Refresh to check for new requests. If a request was sent by mistake or should not be approved, click Reject and confirm; their current password keeps working.

### 4.2 Verifying Identity Before Resetting a Password

Always check who is asking before issuing a new temporary password. Both Reset password on a pending request card and the reset icon on a user's row open the Verify identity & reset password dialog:

1. **Check the account details:** confirm the full name, Login ID, and when the request was submitted.
2. **Verify the person offline:** confirm their identity in person, by phone using a known staff number, or against school records.
3. **Tick the confirmation box:** check 'I verified ... through school records or in person'. The red Reset password button stays disabled until this box is checked.
4. **Click Reset password:** their old password stops working immediately, and the one-time Credentials popup opens.

### 4.3 Sending the One-Time Temporary Password

After creating an account or approving a reset, the Account created / Password reset popup shows the Login ID and Temporary password. Follow these steps carefully before clicking Done:

- **Shown once only:** the server never saves plaintext passwords, so once you click Done this temporary password cannot be viewed again. If you close the popup before sharing it, you must run Reset password again.
- **Open email draft does not send email:** this system has no automatic email server. Clicking Open email draft only opens a blank email draft in your computer's mail program addressed to the saved Contact email. To keep passwords out of links, the draft body includes a placeholder reading: Temporary password: [paste from the Admin credentials dialog].
- **Paste, check, and press Send yourself:** click the copy icon next to the temporary password (or click Copy for the whole message), paste the temporary password into the opened email draft, check the recipient address and message text carefully, and press Send in your email program.
- **If no Contact email is saved:** the Open email draft button is hidden and an info notice appears. Use Copy (or the password copy button) and hand the temporary password to the verified staff member in person or through a trusted school channel.
- **User must change password at next login:** when the staff member signs in with the temporary password, the app requires them to choose a new password of their own before opening any dashboard.

## 5. Managing Classes, Subjects, Students, and Viewing Results

### 5.1 Classes Tab

Open Classes to search classes or teachers, add a class (New class), change details (Edit), view results (View Results), or delete a class. In Add / Edit Class, set the Class name (such as Class 10) and Section (such as A), pick a Class Teacher (each teacher can lead at most one class), and choose the subjects taught there along with each subject's teacher. Deleting a class hides it from the app while keeping historical marks in the database.

### 5.2 Subjects Tab

Open Subjects to click Add subject (name up to 50 characters, Maximum marks from 1 to 1000), rename or adjust max marks (Edit), or delete an unused subject. A subject taught in one or more classes cannot be deleted until you remove it from those classes.

### 5.3 Manage Students and View Results

Open Manage Students from the sidebar to add or delete students in any class. Deleting a student removes their marks and shows a brief removal notice to subject teachers. If you need to fix a student's name or roll number, delete the entry and add it again. Student changes are blocked while that class's results are published.

Click View Results on any class card in Classes to open the read-only Class Status screen and inspect any student's Result Card. As Admin, you can click Generate Review / Regenerate Review on a result card; printing PDFs and publishing results belong only to the Class Teacher.

## 6. Logout and Troubleshooting

### 6.1 Changing Password and Logging Out

Click Logout at the bottom of the left sidebar whenever you leave a shared office computer, and close the dedicated Admin browser window. Use Change Password in the sidebar to update the office Admin password periodically (at least 8 characters with letters and numbers).

### 6.2 Practical Troubleshooting

| Problem | Likely Cause | What to Do |
| --- | --- | --- |
| Double-clicking shortcut flashes a window and closes | Required files (web\ or Launch-SchoolGradingAdmin.ps1) are missing from the folder, or Edge/Chrome cannot launch. | Re-extract all files from SchoolGradingAdmin-web.zip into C:\SchoolGradingAdmin\ together and re-run Create-DesktopShortcut.ps1. |
| First login takes 20–30 seconds | The free Azure cloud server was idle and is waking up, or the cloud database is stopped. | Wait 20–30 seconds and try Login again. If errors continue after a minute, ask the system maintainer to check that Azure MySQL is running. |
| Message that local ports 8765–8799 are busy | Other programs or old launcher windows are using those local ports. | Close earlier Admin windows, or run Launch-SchoolGradingAdmin.ps1 -Port 9050 from PowerShell. |
| Open email draft fails or does nothing | No default email application is linked to mailto: links on Windows. | Click Copy (or the password copy button) in the Credentials popup and paste manually into webmail or share through a trusted school channel. |
| Cannot delete a teacher or subject | The teacher still leads a class or teaches a subject, or the subject is still assigned to a class. | Reassign the Class Teacher or remove the subject from the affected class(es) in Classes first, then delete. |
| Error signing in with a Teacher or VP Login ID | Teacher and VP accounts belong in the Android Staff app, not the Admin Dashboard. | Sign in here with an Admin Login ID only; direct Teachers and the VP to School Grading Staff. |
