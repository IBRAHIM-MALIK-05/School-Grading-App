using System.Globalization;
using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using SchoolGradingApi.entities;

namespace SchoolGradingApi.helpers
{
    // The written review and who wrote it
    public class ReviewText
    {
        public string Text { get; set; } = "";
        public string Source { get; set; } = "";           // Student.SourceAi or Student.SourceFallback
        public string? FallbackReason { get; set; }         // why the AI service was not used (fallback only)
    }

    // Writes the Performance Review of one student.
    //
    // PRIVACY GATE: the external AI service (Google Gemini, free tier) may ONLY receive the marks of a
    // synthetic demo student (students.is_demo = 1) AND only while Ai:ExternalEnabled is true.
    // Every real student record gets the school's own C# summary (FallbackReview), whatever the
    // other settings are. Even for a demo student, the request carries no name, ID, roll number or
    // class: only the active exam name and the subject marks (plus total / percentage / grade when
    // they exist). The student is called "[STUDENT]" and the name is put in here, afterwards.
    //
    // Settings (appsettings / Azure App Settings, never in git):
    //   Ai:ApiKey           the Gemini API key (sent in the x-goog-api-key header, never in the URL)
    //   Ai:Model            default gemini-3.5-flash-lite
    //   Ai:ExternalEnabled  default false
    //   Ai:TimeoutSeconds   default 15 (set in Program.cs on the HttpClient)
    //
    // Anything that goes wrong with the external service (switched off, no key, timeout, network
    // error, an error status such as 429, broken JSON, a blocked or empty answer, or text that
    // breaks the rules) gives the C# summary instead - never an HTTP 500. Database errors are not
    // handled here, so they still show as real errors.
    public class AiReviewService
    {
        public const string DefaultModel = "gemini-3.5-flash-lite";
        public const string Placeholder = "[STUDENT]";
        private const int ConsistentlyStrong = FallbackReview.ConsistentlyStrong;

        private readonly HttpClient _http;
        private readonly IConfiguration _config;
        private readonly ILogger<AiReviewService> _log;

        public AiReviewService(HttpClient http, IConfiguration config, ILogger<AiReviewService> log)
        {
            _http = http;
            _config = config;
            _log = log;
        }

        public async Task<ReviewText> WriteAsync(ReviewInputs inputs)
        {
            string? reason = ExternalNotAllowedReason(inputs);
            if (reason == null)
            {
                try
                {
                    var (text, problem) = await AskGeminiAsync(inputs);
                    if (text != null) return new ReviewText { Text = text, Source = Student.SourceAi };
                    reason = problem;
                }
                catch (TaskCanceledException)
                {
                    reason = "the AI service did not answer in time";
                }
                catch (HttpRequestException)
                {
                    reason = "the AI service could not be reached";
                }
                catch (JsonException)
                {
                    reason = "the AI service sent an answer that could not be read";
                }
                catch (Exception ex)
                {
                    // Only the HTTP call + parsing run in this try (no database work), so nothing
                    // that is caught here can hide a database failure.
                    reason = "the AI service failed (" + ex.GetType().Name + ")";
                }
                _log.LogWarning("Performance Review: using the automated summary because {Reason}.", reason);
            }
            return new ReviewText { Text = FallbackReview.Write(inputs), Source = Student.SourceFallback, FallbackReason = reason };
        }

        // null = the external service may be used for this student
        private string? ExternalNotAllowedReason(ReviewInputs inputs)
        {
            if (!inputs.IsDemo) return "this is a real student record (only synthetic demo data may be sent to the AI service)";
            if (!_config.GetValue<bool>("Ai:ExternalEnabled")) return "the external AI service is switched off";
            if (string.IsNullOrWhiteSpace(_config["Ai:ApiKey"])) return "no AI service key is configured";
            return null;
        }

        // ----------------------------------------------------------------- the prompt

