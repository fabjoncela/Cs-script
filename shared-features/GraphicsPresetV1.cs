using System;
using System.Collections.Specialized;

namespace Cafe.SharedFeatures
{
    public static class GraphicsPresetV1
    {
        private static readonly SettingRule[] Rules =
        {
            new SettingRule("Width", 640, 7680, false),
            new SettingRule("Height", 480, 4320, false),
            new SettingRule("RefreshHz", 24, 600, false),
            new SettingRule("AspectRatioMode", 0, 2),
            new SettingRule("Fullscreen", 0, 1),
            new SettingRule("MSAASamples", 0, 2, 4, 8, 16),
            new SettingRule("ShadowQuality", 0, 3),
            new SettingRule("DynamicShadows", 0, 1),
            new SettingRule("TextureDetail", 0, 3),
            new SettingRule("ShaderQuality", 0, 2),
            new SettingRule("ParticleDetail", 0, 3),
            new SettingRule("AmbientOcclusion", 0, 3),
            new SettingRule("HDRDetail", -1, 3),
            new SettingRule("NvidiaReflex", 0, 2),
            new SettingRule("TextureFiltering", 0, 5),
            new SettingRule("FSRDetail", 0, 4),
            new SettingRule("VSync", 0, 1),
            new SettingRule("CMAA", 0, 1)
        };

        public static OrderedDictionary NormalizeSettings(string profileName, Func<string, object> readSetting)
        {
            var settings = new OrderedDictionary(StringComparer.OrdinalIgnoreCase);
            foreach (SettingRule rule in Rules)
            {
                object raw = readSetting(rule.Name);
                if (raw == null) continue;

                int value;
                if (!int.TryParse(raw.ToString(), out value))
                    throw new ArgumentException("Invalid graphics value: " + rule.Name);
                if (!rule.Accepts(value))
                    throw new ArgumentException("Out-of-range graphics value: " + rule.Name);
                settings.Add(rule.Name, value);
            }

            bool hasWidth = settings.Contains("Width");
            if (hasWidth != settings.Contains("Height"))
                throw new ArgumentException("Graphics preset must specify both Width and Height, or neither.");
            if (!hasWidth)
            {
                bool isBrile = Same(profileName, "BrileMode");
                settings.Add("Width", isBrile ? 1920 : 1280);
                settings.Add("Height", isBrile ? 1080 : 960);
            }

            foreach (SettingRule rule in Rules)
                if (rule.Required && !settings.Contains(rule.Name))
                    throw new ArgumentException("Graphics preset is missing " + rule.Name + ".");

            return settings;
        }

        public static void ValidateRefreshPolicy(string refreshPolicy, bool hasRefreshHz)
        {
            bool exact = Same(refreshPolicy, "Exact");
            if (!exact && !Same(refreshPolicy, "Highest"))
                throw new ArgumentException("RefreshPolicy must be Highest or Exact.");
            if (exact && !hasRefreshHz)
                throw new ArgumentException("Exact refresh policy requires RefreshHz.");
        }

        public static void ValidateScalingMode(int scalingMode)
        {
            if (scalingMode != 2 && scalingMode != 3 && scalingMode != 5)
                throw new ArgumentException("ScalingMode must be 2, 3, or 5.");
        }

        private static bool Same(string left, string right)
        {
            return string.Equals(left, right, StringComparison.InvariantCultureIgnoreCase);
        }

        private sealed class SettingRule
        {
            public readonly string Name;
            public readonly bool Required;
            private readonly int min;
            private readonly int max;
            private readonly int[] allowed;

            public SettingRule(string name, int min, int max, bool required = true)
            {
                Name = name;
                Required = required;
                this.min = min;
                this.max = max;
            }

            public SettingRule(string name, params int[] allowed)
            {
                Name = name;
                Required = true;
                this.allowed = allowed;
            }

            public bool Accepts(int value)
            {
                return allowed == null ? value >= min && value <= max : Array.IndexOf(allowed, value) >= 0;
            }
        }
    }
}
