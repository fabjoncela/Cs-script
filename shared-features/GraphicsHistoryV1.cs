using System;

namespace Cafe.SharedFeatures
{
    public static class GraphicsHistoryV1
    {
        public static bool HasValidListSize(int count)
        {
            return count >= 1 && count <= 50;
        }

        public static int ParseOlderRevision(string value, int previous)
        {
            int revision;
            return int.TryParse(value, out revision) && revision > 0 && revision < previous ? revision : 0;
        }

        public static bool MatchesPinnedRevision(int received, int requested)
        {
            return received == requested;
        }

        public static string FormatCreatedUtc(string value)
        {
            DateTimeOffset date;
            return DateTimeOffset.TryParse(value, out date) ? date.ToUniversalTime().ToString("o") : null;
        }
    }
}
