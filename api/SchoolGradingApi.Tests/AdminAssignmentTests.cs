using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Xunit;

namespace SchoolGradingApi.Tests
{
    public class AdminAssignmentTests
    {
        public AdminAssignmentTests() => TestDatabase.Reset();

        [Fact]
        public async Task Admin_can_add_and_remove_Sanias_subjects_without_a_contact_email()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            // Seeded teachers have no contact email. Class 9-C has no entered marks,
            // so its Chemistry assignment can be removed while Mathematics moves to Sania.
            var duties = Enumerable.Range(1, 5)
                .SelectMany(classId => new[] { Seed.Chemistry, Seed.Biology }
                    .Where(subjectId => classId != Seed.Class9C || subjectId != Seed.Chemistry)
                    .Select(subjectId => new { subjectId, classId }))
                .Append(new { subjectId = Seed.Maths, classId = Seed.Class9C });

            var response = await admin.PutAsJsonAsync("/api/users/3", new
            {
                fullName = "Teacher Sania",
                contactEmail = "",
                classTeacherOfClassId = Seed.Class8B,
                assignments = duties
            });

            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            Assert.Equal(Seed.Sania, TestDatabase.Scalar(
                "SELECT u.LoginId FROM teaching_assignments a JOIN users u ON u.Id = a.TeacherId " +
                "WHERE a.ClassId = 5 AND a.SubjectId = 2"));
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM teaching_assignments WHERE ClassId = 5 AND SubjectId = 4")));
        }

        [Fact]
        public async Task New_teacher_with_optional_email_and_one_subject_can_log_in_and_see_assignment()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            // Create an unused subject first so adding it to Class 9-C is a brand-new assignment
            var subjRes = await admin.PostAsJsonAsync("/api/subjects", new { name = "Computer Science", maxMarks = 100 });
            Assert.Equal(HttpStatusCode.Created, subjRes.StatusCode);
            var subjId = (await subjRes.Json()).GetProperty("id").GetInt32();

            var regRes = await admin.PostAsJsonAsync("/api/auth/register", new
            {
                fullName = "Teacher Zainab",
                role = "teacher",
                contactEmail = "",
                classTeacherOfClassId = (int?)null,
                assignments = new[] { new { subjectId = subjId, classId = Seed.Class9C } }
            });
            Assert.Equal(HttpStatusCode.Created, regRes.StatusCode);
            var creds = await regRes.Json();
            var loginId = creds.GetProperty("loginId").GetString()!;
            var tempPass = creds.GetProperty("temporaryPassword").GetString()!;

