using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using SchoolGradingApi.helpers;
using Xunit;

namespace SchoolGradingApi.Tests
{
    public class PushAndReadReceiptTests
    {
        private static int Assignment8BPhysics => Seed.Assignment(Seed.Class8B, Seed.Physics); // Class Teacher Sania -> Usman

        [Fact]
        public async Task Device_tokens_support_long_tokens_account_switching_and_logout_removal()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var usman = await factory.LoginAs(Seed.Usman);
            var ahsan = await factory.LoginAs(Seed.Ahsan);

            var longToken = new string('A', 1024) + ":APA91b" + new string('Z', 120);
            Assert.True(longToken.Length > 1000);

            // Reject invalid tokens
            var emptyResp = await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "   ", platform = "android" });
            Assert.Equal(HttpStatusCode.BadRequest, emptyResp.StatusCode);

            // Register 1150-char token for Usman
            var reg1 = await usman.PostAsJsonAsync("/api/notifications/devices", new { token = longToken, platform = "android" });
            Assert.Equal(HttpStatusCode.OK, reg1.StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM device_tokens")));
            Assert.Equal(6L, Convert.ToInt64(TestDatabase.Scalar("SELECT UserId FROM device_tokens")));
            Assert.Equal((long)longToken.Length, Convert.ToInt64(TestDatabase.Scalar("SELECT CHAR_LENGTH(token) FROM device_tokens")));

            // Account switch on the same device: Ahsan logs in and registers the same token -> reassigned to Ahsan (4)
            var reg2 = await ahsan.PostAsJsonAsync("/api/notifications/devices", new { token = longToken, platform = "android" });
            Assert.Equal(HttpStatusCode.OK, reg2.StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM device_tokens")));
            Assert.Equal(4L, Convert.ToInt64(TestDatabase.Scalar("SELECT UserId FROM device_tokens")));

            // Usman logging out does NOT delete Ahsan's reassigned token
            var unregOther = await usman.SendAsync(new HttpRequestMessage(HttpMethod.Delete, "/api/notifications/devices")
            {
                Content = JsonContent.Create(new { token = longToken, platform = "android" })
            });
            Assert.Equal(HttpStatusCode.OK, unregOther.StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM device_tokens")));

            // Ahsan logs out -> token removed
            var unregAhsan = await ahsan.SendAsync(new HttpRequestMessage(HttpMethod.Delete, "/api/notifications/devices")
            {
                Content = JsonContent.Create(new { token = longToken, platform = "android" })
            });
            Assert.Equal(HttpStatusCode.OK, unregAhsan.StatusCode);
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM device_tokens")));
        }

        [Fact]
        public async Task Remind_saves_inbox_first_prunes_invalid_tokens_and_handles_push_failure_honestly()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            // Case 1: no devices registered -> saved in MySQL, pushStatus = no_devices
            var r1 = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "First nudge" });
            Assert.Equal(HttpStatusCode.Created, r1.StatusCode);
            var j1 = await r1.Json();
            Assert.Equal("no_devices", j1.GetProperty("pushStatus").GetString());
            Assert.Contains("phone push could not be confirmed", j1.GetProperty("message").GetString());
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'class_teacher_reminder'")));

            // Retry within cooldown -> 429, notification count stays 1
            var retry = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Retry" });
            Assert.Equal(HttpStatusCode.TooManyRequests, retry.StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'class_teacher_reminder'")));

            // Case 2: Usman registers token, mark old reminder read, then simulate FCM failure + UNREGISTERED token pruning
            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "invalid-old-token-xyz", platform = "android" });
            await usman.PutAsync("/api/notifications/" + j1.GetProperty("id").GetInt32() + "/read", null);

            // Clear cooldown age for test by moving CreatedAt back >60m
            TestDatabase.Execute(TestDatabase.Open(), "UPDATE notifications SET CreatedAt = DATE_SUB(UTC_TIMESTAMP(), INTERVAL 2 HOUR)");

            factory.PushSender.NextOutcome = FcmPushOutcome.Failed;
            factory.PushSender.ReturnFirstTokenInvalid = true;
            var r2 = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Second nudge" });
            Assert.Equal(HttpStatusCode.Created, r2.StatusCode);
            var j2 = await r2.Json();
            Assert.Equal("failed", j2.GetProperty("pushStatus").GetString());
            Assert.Contains("phone push could not be confirmed", j2.GetProperty("message").GetString());
            // Inbox row still saved AND invalid token pruned from DB
            Assert.Equal(2L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'class_teacher_reminder'")));
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM device_tokens")));
        }

        [Fact]
        public async Task Explicit_read_sets_read_at_once_and_deduplicates_sender_receipts_even_under_concurrency()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            // Sania registers her phone so she gets push for the read receipt too
            await sania.PostAsJsonAsync("/api/notifications/devices", new { token = "sania-device-token", platform = "android" });
            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "usman-device-token", platform = "android" });

            var sendResp = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Check Physics" });
            Assert.Equal(HttpStatusCode.Created, sendResp.StatusCode);
            var sendJson = await sendResp.Json();
            Assert.Equal("sent", sendJson.GetProperty("pushStatus").GetString());
            int reminderId = sendJson.GetProperty("id").GetInt32();

            // Sender sees "waiting" before Usman marks read
            var sentBefore = await (await sania.GetAsync("/api/notifications/sent?classId=" + Seed.Class8B)).Json();
            Assert.Single(sentBefore.EnumerateArray());
            Assert.Equal("waiting", sentBefore[0].GetProperty("status").GetString());
            Assert.Equal(JsonValueKind.Null, sentBefore[0].GetProperty("readAt").ValueKind);

            // Concurrent MarkRead calls + repeated MarkAllRead -> strictly ONE receipt, ONE read_at
            var t1 = usman.PutAsync($"/api/notifications/{reminderId}/read", null);
            var t2 = usman.PutAsync($"/api/notifications/{reminderId}/read", null);
            var t3 = usman.PutAsync("/api/notifications/read-all", null);
            await Task.WhenAll(t1, t2, t3);

            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));
            var firstReadAt = TestDatabase.Scalar("SELECT read_at FROM notifications WHERE Id = " + reminderId);
            Assert.NotNull(firstReadAt);

            // MarkRead again does not change read_at or add another receipt
            await Task.Delay(50);
            await usman.PutAsync($"/api/notifications/{reminderId}/read", null);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));
            Assert.Equal(firstReadAt, TestDatabase.Scalar("SELECT read_at FROM notifications WHERE Id = " + reminderId));

            // Sania receives the read receipt in her inbox and sees "marked_read" in /sent
            var saniaInbox = await (await sania.GetAsync("/api/notifications")).Json();
            var receipt = saniaInbox.GetProperty("items").EnumerateArray().FirstOrDefault(i => i.GetProperty("type").GetString() == "reminder_read_receipt");
            Assert.Equal(JsonValueKind.Object, receipt.ValueKind);
            Assert.Contains("Teacher Usman", receipt.GetProperty("message").GetString());

            var sentAfter = await (await sania.GetAsync("/api/notifications/sent?classId=" + Seed.Class8B)).Json();
            Assert.Equal("marked_read", sentAfter[0].GetProperty("status").GetString());
            Assert.NotEqual(JsonValueKind.Null, sentAfter[0].GetProperty("readAt").ValueKind);
        }

        [Fact]
        public async Task MarkAllRead_sets_read_at_and_creates_one_receipt_per_unread_reminder()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            var resp = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics });
            int id = (await resp.Json()).GetProperty("id").GetInt32();

            var readAll1 = await usman.PutAsync("/api/notifications/read-all", null);
            Assert.Equal(HttpStatusCode.OK, readAll1.StatusCode);
            Assert.NotNull(TestDatabase.Scalar("SELECT read_at FROM notifications WHERE Id = " + id));
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));

            var readAll2 = await usman.PutAsync("/api/notifications/read-all", null);
            Assert.Equal(HttpStatusCode.OK, readAll2.StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));
        }

        [Fact]
        public async Task Automatic_cleanup_after_marks_submission_does_not_set_read_at_or_create_receipt()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            var resp = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics });
            int reminderId = (await resp.Json()).GetProperty("id").GetInt32();

            // Usman submits Physics marks for all 5 students of Class 8 - B (id 6..10)
            var marks = new Dictionary<int, int?> { [6] = 50, [7] = 45, [8] = 40, [9] = 55, [10] = 48 };
            var submitResp = await usman.SaveMarks(Assignment8BPhysics, marks, submit: true, examName: "Final Term");
            Assert.Equal(HttpStatusCode.OK, submitResp.StatusCode);

            // IsRead = 1 (auto-cleared), but read_at MUST stay NULL and zero read receipts created
            Assert.Equal(true, TestDatabase.Scalar("SELECT IsRead FROM notifications WHERE Id = " + reminderId));
            Assert.Null(TestDatabase.Scalar("SELECT read_at FROM notifications WHERE Id = " + reminderId));
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));

            // Calling MarkRead on that auto-cleared notification must NOT retroactively stamp read_at or create a receipt
            await usman.PutAsync($"/api/notifications/{reminderId}/read", null);
            Assert.Null(TestDatabase.Scalar("SELECT read_at FROM notifications WHERE Id = " + reminderId));
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));

            // Sender view reports "marks_submitted", never "marked_read"
            var sent = await (await sania.GetAsync("/api/notifications/sent?classId=" + Seed.Class8B)).Json();
            Assert.Equal("marks_submitted", sent[0].GetProperty("status").GetString());
        }

        [Fact]
        public async Task Legacy_read_row_without_read_at_reports_unknown_and_sent_endpoint_is_sender_only()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var sania = await factory.LoginAs(Seed.Sania);
            var ahsan = await factory.LoginAs(Seed.Ahsan);
            var vp = await factory.LoginAs(Seed.Vp);
            var admin = await factory.LoginAs(Seed.Admin);

            var resp = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics });
            int reminderId = (await resp.Json()).GetProperty("id").GetInt32();

            // Simulate legacy row: IsRead = 1, read_at = NULL
            TestDatabase.Execute(TestDatabase.Open(), $"UPDATE notifications SET IsRead = 1, read_at = NULL WHERE Id = {reminderId}");

            var sentSania = await (await sania.GetAsync("/api/notifications/sent?classId=" + Seed.Class8B)).Json();
            Assert.Equal("unknown", sentSania[0].GetProperty("status").GetString());
            Assert.Equal(JsonValueKind.Null, sentSania[0].GetProperty("readAt").ValueKind);

            // Another teacher cannot see Sania's sent reminders
            var sentAhsan = await (await ahsan.GetAsync("/api/notifications/sent")).Json();
            Assert.Empty(sentAhsan.EnumerateArray());

            // VP and Admin are forbidden (403)
            Assert.Equal(HttpStatusCode.Forbidden, (await vp.GetAsync("/api/notifications/sent")).StatusCode);
            Assert.Equal(HttpStatusCode.Forbidden, (await admin.GetAsync("/api/notifications/sent")).StatusCode);
        }

        [Fact]
        public async Task Scheduled_deadline_check_requires_secret_pushes_new_reminders_and_deduplicates_concurrently()
        {
            TestDatabase.Reset();
            using (var noSecretFactory = new ApiFactory(cronSecret: ""))
            {
                var unconfClient = noSecretFactory.CreateClient();
                var unconfResp = await unconfClient.PostAsync("/api/notifications/run-deadline-check", null);
                Assert.Equal(HttpStatusCode.ServiceUnavailable, unconfResp.StatusCode);
            }

            using var factory = new ApiFactory();
            var anon = factory.CreateClient();
            Assert.Equal(HttpStatusCode.Unauthorized, (await anon.PostAsync("/api/notifications/run-deadline-check", null)).StatusCode);

            var wrong = factory.CreateClient();
            wrong.DefaultRequestHeaders.Add("X-Cron-Secret", "wrong-secret");
            Assert.Equal(HttpStatusCode.Unauthorized, (await wrong.PostAsync("/api/notifications/run-deadline-check", null)).StatusCode);

            // Set Result Date = today + 2 days (Pakistan time) -> triggers urgent deadline reminder
            var vp = await factory.LoginAs(Seed.Vp);
            var today = (await (await vp.GetAsync("/api/settings/result-date")).Json()).GetProperty("today").GetString()!;
            var targetDate = DateOnly.Parse(today).AddDays(2).ToString("yyyy-MM-dd");
            var setResp = await vp.PutAsJsonAsync("/api/settings/result-date", new
            {
                resultDate = targetDate,
                expectedResultDate = (string?)null
            });
            Assert.Equal(HttpStatusCode.OK, setResp.StatusCode);

            // Register a device token for Usman so we verify scheduled check pushes
            var usman = await factory.LoginAs(Seed.Usman);
            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "usman-cron-token", platform = "android" });

            var cron = factory.CreateClient();
            cron.DefaultRequestHeaders.Add("X-Cron-Secret", ApiFactory.DefaultCronSecret);

            // Concurrent invocations must still create only ONE deadline reminder per teacher
            var responses = await Task.WhenAll(
                cron.PostAsync("/api/notifications/run-deadline-check", null),
                cron.PostAsync("/api/notifications/run-deadline-check", null));

            Assert.Equal(HttpStatusCode.OK, responses[0].StatusCode);
            Assert.Equal(HttpStatusCode.OK, responses[1].StatusCode);

            // 4 seed teachers (Sania, Ahsan, Maryam, Usman): Maryam has 9-A submitted, wait — Maryam also teaches Maths in 8-A/9-B/9-C (pending), so all 4 have pending subjects
            Assert.Equal(4L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'deadline_urgent'")));
            // Usman's device received exactly 1 push for his deadline reminder
            Assert.Single(factory.PushSender.SentCalls);
            Assert.Equal("deadline_urgent", factory.PushSender.SentCalls[0].Payload.Type);

            // Second run creates 0 new reminders
            var r3 = await cron.PostAsync("/api/notifications/run-deadline-check", null);
            var j3 = await r3.Json();
            Assert.Equal(0, j3.GetProperty("createdCount").GetInt32());
        }

        [Fact]
        public async Task GetNotifications_pushes_newly_created_deadline_reminder_once_and_cron_skips_duplicate()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var vp = await factory.LoginAs(Seed.Vp);
            var usman = await factory.LoginAs(Seed.Usman);

            var today = (await (await vp.GetAsync("/api/settings/result-date")).Json()).GetProperty("today").GetString()!;
            var targetDate = DateOnly.Parse(today).AddDays(2).ToString("yyyy-MM-dd");
            await vp.PutAsJsonAsync("/api/settings/result-date", new
            {
                resultDate = targetDate,
                expectedResultDate = (string?)null
            });

            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "usman-get-token", platform = "android" });

            // GET /api/notifications creates and pushes Usman's deadline reminder once
            var inboxResp = await usman.GetAsync("/api/notifications");
            Assert.Equal(HttpStatusCode.OK, inboxResp.StatusCode);
            Assert.Single(factory.PushSender.SentCalls);
            Assert.Equal("deadline_urgent", factory.PushSender.SentCalls[0].Payload.Type);
            Assert.Equal(TokenHasher.Sha256Hex("usman-get-token"), factory.PushSender.SentCalls[0].TokenHashes[0]);

            // Repeat GET does not create or push again
            await usman.GetAsync("/api/notifications");
            Assert.Single(factory.PushSender.SentCalls);

            // Scheduled cron later creates for the other 3 teachers, but skips Usman (already created & pushed)
            var cron = factory.CreateClient();
            cron.DefaultRequestHeaders.Add("X-Cron-Secret", ApiFactory.DefaultCronSecret);
            var cronResp = await cron.PostAsync("/api/notifications/run-deadline-check", null);
            Assert.Equal(HttpStatusCode.OK, cronResp.StatusCode);
            var cronJson = await cronResp.Json();
            Assert.Equal(3, cronJson.GetProperty("createdCount").GetInt32());
            Assert.Single(factory.PushSender.SentCalls);
            Assert.Equal(4L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'deadline_urgent'")));
        }

        [Fact]
        public async Task Throwing_push_sender_never_fails_saved_remind_read_or_deadline_endpoints()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var vp = await factory.LoginAs(Seed.Vp);
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            await sania.PostAsJsonAsync("/api/notifications/devices", new { token = "sania-throw-tok", platform = "android" });
            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "usman-throw-tok", platform = "android" });

            factory.PushSender.ThrowOnSend = new InvalidOperationException("Simulated unexpected FCM client failure");

            // 1) POST /api/notifications/remind still returns 201 with honest pushStatus = failed
            var remindResp = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Keep saved" });
            Assert.Equal(HttpStatusCode.Created, remindResp.StatusCode);
            var remindJson = await remindResp.Json();
            Assert.Equal("failed", remindJson.GetProperty("pushStatus").GetString());
            Assert.Contains("phone push could not be confirmed", remindJson.GetProperty("message").GetString());
            int reminderId = remindJson.GetProperty("id").GetInt32();
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Id = " + reminderId)));

            // 2) PUT /api/notifications/{id}/read still returns 200 and saves read_at + receipt even if pushing receipt throws
            var readResp = await usman.PutAsync($"/api/notifications/{reminderId}/read", null);
            Assert.Equal(HttpStatusCode.OK, readResp.StatusCode);
            Assert.NotNull(TestDatabase.Scalar("SELECT read_at FROM notifications WHERE Id = " + reminderId));
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));

            // 3) GET /api/notifications and run-deadline-check still succeed when pushing deadline reminders throws
            var today = (await (await vp.GetAsync("/api/settings/result-date")).Json()).GetProperty("today").GetString()!;
            await vp.PutAsJsonAsync("/api/settings/result-date", new
            {
                resultDate = DateOnly.Parse(today).AddDays(2).ToString("yyyy-MM-dd"),
                expectedResultDate = (string?)null
            });

            var getResp = await usman.GetAsync("/api/notifications");
            Assert.Equal(HttpStatusCode.OK, getResp.StatusCode);
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'deadline_urgent' AND RecipientUserId = 6")));

            var cron = factory.CreateClient();
            cron.DefaultRequestHeaders.Add("X-Cron-Secret", ApiFactory.DefaultCronSecret);
            var cronResp = await cron.PostAsync("/api/notifications/run-deadline-check", null);
            Assert.Equal(HttpStatusCode.OK, cronResp.StatusCode);
            var cronJson = await cronResp.Json();
            Assert.Equal(3, cronJson.GetProperty("createdCount").GetInt32());
            Assert.Equal(1, cronJson.GetProperty("pushFailedCount").GetInt32()); // Sania has a token and threw
        }

        [Fact]
        public void IsInvalidTokenError_only_matches_confirmed_unregistered_or_invalid_token_responses()
        {
            // Unrelated 404s MUST NOT prune tokens
            Assert.False(FcmPushService.IsInvalidTokenError(HttpStatusCode.NotFound, ""));
            Assert.False(FcmPushService.IsInvalidTokenError(HttpStatusCode.NotFound, "<html>404 Not Found</html>"));
            Assert.False(FcmPushService.IsInvalidTokenError(HttpStatusCode.NotFound,
                """{"error":{"code":404,"message":"Requested entity was not found.","status":"NOT_FOUND"}}"""));

            // Unrelated 400 INVALID_ARGUMENT MUST NOT prune tokens
            Assert.False(FcmPushService.IsInvalidTokenError(HttpStatusCode.BadRequest,
                """{"error":{"code":400,"message":"Invalid JSON payload received.","status":"INVALID_ARGUMENT"}}"""));

            // Confirmed FCM UNREGISTERED -> true
            Assert.True(FcmPushService.IsInvalidTokenError(HttpStatusCode.NotFound,
                """{"error":{"code":404,"message":"Requested entity was not found.","status":"NOT_FOUND","details":[{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError","errorCode":"UNREGISTERED"}]}}"""));

            // Confirmed FCM invalid registration token -> true
            Assert.True(FcmPushService.IsInvalidTokenError(HttpStatusCode.BadRequest,
                """{"error":{"code":400,"message":"The registration token is not a valid FCM registration token","status":"INVALID_ARGUMENT"}}"""));
        }

        [Fact]
        public async Task Simultaneous_remind_requests_are_serialized_by_cooldown_lock()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var c1 = await factory.LoginAs(Seed.Sania);
            var c2 = await factory.LoginAs(Seed.Sania);
            var c3 = await factory.LoginAs(Seed.Sania);
            var c4 = await factory.LoginAs(Seed.Sania);

            var responses = await Task.WhenAll(
                c1.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Race 1" }),
                c2.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Race 2" }),
                c3.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Race 3" }),
                c4.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = "Race 4" }));

            Assert.Equal(1, responses.Count(r => r.StatusCode == HttpStatusCode.Created));
            Assert.Equal(3, responses.Count(r => r.StatusCode == HttpStatusCode.TooManyRequests));
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar(
                $"SELECT COUNT(*) FROM notifications WHERE Type = 'class_teacher_reminder' AND AssignmentId = {Assignment8BPhysics}")));
        }

        [Fact]
        public async Task Fcm_payloads_contain_no_reminder_details_while_authenticated_inbox_remains_detailed()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var vp = await factory.LoginAs(Seed.Vp);
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            await sania.PostAsJsonAsync("/api/notifications/devices", new { token = "sania-priv-tok", platform = "android" });
            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "usman-priv-tok", platform = "android" });

            const string secretNote = "CONFIDENTIAL_NOTE_42";
            var remindResp = await sania.PostAsJsonAsync("/api/notifications/remind", new { assignmentId = Assignment8BPhysics, message = secretNote });
            Assert.Equal(HttpStatusCode.Created, remindResp.StatusCode);
            int reminderId = (await remindResp.Json()).GetProperty("id").GetInt32();

            // Read receipt push + urgent deadline push
            await usman.PutAsync($"/api/notifications/{reminderId}/read", null);
            var today = (await (await vp.GetAsync("/api/settings/result-date")).Json()).GetProperty("today").GetString()!;
            var resultDate = DateOnly.Parse(today).AddDays(2).ToString("yyyy-MM-dd");
            await vp.PutAsJsonAsync("/api/settings/result-date", new { resultDate, expectedResultDate = (string?)null });
            await usman.GetAsync("/api/notifications");

            Assert.Equal(3, factory.PushSender.SentCalls.Count);

            foreach (var (_, payload) in factory.PushSender.SentCalls)
            {
                var rawJson = FcmPushService.BuildMessageJson("device-tok-opaque-1", payload);
                foreach (var sensitive in new[] { "Sania", "Usman", "Class 8", "Physics", secretNote, resultDate })
                {
                    Assert.DoesNotContain(sensitive, rawJson, StringComparison.OrdinalIgnoreCase);
                }

                using var doc = JsonDocument.Parse(rawJson);
                var message = doc.RootElement.GetProperty("message");
                var notif = message.GetProperty("notification");
                Assert.Equal("School Grading Staff", notif.GetProperty("title").GetString());
                Assert.False(string.IsNullOrWhiteSpace(notif.GetProperty("body").GetString()));

                var data = message.GetProperty("data");
                var keys = data.EnumerateObject().Select(p => p.Name).OrderBy(k => k).ToArray();
                Assert.Equal(new[] { "notificationId", "type", "urgent" }, keys);
                Assert.Equal(payload.NotificationId.ToString(), data.GetProperty("notificationId").GetString());
                Assert.Equal(payload.Type, data.GetProperty("type").GetString());
            }

            // Authenticated inbox STILL holds full detailed title, message, senderName, and assignmentId
            var usmanInbox = await (await usman.GetAsync("/api/notifications")).Json();
            var reminderItem = usmanInbox.GetProperty("items").EnumerateArray()
                .First(i => i.GetProperty("id").GetInt32() == reminderId);
            Assert.Contains("Class 8 - B", reminderItem.GetProperty("title").GetString());
            Assert.Contains("Physics", reminderItem.GetProperty("title").GetString());
            Assert.Contains("Teacher Sania", reminderItem.GetProperty("message").GetString());
            Assert.Contains(secretNote, reminderItem.GetProperty("message").GetString());
            Assert.Equal("Teacher Sania", reminderItem.GetProperty("senderName").GetString());
            Assert.Equal(Assignment8BPhysics, reminderItem.GetProperty("assignmentId").GetInt32());
        }

        [Fact]
        public async Task One_week_reminder_is_retained_while_daily_window_creates_and_pushes_nothing()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var vp = await factory.LoginAs(Seed.Vp);
            var usman = await factory.LoginAs(Seed.Usman);

            await usman.PostAsJsonAsync("/api/notifications/devices", new { token = "usman-7day-token", platform = "android" });

            var today = (await (await vp.GetAsync("/api/settings/result-date")).Json()).GetProperty("today").GetString()!;

            // 1) 7 days left -> retained deadline_one_week created & pushed once
            var sevenDays = DateOnly.Parse(today).AddDays(7).ToString("yyyy-MM-dd");
            Assert.Equal(HttpStatusCode.OK, (await vp.PutAsJsonAsync("/api/settings/result-date", new
            {
                resultDate = sevenDays,
                expectedResultDate = (string?)null
            })).StatusCode);

            var inbox7 = await (await usman.GetAsync("/api/notifications")).Json();
            Assert.Contains(inbox7.GetProperty("items").EnumerateArray(),
                i => i.GetProperty("type").GetString() == DeadlineReminders.OneWeek);
            Assert.Single(factory.PushSender.SentCalls);
            Assert.Equal(DeadlineReminders.OneWeek, factory.PushSender.SentCalls[0].Payload.Type);

            var cron = factory.CreateClient();
            cron.DefaultRequestHeaders.Add("X-Cron-Secret", ApiFactory.DefaultCronSecret);
            var cron7 = await (await cron.PostAsync("/api/notifications/run-deadline-check", null)).Json();
            Assert.Equal(3, cron7.GetProperty("createdCount").GetInt32()); // other 3 teachers only
            Assert.Equal(4L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'deadline_one_week'")));

            // 2) 5 days left (former daily window 6..3) -> creates & pushes 0 deadline_daily rows
            var fiveDays = DateOnly.Parse(today).AddDays(5).ToString("yyyy-MM-dd");
            Assert.Equal(HttpStatusCode.OK, (await vp.PutAsJsonAsync("/api/settings/result-date", new
            {
                resultDate = fiveDays,
                expectedResultDate = sevenDays
            })).StatusCode);

            int pushCountBeforeDaily = factory.PushSender.SentCalls.Count;
            var inbox5 = await (await usman.GetAsync("/api/notifications")).Json();
            Assert.DoesNotContain(inbox5.GetProperty("items").EnumerateArray(),
                i => i.GetProperty("type").GetString() == DeadlineReminders.Daily);

            var cron5 = await (await cron.PostAsync("/api/notifications/run-deadline-check", null)).Json();
            Assert.Equal(0, cron5.GetProperty("createdCount").GetInt32());
            Assert.Equal(pushCountBeforeDaily, factory.PushSender.SentCalls.Count);
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'deadline_daily'")));
        }

        [Fact]
        public async Task Historical_daily_reminders_are_hidden_from_inbox_and_unread_count_without_deletion()
        {
            TestDatabase.Reset();
            using var factory = new ApiFactory();
            var sania = await factory.LoginAs(Seed.Sania);
            var usman = await factory.LoginAs(Seed.Usman);

            // Seed historical unread + read deadline_daily rows for Usman directly in MySQL
            using (var conn = TestDatabase.Open())
            {
                TestDatabase.Execute(conn,
                    "INSERT INTO notifications (RecipientUserId, SenderUserId, Type, Title, Message, IsUrgent, IsRead, CreatedAt, NotificationDate) " +
                    "VALUES (6, NULL, 'deadline_daily', 'Daily Reminder: 5 days left - Final Term', 'Old daily 1', 0, 0, UTC_TIMESTAMP(), CURDATE()), " +
                    "       (6, NULL, 'deadline_daily', 'Daily Reminder: 6 days left - Final Term', 'Old daily 2', 0, 1, DATE_SUB(UTC_TIMESTAMP(), INTERVAL 1 DAY), DATE_SUB(CURDATE(), INTERVAL 1 DAY))");
            }

            // Send one real Class Teacher reminder so Usman has 1 legitimate unread notification
            var remindResp = await sania.PostAsJsonAsync("/api/notifications/remind", new
            {
                assignmentId = Assignment8BPhysics,
                message = "Please finalize Physics marks."
            });
            Assert.Equal(HttpStatusCode.Created, remindResp.StatusCode);

            // Inbox hides historical daily rows and excludes them from unreadCount
            var inbox = await (await usman.GetAsync("/api/notifications")).Json();
            Assert.Equal(1, inbox.GetProperty("unreadCount").GetInt32());
            var items = inbox.GetProperty("items").EnumerateArray().ToList();
            Assert.Single(items);
            Assert.Equal(DeadlineReminders.ClassTeacherReminder, items[0].GetProperty("type").GetString());

            // Mark all read marks only the visible Class Teacher reminder (and emits read receipt), leaving historical daily rows untouched in MySQL
            var markAllResp = await usman.PutAsync("/api/notifications/read-all", null);
            Assert.Equal(HttpStatusCode.OK, markAllResp.StatusCode);
            var markAllJson = await markAllResp.Json();
            Assert.Equal(0, markAllJson.GetProperty("unreadCount").GetInt32());
            Assert.Contains("1 notification(s)", markAllJson.GetProperty("message").GetString());

            Assert.Equal(2L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE RecipientUserId = 6 AND Type = 'deadline_daily'")));
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE RecipientUserId = 6 AND Type = 'deadline_daily' AND IsRead = 0")));
            Assert.Equal(1L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM notifications WHERE Type = 'reminder_read_receipt'")));
        }
    }
}
