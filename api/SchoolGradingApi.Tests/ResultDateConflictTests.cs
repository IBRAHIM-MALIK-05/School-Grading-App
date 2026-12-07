using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using MySql.Data.MySqlClient;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // PUT /api/settings/result-date with expectedResultDate: two Principal / VP sessions (e.g. two
    // browser tabs) cannot silently overwrite each other's Result Date. The date the VP saw ("null" =
    // not set) is compared with the current one under the settings-row lock; a mismatch is 409
    // "resultDateChanged" with the current date, and nothing changes (not the date, not the exam name).
    //
    // Both database orderings are forced with real InnoDB locks (no sleeps, no timing):
    //  - sequential: the winner has committed before the loser's check runs
    //  - overlapping: the loser's check runs while the winner's write is NOT committed yet: the test
    //    holds the VP's users row, so the winner stops inside its transaction (its UPDATE of
    //    school_settings.UpdatedByUserId waits for the foreign-key check) while holding the settings
    //    row; the loser then has to wait for that row and only sees the winner's committed date.
    public class ResultDateConflictTests
    {
        public ResultDateConflictTests()
        {
            TestDatabase.Reset();
        }

        private const int VpUserId = 2;

        // a date some days ahead (the API refuses past dates); null = not set
        private static string? Day(int? daysAhead) =>
            daysAhead == null ? null : DateTime.UtcNow.Date.AddDays(daysAhead.Value).ToString("yyyy-MM-dd");

        private static Task<HttpResponseMessage> Save(HttpClient vp, string? date, string? expected) =>
            vp.PutAsJsonAsync("/api/settings/result-date", new { resultDate = date, expectedResultDate = expected });

        private static string? DateInDb() =>
            TestDatabase.Scalar("SELECT DATE_FORMAT(ResultDate, '%Y-%m-%d') FROM school_settings WHERE Id = 1") as string;

        private static string ExamInDb() =>
            (string)TestDatabase.Scalar("SELECT exam_name FROM school_settings WHERE Id = 1")!;

        // The starting date, written directly (UpdatedByUserId NULL: the winner's save then changes
        // that column, so InnoDB checks the foreign key - the overlap test relies on it)
        private static void StartWith(string? date)
        {
            using var c = TestDatabase.Open();
            using var cmd = new MySqlCommand(
                "UPDATE school_settings SET ResultDate = @d, UpdatedByUserId = NULL, UpdatedAt = NULL WHERE Id = 1", c);
            cmd.Parameters.AddWithValue("@d", date == null ? DBNull.Value : date);
            cmd.ExecuteNonQuery();
        }

        private static string? DateOf(JsonElement json) =>
            json.GetProperty("resultDate").ValueKind == JsonValueKind.Null ? null : json.GetProperty("resultDate").GetString();

        // start, what the winner saves, what the loser (who also saw "start") tries; days ahead, null = not set
        public static TheoryData<int?, int?, int?> Transitions => new TheoryData<int?, int?, int?>
        {
            { null, 10, 20 },   // not set -> a date
            { 10, 15, 20 },     // a date -> another date
            { 10, null, 20 },   // a date -> cleared
            { 10, 15, null },   // the loser tries to clear it
        };

        private static async Task AssertLoserRefused(HttpResponseMessage loser, string? winnerDate)
        {
            Assert.Equal(HttpStatusCode.Conflict, loser.StatusCode);
            var json = await loser.Json();
            Assert.Equal("resultDateChanged", json.GetProperty("code").GetString());
            Assert.Equal(winnerDate, DateOf(json));   // the current date (or null) is sent back
            Assert.Contains("Nothing was saved", json.GetProperty("message").GetString());
        }

        [Theory]
        [MemberData(nameof(Transitions))]
        public async Task Sequential_the_second_VP_tab_gets_409_and_changes_nothing_then_retries_on_purpose(
            int? start, int? winner, int? loser)
        {
            await using var api = new ApiFactory();
            StartWith(Day(start));
            var tabA = await api.LoginAs(Seed.Vp);
            var tabB = await api.LoginAs(Seed.Vp);

            var won = await Save(tabA, Day(winner), Day(start));
            Assert.Equal(HttpStatusCode.OK, won.StatusCode);
            Assert.Equal(Day(winner), DateOf(await won.Json()));

            // tab B still shows "start"
            await AssertLoserRefused(await Save(tabB, Day(loser), Day(start)), Day(winner));
            Assert.Equal(Day(winner), DateInDb());          // not overwritten
            Assert.Equal("Final Term", ExamInDb());         // the exam name is never touched

            // tab B confirms against the current date: saved
            var retry = await Save(tabB, Day(loser), Day(winner));
            Assert.Equal(HttpStatusCode.OK, retry.StatusCode);
            Assert.Equal(Day(loser), DateInDb());
            Assert.Equal("Final Term", ExamInDb());
        }

        [Theory]
        [MemberData(nameof(Transitions))]
        public async Task Overlapping_the_loser_waits_for_the_uncommitted_winner_and_gets_409(
            int? start, int? winner, int? loser)
        {
            await using var api = new ApiFactory();
            StartWith(Day(start));
            var tabA = await api.LoginAs(Seed.Vp);
            var tabB = await api.LoginAs(Seed.Vp);

            using var holder = TestDatabase.Open();
            using var hold = holder.BeginTransaction();
            using (var cmd = new MySqlCommand("SELECT Id FROM users WHERE Id = " + VpUserId + " FOR UPDATE", holder, hold))
            {
                cmd.ExecuteScalar();
            }

            // the winner locks the settings row, writes, and stops at the foreign-key check
            var a = Save(tabA, Day(winner), Day(start));
            await TestDatabase.WaitUntil(() => TestDatabase.RowLockWaits().Count == 1,
                "the winner to stop inside its transaction (foreign-key check on users)");
            // the loser now has to wait for the settings row the winner holds
            var b = Save(tabB, Day(loser), Day(start));
            await TestDatabase.WaitUntil(() => TestDatabase.RowLockWaits().Count == 2,
                "the loser to wait for the school_settings row");
            Assert.False(a.IsCompleted);
            Assert.False(b.IsCompleted);
            Assert.Equal(Day(start), DateInDb());   // nothing committed yet

            hold.Rollback();   // release: the winner commits, then the loser checks

            Assert.Equal(HttpStatusCode.OK, (await a).StatusCode);
            await AssertLoserRefused(await b, Day(winner));
            Assert.Equal(Day(winner), DateInDb());
            Assert.Equal("Final Term", ExamInDb());
        }

        // The documented contract compares values, not versions: a change that was changed back
        // before this VP saved leaves the date the VP saw, so the VP's save is accepted.
        [Fact]
        public async Task Changed_and_changed_back_is_accepted_because_the_contract_compares_values()
        {
            await using var api = new ApiFactory();
            StartWith(Day(10));
            var tabA = await api.LoginAs(Seed.Vp);
            var tabB = await api.LoginAs(Seed.Vp);

            Assert.Equal(HttpStatusCode.OK, (await Save(tabA, Day(15), Day(10))).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await Save(tabA, Day(10), Day(15))).StatusCode);   // back again
            var b = await Save(tabB, Day(20), Day(10));   // tab B saw "day 10", and it is day 10 now
            Assert.Equal(HttpStatusCode.OK, b.StatusCode);
            Assert.Equal(Day(20), DateInDb());
            Assert.Equal("Final Term", ExamInDb());
        }

        [Fact]
        public async Task The_date_the_VP_saw_is_required_and_null_is_not_the_same_as_missing()
        {
            await using var api = new ApiFactory();
            StartWith(Day(10));
            var vp = await api.LoginAs(Seed.Vp);

            // missing -> 400, nothing changes
            var missing = await vp.PutAsJsonAsync("/api/settings/result-date", new { resultDate = Day(20) });
            Assert.Equal(HttpStatusCode.BadRequest, missing.StatusCode);
            var message = (await missing.Json()).GetProperty("message").GetString();
            Assert.Contains("expectedResultDate", message);
            Assert.Contains("Please update the app", message);   // an old app build: reloading does not help
            Assert.Equal(Day(10), DateInDb());

            // not a date -> 400
            var bad = await vp.PutAsJsonAsync("/api/settings/result-date", new { resultDate = Day(20), expectedResultDate = "21/12/2026" });
            Assert.Equal(HttpStatusCode.BadRequest, bad.StatusCode);
            Assert.Equal(Day(10), DateInDb());

            // explicitly null ("I saw: not set") while a date is set -> 409, not a 400
            await AssertLoserRefused(await Save(vp, Day(20), null), Day(10));
            Assert.Equal(Day(10), DateInDb());

            // the right expected date -> saved; clearing works the same way
            Assert.Equal(HttpStatusCode.OK, (await Save(vp, Day(20), Day(10))).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await Save(vp, null, Day(20))).StatusCode);
            Assert.Null(DateInDb());
            Assert.Equal("Final Term", ExamInDb());
        }

        [Fact]
        public async Task A_Result_Date_conflict_and_an_exam_rename_do_not_touch_each_other()
        {
            await using var api = new ApiFactory();
            var vp = await api.LoginAs(Seed.Vp);
            Assert.Equal(HttpStatusCode.OK, (await Save(vp, Day(10), null)).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await vp.PutAsJsonAsync("/api/settings/exam-name",
                new { examName = "Mid-Term", expectedExamName = "Final Term" })).StatusCode);
            Assert.Equal(Day(10), DateInDb());                 // the rename kept the date

            await AssertLoserRefused(await Save(vp, Day(20), null), Day(10));
            Assert.Equal("Mid-Term", ExamInDb());              // the refused date save kept the exam
            Assert.Equal(HttpStatusCode.OK, (await Save(vp, Day(20), Day(10))).StatusCode);
            Assert.Equal("Mid-Term", ExamInDb());              // so did the successful one
        }
    }
}
