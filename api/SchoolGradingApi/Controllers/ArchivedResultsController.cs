using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.Dtos;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Controllers
{
    [Authorize]
    [Route("api/archived-results")]
    public class ArchivedResultsController : AppControllerBase
    {
        public ArchivedResultsController(AppDbContext db) : base(db) { }

        // GET /api/archived-results?year=...&month=...&examName=...&className=...&search=...
        [HttpGet]
        public IActionResult List(
            [FromQuery] int? year,
            [FromQuery] int? month,
            [FromQuery] string? examName,
            [FromQuery] string? className,
            [FromQuery] string? search)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin" && me.Role != "vp")
                return Error(403, "Only the Admin or Principal / VP can view previous results.");

            var today = ResultArchiveHelper.SchoolNow();
            if (month.HasValue && (month.Value < 1 || month.Value > 12))
                return Error(400, "Month must be between 1 and 12.");
            if (year.HasValue && year.Value < 2000)
                return Error(400, "Enter a valid year.");
            if (year.HasValue && year.Value > today.Year)
                return Error(400, "Future dates cannot be searched in previous results.");
            if (month.HasValue && year.HasValue && year.Value == today.Year && month.Value > today.Month)
                return Error(400, "Future dates cannot be searched in previous results.");

            var years = _db.ArchivedResults
                .Where(r => r.ArchivedYear <= today.Year)
                .Select(r => r.ArchivedYear)
                .Distinct()
                .OrderByDescending(y => y)
                .ToList();

            var monthScope = _db.ArchivedResults.AsQueryable();
            if (year.HasValue)
                monthScope = monthScope.Where(r => r.ArchivedYear == year.Value);

            var monthsQuery = monthScope.Select(r => r.ArchivedMonth).Distinct();
            if (year.HasValue && year.Value == today.Year)
                monthsQuery = monthsQuery.Where(m => m <= today.Month);
            var months = monthsQuery.OrderBy(m => m).ToList();

            var examScope = monthScope;
            if (month.HasValue)
                examScope = examScope.Where(r => r.ArchivedMonth == month.Value);

            var exams = examScope
                .Select(r => r.ExamName)
                .Distinct()
                .OrderBy(e => e)
                .ToList();

            var cleanExam = examName?.Trim();
            var cleanClass = className?.Trim();
            var cleanSearch = search?.Trim();

            var classScope = examScope;
            if (!string.IsNullOrEmpty(cleanExam))
                classScope = classScope.Where(r => r.ExamName == cleanExam);

            var classes = classScope
                .Select(r => r.ClassName)
                .Distinct()
                .OrderBy(c => c)
                .ToList();

            var query = classScope;
            if (!string.IsNullOrEmpty(cleanClass))
                query = query.Where(r => r.ClassName == cleanClass);

            if (!string.IsNullOrEmpty(cleanSearch))
            {
                string pattern = cleanSearch.ToLower();
                query = query.Where(r =>
                    r.StudentName.ToLower().Contains(pattern) ||
                    r.RollNo.ToLower().Contains(pattern) ||
                    r.ClassName.ToLower().Contains(pattern) ||
                    r.ExamName.ToLower().Contains(pattern));
            }

            var results = query
                .OrderByDescending(r => r.ArchivedAt)
                .ThenBy(r => r.ClassName)
                .ThenBy(r => r.RollNo)
                .Select(r => new ArchivedResultSummaryDto
                {
                    Id = r.Id,
                    ExamName = r.ExamName,
                    ArchivedAt = DateTime.SpecifyKind(r.ArchivedAt, DateTimeKind.Utc),
                    ArchivedYear = r.ArchivedYear,
                    ArchivedMonth = r.ArchivedMonth,
                    ClassName = r.ClassName,
                    StudentName = r.StudentName,
                    RollNo = r.RollNo,
                    ClassTeacherName = r.ClassTeacherName,
                    TotalObtained = r.TotalObtained,
                    TotalMax = r.TotalMax,
                    Percentage = r.Percentage,
                    Grade = r.Grade
                })
                .ToList();

            return Ok(new ArchivedResultsListDto
            {
                Years = years,
                Months = months,
                Exams = exams,
                Classes = classes,
                Results = results
            });
        }

        // GET /api/archived-results/{id}
        [HttpGet("{id}")]
        public IActionResult GetById(int id)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin" && me.Role != "vp")
                return Error(403, "Only the Admin or Principal / VP can view previous results.");

            var record = _db.ArchivedResults
                .Include(r => r.Marks)
                .FirstOrDefault(r => r.Id == id);
            if (record == null) return Error(404, "Archived result not found.");

            return Ok(new ArchivedResultDetailDto
            {
                Id = record.Id,
                ExamName = record.ExamName,
                ArchivedAt = DateTime.SpecifyKind(record.ArchivedAt, DateTimeKind.Utc),
                ArchivedYear = record.ArchivedYear,
                ArchivedMonth = record.ArchivedMonth,
                ClassName = record.ClassName,
                StudentName = record.StudentName,
                RollNo = record.RollNo,
                ClassTeacherName = record.ClassTeacherName,
                TotalObtained = record.TotalObtained,
                TotalMax = record.TotalMax,
                Percentage = record.Percentage,
                Grade = record.Grade,
                Remarks = record.Remarks,
                Marks = record.Marks
                    .OrderBy(m => m.Id)
                    .Select(m => new ArchivedResultMarkDto
                    {
                        SubjectName = m.SubjectName,
                        MaxMarks = m.MaxMarks,
                        Obtained = m.Obtained
                    })
                    .ToList()
            });
        }

        // POST /api/archived-results/snapshot -> Admin snapshots a completed class's current marks into history
        [HttpPost("snapshot")]
        public IActionResult Snapshot([FromBody] ArchiveSnapshotRequestDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin")
                return Error(403, "Only the Admin can archive exam results.");

            var schoolClass = _db.Classes
                .Include(c => c.ClassTeacher)
                .Include(c => c.Students)
                .Include(c => c.Assignments)
                .FirstOrDefault(c => c.Id == dto.ClassId);
            if (schoolClass == null) return Error(404, "Class not found.");

            string className = DtoMapper.ClassName(schoolClass);
            if (schoolClass.Assignments.Count == 0)
                return Error(409, $"Cannot archive {className}: no subjects are assigned yet.");
            if (schoolClass.Students.Count == 0)
                return Error(409, $"Cannot archive {className}: no students exist in this class.");

            var examName = string.IsNullOrWhiteSpace(dto.ExamName)
                ? ActiveExam.Name(_db)
                : dto.ExamName.Trim();
            if (examName.Length > SchoolSettings.ExamNameMaxLength)
                return Error(400, $"Exam name can be at most {SchoolSettings.ExamNameMaxLength} characters.");

            var studentIds = schoolClass.Students.Select(s => s.Id).ToList();
            var subjectIds = schoolClass.Assignments.Select(a => a.SubjectId).ToList();
            var markCount = _db.Marks.Count(m => studentIds.Contains(m.StudentId) && subjectIds.Contains(m.SubjectId));
            int expected = schoolClass.Students.Count * schoolClass.Assignments.Count;
            if (markCount < expected)
                return Error(409, $"Cannot archive {className}: marks are not entered for every student across all subjects.");

            int count = ResultArchiveHelper.SnapshotClass(_db, schoolClass, examName);
            return Ok(new
            {
                message = $"Archived {count} result card(s) for {className} ({examName}).",
                examName,
                className,
                archivedCount = count
            });
        }
    }
}