        public static string Instructions(ReviewInputs inputs)
        {
            var rules = new StringBuilder();
            rules.Append("You write the performance remarks printed on a school result card. ");
            rules.Append("Write exactly three concise, factual, professional sentences of plain text in one paragraph. ");
            rules.Append("Compare subjects by their percentage, never by raw marks (maximum marks differ between subjects). ");
            rules.Append("Sentence 1: the strongest subject, which is the subject given as the highest percentage, with its marks; ");
            rules.Append("any overall total, percentage or grade belongs in this sentence too. ");
            rules.Append("Sentence 2: the subject given as the lowest percentage and that it needs the most improvement, or, ");
            rules.Append("if every subject is high, the consistent strength. ");
            rules.Append("Sentence 3: a short, warm, encouraging closing from the teacher to the student (at most 25 words), ");
            rules.Append("such as encouragement to keep working steadily; it must contain no numbers, marks, percentage, total or grade ");
            rules.Append("and must not repeat the results. ");
            rules.Append("Refer to the student only as " + Placeholder + ". ");
            rules.Append("Use only the facts given and copy every number exactly as given; do not work out new totals or averages. ");
            rules.Append("Do not mention personality, behaviour, effort, attendance, rank, or any achievement that is not in the data. ");
            rules.Append("Write every number in digits exactly as given, for example 81.7% or 49 out of 60, never in words. ");
            rules.Append("No markdown, bullets, headings, lists, quotation marks or line breaks; apostrophes are fine, as in " + Placeholder + "'s.");
            if (inputs.Entered.Count == 1)
            {
                rules.Append(" Only one subject has marks: in sentence 2 say that more subjects need marks before strengths ");
                rules.Append("and weaker areas can be compared, and do not call any subject weak or in need of improvement.");
            }
            else if (inputs.Entered.Min(s => s.Percentage!.Value) >= ConsistentlyStrong)
            {
                rules.Append(" Every subject is at " + ConsistentlyStrong + "% or above: in sentence 2 describe this consistent ");
                rules.Append("strength instead of calling a subject weak.");
            }
            if (!inputs.IsComplete)
            {
                rules.Append(" These marks are provisional (some subjects are missing or not final): start the first sentence with ");
                rules.Append("\"Provisional review:\", describe only the subjects listed, and do not give any overall percentage or grade.");
            }
            return rules.ToString();
        }

        // The ONLY student data that leaves the API: exam name + marks (+ total / percentage / grade)
        public static string Prompt(ReviewInputs inputs)
        {
            var text = new StringBuilder();
            text.Append("Exam: ").Append(inputs.ExamName).Append('\n');
            text.Append("Marks (obtained / maximum, percentage):\n");
            foreach (var s in inputs.Entered)
            {
                text.Append("- ").Append(s.Name).Append(": ").Append(s.Obtained).Append(" / ").Append(s.MaxMarks)
                    .Append(" (").Append(Percent(s.Percentage!.Value)).Append(")\n");
            }
            // worked out here, so the model does not have to compare (it once compared raw marks)
            text.Append("Highest percentage: ").Append(string.Join(", ", TopSubjects(inputs))).Append('\n');
            if (inputs.Entered.Count > 1)
                text.Append("Lowest percentage: ").Append(string.Join(", ", LowSubjects(inputs))).Append('\n');
            if (inputs.IsComplete)
            {
                text.Append("Total: ").Append(inputs.TotalObtained).Append(" / ").Append(inputs.TotalMax).Append('\n');
                text.Append("Percentage: ").Append(Percent(inputs.Percentage!.Value)).Append('\n');
                text.Append("Grade: ").Append(inputs.Grade).Append('\n');
            }
            return text.ToString();
        }

        private static string Percent(double value) =>
            Math.Round(value, 1).ToString("0.0", CultureInfo.InvariantCulture) + "%";

        // The subject(s) with the highest / lowest percentage (ties: all of them, in subject order)
        public static List<string> TopSubjects(ReviewInputs inputs)
        {
            double best = inputs.Entered.Max(s => Math.Round(s.Percentage!.Value, 1));
            return inputs.Entered.Where(s => Math.Round(s.Percentage!.Value, 1) == best).Select(s => s.Name).ToList();
        }

        private static List<string> LowSubjects(ReviewInputs inputs)
        {
            double worst = inputs.Entered.Min(s => Math.Round(s.Percentage!.Value, 1));
            return inputs.Entered.Where(s => Math.Round(s.Percentage!.Value, 1) == worst).Select(s => s.Name).ToList();
        }

        // ----------------------------------------------------------------- the call

