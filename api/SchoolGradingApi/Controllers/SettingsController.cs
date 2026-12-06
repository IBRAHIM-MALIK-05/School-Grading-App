using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.Dtos;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Controllers
{
    // School-wide settings, set by the Principal / VP only:
    //  - the Result Date
    //  - the active exam name (which exam the marks and result cards belong to)
    [Route("api/settings")]
    public class SettingsController : AppControllerBase
    {
        public SettingsController(AppDbContext db) : base(db)
        {
        }

        // The single settings row (Id = 1). Created if it is missing, so the API never crashes.
        private SchoolSettings LoadSettings()
        {
            var settings = _db.SchoolSettings.Include(s => s.UpdatedByUser).FirstOrDefault(s => s.Id == 1);
            if (settings == null)
            {
                settings = new SchoolSettings { Id = 1, ExamName = SchoolSettings.DefaultExamName };
                _db.SchoolSettings.Add(settings);
                _db.SaveChanges();
            }
            return settings;
        }

        private ResultDateDto ToDto(SchoolSettings settings)
        {
            // Classes that are not deleted (the soft-delete query filter leaves deleted ones out)
            var classIds = _db.Classes.Select(c => c.Id);
            return new ResultDateDto
            {
                ResultDate = settings.ResultDate,
                DaysRemaining = settings.ResultDate == null ? null : SchoolClock.DaysUntil(settings.ResultDate.Value),
                Today = SchoolClock.Today,
                UpdatedByName = settings.UpdatedByUser?.FullName,
                UpdatedAt = settings.UpdatedAt,
                ExamName = ActiveExam.Clean(settings.ExamName),
                MarksCount = _db.Marks.Count(m => classIds.Contains(m.Student!.ClassId)),
                PublishedClassCount = _db.Classes.Count(c => c.ResultsPublishedAt != null)
            };
        }

        // 32) GET /api/settings/result-date  -> everyone who is logged in can see it
        [HttpGet("result-date")]
        public IActionResult GetResultDate()
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            return Ok(ToDto(LoadSettings()));
        }

        // 33) PUT /api/settings/result-date  -> ONLY the Principal / VP sets, changes or clears it
        [HttpPut("result-date")]
        public IActionResult SetResultDate(SetResultDateDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "vp") return Error(403, "Only the Principal / VP can set the Result Date.");

            if (dto.ResultDate != null && dto.ResultDate.Value < SchoolClock.Today)
                return Error(400, "The Result Date cannot be in the past.");

            var settings = LoadSettings();
            settings.ResultDate = dto.ResultDate;
            settings.UpdatedByUserId = me.Id;
            settings.UpdatedByUser = me;
            settings.UpdatedAt = DateTime.UtcNow;
            _db.SaveChanges();

            return Ok(ToDto(settings));
        }

        // 33b) PUT /api/settings/exam-name  -> ONLY the Principal / VP changes the active exam name.
        //      { "examName": "Pre-Board Exams" }. The Result Date is not touched.
        //      It is one school-wide label: the marks and result cards that exist are relabelled.
        [HttpPut("exam-name")]
        public IActionResult SetExamName(SetExamNameDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "vp") return Error(403, "Only the Principal / VP can set the exam name.");

            string name = (dto.ExamName ?? "").Trim();
            if (name.Length == 0)
                return Error(400, "Exam name cannot be empty.");
            if (name.Length > SchoolSettings.ExamNameMaxLength)
                return Error(400, "Exam name can be at most " + SchoolSettings.ExamNameMaxLength + " characters.");

            // Rename under the settings-row lock that a final marks submission also takes
            // (ActiveExam.LockAndRead): if a teacher's submission is being written right now,
            // the rename waits until it is committed; a submission that comes after the rename
            // sees the new name and is refused with 409 "examChanged".
            using (var transaction = _db.Database.BeginTransaction(IsolationLevel.ReadCommitted))
            {
                string oldName = ActiveExam.LockAndRead(_db);
                // Every Performance Review names the exam: a new name clears them all (same transaction)
                if (oldName != name) AiReviewCache.InvalidateAll(_db);
                var settings = LoadSettings();
                settings.ExamName = name;
                settings.UpdatedByUserId = me.Id;
                settings.UpdatedByUser = me;
                settings.UpdatedAt = DateTime.UtcNow;
                _db.SaveChanges();
                transaction.Commit();
            }

            return Ok(ToDto(LoadSettings()));
        }
    }
}
