using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.helpers;
using Xunit;

namespace SchoolGradingApi.Tests
{
    public class ClassMaxMarksAndStudentEditTests
    {
        public ClassMaxMarksAndStudentEditTests() => TestDatabase.Reset();

        [Fact]
        public async Task Same_subject_can_have_different_max_marks_per_class_across_marks_tracker_report_and_ai_inputs()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var ahsan = await api.LoginAs(Seed.Ahsan); // teaches English everywhere

            // Create Class 2 - A (English = 50) and Class 10 - A (English = 75) reusing Seed.English (catalog default 100)
            var class2Res = await admin.PostAsJsonAsync("/api/classes", new
            {
                gradeName = "Class 2",
                section = "A",
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)4, maxMarks = (int?)50 }
                }
            });
            Assert.Equal(HttpStatusCode.Created, class2Res.StatusCode);
            var class2 = await class2Res.Json();
            var class2Id = class2.GetProperty("id").GetInt32();
            var assign2Id = class2.GetProperty("subjects")[0].GetProperty("assignmentId").GetInt32();
            Assert.Equal(50, class2.GetProperty("subjects")[0].GetProperty("maxMarks").GetInt32());

            var class10Res = await admin.PostAsJsonAsync("/api/classes", new
            {
                gradeName = "Class 10",
                section = "A",
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)4, maxMarks = (int?)75 }
                }
            });
            Assert.Equal(HttpStatusCode.Created, class10Res.StatusCode);
            var class10 = await class10Res.Json();
            var class10Id = class10.GetProperty("id").GetInt32();
            var assign10Id = class10.GetProperty("subjects")[0].GetProperty("assignmentId").GetInt32();
            Assert.Equal(75, class10.GetProperty("subjects")[0].GetProperty("maxMarks").GetInt32());

            // Only one reusable English subject exists
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM subjects WHERE Name = 'English'")));

            // Add one student to each class
            var s2Id = (await (await admin.PostAsJsonAsync($"/api/classes/{class2Id}/students", new { fullName = "Bilal", rollNo = "1" })).Json())
                .GetProperty("id").GetInt32();
            var s10Id = (await (await admin.PostAsJsonAsync($"/api/classes/{class10Id}/students", new { fullName = "Hina", rollNo = "1" })).Json())
                .GetProperty("id").GetInt32();

            // Teacher assignments endpoint reflects 50 and 75
            var mine = await (await ahsan.GetAsync("/api/assignments/mine")).Json();
            Assert.Equal(50, mine.EnumerateArray().First(a => a.GetProperty("id").GetInt32() == assign2Id).GetProperty("maxMarks").GetInt32());
            Assert.Equal(75, mine.EnumerateArray().First(a => a.GetProperty("id").GetInt32() == assign10Id).GetProperty("maxMarks").GetInt32());

            // Marks validation enforces class-specific max: 51 is rejected in Class 2 (max 50) but accepted in Class 10 (max 75)
            var badMarksRes = await ahsan.SaveMarks(assign2Id, new Dictionary<int, int?> { [s2Id] = 51 }, submit: false);
            Assert.Equal(HttpStatusCode.BadRequest, badMarksRes.StatusCode);

            var okMarks2Res = await ahsan.SaveMarks(assign2Id, new Dictionary<int, int?> { [s2Id] = 45 }, submit: true, examName: "Final Term");
            Assert.Equal(HttpStatusCode.OK, okMarks2Res.StatusCode);

            var okMarks10Res = await ahsan.SaveMarks(assign10Id, new Dictionary<int, int?> { [s10Id] = 60 }, submit: true, examName: "Final Term");
            Assert.Equal(HttpStatusCode.OK, okMarks10Res.StatusCode);

            // Tracker, Report Card, and ReviewInputs all use class-specific maxMarks (50 vs 75)
            var tracker2 = await (await admin.GetAsync($"/api/classes/{class2Id}/tracker")).Json();
            var tracker10 = await (await admin.GetAsync($"/api/classes/{class10Id}/tracker")).Json();
            Assert.Equal(50, tracker2.GetProperty("subjects")[0].GetProperty("maxMarks").GetInt32());
            Assert.Equal(75, tracker10.GetProperty("subjects")[0].GetProperty("maxMarks").GetInt32());

            var card2 = await admin.ReportCard(s2Id);
            var card10 = await admin.ReportCard(s10Id);
            Assert.Equal(50, card2.GetProperty("totalMax").GetInt32());
            Assert.Equal(90.0, card2.GetProperty("percentage").GetDouble());
            Assert.Equal(75, card10.GetProperty("totalMax").GetInt32());
            Assert.Equal(80.0, card10.GetProperty("percentage").GetDouble());

            using (var db = TestDatabase.NewContext())
            {
                var r2 = ReviewInputs.Read(db, s2Id)!;
                var r10 = ReviewInputs.Read(db, s10Id)!;
                Assert.Equal(50, r2.TotalMax);
                Assert.Equal(75, r10.TotalMax);
            }
        }

        [Fact]
        public async Task Changing_catalog_default_null_teacher_edits_and_max_marks_protections_work_correctly()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var ahsan = await api.LoginAs(Seed.Ahsan);
            var maryam = await api.LoginAs(Seed.Maryam);

            // Configure Class 9-C English = 55 (no marks yet, not submitted)
            var set55 = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9C}/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)4, maxMarks = (int?)55 }
                }
            });
            Assert.Equal(HttpStatusCode.OK, set55.StatusCode);

            // 1) Changing catalog Subject.MaxMarks (English -> 120) does NOT overwrite Class 9-C (55) or Class 9-A (100)
            var editSubj = await admin.PutAsJsonAsync($"/api/subjects/{Seed.English}", new { name = "English", maxMarks = 120 });
            Assert.Equal(HttpStatusCode.OK, editSubj.StatusCode);
            Assert.Equal(55, Convert.ToInt32(TestDatabase.Scalar("SELECT MaxMarks FROM teaching_assignments WHERE ClassId = 5 AND SubjectId = 1")));
            Assert.Equal(100, Convert.ToInt32(TestDatabase.Scalar("SELECT MaxMarks FROM teaching_assignments WHERE ClassId = 3 AND SubjectId = 1")));

            // 2) Adding English to a brand-new class with maxMarks = null uses the updated catalog default (120)
            var newClsRes = await admin.PostAsJsonAsync("/api/classes", new
            {
                gradeName = "Class 11",
                section = "A",
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)4, maxMarks = (int?)null }
                }
            });
            Assert.Equal(HttpStatusCode.Created, newClsRes.StatusCode);
            var newCls = await newClsRes.Json();
            Assert.Equal(120, newCls.GetProperty("subjects")[0].GetProperty("maxMarks").GetInt32());

            // 3) Reassigning teacher with maxMarks = null preserves existing class maxMarks (55)
            var reassign = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9C}/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)5, maxMarks = (int?)null }
                }
            });
            Assert.Equal(HttpStatusCode.OK, reassign.StatusCode);
            Assert.Equal(55, Convert.ToInt32(TestDatabase.Scalar("SELECT MaxMarks FROM teaching_assignments WHERE ClassId = 5 AND SubjectId = 1")));

            // 4) Enter draft mark 50 in Class 9-C English (max 55) + write AI review -> lowering maxMarks to 49 is refused (409)
            var assign9cId = Seed.Assignment(Seed.Class9C, Seed.English);
            Assert.Equal(HttpStatusCode.OK, (await maryam.SaveMarks(assign9cId, new Dictionary<int, int?> { [Seed.Areeba] = 50 }, submit: false)).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await admin.WriteReview(Seed.Areeba)).StatusCode);

            var lowerBelowMark = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9C}/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)5, maxMarks = (int?)49 }
                }
            });
            Assert.Equal(HttpStatusCode.Conflict, lowerBelowMark.StatusCode);

            // Raising maxMarks to 65 while unsubmitted succeeds and invalidates cached AI review
            var raiseUnsubmitted = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9C}/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)5, maxMarks = (int?)65 }
                }
            });
            Assert.Equal(HttpStatusCode.OK, raiseUnsubmitted.StatusCode);
            Assert.Equal(65, Convert.ToInt32(TestDatabase.Scalar("SELECT MaxMarks FROM teaching_assignments WHERE ClassId = 5 AND SubjectId = 1")));
            Assert.Null(TestDatabase.Scalar($"SELECT ai_review FROM students WHERE Id = {Seed.Areeba}"));

            // 5) Submitted assignment (Class 8-B English, max 100) blocks changing maxMarks (409), while teacher change keeps marks & SubmittedAt
            var changeSubmittedMax = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class8B}/assignments", new
            {
                classTeacherId = (int?)3,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)4, maxMarks = (int?)90 }
                }
            });
            Assert.Equal(HttpStatusCode.Conflict, changeSubmittedMax.StatusCode);

            var changeSubmittedTeacherOnly = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class8B}/assignments", new
            {
                classTeacherId = (int?)3,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)5, maxMarks = (int?)null }
                }
            });
            Assert.Equal(HttpStatusCode.OK, changeSubmittedTeacherOnly.StatusCode);
            Assert.Equal(85, TestDatabase.Mark(Seed.Sarah, Seed.English));
            Assert.NotNull(TestDatabase.Scalar("SELECT SubmittedAt FROM teaching_assignments WHERE ClassId = 2 AND SubjectId = 1"));

            // 6) Published class blocks changing maxMarks (409)
            Assert.Equal(HttpStatusCode.OK, (await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = true })).StatusCode);
            var changePublishedMax = await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/assignments", new
            {
                classTeacherId = (int?)5,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.English, teacherId = (int?)4, maxMarks = (int?)120 }
                }
            });
            Assert.Equal(HttpStatusCode.Conflict, changePublishedMax.StatusCode);
        }

        [Fact]
        public async Task Edit_student_updates_in_place_preserving_id_and_marks_and_enforces_rules()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var maryam = await api.LoginAs(Seed.Maryam); // Class Teacher of 9-A
            var sania = await api.LoginAs(Seed.Sania);   // Class Teacher of 8-B (not 9-A)
            var ahsan = await api.LoginAs(Seed.Ahsan);   // Subject teacher in 9-A (not Class Teacher)
            var vp = await api.LoginAs(Seed.Vp);

            // Unauthorized users cannot edit Class 9-A student Saad (id 11)
            Assert.Equal(HttpStatusCode.Forbidden, (await sania.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "X", rollNo = "9" })).StatusCode);
            Assert.Equal(HttpStatusCode.Forbidden, (await ahsan.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "X", rollNo = "9" })).StatusCode);
            Assert.Equal(HttpStatusCode.Forbidden, (await vp.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "X", rollNo = "9" })).StatusCode);

            // Invalid name / roll number
            Assert.Equal(HttpStatusCode.BadRequest, (await admin.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "   ", rollNo = "7" })).StatusCode);
            Assert.Equal(HttpStatusCode.BadRequest, (await admin.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "Saad", rollNo = "-1" })).StatusCode);

            // Duplicate roll number in Class 9-A (Zara has roll "02")
            Assert.Equal(HttpStatusCode.Conflict, (await admin.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "Saad Updated", rollNo = "2" })).StatusCode);

            // Published class blocks edit (409)
            Assert.Equal(HttpStatusCode.OK, (await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = true })).StatusCode);
            Assert.Equal(HttpStatusCode.Conflict, (await admin.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "Saad Updated", rollNo = "7" })).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = false })).StatusCode);

            // Admin edits Saad -> roll "7" normalizes to "07", preserves Student.Id and all 5 marks
            var editAdmin = await admin.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "Saad Khan", rollNo = "7" });
            Assert.Equal(HttpStatusCode.OK, editAdmin.StatusCode);
            var dto = await editAdmin.Json();
            Assert.Equal(Seed.Saad, dto.GetProperty("id").GetInt32());
            Assert.Equal("Saad Khan", dto.GetProperty("fullName").GetString());
            Assert.Equal("07", dto.GetProperty("rollNo").GetString());
            Assert.Equal(67, TestDatabase.Mark(Seed.Saad, Seed.Maths));
            Assert.Equal(5L, Convert.ToInt64(TestDatabase.Scalar($"SELECT COUNT(*) FROM marks WHERE StudentId = {Seed.Saad}")));

            // Class Teacher Maryam can also edit Saad back
            var editCt = await maryam.PutAsJsonAsync($"/api/students/{Seed.Saad}", new { fullName = "Saad Ali", rollNo = "01" });
            Assert.Equal(HttpStatusCode.OK, editCt.StatusCode);
            Assert.Equal(Seed.Saad, (await editCt.Json()).GetProperty("id").GetInt32());
            Assert.Equal(67, TestDatabase.Mark(Seed.Saad, Seed.Maths));
        }

        [Fact]
        public async Task Class_7A_Math_75_And_Class_8_Math_100_Full_Marks_And_Report_Card_Flow()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var maryam = await api.LoginAs(Seed.Maryam); // teacher id 5 (teaches Maths)

            // 1) Admin creates Class 7 - A with Mathematics (75 marks) and Class 8 - C with Mathematics (100 marks)
            var create7A = await admin.PostAsJsonAsync("/api/classes", new
            {
                gradeName = "Class 7",
                section = "A",
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.Maths, teacherId = (int?)5, maxMarks = (int?)75 }
                }
            });
            Assert.Equal(HttpStatusCode.Created, create7A.StatusCode);
            int class7A = (await create7A.Json()).GetProperty("id").GetInt32();

            var create8C = await admin.PostAsJsonAsync("/api/classes", new
            {
                gradeName = "Class 8",
                section = "C",
                classTeacherId = (int?)null,
                subjectTeachers = new[]
                {
                    new { subjectId = Seed.Maths, teacherId = (int?)5, maxMarks = (int?)100 }
                }
            });
            Assert.Equal(HttpStatusCode.Created, create8C.StatusCode);
            int class8C = (await create8C.Json()).GetProperty("id").GetInt32();

            // Same single reusable Mathematics subject exists (no duplicate created)
            var subjects = await (await admin.GetAsync("/api/subjects")).Json();
            Assert.Single(subjects.EnumerateArray(), s => s.GetProperty("name").GetString() == "Mathematics");

            // 2) Add one student to each class
            var s7Resp = await admin.PostAsJsonAsync($"/api/classes/{class7A}/students", new { fullName = "Bilal Seven", rollNo = "1" });
            Assert.Equal(HttpStatusCode.Created, s7Resp.StatusCode);
            int student7 = (await s7Resp.Json()).GetProperty("id").GetInt32();

            var s8Resp = await admin.PostAsJsonAsync($"/api/classes/{class8C}/students", new { fullName = "Hina Eight", rollNo = "1" });
            Assert.Equal(HttpStatusCode.Created, s8Resp.StatusCode);
            int student8 = (await s8Resp.Json()).GetProperty("id").GetInt32();

            // 3) Teacher Maryam sees both assignments with distinct maxMarks (75 vs 100)
            var mine = await (await maryam.GetAsync("/api/assignments/mine")).Json();
            var assign7A = mine.EnumerateArray().Single(a => a.GetProperty("classId").GetInt32() == class7A);
            var assign8C = mine.EnumerateArray().Single(a => a.GetProperty("classId").GetInt32() == class8C);
            Assert.Equal(75, assign7A.GetProperty("maxMarks").GetInt32());
            Assert.Equal(100, assign8C.GetProperty("maxMarks").GetInt32());

            int id7A = assign7A.GetProperty("id").GetInt32();
            int id8C = assign8C.GetProperty("id").GetInt32();

            // 4) API rejects > 75 in Class 7-A and > 100 in Class 8-C, then accepts valid marks & submit
            Assert.Equal(HttpStatusCode.BadRequest, (await maryam.SaveMarks(id7A, new() { [student7] = 76 })).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await maryam.SaveMarks(id7A, new() { [student7] = 60 }, submit: true, examName: "Final Term")).StatusCode);

            Assert.Equal(HttpStatusCode.BadRequest, (await maryam.SaveMarks(id8C, new() { [student8] = 101 })).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await maryam.SaveMarks(id8C, new() { [student8] = 85 }, submit: true, examName: "Final Term")).StatusCode);

            // 5) Report cards & reviews reflect 75 and 100 accurately
            var card7 = await admin.ReportCard(student7);
            Assert.Equal(60, card7.GetProperty("totalObtained").GetInt32());
            Assert.Equal(75, card7.GetProperty("totalMax").GetInt32());
            Assert.Equal(80.0, card7.GetProperty("percentage").GetDouble());

            var card8 = await admin.ReportCard(student8);
            Assert.Equal(85, card8.GetProperty("totalObtained").GetInt32());
            Assert.Equal(100, card8.GetProperty("totalMax").GetInt32());
            Assert.Equal(85.0, card8.GetDoubleOrNull("percentage"));

            var review7 = await (await admin.WriteReview(student7)).Json();
            Assert.True(review7.GetProperty("aiReview").GetString()!.Length <= 180);
        }
    }

    internal static class JsonTestExt
    {
        public static double? GetDoubleOrNull(this JsonElement e, string prop)
            => e.TryGetProperty(prop, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetDouble() : null;
    }
}
