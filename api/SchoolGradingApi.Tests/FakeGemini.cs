using System.Net;
using System.Text;
using System.Text.Json;

namespace SchoolGradingApi.Tests
{
    // Stands in for the Gemini API: records every request and answers with whatever the test chose.
    // Normal test runs never reach the real service.
    public class FakeGemini : HttpMessageHandler
    {
        public record Call(string Url, string Body, string? ApiKeyHeader, bool HasAuthorizationHeader);

        private readonly List<Call> _calls = new List<Call>();
        public List<Call> Calls { get { lock (_calls) return _calls.ToList(); } }

        // The answer to the next requests (default: a usable three-sentence review)
        public Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> Respond { get; set; }

        public FakeGemini()
        {
            Respond = (_, _) => Task.FromResult(Text(GoodReview));
        }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            string body = request.Content == null ? "" : await request.Content.ReadAsStringAsync(cancellationToken);
            lock (_calls)
            {
                _calls.Add(new Call(request.RequestUri!.ToString(), body,
                    request.Headers.TryGetValues("x-goog-api-key", out var keys) ? keys.Single() : null,
                    request.Headers.Authorization != null));
            }
            return await Respond(request, cancellationToken);
        }

        // ----- ready-made answers -----

        // Fits Saad (Class 9 - A, all subjects submitted): English 74/100, Mathematics 67/100,
        // Physics 41/60, Chemistry 44/60, Biology 49/60 -> 275 / 380 = 72.4%, grade A
        public const string GoodReview =
            "[STUDENT]'s strongest subject is Biology with 49 out of 60, and Overall [STUDENT] scored 275 out of 380, which is 72.4% and grade A. " +
            "Mathematics needs the most attention at 67 out of 100. " +
            "Keep working steadily, [STUDENT], and the next exam can be even better.";

        // The kind of answer the model gave before the closing rule: the last sentence only repeats the result
        public const string GradeClosingReview =
            "[STUDENT]'s strongest subject is Biology with 49 out of 60. " +
            "Mathematics needs the most attention at 67 out of 100. " +
            "Overall [STUDENT] scored 275 out of 380, which is 72.4% and grade A.";

        public static HttpResponseMessage Json(object body, HttpStatusCode status = HttpStatusCode.OK)
        {
            return new HttpResponseMessage(status)
            {
                Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json")
            };
        }

        public static HttpResponseMessage Text(string text, string finishReason = "STOP")
        {
            return Json(new
            {
                candidates = new[]
                {
                    new { content = new { role = "model", parts = new[] { new { text } } }, finishReason }
                }
            });
        }
    }
}