        // (review, null) or (null, why it cannot be used)
        private async Task<(string?, string)> AskGeminiAsync(ReviewInputs inputs)
        {
            string model = (_config["Ai:Model"] ?? "").Trim();
            if (model.Length == 0) model = DefaultModel;
            if (!Regex.IsMatch(model, "^[a-z0-9][a-z0-9.\\-]{0,63}$"))
                return (null, "the configured AI model name is not valid");

            var body = new
            {
                systemInstruction = new { parts = new[] { new { text = Instructions(inputs) } } },
                contents = new[] { new { role = "user", parts = new[] { new { text = Prompt(inputs) } } } },
                generationConfig = new { temperature = 0.2, maxOutputTokens = 1024 }
            };
            using var request = new HttpRequestMessage(HttpMethod.Post,
                "https://generativelanguage.googleapis.com/v1beta/models/" + model + ":generateContent");
            request.Headers.Add("x-goog-api-key", _config["Ai:ApiKey"]!.Trim());   // the key is never in the URL
            request.Content = JsonContent.Create(body);

            using var response = await _http.SendAsync(request);
            if (response.StatusCode == HttpStatusCode.TooManyRequests)
                return (null, "the AI service's rate limit or quota was reached (429)");
            if (!response.IsSuccessStatusCode)
                return (null, "the AI service answered " + (int)response.StatusCode);

            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            var root = json.RootElement;
            if (root.TryGetProperty("promptFeedback", out var feedback) && feedback.TryGetProperty("blockReason", out _))
                return (null, "the AI service blocked the request");
            if (!root.TryGetProperty("candidates", out var candidates) || candidates.ValueKind != JsonValueKind.Array ||
                candidates.GetArrayLength() == 0)
                return (null, "the AI service gave no answer");

            var candidate = candidates[0];
            string finish = candidate.TryGetProperty("finishReason", out var f) ? f.GetString() ?? "" : "";
            if (finish != "" && finish != "STOP")
                return (null, "the AI service stopped early (" + finish + ")");

            var answer = new StringBuilder();
            if (candidate.TryGetProperty("content", out var content) && content.TryGetProperty("parts", out var parts) &&
                parts.ValueKind == JsonValueKind.Array)
            {
                foreach (var part in parts.EnumerateArray())
                {
                    bool isThought = part.TryGetProperty("thought", out var t) && t.ValueKind == JsonValueKind.True;
                    if (!isThought && part.TryGetProperty("text", out var piece)) answer.Append(piece.GetString());
                }
            }
            if (answer.ToString().Trim().Length == 0) return (null, "the AI service gave an empty answer");

            var (review, problem) = CheckAnswer(answer.ToString(), inputs);
            return review != null ? (review, "") : (null, "the AI answer was not usable (" + problem + ")");
        }

        // ----------------------------------------------------------------- checking the answer

        // Sentence 2 must say the weaker subject needs work, in one of these ways
        private const string ImprovementWords =
            "improv|attention|focus|work on|strengthen|practi[cs]e|revis|support|develop|build|lift|raise|boost|weak|lower";
        // Sentence 3 must sound like a teacher's encouragement
        private const string EncouragingWords =
            "\\b(keep|continu\\w*|well done|great|proud|confiden\\w*|potential|encourag\\w*|strive|aim|look(ing)? forward|" +
            "bright|best|luck|succe\\w*|grow\\w*|progress\\w*|build|steady|steadily|motivat\\w*|reach|achieve\\w*|" +
            "improve\\w*|practi[cs]e|revision|revise|commit\\w*|excellent|wonderful|forward|well)\\b";
        private const int ClosingMaxWords = 30;   // the prompt asks for at most 25

