namespace SchoolGradingApi.helpers
{
    // The school's own Performance Review: short, readable teacher remarks worked out in C#
    // from the marks. Used for every real student record, and whenever the external AI service
    // is off, fails, or gives an unusable answer. Never repeats the marks table, total,
    // percentage, grade, or exam name; handles single-mark, draft/pending, all-high,
    // all-low, and tied results accurately without praising unsubmitted draft marks.
    public static class FallbackReview
    {
        public const int ConsistentlyStrong = 70;
        public const int LowCeiling = 50;
        public const double ClearSpread = 5.0;

        public static string Write(ReviewInputs inputs)
        {
            var entered = inputs.Entered;
            string name = inputs.StudentName;

            double best = entered.Max(Pct);
            double worst = entered.Min(Pct);
            var top = entered.Where(s => Pct(s) == best).ToList();
            var low = entered.Where(s => Pct(s) == worst).ToList();

            string text = entered.Count == 1
                ? WriteSingleSubject(inputs, entered[0], best, name)
                : !inputs.IsComplete
                    ? WriteIncompleteMulti(inputs, entered, top, low, best, worst, name)
                    : WriteCompleteMulti(entered, top, low, best, worst, name);

            return TrimToLimit(text, entities.Student.AiReviewMaxLength);
        }

        private static string WriteSingleSubject(ReviewInputs inputs, ReviewSubject only, double pct, string name)
        {
            string subject = only.Name;
            if (inputs.IsComplete)
            {
                if (pct >= ConsistentlyStrong)
                    return $"{name} achieved a solid result in {subject}. Regular revision will help maintain this standard.";
                if (pct >= LowCeiling)
                    return $"{name} recorded a steady result in {subject}, with room to build greater consistency. Regular practice will help move results higher.";
                return $"{name}'s result in {subject} is below the expected level and needs focused attention. Regular, structured revision in {subject} is recommended.";
            }

            int total = inputs.Subjects.Count;
            int missing = total - 1;
            string subjectNoun = total == 1 ? "subject" : "subjects";
            string state = !only.IsSubmitted ? "in draft" : "entered";
            string pendingPart = missing > 0 ? $", {missing} pending" : "";
            string prefix = $"Provisional review (1 of {total} {subjectNoun} {state}{pendingPart}): ";

            if (!only.IsSubmitted)
                return prefix + $"Only a draft mark for {subject} has been entered so far for {name}, so these remarks remain tentative and do not reflect overall standing. " +
                       "Relative strengths and areas to improve can only be compared once more subjects are finalized. " +
                       "Regular revision across all subjects is recommended.";

            if (pct >= ConsistentlyStrong)
                return prefix + $"Only {subject} has been submitted so far for {name}, showing a solid early mark, though one subject cannot reflect overall standing. " +
                       "Relative strengths and areas to improve can only be compared once more subjects are entered. " +
                       "Regular revision across all subjects is recommended.";

            if (pct >= LowCeiling)
                return prefix + $"Only {subject} has been submitted so far for {name}, which is too early to judge overall standing. " +
                       "Relative strengths and areas to improve can only be compared once more subjects are entered. " +
                       "Regular revision across all subjects is recommended.";

            return prefix + $"Only {subject} has been submitted so far and needs early attention, though one subject cannot reflect overall standing. " +
                   "Relative strengths and areas to improve can only be compared once more subjects are entered. " +
                   $"Regular, structured revision in {subject} while awaiting the remaining subjects is recommended.";
        }

