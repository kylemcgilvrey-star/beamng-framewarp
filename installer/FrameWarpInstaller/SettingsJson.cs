using System.Text.RegularExpressions;

namespace FrameWarpInstaller;

public static class SettingsJson
{
	public static string Set(string json, string key, string rawValue)
	{
		Regex regex = new Regex("(\"" + Regex.Escape(key) + "\"\\s*:\\s*)(\"(?:[^\"\\\\]|\\\\.)*\"|[^,}\\r\\n]+)");
		if (regex.IsMatch(json))
		{
			return regex.Replace(json, (Match m) => m.Groups[1].Value + rawValue, 1);
		}
		int num = json.IndexOf('{');
		if (num < 0)
		{
			return "{\"" + key + "\":" + rawValue + "}";
		}
		string text = (json.Substring(num + 1).Trim().StartsWith("}") ? "" : ",");
		return json.Substring(0, num + 1) + "\n  \"" + key + "\":" + rawValue + text + json.Substring(num + 1);
	}
}
