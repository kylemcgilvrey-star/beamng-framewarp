using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;

namespace FrameWarpInstaller;

// Optional ray-traced lighting. BeamNG.drive has no ray tracing of its own, so this adds two free ReShade effects that
// trace rays through what is on screen (screen-space): NiceGuy Lighting (CC0) for bounce light and reflections, fed by
// Vortigern's motion vectors (MIT) so the lighting holds still while you drive. Downloaded from GitHub at pinned
// commits and checked byte for byte, never bundled. Installed only when asked, and switched off until the player
// turns it on in the in-game panel.
public class RtFile
{
	public string Repo, Commit, Source, Target, Sha256;
	public RtFile(string repo, string commit, string source, string target, string sha256)
	{
		Repo = repo; Commit = commit; Source = source; Target = target; Sha256 = sha256;
	}
	public string Url => "https://raw.githubusercontent.com/" + Repo + "/" + Commit + "/" + Source;
	// Relative to Bin64, as the manifest keeps it.
	public string Rel => "reshade-shaders\\" + Target;
}

public static class RayTracing
{
	public static readonly RtFile[] Files = new RtFile[]
	{
		new RtFile("crosire/reshade-shaders", "fd0022170615ce0d8162d219bff07232fa6dd84f", "Shaders/ReShade.fxh", "Shaders\\FrameWarpRT\\ReShade.fxh", "6DABFBBAF968C3871905D2EA17F96572FF7B1CEC01310B5D0E5252B66B30174F"),
		new RtFile("crosire/reshade-shaders", "fd0022170615ce0d8162d219bff07232fa6dd84f", "Shaders/ReShadeUI.fxh", "Shaders\\FrameWarpRT\\ReShadeUI.fxh", "78ADF672DF47460297EB9FE6DD238D2AAFA24510B52B84FEB1A745DFF70EB901"),
		new RtFile("mj-ehsan/NiceGuy-Shaders", "2fa6bfc15a8baea5f20224ce42cdaafb8d7f7a86", "Shaders/NGLighting.fx", "Shaders\\FrameWarpRT\\NGLighting.fx", "065247456E08B8EACE87A18127363EFE0FE668C596C89716C736E01C2A6E6750"),
		new RtFile("mj-ehsan/NiceGuy-Shaders", "2fa6bfc15a8baea5f20224ce42cdaafb8d7f7a86", "Shaders/NGLighting-Shader.fxh", "Shaders\\FrameWarpRT\\NGLighting-Shader.fxh", "9E1CDB90FD1C07FFC1AAFA3BDE78DFDE0773AD55108A95DE4D58B0B3BA73DC90"),
		new RtFile("mj-ehsan/NiceGuy-Shaders", "2fa6bfc15a8baea5f20224ce42cdaafb8d7f7a86", "Shaders/NGLightingUI.fxh", "Shaders\\FrameWarpRT\\NGLightingUI.fxh", "D8D89638835AC4F5C78556A2267855A06600AC345B2927ADA436031ECE69401E"),
		new RtFile("mj-ehsan/NiceGuy-Shaders", "2fa6bfc15a8baea5f20224ce42cdaafb8d7f7a86", "Shaders/NGLighting-Configs.fxh", "Shaders\\FrameWarpRT\\NGLighting-Configs.fxh", "33C30936F17F30D07EE6F01652322AFCBE3B27025104B679A07489F716D43657"),
		new RtFile("mj-ehsan/NiceGuy-Shaders", "2fa6bfc15a8baea5f20224ce42cdaafb8d7f7a86", "Textures/BlueNoise-64frames128x128.png", "Textures\\FrameWarpRT\\BlueNoise-64frames128x128.png", "5D0AC071D3CC107E25D5D6BC682DDB5E44FED690DD84EC4ADDFF3117CA35BBD0"),
		new RtFile("mj-ehsan/NiceGuy-Shaders", "2fa6bfc15a8baea5f20224ce42cdaafb8d7f7a86", "LICENSE", "Shaders\\FrameWarpRT\\LICENSE-NiceGuy.txt", "A2010F343487D3F7618AFFE54F789F5487602331C0A8D03F49E9A7C547CF0499"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/vort_Motion.fx", "Shaders\\FrameWarpRT\\vort_Motion.fx", "71EF3086CCF86792F5A333346EEBB7B857434583712D3A51B9998DB99E562EDC"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_Defs.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_Defs.fxh", "A00E99ECE8B07899A7918A5248A2D603FD7F98882C795E3D31B9470CFE70A61C"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_Motion_UI.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_Motion_UI.fxh", "29783705B01D7B83A408D29A9D4B72C5A90012A91FB05EBDF1166BA9E9AEAC2B"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_MotionUtils.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_MotionUtils.fxh", "2D353B23CEA6961CA40308A6AEBF1E56D509485A728399D5F6B36427B7023027"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_MotionVectors.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_MotionVectors.fxh", "22D5C8F8A5F2CCCEE0DDDE994BA04A7BC5379C54B1B3E9C7CF7D46F1F8EAD87D"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_ColorTex.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_ColorTex.fxh", "F5EEF2DB313C73B0419503295731C03BC4365FE1ED219F4AFA618707B59E8D6C"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_Depth.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_Depth.fxh", "92D4F0A93B3945452C861E580117BB875BB594157694B3C8741790EAF3826205"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_BlueNoise.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_BlueNoise.fxh", "A1ECA01DDC6BDFEF2B0C52601D297C59D7DABD71039D1489B7092532407CB455"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Shaders/Includes/vort_Tonemap.fxh", "Shaders\\FrameWarpRT\\Includes\\vort_Tonemap.fxh", "9413EEF6190303E920356310BC3AA2A270C052A1BCFDE44F024F0A8986095F30"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "Textures/vort_BlueNoise.png", "Textures\\FrameWarpRT\\vort_BlueNoise.png", "050D26DB9283FBAECE3B6883E300D22403631D83A12A5F2F79DC8B789B860305"),
		new RtFile("vortigern11/vort_Shaders", "b410b9f0c0fbb83c8cb42164aaf1655fab386f4a", "LICENSE", "Shaders\\FrameWarpRT\\LICENSE-vort.txt", "800BACB0F9DB4DF8203F0DAD1F99947109A44F4097380807E0483BD62DEE0D41"),
	};

	public const string ShaderFolder = "reshade-shaders\\Shaders\\FrameWarpRT";
	public const string TextureFolder = "reshade-shaders\\Textures\\FrameWarpRT";

	// While ray tracing is off, the add-on keeps the two effect files renamed to .fx.off, so ReShade doesn't compile
	// them while BeamNG loads. It renames them back when the player turns ray tracing on.
	public const string Parked = ".off";
	static bool Parks(RtFile f) => f.Target.EndsWith(".fx", StringComparison.OrdinalIgnoreCase);

	// The file as it is on disk now: its own name, or the parked name.
	static string OnDisk(string bin64, RtFile f)
	{
		string p = Path.Combine(bin64, f.Rel);
		if (Parks(f) && !File.Exists(p) && File.Exists(p + Parked)) return p + Parked;
		return p;
	}

	static bool HasEffect(string bin64, string name)
	{
		string p = Path.Combine(bin64, ShaderFolder, name);
		return File.Exists(p) || File.Exists(p + Parked);
	}

	public static bool Installed(string bin64)
	{
		return bin64 != null && HasEffect(bin64, "NGLighting.fx") && HasEffect(bin64, "vort_Motion.fx");
	}

	public static long DownloadBytes => 3610954 + 262548 + 120000;

	static string Hash(string file)
	{
		using FileStream s = File.OpenRead(file);
		using SHA256 sha = SHA256.Create();
		return BitConverter.ToString(sha.ComputeHash(s)).Replace("-", "");
	}

	// True when every file is in place and matches its pinned copy.
	public static bool Current(string bin64)
	{
		foreach (RtFile f in Files)
		{
			string p = OnDisk(bin64, f);
			if (!File.Exists(p) || !string.Equals(Hash(p), f.Sha256, StringComparison.OrdinalIgnoreCase)) return false;
		}
		return true;
	}

	public static async Task InstallAsync(string bin64, string temp, Manifest manifest, Func<string, string, Task> download, Action<int, string> step, Action<string> log)
	{
		string dl = Path.Combine(temp, "rt");
		Directory.CreateDirectory(dl);
		// Download and check everything first, so a failed download leaves the game folder as it was.
		List<(RtFile, string)> got = new List<(RtFile, string)>();
		for (int i = 0; i < Files.Length; i++)
		{
			RtFile f = Files[i];
			step(10 + 70 * i / Files.Length, "Downloading ray tracing (" + (i + 1) + " of " + Files.Length + ")…");
			string local = Path.Combine(dl, i + "_" + Path.GetFileName(f.Target));
			await download(f.Url, local);
			string h = Hash(local);
			if (!string.Equals(h, f.Sha256, StringComparison.OrdinalIgnoreCase))
			{
				throw new Exception("A ray tracing file didn't match its known copy (" + Path.GetFileName(f.Target) + "). Nothing was changed. Try again later.");
			}
			got.Add((f, local));
		}
		step(85, "Adding ray tracing to BeamNG…");
		foreach ((RtFile f, string local) in got)
		{
			string dest = Path.Combine(bin64, f.Rel);
			Directory.CreateDirectory(Path.GetDirectoryName(dest));
			if (Parks(f))
			{
				// Parked from the start, so the next BeamNG start doesn't compile it.
				if (File.Exists(dest)) File.Delete(dest);
				File.Copy(local, dest + Parked, overwrite: true);
				manifest.Add("file:" + f.Rel + Parked);
			}
			else
			{
				File.Copy(local, dest, overwrite: true);
			}
			manifest.Add("file:" + f.Rel);
		}
		EnsureSearchPaths(bin64, log);
		log("Ray tracing added: NiceGuy Lighting (CC0) and Vortigern's motion vectors (MIT), from GitHub. It's off until you turn it on with F3 > Ray tracing.");
	}

	// ReShade looks for effects only in its search paths. Ours already covers reshade-shaders\Shaders\**, but a
	// ReShade.ini from another setup may not, so add the two folders when they aren't covered.
	public static void EnsureSearchPaths(string bin64, Action<string> log)
	{
		string path = Path.Combine(bin64, "ReShade.ini");
		if (!File.Exists(path)) return;
		List<string> lines = File.ReadAllLines(path).ToList();
		bool changed = false;
		changed |= AddPath(lines, "EffectSearchPaths", ".\\reshade-shaders\\Shaders\\FrameWarpRT\\**", "reshade-shaders\\Shaders");
		changed |= AddPath(lines, "TextureSearchPaths", ".\\reshade-shaders\\Textures\\FrameWarpRT\\**", "reshade-shaders\\Textures");
		if (changed)
		{
			File.WriteAllLines(path, lines, new UTF8Encoding(false));
			log("Added the ray tracing folders to ReShade's search paths");
		}
		PrepareReShade(bin64, log);
	}

	// A technique name that matches no effect. ReShade skips nothing when its preset's technique list is empty, so the
	// list needs at least one entry for SkipLoadingDisabledEffects to keep the ray tracing effects unbuilt at start.
	public const string Placeholder = "FrameWarpRayTracingOff@FrameWarpRayTracingOff.fx";

	// Set ReShade up so the two effects are listed at start but not built, and are never turned on by its preset: the
	// in-game panel loads and turns them on one at a time. Runs while the game is closed.
	public static void PrepareReShade(string bin64, Action<string> log)
	{
		string ini = Path.Combine(bin64, "ReShade.ini");
		List<string> lines = File.Exists(ini) ? File.ReadAllLines(ini).ToList() : new List<string>();
		// With skipping on, ReShade's overlay needs its "Load all effects" button to show other effects that are off.
		bool overlay = SetKey(lines, "OVERLAY", "ShowForceLoadEffectsButton", "1");
		if (SetKey(lines, "GENERAL", "SkipLoadingDisabledEffects", "1") | overlay)
		{
			File.WriteAllLines(ini, lines, new UTF8Encoding(false));
			log("ReShade now skips effects that are off when the game starts, so ray tracing loads only when you turn it on");
		}
		string preset = PresetPath(bin64, lines);
		List<string> p = File.Exists(preset) ? File.ReadAllLines(preset).ToList() : new List<string>();
		bool changed = false, seen = false, removed = false;
		for (int i = 0; i < p.Count; i++)
		{
			string l = p[i];
			if (l.StartsWith("[")) break;
			if (!l.StartsWith("Techniques=")) continue;
			seen = true;
			List<string> keep = new List<string>();
			foreach (string t in l.Substring(11).Split(new[] { ',' }, StringSplitOptions.RemoveEmptyEntries))
			{
				if (IsOurs(t)) { removed = true; continue; }
				keep.Add(t);
			}
			if (keep.Count == 0) keep.Add(Placeholder);
			string now = "Techniques=" + string.Join(",", keep);
			if (now != l) { p[i] = now; changed = true; }
			break;
		}
		if (!seen) { p.Insert(0, "Techniques=" + Placeholder); changed = true; }
		if (changed)
		{
			File.WriteAllLines(preset, p, new UTF8Encoding(false));
			log(removed ? "Took ray tracing out of ReShade's preset, so it can't start by itself" : "Set up ReShade's preset for ray tracing");
		}
	}

	internal static bool IsOurs(string t)
	{
		foreach (string n in new[] { "NGLighting", "vort_MotionEffects" })
			if (t == n || t.StartsWith(n + "@", StringComparison.Ordinal)) return true;
		return false;
	}

	internal static bool SetKey(List<string> lines, string section, string key, string value)
	{
		int general = lines.FindIndex(l => l.Trim().Equals("[" + section + "]", StringComparison.OrdinalIgnoreCase));
		int end = general < 0 ? -1 : lines.FindIndex(general + 1, l => l.TrimStart().StartsWith("["));
		if (end < 0) end = lines.Count;
		if (general >= 0)
		{
			for (int i = general + 1; i < end; i++)
			{
				int eq = lines[i].IndexOf('=');
				if (eq < 0 || !lines[i].Substring(0, eq).Trim().Equals(key, StringComparison.OrdinalIgnoreCase)) continue;
				if (lines[i].Substring(eq + 1).Trim() == value) return false;
				lines[i] = key + "=" + value;
				return true;
			}
			lines.Insert(end, key + "=" + value);
			return true;
		}
		if (lines.Count > 0 && lines[lines.Count - 1].Trim().Length > 0) lines.Add("");
		lines.Add("[" + section + "]");
		lines.Add(key + "=" + value);
		return true;
	}

	// Which preset ReShade loads at start: StartupPresetPath, else PresetPath, else ReShadePreset.ini (as ReShade does).
	internal static string PresetPath(string bin64, List<string> ini)
	{
		string Get(string key)
		{
			int general = ini.FindIndex(l => l.Trim().Equals("[GENERAL]", StringComparison.OrdinalIgnoreCase));
			if (general < 0) return "";
			for (int i = general + 1; i < ini.Count && !ini[i].TrimStart().StartsWith("["); i++)
			{
				int eq = ini[i].IndexOf('=');
				if (eq > 0 && ini[i].Substring(0, eq).Trim().Equals(key, StringComparison.OrdinalIgnoreCase)) return ini[i].Substring(eq + 1).Trim().Trim('"');
			}
			return "";
		}
		string Full(string v)
		{
			if (v.Length == 0) return v;
			if (Path.IsPathRooted(v)) return v;
			while (v.StartsWith(".\\") || v.StartsWith("./")) v = v.Substring(2);
			return Path.Combine(bin64, v);
		}
		bool Valid(string path)
		{
			if (path.Length == 0) return false;
			string ext = Path.GetExtension(path).ToLowerInvariant();
			if (ext != ".ini" && ext != ".txt") return false;
			return !File.Exists(path) || File.ReadAllLines(path).Any(l => l.StartsWith("Techniques="));
		}
		string startup = Full(Get("StartupPresetPath"));
		if (Valid(startup)) return startup;
		string current = Full(Get("PresetPath"));
		if (Valid(current)) return current;
		return Path.Combine(bin64, "ReShadePreset.ini");
	}

	internal static bool AddPath(List<string> lines, string key, string add, string coveredBy)
	{
		int general = lines.FindIndex(l => l.Trim().Equals("[GENERAL]", StringComparison.OrdinalIgnoreCase));
		int end = general < 0 ? -1 : lines.FindIndex(general + 1, l => l.TrimStart().StartsWith("["));
		if (end < 0) end = lines.Count;
		for (int i = Math.Max(general, 0); i < end; i++)
		{
			string l = lines[i];
			int eq = l.IndexOf('=');
			if (eq < 0 || !l.Substring(0, eq).Trim().Equals(key, StringComparison.OrdinalIgnoreCase)) continue;
			string value = l.Substring(eq + 1);
			foreach (string part in value.Split(','))
			{
				string p = part.Trim().TrimStart('.').Trim('\\');
				if (p.Equals(coveredBy + "\\**", StringComparison.OrdinalIgnoreCase) || p.StartsWith(coveredBy + "\\FrameWarpRT", StringComparison.OrdinalIgnoreCase)) return false;
			}
			lines[i] = key + "=" + (value.Trim().Length > 0 ? value.TrimEnd() + "," : "") + add;
			return true;
		}
		if (general < 0)
		{
			lines.Insert(0, "[GENERAL]");
			general = 0;
			end = 1;
		}
		lines.Insert(end, key + "=" + add);
		return true;
	}

	public static void Remove(string bin64, Manifest manifest, Action<string> log)
	{
		foreach (RtFile f in Files)
		{
			string p = Path.Combine(bin64, f.Rel);
			try
			{
				if (File.Exists(p)) File.Delete(p);
				if (Parks(f) && File.Exists(p + Parked)) File.Delete(p + Parked);
			}
			catch (Exception ex)
			{
				log("Couldn't remove " + f.Target + " (" + ex.Message + ")");
			}
			manifest.Remove("file:" + f.Rel);
			manifest.Remove("file:" + f.Rel + Parked);
		}
		TidyFolders(bin64);
		log("Ray tracing removed");
	}

	public static void TidyFolders(string bin64)
	{
		foreach (string rel in new[] { ShaderFolder + "\\Includes", ShaderFolder, TextureFolder })
		{
			try
			{
				string d = Path.Combine(bin64, rel);
				if (Directory.Exists(d) && !Directory.EnumerateFileSystemEntries(d).Any()) Directory.Delete(d);
			}
			catch
			{
			}
		}
	}
}
