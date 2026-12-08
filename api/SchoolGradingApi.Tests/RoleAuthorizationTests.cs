using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // Verifies server-side role & portal authorization across login portals, Admin-only endpoints,
    // and Staff-only endpoints using real JWT tokens.
    public class RoleAuthorizationTests
    {
        public RoleAuthorizationTests()
        {
            TestDatabase.Reset();
        }

        [Fact]
        public async Task Portal_login_enforces_staff_vs_admin_separation()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();

            // Staff portal allows VP, Class Teacher, and Subject Teacher; refuses Admin
            foreach (var staffLogin in new[] { Seed.Vp, Seed.Maryam, Seed.Usman })
            {
                var ok = await anon.PostAsJsonAsync("/api/auth/login",
                    new { loginId = staffLogin, password = "123", portal = "staff" });
                Assert.Equal(HttpStatusCode.OK, ok.StatusCode);
            }

            var adminOnStaff = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Admin, password = "123", portal = "staff" });
            Assert.Equal(HttpStatusCode.Forbidden, adminOnStaff.StatusCode);
            string adminMsg = (await adminOnStaff.Json()).GetProperty("message").GetString() ?? "";
            Assert.Contains("Admin Dashboard", adminMsg);
            Assert.DoesNotContain("Login as Admin", adminMsg);

            // Admin portal allows Admin; refuses VP, Class Teacher, and Subject Teacher
            var adminOnAdmin = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Admin, password = "123", portal = "admin" });
            Assert.Equal(HttpStatusCode.OK, adminOnAdmin.StatusCode);

            foreach (var staffLogin in new[] { Seed.Vp, Seed.Maryam, Seed.Usman })
            {
                var refused = await anon.PostAsJsonAsync("/api/auth/login",
                    new { loginId = staffLogin, password = "123", portal = "admin" });
                Assert.Equal(HttpStatusCode.Forbidden, refused.StatusCode);
                string msg = (await refused.Json()).GetProperty("message").GetString() ?? "";
                Assert.Contains("Admins only", msg);
            }
        }

        [Fact]
        public async Task Staff_tokens_get_403_on_every_admin_only_endpoint()
        {
            await using var api = new ApiFactory();

            var staffClients = new[]
            {
                await api.LoginAs(Seed.Vp),
                await api.LoginAs(Seed.Maryam),  // Class Teacher
                await api.LoginAs(Seed.Usman),   // Subject Teacher
            };

            Func<HttpClient, Task<HttpResponseMessage>>[] adminRequests =
            {
                c => c.GetAsync("/api/users"),
                c => c.PostAsync("/api/auth/register", JsonBody(new { fullName = "New Teacher", contactEmail = "new@school.com", role = "teacher" })),
                c => c.PutAsync("/api/users/3", JsonBody(new { fullName = "Edited", contactEmail = "edited@school.com" })),
                c => c.PostAsync("/api/auth/reset-password/3", null),
                c => c.DeleteAsync("/api/users/SoftDeleteById?id=3"),
                c => c.GetAsync("/api/users/GetDeleted"),
                c => c.PutAsync("/api/users/RestoreById?id=3", null),
                c => c.DeleteAsync("/api/users/HardDeleteById?id=3"),
                c => c.GetAsync("/api/subjects"),
                c => c.PostAsync("/api/subjects", JsonBody(new { name = "Art", maxMarks = 100 })),
                c => c.PutAsync("/api/subjects/1", JsonBody(new { name = "English Updated", maxMarks = 100 })),
                c => c.DeleteAsync("/api/subjects/1"),
                c => c.PostAsync("/api/classes", JsonBody(new { gradeName = "Class 10", section = "A" })),
                c => c.PutAsync("/api/classes/3", JsonBody(new { gradeName = "Class 9", section = "A" })),
                c => c.PutAsync("/api/classes/3/assignments", JsonBody(new { subjects = Array.Empty<object>() })),
                c => c.DeleteAsync("/api/classes/SoftDeleteById?id=3"),
                c => c.GetAsync("/api/classes/GetDeleted"),
                c => c.PutAsync("/api/classes/RestoreById?id=3", null),
                c => c.DeleteAsync("/api/classes/HardDeleteById?id=3"),
            };

            foreach (var client in staffClients)
            {
                foreach (var send in adminRequests)
                {
                    using var resp = await send(client);
                    Assert.Equal(HttpStatusCode.Forbidden, resp.StatusCode);
                }
            }
        }

        [Fact]
        public async Task Admin_token_has_admin_access_and_cannot_hit_teacher_or_vp_only_endpoints()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);

            Assert.Equal(HttpStatusCode.OK, (await admin.GetAsync("/api/users")).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await admin.GetAsync("/api/subjects")).StatusCode);
            Assert.Equal(HttpStatusCode.OK, (await admin.GetAsync("/api/classes")).StatusCode);

            var cardResp = await admin.GetAsync("/api/students/" + Seed.Saad + "/report-card");
            Assert.Equal(HttpStatusCode.OK, cardResp.StatusCode);
            var cardJson = await cardResp.Json();
            Assert.True(cardJson.GetProperty("canWriteReview").GetBoolean());
            Assert.False(cardJson.GetProperty("canPrint").GetBoolean());

            Assert.Equal(HttpStatusCode.Forbidden, (await admin.GetAsync("/api/assignments/mine")).StatusCode);
            Assert.Equal(HttpStatusCode.Forbidden,
                (await admin.PutAsync("/api/settings/exam-name", JsonBody(new { examName = "Mid Term", expectedExamName = "Final Term" }))).StatusCode);
            Assert.Equal(HttpStatusCode.Forbidden,
                (await admin.PutAsync("/api/settings/result-date", JsonBody(new { resultDate = (string?)null, expectedResultDate = (string?)null }))).StatusCode);
        }

        private static StringContent JsonBody(object value) =>
            new StringContent(JsonSerializer.Serialize(value), Encoding.UTF8, "application/json");
    }
}
