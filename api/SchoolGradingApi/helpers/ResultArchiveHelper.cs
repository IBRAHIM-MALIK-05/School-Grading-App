using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.entities;

namespace SchoolGradingApi.helpers
{
    public static class ResultArchiveHelper
    {
        // School operates in UTC+5 (PKT); used to normalize year/month and forbid future dates accurately.
        public static DateTime SchoolNow() => DateTime.UtcNow.AddHours(5);

        // Saves/updates a permanent exam snapshot of all students in `schoolClass` who have complete marks
        // for all of the class's subjects. Returns how many student result cards were archived.
        public static int SnapshotClass(AppDbContext db, SchoolClass schoolClass, string examName, DateTime? nowUtc = null)
        {
            string cleanExam = examName.Trim();
            string className = DtoMapper.ClassName(schoolClass);
            DateTime archivedAt = nowUtc ?? DateTime.UtcNow;
            if (archivedAt > DateTime.UtcNow.AddMinutes(5))
                throw new ArgumentException("Future dates are not allowed.");

            var localDate = archivedAt.AddHours(5);
            int archivedYear = localDate.Year;
            int archivedMonth = localDate.Month;

            var assignments = db.TeachingAssignments
                .Include(a => a.Subject)
                .Where(a => a.ClassId == schoolClass.Id)
                .OrderBy(a => a.SubjectId)
                .ToList();
            if (assignments.Count == 0) return 0;

            var students = db.Students
                .Where(s => s.ClassId == schoolClass.Id)
                .OrderBy(s => s.RollNo)
                .ToList();
            if (students.Count == 0) return 0;

            var studentIds = students.Select(s => s.Id).ToList();
            var marks = db.Marks
                .Where(m => studentIds.Contains(m.StudentId))
                .ToList();

            string? classTeacherName = schoolClass.ClassTeacher?.FullName
                ?? (schoolClass.ClassTeacherId == null
                    ? null
                    : db.Users.Where(u => u.Id == schoolClass.ClassTeacherId).Select(u => u.FullName).FirstOrDefault());

            // Replace any prior archive rows for this exact year + month + exam + class + rollNo cleanly
            var rollNumbers = students.Select(s => s.RollNo).ToList();
            var existing = db.ArchivedResults
                .Where(r => r.ArchivedYear == archivedYear &&
                            r.ArchivedMonth == archivedMonth &&
                            r.ExamName == cleanExam &&
                            r.ClassName == className &&
                            rollNumbers.Contains(r.RollNo))
                .ToList();
            if (existing.Count > 0)
            {
                db.ArchivedResults.RemoveRange(existing);
                db.SaveChanges();
            }

            int count = 0;
            foreach (var student in students)
            {
                var studentMarks = marks.Where(m => m.StudentId == student.Id).ToList();
                var subjectPairs = new List<(string Name, int MaxMarks, int Obtained)>();
                bool complete = true;

                foreach (var a in assignments)
                {
                    var mark = studentMarks.FirstOrDefault(m => m.SubjectId == a.SubjectId);
                    if (mark == null)
                    {
                        complete = false;
                        break;
                    }
                    subjectPairs.Add((a.Subject?.Name ?? $"Subject #{a.SubjectId}", a.MaxMarks, mark.Obtained));
                }
                if (!complete) continue;

                int totalObtained = subjectPairs.Sum(p => p.Obtained);
                int totalMax = subjectPairs.Sum(p => p.MaxMarks);
                double percentage = totalMax == 0 ? 0.0 : Math.Round(totalObtained * 100.0 / totalMax, 1);
                string grade = GradeHelper.GetGrade(percentage);

                string remarks = !string.IsNullOrWhiteSpace(student.AiReview)
                    ? student.AiReview!
                    : FallbackReview.Write(new ReviewInputs
                    {
                        StudentId = student.Id,
                        StudentName = student.FullName,
                        IsDemo = student.IsDemo,
                        ExamName = cleanExam,
                        Subjects = assignments.Select((a, idx) => new ReviewSubject
                        {
                            SubjectId = a.SubjectId,
                            Name = subjectPairs[idx].Name,
                            MaxMarks = subjectPairs[idx].MaxMarks,
                            Obtained = subjectPairs[idx].Obtained,
                            IsSubmitted = true
                        }).ToList()
                    });

                if (remarks.Length > Student.AiReviewMaxLength)
                {
                    remarks = remarks[..Student.AiReviewMaxLength];
                }

                var archived = new ArchivedResult
                {
                    ExamName = cleanExam,
                    ArchivedAt = archivedAt,
                    ArchivedYear = archivedYear,
                    ArchivedMonth = archivedMonth,
                    ClassId = schoolClass.Id,
                    ClassName = className,
                    StudentId = student.Id,
                    StudentName = student.FullName,
                    RollNo = student.RollNo,
                    ClassTeacherName = classTeacherName,
                    TotalObtained = totalObtained,
                    TotalMax = totalMax,
                    Percentage = percentage,
                    Grade = grade,
                    Remarks = remarks,
                    Marks = subjectPairs.Select(p => new ArchivedResultMark
                    {
                        SubjectName = p.Name,
                        MaxMarks = p.MaxMarks,
                        Obtained = p.Obtained
                    }).ToList()
                };

                db.ArchivedResults.Add(archived);
                count++;
            }

            if (count > 0) db.SaveChanges();
            return count;
        }
    }
}
