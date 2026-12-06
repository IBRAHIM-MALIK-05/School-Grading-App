using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;

namespace SchoolGradingApi.helpers
{
    // One subject of the student's class, as the Performance Review sees it
    public class ReviewSubject
    {
        public int SubjectId { get; set; }
        public string Name { get; set; } = "";
        public int MaxMarks { get; set; }
        public int? Obtained { get; set; }      // null = no mark entered yet
        public bool IsSubmitted { get; set; }   // false = a draft the teacher can still change

        public double? Percentage => Obtained == null || MaxMarks == 0 ? null : Obtained.Value * 100.0 / MaxMarks;
    }

    // EVERYTHING a Performance Review is written from, read from the database (never from the app):
    // the active exam, the subjects of the student's class (name + maximum), the student's marks,
    // and whether each subject was submitted. Totals, percentage and grade are worked out from these
    // with the same rules as the result card.
    //
    // The review is saved only if a fresh Read() still gives the same Fingerprint as the one it was
    // written from (see AiReviewCache.SaveIfUnchanged).
    public class ReviewInputs
    {
        public int StudentId { get; set; }
        public string StudentName { get; set; } = "";   // never sent to the external AI service
        public bool IsDemo { get; set; }
        public string ExamName { get; set; } = "";
        public List<ReviewSubject> Subjects { get; set; } = new List<ReviewSubject>();

        public List<ReviewSubject> Entered => Subjects.Where(s => s.Obtained != null).ToList();

        // Complete = every subject has a mark AND was submitted (same rule as the result card)
        public bool IsComplete => Subjects.Count > 0 && Subjects.All(s => s.Obtained != null && s.IsSubmitted);

        // Totals, percentage and grade exist only for a complete card
        public int? TotalObtained => IsComplete ? Subjects.Sum(s => s.Obtained!.Value) : null;
        public int? TotalMax => IsComplete ? Subjects.Sum(s => s.MaxMarks) : null;
        public double? Percentage => IsComplete && TotalMax > 0 ? Math.Round(TotalObtained!.Value * 100.0 / TotalMax!.Value, 1) : null;
        public string? Grade => Percentage == null ? null : GradeHelper.GetGrade(Percentage.Value);

        // A text that changes whenever any input of the review changes
        public string Fingerprint => JsonSerializer.Serialize(new
        {
            ExamName,
            Subjects = Subjects.Select(s => new { s.SubjectId, s.Name, s.MaxMarks, s.Obtained, s.IsSubmitted })
        });

        // The current inputs (null = the student or their class no longer exists).
        // AsNoTracking / projections: always the values in MySQL right now, never an entity EF
        // remembered from an earlier query in this request.
        public static ReviewInputs? Read(AppDbContext db, int studentId)
        {
            var student = db.Students.AsNoTracking()
                .Where(s => s.Id == studentId)
                .Select(s => new { s.Id, s.FullName, s.IsDemo, s.ClassId })
                .FirstOrDefault();
            if (student == null) return null;
            if (!db.Classes.AsNoTracking().Any(c => c.Id == student.ClassId)) return null;   // class deleted

            var marks = db.Marks.AsNoTracking()
                .Where(m => m.StudentId == studentId)
                .Select(m => new { m.SubjectId, m.Obtained })
                .ToList();

            var subjects = db.TeachingAssignments.AsNoTracking()
                .Where(a => a.ClassId == student.ClassId)
                .OrderBy(a => a.SubjectId)
                .Select(a => new ReviewSubject
                {
                    SubjectId = a.SubjectId,
                    Name = a.Subject!.Name,
                    MaxMarks = a.Subject.MaxMarks,
                    IsSubmitted = a.SubmittedAt != null
                })
                .ToList();
            foreach (var s in subjects)
            {
                s.Obtained = marks.FirstOrDefault(m => m.SubjectId == s.SubjectId)?.Obtained;
            }

            return new ReviewInputs
            {
                StudentId = student.Id,
                StudentName = student.FullName,
                IsDemo = student.IsDemo,
                ExamName = ActiveExam.Name(db),
                Subjects = subjects
            };
        }
    }
}
