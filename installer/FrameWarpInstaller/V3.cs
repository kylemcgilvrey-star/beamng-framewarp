using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace FrameWarpInstaller;

// What changed in 3.0: the in-game panel (F3), keys that don't clash with BeamNG, and a pinned Reflex2Warp release.
internal static class V3
{
	public const string AppVersion = "3.0.2";

	// The Reflex2Warp release the in-game panel's live settings are tested against.
	public const string Reflex2WarpTag = "v0.5.0";

	// Keys. BeamNG uses F8 (drop camera at player) and Home (recover vehicle) by default, which Frame Warp 2.x used.
	public const int PanelKey = 0x72;      // F3: in-game Frame Warp panel
	public const int ToggleKey = 0x73;     // F4: Frame Warp on/off (Reflex2Warp's default is F8)
	public const string ReShadeKey = "114,0,1,0";  // Shift+F3: ReShade menu (2.x used Home)

	public const string ReleasesPage = "https://github.com/kylemcgilvrey-star/beamng-framewarp/releases";
	public const string LatestReleaseApi = "https://api.github.com/repos/kylemcgilvrey-star/beamng-framewarp/releases/latest";

	private static readonly UTF8Encoding Utf8 = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);

	public static string HubIni(string userFolder)
	{
		bool rtx50 = Installer.Gpu != null && Extras.IsRtx50(Installer.Gpu);
		return "[FrameWarpHub]\r\n" +
			"UserFolder=" + userFolder + "\r\n" +
			"PanelKey=" + PanelKey + "\r\n" +
			"PanelShift=0\r\n" +
			"PanelCtrl=0\r\n" +
			"Rtx50=" + (rtx50 ? 1 : 0) + "\r\n";
	}

	// Reflex2Warp.ini: carry over settings that older versions kept in ReShade.ini, and move the on/off key off F8.
	// Returns true when it created Reflex2Warp.ini, so uninstall knows the file is ours to remove.
	public static bool ConfigureReflex2Warp(string bin64, Action<string> log)
	{
		string ini = Path.Combine(bin64, "Reflex2Warp.ini");
		bool created = !File.Exists(ini);
		List<string> lines;
		if (!created)
		{
			lines = File.ReadAllLines(ini).ToList();
		}
		else
		{
			lines = new List<string> { "[Reflex2Warp]" };
			string reshadeIni = Path.Combine(bin64, "ReShade.ini");
			if (File.Exists(reshadeIni))
			{
				int copied = 0;
				foreach (var (key, value) in Section(File.ReadAllLines(reshadeIni), "Reflex2Warp"))
				{
					lines.Add(key + "=" + value);
					copied++;
				}
				if (copied > 0)
				{
					log("Kept your Frame Warp settings from ReShade.ini (" + copied + " values)");
				}
			}
		}
		string toggle = Get(lines, "Reflex2Warp", "ToggleKey");
		if (toggle == null || toggle.Trim() == "119")
		{
			Extras.IniSet(lines, "Reflex2Warp", "ToggleKey", ToggleKey.ToString());
			log("Frame Warp on/off moved to F4 (BeamNG uses F8 for its camera)");
		}
		File.WriteAllLines(ini, lines, Utf8);
		return created;
	}

	// ReShade's menu key: Home is BeamNG's "recover vehicle", so 2.x installs move to Shift+F3. A key the player picked
	// themselves stays.
	public static void MoveReShadeKey(List<string> reshadeIni, Action<string> log)
	{
		string current = Get(reshadeIni, "INPUT", "KeyOverlay");
		if (current == null || Regex.IsMatch(current, "^\\s*36\\s*,\\s*0\\s*,\\s*0\\s*,\\s*0\\s*$"))
		{
			Extras.IniSet(reshadeIni, "INPUT", "KeyOverlay", ReShadeKey);
			if (current != null)
			{
				log("ReShade menu moved to Shift+F3 (BeamNG uses Home to recover your car)");
			}
		}
	}

	// 3.0 replaces the 2.x helper mod with the panel mod of the same file name; older copies with other names go.
	public static void RemoveOldPanelMod(string userFolder, Action<string> log)
	{
		foreach (string name in new[] { "framewarpbridge.zip", "frame_warp_bridge.zip" })
		{
			string path = Path.Combine(userFolder, "mods", name);
			if (File.Exists(path))
			{
				try
				{
					File.Delete(path);
					log("Removed an old copy of the helper mod (" + name + ")");
				}
				catch
				{
				}
			}
		}
	}

	public static IEnumerable<(string key, string value)> Section(IEnumerable<string> lines, string section)
	{
		bool inside = false;
		foreach (string raw in lines)
		{
			string line = raw.Trim();
			if (line.StartsWith("["))
			{
				inside = line.Equals("[" + section + "]", StringComparison.OrdinalIgnoreCase);
				continue;
			}
			int eq = line.IndexOf('=');
			if (inside && eq > 0)
			{
				yield return (line.Substring(0, eq).Trim(), line.Substring(eq + 1).Trim());
			}
		}
	}

	public static string Get(IEnumerable<string> lines, string section, string key)
	{
		foreach (var (k, v) in Section(lines, section))
		{
			if (k.Equals(key, StringComparison.OrdinalIgnoreCase))
			{
				return v;
			}
		}
		return null;
	}

	// "3.1.0" from a GitHub release's tag ("v3.1.0"); null when it can't be read.
	public static Version ParseTag(string json)
	{
		Match m = Regex.Match(json ?? "", "\"tag_name\"\\s*:\\s*\"v?([0-9]+(?:\\.[0-9]+){1,3})");
		return m.Success && System.Version.TryParse(m.Groups[1].Value, out Version v) ? v : null;
	}

	// After uninstall: remove what ReShade made for us, but only when this installer set ReShade up (it wrote
	// ReShade.ini). A shader folder that holds any file is the player's, so it stays. Empty folders left by
	// any Frame Warp version go too.
	public static void TidyAfterUninstall(string bin64, bool ourReShade, Action<string> log)
	{
		try
		{
			if (ourReShade)
			{
				foreach (string f in Directory.GetFiles(bin64, "ReShade*.log"))
				{
					File.Delete(f);
				}
				RemoveIfEmpty(Path.Combine(bin64, "reshade-shaders"), log);
			}
			RemoveIfEmpty(Path.Combine(bin64, "FrameWarp-Licenses"), log);
		}
		catch (Exception ex)
		{
			log("Couldn't tidy every leftover folder (" + ex.Message + ")");
		}
	}

	private static void RemoveIfEmpty(string dir, Action<string> log)
	{
		if (!Directory.Exists(dir))
		{
			return;
		}
		if (Directory.GetFiles(dir, "*", SearchOption.AllDirectories).Length > 0)
		{
			log("Left " + Path.GetFileName(dir) + " in place because it has files in it");
			return;
		}
		Directory.Delete(dir, recursive: true);
		log("Removed the empty " + Path.GetFileName(dir) + " folder");
	}
}
