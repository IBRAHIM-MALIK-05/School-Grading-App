namespace SchoolGradingApi.entities
{
    // Table: school_settings  (ONE row only, Id = 1)
    // School-wide settings that the Principal / VP sets:
    //  - the Result Date (the automatic deadline reminders count the days left until it)
    //  - the active exam name: which exam the marks and result cards belong to
    public class SchoolSettings
    {
        // The exam name of a new database (and of the row the API creates if it is missing)
        public const string DefaultExamName = "Final Term";
        public const int ExamNameMaxLength = 100;

        public int Id { get; set; }

        // e.g. "Final Term", "Pre-Board Exams", "Test Series 2" (column exam_name, VARCHAR(100)).
        // ONE school-wide label: the marks table has no exam column, so changing the name
        // relabels the marks and result cards that already exist.
        public string ExamName { get; set; } = DefaultExamName;

        // The day results are announced. null = not set yet.
        // DateOnly = a date without a time (MySQL column type DATE).
        public DateOnly? ResultDate { get; set; }

        // Foreign key -> users.Id (the Principal / VP who last changed it)
        public int? UpdatedByUserId { get; set; }
        public AppUser? UpdatedByUser { get; set; }

        public DateTime? UpdatedAt { get; set; }
    }
}
