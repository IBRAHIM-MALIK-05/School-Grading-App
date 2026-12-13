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

        // GET /api/archived-results?examName=...&className=...
        [HttpGet]
        public IActionResult List([FromQuery] string? examName, [FromQuery] string? className)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin" && me.Role != "vp")
                return Error(403, "Only the Admin or Principal / VP can view previous results.");

            var exams = _db.ArchivedResults
                .Select(r => r.ExamName)
                .Distinct()
                .OrderBy(e => e)
                .ToList();

            var cleanExam = examName?.Trim();
            var cleanClass = className?.Trim();

            var classQuery = _db.ArchivedResults.AsQueryable();
            if (!string.IsNullOrEmpty(cleanExam))
                classQuery = classQuery.Where(r => r.ExamName == cleanExam);

            var classes = classQuery
                .Select(r => r.ClassName)
                .Distinct()
                .OrderBy(c => c)
                .ToList();

            var query = classQuery;
            if (!string.IsNullOrEmpty(cleanClass))
                query = query.Where(r => r.ClassName == cleanClass);

            var results = query
                .OrderByDescending(r => r.ArchivedAt)
                .ThenBy(r => r.ClassName)
                .ThenBy(r => r.RollNo)
                .Select(r => new ArchivedResultSummaryDto
                {
                    Id = r.Id,
                    ExamName = r.ExamName,
                    ArchivedAt = DateTime.SpecifyKind(r.ArchivedAt, DateTimeKind.Utc),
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
