using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Tests
{
    public class FakeFcmPushSender : IFcmPushSender
    {
        public FcmPushOutcome NextOutcome { get; set; } = FcmPushOutcome.Sent;
        public bool ReturnFirstTokenInvalid { get; set; }
        public Exception? ThrowOnSend { get; set; }
        public List<(List<string> TokenHashes, FcmPushPayload Payload)> SentCalls { get; } = new();

        public Task<FcmBatchResult> SendAsync(
            IReadOnlyList<DeviceToken> devices,
            FcmPushPayload payload,
            CancellationToken ct = default)
        {
            if (devices.Count == 0)
            {
                return Task.FromResult(new FcmBatchResult(FcmPushOutcome.NoDevices, 0, 0, new List<string>()));
            }

            SentCalls.Add((devices.Select(d => d.TokenHash).ToList(), payload));

            if (ThrowOnSend != null)
            {
                throw ThrowOnSend;
            }

            if (NextOutcome == FcmPushOutcome.Failed)
            {
                var invalid = ReturnFirstTokenInvalid
                    ? new List<string> { devices[0].TokenHash }
                    : new List<string>();
                return Task.FromResult(new FcmBatchResult(FcmPushOutcome.Failed, 0, devices.Count, invalid));
            }

            if (NextOutcome == FcmPushOutcome.Disabled)
            {
                return Task.FromResult(new FcmBatchResult(FcmPushOutcome.Disabled, 0, 0, new List<string>()));
            }

            return Task.FromResult(new FcmBatchResult(FcmPushOutcome.Sent, devices.Count, 0, new List<string>()));
        }
    }

    // The real API in memory, on the test database, with the AI settings a test needs and the
    // fake Gemini + fake FCM handlers instead of the internet.
    public class ApiFactory : WebApplicationFactory<Program>
    {
        public const string FakeKey = "test-key-not-a-real-key";
        public const string DefaultCronSecret = "test-cron-secret-0123456789";
        public FakeGemini Gemini { get; } = new FakeGemini();
        public FakeFcmPushSender PushSender { get; } = new FakeFcmPushSender();

        private readonly bool _externalEnabled;
        private readonly string? _apiKey;
        private readonly int _timeoutSeconds;
        private readonly string? _cronSecret;

        public ApiFactory(
            bool externalEnabled = false,
            string? apiKey = FakeKey,
            int timeoutSeconds = 15,
            string? cronSecret = DefaultCronSecret)
        {
            _externalEnabled = externalEnabled;
            _apiKey = apiKey;
            _timeoutSeconds = timeoutSeconds;
            _cronSecret = cronSecret;
            // Read by Program.cs while the API starts (database + JWT signing key of this test run)
            Environment.SetEnvironmentVariable("ConnectionStrings__DefaultConnection", TestDatabase.ConnectionString);
            Environment.SetEnvironmentVariable("Jwt__Key", "api-tests-only-signing-key-0123456789-abcdefghijklmnop");
        }

        protected override void ConfigureWebHost(IWebHostBuilder builder)
        {
            builder.UseEnvironment("Testing");
            builder.ConfigureAppConfiguration(config => config.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Ai:ExternalEnabled"] = _externalEnabled ? "true" : "false",
                ["Ai:ApiKey"] = _apiKey ?? "",
                ["Ai:Model"] = "gemini-3.5-flash-lite",
                ["Ai:TimeoutSeconds"] = _timeoutSeconds.ToString(),
                ["Cron:DeadlineCheckSecret"] = _cronSecret
            }));
            builder.ConfigureTestServices(services =>
            {
                services.AddHttpClient<AiReviewService>().ConfigurePrimaryHttpMessageHandler(() => Gemini);
                services.AddSingleton<IFcmPushSender>(PushSender);
            });
        }

        // A client logged in as one of the seed users (password 123)
        public async Task<HttpClient> LoginAs(string loginId)
        {
            var client = CreateClient();
            var response = await client.PostAsJsonAsync("/api/auth/login", new { loginId, password = "123" });
            response.EnsureSuccessStatusCode();
            var json = await response.Content.ReadFromJsonAsync<JsonElement>();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", json.GetProperty("token").GetString());
            return client;
        }
    }

    // Seed data the tests use (see api/SchoolGradingApi/database/SeedData.cs)
    public static class Seed
    {
        public const string Admin = "admin@school.com", Vp = "vp@school.com";
        public const string Sania = "sania@school.com";     // Class Teacher of 8-B; Chemistry + Biology everywhere
        public const string Ahsan = "ahsan@school.com";     // Class Teacher of 8-A; English everywhere
        public const string Maryam = "maryam@school.com";   // Class Teacher of 9-A; Mathematics everywhere
        public const string Usman = "usman@school.com";     // Class Teacher of 9-B; Physics everywhere

        public const int Class8B = 2, Class9A = 3, Class9C = 5;
        public const int English = 1, Maths = 2, Physics = 3, Chemistry = 4, Biology = 5;

        // 8-B: English, Maths, Biology submitted; Physics + Chemistry drafts (only Sarah has those marks)
        public const int Sarah = 6, Ahmed = 7;
        // 9-A: every subject submitted. Saad: 74, 67, 41, 44, 49 = 275 / 380 = 72.4% (A)
        public const int Saad = 11, Zara = 12;
        public const int Areeba = 21;   // 9-C: no marks at all

        // teaching_assignments.Id = (class - 1) * 5 + subject
        public static int Assignment(int classId, int subjectId) => (classId - 1) * 5 + subjectId;
    }

    public static class Http
    {
        public static async Task<JsonElement> Json(this HttpResponseMessage response)
        {
            var text = await response.Content.ReadAsStringAsync();
            return text.Length == 0 ? default : JsonDocument.Parse(text).RootElement.Clone();
        }

        public static Task<HttpResponseMessage> WriteReview(this HttpClient client, int studentId)
        {
            return client.PostAsync("/api/students/" + studentId + "/ai-review", null);
        }

        public static async Task<JsonElement> ReportCard(this HttpClient client, int studentId)
        {
            var response = await client.GetAsync("/api/students/" + studentId + "/report-card");
            response.EnsureSuccessStatusCode();
            return await response.Json();
        }

        // Save Progress (submit = false) or final submit of one subject + class: { studentId: mark }
        public static Task<HttpResponseMessage> SaveMarks(this HttpClient client, int assignmentId,
            Dictionary<int, int?> marks, bool submit = false, string? examName = null)
        {
            return client.PutAsJsonAsync("/api/assignments/" + assignmentId + "/marks", new
            {
                marks = marks.Select(m => new { studentId = m.Key, obtained = m.Value }),
                submit,
                examName
            });
        }
    }
}
