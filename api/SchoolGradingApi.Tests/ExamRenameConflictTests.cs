using System.Net;
using System.Net.Http.Json;
using MySql.Data.MySqlClient;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // PUT /api/settings/exam-name with expectedExamName: two Principal / VP sessions (e.g. two browser
    // tabs) cannot silently overwrite each other. The name the VP saw is compared with the current one
    // under the settings-row lock; a mismatch is 409 "examChanged", and nothing is renamed or cleared.
    public class ExamRenameConflictTests
    {
        public ExamRenameConflictTests()
        {
            TestDatabase.Reset();
        }

        private static Task<HttpResponseMessage> Rename(HttpClient vp, string name, string? expected) =>
            vp.PutAsJsonAsync("/api/settings/exam-name", new { examName = name, expectedExamName = expected });

        private static string ExamInDb() => (string)TestDatabase.Scalar("SELECT exam_name FROM school_settings WHERE Id = 1")!;
        private static string? ResultDateInDb() =>
            TestDatabase.Scalar("SELECT DATE_FORMAT(ResultDate, '%Y-%m-%d') FROM school_settings WHERE Id = 1") as string;

        [Fact]
        public async Task A_rename_from_an_outdated_tab_gives_409_and_changes_nothing()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            string resultDate = DateTime.UtcNow.AddDays(30).ToString("yyyy-MM-dd");
            var tabA = await api.LoginAs(Seed.Vp);
            var tabB = await api.LoginAs(Seed.Vp);
            Assert.Equal(HttpStatusCode.OK, (await tabA.PutAsJsonAsync("/api/settings/result-date", new { resultDate, expectedResultDate = (string?)null })).StatusCode);

            // Both tabs show "Final Term". Tab A renames it first.
            Assert.Equal(HttpStatusCode.OK, (await Rename(tabA, "Mid-Term", "Final Term")).StatusCode);
            var maryam = await api.LoginAs(Seed.Maryam);
            Assert.Equal(HttpStatusCode.OK, (await maryam.WriteReview(Seed.Saad)).StatusCode);   // a review for "Mid-Term"
            var review = TestDatabase.Review(Seed.Saad);
            Assert.NotNull(review.Review);

            // Tab B still shows "Final Term": refused, with the current name
            var stale = await Rename(tabB, "Pre-Board Exams", "Final Term");
            Assert.Equal(HttpStatusCode.Conflict, stale.StatusCode);
            var json = await stale.Json();
            Assert.Equal("examChanged", json.GetProperty("code").GetString());
            Assert.Equal("Mid-Term", json.GetProperty("examName").GetString());
            Assert.Contains("Nothing was renamed", json.GetProperty("message").GetString());
            Assert.Equal("Mid-Term", ExamInDb());                    // not renamed
            Assert.Equal(review, TestDatabase.Review(Seed.Saad));     // no review cleared
            Assert.Equal(resultDate, ResultDateInDb());              // Result Date untouched

            // Tab B confirms against the current name: now it is renamed (and reviews are cleared)
            var confirmed = await Rename(tabB, "Pre-Board Exams", "Mid-Term");
            Assert.Equal(HttpStatusCode.OK, confirmed.StatusCode);
            Assert.Equal("Pre-Board Exams", (await confirmed.Json()).GetProperty("examName").GetString());
            Assert.Equal("Pre-Board Exams", ExamInDb());
            Assert.Equal((null, null, null), TestDatabase.Review(Seed.Saad));
            Assert.Equal(resultDate, ResultDateInDb());
        }

        [Fact]
        public async Task A_rename_without_the_name_the_VP_saw_is_refused()
        {
            await using var api = new ApiFactory();
            var vp = await api.LoginAs(Seed.Vp);
            var response = await vp.PutAsJsonAsync("/api/settings/exam-name", new { examName = "Mid-Term" });
            Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
            var message = (await response.Json()).GetProperty("message").GetString();
            Assert.Contains("expectedExamName", message);
            Assert.Contains("Please update the app", message);   // an old app build: reloading does not help
            Assert.Equal("Final Term", ExamInDb());
            Assert.Equal(HttpStatusCode.BadRequest, (await Rename(vp, "Mid-Term", "   ")).StatusCode);
            Assert.Equal("Final Term", ExamInDb());
        }

        [Fact]
        public async Task Two_simultaneous_renames_from_the_same_starting_name_one_wins_one_gets_409()
        {
            await using var api = new ApiFactory();
            var tabA = await api.LoginAs(Seed.Vp);
            var tabB = await api.LoginAs(Seed.Vp);

            // Hold the settings row so both renames are inside their transaction, waiting for the lock
            using var holder = TestDatabase.Open();
            using var hold = holder.BeginTransaction();
            using (var cmd = new MySqlCommand("SELECT Id FROM school_settings WHERE Id = 1 FOR UPDATE", holder, hold))
            {
                cmd.ExecuteScalar();
            }
            var a = Rename(tabA, "Mid-Term", "Final Term");
            var b = Rename(tabB, "Pre-Board Exams", "Final Term");
            await TestDatabase.WaitUntil(() => TestDatabase.RowLockWaits().Count(q => q.Contains("school_settings")) == 2,
                "both renames to wait for the school_settings row");
            hold.Rollback();

            var answers = await Task.WhenAll(a, b);
            var statuses = answers.Select(r => r.StatusCode).OrderBy(s => s).ToList();
            Assert.Equal(new[] { HttpStatusCode.OK, HttpStatusCode.Conflict }, statuses);
            var winner = answers[0].StatusCode == HttpStatusCode.OK ? "Mid-Term" : "Pre-Board Exams";
            var loser = answers.Single(r => r.StatusCode == HttpStatusCode.Conflict);
            Assert.Equal(winner, (await loser.Json()).GetProperty("examName").GetString());
            Assert.Equal(winner, ExamInDb());
        }
    }
}
