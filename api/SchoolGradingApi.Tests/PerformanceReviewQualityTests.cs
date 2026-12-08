using System.Net;
using System.Text.Json;
using SchoolGradingApi.helpers;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // Regression tests for Performance Review quality, verifiable AI answer validation,
    // privacy gate preservation, and explicit ai_review_version refresh handling.
    public class PerformanceReviewQualityTests
    {
        public PerformanceReviewQualityTests()
        {
            TestDatabase.Reset();
        }

        private static ReviewInputs BuildInputs(
            string studentName,
            string examName,
            params (string Name, int Max, int? Obtained, bool Submitted)[] subjects)
        {
            return new ReviewInputs
            {
                StudentId = 99,
                StudentName = studentName,
                IsDemo = true,
                ExamName = examName,
                Subjects = subjects.Select((s, i) => new ReviewSubject
                {
                    SubjectId = i + 1,
                    Name = s.Name,
                    MaxMarks = s.Max,
                    Obtained = s.Obtained,
                    IsSubmitted = s.Submitted
                }).ToList()
            };
        }

        // ------------------------------------------------------------ 1. Fallback quality across all 7 cases

        [Fact]
        public void Complete_mixed_uses_percentage_not_raw_marks_and_omits_card_numbers()
        {
            // English raw mark (74) > Biology raw mark (49), but Biology percentage (81.7%) > English (74.0%)
            var inputs = BuildInputs("Saad", "Final Term",
                ("English", 100, 74, true),
                ("Mathematics", 100, 67, true),
                ("Physics", 60, 41, true),
                ("Chemistry", 60, 44, true),
                ("Biology", 60, 49, true));

            string text = FallbackReview.Write(inputs);

            Assert.Contains("Saad showed the strongest results in Biology", text);
            Assert.Contains("solid marks in English and Chemistry", text);
            Assert.DoesNotContain("solid work", text, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("Mathematics is the main area to strengthen", text);
            Assert.DoesNotContain("performed strongest", text);
            Assert.DoesNotContain("49", text);
            Assert.DoesNotContain("67", text);
            Assert.DoesNotContain("275", text);
            Assert.DoesNotContain("81.7%", text);
            Assert.DoesNotContain("72.4%", text);
            Assert.DoesNotContain("grade", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("Final Term", text);
        }

        [Fact]
        public void All_high_does_not_manufacture_a_weak_subject()
        {
            var inputs = BuildInputs("Zara", "Final Term",
                ("English", 100, 90, true),
                ("Mathematics", 100, 88, true),
                ("Physics", 60, 54, true),
                ("Chemistry", 60, 55, true),
                ("Biology", 60, 58, true));

            string text = FallbackReview.Write(inputs);

            Assert.Contains("consistently strong results", text, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("Biology leading the way", text);
            Assert.Contains("no area of concern", text);
            Assert.DoesNotContain("Keeping up", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("to flag", text);
            Assert.DoesNotContain("needs the most attention", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("needs improvement", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("Mathematics is the main area", text);
        }

        [Fact]
        public void All_low_does_not_give_exaggerated_praise_or_call_a_low_mark_strongest()
        {
            var inputs = BuildInputs("Bilal", "Final Term",
                ("English", 100, 34, true),
                ("Mathematics", 100, 28, true),
                ("Physics", 60, 21, true),
                ("Chemistry", 60, 18, true),
                ("Biology", 60, 20, true));

            string text = FallbackReview.Write(inputs);

            Assert.Contains("below the expected level", text, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("Improvement is needed across every subject", text);
            Assert.Contains("Mathematics", text);
            Assert.DoesNotContain("core concepts", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("core understanding", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("foundational", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("strongest", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("excellent", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("consistently strong", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("build on this result", text, StringComparison.OrdinalIgnoreCase);
        }

        [Fact]
        public void Tied_subjects_avoid_false_rankings_and_name_all_tied_subjects()
        {
            var allTied = BuildInputs("Hina", "Final Term",
                ("English", 100, 60, true),
                ("Mathematics", 100, 60, true),
                ("Physics", 60, 36, true));

            string allTiedText = FallbackReview.Write(allTied);
            Assert.Contains("even results across English, Mathematics and Physics", allTiedText);
            Assert.DoesNotContain("strongest", allTiedText, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("weakest", allTiedText, StringComparison.OrdinalIgnoreCase);

            var partialTies = BuildInputs("Hina", "Final Term",
                ("English", 100, 80, true),
                ("Mathematics", 100, 55, true),
                ("Physics", 60, 33, true),
                ("Biology", 60, 48, true));

            string partialText = FallbackReview.Write(partialTies);
            Assert.Contains("Hina showed the strongest results in English and Biology", partialText);
            Assert.Contains("Mathematics and Physics are the main areas to strengthen", partialText);
        }

        [Fact]
        public void Single_entered_mark_never_claims_overall_strength_or_strongest_subject()
        {
            var inputs = BuildInputs("Ali", "Final Term",
                ("English", 100, null, true),
                ("Mathematics", 100, null, true),
                ("Physics", 60, null, true),
                ("Chemistry", 60, 50, true),
                ("Biology", 60, null, true));

            string text = FallbackReview.Write(inputs);

            Assert.StartsWith("Provisional review (1 of 5 subjects entered, 4 pending):", text);
            Assert.Contains("Chemistry", text);
            Assert.DoesNotContain("strongest", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("consistently strong", text, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("one subject cannot reflect overall standing", text);
            Assert.DoesNotContain("English", text);
            Assert.DoesNotContain("Mathematics", text);

            // A single unsubmitted draft mark must never be praised
            var singleDraft = BuildInputs("Ali", "Final Term",
                ("English", 100, null, false),
                ("Mathematics", 100, null, false),
                ("Physics", 60, null, false),
                ("Chemistry", 60, 50, false),
                ("Biology", 60, null, false));
            string singleDraftText = FallbackReview.Write(singleDraft);
            Assert.StartsWith("Provisional review (1 of 5 subjects in draft, 4 pending):", singleDraftText);
            Assert.DoesNotContain("solid", singleDraftText, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("encouraging", singleDraftText, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("strong", singleDraftText, StringComparison.OrdinalIgnoreCase);
        }

        [Fact]
        public void Multiple_draft_marks_are_explicitly_provisional_and_never_called_consistently_strong()
        {
            // 2 drafts + 3 pending (like Hamza Tariq in screenshot m7g_03): all entered marks are drafts, so zero praise
            var twoDrafts = BuildInputs("Hamza Tariq", "Final Term",
                ("English", 100, 81, false),
                ("Mathematics", 100, 76, false),
                ("Physics", 60, null, false),
                ("Chemistry", 60, null, false),
                ("Biology", 60, null, false));

            string textTwo = FallbackReview.Write(twoDrafts);
            Assert.StartsWith("Provisional review (2 of 5 subjects in draft, 3 pending):", textTwo);
            Assert.Contains("unsubmitted draft marks", textTwo);
            Assert.DoesNotContain("consistently strong", textTwo, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("encouraging", textTwo, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("solid", textTwo, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("Physics", textTwo);
            Assert.DoesNotContain("Chemistry", textTwo);
            Assert.DoesNotContain("Biology", textTwo);

            // All 5 entered, 2 still drafts (like Sarah): positive remarks only about finalized subjects, drafts flagged as subject to change
            var allEnteredWithDrafts = BuildInputs("Sarah", "Final Term",
                ("English", 100, 85, true),
                ("Mathematics", 100, 92, true),
                ("Physics", 60, 55, false),
                ("Chemistry", 60, 48, false),
                ("Biology", 60, 52, true));

            string textAllEntered = FallbackReview.Write(allEnteredWithDrafts);
            Assert.StartsWith("Provisional review (2 of 5 subjects still in draft):", textAllEntered);
            Assert.Contains("Among finalized subjects so far", textAllEntered);
            Assert.Contains("has recorded solid results led by Mathematics", textAllEntered);
            Assert.DoesNotContain("made a solid start", textAllEntered, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("Keeping up", textAllEntered, StringComparison.OrdinalIgnoreCase);
            Assert.Contains("draft marks in Physics and Chemistry remain subject to change", textAllEntered);
            Assert.DoesNotContain("consistently strong", textAllEntered, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("87.4%", textAllEntered);
            Assert.DoesNotContain("A+", textAllEntered);
        }

        [Fact]
        public void Long_custom_exam_name_is_omitted_from_prose_but_kept_in_fingerprint()
        {
            const string longExam = "First Term Comprehensive Assessment and Mid-Year Continuous Evaluation Examination 2026-2027";
            var inputsA = BuildInputs("Saad", longExam,
                ("English", 100, 74, true),
                ("Mathematics", 100, 67, true),
                ("Physics", 60, 41, true),
                ("Chemistry", 60, 44, true),
                ("Biology", 60, 49, true));
            var inputsB = BuildInputs("Saad", "Final Term",
                ("English", 100, 74, true),
                ("Mathematics", 100, 67, true),
                ("Physics", 60, 41, true),
                ("Chemistry", 60, 44, true),
                ("Biology", 60, 49, true));

            string text = FallbackReview.Write(inputsA);
            Assert.DoesNotContain(longExam, text);
            Assert.True(text.Length <= 400);
            Assert.EndsWith(".", text);
            Assert.NotEqual(inputsA.Fingerprint, inputsB.Fingerprint);
        }

        [Fact]
        public void Validator_rejects_all_low_praise_all_tied_rankings_and_dropped_tie_subjects()
        {
            var allLow = BuildInputs("Bilal", "Final Term",
                ("English", 100, 34, true),
                ("Mathematics", 100, 28, true),
                ("Physics", 60, 21, true),
                ("Chemistry", 60, 18, true),
                ("Biology", 60, 20, true));
            var (lowPraise, lowReason) = AiReviewService.CheckAnswer(
                "[STUDENT] had his strongest performance in Physics and did a great job overall. Chemistry needs attention. Keep revising.",
                allLow);
            Assert.Null(lowPraise);
            Assert.Contains("exaggerated praise", lowReason);

            var allTied = BuildInputs("Hina", "Final Term",
                ("English", 100, 60, true),
                ("Mathematics", 100, 60, true),
                ("Physics", 60, 36, true));
            var (tiedRank, tiedReason) = AiReviewService.CheckAnswer(
                "[STUDENT]'s strongest subject is English, while Physics needs improvement. Keep working steadily.",
                allTied);
            Assert.Null(tiedRank);
            Assert.Contains("tied", tiedReason);

            var partialTies = BuildInputs("Hina", "Final Term",
                ("English", 100, 80, true),
                ("Mathematics", 100, 55, true),
                ("Physics", 60, 33, true),
                ("Biology", 60, 48, true));
            // Drops Physics from the bottom tie (both Mathematics 55% and Physics 55% are tied lowest)
            var (droppedTie, droppedReason) = AiReviewService.CheckAnswer(
                "[STUDENT] performed strongest in English and Biology. Mathematics is the main area for improvement. Regular practice will help.",
                partialTies);
            Assert.Null(droppedTie);
            Assert.Contains("lowest-percentage subjects", droppedReason);

            // Rejects unsupported claims of lacking core understanding or core concepts from marks alone
            var (coreClaim1, coreReason1) = AiReviewService.CheckAnswer(
                "[STUDENT]'s results are below the expected level across all subjects, with Mathematics needing attention. [STUDENT] lacks core understanding across subjects. Regular revision is recommended.",
                allLow);
            Assert.Null(coreClaim1);
            Assert.Contains("core understanding", coreReason1);

            var (coreClaim2, coreReason2) = AiReviewService.CheckAnswer(
                "[STUDENT]'s results are below the expected level, with Mathematics needing immediate attention. Building a firmer grasp of core concepts is needed. Structured revision will help.",
                allLow);
            Assert.Null(coreClaim2);
            Assert.Contains("core understanding", coreReason2);

            // Draft vs finalized separation (Sarah-like: submitted high marks + draft Physics & Chemistry)
            var sarahLike = BuildInputs("Sarah", "Final Term",
                ("English", 100, 85, true),
                ("Mathematics", 100, 92, true),
                ("Physics", 60, 55, false),
                ("Chemistry", 60, 48, false),
                ("Biology", 60, 52, true));
            string sarahPrompt = AiReviewService.Prompt(sarahLike);
            Assert.DoesNotContain("Lowest percentage: Chemistry", sarahPrompt);

            var (draftBug, draftBugReason) = AiReviewService.CheckAnswer(
                "Provisional review: [STUDENT] demonstrates strong academic performance across all finalized subjects, with Mathematics as the leading area and Chemistry as the main area for improvement, though draft marks in Physics and Chemistry remain subject to change. Focusing extra revision time on Chemistry will help balance these overall scores.",
                sarahLike);
            Assert.Null(draftBug);
            Assert.False(string.IsNullOrWhiteSpace(draftBugReason));

            var (draftClaimOnly, draftClaimReason) = AiReviewService.CheckAnswer(
                "Provisional review: [STUDENT] recorded solid results led by Mathematics, with Chemistry as the main area for improvement, while draft marks in Physics and Chemistry remain subject to change. Regular revision across all subjects is recommended.",
                sarahLike);
            Assert.Null(draftClaimOnly);
            Assert.Contains("draft subject (Chemistry)", draftClaimReason);

            // All-draft cards must not praise or rank unsubmitted marks
            var allDrafts = BuildInputs("Hamza Tariq", "Final Term",
                ("English", 100, 81, false),
                ("Mathematics", 100, 76, false),
                ("Physics", 60, null, false));
            var (draftPraise, draftPraiseReason) = AiReviewService.CheckAnswer(
                "Provisional review: [STUDENT] recorded strong performance led by English. Mathematics needs attention. Wait for final marks.",
                allDrafts);
            Assert.Null(draftPraise);
            Assert.Contains("draft marks", draftPraiseReason);

            // Topic-level / exercise invention from marks alone must be rejected
            var mixed = BuildInputs("Saad", "Final Term",
                ("English", 100, 74, true),
                ("Mathematics", 100, 67, true),
                ("Biology", 60, 49, true));
            var (topic1, topicReason1) = AiReviewService.CheckAnswer(
                "[STUDENT] showed the strongest results in Biology, while Mathematics is the main area to improve. Continued focus on mathematical problem-solving techniques will help.",
                mixed);
            Assert.Null(topic1);
            Assert.Contains("topic-level skills", topicReason1);

            var allHigh = BuildInputs("Zara", "Final Term",
                ("English", 100, 88, true),
                ("Mathematics", 100, 90, true),
                ("Biology", 60, 58, true));
            var (topic2, topicReason2) = AiReviewService.CheckAnswer(
                "[STUDENT] achieved consistent strength across all subjects, led by Biology. Continuing with challenging extension problems will sustain this standard.",
                allHigh);
            Assert.Null(topic2);
            Assert.Contains("topic-level skills", topicReason2);
        }

        // ------------------------------------------------------------ 2. Validator & fake Gemini behavior

        [Fact]
        public async Task Natural_teacher_remarks_with_pronouns_are_accepted_while_verifiable_mistakes_fall_back()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);

            // Natural remark containing ordinary pronouns must NOT be rejected by an over-strict blacklist
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "[STUDENT] showed the strongest results in Biology, reflecting a confident grasp of his science coursework. " +
                "Mathematics is his main area to strengthen. " +
                "Dedicated practice in Mathematics will help him build greater consistency."));

            var okResp = await maryam.WriteReview(Seed.Saad);
            var okJson = await okResp.Json();
            Assert.Equal(HttpStatusCode.OK, okResp.StatusCode);
            Assert.Equal("ai", okJson.GetProperty("aiReviewSource").GetString());
            Assert.Equal(2, okJson.GetProperty("aiReviewVersion").GetInt32());

            // Now test verifiable poor/incorrect Gemini outputs -> every one must fall back cleanly
            var badOutputs = new[]
            {
                // Repeats marks/total/percentage/grade
                "[STUDENT] performed strongest in Biology with 81.7%. Mathematics needs attention at 67 out of 100. Overall grade A.",
                // Wrong strongest subject (raw mark 74 > 49 instead of percentage 81.7% > 74.0%)
                "[STUDENT]'s strongest subject is English. Mathematics is the main area for improvement. Regular revision will help.",
                // Invents attendance & future grade
                "[STUDENT] performed strongest in Biology thanks to great attendance. Mathematics needs work, though [STUDENT] will score an A+ next time.",
                // All-high manufacturing a weak subject (Zara = 12) is tested below; here test dropping tied subject
            };

            foreach (var bad in badOutputs)
            {
                api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(bad));
                var resp = await maryam.WriteReview(Seed.Saad);
                var json = await resp.Json();
                Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
                Assert.Equal("fallback", json.GetProperty("aiReviewSource").GetString());
                Assert.Equal(2, json.GetProperty("aiReviewVersion").GetInt32());
                Assert.False(string.IsNullOrWhiteSpace(json.GetProperty("fallbackReason").GetString()));
            }
        }

        [Fact]
        public async Task Validator_rejects_misleading_provisional_all_high_and_unentered_subject_claims()
        {
            await using var api = new ApiFactory(externalEnabled: true);

            // Provisional Sarah (8-B): calling incomplete results "consistently strong" or naming pending subject must fall back
            var sania = await api.LoginAs(Seed.Sania);
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "Provisional review: [STUDENT] is consistently strong across Mathematics and English. " +
                "Chemistry needs a little focus. Keep revising steadily."));
            var sarahResp = await (await sania.WriteReview(Seed.Sarah)).Json();
            Assert.Equal("fallback", sarahResp.GetProperty("aiReviewSource").GetString());
            Assert.DoesNotContain("consistently strong", sarahResp.GetProperty("aiReview").GetString()!, StringComparison.OrdinalIgnoreCase);

            // Provisional Ahmed (8-B): Physics & Chemistry are pending -> mentioning Physics must fall back
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "Provisional review: [STUDENT] did well in English, while Biology needs attention before Physics arrives. " +
                "Regular revision will help."));
            var ahmedResp = await (await sania.WriteReview(Seed.Ahmed)).Json();
            Assert.Equal("fallback", ahmedResp.GetProperty("aiReviewSource").GetString());
            Assert.DoesNotContain("Physics", ahmedResp.GetProperty("aiReview").GetString()!);

            // Complete all-high Zara (9-A): manufacturing a weak subject must fall back
            var maryam = await api.LoginAs(Seed.Maryam);
            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(
                "[STUDENT] performed strongest in Biology. Mathematics needs the most improvement. " +
                "Regular practice in Mathematics will help."));
            var zaraResp = await (await maryam.WriteReview(Seed.Zara)).Json();
            Assert.Equal("fallback", zaraResp.GetProperty("aiReviewSource").GetString());
            Assert.Contains("no area of concern", zaraResp.GetProperty("aiReview").GetString()!);
        }

        // ------------------------------------------------------------ 3. Explicit ai_review_version refresh flow

        [Fact]
        public async Task Old_cached_reviews_even_without_numbers_are_flagged_untouched_until_explicitly_refreshed()
        {
            await using var api = new ApiFactory(externalEnabled: true);
            var maryam = await api.LoginAs(Seed.Maryam);

            // Add a real student (is_demo = 0) in 8-B so Class 9-A (Saad) remains completely submitted
            var sania = await api.LoginAs(Seed.Sania);
            var created = await sania.PostAsync("/api/classes/" + Seed.Class8B + "/students",
                new StringContent(JsonSerializer.Serialize(new { fullName = "Real Pupil", rollNo = "45" }),
                    System.Text.Encoding.UTF8, "application/json"));
            Assert.Equal(HttpStatusCode.Created, created.StatusCode);
            int realId = (await created.Json()).GetProperty("id").GetInt32();
            var ahsan = await api.LoginAs(Seed.Ahsan);
            Assert.Equal(HttpStatusCode.OK, (await ahsan.SaveMarks(Seed.Assignment(Seed.Class8B, Seed.English),
                new Dictionary<int, int?> { [realId] = 75 })).StatusCode);

            // Simulate pre-v2 saved reviews (ai_review_version IS NULL), including one with NO numbers
            const string oldDemoNoNumbers = "Saad did well in Biology and should keep working hard in Mathematics.";
            const string oldRealReview = "In Final Term, Real Pupil's strongest subject is English with 75 out of 100 (75.0%).";
            using (var conn = TestDatabase.Open())
            {
                TestDatabase.Execute(conn,
                    "UPDATE students SET ai_review = '" + oldDemoNoNumbers + "', ai_review_source = 'ai', " +
                    "ai_review_updated_at = '2026-12-07 04:16:00', ai_review_version = NULL WHERE Id = " + Seed.Saad);
                TestDatabase.Execute(conn,
                    "UPDATE students SET ai_review = '" + oldRealReview.Replace("'", "''") + "', ai_review_source = 'fallback', " +
                    "ai_review_updated_at = '2026-12-07 04:16:00', ai_review_version = NULL WHERE Id = " + realId);
            }

            // 1) GET returns old reviews UNTOUCHED, flagged as v1 + aiReviewNeedsRefresh = true
            var demoCard = await maryam.ReportCard(Seed.Saad);
            Assert.Equal(oldDemoNoNumbers, demoCard.GetProperty("aiReview").GetString());
            Assert.Equal(1, demoCard.GetProperty("aiReviewVersion").GetInt32());
            Assert.True(demoCard.GetProperty("aiReviewNeedsRefresh").GetBoolean());
            Assert.Equal(oldDemoNoNumbers, TestDatabase.Review(Seed.Saad).Review);
            Assert.Null(TestDatabase.ReviewVersion(Seed.Saad));

            var realCard = await sania.ReportCard(realId);
            Assert.Equal(oldRealReview, realCard.GetProperty("aiReview").GetString());
            Assert.Equal(1, realCard.GetProperty("aiReviewVersion").GetInt32());
            Assert.True(realCard.GetProperty("aiReviewNeedsRefresh").GetBoolean());
            Assert.Empty(api.Gemini.Calls);

            // 2) Explicit refresh for real student -> v2 fallback, privacy gate preserved (zero Gemini calls)
            var refreshedReal = await (await sania.WriteReview(realId)).Json();
            Assert.Equal("fallback", refreshedReal.GetProperty("aiReviewSource").GetString());
            Assert.Equal(2, refreshedReal.GetProperty("aiReviewVersion").GetInt32());
            Assert.Empty(api.Gemini.Calls);
            var realCardAfter = await sania.ReportCard(realId);
            Assert.Equal(2, realCardAfter.GetProperty("aiReviewVersion").GetInt32());
            Assert.False(realCardAfter.GetProperty("aiReviewNeedsRefresh").GetBoolean());

            // 3) Explicit refresh for demo student -> v2 AI review, aiReviewNeedsRefresh = false
            var refreshedDemo = await (await maryam.WriteReview(Seed.Saad)).Json();
            Assert.Equal("ai", refreshedDemo.GetProperty("aiReviewSource").GetString());
            Assert.Equal(2, refreshedDemo.GetProperty("aiReviewVersion").GetInt32());
            Assert.Single(api.Gemini.Calls);
            var demoCardAfter = await maryam.ReportCard(Seed.Saad);
            Assert.Equal(2, demoCardAfter.GetProperty("aiReviewVersion").GetInt32());
            Assert.False(demoCardAfter.GetProperty("aiReviewNeedsRefresh").GetBoolean());
        }

        [Fact]
        public async Task Provisional_review_with_drafts_requires_explicit_draft_change_caveat()
        {
            var sarahLike = BuildInputs("Sarah", "Final Term",
                ("English", 100, 85, true),
                ("Mathematics", 100, 92, true),
                ("Physics", 60, 55, false),
                ("Chemistry", 60, 48, false),
                ("Biology", 60, 52, true));

            // Plausible provisional review omitting the draft change caveat must be rejected
            const string missingCaveat =
                "Provisional review: [STUDENT] demonstrates solid results across the finalized subjects, " +
                "with Mathematics leading the finalized results. " +
                "Regular revision in Mathematics will help maintain this high standard of performance.";
            var (rejectedMissing, reasonMissing) = AiReviewService.CheckAnswer(missingCaveat, sarahLike);
            Assert.Null(rejectedMissing);
            Assert.Contains("draft marks can still change", reasonMissing);

            // Mentioning draft marks without saying they can change must also be rejected
            const string draftWithoutChange =
                "Provisional review: [STUDENT] recorded solid results led by Mathematics alongside draft marks in Physics and Chemistry. " +
                "Regular revision across all subjects is recommended.";
            var (rejectedNoChange, reasonNoChange) = AiReviewService.CheckAnswer(draftWithoutChange, sarahLike);
            Assert.Null(rejectedNoChange);
            Assert.Contains("draft marks can still change", reasonNoChange);

            // Valid provisional review explicitly stating that draft marks can still change is accepted
            const string validWithCaveat =
                "Provisional review: Among finalized subjects so far, [STUDENT] recorded solid results led by Mathematics, " +
                "while draft marks in Physics and Chemistry can still change. " +
                "Regular revision across all subjects is recommended.";
            var (accepted, acceptedReason) = AiReviewService.CheckAnswer(validWithCaveat, sarahLike);
            Assert.NotNull(accepted);
            Assert.Equal("", acceptedReason);
            Assert.Contains("Sarah", accepted);
            Assert.Contains("can still change", accepted);

            // Endpoint behavior: missing caveat -> falls back; with caveat -> saves source = "ai"
            await using var api = new ApiFactory(externalEnabled: true);
            var sania = await api.LoginAs(Seed.Sania);

            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(missingCaveat));
            var fallbackResp = await (await sania.WriteReview(Seed.Sarah)).Json();
            Assert.Equal("fallback", fallbackResp.GetProperty("aiReviewSource").GetString());
            Assert.Contains("draft marks can still change", fallbackResp.GetProperty("fallbackReason").GetString());
            Assert.Contains("remain subject to change", fallbackResp.GetProperty("aiReview").GetString());

            api.Gemini.Respond = (_, _) => Task.FromResult(FakeGemini.Text(validWithCaveat));
            var aiResp = await (await sania.WriteReview(Seed.Sarah)).Json();
            Assert.Equal("ai", aiResp.GetProperty("aiReviewSource").GetString());
            Assert.Equal(2, aiResp.GetProperty("aiReviewVersion").GetInt32());
            Assert.Equal(JsonValueKind.Null, aiResp.GetProperty("fallbackReason").ValueKind);
        }
    }
}
