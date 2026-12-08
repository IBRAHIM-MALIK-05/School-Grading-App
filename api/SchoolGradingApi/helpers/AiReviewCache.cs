using System.Data;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;

namespace SchoolGradingApi.helpers
{
    // The saved Performance Review (students.ai_review, ai_review_source, ai_review_updated_at):
    // saving a new one, and clearing old ones when their inputs change.
    //
    // HOW A LATE REVIEW IS STOPPED (the "stale write" guard)
    // Writing a review takes a few seconds (the AI call happens OUTSIDE any transaction, so no
    // lock is held while waiting). Meanwhile a teacher may change a mark, the VP may rename the
    // exam, the Admin may change a subject... Two rules make sure an old review never stays saved:
    //
    //  1) Every writer that changes an input clears the reviews of the students it affects, with
    //     an UPDATE of their students rows, in the SAME transaction as its own change
    //     (Invalidate / InvalidateClasses / InvalidateAll below).
    //  2) SaveIfUnchanged locks the student's row (SELECT ... FOR UPDATE), reads the inputs again
    //     and saves only if they are exactly the ones the review was written from - all in one
    //     transaction.
    //
    // Both sides need the same students row lock, so they cannot overlap:
    //  - the writer got there first: the review waits until the writer commits, then sees the new
    //    inputs -> nothing is saved (409, please try again)
    //  - the review got there first: the writer waits until the review is saved, then clears it
    //    in its own transaction. Its new marks are committed together with the clearing, so a
    //    review written from the old marks is never left behind.
    // A writer always takes its other locks (teaching_assignments, school_settings) BEFORE the
    // students rows, and the review takes only the students row, so they never deadlock.
    public static class AiReviewCache
    {
        // Saves the review if its inputs are still current. Returns the saved time (UTC), or null
        // when the inputs changed meanwhile (nothing saved). Needs no transaction from the caller.
        public static DateTime? SaveIfUnchanged(AppDbContext db, ReviewInputs writtenFrom, string text, string source)
        {
            using var transaction = db.Database.BeginTransaction(IsolationLevel.ReadCommitted);

            // 1) Lock the student's row until Commit / rollback
            var locked = db.Database
                .SqlQueryRaw<int>("SELECT Id AS `Value` FROM students WHERE Id = {0} FOR UPDATE", writtenFrom.StudentId)
                .AsEnumerable()
                .ToList();
            if (locked.Count == 0) return null;   // the student was deleted meanwhile

            // 2) Same inputs as before? (READ COMMITTED: each read sees the latest committed data.
            //    Any writer that could change them is now waiting for this row.)
            var now = ReviewInputs.Read(db, writtenFrom.StudentId);
            if (now == null || now.Fingerprint != writtenFrom.Fingerprint) return null;   // rolled back

            // 3) Save review + source + time + version together. Seconds only: DATETIME column.
            var updatedAt = DateTime.UtcNow;
            updatedAt = new DateTime(updatedAt.Ticks - updatedAt.Ticks % TimeSpan.TicksPerSecond, DateTimeKind.Utc);
            db.Database.ExecuteSqlRaw(
                "UPDATE students SET ai_review = {0}, ai_review_source = {1}, ai_review_updated_at = {2}, ai_review_version = {3} WHERE Id = {4}",
                text, source, updatedAt, entities.Student.CurrentReviewVersion, writtenFrom.StudentId);
            transaction.Commit();
            return updatedAt;
        }

        // ----- clearing (call inside the writer's transaction, after its other locks) -----

        // These students' reviews are out of date (their marks or submitted state changed)
        public static void Invalidate(AppDbContext db, IEnumerable<int> studentIds)
        {
            // Lowest Id first: rows are always locked in the same order
            foreach (int id in studentIds.Distinct().OrderBy(id => id))
            {
                db.Database.ExecuteSql(
                    $"UPDATE students SET ai_review = NULL, ai_review_source = NULL, ai_review_updated_at = NULL, ai_review_version = NULL WHERE Id = {id}");
            }
        }

        // Every student of these classes (a subject was added to / removed from the class, a subject
        // was renamed or its maximum changed, or the class's submitted state was reset).
        // IgnoreQueryFilters: soft-deleted classes too, so a restored class shows no stale review.
        public static void InvalidateClasses(AppDbContext db, IEnumerable<int> classIds)
        {
            var classList = classIds.Distinct().ToList();
            if (classList.Count == 0) return;
            var ids = db.Students.IgnoreQueryFilters()
                .Where(s => classList.Contains(s.ClassId))
                .Select(s => s.Id)
                .ToList();
            Invalidate(db, ids);
        }

        // Every student (the active exam was renamed)
        public static void InvalidateAll(AppDbContext db)
        {
            db.Database.ExecuteSqlRaw(
                "UPDATE students SET ai_review = NULL, ai_review_source = NULL, ai_review_updated_at = NULL, ai_review_version = NULL ORDER BY Id");
        }

        // Locks the subjects (teaching_assignments rows) of these classes - the first lock a writer
        // takes, in the same order as a marks save - and then clears their students' reviews.
        public static void LockClassesAndInvalidate(AppDbContext db, IEnumerable<int> classIds)
        {
            var classList = classIds.Distinct().OrderBy(id => id).ToList();
            foreach (int classId in classList)
            {
                db.Database
                    .SqlQuery<int>($"SELECT Id AS `Value` FROM teaching_assignments WHERE ClassId = {classId} ORDER BY Id FOR UPDATE")
                    .AsEnumerable()
                    .ToList();
            }
            InvalidateClasses(db, classList);
        }
    }
}
