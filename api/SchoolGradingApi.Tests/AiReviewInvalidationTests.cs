using System.Net;
using System.Net.Http.Json;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // A saved review is cleared (review, source and time all NULL) whenever one of its inputs changes:
    // a mark is added, changed or removed, a subject's submitted state changes, the exam is renamed,
    // a subject is renamed or its maximum changes, or the class gains / loses a subject.
    // Students whose inputs did not change keep their review.
    public class AiReviewInvalidationTests
    {
        public AiReviewInvalidationTests()
        {
            TestDatabase.Reset();
        }

        private static async Task Write(HttpClient client, params int[] studentIds)
        {
            foreach (int id in studentIds)
            {
                Assert.Equal(HttpStatusCode.OK, (await client.WriteReview(id)).StatusCode);
                Assert.NotNull(TestDatabase.Review(id).Review);
            }
        }

        private static void Cleared(int studentId)
        {
            Assert.Equal((null, null, null), TestDatabase.Review(studentId));
        }

        private static void Kept(int studentId)
        {
            var (review, source, time) = TestDatabase.Review(studentId);
            Assert.NotNull(review);
            Assert.Equal("fallback", source);
            Assert.NotNull(time);
        }

        [Fact]
        public async Task Changing_one_mark_clears_only_that_students_review()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            await Write(admin, Seed.Saad, Seed.Zara);
            var usman = await api.LoginAs(Seed.Usman);   // Physics in 9-A (submitted)
            int physics9A = Seed.Assignment(Seed.Class9A, Seed.Physics);

            // the same value again: nothing changes, nothing is cleared
            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(physics9A, new() { [Seed.Saad] = 41 })).StatusCode);
            Kept(Seed.Saad);

            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(physics9A, new() { [Seed.Saad] = 42 })).StatusCode);
            Cleared(Seed.Saad);
            Kept(Seed.Zara);

            // the GET shows it too
            var card = await admin.ReportCard(Seed.Saad);
            Assert.Equal(System.Text.Json.JsonValueKind.Null, card.GetProperty("aiReview").ValueKind);
            Assert.Equal(System.Text.Json.JsonValueKind.Null, card.GetProperty("aiReviewSource").ValueKind);
            Assert.Equal(System.Text.Json.JsonValueKind.Null, card.GetProperty("aiReviewUpdatedAt").ValueKind);
        }

        [Fact]
        public async Task Adding_or_removing_a_draft_mark_clears_that_student_only()
        {
            await using var api = new ApiFactory();
            var sania = await api.LoginAs(Seed.Sania);   // Class Teacher of 8-B
            await Write(sania, Seed.Sarah, Seed.Ahmed);
            var usman = await api.LoginAs(Seed.Usman);
            int physics8B = Seed.Assignment(Seed.Class8B, Seed.Physics);   // draft: only Sarah has a mark

            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(physics8B, new() { [Seed.Ahmed] = 40 })).StatusCode);
            Cleared(Seed.Ahmed);   // added
            Kept(Seed.Sarah);

            await Write(sania, Seed.Ahmed);
            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(physics8B, new() { [Seed.Sarah] = null })).StatusCode);
            Cleared(Seed.Sarah);   // removed
            Kept(Seed.Ahmed);
        }

        [Fact]
        public async Task A_final_submit_or_a_mark_cleared_from_a_submitted_subject_clears_the_whole_class()
        {
            await using var api = new ApiFactory();
            var sania = await api.LoginAs(Seed.Sania);
            var admin = await api.LoginAs(Seed.Admin);
            await Write(sania, Seed.Sarah, Seed.Ahmed);
            await Write(admin, Seed.Saad);
            var usman = await api.LoginAs(Seed.Usman);

            // 8-B Physics: Sarah keeps 55, the others get marks, then the final submit
            var marks = new Dictionary<int, int?> { [Seed.Sarah] = 55, [7] = 40, [8] = 41, [9] = 42, [10] = 43 };
            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(Seed.Assignment(Seed.Class8B, Seed.Physics),
                marks, submit: true, examName: "Final Term")).StatusCode);
            Cleared(Seed.Sarah);   // her mark did not change, but Physics is now submitted
            Cleared(Seed.Ahmed);
            Kept(Seed.Saad);       // another class

            // 9-A Physics was submitted: clearing one mark makes it "not submitted" for everyone
            await Write(admin, Seed.Saad, Seed.Zara);
            Assert.Equal(HttpStatusCode.OK, (await usman.SaveMarks(Seed.Assignment(Seed.Class9A, Seed.Physics),
                new() { [Seed.Zara] = null })).StatusCode);
            Cleared(Seed.Saad);
            Cleared(Seed.Zara);
        }

        [Fact]
        public async Task Renaming_the_exam_clears_every_review_the_same_name_clears_nothing()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var vp = await api.LoginAs(Seed.Vp);
            await Write(admin, Seed.Saad, Seed.Sarah);

            var same = await vp.PutAsJsonAsync("/api/settings/exam-name", new { examName = "Final Term", expectedExamName = "Final Term" });
            Assert.Equal(HttpStatusCode.OK, same.StatusCode);
            Kept(Seed.Saad);
            Kept(Seed.Sarah);

            var renamed = await vp.PutAsJsonAsync("/api/settings/exam-name", new { examName = "Pre-Board Exams", expectedExamName = "Final Term" });
            Assert.Equal(HttpStatusCode.OK, renamed.StatusCode);
            Cleared(Seed.Saad);
            Cleared(Seed.Sarah);

            // a new review is saved at the current version and reflects the new state without repeating the exam name
            var renewed = await (await admin.WriteReview(Seed.Saad)).Json();
            var text = renewed.GetProperty("aiReview").GetString()!;
            Assert.Equal(3, renewed.GetProperty("aiReviewVersion").GetInt32());
            Assert.DoesNotContain("Pre-Board Exams", text);
            Assert.Contains("Biology", text);
        }

        [Fact]
        public async Task Renaming_a_subject_or_changing_its_maximum_clears_the_reviews_of_its_classes()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            await Write(admin, Seed.Saad, Seed.Sarah);

            // saving the subject unchanged clears nothing
            var unchanged = await admin.PutAsJsonAsync("/api/subjects/" + Seed.Biology, new { name = "Biology", maxMarks = 60 });
            Assert.Equal(HttpStatusCode.OK, unchanged.StatusCode);
            Kept(Seed.Saad);

            // Changing the catalog default maxMarks does NOT overwrite existing class maxMarks, so reviews stay valid
            var maximum = await admin.PutAsJsonAsync("/api/subjects/" + Seed.Biology, new { name = "Biology", maxMarks = 70 });
            Assert.Equal(HttpStatusCode.OK, maximum.StatusCode);
            Kept(Seed.Saad);
            Kept(Seed.Sarah);

            // Changing the class-specific maxMarks of 8-B Chemistry clears 8-B reviews while keeping 9-A intact
            var classMaximum = await admin.PutAsJsonAsync("/api/classes/" + Seed.Class8B + "/assignments", new
            {
                classTeacherId = 3,
                subjectTeachers = new[] { new { subjectId = Seed.Chemistry, teacherId = (int?)3, maxMarks = (int?)70 } }
            });
            Assert.Equal(HttpStatusCode.OK, classMaximum.StatusCode);
            Cleared(Seed.Sarah);
            Kept(Seed.Saad);

            await Write(admin, Seed.Sarah);
            var renamed = await admin.PutAsJsonAsync("/api/subjects/" + Seed.Biology, new { name = "Life Sciences", maxMarks = 70 });
            Assert.Equal(HttpStatusCode.OK, renamed.StatusCode);
            Cleared(Seed.Saad);
            Cleared(Seed.Sarah);
        }

        [Fact]
        public async Task A_subject_added_to_or_removed_from_a_class_clears_that_class_only()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            await Write(admin, Seed.Saad, Seed.Sarah);

            var created = await admin.PostAsJsonAsync("/api/subjects", new { name = "Computer Science", maxMarks = 100 });
            Assert.Equal(HttpStatusCode.Created, created.StatusCode);
            int cs = (await created.Json()).GetProperty("id").GetInt32();

            // only a new teacher for English in 9-A: the subjects stay the same, nothing is cleared
            var teacherOnly = await admin.PutAsJsonAsync("/api/classes/" + Seed.Class9A + "/assignments", new
            {
                classTeacherId = 5,
                subjectTeachers = new[] { new { subjectId = Seed.English, teacherId = (int?)6 } }
            });
            Assert.Equal(HttpStatusCode.OK, teacherOnly.StatusCode);
            Kept(Seed.Saad);

            var added = await admin.PutAsJsonAsync("/api/classes/" + Seed.Class9A + "/assignments", new
            {
                classTeacherId = 5,
                subjectTeachers = new[] { new { subjectId = cs, teacherId = (int?)6 } }
            });
            Assert.Equal(HttpStatusCode.OK, added.StatusCode);
            Cleared(Seed.Saad);
            Kept(Seed.Sarah);   // 8-B did not change

            await Write(admin, Seed.Saad);
            var removed = await admin.PutAsJsonAsync("/api/classes/" + Seed.Class9A + "/assignments", new
            {
                classTeacherId = 5,
                subjectTeachers = new[] { new { subjectId = cs, teacherId = (int?)null } }
            });
            Assert.Equal(HttpStatusCode.OK, removed.StatusCode);
            Cleared(Seed.Saad);

            // the same through Edit User: Usman gets Computer Science in 8-B
            await Write(admin, Seed.Saad);
            // his duties now: Physics everywhere + English in 9-A (given above) + the new one
            var duties = Enumerable.Range(1, 5).Select(c => new { subjectId = Seed.Physics, classId = c })
                .Append(new { subjectId = Seed.English, classId = Seed.Class9A })
                .Append(new { subjectId = cs, classId = Seed.Class8B });
            var editUser = await admin.PutAsJsonAsync("/api/users/6", new
            {
                fullName = "Teacher Usman",
                contactEmail = "usman.teacher@gmail.com",
                classTeacherOfClassId = 4,
                assignments = duties
            });
            Assert.Equal(HttpStatusCode.OK, editUser.StatusCode);
            Cleared(Seed.Sarah);
            Kept(Seed.Saad);
        }

        [Fact]
        public async Task Adding_a_student_resets_submitted_subjects_and_clears_the_class()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            await Write(admin, Seed.Saad, Seed.Sarah);

            var maryam = await api.LoginAs(Seed.Maryam);
            var added = await maryam.PostAsJsonAsync("/api/classes/" + Seed.Class9A + "/students", new { fullName = "New Pupil", rollNo = "42" });
            Assert.Equal(HttpStatusCode.Created, added.StatusCode);
            Cleared(Seed.Saad);   // 9-A is no longer complete
            Kept(Seed.Sarah);
        }
    }
}
