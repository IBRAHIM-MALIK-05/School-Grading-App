using System.Globalization;

namespace SchoolGradingApi.helpers
{
    // The school's own Performance Review: three sentences worked out in C# from the marks.
    // Used for every real student record, and whenever the external AI service is off, fails or
    // gives an unusable answer. Same rules as the AI prompt: only marks that were entered, a
    // provisional card says so, and no percentage or grade until every subject is final.
    public static class FallbackReview
    {
        // every subject at or above this percentage = "consistently strong" (the AI prompt uses it too)
        public const int ConsistentlyStrong = 70;

        public static string Write(ReviewInputs inputs)
        {
            var entered = inputs.Entered;
            string name = inputs.StudentName;
            string exam = inputs.ExamName;

            // Highest and lowest subject by percentage (subject order breaks ties)
            double best = entered.Max(s => s.Percentage!.Value);
            double worst = entered.Min(s => s.Percentage!.Value);
            var top = entered.Where(s => s.Percentage == best).ToList();
            var low = entered.First(s => s.Percentage == worst);

            // ---- sentence 1: strongest subject ----
            string strongest = top.Count == 1
                ? "strongest subject is " + top[0].Name + " with " + Score(top[0])
                : "strongest subjects are " + JoinNames(top.Select(s => s.Name)) + ", each at " + Pct(best);
            string first = inputs.IsComplete
                ? "In " + exam + ", " + name + "'s " + strongest + "."
                : "Provisional review for " + exam + ", based on the " + entered.Count + " of " + inputs.Subjects.Count +
                  " subjects with marks so far: " + name + "'s " + strongest + ".";

            // ---- sentence 2: area to improve, or a consistent strength ----
            string second;
            if (entered.Count == 1)
                second = "More subjects need marks before strengths and weaker areas can be compared.";
            else if (worst >= ConsistentlyStrong)
                second = "Results are consistently strong, with every " + (inputs.IsComplete ? "" : "entered ") +
                         "subject at " + Pct(worst) + " or above.";
            else
                second = low.Name + " needs the most attention, at " + Score(low) + ".";

            // ---- sentence 3: encouraging closing ----
            string third = inputs.IsComplete
                ? "Overall, " + name + " scored " + inputs.TotalObtained + " out of " + inputs.TotalMax + " (" +
                  Pct(inputs.Percentage!.Value) + ", grade " + inputs.Grade + "), and steady revision will help build on this result."
                : "The percentage and grade will follow once every subject is final, and regular practice will help " +
                  name + " finish the term well.";

            string text = first + " " + second + " " + third;
            return text.Length <= entities.Student.AiReviewMaxLength ? text : text.Substring(0, entities.Student.AiReviewMaxLength);
        }

        // "85 out of 100 (85.0%)"
        private static string Score(ReviewSubject s)
        {
            return s.Obtained + " out of " + s.MaxMarks + " (" + Pct(s.Percentage!.Value) + ")";
        }

        private static string Pct(double value)
        {
            return Math.Round(value, 1).ToString("0.0", CultureInfo.InvariantCulture) + "%";
        }

        // "English", "English and Physics", "English, Physics and Biology"
        private static string JoinNames(IEnumerable<string> names)
        {
            var list = names.ToList();
            if (list.Count == 1) return list[0];
            return string.Join(", ", list.Take(list.Count - 1)) + " and " + list[^1];
        }
    }
}
