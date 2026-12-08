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
    // class: only the review status and subject percentages/marks. The student is called "[STUDENT]"
    // and the name is put in here, afterwards.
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
        private const int LowCeiling = FallbackReview.LowCeiling;
        private const double ClearSpread = FallbackReview.ClearSpread;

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
            var entered = inputs.Entered;
            var submitted = entered.Where(s => s.IsSubmitted).ToList();
            var drafts = entered.Where(s => !s.IsSubmitted).ToList();

            var rules = new StringBuilder();
            rules.Append("You write short, natural, professional teacher remarks for a school result card. ");
            rules.Append("Write 2 to 3 concise sentences in one plain-text paragraph that a teacher would comfortably put on a result card. ");
            rules.Append("Refer to the student only as " + Placeholder + ". ");
            rules.Append("Compare subjects strictly by their percentage, never by raw marks, because maximum marks differ between subjects. ");
            rules.Append("Do NOT repeat subject marks, percentages, overall total, overall percentage, grade, or the exam name in prose — the result card already shows those. ");
            rules.Append("Give a modest, actionable next step grounded only in the marks, keeping advice general to the subject (such as regular revision or steady practice). ");
            rules.Append("Never invent specific sub-topics, skills, or exercises (such as problem-solving techniques, exam technique, comprehension, or extension problems), ");
            rules.Append("and do not invent causes, a lack of understanding or foundational gaps, existing study habits (such as continued focus or continue engaging), personality traits, effort, attendance, behaviour, class rank, topic-level weaknesses, or future grades. ");
            rules.Append("Plain text only: no markdown, bullets, headings, lists, quotation marks, or line breaks; apostrophes are fine, as in " + Placeholder + "'s.");

            if (!inputs.IsComplete)
            {
                rules.Append(" These results are provisional (some subjects are missing or still drafts): start with \"Provisional review:\", ");
                rules.Append("describe only the entered subjects listed, never mention pending subjects, never give an overall total, overall scores, percentage, or grade, ");
                rules.Append("and never call incomplete results \"consistently strong\".");
                if (submitted.Count == 0)
                    rules.Append(" All entered marks are still unsubmitted drafts: you MUST explicitly state that these draft marks are unsubmitted and can still change (or remain subject to change); keep the remarks strictly tentative, do not praise draft marks as confirmed results, and do not rank any draft subject as strongest, leading, or an area for improvement.");
                else if (drafts.Count > 0)
                    rules.Append(" Some entered marks are still unsubmitted drafts: you MUST explicitly note that those draft marks can still change or remain subject to change; base all positive remarks and comparisons strictly on finalized subjects only, and NEVER treat any draft subject as finalized, strongest, leading, or an area for improvement.");
            }

            if (entered.Count == 1)
            {
                rules.Append(" Only one subject has been recorded: name that subject, state that more subjects are needed before strengths and areas for improvement can be compared, ");
                rules.Append("and do not present this single subject as the strongest subject, as proof of overall strength, or as weak.");
                if (!entered[0].IsSubmitted)
                    rules.Append(" Because this single mark is still a draft, do not praise it as confirmed.");
            }
            else if (submitted.Count == 0)
            {
                rules.Append(" Only unsubmitted draft marks exist so far: state that performance cannot be confirmed yet and recommend regular revision across all subjects while marks are finalized.");
            }
            else if (submitted.Count == 1)
            {
                rules.Append(" Only one finalized subject has been submitted so far: name that finalized subject, note that draft subjects remain subject to change, ");
                rules.Append("and state that more finalized subjects are needed before strengths and areas for improvement can be compared without calling any subject strongest or weakest.");
            }
            else
            {
                double subBest = submitted.Max(FallbackReview.Pct);
                double subWorst = submitted.Min(FallbackReview.Pct);

                if (subWorst >= ConsistentlyStrong)
                {
                    if (inputs.IsComplete)
                        rules.Append(" Every subject is strong (70% or above): note this consistent strength across subjects without manufacturing a weak subject.");
                    else
                        rules.Append(" Every finalized subject so far is strong (70% or above): note solid results among the finalized subjects without calling incomplete results \"consistently strong\" and without manufacturing a weak subject or naming any subject as an area for improvement.");
                    if (subBest - subWorst >= ClearSpread)
                        rules.Append(" Mention the highest-percentage finalized subject(s) as leading the finalized results.");
                }
                else if (subBest < LowCeiling)
                {
                    rules.Append(" Every finalized subject is below 50%: do not praise any subject as strong or give exaggerated praise; ");
                    rules.Append("note constructively that finalized results are below the expected level");
                    if (subBest > subWorst)
                        rules.Append(", highlight the lowest-percentage finalized subject(s) for immediate focus,");
                    rules.Append(" and recommend regular, structured revision without claiming why the marks are low.");
                }
                else if (subBest == subWorst)
                {
                    rules.Append(" All finalized subjects have the same percentage: note the even results across those finalized subjects without calling any subject strongest or weakest.");
                }
                else
                {
                    rules.Append(" Identify the genuine relative strength(s) from the highest finalized percentage and the main area(s) for improvement from the lowest finalized percentage, ");
                    rules.Append("naming all tied finalized subjects when percentages tie, and end with a modest, practical next step.");
                }
            }

            return rules.ToString();
        }

        // The ONLY student data that leaves the API: review status + subject marks/percentages (no exam name, no PII)
        public static string Prompt(ReviewInputs inputs)
        {
            var entered = inputs.Entered;
            var submitted = entered.Where(s => s.IsSubmitted).ToList();
            var drafts = entered.Where(s => !s.IsSubmitted).ToList();
            int missing = inputs.Subjects.Count - entered.Count;

            var text = new StringBuilder();
            if (inputs.IsComplete)
                text.Append("Status: Complete (all ").Append(inputs.Subjects.Count).Append(" subjects submitted)\n");
            else
                text.Append("Status: Provisional (").Append(entered.Count).Append(" of ").Append(inputs.Subjects.Count)
                    .Append(" subjects entered, ").Append(drafts.Count).Append(" in draft, ").Append(missing).Append(" pending)\n");

            if (submitted.Count == 0)
            {
                text.Append("Profile: Draft marks only (none finalized yet)\n");
                text.Append("Draft subjects (unsubmitted — MUST note in the review that these draft marks can still change; do NOT praise or rank):\n");
                foreach (var s in drafts)
                    text.Append("- ").Append(s.Name).Append(": ").Append(Percent(s.Percentage!.Value))
                        .Append(" (").Append(s.Obtained).Append(" / ").Append(s.MaxMarks).Append(", draft)\n");
                return text.ToString();
            }

            double subBest = submitted.Max(FallbackReview.Pct);
            double subWorst = submitted.Min(FallbackReview.Pct);

            string profile = entered.Count == 1 ? "Single subject only"
                : submitted.Count == 1 ? "Single finalized subject only (other subjects are drafts or pending)"
                : subWorst >= ConsistentlyStrong ? "All finalized subjects high (70% or above)"
                : subBest < LowCeiling ? "All finalized subjects low (below 50%)"
                : subBest == subWorst ? "All finalized subjects tied"
                : "Mixed finalized subjects";
            text.Append("Profile: ").Append(profile).Append('\n');

            text.Append("Finalized subjects (percentage context only; do not repeat scores or percentages in remarks):\n");
            foreach (var s in submitted)
                text.Append("- ").Append(s.Name).Append(": ").Append(Percent(s.Percentage!.Value))
                    .Append(" (").Append(s.Obtained).Append(" / ").Append(s.MaxMarks).Append(")\n");

            if (drafts.Count > 0)
            {
                text.Append("Draft subjects (unsubmitted — MUST note in the review that these draft marks can still change; do NOT rank as strongest or area for improvement):\n");
                foreach (var s in drafts)
                    text.Append("- ").Append(s.Name).Append(": ").Append(Percent(s.Percentage!.Value))
                        .Append(" (").Append(s.Obtained).Append(" / ").Append(s.MaxMarks).Append(", draft)\n");
            }

            if (submitted.Count >= 2 && subBest > subWorst)
            {
                if (subBest >= LowCeiling)
                    text.Append("Highest percentage: ").Append(string.Join(", ", TopSubjects(inputs))).Append('\n');
                if (subWorst < ConsistentlyStrong)
                    text.Append("Lowest percentage: ").Append(string.Join(", ", LowSubjects(inputs))).Append('\n');
            }
            return text.ToString();
        }

        private static string Percent(double value) =>
            Math.Round(value, 1).ToString("0.0", CultureInfo.InvariantCulture) + "%";

        // The finalized subject(s) with the highest / lowest percentage (ties: all of them, in subject order)
        public static List<string> TopSubjects(ReviewInputs inputs)
        {
            var submitted = inputs.Entered.Where(s => s.IsSubmitted).ToList();
            if (submitted.Count == 0) return new List<string>();
            double best = submitted.Max(FallbackReview.Pct);
            return submitted.Where(s => FallbackReview.Pct(s) == best).Select(s => s.Name).ToList();
        }

        public static List<string> LowSubjects(ReviewInputs inputs)
        {
            var submitted = inputs.Entered.Where(s => s.IsSubmitted).ToList();
            if (submitted.Count == 0) return new List<string>();
            double worst = submitted.Min(FallbackReview.Pct);
            return submitted.Where(s => FallbackReview.Pct(s) == worst).Select(s => s.Name).ToList();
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

        // Verifiable checks only: structure, no repeated scores/totals/grades/marks-table prose,
        // no pending subjects named, provisional/single/all-high/all-low/tied integrity, accurate
        // subject comparisons, and no invented non-mark facts (attendance, behaviour, rank, future grades).
        // Avoids broad subjective word or pronoun blacklists that reject natural teacher remarks.
        public static (string?, string) CheckAnswer(string raw, ReviewInputs inputs)
        {
            string text = Regex.Replace(raw, "\\s+", " ").Trim();
            if (text.Length == 0)
                return (null, "an empty answer");

            if (Regex.IsMatch(text, "[*#`_~|<>{}\"“”•]") || Regex.IsMatch(text, "(^|\\s)[-+] "))
                return (null, "markdown, bullets or quotes");
            if (text.Replace(Placeholder, "").IndexOfAny(new[] { '[', ']' }) >= 0)
                return (null, "an unknown placeholder");

            var sentences = Regex.Split(text, "(?<=[.!?])\\s+").Where(s => s.Length > 0).ToList();
            if (sentences.Count is < 2 or > 3 || !".!?".Contains(text[^1]))
                return (null, sentences.Count + " sentences instead of 2-3");

            // 1) No repeating the marks table, total, percentage, or grade in prose
            if (Regex.IsMatch(text, "\\b\\d+\\s*(out\\s+of|/)\\s*\\d+\\b", RegexOptions.IgnoreCase))
                return (null, "repeats raw marks");
            if (Regex.IsMatch(text, "\\d+(?:\\.\\d+)?\\s*%") ||
                Regex.IsMatch(text, "\\bpercent(age)?\\b.*\\d", RegexOptions.IgnoreCase))
                return (null, "repeats a percentage");
            if (Regex.IsMatch(text, "\\bgrade\\s*:?\\s*(A\\+|[A-F])\\b", RegexOptions.IgnoreCase))
                return (null, "repeats the grade");
            if (Regex.IsMatch(text, "\\b(total|scored|score)\\s*(of|is|was|:)?\\s*\\d", RegexOptions.IgnoreCase))
                return (null, "repeats a score or total");
            if (Regex.IsMatch(text, "\\b(eleven|twelve|(thir|four|fif|six|seven|eigh|nine)teen|(twen|thir|for|fif|six|seven|eigh|nine)ty|hundred)\\b|" +
                                    "\\b(zero|one|two|three|four|five|six|seven|eight|nine|ten)\\s+(out\\s+of|percent|per\\s+cent|marks?|points?)\\b|" +
                                    "\\bpoint\\s+(zero|one|two|three|four|five|six|seven|eight|nine)\\b", RegexOptions.IgnoreCase))
                return (null, "a number written in words");

            var allowed = AllowedCounts(inputs);
            foreach (Match m in Regex.Matches(text, "\\d+(?:\\.\\d+)?"))
            {
                if (!allowed.Contains(m.Value))
                    return (null, "a score or unverified number (" + m.Value + ")");
            }

            // 2) No invented non-mark facts (attendance, behaviour, rank, future grades) or unsupported causes / topic-level weaknesses
            if (Regex.IsMatch(text,
                    "\\b(attendance|absent(eeism)?|tardy|punctual(ity)?|behavio[u]?r|discipline|class\\s+rank|top\\s+of\\s+the\\s+class)\\b|" +
                    "\\bwill\\s+(score|achieve|earn|get)\\s+(an?\\s+)?(A\\+|[A-F]|\\d+)\\b",
                    RegexOptions.IgnoreCase))
                return (null, "mentions non-mark facts or predicts future grades");
            if (Regex.IsMatch(text,
                    "\\b(lack(s|ing)?\\s+(of\\s+)?(core\\s+|basic\\s+|foundational\\s+)?(understanding|concepts|knowledge|grasp|effort|focus|motivation)|" +
                    "(weak|poor|limited)\\s+(core\\s+|basic\\s+|foundational\\s+)?(understanding|grasp|foundation|concepts)|" +
                    "struggl(es?|ing)\\s+with\\s+(core|basic|foundational)\\s+(concepts|understanding|skills)|" +
                    "core\\s+(concepts|understanding))\\b",
                    RegexOptions.IgnoreCase))
                return (null, "claims unsupported causes or lack of core understanding from marks alone");
            if (Regex.IsMatch(text,
                    "\\b(problem[- ]solving(\\s+(skills?|techniques?|abilities|strategies))?|critical\\s+thinking|analytical\\s+skills?|" +
                    "reading\\s+comprehension|writing\\s+skills?|calculation\\s+(errors?|skills?)|exam\\s+technique|time\\s+management|" +
                    "memorization|rote\\s+learning|homework|class\\s+participation|study\\s+habits?|extension\\s+problems?)\\b",
                    RegexOptions.IgnoreCase))
                return (null, "invents topic-level skills, exercises, or study habits not shown in marks");

            var entered = inputs.Entered;
            var submitted = entered.Where(s => s.IsSubmitted).ToList();
            var drafts = entered.Where(s => !s.IsSubmitted).ToList();
            var top = TopSubjects(inputs);
            var low = LowSubjects(inputs);

            // 3) Unentered subjects must never be mentioned
            foreach (var missingSubject in inputs.Subjects.Where(s => s.Obtained == null))
            {
                if (ContainsSubject(text, missingSubject.Name))
                    return (null, "mentions an unentered subject (" + missingSubject.Name + ")");
            }

            // 4) Provisional / incomplete cards must say provisional and never claim "consistently strong" or overall scores
            if (!inputs.IsComplete)
            {
                if (!text.Contains("provisional", StringComparison.OrdinalIgnoreCase))
                    return (null, "a provisional review that does not say so");
                if (Regex.IsMatch(text, "\\bconsisten\\w*\\s+strong\\b|\\bconsistent\\s+strength\\b", RegexOptions.IgnoreCase))
                    return (null, "calls incomplete results consistently strong");
                if (Regex.IsMatch(text, "\\boverall\\s+(scores?|marks?|total|grade|percentage)\\b", RegexOptions.IgnoreCase))
                    return (null, "refers to overall scores or totals on a provisional review");
            }

            // 4b) Any provisional card with unsubmitted draft marks must explicitly state that draft marks can still change
            if (drafts.Count > 0)
            {
                bool mentionsDraft = Regex.IsMatch(text,
                    "\\b(drafts?|unsubmitted|not\\s+(yet\\s+)?(submitted|finalized))\\b", RegexOptions.IgnoreCase);
                bool statesCanChange = Regex.IsMatch(text,
                    "\\b(subject\\s+to\\s+change|(can|may|might|could)\\s+(still\\s+)?change|still\\s+change|" +
                    "not\\s+(yet\\s+)?(final|finalized|confirmed)|cannot\\s+be\\s+confirmed|" +
                    "remain(s|ing)?\\s+(tentative|unconfirmed|subject\\s+to\\s+change))\\b", RegexOptions.IgnoreCase);
                if (!mentionsDraft || !statesCanChange)
                    return (null, "does not note that unsubmitted draft marks can still change");
            }

            // 4c) Draft subjects must never be ranked or singled out for extra revision when finalized subjects exist
            if (drafts.Count > 0 && submitted.Count > 0)
            {
                var clauses = Regex.Split(text, "(?:[.!?;,]|\\bwhile\\b|\\bthough\\b|\\balthough\\b)", RegexOptions.IgnoreCase);
                foreach (var draft in drafts)
                {
                    foreach (var clause in clauses)
                    {
                        if (!ContainsSubject(clause, draft.Name)) continue;
                        bool isDraftDisclaimer = Regex.IsMatch(clause,
                            "\\b(draft|subject\\s+to\\s+change|unsubmitted|not\\s+yet\\s+submitted)\\b", RegexOptions.IgnoreCase);
                        if (!isDraftDisclaimer && Regex.IsMatch(clause,
                                "\\b(strongest|weakest|highest|lowest|leading|main\\s+area|area\\s+(for\\s+improvement|to\\s+strengthen)|" +
                                "needs?\\s+(the\\s+most\\s+)?(improvement|attention)|needing\\s+(extra\\s+)?(revision|attention|improvement)|" +
                                "extra\\s+(revision|practice|focus)|focus(ing)?\\s+(extra\\s+)?(revision|practice|time|attention)?\\s*(on|in))\\b",
                                RegexOptions.IgnoreCase))
                            return (null, "treats unsubmitted draft subject (" + draft.Name + ") as finalized for ranking or revision");
                    }
                }
            }

            // 5) Case-specific verifiable accuracy checks (over finalized subjects)
            if (entered.Count == 1)
            {
                if (!ContainsSubject(text, entered[0].Name))
                    return (null, "does not name the recorded subject");
                if (Regex.IsMatch(text, "\\b(strongest|best\\s+subject|weakest|needs?\\s+the\\s+most\\s+(improvement|attention))\\b",
                        RegexOptions.IgnoreCase))
                    return (null, "compares or labels a single subject as strongest or weakest");
                if (!inputs.IsComplete &&
                    !Regex.IsMatch(text, "\\b(more|other|remaining|further|additional)\\b.*\\bsubjects?\\b|\\bone\\s+subject\\b",
                        RegexOptions.IgnoreCase))
                    return (null, "does not note that more subjects are needed before comparing");
                if (!entered[0].IsSubmitted &&
                    Regex.IsMatch(text, "\\b(strong|solid|excellent|impressive|encouraging)\\b", RegexOptions.IgnoreCase))
                    return (null, "praises an unsubmitted draft mark as confirmed");
            }
            else if (submitted.Count == 0)
            {
                if (Regex.IsMatch(text,
                        "\\b(strongest|weakest|leading|highest|lowest|main\\s+area|area\\s+(for\\s+improvement|to\\s+strengthen)|" +
                        "needs?\\s+(the\\s+most\\s+)?(improvement|attention)|strong\\s+(performance|results?)|" +
                        "solid\\s+(results?|marks?|performance)|excellent|impressive)\\b",
                        RegexOptions.IgnoreCase))
                    return (null, "praises or ranks unsubmitted draft marks");
            }
            else if (submitted.Count == 1)
            {
                if (!ContainsSubject(text, submitted[0].Name))
                    return (null, "does not name the finalized subject");
                if (Regex.IsMatch(text, "\\b(strongest|best\\s+subject|weakest|needs?\\s+the\\s+most\\s+(improvement|attention))\\b",
                        RegexOptions.IgnoreCase))
                    return (null, "compares or labels a single finalized subject as strongest or weakest");
                if (!Regex.IsMatch(text, "\\b(more|other|remaining|further|additional)\\b.*\\bsubjects?\\b|\\bone\\s+(finalized\\s+)?subject\\b",
                        RegexOptions.IgnoreCase))
                    return (null, "does not note that more finalized subjects are needed before comparing");
            }
            else
            {
                double subBest = submitted.Max(FallbackReview.Pct);
                double subWorst = submitted.Min(FallbackReview.Pct);

                if (subWorst >= ConsistentlyStrong)
                {
                    if (Regex.IsMatch(text,
                            "(?<!\\bno\\s)(?<!\\bwithout\\s)\\b(weakest|weak\\s+areas?|main\\s+area\\s+(for\\s+improvement|to\\s+strengthen)|" +
                            "area\\s+(for\\s+improvement|to\\s+strengthen)|needs?\\s+(the\\s+most\\s+)?(improvement|attention)|falling\\s+behind|lagging)\\b",
                            RegexOptions.IgnoreCase))
                        return (null, "manufactures a weak area when all finalized subjects are strong");
                    if (subBest - subWorst >= ClearSpread && !top.All(s => ContainsSubject(text, s)))
                        return (null, "does not name the leading subject(s) accurately");
                }
                else if (subBest < LowCeiling)
                {
                    if (Regex.IsMatch(text,
                            "\\b(strongest|excellent|outstanding|consistently\\s+strong|strong\\s+(performance|results?)|impressive|well\\s+done)\\b",
                            RegexOptions.IgnoreCase))
                        return (null, "gives exaggerated praise when every finalized subject is low");
                    if (subBest > subWorst && !low.All(s => ContainsSubject(text, s)))
                        return (null, "does not name all lowest-percentage subjects for focus");
                }
                else if (subBest == subWorst)
                {
                    if (Regex.IsMatch(text, "\\b(strongest|weakest|highest|lowest)\\b", RegexOptions.IgnoreCase))
                        return (null, "claims a strongest or weakest subject when all finalized subjects are tied");
                }
                else
                {
                    // Mixed finalized case
                    if (!top.All(s => ContainsSubject(text, s)))
                        return (null, "does not name all strongest subjects by percentage");
                    if (!low.All(s => ContainsSubject(text, s)))
                        return (null, "does not name all lowest-percentage subjects for improvement");

                    // Catch reversed comparison (e.g. calling raw-mark winner strongest when percentage winner differs)
                    foreach (var sentence in sentences)
                    {
                        if (Regex.IsMatch(sentence, "\\b(strongest|highest|led\\s+by|excels?\\s+in)\\b", RegexOptions.IgnoreCase))
                        {
                            if (!top.Any(s => ContainsSubject(sentence, s)))
                                return (null, "wrong strongest subject comparison");
                            var target = Regex.Match(sentence,
                                "\\b(?:strongest|highest)(?:\\s+subject|\\s+results?)?\\s+(?:is|in)\\s+([^.,;]+)", RegexOptions.IgnoreCase);
                            if (target.Success && !top.Any(s => ContainsSubject(target.Groups[1].Value, s)))
                                return (null, "wrong strongest subject comparison");
                        }
                        if (Regex.IsMatch(sentence, "\\b(weakest|lowest|needs?\\s+(the\\s+most\\s+)?(attention|improvement)|area\\s+(to\\s+improve|for\\s+improvement|to\\s+strengthen))\\b",
                                RegexOptions.IgnoreCase))
                        {
                            if (!low.Any(s => ContainsSubject(sentence, s)))
                                return (null, "wrong improvement subject comparison");
                            var target = Regex.Match(sentence,
                                "\\b(?:weakest|lowest)(?:\\s+subject)?\\s+(?:is|in)\\s+([^.,;]+)", RegexOptions.IgnoreCase);
                            if (target.Success && !low.Any(s => ContainsSubject(target.Groups[1].Value, s)))
                                return (null, "wrong improvement subject comparison");
                        }
                    }
                }
            }

            text = text.Replace(Placeholder, inputs.StudentName);
            if (text.Length < 40 || text.Length > Student.AiReviewMaxLength)
                return (null, "a length of " + text.Length + " characters");
            return (text, "");
        }

        private static bool ContainsSubject(string text, string subjectName) =>
            Regex.IsMatch(text, "\\b" + Regex.Escape(subjectName) + "\\b", RegexOptions.IgnoreCase);

        private static HashSet<string> AllowedCounts(ReviewInputs inputs)
        {
            var allowed = new HashSet<string>
            {
                inputs.Entered.Count.ToString(CultureInfo.InvariantCulture),
                inputs.Subjects.Count.ToString(CultureInfo.InvariantCulture),
                inputs.Entered.Count(s => !s.IsSubmitted).ToString(CultureInfo.InvariantCulture),
                (inputs.Subjects.Count - inputs.Entered.Count).ToString(CultureInfo.InvariantCulture),
            };
            foreach (var s in inputs.Entered)
            {
                foreach (Match m in Regex.Matches(s.Name, "\\d+(?:\\.\\d+)?")) allowed.Add(m.Value);
            }
            return allowed;
        }
    }
}
