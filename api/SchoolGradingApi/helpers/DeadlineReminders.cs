using Microsoft.EntityFrameworkCore;
using MySql.Data.MySqlClient;
using SchoolGradingApi.database;
using SchoolGradingApi.entities;

namespace SchoolGradingApi.helpers
{
    // The automatic Result Date reminders for teachers.
    //
    // There is NO background job / cron: the free Azure App Service (F1) sleeps when nobody
    // uses it, and XAMPP only runs on the laptop. Instead the check runs "on demand" every time
    // a teacher opens their notifications (GET /api/notifications, the app asks every 30 s).
    //
    //   days left 7       -> "deadline_one_week"  (normal)
    //   days left 6 .. 3  -> "deadline_daily"     (normal)
    //   days left 2 .. 0  -> "deadline_urgent"    (IsUrgent = true, shown in red)
    //
    // Only teachers who STILL have unsubmitted subjects get one, at most once per day per type.
    // A NEW reminder names the active exam ("... - Pre-Board Exams"); reminders that were
    // already sent keep their text, even if the VP renames the exam later.
    public static class DeadlineReminders
    {
        public const string OneWeek = "deadline_one_week";
        public const string Daily = "deadline_daily";
        public const string Urgent = "deadline_urgent";
        public const string ClassTeacherReminder = "class_teacher_reminder";
        public const string ReminderReadReceipt = "reminder_read_receipt";

        // Two requests of the same teacher at the same moment (e.g. two open tabs) could both see
        // "not sent yet" and both add today's reminder. This lock lets only ONE request at a time
        // do "check + add", so the second one sees the first one's row and adds nothing.
        // A lock is enough here because the API runs as ONE program (the laptop, or one Azure F1 instance).
        private static readonly object CreateLock = new object();

        // The teacher's subjects that are not submitted yet. Deleted classes are left out
        // (the soft-delete query filter does it; the isDeleted check makes it easy to see).
        public static List<TeachingAssignment> PendingAssignments(AppDbContext db, int teacherId)
        {
            return db.TeachingAssignments
                .Include(a => a.Subject)
                .Include(a => a.SchoolClass)
                .Where(a => a.TeacherId == teacherId && a.SubmittedAt == null && !a.SchoolClass!.isDeleted)
                .OrderBy(a => a.SubjectId).ThenBy(a => a.ClassId)
                .ToList();
        }

        // "Physics (Class 8 - B, Class 9 - B), Chemistry (Class 9 - C)"
        public static string SubjectList(List<TeachingAssignment> pending)
        {
            var parts = pending
                .GroupBy(a => a.Subject!.Name)
                .Select(g => g.Key + " (" + string.Join(", ", g.Select(a => DtoMapper.ClassName(a.SchoolClass!))) + ")");
            return string.Join(", ", parts);
        }

