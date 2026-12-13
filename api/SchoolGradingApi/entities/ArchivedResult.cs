namespace SchoolGradingApi.entities
{
    // Permanent snapshot of one student's completed/published exam result.
    // Preserved across future exam terms (unlike `marks`, which always holds the current active exam).
    public class ArchivedResult
    {
        public int Id { get; set; }

        public string ExamName { get; set; } = "";

        public DateTime ArchivedAt { get; set; } = DateTime.UtcNow;

        public int ArchivedYear { get; set; }

        public int ArchivedMonth { get; set; }

        public int? ClassId { get; set; }

        public string ClassName { get; set; } = "";

        public int? StudentId { get; set; }

        public string StudentName { get; set; } = "";

        public string RollNo { get; set; } = "";

        public string? ClassTeacherName { get; set; }

        public int TotalObtained { get; set; }

        public int TotalMax { get; set; }

        public double Percentage { get; set; }

        public string Grade { get; set; } = "";

        public string? Remarks { get; set; }

        public List<ArchivedResultMark> Marks { get; set; } = new List<ArchivedResultMark>();
    }

    public class ArchivedResultMark
    {
        public int Id { get; set; }

        public int ArchivedResultId { get; set; }
        public ArchivedResult? ArchivedResult { get; set; }

        public string SubjectName { get; set; } = "";

        public int MaxMarks { get; set; }

        public int Obtained { get; set; }
    }
}
