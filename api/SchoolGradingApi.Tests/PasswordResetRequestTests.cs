using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using MySql.Data.MySqlClient;
using Xunit;

namespace SchoolGradingApi.Tests
{
    public class PasswordResetRequestTests
    {
        private const string GenericMessage =
            "If this account exists, your request has been sent to the school Admin.";

        public PasswordResetRequestTests()
        {
            TestDatabase.Reset();
        }

        [Fact]
        public async Task Known_unknown_deleted_and_admin_ids_return_identical_generic_response()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();
            var admin = await api.LoginAs(Seed.Admin);

            // Soft-delete Teacher Ahsan before testing a deleted Login ID
            using (var c = TestDatabase.Open())
                TestDatabase.Execute(c, "UPDATE users SET isDeleted = 1 WHERE LoginId = 'ahsan@school.com'");

            var payloads = new[]
            {
                Seed.Maryam,             // active teacher
                "nobody@school.com",     // unknown Login ID
                Seed.Ahsan,              // soft-deleted teacher
                Seed.Admin,              // admin Login ID (handled separately, never exposed)
            };

            string? baselineJson = null;
            foreach (var loginId in payloads)
            {
                var res = await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId });
                Assert.Equal(HttpStatusCode.OK, res.StatusCode);

                var raw = await res.Content.ReadAsStringAsync();
                if (baselineJson == null)
                    baselineJson = raw;
                else
                    Assert.Equal(baselineJson, raw);