        private static string WriteIncompleteMulti(
            ReviewInputs inputs,
            List<ReviewSubject> entered,
            List<ReviewSubject> top,
            List<ReviewSubject> low,
            double best,
            double worst,
            string name)
        {
            int total = inputs.Subjects.Count;
            var draftSubjects = entered.Where(s => !s.IsSubmitted).ToList();
            var submittedSubjects = entered.Where(s => s.IsSubmitted).ToList();
            int drafts = draftSubjects.Count;
            int missing = total - entered.Count;

            string prefix;
            if (drafts == entered.Count)
                prefix = missing > 0
                    ? $"Provisional review ({drafts} of {total} subjects in draft, {missing} pending): "
                    : $"Provisional review ({drafts} of {total} subjects still in draft): ";
            else if (missing > 0 && drafts > 0)
                prefix = $"Provisional review ({entered.Count} of {total} subjects entered, {drafts} in draft, {missing} pending): ";
            else if (missing > 0)
                prefix = $"Provisional review ({entered.Count} of {total} subjects entered, {missing} pending): ";
            else
                prefix = $"Provisional review ({drafts} of {total} subjects still in draft): ";

            // Never praise unsubmitted draft marks as confirmed results
            if (drafts == entered.Count)
            {
                return prefix + $"Only unsubmitted draft marks have been entered so far for {name} ({JoinNames(entered)}), so performance cannot be confirmed yet. " +
                       "Reliable strengths and areas to improve will only be clear once marks are finalized across all subjects. " +
                       "Regular revision across all subjects is recommended in the meantime.";
            }

            if (drafts > 0)
            {
                return prefix + WriteMixedDraftAndSubmitted(submittedSubjects, draftSubjects, name);
            }

            if (worst >= ConsistentlyStrong)
            {
                string start = best - worst >= ClearSpread
                    ? $"Among the finalized subjects so far, {name} has recorded solid results led by {JoinNames(top)}, though overall standing remains provisional until all subjects are submitted."
                    : $"The finalized subjects entered so far are solid for {name}, though overall standing remains provisional until all subjects are submitted.";
                return prefix + start +
                       " Full comparisons will only be clear once every subject is recorded. " +
                       "Regular revision across all subjects is recommended.";
            }

            if (best < LowCeiling)
            {
                if (best > worst)
                {
                    string lowNames = JoinNames(low);
                    return prefix + $"The finalized subjects entered so far are below the expected level for {name}, with {lowNames} needing the most immediate attention. " +
                           "These remarks remain provisional until all subjects are submitted. " +
                           $"Starting with regular, structured revision in {lowNames} while awaiting the remaining subjects is recommended.";
                }
                return prefix + $"The finalized subjects entered so far are below the expected level for {name}. " +
                       "These remarks remain provisional until all subjects are submitted. " +
                       "Following a regular, structured revision plan while awaiting the remaining subjects is recommended.";
            }

            if (best == worst)
            {
                return prefix + $"The finalized subjects entered so far are even across {JoinNames(entered)} for {name}, with no clear gap between them yet. " +
                       "These remarks remain provisional until all subjects are submitted. " +
                       "Regular revision across all subjects is recommended.";
            }

            string topNames = JoinNames(top);
            string focusNames = JoinNames(low);
            string leadPhrase = best >= ConsistentlyStrong ? "showed the strongest results" : "showed the steadiest results";
            string areaPhrase = low.Count == 1 ? "is the main area" : "are the main areas";

            return prefix + $"Among the finalized subjects so far, {name} {leadPhrase} in {topNames}, while {focusNames} {areaPhrase} to strengthen. " +
                   "These remarks remain provisional until all subjects are submitted. " +
                   $"Focusing regular practice on {focusNames} while awaiting remaining subjects is recommended.";
        }

        private static string WriteMixedDraftAndSubmitted(
            List<ReviewSubject> submitted,
            List<ReviewSubject> drafts,
            string name)
        {
            string draftNames = JoinNames(drafts);
            double subBest = submitted.Max(Pct);
            double subWorst = submitted.Min(Pct);
            var subTop = submitted.Where(s => Pct(s) == subBest).ToList();
            var subLow = submitted.Where(s => Pct(s) == subWorst).ToList();

            if (subWorst >= ConsistentlyStrong)
            {
                string lead = submitted.Count >= 2 && subBest - subWorst >= ClearSpread
                    ? $"Among finalized subjects so far, {name} has recorded solid results led by {JoinNames(subTop)}, while draft marks in {draftNames} remain subject to change."
                    : $"Among finalized subjects so far, {name} has recorded solid results, while draft marks in {draftNames} remain subject to change.";
                return lead +
                       " Overall standing will only be confirmed once every subject is submitted. " +
                       "Regular revision across all subjects is recommended.";
            }

            if (subBest < LowCeiling)
            {
                if (submitted.Count >= 2 && subBest > subWorst)
                {
                    string lowNames = JoinNames(subLow);
                    return $"Finalized marks entered so far are below the expected level for {name}, particularly in {lowNames}, while draft marks in {draftNames} remain subject to change. " +
                           "Overall standing will only be confirmed once every subject is submitted. " +
                           $"Starting with regular, structured revision in {lowNames} while remaining marks are finalized is recommended.";
                }
                return $"Finalized marks entered so far are below the expected level for {name}, while draft marks in {draftNames} remain subject to change. " +
                       "Overall standing will only be confirmed once every subject is submitted. " +
                       "Following a regular, structured revision plan while remaining marks are finalized is recommended.";
            }

            if (submitted.Count == 1 || subBest == subWorst)
            {
                return $"Based on finalized marks in {JoinNames(submitted)}, {name}'s standing remains provisional while draft marks in {draftNames} are still subject to change. " +
                       "Full comparisons will only be clear once every subject is submitted. " +
                       "Regular revision across all subjects is recommended.";
            }

            string topNames = JoinNames(subTop);
            string focusNames = JoinNames(subLow);
            return $"Among finalized subjects so far, {name} showed the steadiest results in {topNames}, while {focusNames} {(subLow.Count == 1 ? "needs" : "need")} more attention; " +
                   $"draft marks in {draftNames} remain subject to change. " +
                   "Overall standing will only be confirmed once every subject is submitted. " +
                   $"Focusing regular practice on {focusNames} is recommended.";
        }