            // Verify teacher logs in, changes temporary password, and sees their assigned duty
            var teacherClient = api.CreateClient();
            var loginRes = await teacherClient.PostAsJsonAsync("/api/auth/login", new { loginId, password = tempPass, portal = "staff" });
            Assert.Equal(HttpStatusCode.OK, loginRes.StatusCode);
            var token = (await loginRes.Json()).GetProperty("token").GetString()!;
            teacherClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);

            var changeRes = await teacherClient.PostAsJsonAsync("/api/auth/change-password", new
            {
                currentPassword = tempPass,
                newPassword = "NewStrongPassword!1"
            });
            Assert.Equal(HttpStatusCode.OK, changeRes.StatusCode);

            var mineRes = await teacherClient.GetAsync("/api/assignments/mine");
            Assert.Equal(HttpStatusCode.OK, mineRes.StatusCode);
            var mine = await mineRes.Json();
            Assert.Single(mine.EnumerateArray());
            Assert.Equal("Computer Science", mine[0].GetProperty("subjectName").GetString());
            Assert.Equal("Class 9 - C", mine[0].GetProperty("className").GetString());
        }

        [Fact]
        public async Task Transferring_subject_with_marks_keeps_marks_and_submitted_status()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            // Class 9-A Mathematics (subject 2, class 3) is taught by Maryam (id 5), has marks and is submitted.
            // Give it to Usman (id 6) while keeping all of Usman's existing Physics assignments.
            var usmanDuties = Enumerable.Range(1, 5)
                .Select(classId => new { subjectId = Seed.Physics, classId })
                .Append(new { subjectId = Seed.Maths, classId = Seed.Class9A });

            var editRes = await admin.PutAsJsonAsync("/api/users/6", new
            {
                fullName = "Teacher Usman",
                contactEmail = "",
                classTeacherOfClassId = 4,
                assignments = usmanDuties
            });
            Assert.Equal(HttpStatusCode.OK, editRes.StatusCode);

            // Marks and SubmittedAt must survive
            Assert.Equal(67, TestDatabase.Mark(Seed.Saad, Seed.Maths));
            Assert.NotNull(TestDatabase.Scalar("SELECT SubmittedAt FROM teaching_assignments WHERE ClassId = 3 AND SubjectId = 2"));

            var usman = await api.LoginAs(Seed.Usman);
            var mine = await (await usman.GetAsync("/api/assignments/mine")).Json();
            Assert.Contains(mine.EnumerateArray(), a =>
                a.GetProperty("classId").GetInt32() == Seed.Class9A &&
                a.GetProperty("subjectId").GetInt32() == Seed.Maths &&
                a.GetProperty("submittedAt").ValueKind != JsonValueKind.Null);

            // Removing a subject with marks directly via EditUser is still refused (409)
            var removeRes = await admin.PutAsJsonAsync("/api/users/6", new
            {
                fullName = "Teacher Usman",
                contactEmail = "",
                classTeacherOfClassId = 4,
                assignments = Enumerable.Range(1, 5).Select(classId => new { subjectId = Seed.Physics, classId })
            });
            Assert.Equal(HttpStatusCode.Conflict, removeRes.StatusCode);
        }

        [Fact]
        public async Task Teacher_deletion_blocks_duties_exposes_duties_in_users_and_succeeds_after_reassign()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            // GET /api/users reports active teachingDuties
            var users = await (await admin.GetAsync("/api/users")).Json();
            var maryam = users.EnumerateArray().First(u => u.GetProperty("id").GetInt32() == 5);
            Assert.Equal(5, maryam.GetProperty("teachingDuties").GetArrayLength());

            // Blocked while Class Teacher
            var blockCt = await admin.DeleteAsync("/api/users/SoftDeleteById?id=5");
            Assert.Equal(HttpStatusCode.Conflict, blockCt.StatusCode);

            // Reassign Class 9-A Class Teacher to null, still blocked by teaching assignments
            var clearCt = await admin.PutAsJsonAsync("/api/classes/3/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = Array.Empty<object>()
            });
            Assert.Equal(HttpStatusCode.OK, clearCt.StatusCode);

            var blockSubj = await admin.DeleteAsync("/api/users/SoftDeleteById?id=5");
            Assert.Equal(HttpStatusCode.Conflict, blockSubj.StatusCode);

            // Reassign Maryam's 5 Maths assignments to Sania (id 3)
            foreach (var classId in Enumerable.Range(1, 5))
            {
                var moveRes = await admin.PutAsJsonAsync($"/api/classes/{classId}/assignments", new
                {
                    classTeacherId = classId == Seed.Class8B ? 3 : classId == 1 ? 4 : classId == 4 ? 6 : (int?)null,
                    subjectTeachers = new[] { new { subjectId = Seed.Maths, teacherId = (int?)3 } }
                });
                Assert.Equal(HttpStatusCode.OK, moveRes.StatusCode);
            }

            // Now Maryam has no duties and soft-deletes cleanly
            var delRes = await admin.DeleteAsync("/api/users/SoftDeleteById?id=5");
            Assert.Equal(HttpStatusCode.OK, delRes.StatusCode);

            // Marks remain intact, Maryam disappears from GET /api/users, and login fails (401)
            Assert.Equal(67, TestDatabase.Mark(Seed.Saad, Seed.Maths));
            var afterUsers = await (await admin.GetAsync("/api/users")).Json();
            Assert.DoesNotContain(afterUsers.EnumerateArray(), u => u.GetProperty("id").GetInt32() == 5);

            var anon = api.CreateClient();
            var loginRes = await anon.PostAsJsonAsync("/api/auth/login", new { loginId = Seed.Maryam, password = "123", portal = "staff" });
            Assert.Equal(HttpStatusCode.Unauthorized, loginRes.StatusCode);
        }

        [Fact]
        public async Task Subject_delete_blocker_matches_delete_endpoint_for_active_deleted_class_and_marks()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            // 1) Truly unused subject -> deleteBlocker is null and DELETE succeeds
            var unusedId = (await (await admin.PostAsJsonAsync("/api/subjects", new { name = "Art", maxMarks = 50 })).Json())
                .GetProperty("id").GetInt32();
            var list1 = await (await admin.GetAsync("/api/subjects")).Json();
            var art = list1.EnumerateArray().First(s => s.GetProperty("id").GetInt32() == unusedId);
            Assert.Equal(JsonValueKind.Null, art.GetProperty("deleteBlocker").ValueKind);
            Assert.Equal(HttpStatusCode.OK, (await admin.DeleteAsync($"/api/subjects/{unusedId}")).StatusCode);

            // 2) Subject taught only in a soft-deleted class -> classCount == 0, deleteBlocker != null, DELETE 409
            var onlyDeletedId = (await (await admin.PostAsJsonAsync("/api/subjects", new { name = "Civics", maxMarks = 50 })).Json())
                .GetProperty("id").GetInt32();
            var clsId = (await (await admin.PostAsJsonAsync("/api/classes", new
            {
                gradeName = "Class 10",
                section = "Z",
                classTeacherId = (int?)null,
                subjectTeachers = new[] { new { subjectId = onlyDeletedId, teacherId = (int?)3 } }
            })).Json()).GetProperty("id").GetInt32();
            Assert.Equal(HttpStatusCode.OK, (await admin.DeleteAsync($"/api/classes/SoftDeleteById?id={clsId}")).StatusCode);

            var list2 = await (await admin.GetAsync("/api/subjects")).Json();
            var civics = list2.EnumerateArray().First(s => s.GetProperty("id").GetInt32() == onlyDeletedId);
            Assert.Equal(0, civics.GetProperty("classCount").GetInt32());
            Assert.Contains("deleted class", civics.GetProperty("deleteBlocker").GetString(), StringComparison.OrdinalIgnoreCase);
            Assert.Equal(HttpStatusCode.Conflict, (await admin.DeleteAsync($"/api/subjects/{onlyDeletedId}")).StatusCode);

            // 3) Subject removed from active classes when it has no marks becomes deletable
            var removableId = (await (await admin.PostAsJsonAsync("/api/subjects", new { name = "Music", maxMarks = 50 })).Json())
                .GetProperty("id").GetInt32();
            Assert.Equal(HttpStatusCode.OK, (await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9C}/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = new[] { new { subjectId = removableId, teacherId = (int?)3 } }
            })).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await admin.PutAsJsonAsync($"/api/classes/{Seed.Class9C}/assignments", new
            {
                classTeacherId = (int?)null,
                subjectTeachers = new[] { new { subjectId = removableId, teacherId = (int?)null } }
            })).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await admin.DeleteAsync($"/api/subjects/{removableId}")).StatusCode);

            // 4) Subject with historical marks (e.g., English) is blocked
            var english = list2.EnumerateArray().First(s => s.GetProperty("id").GetInt32() == Seed.English);
            Assert.Equal(JsonValueKind.String, english.GetProperty("deleteBlocker").ValueKind);
            Assert.Equal(HttpStatusCode.Conflict, (await admin.DeleteAsync($"/api/subjects/{Seed.English}")).StatusCode);
        }

        [Fact]
        public async Task Historical_marks_alone_block_subject_deletion()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            // Simulate legacy data with marks retained after its teaching assignments were removed.
            using (var db = TestDatabase.Open())
                TestDatabase.Execute(db, "DELETE FROM teaching_assignments WHERE SubjectId = 1");

            var subjects = await (await admin.GetAsync("/api/subjects")).Json();
            var english = subjects.EnumerateArray().First(s => s.GetProperty("id").GetInt32() == Seed.English);
            Assert.Equal(0, english.GetProperty("classCount").GetInt32());
            Assert.Contains("marks", english.GetProperty("deleteBlocker").GetString(), StringComparison.OrdinalIgnoreCase);
            Assert.Equal(HttpStatusCode.Conflict, (await admin.DeleteAsync($"/api/subjects/{Seed.English}")).StatusCode);
        }

        [Fact]
        public async Task Student_deletion_removes_marks_and_published_class_blocks_delete()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var maryam = await api.LoginAs(Seed.Maryam);

            // Publish Class 9-A (where all subjects are submitted) -> Admin cannot delete Saad (409)
            Assert.Equal(HttpStatusCode.OK, (await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = true })).StatusCode);
            Assert.Equal(HttpStatusCode.Conflict, (await admin.DeleteAsync($"/api/students/{Seed.Saad}")).StatusCode);
            Assert.Equal(67, TestDatabase.Mark(Seed.Saad, Seed.Maths));

            // Unpublish -> Admin deletes Saad -> student and marks are removed and Admin notice is saved
            Assert.Equal(HttpStatusCode.OK, (await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = false })).StatusCode);
            var delRes = await admin.DeleteAsync($"/api/students/{Seed.Saad}");
            Assert.Equal(HttpStatusCode.OK, delRes.StatusCode);
            Assert.Null(TestDatabase.Mark(Seed.Saad, Seed.Maths));
            Assert.Equal("Admin", TestDatabase.Scalar(
                "SELECT RemovedByRole FROM student_removals WHERE ClassId = 3 ORDER BY Id DESC LIMIT 1"));
        }

        [Fact]
        public async Task Edit_user_rejects_invalid_duplicate_missing_and_published_assignments_without_mutating_duties()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var maryam = await api.LoginAs(Seed.Maryam);

            var baselineDuties = new[] { new { subjectId = Seed.Chemistry, classId = Seed.Class8B } };

            // Invalid / incomplete assignment entry (classId = 0)
            var invalidRes = await admin.PutAsJsonAsync("/api/users/3", new
            {
                fullName = "Teacher Sania",
                contactEmail = "",
                classTeacherOfClassId = Seed.Class8B,
                assignments = new object?[] { new { subjectId = Seed.English, classId = 0 } }
            });
            Assert.Equal(HttpStatusCode.BadRequest, invalidRes.StatusCode);

            // Null entry inside assignments list
            var nullItemRes = await admin.PutAsJsonAsync("/api/users/3", new
            {
                fullName = "Teacher Sania",
                contactEmail = "",
                classTeacherOfClassId = Seed.Class8B,
                assignments = new object?[] { null }
            });
            Assert.Equal(HttpStatusCode.BadRequest, nullItemRes.StatusCode);

            // Duplicate subject + class pair
            var dupRes = await admin.PutAsJsonAsync("/api/users/3", new
            {
                fullName = "Teacher Sania",
                contactEmail = "",
                classTeacherOfClassId = Seed.Class8B,
                assignments = new[]
                {
                    new { subjectId = Seed.English, classId = Seed.Class9C },
                    new { subjectId = Seed.English, classId = Seed.Class9C }
                }
            });
            Assert.Equal(HttpStatusCode.BadRequest, dupRes.StatusCode);

            // Missing class ID
            var missingClassRes = await admin.PutAsJsonAsync("/api/users/3", new
            {
                fullName = "Teacher Sania",
                contactEmail = "",
                classTeacherOfClassId = Seed.Class8B,
                assignments = new[] { new { subjectId = Seed.English, classId = 9999 } }
            });
            Assert.Equal(HttpStatusCode.BadRequest, missingClassRes.StatusCode);

            // Adding a brand-new subject to a published class is refused (409)
            var extraSubjectId = (await (await admin.PostAsJsonAsync("/api/subjects", new { name = "Economics", maxMarks = 100 })).Json())
                .GetProperty("id").GetInt32();
            Assert.Equal(HttpStatusCode.OK, (await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = true })).StatusCode);

            var publishedAddRes = await admin.PutAsJsonAsync("/api/users/3", new
            {
                fullName = "Teacher Sania",
                contactEmail = "",
                classTeacherOfClassId = Seed.Class8B,
                assignments = Enumerable.Append(baselineDuties, new { subjectId = extraSubjectId, classId = Seed.Class9A })
            });
            Assert.Equal(HttpStatusCode.Conflict, publishedAddRes.StatusCode);

            // Sania's original 10 assignments remained completely intact after all rejected edits
            Assert.Equal(10L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM teaching_assignments WHERE TeacherId = 3")));
        }
    }
}
