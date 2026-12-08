namespace SchoolGradingApi.Dtos
{
    public class StudentDto
    {
        public int Id { get; set; }
        public string FullName { get; set; } = "";
        public string RollNo { get; set; } = "";
        public int ClassId { get; set; }
    }

    // POST /api/classes/{id}/students
    // Limits match the database columns (students.full_name 100, students.roll_no 10).
    // They are checked in ClassesController.AddStudent, so the app gets a clear { message } 400.
    public class AddStudentDto
    {
        public const int MaxNameLength = 100;
        public const int MaxRollNoLength = 10;

        public string FullName { get; set; } = "";
        public string RollNo { get; set; } = "";
    }

    // GET /api/classes/{id}/students
    public class ClassStudentsDto
    {
        public int ClassId { get; set; }
        public string ClassName { get; set; } = "";
        public bool IsPublished { get; set; }   // true = cannot add / delete students
        public List<StudentDto> Students { get; set; } = new List<StudentDto>();
    }

    public class ReportLineDto
    {
        public string SubjectName { get; set; } = "";
        public int MaxMarks { get; set; }
        public int? Obtained { get; set; }   // null = not entered yet
        public bool IsSubmitted { get; set; }   // false = the subject teacher has not made the final submit yet
    }

    // GET /api/students/{id}/report-card
    public class ReportCardDto
    {
        public string SchoolName { get; set; } = "";
        public int ClassId { get; set; }
        public string StudentName { get; set; } = "";
        public string RollNo { get; set; } = "";
        public string ClassName { get; set; } = "";
        public string? ClassTeacherName { get; set; }
        public List<ReportLineDto> Lines { get; set; } = new List<ReportLineDto>();
        public int TotalObtained { get; set; }
        public int TotalMax { get; set; }
        public double? Percentage { get; set; }   // null while incomplete
        public string? Grade { get; set; }        // null while incomplete
        // Every subject has a mark AND was submitted (same rule as "Ready" in the Class Teacher's tracker)
        public bool IsComplete { get; set; }
        public bool IsPublished { get; set; }
        public bool CanPrint { get; set; }   // only the Class Teacher of this class may print / save PDF
        public bool CanWriteReview { get; set; }   // Class Teacher of this class, Principal / VP, Admin
        // From school_settings (set by the VP): which exam this card is for, and the Result Date
        public string ExamName { get; set; } = "";
        public DateOnly? ResultDate { get; set; }      // null = not set yet
        // The saved Performance Review (all null = none yet, or cleared because an input changed).
        // Reading the card never asks the AI service: it only returns what was saved.
        public string? AiReview { get; set; }
        public string? AiReviewSource { get; set; }       // "ai" or "fallback"
        public DateTime? AiReviewUpdatedAt { get; set; }  // UTC
        public int? AiReviewVersion { get; set; }         // null when no review; 1 for pre-v2 saved reviews, 2 for current
        public bool AiReviewNeedsRefresh { get; set; }    // true when a saved review is older than CurrentReviewVersion
    }

    // POST /api/students/{id}/ai-review  -> the review that was written and saved
    public class AiReviewDto
    {
        public string AiReview { get; set; } = "";
        public string AiReviewSource { get; set; } = "";   // "ai" or "fallback"
        public DateTime AiReviewUpdatedAt { get; set; }    // UTC
        public int AiReviewVersion { get; set; } = entities.Student.CurrentReviewVersion;
        // Why the automated summary was used instead of the AI service (null when source = "ai")
        public string? FallbackReason { get; set; }
    }
}
