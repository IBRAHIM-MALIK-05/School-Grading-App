using System.Data;
using System.Globalization;
using System.Text.Json;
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
        //     { "resultDate": "2026-12-03" or null, "expectedResultDate": "<the date the VP saw>" or null }
        //     expectedResultDate is required (null = "it was not set"). If another VP session changed
        //     the date meanwhile, nothing is saved: 409 "resultDateChanged" with the current date.
        //     Only the date (and who / when) is written: the exam name is never touched here.
        //     The check compares VALUES: if another session changed the date and then changed it back
        //     to the date this VP saw, the save is accepted (the VP decided on the current date).
        [HttpPut("result-date")]
        public IActionResult SetResultDate(SetResultDateDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "vp") return Error(403, "Only the Principal / VP can set the Result Date.");

            if (dto.ResultDate != null && dto.ResultDate.Value < SchoolClock.Today)
                return Error(400, "The Result Date cannot be in the past.");

            // The date the VP saw: missing is NOT the same as null ("not set")
            DateOnly? expected;
            switch (dto.ExpectedResultDate.ValueKind)
            {
                case JsonValueKind.Undefined:
                    // e.g. an app built before this check: it must be updated (reloading does not help)
                    return Error(400, "Nothing was saved: the Result Date you saw is missing (expectedResultDate: " +
                                      "the date, or null if none was set). This version of the app is out of date. " +
                                      "Please update the app and try again.");
                case JsonValueKind.Null:
                    expected = null;
                    break;
                case JsonValueKind.String when DateOnly.TryParseExact(dto.ExpectedResultDate.GetString(), "yyyy-MM-dd",
                    CultureInfo.InvariantCulture, DateTimeStyles.None, out var seen):
                    expected = seen;
                    break;
                default:
                    return Error(400, "expectedResultDate must be a date (yyyy-MM-dd) or null.");
            }

            // Compare and write under the settings-row lock (the same row the exam rename and a final
            // marks submission lock): two saves cannot both pass the check. The loser waits for the
            // winner's commit, then sees the new date and changes nothing.
            using (var transaction = _db.Database.BeginTransaction(IsolationLevel.ReadCommitted))
            {
                DateOnly? current = LockAndReadResultDate();
                if (current != expected)
                {
                    transaction.Rollback();
                    return StatusCode(409, new
                    {
                        message = "The Result Date was changed to " + DateText(current) + " in another session (you saw " +
                                  DateText(expected) + "). Nothing was saved. Check the current date and confirm your change again.",
                        code = "resultDateChanged",
                        resultDate = current
                    });
                }
                var settings = LoadSettings();
                settings.ResultDate = dto.ResultDate;
                settings.UpdatedByUserId = me.Id;
                settings.UpdatedByUser = me;
                settings.UpdatedAt = DateTime.UtcNow;
                _db.SaveChanges();   // EF writes only the changed columns: exam_name is not in the UPDATE
                transaction.Commit();
            }

            return Ok(ToDto(LoadSettings()));
        }

        // Inside a transaction: lock the settings row (SELECT ... FOR UPDATE) and read the Result Date.
        // A locking read always sees the latest committed value. null = not set (or no row yet).
        private DateOnly? LockAndReadResultDate()
        {
            string? text = _db.Database
                .SqlQueryRaw<string>("SELECT DATE_FORMAT(ResultDate, '%Y-%m-%d') AS `Value` FROM school_settings WHERE Id = 1 FOR UPDATE")
                .AsEnumerable()
                .FirstOrDefault();
            return text == null ? null : DateOnly.ParseExact(text, "yyyy-MM-dd", CultureInfo.InvariantCulture);
        }

        private static string DateText(DateOnly? date) =>
            date == null ? "not set" : date.Value.ToString("ddd d MMM yyyy", CultureInfo.InvariantCulture);

        // 33b) PUT /api/settings/exam-name  -> ONLY the Principal / VP changes the active exam name.
        //      { "examName": "Pre-Board Exams", "expectedExamName": "Final Term" }. The Result Date
        //      is not touched. It is one school-wide label: the marks and result cards that exist are
        //      relabelled. expectedExamName = the name the VP saw: if the exam was renamed meanwhile
        //      (another tab / session), nothing changes and the answer is 409 "examChanged" with the
        //      current name, so the VP can confirm the change against it.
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
            string expected = (dto.ExpectedExamName ?? "").Trim();
            if (expected.Length == 0)
                return Error(400, "Nothing was renamed: the exam name you saw is missing (expectedExamName). " +
                                  "This version of the app is out of date. Please update the app and try again.");

            // Rename under the settings-row lock that a final marks submission also takes
            // (ActiveExam.LockAndRead): if a teacher's submission is being written right now,
            // the rename waits until it is committed; a submission that comes after the rename
            // sees the new name and is refused with 409 "examChanged".
            using (var transaction = _db.Database.BeginTransaction(IsolationLevel.ReadCommitted))
            {
                string oldName = ActiveExam.LockAndRead(_db);
                // Renamed by someone else since the VP looked (checked under the lock, so two
                // renames cannot both pass): change nothing, clear no review, say what it is now
                if (oldName != expected)
                {
                    transaction.Rollback();
                    return StatusCode(409, new
                    {
                        message = "The active exam was changed to \"" + oldName + "\" in another session (you saw \"" +
                                  expected + "\"). Nothing was renamed. Check the current exam and confirm your change again.",
                        code = "examChanged",
                        examName = oldName
                    });
                }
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
