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
    }
}
