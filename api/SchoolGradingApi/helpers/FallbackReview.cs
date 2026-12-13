namespace SchoolGradingApi.helpers
{
    // The school's own Performance Review: concise 1.5-2 line teacher remarks worked out in C#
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
                    ? WriteIncompleteMulti(entered, top, low, best, worst, name)
                    : WriteCompleteMulti(entered, top, low, best, worst, name);

            return TrimToLimit(text, entities.Student.AiReviewMaxLength);
        }

        private static string WriteSingleSubject(ReviewInputs inputs, ReviewSubject only, double pct, string name)
        {
            string subject = only.Name;
            if (inputs.IsComplete)
            {
                if (pct >= ConsistentlyStrong)
                    return $"{name} achieved a strong result in {subject}. Keep up this steady work!";
                if (pct >= LowCeiling)
                    return $"{name} showed steady work in {subject} with room to grow. Regular practice will help lift results higher.";
                return $"{name}'s result in {subject} is below expectations. Regular daily revision in {subject} will help improve.";
            }

            if (!only.IsSubmitted)
                return $"Provisional: only a draft mark in {subject} is entered for {name} and may change. " +
                       "More subjects are needed before comparing results.";

            if (pct >= ConsistentlyStrong)
                return $"Provisional: only {subject} is submitted for {name} so far, showing a solid start. " +
                       "More subjects are needed before comparing overall progress.";

            if (pct >= LowCeiling)
                return $"Provisional: only {subject} is submitted for {name} so far. " +
                       "More subjects are needed before comparing results, so keep revising steadily.";

            return $"Provisional: only {subject} is submitted for {name} and needs closer focus. " +
                   $"More subjects are needed before comparing results, while daily revision in {subject} will help.";
        }

        private static string WriteIncompleteMulti(
            List<ReviewSubject> entered,
            List<ReviewSubject> top,
            List<ReviewSubject> low,
            double best,
            double worst,
            string name)
        {
            var draftSubjects = entered.Where(s => !s.IsSubmitted).ToList();
            var submittedSubjects = entered.Where(s => s.IsSubmitted).ToList();

            // Never praise unsubmitted draft marks as confirmed results
            if (draftSubjects.Count == entered.Count)
                return $"Provisional: only unsubmitted draft marks in {JoinNames(entered)} exist for {name} and may still change. " +
                       "Regular revision across all subjects will help while marks are finalized.";

            if (draftSubjects.Count > 0)
                return WriteMixedDraftAndSubmitted(submittedSubjects, draftSubjects, name);

            if (worst >= ConsistentlyStrong)
            {
                string first = best - worst >= ClearSpread
                    ? $"Provisional: finalized results so far are solid for {name}, led by {JoinNames(top)}."
                    : $"Provisional: finalized results so far are solid for {name}.";
                return first + " Keep revising steadily until the remaining subjects are submitted.";
            }

            if (best < LowCeiling)
            {
                if (best > worst)
                {
                    string lowNames = JoinNames(low);
                    return $"Provisional: finalized results so far are below expectations for {name}, especially in {lowNames}. " +
                           $"Daily revision in {lowNames} will help while awaiting remaining marks.";
                }
                return $"Provisional: finalized results so far are below expectations for {name}. " +
                       "Daily revision across subjects will help while awaiting remaining marks.";
            }

            if (best == worst)
                return $"Provisional: finalized results so far are even across {JoinNames(entered)} for {name}. " +
                       "Keep revising steadily until the remaining subjects are submitted.";

            string topNames = JoinNames(top);
            string focusNames = JoinNames(low);
            return $"Provisional: among finalized subjects, {name} led in {topNames} while {focusNames} {(low.Count == 1 ? "needs" : "need")} closer focus. " +
                   $"Regular practice in {focusNames} will help while awaiting remaining marks.";
        }

        private static string WriteMixedDraftAndSubmitted(
            List<ReviewSubject> submitted,
            List<ReviewSubject> drafts,
            string name)
        {
            string draftNames = JoinNames(drafts);
            if (submitted.Count == 1)
                return $"Provisional: only {submitted[0].Name} is finalized for {name}, while drafts in {draftNames} may still change. " +
                       "More finalized subjects are needed before comparing results.";

            double subBest = submitted.Max(Pct);
            double subWorst = submitted.Min(Pct);
            var subTop = submitted.Where(s => Pct(s) == subBest).ToList();
            var subLow = submitted.Where(s => Pct(s) == subWorst).ToList();

            if (subWorst >= ConsistentlyStrong)
            {
                string lead = subBest - subWorst >= ClearSpread
                    ? $"Provisional: finalized results for {name} are solid, led by {JoinNames(subTop)}, while drafts in {draftNames} may still change."
                    : $"Provisional: finalized results for {name} are solid, while drafts in {draftNames} may still change.";
                return lead + " Keep revising steadily until all subjects are submitted.";
            }

            if (subBest < LowCeiling)
            {
                if (subBest > subWorst)
                {
                    string lowNames = JoinNames(subLow);
                    return $"Provisional: finalized marks for {name} are below expectations, especially in {lowNames}, while drafts in {draftNames} may still change. " +
                           $"Daily revision in {lowNames} will help improve.";
                }
                return $"Provisional: finalized marks for {name} are below expectations, while drafts in {draftNames} may still change. " +
                       "Regular daily revision will help build steady progress.";
            }

            if (subBest == subWorst)
                return $"Provisional: finalized marks for {name} are even across {JoinNames(submitted)}, while drafts in {draftNames} may still change. " +
                       "Keep revising steadily until all subjects are submitted.";

            string topNames = JoinNames(subTop);
            string focusNames = JoinNames(subLow);
            return $"Provisional: finalized marks for {name} are led by {topNames} while {focusNames} {(subLow.Count == 1 ? "needs" : "need")} focus; drafts in {draftNames} may still change. " +
                   $"Regular practice in {focusNames} will help.";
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
                    ? $"{name} achieved strong results across all subjects, led by {JoinNames(top)}."
                    : $"{name} achieved strong, well-balanced results across all subjects.";
                return first + " Keep up this fine standard!";
            }

            if (best < LowCeiling)
            {
                if (best > worst)
                {
                    string lowNames = JoinNames(low);
                    return $"{name}'s results are below expectations, especially in {lowNames}. " +
                           $"Regular daily revision starting with {lowNames} will help improve steadily.";
                }
                return $"{name}'s results are below expectations across all subjects. " +
                       "A consistent daily revision routine will help build steady improvement.";
            }

            if (best == worst)
                return $"{name} showed even results across {JoinNames(entered)}. " +
                       "Regular daily practice will help push performance higher.";

            string topNames = JoinNames(top);
            string lowNamesMixed = JoinNames(low);
            if (best >= ConsistentlyStrong)
            {
                var otherStrong = entered
                    .Where(s => Pct(s) >= ConsistentlyStrong && Pct(s) < best && Pct(s) > worst)
                    .Select(s => s.Name)
                    .ToList();
                if (otherStrong.Count is >= 1 and <= 2)
                    return $"{name} excelled in {topNames} with solid marks in {JoinNames(otherStrong)}. " +
                           $"Focused practice in {lowNamesMixed} will lift results further.";
                return $"{name} did very well in {topNames}, while {lowNamesMixed} {(low.Count == 1 ? "needs" : "need")} closer attention. " +
                       $"Regular practice in {lowNamesMixed} will help improve.";
            }

            return $"{name} showed steady work in {topNames}, while {lowNamesMixed} {(low.Count == 1 ? "needs" : "need")} closer focus. " +
                   $"Regular daily revision in {lowNamesMixed} will help improve.";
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