        // Called by GET /api/notifications and POST /api/notifications/run-deadline-check.
        // Adds today's reminder if one is due and returns it (or null if none / already sent).
        public static Notification? CreateIfDue(AppDbContext db, AppUser teacher)
        {
            if (teacher.Role != "teacher" || teacher.isDeleted) return null;

            var settings = db.SchoolSettings.AsNoTracking().FirstOrDefault(s => s.Id == 1);
            var resultDate = settings?.ResultDate;
            if (resultDate == null) return null;                    // the VP has not set a date

            int daysLeft = SchoolClock.DaysUntil(resultDate.Value);
            if (daysLeft < 0 || daysLeft > 7) return null;          // too early, or already passed

            // Strict suppression: everything submitted = never bother this teacher
            var pending = PendingAssignments(db, teacher.Id);
            if (pending.Count == 0) return null;

            string date = SchoolClock.Format(resultDate.Value);
            string subjects = SubjectList(pending);
            string exam = ActiveExam.Clean(settings?.ExamName);   // e.g. "Pre-Board Exams"
            string type, title, message;
            bool isUrgent = false;

            if (daysLeft == 7)
            {
                type = OneWeek;
                title = "Result Date in 1 week - " + exam;
                message = "Result is in 1 week (" + date + "). Please prepare and submit your pending marks for " +
                          exam + " (" + subjects + ").";
            }
            else if (daysLeft >= 3)
            {
                type = Daily;
                title = "Daily Reminder: " + daysLeft + " days left - " + exam;
                message = "Daily Reminder: " + daysLeft + " days left to submit marks for " + exam +
                          " (Result Date " + date + "). Pending: " + subjects + ".";
            }
            else
            {
                type = Urgent;
                isUrgent = true;
                if (daysLeft == 0)
                {
                    title = "URGENT: Result Date is today - " + exam;
                    message = "URGENT: The Result Date is today (" + date + ")! Submit your " + exam +
                              " marks for " + subjects + " immediately.";
                }
                else
                {
                    string dayText = daysLeft == 1 ? "1 day" : daysLeft + " days";
                    title = "URGENT: Result Date in " + dayText + " - " + exam;
                    message = "URGENT: Only " + dayText + " remaining to submit marks for " + exam +
                              " (Result Date " + date + ")! Submit your marks for " + subjects + " immediately.";
                }
            }

            // Deduplication: one reminder per (teacher, day, type), enforced in DB via dedup_key UNIQUE index.
            // A different type on the same day IS allowed (the VP moved the date to another range).
            var today = SchoolClock.Today;
            var dedupKey = $"deadline:{teacher.Id}:{today:yyyy-MM-dd}:{type}";
            lock (CreateLock)   // "check + add" by one request at a time within this instance
            {
                bool alreadySent = db.Notifications.Any(n =>
                    n.DedupKey == dedupKey ||
                    (n.DedupKey == null && n.RecipientUserId == teacher.Id && n.NotificationDate == today && n.Type == type));
                if (alreadySent) return null;

                var created = new Notification
                {
                    RecipientUserId = teacher.Id,
                    SenderUserId = null,                  // automatic = sent by the system
                    Type = type,
                    Title = title,
                    Message = message,
                    IsUrgent = isUrgent,
                    IsRead = false,
                    ReadAt = null,
                    CreatedAt = DateTime.UtcNow,
                    NotificationDate = today,
                    AssignmentId = null,
                    DedupKey = dedupKey
                };
                db.Notifications.Add(created);
                try
                {
                    db.SaveChanges();
                    return created;
                }
                catch (DbUpdateException ex) when (ex.InnerException is MySqlException mysql && mysql.Number == 1062)
                {
                    // Another instance inserted the same dedup_key concurrently.
                    db.Entry(created).State = EntityState.Detached;
                    return null;
                }
            }
        }

        // Called after a teacher's FINAL submit: if nothing is pending any more, their unread
        // automatic deadline reminders are marked as read, so they stop being bothered at once.
        public static void StopIfAllSubmitted(AppDbContext db, int teacherId)
        {
            if (PendingAssignments(db, teacherId).Count > 0) return;

            var unread = db.Notifications
                .Where(n => n.RecipientUserId == teacherId && !n.IsRead &&
                            (n.Type == OneWeek || n.Type == Daily || n.Type == Urgent))
                .ToList();
            foreach (var n in unread)
            {
                n.IsRead = true;
            }
            db.SaveChanges();
        }

        // The teacher submitted this subject + class: the Class Teacher's reminders about it
        // ("Marks Reminder - Class 8 - B (Physics)") are done, so they are marked as read.
        public static void ClearClassTeacherReminders(AppDbContext db, int teacherId, int assignmentId)
        {
            var unread = db.Notifications
                .Where(n => n.RecipientUserId == teacherId && !n.IsRead &&
                            n.Type == ClassTeacherReminder && n.AssignmentId == assignmentId)
                .ToList();
            foreach (var n in unread)
            {
                n.IsRead = true;
            }
            db.SaveChanges();
        }
    }
}
