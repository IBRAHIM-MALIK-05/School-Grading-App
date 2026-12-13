using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.Dtos;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Controllers
{
    // Admin > Subjects: list, add, rename / change max marks, delete (only if unused)
    [Route("api/subjects")]
    public class SubjectsController : AppControllerBase
    {
        public SubjectsController(AppDbContext db) : base(db)
        {
        }

        // 18) GET /api/subjects  -> every subject + in how many classes it is taught
        [HttpGet]
        public IActionResult GetAll()
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can manage classes and subjects.");

            var activeCounts = _db.Classes
                .SelectMany(c => c.Assignments)
                .GroupBy(a => a.SubjectId)
                .Select(g => new { SubjectId = g.Key, Count = g.Count() })
                .ToDictionary(x => x.SubjectId, x => x.Count);
            var anyAssignedIds = _db.TeachingAssignments.Select(a => a.SubjectId).Distinct().ToHashSet();
            var markedIds = _db.Marks.Select(m => m.SubjectId).Distinct().ToHashSet();

            var subjects = _db.Subjects
                .OrderBy(s => s.Name)
                .ToList()
                .Select(s =>
                {
                    int classCount = activeCounts.GetValueOrDefault(s.Id);
                    return new SubjectDto
                    {
                        Id = s.Id,
                        Name = s.Name,
                        MaxMarks = s.MaxMarks,
                        ClassCount = classCount,
                        DeleteBlocker = GetDeleteBlocker(
                            s.Name,
                            classCount,
                            anyAssignedIds.Contains(s.Id),
                            markedIds.Contains(s.Id))
                    };
                })
                .ToList();
            return Ok(subjects);
        }

        // 20) POST /api/subjects  -> Admin adds a subject (e.g. "Computer Science", out of 100)
        [HttpPost]
        public IActionResult Create(SaveSubjectDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can add subjects.");

            var name = (dto.Name ?? "").Trim();
            var problem = CheckSubject(name, dto.MaxMarks, null);
            if (problem != null) return problem;

            var subject = new Subject { Name = name, MaxMarks = dto.MaxMarks };
            _db.Subjects.Add(subject);
            if (!TrySaveChanges()) return SavedAtTheSameTime();   // same name added at this moment
            return StatusCode(201, ToDto(subject));
        }

        // 21) PUT /api/subjects/{id}  -> Admin renames a subject or changes its maximum marks
        [HttpPut("{id}")]
        public IActionResult Edit(int id, SaveSubjectDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can edit subjects.");

            var subject = _db.Subjects.FirstOrDefault(s => s.Id == id);
            if (subject == null) return Error(404, "Subject not found.");

            var name = (dto.Name ?? "").Trim();
            var problem = CheckSubject(name, dto.MaxMarks, id);
            if (problem != null) return problem;

            // Subject.MaxMarks is the catalog default for future class assignments; changing it
            // does not overwrite class-specific TeachingAssignment.MaxMarks values.
            using var transaction = _db.Database.BeginTransaction(System.Data.IsolationLevel.ReadCommitted);
            if (subject.Name != name)
            {
                var classIds = _db.TeachingAssignments.Where(a => a.SubjectId == id).Select(a => a.ClassId).ToList();
                AiReviewCache.LockClassesAndInvalidate(_db, classIds);
            }
            subject.Name = name;
            subject.MaxMarks = dto.MaxMarks;
            if (!TrySaveChanges()) return SavedAtTheSameTime();   // same name saved at this moment
            transaction.Commit();
            return Ok(ToDto(subject));
        }

        // 22) DELETE /api/subjects/{id}  -> only a subject that is not taught in any class and has no marks
        [HttpDelete("{id}")]
        public IActionResult Delete(int id)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can delete subjects.");

            var subject = _db.Subjects.FirstOrDefault(s => s.Id == id);
            if (subject == null) return Error(404, "Subject not found.");

            int classCount = _db.Classes.Count(c => c.Assignments.Any(a => a.SubjectId == id));
            string? blocker = GetDeleteBlocker(
                subject.Name,
                classCount,
                _db.TeachingAssignments.Any(a => a.SubjectId == id),
                _db.Marks.Any(m => m.SubjectId == id));
            if (blocker != null)
                return Error(409, blocker);

            _db.Subjects.Remove(subject);
            _db.SaveChanges();
            return Ok(new { message = subject.Name + " was deleted." });
        }

        // ----- helpers -----

        private static string? GetDeleteBlocker(string subjectName, int activeClassCount, bool hasAnyAssignments, bool hasMarks)
        {
            if (activeClassCount > 0)
                return subjectName + " is taught in " + activeClassCount + " class(es). " +
                       "Remove it from those classes first.";
            if (hasAnyAssignments)
                return subjectName + " is still used by a deleted class (kept so it can be restored), " +
                       "so it cannot be deleted.";
            if (hasMarks)
                return subjectName + " already has marks, so it cannot be deleted.";
            return null;
        }

        // Name required, not too long, unique (ignoring upper/lower case); max marks 1..1000
        private IActionResult? CheckSubject(string name, int maxMarks, int? thisId)
        {
            if (name == "") return Error(400, "Subject name is required.");
            if (name.Length > SaveSubjectDto.MaxNameLength)
                return Error(400, "Subject name can be at most " + SaveSubjectDto.MaxNameLength + " characters.");
            if (maxMarks < 1 || maxMarks > SaveSubjectDto.HighestMaxMarks)
                return Error(400, "Maximum marks must be between 1 and " + SaveSubjectDto.HighestMaxMarks + ".");

            var lower = name.ToLower();
            var duplicate = _db.Subjects.FirstOrDefault(s => s.Name.ToLower() == lower && s.Id != thisId);
            if (duplicate != null) return Error(409, "A subject called " + duplicate.Name + " already exists.");
            return null;
        }

        private SubjectDto ToDto(Subject s)
        {
            int classCount = _db.Classes.Count(c => c.Assignments.Any(a => a.SubjectId == s.Id));
            return new SubjectDto
            {
                Id = s.Id,
                Name = s.Name,
                MaxMarks = s.MaxMarks,
                // Same count as GET /api/subjects: deleted classes are not counted
                ClassCount = classCount,
                DeleteBlocker = GetDeleteBlocker(
                    s.Name,
                    classCount,
                    _db.TeachingAssignments.Any(a => a.SubjectId == s.Id),
                    _db.Marks.Any(m => m.SubjectId == s.Id))
            };
        }
    }
}