        // The AI text after the checks, with [STUDENT] replaced by the name; or (null, the problem)
        public static (string?, string) CheckAnswer(string raw, ReviewInputs inputs)
        {
            // one paragraph, single spaces
            string text = Regex.Replace(raw, "\\s+", " ").Trim();

            if (Regex.IsMatch(text, "[*#`_~|<>{}\"“”•]") || Regex.IsMatch(text, "(^|\\s)[-+] "))
                return (null, "markdown, bullets or quotes");
            if (text.Replace(Placeholder, "").IndexOfAny(new[] { '[', ']' }) >= 0)
                return (null, "an unknown placeholder");

            var sentences = Regex.Split(text, "(?<=[.!?])\\s+").Where(s => s.Length > 0).ToList();
            if (sentences.Count != 3 || !".!?".Contains(text[^1]))
                return (null, sentences.Count + " sentences instead of 3");

            // Sentence 1 must name the real strongest subject (by percentage, not by raw marks)
            if (!TopSubjects(inputs).Any(name => sentences[0].Contains(name, StringComparison.OrdinalIgnoreCase)))
                return (null, "a first sentence that does not name the strongest subject");

            // One subject cannot be both the strongest and the weakest
            // (a later sentence that names the subject again as weak / needing improvement or attention)
            if (inputs.Entered.Count == 1 && sentences.Skip(1).Any(s =>
                    s.Contains(inputs.Entered[0].Name, StringComparison.OrdinalIgnoreCase) &&
                    Regex.IsMatch(s, "improv|weak|attention", RegexOptions.IgnoreCase)))
                return (null, "a single subject called weak");

            // Sentence 2: the area to improve (a lowest-percentage subject), the consistent strength,
            // or - with one subject only - that more subjects need marks
            string second = sentences[1];
            bool secondOk;
            if (inputs.Entered.Count == 1)
                secondOk = Regex.IsMatch(second, "\\b(more|other|remaining|further)\\b.*\\bsubjects?\\b", RegexOptions.IgnoreCase);
            else if (inputs.Entered.Min(s => s.Percentage!.Value) >= ConsistentlyStrong)
                secondOk = Regex.IsMatch(second, "consisten|every (entered )?subject|all (entered |the )?subjects|each subject|across",
                                         RegexOptions.IgnoreCase);
            else
                secondOk = LowSubjects(inputs).Any(name => second.Contains(name, StringComparison.OrdinalIgnoreCase)) &&
                           Regex.IsMatch(second, ImprovementWords, RegexOptions.IgnoreCase);
            if (!secondOk)
                return (null, "a second sentence that does not give the area to improve or the consistent strength");

            // Sentence 3: a short encouraging closing, not the results again
            string third = sentences[2];
            if (Regex.IsMatch(third, "\\d|%|\\b(grade|percent|percentage|total|scored|score|marks?|out of)\\b", RegexOptions.IgnoreCase))
                return (null, "a closing that repeats the results");
            if (third.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length > ClosingMaxWords)
                return (null, "a closing that is too long");
            if (!Regex.IsMatch(third, EncouragingWords, RegexOptions.IgnoreCase))
                return (null, "a closing that is not encouraging");

            if (!inputs.IsComplete)
            {
                if (!text.Contains("provisional", StringComparison.OrdinalIgnoreCase))
                    return (null, "a provisional review that does not say so");
                if (Regex.IsMatch(text, "\\b[Gg]rade\\s*:?\\s*(A\\+|[A-F])\\b"))
                    return (null, "a grade on a provisional card");
            }

            // Marks written in words would get past the number check below
            if (Regex.IsMatch(text, "\\b(eleven|twelve|(thir|four|fif|six|seven|eigh|nine)teen|(twen|thir|for|fif|six|seven|eigh|nine)ty|hundred)\\b|" +
                                    "\\b(zero|one|two|three|four|five|six|seven|eight|nine|ten)\\s+(out\\s+of|percent|per\\s+cent|marks?|points?)\\b|" +
                                    "\\bpoint\\s+(zero|one|two|three|four|five|six|seven|eight|nine)\\b", RegexOptions.IgnoreCase))
                return (null, "a number written in words");
            // "58.3% out of 60" mixes a percentage with marks
            if (Regex.IsMatch(text, "%\\s*out\\s+of", RegexOptions.IgnoreCase))
                return (null, "a percentage written as marks");

            // Every number must come from the data (no invented scores)
            var allowed = AllowedNumbers(inputs);
            foreach (Match m in Regex.Matches(text, "\\d+(?:\\.\\d+)?"))
            {
                if (!allowed.Contains(m.Value)) return (null, "a number that is not in the marks (" + m.Value + ")");
            }

            text = text.Replace(Placeholder, inputs.StudentName);
            if (text.Length < 40 || text.Length > Student.AiReviewMaxLength)
                return (null, "a length of " + text.Length + " characters");
            return (text, "");
        }

        private static HashSet<string> AllowedNumbers(ReviewInputs inputs)
        {
            var allowed = new HashSet<string>();
            void AddPercent(double value)
            {
                allowed.Add(Math.Round(value, 1).ToString("0.0", CultureInfo.InvariantCulture));
                allowed.Add(Math.Round(value, 0, MidpointRounding.AwayFromZero).ToString("0", CultureInfo.InvariantCulture));
            }
            foreach (var s in inputs.Entered)
            {
                allowed.Add(s.Obtained!.Value.ToString(CultureInfo.InvariantCulture));
                allowed.Add(s.MaxMarks.ToString(CultureInfo.InvariantCulture));
                AddPercent(s.Percentage!.Value);
            }
            if (inputs.IsComplete)
            {
                allowed.Add(inputs.TotalObtained!.Value.ToString(CultureInfo.InvariantCulture));
                allowed.Add(inputs.TotalMax!.Value.ToString(CultureInfo.InvariantCulture));
                AddPercent(inputs.Percentage!.Value);
            }
            // numbers that are part of the exam or subject names, e.g. "Test Series 2"
            foreach (var name in inputs.Subjects.Select(s => s.Name).Append(inputs.ExamName))
            {
                foreach (Match m in Regex.Matches(name, "\\d+(?:\\.\\d+)?")) allowed.Add(m.Value);
            }
            allowed.Add(inputs.Entered.Count.ToString(CultureInfo.InvariantCulture));
            allowed.Add(inputs.Subjects.Count.ToString(CultureInfo.InvariantCulture));
            // the prompt's "every subject is at 70% or above" (a given fact, not an invented score)
            if (inputs.Entered.Count > 1 && inputs.Entered.Min(s => s.Percentage!.Value) >= ConsistentlyStrong)
                allowed.Add(ConsistentlyStrong.ToString(CultureInfo.InvariantCulture));
            return allowed;
        }
    }
}