                var body = JsonDocument.Parse(raw).RootElement;
                Assert.Equal(GenericMessage, body.GetProperty("message").GetString());
            }

            // Strictly ONE pending request (Maryam's); unknown / deleted / admin created zero rows
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM password_reset_requests")));

            var listRes = await admin.GetAsync("/api/auth/password-reset-requests");
            Assert.Equal(HttpStatusCode.OK, listRes.StatusCode);
            var list = await listRes.Json();
            Assert.Equal(1, list.GetArrayLength());
            Assert.Equal(Seed.Maryam, list[0].GetProperty("loginId").GetString());
            Assert.Equal("Class 9 - A", list[0].GetProperty("classTeacherOfClassName").GetString());
        }

        [Fact]
        public async Task Duplicate_pending_requests_create_only_one_pending_row_including_under_concurrency()
        {
            await using var api = new ApiFactory();
            var c1 = api.CreateClient();
            var c2 = api.CreateClient();

            // Sequential duplicate
            var first = await c1.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = "Maryam@School.com" });
            Assert.Equal(HttpStatusCode.OK, first.StatusCode);
            var second = await c1.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Maryam });
            Assert.Equal(HttpStatusCode.OK, second.StatusCode);

            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM password_reset_requests WHERE status = 'pending' AND UserId = 5")));

            // Concurrent duplicate for a different teacher (Usman, UserId = 6)
            var t1 = c1.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Usman });
            var t2 = c2.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Usman });
            var responses = await Task.WhenAll(t1, t2);
            Assert.All(responses, r => Assert.Equal(HttpStatusCode.OK, r.StatusCode));

            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM password_reset_requests WHERE status = 'pending' AND UserId = 6")));
        }

        [Fact]
        public async Task Rate_limiting_applies_identically_to_known_and_unknown_login_ids()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();

            // Default account limit is 3 per 15-minute window: 1..3 -> 200 OK, 4th -> 429
            for (int i = 0; i < 3; i++)
            {
                var known = await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Maryam });
                Assert.Equal(HttpStatusCode.OK, known.StatusCode);

                var unknown = await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = "missing.user@school.com" });
                Assert.Equal(HttpStatusCode.OK, unknown.StatusCode);
            }

            var knownThrottled = await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Maryam });
            var unknownThrottled = await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = "missing.user@school.com" });

            Assert.Equal(HttpStatusCode.TooManyRequests, knownThrottled.StatusCode);
            Assert.Equal(HttpStatusCode.TooManyRequests, unknownThrottled.StatusCode);
            Assert.Equal(
                await knownThrottled.Content.ReadAsStringAsync(),
                await unknownThrottled.Content.ReadAsStringAsync());
        }

        [Fact]
        public async Task Request_management_endpoints_require_admin_authorization()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();
            var teacher = await api.LoginAs(Seed.Maryam);
            var vp = await api.LoginAs(Seed.Vp);

            foreach (var client in new[] { anon, teacher, vp })
            {
                var expected = client == anon ? HttpStatusCode.Unauthorized : HttpStatusCode.Forbidden;

                var getRes = await client.GetAsync("/api/auth/password-reset-requests");
                Assert.Equal(expected, getRes.StatusCode);

                var rejectRes = await client.PostAsync("/api/auth/password-reset-requests/1/reject", null);
                Assert.Equal(expected, rejectRes.StatusCode);

                var resetRes = await client.PostAsJsonAsync("/api/auth/password-reset-requests/1/reset",
                    new { verifiedIdentity = true });
                Assert.Equal(expected, resetRes.StatusCode);
            }
        }

        [Fact]
        public async Task Reject_marks_request_rejected_keeps_old_password_working_and_allows_future_request()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();
            var admin = await api.LoginAs(Seed.Admin);

            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Usman })).StatusCode);

            var pending = await (await admin.GetAsync("/api/auth/password-reset-requests")).Json();
            var requestId = pending[0].GetProperty("id").GetInt32();

            var rejectRes = await admin.PostAsync($"/api/auth/password-reset-requests/{requestId}/reject", null);
            Assert.Equal(HttpStatusCode.OK, rejectRes.StatusCode);

            // Pending queue is empty again
            var afterPending = await (await admin.GetAsync("/api/auth/password-reset-requests")).Json();
            Assert.Equal(0, afterPending.GetArrayLength());

            // Database row is rejected with pending_key cleared
            using (var c = TestDatabase.Open())
            using (var cmd = new MySqlCommand(
                "SELECT status, pending_key, handled_by_admin_id, handled_at FROM password_reset_requests WHERE Id = " + requestId, c))
            using (var r = cmd.ExecuteReader())
            {
                Assert.True(r.Read());
                Assert.Equal("rejected", r.GetString(0));
                Assert.True(r.IsDBNull(1));
                Assert.Equal(1, r.GetInt32(2));
                Assert.False(r.IsDBNull(3));
            }

            // Usman's existing password ("123") still logs in with MustChangePassword == false
            var loginRes = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Usman, password = "123", portal = "staff" });
            Assert.Equal(HttpStatusCode.OK, loginRes.StatusCode);
            Assert.False((await loginRes.Json()).GetProperty("user").GetProperty("mustChangePassword").GetBoolean());

            // A new request can be submitted later once the previous one is no longer pending
            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Usman })).StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM password_reset_requests WHERE UserId = 6 AND status = 'pending'")));
        }

        [Fact]
        public async Task Reset_requires_verification_stores_no_plaintext_password_and_forces_change_on_next_login()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();
            var admin = await api.LoginAs(Seed.Admin);

            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Maryam })).StatusCode);

            var list = await (await admin.GetAsync("/api/auth/password-reset-requests")).Json();
            var requestId = list[0].GetProperty("id").GetInt32();

            // Must refuse without identity verification confirmation
            var unverified = await admin.PostAsJsonAsync($"/api/auth/password-reset-requests/{requestId}/reset",
                new { verifiedIdentity = false });
            Assert.Equal(HttpStatusCode.BadRequest, unverified.StatusCode);
            Assert.Equal("pending", TestDatabase.Scalar(
                "SELECT status FROM password_reset_requests WHERE Id = " + requestId)?.ToString());

            // Verify & reset
            var resolved = await admin.PostAsJsonAsync($"/api/auth/password-reset-requests/{requestId}/reset",
                new { verifiedIdentity = true });
            Assert.Equal(HttpStatusCode.OK, resolved.StatusCode);

            var creds = await resolved.Json();
            var tempPassword = creds.GetProperty("temporaryPassword").GetString()!;
            Assert.False(string.IsNullOrWhiteSpace(tempPassword));
            Assert.Equal(Seed.Maryam, creds.GetProperty("loginId").GetString());

            // password_reset_requests must have NO password columns at all
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'password_reset_requests' AND LOWER(column_name) LIKE '%pass%'")));
            Assert.Equal("resolved", TestDatabase.Scalar(
                "SELECT status FROM password_reset_requests WHERE Id = " + requestId)?.ToString());
            Assert.Null(TestDatabase.Scalar(
                "SELECT pending_key FROM password_reset_requests WHERE Id = " + requestId));

            // Old password no longer works
            var oldLogin = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Maryam, password = "123", portal = "staff" });
            Assert.Equal(HttpStatusCode.Unauthorized, oldLogin.StatusCode);

            // Temporary password logs in with MustChangePassword == true
            var tempLogin = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Maryam, password = tempPassword, portal = "staff" });
            Assert.Equal(HttpStatusCode.OK, tempLogin.StatusCode);
            var loginJson = await tempLogin.Json();
            Assert.True(loginJson.GetProperty("user").GetProperty("mustChangePassword").GetBoolean());

            var teacherClient = api.CreateClient();
            teacherClient.DefaultRequestHeaders.Authorization =
                new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", loginJson.GetProperty("token").GetString());

            // Forced password change blocks staff API endpoints until changed
            var blocked = await teacherClient.GetAsync("/api/assignments/mine");
            Assert.Equal(HttpStatusCode.Forbidden, blocked.StatusCode);

            var changed = await teacherClient.PostAsJsonAsync("/api/auth/change-password", new
            {
                currentPassword = tempPassword,
                newPassword = "NewStrongPassword!99"
            });
            Assert.Equal(HttpStatusCode.OK, changed.StatusCode);
            Assert.False((await changed.Json()).GetProperty("mustChangePassword").GetBoolean());

            var allowed = await teacherClient.GetAsync("/api/assignments/mine");
            Assert.Equal(HttpStatusCode.OK, allowed.StatusCode);
        }

        [Fact]
        public async Task Concurrent_admin_resets_or_reject_allow_strictly_one_to_succeed()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();
            var admin1 = await api.LoginAs(Seed.Admin);
            var admin2 = await api.LoginAs(Seed.Admin);

            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Maryam })).StatusCode);
            var list = await (await admin1.GetAsync("/api/auth/password-reset-requests")).Json();
            var requestId = list[0].GetProperty("id").GetInt32();

            // Race two concurrent Reset calls on the same pending request
            using var gate = new Barrier(2);
            var t1 = Task.Run(async () =>
            {
                gate.SignalAndWait();
                return await admin1.PostAsJsonAsync($"/api/auth/password-reset-requests/{requestId}/reset",
                    new { verifiedIdentity = true });
            });
            var t2 = Task.Run(async () =>
            {
                gate.SignalAndWait();
                return await admin2.PostAsJsonAsync($"/api/auth/password-reset-requests/{requestId}/reset",
                    new { verifiedIdentity = true });
            });

            var results = await Task.WhenAll(t1, t2);
            var successes = results.Where(r => r.StatusCode == HttpStatusCode.OK).ToList();
            var conflicts = results.Where(r => r.StatusCode == HttpStatusCode.Conflict).ToList();

            Assert.Single(successes);
            Assert.Single(conflicts);

            var winningPassword = (await successes[0].Json()).GetProperty("temporaryPassword").GetString()!;
            var loginOk = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Maryam, password = winningPassword, portal = "staff" });
            Assert.Equal(HttpStatusCode.OK, loginOk.StatusCode);

            // Second scenario: submit another request (Usman) and race Reset vs Reject
            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Usman })).StatusCode);
            var list2 = await (await admin1.GetAsync("/api/auth/password-reset-requests")).Json();
            var reqId2 = list2[0].GetProperty("id").GetInt32();

            using var gate2 = new Barrier(2);
            var rReset = Task.Run(async () =>
            {
                gate2.SignalAndWait();
                return await admin1.PostAsJsonAsync($"/api/auth/password-reset-requests/{reqId2}/reset",
                    new { verifiedIdentity = true });
            });
            var rReject = Task.Run(async () =>
            {
                gate2.SignalAndWait();
                return await admin2.PostAsync($"/api/auth/password-reset-requests/{reqId2}/reject", null);
            });

            var res2 = await Task.WhenAll(rReset, rReject);
            Assert.Single(res2, r => r.StatusCode == HttpStatusCode.OK);
            Assert.Single(res2, r => r.StatusCode == HttpStatusCode.Conflict);
        }

        [Fact]
        public async Task Manual_reset_password_endpoint_requires_verified_identity_and_clears_pending_request()
        {
            await using var api = new ApiFactory();
            var anon = api.CreateClient();
            var admin = await api.LoginAs(Seed.Admin);

            // Seed a pending reset request for Maryam (UserId = 5)
            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/password-reset-requests", new { loginId = Seed.Maryam })).StatusCode);

            // 1) Missing body -> 400 Bad Request, password unchanged, pending request untouched
            var missingBody = await admin.PostAsync("/api/auth/reset-password/5", null);
            Assert.Equal(HttpStatusCode.BadRequest, missingBody.StatusCode);

            // 2) Empty JSON -> 400 Bad Request
            var emptyJson = await admin.PostAsJsonAsync("/api/auth/reset-password/5", new { });
            Assert.Equal(HttpStatusCode.BadRequest, emptyJson.StatusCode);

            // 3) verifiedIdentity: false -> 400 Bad Request
            var falseVerified = await admin.PostAsJsonAsync("/api/auth/reset-password/5",
                new { verifiedIdentity = false });
            Assert.Equal(HttpStatusCode.BadRequest, falseVerified.StatusCode);

            // Old password still works and pending request stays open
            Assert.Equal(HttpStatusCode.OK,
                (await anon.PostAsJsonAsync("/api/auth/login",
                    new { loginId = Seed.Maryam, password = "123", portal = "staff" })).StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar(
                "SELECT COUNT(*) FROM password_reset_requests WHERE UserId = 5 AND status = 'pending'")));

            // 4) verifiedIdentity: true -> 200 OK, temp password issued, MustChangePassword = true, pending resolved
            var confirmed = await admin.PostAsJsonAsync("/api/auth/reset-password/5",
                new { verifiedIdentity = true });
            Assert.Equal(HttpStatusCode.OK, confirmed.StatusCode);

            var creds = await confirmed.Json();
            var tempPassword = creds.GetProperty("temporaryPassword").GetString()!;
            Assert.False(string.IsNullOrWhiteSpace(tempPassword));

            Assert.Equal(HttpStatusCode.Unauthorized,
                (await anon.PostAsJsonAsync("/api/auth/login",
                    new { loginId = Seed.Maryam, password = "123", portal = "staff" })).StatusCode);

            var tempLogin = await anon.PostAsJsonAsync("/api/auth/login",
                new { loginId = Seed.Maryam, password = tempPassword, portal = "staff" });
            Assert.Equal(HttpStatusCode.OK, tempLogin.StatusCode);
            Assert.True((await tempLogin.Json()).GetProperty("user").GetProperty("mustChangePassword").GetBoolean());

            Assert.Equal("resolved", TestDatabase.Scalar(
                "SELECT status FROM password_reset_requests WHERE UserId = 5")?.ToString());
            Assert.Null(TestDatabase.Scalar(
                "SELECT pending_key FROM password_reset_requests WHERE UserId = 5"));
        }
    }
}
