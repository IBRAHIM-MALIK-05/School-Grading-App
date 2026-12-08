using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Google.Apis.Auth.OAuth2;
using SchoolGradingApi.entities;

namespace SchoolGradingApi.helpers
{
    public record FcmPushPayload(
        int NotificationId,
        string Type,
        bool IsUrgent);

    public enum FcmPushOutcome
    {
        Sent,
        NoDevices,
        Disabled,
        Failed
    }

    public record FcmBatchResult(
        FcmPushOutcome Outcome,
        int DeliveredCount,
        int FailedCount,
        List<string> InvalidTokenHashes);

    public interface IFcmPushSender
    {
        Task<FcmBatchResult> SendAsync(
            IReadOnlyList<DeviceToken> devices,
            FcmPushPayload payload,
            CancellationToken ct = default);
    }

    public static class TokenHasher
    {
        public static string Sha256Hex(string token)
        {
            var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(token));
            return Convert.ToHexString(bytes).ToLowerInvariant();
        }
    }

    // Server-side FCM HTTP v1 sender authenticated via Google.Apis.Auth (no hand-rolled JWT/RSA).
    // Credentials are read strictly from server configuration / App Settings, never from source code.
    public class FcmPushService : IFcmPushSender
    {
        private const string FcmScope = "https://www.googleapis.com/auth/firebase.messaging";

        private readonly HttpClient _http;
        private readonly IConfiguration _config;
        private readonly ILogger<FcmPushService> _logger;

        public FcmPushService(HttpClient http, IConfiguration config, ILogger<FcmPushService> logger)
        {
            _http = http;
            _config = config;
            _logger = logger;
        }

        public static (string Title, string Body) GenericNotificationText(string type, bool isUrgent)
        {
            if (type == DeadlineReminders.ClassTeacherReminder)
                return ("School Grading Staff", "You have a new marks reminder. Open the app to view.");
            if (type == DeadlineReminders.ReminderReadReceipt)
                return ("School Grading Staff", "A reminder update is available. Open the app to view.");
            if (isUrgent || type == DeadlineReminders.Urgent)
                return ("School Grading Staff", "You have an urgent notification. Open the app to view.");
            return ("School Grading Staff", "You have a new notification. Open the app to view.");
        }

        // Builds an FCM HTTP v1 payload with generic text and minimal ID/type metadata only.
        // Reminder details (teacher names, class, subject, note) are never included in FCM payloads.
        public static string BuildMessageJson(string deviceToken, FcmPushPayload payload)
        {
            var (genericTitle, genericBody) = GenericNotificationText(payload.Type, payload.IsUrgent);
            var body = new
            {
                message = new
                {
                    token = deviceToken,
                    notification = new
                    {
                        title = genericTitle,
                        body = genericBody
                    },
                    android = new
                    {
                        priority = "HIGH",
                        notification = new
                        {
                            channel_id = "marks_reminders",
                            tag = "notif_" + payload.NotificationId
                        }
                    },
                    data = new Dictionary<string, string>
                    {
                        ["notificationId"] = payload.NotificationId.ToString(),
                        ["type"] = payload.Type,
                        ["urgent"] = payload.IsUrgent ? "true" : "false"
                    }
                }
            };
            return JsonSerializer.Serialize(body);
        }

        public async Task<FcmBatchResult> SendAsync(
            IReadOnlyList<DeviceToken> devices,
            FcmPushPayload payload,
            CancellationToken ct = default)
        {
            if (devices.Count == 0)
            {
                return new FcmBatchResult(FcmPushOutcome.NoDevices, 0, 0, new List<string>());
            }

            if (!string.Equals(_config["Fcm:Enabled"], "true", StringComparison.OrdinalIgnoreCase))
            {
                return new FcmBatchResult(FcmPushOutcome.Disabled, 0, 0, new List<string>());
            }

            var projectId = _config["Fcm:ProjectId"]?.Trim();
            if (string.IsNullOrEmpty(projectId))
            {
                _logger.LogWarning("FCM enabled but Fcm:ProjectId is missing.");
                return new FcmBatchResult(FcmPushOutcome.Disabled, 0, 0, new List<string>());
            }

            string? accessToken;
            try
            {
                accessToken = await GetAccessTokenAsync(ct);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Failed to obtain FCM OAuth access token.");
                return new FcmBatchResult(FcmPushOutcome.Failed, 0, devices.Count, new List<string>());
            }

            if (string.IsNullOrEmpty(accessToken))
            {
                return new FcmBatchResult(FcmPushOutcome.Disabled, 0, 0, new List<string>());
            }

            int delivered = 0;
            int failed = 0;
            var invalidHashes = new List<string>();
            var endpoint = $"https://fcm.googleapis.com/v1/projects/{Uri.EscapeDataString(projectId)}/messages:send";

            foreach (var device in devices)
            {
                try
                {
                    using var req = new HttpRequestMessage(HttpMethod.Post, endpoint);
                    req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
                    req.Content = new StringContent(
                        BuildMessageJson(device.Token, payload),
                        Encoding.UTF8,
                        "application/json");

                    using var resp = await _http.SendAsync(req, ct);
                    if (resp.IsSuccessStatusCode)
                    {
                        delivered++;
                        continue;
                    }

                    failed++;
                    var respText = await resp.Content.ReadAsStringAsync(ct);
                    if (IsInvalidTokenError(resp.StatusCode, respText))
                    {
                        invalidHashes.Add(device.TokenHash);
                    }
                    else
                    {
                        _logger.LogWarning("FCM send failed for notification {NotificationId} with HTTP {StatusCode}.",
                            payload.NotificationId, (int)resp.StatusCode);
                    }
                }
                catch (Exception ex) when (ex is HttpRequestException || ex is TaskCanceledException)
                {
                    failed++;
                    _logger.LogWarning(ex, "FCM request error for notification {NotificationId}.", payload.NotificationId);
                }
            }

            var outcome = delivered > 0 ? FcmPushOutcome.Sent : FcmPushOutcome.Failed;
            return new FcmBatchResult(outcome, delivered, failed, invalidHashes);
        }

        private async Task<string?> GetAccessTokenAsync(CancellationToken ct)
        {
            var json = _config["Fcm:ServiceAccountJson"];
            var path = _config["Fcm:ServiceAccountPath"];

            GoogleCredential? cred = null;
            if (!string.IsNullOrWhiteSpace(json))
            {
                cred = CredentialFactory.FromJson<ServiceAccountCredential>(json).ToGoogleCredential();
            }
            else if (!string.IsNullOrWhiteSpace(path) && File.Exists(path))
            {
                cred = CredentialFactory.FromFile<ServiceAccountCredential>(path).ToGoogleCredential();
            }

            if (cred == null) return null;

            var scoped = cred.CreateScoped(FcmScope);
            return await ((ITokenAccess)scoped).GetAccessTokenForRequestAsync(cancellationToken: ct);
        }

        public static bool IsInvalidTokenError(HttpStatusCode statusCode, string responseBody)
        {
            if (string.IsNullOrWhiteSpace(responseBody)) return false;

            try
            {
                using var doc = JsonDocument.Parse(responseBody);
                if (!doc.RootElement.TryGetProperty("error", out var error)) return false;

                if (error.TryGetProperty("details", out var details) && details.ValueKind == JsonValueKind.Array)
                {
                    foreach (var d in details.EnumerateArray())
                    {
                        if (d.TryGetProperty("errorCode", out var codeProp) &&
                            codeProp.GetString() == "UNREGISTERED")
                        {
                            return true;
                        }
                    }
                }

                var status = error.TryGetProperty("status", out var s) ? s.GetString() : null;
                var msg = error.TryGetProperty("message", out var m) ? m.GetString() : null;
                if (status == "INVALID_ARGUMENT" && msg != null &&
                    msg.Contains("registration token", StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
            catch (JsonException)
            {
                // Non-JSON gateway error
            }
            return false;
        }
    }
}
