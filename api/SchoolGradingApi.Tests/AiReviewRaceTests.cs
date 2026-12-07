using System.Net;
using System.Net.Http.Json;
using MySql.Data.MySqlClient;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // A review is written from a snapshot of its inputs, outside any transaction (the AI call can take
    // seconds). These tests prove that a review written from old inputs is never left saved.
    //
    // 1) In flight: the fake AI holds its answer while an input changes -> 409, nothing saved.
    // 2) The final compare-and-save itself, with both orderings forced by real InnoDB locks (no sleeps:
    //    the test waits by watching information_schema):
    //    a) the marks save locks Saad's students row first -> the review waits for it, then sees the
    //       new mark -> 409, nothing saved
    //    b) the review locks Saad's row first -> the marks save waits for it; the review is saved
    //       (its inputs were still current), then the marks save clears it in its own transaction
    public class AiReviewRaceTests
    {
        public AiReviewRaceTests()
        {
            TestDatabase.Reset();
        }

        private static readonly int Physics9A = Seed.Assignment(Seed.Class9A, Seed.Physics);

        public static TheoryData<string> Changes => new TheoryData<string> { "mark", "exam", "subject", "class-subjects" };

        [Theory]
        [MemberData(nameof(Changes))]
        public async Task An_input_change_while_the_AI_is_writing_gives_409_and_saves_nothing(string change)
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            Assert.Equal(HttpStatusCode.OK, (await maryam.WriteReview(Seed.Saad)).StatusCode);   // an older review exists

            var called = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var release = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            api.Gemini.Respond = async (_, _) =>
            {
                called.TrySetResult();
                await release.Task;
                return FakeGemini.Text(FakeGemini.GoodReview);
            };
            var pending = maryam.WriteReview(Seed.Saad);
            await called.Task.WaitAsync(TimeSpan.FromSeconds(30));   // the AI is "writing" now

            // The change is not blocked: the review holds no lock while it waits for the AI
            HttpResponseMessage changed = change switch
            {
                "mark" => await (await api.LoginAs(Seed.Usman)).SaveMarks(Physics9A, new() { [Seed.Saad] = 42 }),
                "exam" => await (await api.LoginAs(Seed.Vp)).PutAsJsonAsync("/api/settings/exam-name", new { examName = "Pre-Board Exams", expectedExamName = "Final Term" }),
                "subject" => await (await api.LoginAs(Seed.Admin)).PutAsJsonAsync("/api/subjects/" + Seed.Biology, new { name = "Biology", maxMarks = 70 }),
                _ => await AddSubjectTo9A(await api.LoginAs(Seed.Admin)),
            };
            Assert.Equal(HttpStatusCode.OK, changed.StatusCode);
            Assert.Equal((null, null, null), TestDatabase.Review(Seed.Saad));   // the older review was cleared

            release.SetResult();
            var response = await pending;
            Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
            var json = await response.Json();
            Assert.Equal("reviewInputsChanged", json.GetProperty("code").GetString());
            Assert.Contains("Please try again", json.GetProperty("message").GetString());
            Assert.Equal((null, null, null), TestDatabase.Review(Seed.Saad));   // nothing saved

            // trying again writes a review from the new inputs
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Json(new { }, HttpStatusCode.InternalServerError));
            var retry = await maryam.WriteReview(Seed.Saad);
            Assert.Equal(HttpStatusCode.OK, retry.StatusCode);
            Assert.NotNull(TestDatabase.Review(Seed.Saad).Review);
        }

        private static async Task<HttpResponseMessage> AddSubjectTo9A(HttpClient admin)
        {
            var created = await admin.PostAsJsonAsync("/api/subjects", new { name = "Computer Science", maxMarks = 100 });
            int id = (await created.Json()).GetProperty("id").GetInt32();
            return await admin.PutAsJsonAsync("/api/classes/" + Seed.Class9A + "/assignments", new
            {
                classTeacherId = 5,
                subjectTeachers = new[] { new { subjectId = id, teacherId = (int?)6 } }
            });
        }

        [Fact]
        public async Task A_change_to_another_students_mark_does_not_stop_the_review()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            var called = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var release = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            api.Gemini.Respond = async (_, _) =>
            {
                called.TrySetResult();
                await release.Task;
                return FakeGemini.Text(FakeGemini.GoodReview);
            };
            var pending = maryam.WriteReview(Seed.Saad);
            await called.Task.WaitAsync(TimeSpan.FromSeconds(30));
            var usman = await api.LoginAs(Seed.Usman);
            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(Physics9A, new() { [Seed.Zara] = 52 })).StatusCode);
            release.SetResult();

            var response = await pending;
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            Assert.Equal("ai", TestDatabase.Review(Seed.Saad).Source);
        }

        // ---------------------------------------------------------------- the final step, ordering a

        [Fact]
        public async Task Marks_save_first_the_review_waits_for_it_and_saves_nothing()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            var usman = await api.LoginAs(Seed.Usman);
            Assert.Equal(HttpStatusCode.OK, (await maryam.WriteReview(Seed.Saad)).StatusCode);

            // The test holds Saad's Physics mark row, so the marks save stops while WRITING the mark:
            // by then it has cleared Saad's review and holds his students row (not committed yet).
            using var holder = TestDatabase.Open();
            using var hold = holder.BeginTransaction();
            using (var cmd = new MySqlCommand("SELECT Id FROM marks WHERE StudentId = " + Seed.Saad +
                                              " AND SubjectId = " + Seed.Physics + " FOR UPDATE", holder, hold))
            {
                cmd.ExecuteScalar();
            }
            var save = usman.SaveMarks(Physics9A, new() { [Seed.Saad] = 42 });
            await TestDatabase.WaitUntil(() => TestDatabase.RowLockWaits().Any(q => q.Contains("marks")),
                "the marks save to wait while writing Saad's mark");

            // The review reads the old (committed) marks, the AI answers at once, and the final step
            // has to wait for Saad's students row
            var review = maryam.WriteReview(Seed.Saad);
            await TestDatabase.WaitUntil(() => TestDatabase.RowLockWaits().Any(q => q.Contains("students")),
                "the review to wait for Saad's students row");
            Assert.False(save.IsCompleted);
            Assert.False(review.IsCompleted);

            hold.Rollback();   // release: the marks save commits first, then the review goes on

            Assert.Equal(HttpStatusCode.OK, (await save).StatusCode);
            var answer = await review;
            Assert.Equal(HttpStatusCode.Conflict, answer.StatusCode);
            Assert.Equal("reviewInputsChanged", (await answer.Json()).GetProperty("code").GetString());
            Assert.Equal((null, null, null), TestDatabase.Review(Seed.Saad));
            Assert.Equal(42, TestDatabase.Mark(Seed.Saad, Seed.Physics));
            Assert.Equal(2, api.Gemini.Calls.Count);
        }

        // ---------------------------------------------------------------- the final step, ordering b

        [Fact]
        public async Task Review_first_the_marks_save_waits_and_then_clears_the_review()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            var usman = await api.LoginAs(Seed.Usman);

            // When the AI answers, the test locks the school_settings TABLE. The review's final step
            // then takes Saad's students row and stops while re-reading its inputs (the exam name is
            // read last), still holding that row.
            using var tableLock = TestDatabase.Open();
            api.Gemini.Respond = (_, _) =>
            {
                TestDatabase.Execute(tableLock, "LOCK TABLES school_settings WRITE");
                return Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview));
            };
            var review = maryam.WriteReview(Seed.Saad);
            await TestDatabase.WaitUntil(() => TestDatabase.TableLockWaits().Any(q => q.Contains("school_settings")),
                "the review to wait while re-reading its inputs");
            Assert.Empty(TestDatabase.RowLockWaits());

            // A marks save for Saad (does not read school_settings) now has to wait for his row
            var save = usman.SaveMarks(Physics9A, new() { [Seed.Saad] = 42 });
            await TestDatabase.WaitUntil(() => TestDatabase.RowLockWaits().Any(q => q.Contains("students")),
                "the marks save to wait for Saad's students row");
            Assert.False(review.IsCompleted);
            Assert.False(save.IsCompleted);
            Assert.Equal(41, TestDatabase.Mark(Seed.Saad, Seed.Physics));

            TestDatabase.Execute(tableLock, "UNLOCK TABLES");   // release: the review finishes first

            var answer = await review;
            Assert.Equal(HttpStatusCode.OK, answer.StatusCode);   // its inputs were current when it was saved
            Assert.Equal("ai", (await answer.Json()).GetProperty("aiReviewSource").GetString());
            Assert.Equal(HttpStatusCode.OK, (await save).StatusCode);

            // ...and the marks save, committed after it, cleared it: no review of the old marks is left
            Assert.Equal((null, null, null), TestDatabase.Review(Seed.Saad));
            Assert.Equal(42, TestDatabase.Mark(Seed.Saad, Seed.Physics));
        }
    }
}
