using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.Dtos;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Controllers
{
    [Route("api/students")]
    public class StudentsController : AppControllerBase
    {
        private readonly AiReviewService _ai;

        public StudentsController(AppDbContext db, AiReviewService ai) : base(db)
        {
            _ai = ai;
        }

        // 10b) PUT /api/students/{id}  -> edit an existing student's name and roll number in place
        //      Only the Class Teacher of the student's class, or the Admin.
        //      Preserves Student.Id, marks, removal history, and subject relationships.
        [HttpPut("{id}")]
        public IActionResult Edit(int id, AddStudentDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var student = _db.Students.Include(s => s.SchoolClass).FirstOrDefault(s => s.Id == id);
            if (student == null) return Error(404, "Student not found.");

            var schoolClass = student.SchoolClass!;
            if (!CanManageStudents(me, schoolClass)) return OnlyClassTeacherOrAdmin(schoolClass);

            var fullName = (dto.FullName ?? "").Trim();
            var rollNo = (dto.RollNo ?? "").Trim();
            if (fullName == "" || rollNo == "") return Error(400, "Name and roll number are required.");
            if (fullName.Length > AddStudentDto.MaxNameLength)
                return Error(400, "Name can be at most " + AddStudentDto.MaxNameLength + " characters.");
            if (rollNo.Length > AddStudentDto.MaxRollNoLength)
                return Error(400, "Roll number can be at most " + AddStudentDto.MaxRollNoLength + " characters.");
            if (int.TryParse(rollNo, out int number))
            {
                if (number < 0) return Error(400, "Roll number cannot be negative.");
                rollNo = number.ToString("00");   // 7 -> "07"
            }

            if (schoolClass.ResultsPublishedAt != null)
                return Error(409, "Results of " + DtoMapper.ClassName(schoolClass) + " are published. Unpublish first.");
            if (_db.Students.Any(s => s.ClassId == student.ClassId && s.RollNo == rollNo && s.Id != student.Id))
                return Error(409, "Roll number " + rollNo + " already exists in " + DtoMapper.ClassName(schoolClass) + ".");

            student.FullName = fullName;
            student.RollNo = rollNo;
            if (!TrySaveChanges()) return SavedAtTheSameTime();

            return Ok(DtoMapper.ToStudentDto(student));
        }

        // 11) DELETE /api/students/{id}  -> delete a student (and ALL their marks)
        //     Only the Class Teacher of the student's class, or the Admin.
        [HttpDelete("{id}")]
        public IActionResult Delete(int id)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var student = _db.Students.Include(s => s.SchoolClass).FirstOrDefault(s => s.Id == id);
            if (student == null) return Error(404, "Student not found.");

            var schoolClass = student.SchoolClass!;
            if (!CanManageStudents(me, schoolClass)) return OnlyClassTeacherOrAdmin(schoolClass);
            if (schoolClass.ResultsPublishedAt != null)
                return Error(409, "Results of " + DtoMapper.ClassName(schoolClass) + " are published. Unpublish first.");

            string className = DtoMapper.ClassName(schoolClass);
            string removedBy = me.Role == "admin" ? "Admin" : "Class Teacher";

            // Delete every mark of this student explicitly (all subjects of the class),
            // then the student; and leave a notice for the subject teachers. One save = one transaction.
            var marks = _db.Marks.Where(m => m.StudentId == student.Id).ToList();
            _db.Marks.RemoveRange(marks);
            _db.Students.Remove(student);
            _db.StudentRemovals.Add(new StudentRemoval
            {
                ClassId = schoolClass.Id,
                StudentName = student.FullName,
                RollNo = student.RollNo,
                RemovedById = me.Id,
                RemovedByRole = removedBy,
                RemovedAt = DateTime.UtcNow
            });
            _db.SaveChanges();

            return Ok(new
            {
                message = student.FullName + " was deleted from " + className + " by the " + removedBy +
                          " (removed from all subjects).",
                marksDeleted = marks.Count
            });
        }

        // 12) GET /api/students/{id}/report-card  -> the student's result card
        [HttpGet("{id}/report-card")]
        public IActionResult GetReportCard(int id)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var student = _db.Students
                .Include(s => s.SchoolClass).ThenInclude(c => c!.ClassTeacher)
                .Include(s => s.SchoolClass).ThenInclude(c => c!.Assignments).ThenInclude(a => a.Subject)
                .Include(s => s.Marks)
                .FirstOrDefault(s => s.Id == id);
            if (student == null) return Error(404, "Student not found.");

            var schoolClass = student.SchoolClass!;
            if (!CanViewResults(me, schoolClass))
                return Error(403, "Only the Class Teacher of " + DtoMapper.ClassName(schoolClass) + " can view this.");

            // One line per subject of the class
            var lines = schoolClass.Assignments
                .OrderBy(a => a.SubjectId)
                .Select(a => new ReportLineDto
                {
                    SubjectName = a.Subject!.Name,
                    MaxMarks = a.MaxMarks,
                    Obtained = student.Marks.FirstOrDefault(m => m.SubjectId == a.SubjectId)?.Obtained,
                    IsSubmitted = a.SubmittedAt != null
                })
                .ToList();

            int totalMax = lines.Sum(l => l.MaxMarks);
            int totalObtained = lines.Sum(l => l.Obtained ?? 0);
            // Complete = every subject has a mark AND its teacher made the final submit.
            // A saved-but-not-submitted mark is still a draft (the teacher can change it),
            // so no percentage, grade or printing yet. Same rule as the tracker's "Ready".
            bool isComplete = lines.Count > 0 && lines.All(l => l.Obtained != null && l.IsSubmitted);

            // The active exam + Result Date, as the VP set them (printed under the school name)
            var settings = _db.SchoolSettings.AsNoTracking().FirstOrDefault(s => s.Id == 1);

            double? percentage = null;
            string? grade = null;
            if (isComplete && totalMax > 0)
            {
                percentage = Math.Round(totalObtained * 100.0 / totalMax, 1);
                grade = GradeHelper.GetGrade(percentage.Value);
            }

            bool hasReview = !string.IsNullOrWhiteSpace(student.AiReview);
            int? reviewVersion = hasReview ? (student.AiReviewVersion ?? 1) : null;
            bool reviewNeedsRefresh = hasReview && reviewVersion < Student.CurrentReviewVersion;

            return Ok(new ReportCardDto
            {
                SchoolName = GradeHelper.SchoolName,
                ClassId = schoolClass.Id,
                StudentName = student.FullName,
                RollNo = student.RollNo,
                ClassName = DtoMapper.ClassName(schoolClass),
                ClassTeacherName = schoolClass.ClassTeacher?.FullName,
                Lines = lines,
                TotalObtained = totalObtained,
                TotalMax = totalMax,
                Percentage = percentage,
                Grade = grade,
                IsComplete = isComplete,
                IsPublished = schoolClass.ResultsPublishedAt != null,
                CanPrint = schoolClass.ClassTeacherId == me.Id,  // Admin / VP: view only
                CanWriteReview = CanViewResults(me, schoolClass),   // same people as POST .../ai-review
                ExamName = ActiveExam.Clean(settings?.ExamName),
                ResultDate = settings?.ResultDate,
                // The saved Performance Review (no AI call here)
                AiReview = student.AiReview,
                AiReviewSource = student.AiReviewSource,
                AiReviewUpdatedAt = AsUtc(student.AiReviewUpdatedAt),
                AiReviewVersion = reviewVersion,
                AiReviewNeedsRefresh = reviewNeedsRefresh
            });
        }

        // 12b) POST /api/students/{id}/ai-review  -> write (or rewrite) the student's Performance Review
        //      Who: the Class Teacher of the student's class, the Principal / VP or the Admin.
        //      1) read the inputs from the database (active exam, the class's subjects + maximum marks,
        //         the student's marks, submitted or not) - never marks sent by the app
        //      2) write the review (external AI only for a synthetic demo student while it is switched
        //         on, otherwise the school's own C# summary) - no transaction or lock is held here
        //      3) save it only if the inputs are still the same (AiReviewCache.SaveIfUnchanged), else
        //         409 and nothing is saved
        [HttpPost("{id}/ai-review")]
        public async Task<IActionResult> WriteReview(int id)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var student = _db.Students.AsNoTracking().Include(s => s.SchoolClass).FirstOrDefault(s => s.Id == id);
            if (student == null) return Error(404, "Student not found.");
            var schoolClass = student.SchoolClass!;
            if (!CanViewResults(me, schoolClass))
                return Error(403, "Only the Class Teacher of " + DtoMapper.ClassName(schoolClass) +
                                  ", the Principal / VP or the Admin can write a Performance Review.");

            var inputs = ReviewInputs.Read(_db, id);
            if (inputs == null) return Error(404, "Student not found.");
            if (inputs.Entered.Count == 0)
                return Error(400, "No marks have been entered for " + student.FullName +
                                  " yet, so there is nothing to review. Try again when marks are entered.");

            var review = await _ai.WriteAsync(inputs);

            var savedAt = AiReviewCache.SaveIfUnchanged(_db, inputs, review.Text, review.Source);
            if (savedAt == null)
            {
                return StatusCode(409, new
                {
                    message = "The marks, subjects or exam name changed while the review was being written, " +
                              "so it was not saved. Please try again.",
                    code = "reviewInputsChanged"
                });
            }

            return Ok(new AiReviewDto
            {
                AiReview = review.Text,
                AiReviewSource = review.Source,
                AiReviewUpdatedAt = savedAt.Value,
                AiReviewVersion = Student.CurrentReviewVersion,
                FallbackReason = review.FallbackReason
            });
        }

        // MySQL gives DATETIME back without a time zone; the review time is saved in UTC
        private static DateTime? AsUtc(DateTime? value)
        {
            return value == null ? null : DateTime.SpecifyKind(value.Value, DateTimeKind.Utc);
        }
    }
}
