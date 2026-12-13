namespace SchoolGradingApi.Dtos
{
    public class ArchivedResultsListDto
    {
        public List<int> Years { get; set; } = new();
        public List<int> Months { get; set; } = new();
        public List<string> Exams { get; set; } = new();
        public List<string> Classes { get; set; } = new();
        public List<ArchivedResultSummaryDto> Results { get; set; } = new();
    }

    public class ArchivedResultSummaryDto
    {
        public int Id { get; set; }
        public string ExamName { get; set; } = "";
        public DateTime ArchivedAt { get; set; }
        public int ArchivedYear { get; set; }
        public int ArchivedMonth { get; set; }
        public string ClassName { get; set; } = "";
        public string StudentName { get; set; } = "";
        public string RollNo { get; set; } = "";
        public string? ClassTeacherName { get; set; }
        public int TotalObtained { get; set; }
        public int TotalMax { get; set; }
        public double Percentage { get; set; }
        public string Grade { get; set; } = "";
    }

    public class ArchivedResultDetailDto : ArchivedResultSummaryDto
    {
        public string? Remarks { get; set; }
        public List<ArchivedResultMarkDto> Marks { get; set; } = new();
    }

    public class ArchivedResultMarkDto
    {
        public string SubjectName { get; set; } = "";
        public int MaxMarks { get; set; }
        public int Obtained { get; set; }
    }

    public class ArchiveSnapshotRequestDto
    {
        public int ClassId { get; set; }
        public string? ExamName { get; set; }
    }
}
