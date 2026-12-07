using System.Net;
using System.Text.Json;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // POST /api/students/{id}/ai-review and the saved review on GET /api/students/{id}/report-card:
    // who may write it, the privacy gate, every fallback case, and the cache.
    public class AiReviewEndpointTests
    {
        public AiReviewEndpointTests()
        {
            TestDatabase.Reset();   // every test starts from the fresh seed data
        }

        private const string ProvisionalReview =
            "Provisional review: [STUDENT]'s strongest subject so far is Mathematics with 92 out of 100. " +
            "Every subject so far is at 70% or above, a consistent strength. " +
            "Keeping up steady practice will help [STUDENT] finish the term well.";

        // ------------------------------------------------------------ who may write it

        [Fact]
        public async Task Class_teacher_VP_and_Admin_may_write_a_review()
        {
            await using var api = new ApiFactory();
            foreach (var who in new[] { Seed.Maryam, Seed.Vp, Seed.Admin })   // Maryam = Class Teacher of 9-A
            {
                var client = await api.LoginAs(who);
                var response = await client.WriteReview(Seed.Saad);
                Assert.Equal(HttpStatusCode.OK, response.StatusCode);
                var json = await response.Json();
                Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
                Assert.Contains("Saad", json.GetProperty("aiReview").GetString());
            }
        }

        [Fact]
        public async Task A_subject_teacher_who_is_not_the_class_teacher_gets_403()
        {
            await using var api = new ApiFactory();
            var usman = await api.LoginAs(Seed.Usman);   // teaches Physics in 9-A, Class Teacher of 9-B
            var response = await usman.WriteReview(Seed.Saad);
            Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
            Assert.Contains("Class Teacher of Class 9 - A", (await response.Json()).GetProperty("message").GetString());
            Assert.Null(TestDatabase.Review(Seed.Saad).Review);
        }

        [Fact]
        public async Task Unknown_student_404_no_token_401()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var response = await admin.WriteReview(999999);
            Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
            Assert.Equal("Student not found.", (await response.Json()).GetProperty("message").GetString());

            var anonymous = api.CreateClient();
            Assert.Equal(HttpStatusCode.Unauthorized, (await anonymous.WriteReview(Seed.Saad)).StatusCode);
        }

        [Fact]
        public async Task A_student_without_any_marks_gets_a_clear_400()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var admin = await api.LoginAs(Seed.Admin);
            var response = await admin.WriteReview(Seed.Areeba);   // 9-C: nothing entered
            Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
            Assert.Contains("No marks have been entered for Areeba", (await response.Json()).GetProperty("message").GetString());
            Assert.Empty(api.Gemini.Calls);
            Assert.Null(TestDatabase.Review(Seed.Areeba).Review);
        }

        // ------------------------------------------------------------ the privacy gate

        [Fact]
        public async Task Demo_student_with_external_enabled_uses_the_AI_and_sends_no_identifiers()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            var response = await maryam.WriteReview(Seed.Saad);
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            var json = await response.Json();
            Assert.Equal("ai", json.GetProperty("aiReviewSource").GetString());
            Assert.Equal(FakeGemini.GoodReview.Replace("[STUDENT]", "Saad"), json.GetProperty("aiReview").GetString());
            Assert.Equal(JsonValueKind.Null, json.GetProperty("fallbackReason").ValueKind);

            var call = Assert.Single(api.Gemini.Calls);
            // the key travels in the x-goog-api-key header only, never in the URL
            Assert.Equal("https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent", call.Url);
            Assert.DoesNotContain("key", call.Url, StringComparison.OrdinalIgnoreCase);
            Assert.Equal(ApiFactory.FakeKey, call.ApiKeyHeader);
            Assert.False(call.HasAuthorizationHeader);
            // no name, id, roll number or class - only the exam + marks (+ total / percentage / grade)
            Assert.DoesNotContain("Saad", call.Body);
            Assert.DoesNotContain("Class 9", call.Body);
            Assert.DoesNotContain("9 - A", call.Body);
            Assert.DoesNotContain("Roll", call.Body, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("\"11\"", call.Body);
            Assert.Contains("[STUDENT]", call.Body);
            Assert.Contains("Exam: Final Term", call.Body);
            Assert.Contains("- Physics: 41 / 60 (68.3%)", call.Body);
            // the strongest / weakest subject by percentage is worked out by the API, not the model
            Assert.Contains("Highest percentage: Biology", call.Body);
            Assert.Contains("Lowest percentage: Mathematics", call.Body);
            Assert.Contains("Total: 275 / 380", call.Body);
            Assert.Contains("Percentage: 72.4%", call.Body);
            Assert.Contains("Grade: A", call.Body);
        }

        [Fact]
        public async Task A_real_student_never_reaches_the_AI_even_with_external_enabled()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            // Added through the API -> a real record (is_demo = 0)
            var added = await maryam.PostAsync("/api/classes/" + Seed.Class9A + "/students",
                JsonContent(new { fullName = "Real Student", rollNo = "41" }));
            Assert.Equal(HttpStatusCode.Created, added.StatusCode);
            int id = (await added.Json()).GetProperty("id").GetInt32();
            Assert.Equal(0, Convert.ToInt32(TestDatabase.Scalar("SELECT is_demo FROM students WHERE Id = " + id)));

            var ahsan = await api.LoginAs(Seed.Ahsan);   // English teacher of 9-A
            Assert.Equal(HttpStatusCode.OK, (await ahsan.SaveMarks(Seed.Assignment(Seed.Class9A, Seed.English),
                new Dictionary<int, int?> { [id] = 77 })).StatusCode);

            var response = await maryam.WriteReview(id);
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            var json = await response.Json();
            Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
            Assert.Contains("real student record", json.GetProperty("fallbackReason").GetString());
            Assert.Empty(api.Gemini.Calls);   // no external call at all
            Assert.Equal("fallback", TestDatabase.Review(id).Source);
        }

        [Fact]
        public async Task External_switched_off_or_no_key_uses_the_fallback_without_any_call()
        {
            await using (var off = new ApiFactory(externalEnabled: false))
            {
                var json = await (await (await off.LoginAs(Seed.Maryam)).WriteReview(Seed.Saad)).Json();
                Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
                Assert.Contains("switched off", json.GetProperty("fallbackReason").GetString());
                Assert.Empty(off.Gemini.Calls);
            }
            await using (var noKey = new ApiFactory(externalEnabled: true, apiKey: null))
            {
                var json = await (await (await noKey.LoginAs(Seed.Maryam)).WriteReview(Seed.Saad)).Json();
                Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
                Assert.Contains("no AI service key", json.GetProperty("fallbackReason").GetString());
                Assert.Empty(noKey.Gemini.Calls);
            }
        }

        // ------------------------------------------------------------ every way the AI can fail

        public static TheoryData<string, string> Failures => new TheoryData<string, string>
        {
            { "timeout", "did not answer in time" },
            { "network", "could not be reached" },
            { "500", "answered 500" },
            { "429", "rate limit" },
            { "403", "answered 403" },
            { "malformed", "could not be read" },
            { "blocked", "blocked the request" },
            { "no-candidates", "gave no answer" },
            { "safety-stop", "stopped early (SAFETY)" },
            { "max-tokens", "stopped early (MAX_TOKENS)" },
            { "empty", "empty answer" },
            { "markdown", "markdown" },
            { "two-sentences", "2 sentences instead of 3" },
            { "invented-number", "a number that is not in the marks (95)" },
            { "wrong-strongest", "does not name the strongest subject" },
            { "number-in-words", "a number written in words" },
            { "percent-as-marks", "a percentage written as marks" },
            { "unknown-placeholder", "unknown placeholder" },
            { "too-long", "a length of" },
            { "grade-closing", "a closing that repeats the results" },
            { "flat-closing", "a closing that is not encouraging" },
            { "long-closing", "a closing that is too long" },
            { "no-improvement", "does not give the area to improve" },
            { "wrong-weakest", "does not give the area to improve" },
        };

        [Theory]
        [MemberData(nameof(Failures))]
        public async Task Any_AI_failure_gives_the_fallback_never_a_500(string failure, string reason)
        {
            await using var api = new ApiFactory(externalEnabled: true, timeoutSeconds: 1);
            api.Gemini.Respond = failure switch
            {
                "timeout" => async (_, ct) => { await Task.Delay(TimeSpan.FromSeconds(10), ct); return FakeGemini.Text(FakeGemini.GoodReview); },
                "network" => (_, _) => throw new HttpRequestException("connection refused"),
                "500" => (_, _) => Task.FromResult(FakeGemini.Json(new { error = "x" }, HttpStatusCode.InternalServerError)),
                "429" => (_, _) => Task.FromResult(FakeGemini.Json(new { error = "quota" }, HttpStatusCode.TooManyRequests)),
                "403" => (_, _) => Task.FromResult(FakeGemini.Json(new { error = "no access" }, HttpStatusCode.Forbidden)),
                "malformed" => (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("{not json") }),
                "blocked" => (_, _) => Task.FromResult(FakeGemini.Json(new { promptFeedback = new { blockReason = "SAFETY" } })),
                "no-candidates" => (_, _) => Task.FromResult(FakeGemini.Json(new { candidates = Array.Empty<object>() })),
                "safety-stop" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview, "SAFETY")),
                "max-tokens" => (_, _) => Task.FromResult(FakeGemini.Text("[STUDENT]'s strongest", "MAX_TOKENS")),
                "empty" => (_, _) => Task.FromResult(FakeGemini.Text("   ")),
                "markdown" => (_, _) => Task.FromResult(FakeGemini.Text("**Biology** is strong. Maths is lower. Well done [STUDENT].")),
                "two-sentences" => (_, _) => Task.FromResult(FakeGemini.Text("[STUDENT] is strongest in Biology with 49 out of 60. Keep going.")),
                "invented-number" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace("49 out of 60", "95 out of 100"))),
                // English 74 / 100 has the highest raw mark, but Biology 49 / 60 (81.7%) is the strongest
                "number-in-words" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace("49 out of 60", "ninety-five percent"))),
                "percent-as-marks" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace("49 out of 60", "81.7% out of 60"))),
                "wrong-strongest" => (_, _) => Task.FromResult(FakeGemini.Text(
                                  "[STUDENT]'s strongest subject is English with 74 out of 100. Mathematics needs the most attention at 67 out of 100. " +
                                  "Keep working steadily, [STUDENT].")),
                // the closing only repeats the total and grade (the saved AI example that prompted the rule)
                "grade-closing" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GradeClosingReview)),
                // a closing with no encouragement at all
                "flat-closing" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace(
                                  "Keep working steadily, [STUDENT], and the next exam can be even better.", "The exam is now over for [STUDENT]."))),
                // a closing that runs on
                "long-closing" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace(
                                  "the next exam can be even better.", string.Concat(Enumerable.Repeat("and keep going ", 10)) + "onwards."))),
                // sentence 2 praises instead of naming the lowest subject (Mathematics 67.0%)
                "no-improvement" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace(
                                  "Mathematics needs the most attention at 67 out of 100.", "English is also a good subject at 74 out of 100."))),
                // sentence 2 names a subject to improve, but not the lowest one
                "wrong-weakest" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace(
                                  "Mathematics needs the most attention at 67 out of 100.", "Physics needs the most attention at 41 out of 60."))),
                "unknown-placeholder" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace("Overall [STUDENT]", "Overall [NAME]"))),
                "too-long" => (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview.Replace("strongest subject",
                                  string.Concat(Enumerable.Repeat("very ", 200)) + "strongest subject"))),
                _ => throw new ArgumentException(failure)
            };

            var maryam = await api.LoginAs(Seed.Maryam);
            var response = await maryam.WriteReview(Seed.Saad);
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            var json = await response.Json();
            Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
            Assert.Contains(reason, json.GetProperty("fallbackReason").GetString());
            Assert.Single(api.Gemini.Calls);
            // the fallback itself: three factual sentences about Saad
            var text = json.GetProperty("aiReview").GetString()!;
            Assert.StartsWith("In Final Term, Saad's strongest subject is Biology with 49 out of 60 (81.7%).", text);
            Assert.Contains("Mathematics needs the most attention, at 67 out of 100 (67.0%).", text);
            Assert.EndsWith("Overall, Saad scored 275 out of 380 (72.4%, grade A), and steady revision will help build on this result.", text);
            Assert.Equal(("fallback", text), (TestDatabase.Review(Seed.Saad).Source, TestDatabase.Review(Seed.Saad).Review));
        }

        // ------------------------------------------------------------ saved, cached, regenerated

        [Fact]
        public async Task The_review_is_saved_with_its_source_and_reading_the_card_never_calls_the_AI()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);
            var empty = await maryam.ReportCard(Seed.Saad);
            Assert.Equal(JsonValueKind.Null, empty.GetProperty("aiReview").ValueKind);
            Assert.Equal(JsonValueKind.Null, empty.GetProperty("aiReviewSource").ValueKind);
            Assert.Equal(JsonValueKind.Null, empty.GetProperty("aiReviewUpdatedAt").ValueKind);

            var written = await (await maryam.WriteReview(Seed.Saad)).Json();
            Assert.Single(api.Gemini.Calls);

            for (int i = 0; i < 3; i++)
            {
                var card = await maryam.ReportCard(Seed.Saad);
                Assert.Equal(written.GetProperty("aiReview").GetString(), card.GetProperty("aiReview").GetString());
                Assert.Equal("ai", card.GetProperty("aiReviewSource").GetString());
                var time = card.GetProperty("aiReviewUpdatedAt").GetDateTime();
                Assert.Equal(DateTimeKind.Utc, time.Kind);
                Assert.Equal(written.GetProperty("aiReviewUpdatedAt").GetDateTime(), time);
            }
            var vp = await api.LoginAs(Seed.Vp);
            Assert.Equal("ai", (await vp.ReportCard(Seed.Saad)).GetProperty("aiReviewSource").GetString());
            Assert.Single(api.Gemini.Calls);   // still one: GETs make zero AI calls

            // Regenerate: this time the AI fails -> the saved source becomes "fallback"
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Json(new { }, HttpStatusCode.ServiceUnavailable));
            var again = await (await maryam.WriteReview(Seed.Saad)).Json();
            Assert.Equal("fallback", again.GetProperty("aiReviewSource").GetString());
            Assert.Equal("fallback", (await maryam.ReportCard(Seed.Saad)).GetProperty("aiReviewSource").GetString());
            Assert.Equal(2, api.Gemini.Calls.Count);
        }

        // ------------------------------------------------------------ incomplete / draft marks

        [Fact]
        public async Task Incomplete_marks_give_a_provisional_review_without_percentage_or_grade()
        {
            // Ahmed (8-B): English, Maths, Biology submitted; Physics + Chemistry not entered
            await using (var off = new ApiFactory())
            {
                var sania = await off.LoginAs(Seed.Sania);
                var text = (await (await sania.WriteReview(Seed.Ahmed)).Json()).GetProperty("aiReview").GetString()!;
                Assert.StartsWith("Provisional review for Final Term, based on the 3 of 5 subjects with marks so far:", text);
                Assert.DoesNotMatch(@"grade\s*:?\s*[A-F]", text);   // no grade value
                Assert.DoesNotContain("scored", text);                  // no overall total
                Assert.DoesNotContain("Physics", text);   // only entered marks are described
                Assert.DoesNotContain("Chemistry", text);
                Assert.EndsWith("The percentage and grade will follow once every subject is final, and regular practice will help Ahmed finish the term well.", text);
            }

            // Sarah (8-B): every mark entered, but Physics + Chemistry are drafts -> still provisional
            await using var api = new ApiFactory(externalEnabled: true);
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(ProvisionalReview));
            var client = await api.LoginAs(Seed.Sania);
            var json = await (await client.WriteReview(Seed.Sarah)).Json();
            Assert.Equal("ai", json.GetProperty("aiReviewSource").GetString());
            Assert.StartsWith("Provisional review: Sarah's strongest subject", json.GetProperty("aiReview").GetString());
            var body = Assert.Single(api.Gemini.Calls).Body;
            Assert.Contains("provisional", body);
            Assert.DoesNotContain("Total:", body);
            Assert.DoesNotContain("Percentage:", body);
            Assert.DoesNotContain("Grade:", body);

            // An AI answer that hides the provisional state, or gives a grade, is not used
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(ProvisionalReview.Replace("Provisional review: ", "")));
            json = await (await client.WriteReview(Seed.Sarah)).Json();
            Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
            Assert.Contains("does not say so", json.GetProperty("fallbackReason").GetString());
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(ProvisionalReview.Replace("finish the term well", "keep grade A+")));
            json = await (await client.WriteReview(Seed.Sarah)).Json();
            Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
        }

        [Fact]
        public async Task One_subject_is_never_called_weak_and_high_marks_are_a_consistent_strength()
        {
            await using var api = new ApiFactory(externalEnabled: true);

            // Ali (8-A, demo): only Chemistry 50 / 60 so far
            const int ali = 1;
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "Provisional review: [STUDENT]'s strongest subject is Chemistry with 50 out of 60. " +
                "Chemistry is also the subject that needs the most improvement. Regular practice will help [STUDENT] keep going."));
            var ahsan = await api.LoginAs(Seed.Ahsan);   // Class Teacher of 8-A
            var json = await (await ahsan.WriteReview(ali)).Json();
            Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
            Assert.Contains("a single subject called weak", json.GetProperty("fallbackReason").GetString());
            Assert.Contains("Only one subject has marks", Assert.Single(api.Gemini.Calls).Body);
            Assert.Contains("More subjects need marks before strengths and weaker areas can be compared.",
                json.GetProperty("aiReview").GetString());

            // ...but "regular practice will help her improve" in the closing is fine
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "Provisional review: [STUDENT]'s strongest subject so far is Chemistry with 50 out of 60. " +
                "More subjects need marks before strengths and weaker areas can be compared. Regular practice will help [STUDENT] improve further."));
            json = await (await ahsan.WriteReview(ali)).Json();
            Assert.Equal("ai", json.GetProperty("aiReviewSource").GetString());

            // Zara (9-A): every subject at 70% or above -> the prompt asks for the consistent strength,
            // and the AI may repeat that 70% (it was given), but no other new number
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "[STUDENT]'s strongest subject is Biology with 58 out of 60, and overall [STUDENT] scored 345 out of 380 with grade A+. " +
                "Every subject is at 70% or above, a consistent strength. " +
                "Keep it up, [STUDENT], and aim even higher next time."));
            var maryam = await api.LoginAs(Seed.Maryam);
            json = await (await maryam.WriteReview(Seed.Zara)).Json();
            Assert.Equal("ai", json.GetProperty("aiReviewSource").GetString());
            Assert.Equal(3, api.Gemini.Calls.Count);
            Assert.Contains("describe this consistent strength", api.Gemini.Calls[^1].Body);
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(FakeGemini.GoodReview));
            await maryam.WriteReview(Seed.Saad);   // Mathematics 67%: not every subject is high
            Assert.Equal(4, api.Gemini.Calls.Count);
            Assert.DoesNotContain("describe this consistent strength", api.Gemini.Calls[^1].Body);
        }

        private static StringContent JsonContent(object body)
        {
            return new StringContent(JsonSerializer.Serialize(body), System.Text.Encoding.UTF8, "application/json");
        }
    }
}
