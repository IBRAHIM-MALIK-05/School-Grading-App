using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.entities;

namespace SchoolGradingApi.helpers
{
    // The active exam name (school_settings.exam_name, set by the Principal / VP).
    // Used by the result card, the marks screen, the notifications list and the deadline reminders.
    public static class ActiveExam
    {
        // "Final Term" if the settings row is missing or the name is somehow empty
        public static string Clean(string? examName)
        {
            return string.IsNullOrWhiteSpace(examName) ? SchoolSettings.DefaultExamName : examName.Trim();
        }

        public static string Name(AppDbContext db)
        {
            return Clean(db.SchoolSettings.Where(s => s.Id == 1).Select(s => s.ExamName).FirstOrDefault());
        }

        // Inside a transaction: lock the settings row (SELECT ... FOR UPDATE) and read the name.
        // The lock is held until the transaction commits or rolls back, so:
        //  - a final marks submission and the VP's rename cannot pass each other: the one that
        //    locks the row first finishes, the other one waits and then sees the result
        //  - a locking read always sees the latest committed name (never an older snapshot)
        // Used by PUT /api/assignments/{id}/marks (final submit) and PUT /api/settings/exam-name.
        public static string LockAndRead(AppDbContext db)
        {
            var name = db.Database
                .SqlQueryRaw<string>("SELECT exam_name AS `Value` FROM school_settings WHERE Id = 1 FOR UPDATE")
                .AsEnumerable()
                .FirstOrDefault();
            return Clean(name);
        }
    }
}
