namespace SchoolGradingApi.entities
{
    // Table: students
    public class Student
    {
        // Allowed values of AiReviewSource (the only two the API ever writes)
        public const string SourceAi = "ai";              // written by the external AI model
        public const string SourceFallback = "fallback";  // written by the API's own C# summary
        public const int CurrentReviewVersion = 3;        // 1 = pre-v2, 2 = pre-concise, 3 = current 1.5-2 line format
        public const int AiReviewMaxLength = 1000;        // longest review the API saves (fits the card + PDF)

        public int Id { get; set; }

        public string FullName { get; set; } = "";

        public string RollNo { get; set; } = "";   // "01", "02" ...

        // Foreign key -> classes.Id
        public int ClassId { get; set; }
        public SchoolClass? SchoolClass { get; set; }

        // true ONLY for the synthetic demo students of a fresh database (seed data / clean demo export).
        // Every student added through the API is a real record (false). Only a demo student's marks
        // may ever be sent to the external AI service, and only when Ai:ExternalEnabled is true.
        public bool IsDemo { get; set; }

        // The saved Performance Review (null = none yet, or cleared because a mark, the exam name,
        // a subject or the class's subjects changed after it was written)
        public string? AiReview { get; set; }

        // "ai" or "fallback" (null when there is no review)
        public string? AiReviewSource { get; set; }

        // When the review was saved (UTC)
        public DateTime? AiReviewUpdatedAt { get; set; }

        // Review format version: NULL for pre-v2 saved reviews (treated as 1), 2 for current format
        public int? AiReviewVersion { get; set; }

        // One student has many marks (one per subject)
        public List<Mark> Marks { get; set; } = new List<Mark>();
    }
}
