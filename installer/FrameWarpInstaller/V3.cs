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
	public const string AppVersion = "3.1.3";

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
			"LodKey=" + PanelKey + "\r\n" +
			"LodShift=0\r\n" +
			"LodCtrl=1\r\n" +
			"Rtx50=" + (rtx50 ? 1 : 0) + "\r\n" +
			"Version=" + AppVersion + "\r\n";
	}

	// The version of the Frame Warp add-on in Bin64: from FrameWarpHub.ini (3.0.11 on), or else from the version
	// text inside FrameWarpHub.addon64. Null when there's no add-on.
	public static string InstalledVersion(string bin64)
	{
		if (bin64 == null) return null;
		string hub = Path.Combine(bin64, "FrameWarpHub.addon64");
		if (!File.Exists(hub)) return null;
		try
		{
			string ini = Path.Combine(bin64, "FrameWarpHub.ini");
			if (File.Exists(ini))
			{
				Match m = Regex.Match(File.ReadAllText(ini), @"^Version=(\d+\.\d+\.\d+)\s*$", RegexOptions.Multiline);
				if (m.Success) return m.Groups[1].Value;
			}
			string text = Encoding.ASCII.GetString(File.ReadAllBytes(hub));
			Match b = Regex.Match(text, "\0(3\\.\\d+\\.\\d+)\0");
			if (b.Success) return b.Groups[1].Value;
		}
		catch (Exception)
		{
		}
		return "an older version";
	}

	// NGX only looks for nvngx_latewarp.dll in the folder the game's DLSS loads from. With DLSS 5 (ZipNativeDLSS) that
	// is Bin64\BeamNGNative\streamline, not Bin64, so 3.0.2 and older left Frame Warp "not loaded" there.
	// Puts a copy of Bin64's nvngx_latewarp.dll next to every nvngx_dlss.dll / nvngx_dlssd.dll under Bin64.
	public static void PlaceRuntimeNextToDlss(string bin64, Manifest manifest, Action<string> log)
	{
		string source = Path.Combine(bin64, "nvngx_latewarp.dll");
		if (!File.Exists(source)) return;
		long size = new FileInfo(source).Length;
		var folders = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
		foreach (string name in new[] { "nvngx_dlss.dll", "nvngx_dlssd.dll" })
		{
			IEnumerable<string> found;
			try { found = Directory.EnumerateFiles(bin64, name, SearchOption.AllDirectories); }
			catch (Exception ex) { log("Couldn't look for DLSS folders (" + ex.Message + ")"); return; }
			foreach (string f in found)
			{
				string dir = Path.GetDirectoryName(f) ?? "";
				if (dir.IndexOf("_dlss5mod_disabled", StringComparison.OrdinalIgnoreCase) >= 0) continue;
				if (string.Equals(dir.TrimEnd('\\'), bin64.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) continue;
				folders.Add(dir);
			}
		}
		foreach (string dir in folders)
		{
			string target = Path.Combine(dir, "nvngx_latewarp.dll");
			string rel = target.Substring(bin64.TrimEnd('\\').Length + 1);
			if (File.Exists(target) && new FileInfo(target).Length == size) { log("Frame Warp runtime already next to DLSS in " + rel); continue; }
			try
			{
				File.Copy(source, target, overwrite: true);
				manifest.Add("file:" + rel);
				log("Frame Warp runtime placed next to DLSS (" + rel + ")");
			}
			catch (Exception ex)
			{
				log("Couldn't copy the Frame Warp runtime to " + rel + " (" + ex.Message + ")");
			}
		}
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
		// 3.1.1: Reflex2Warp v0.5 ignores any key code above 255, so a code with modifier bits (e.g. 376) leaves the
		// key dead. Put such keys back on F4 and F9.
		if (!UsableKey(Get(lines, "Reflex2Warp", "ToggleKey")))
		{
			Extras.IniSet(lines, "Reflex2Warp", "ToggleKey", ToggleKey.ToString());
			log("Frame Warp on/off put back on F4 (the saved key couldn't work)");
		}
		string calibrate = Get(lines, "Reflex2Warp", "CalibrateKey");
		if (calibrate != null && !UsableKey(calibrate))
		{
			Extras.IniSet(lines, "Reflex2Warp", "CalibrateKey", CalibrateKey.ToString());
			log("Calibrate put back on F9 (the saved key couldn't work)");
		}
		// 3.1.1: the calmest edges. Edge fill at its maximum mirrors scenery into the uncovered edges and "prefer clean
		// warp for small turns" adds delay; both made turns look mushy. Changed once; a later choice in the panel stays.
		if (Get(lines, "FrameWarpForBeamNG", "WarpDefaults311") == null)
		{
			if (ParseD(Get(lines, "Reflex2Warp", "EdgeBlur")) > 1.0) Extras.IniSet(lines, "Reflex2Warp", "EdgeBlur", "1");
			if (ParseD(Get(lines, "Reflex2Warp", "CleanWarp")) == 2) Extras.IniSet(lines, "Reflex2Warp", "CleanWarp", "1");
			Extras.IniSet(lines, "FrameWarpForBeamNG", "WarpDefaults311", "1");
			log("Frame Warp edge settings set to their defaults (Edge fill 1.0, Clean warp Auto)");
		}
		// 3.0.4: the presenter's low-latency queue uses a reserved NVIDIA driver call. Turn it off once, as a
		// precaution against the driver resetting the GPU; a player who turns it back on in ReShade keeps it.
		if (Get(lines, "FrameWarpForBeamNG", "StabilityDefaults") == null)
		{
			Extras.IniSet(lines, "Reflex2Warp", "PresentLowLatencyQueue", "0");
			Extras.IniSet(lines, "FrameWarpForBeamNG", "StabilityDefaults", "1");
			log("Turned off the presenter's low-latency driver hint (a precaution against GPU resets)");
		}
		// 3.1.2: 3.0.4 turned the presenter's low-latency queue off as a GPU-reset precaution, but the resets went on with
		// Frame Warp off, so it wasn't the cause. Without it the presenter waits behind the game on the GPU and misses
		// refreshes (Reflex2Warp's README): turning the camera stutters. Put it back on once, and queue 2 frames ahead.
		if (Get(lines, "FrameWarpForBeamNG", "PresenterDefaults312") == null)
		{
			Extras.IniSet(lines, "Reflex2Warp", "PresentLowLatencyQueue", "1");
			double queued = ParseD(Get(lines, "Reflex2Warp", "PresentQueuedFrames"));
			if (double.IsNaN(queued) || queued < 2) Extras.IniSet(lines, "Reflex2Warp", "PresentQueuedFrames", "2");
			Extras.IniSet(lines, "FrameWarpForBeamNG", "PresenterDefaults312", "1");
			log("Frame Warp gets GPU priority again and queues 2 frames ahead (smoother camera turns)");
		}
		// 3.1.3: BeamNG shows the Windows cursor while the camera turns with the mouse, so "pause while a cursor is visible"
		// hid Frame Warp's presentation every few seconds and rebuilt its swap chain each time (the owner's ReShade.log:
		// "own presentation hidden: mouse cursor visible" right after "turns with the mouse"). Off once; menus are still
		// covered by SkipWhenCameraIgnoresMouse, which is put back on.
		if (Get(lines, "FrameWarpForBeamNG", "CursorDefaults313") == null)
		{
			Extras.IniSet(lines, "Reflex2Warp", "SkipWhenCursorVisible", "0");
			Extras.IniSet(lines, "Reflex2Warp", "SkipWhenCameraIgnoresMouse", "1");
			Extras.IniSet(lines, "FrameWarpForBeamNG", "CursorDefaults313", "1");
			log("Frame Warp no longer pauses when BeamNG shows its cursor (that made mouse look stutter)");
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

	public const int CalibrateKey = 0x78;  // F9: Reflex2Warp's default

	static bool UsableKey(string v)
	{
		int k;
		return v != null && int.TryParse(v.Trim(), out k) && k >= 1 && k <= 255;
	}

	static double ParseD(string v)
	{
		double d;
		return v != null && double.TryParse(v.Trim(), System.Globalization.NumberStyles.Float,
			System.Globalization.CultureInfo.InvariantCulture, out d) ? d : double.NaN;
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

	// "3.1.1" from a GitHub release's tag ("v3.1.1"); null when it can't be read.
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
