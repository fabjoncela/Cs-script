using System;
using System.Globalization;
using System.Text.RegularExpressions;

namespace Cafe.SharedFeatures
{
    public enum CfgSensitivityError
    {
        None = 0,
        MissingCommand = 1,
        MultipleCommands = 2,
        InvalidCommand = 3,
        InvalidValue = 4
    }

    public sealed class CfgSensitivityResult
    {
        public CfgSensitivityError Error { get; private set; }
        public string NormalizedValue { get; private set; }
        public int CommandCount { get; private set; }

        internal CfgSensitivityResult(CfgSensitivityError error, int commandCount, string normalizedValue = null)
        {
            Error = error;
            NormalizedValue = normalizedValue;
            CommandCount = commandCount;
        }
    }

    public static class CfgSensitivityV1
    {
        private const RegexOptions CommandOptions = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;

        private static readonly Regex CommandLine = new Regex(
            @"^[ \t]*sensitivity\b[^\r\n]*", CommandOptions | RegexOptions.Multiline);

        private static readonly Regex CommandValue = new Regex(
            @"^[ \t]*sensitivity[ \t]+(?:""(?<quoted>[^""\r\n]+)""|(?<plain>[^ \t\r\n]+))[ \t]*(?://[^\r\n]*)?$",
            CommandOptions);

        private static readonly Regex DecimalValue = new Regex(@"\A[0-9]+(?:\.[0-9]+)?\z");

        public static CfgSensitivityResult Parse(string content)
        {
            Match command = CommandLine.Match(content ?? string.Empty);
            if (!command.Success)
                return new CfgSensitivityResult(CfgSensitivityError.MissingCommand, 0);

            if (command.NextMatch().Success)
                return new CfgSensitivityResult(CfgSensitivityError.MultipleCommands, CommandLine.Matches(content).Count);

            Match value = CommandValue.Match(command.Value);
            if (!value.Success)
                return new CfgSensitivityResult(CfgSensitivityError.InvalidCommand, 1);

            Group quoted = value.Groups["quoted"];
            string text = (quoted.Success ? quoted.Value : value.Groups["plain"].Value).Trim();
            double number;
            if (!DecimalValue.IsMatch(text) ||
                !double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out number) ||
                number <= 0 || number > 20)
                return new CfgSensitivityResult(CfgSensitivityError.InvalidValue, 1);

            return new CfgSensitivityResult(
                CfgSensitivityError.None, 1, number.ToString("0.####", CultureInfo.InvariantCulture));
        }
    }
}