        private static string WriteCompleteMulti(
            List<ReviewSubject> entered,
            List<ReviewSubject> top,
            List<ReviewSubject> low,
            double best,
            double worst,
            string name)
        {
            if (worst >= ConsistentlyStrong)
            {
                string first = best - worst >= ClearSpread
                    ? $"{name} achieved consistently strong results across all subjects, with {JoinNames(top)} leading the way."
                    : $"{name} achieved consistently strong, well-balanced results across all subjects.";
                return first + " Every subject reflects a high standard, with no area of concern. " +
                       "Regular revision will help maintain this standard.";
            }

            if (best < LowCeiling)
            {
                if (best > worst)
                {
                    string lowNames = JoinNames(low);
                    return $"{name}'s results are below the expected level across all subjects, with {lowNames} needing the most immediate attention. " +
                           "Improvement is needed across every subject rather than in one area alone. " +
                           $"Starting with regular, structured revision in {lowNames} and working steadily through each subject is recommended.";
                }
                return $"{name}'s results are below the expected level across all subjects, with no subject standing ahead. " +
                       "Improvement is needed across every subject rather than in one area alone. " +
                       "Following a regular, structured revision plan across all subjects is recommended.";
            }

            if (best == worst)
            {
                return $"{name} achieved even results across {JoinNames(entered)}, with no subject standing ahead or falling behind. " +
                       "The main goal now is to lift performance across the board rather than focusing on one subject alone. " +
                       "Regular, structured revision in each subject will help move results higher.";
            }

            string topNames = JoinNames(top);
            string lowNamesMixed = JoinNames(low);
            string sentence1;
            if (best >= ConsistentlyStrong)
            {
                var otherStrong = entered
                    .Where(s => Pct(s) >= ConsistentlyStrong && Pct(s) < best && Pct(s) > worst)
                    .Select(s => s.Name)
                    .ToList();
                sentence1 = otherStrong.Count is >= 1 and <= 2
                    ? $"{name} showed the strongest results in {topNames}, with solid marks in {JoinNames(otherStrong)}."
                    : $"{name} showed the strongest results in {topNames}.";
            }
            else
            {
                sentence1 = $"{name} showed the steadiest results in {topNames}.";
            }

            string sentence2 = worst < LowCeiling
                ? $"{lowNamesMixed} {(low.Count == 1 ? "needs" : "need")} the most immediate attention."
                : $"{lowNamesMixed} {(low.Count == 1 ? "is" : "are")} the main {(low.Count == 1 ? "area" : "areas")} to strengthen.";

            string sentence3 = $"Setting aside regular practice time for {lowNamesMixed} will help build greater consistency.";
            return $"{sentence1} {sentence2} {sentence3}";
        }

        internal static double Pct(ReviewSubject s) => Math.Round(s.Percentage!.Value, 1);

        // "English", "English and Physics", "English, Physics and Biology"
        internal static string JoinNames(IEnumerable<ReviewSubject> subjects) =>
            JoinNames(subjects.Select(s => s.Name));

        internal static string JoinNames(IEnumerable<string> names)
        {
            var list = names.ToList();
            if (list.Count == 0) return "";
            if (list.Count == 1) return list[0];
            return string.Join(", ", list.Take(list.Count - 1)) + " and " + list[^1];
        }

        private static string TrimToLimit(string text, int maxLength)
        {
            if (text.Length <= maxLength) return text;
            int cut = text.LastIndexOf('.', maxLength - 1);
            if (cut >= 40) return text[..(cut + 1)];
            int space = text.LastIndexOf(' ', maxLength - 1);
            return (space > 0 ? text[..space].TrimEnd(',', ';', ':') : text[..(maxLength - 1)]) + ".";
        }
    }
}
