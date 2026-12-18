using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;

namespace FrameWarpInstaller;

public static class Extras
{
	private static readonly (string key, string value)[] Palette = new(string, string)[63]
	{
		("Text", "0.918,0.925,0.941,1"),
		("TextDisabled", "0.588,0.612,0.659,1"),
		("WindowBg", "0.055,0.063,0.078,0.97"),
		("ChildBg", "0.09,0.102,0.125,1"),
		("PopupBg", "0.09,0.102,0.125,0.98"),
		("Border", "0.157,0.173,0.208,1"),
		("BorderShadow", "0,0,0,0"),
		("FrameBg", "0.125,0.141,0.173,1"),
		("FrameBgHovered", "0.165,0.184,0.22,1"),
		("FrameBgActive", "0.463,0.725,0,0.35"),
		("TitleBg", "0.055,0.063,0.078,1"),
		("TitleBgActive", "0.055,0.063,0.078,1"),
		("TitleBgCollapsed", "0.055,0.063,0.078,1"),
		("MenuBarBg", "0.09,0.102,0.125,1"),
		("ScrollbarBg", "0.055,0.063,0.078,0.6"),
		("ScrollbarGrab", "0.165,0.184,0.22,1"),
		("ScrollbarGrabHovered", "0.463,0.725,0,0.6"),
		("ScrollbarGrabActive", "0.463,0.725,0,1"),
		("CheckMark", "0.463,0.725,0,1"),
		("CheckboxSelectedBg", "0.125,0.141,0.173,1"),
		("SliderGrab", "0.463,0.725,0,1"),
		("SliderGrabActive", "0.56,0.83,0.1,1"),
		("Button", "0.125,0.141,0.173,1"),
		("ButtonHovered", "0.463,0.725,0,0.55"),
		("ButtonActive", "0.463,0.725,0,0.85"),
		("Header", "0.463,0.725,0,0.28"),
		("HeaderHovered", "0.463,0.725,0,0.45"),
		("HeaderActive", "0.463,0.725,0,0.65"),
		("Separator", "0.157,0.173,0.208,1"),
		("SeparatorHovered", "0.463,0.725,0,0.6"),
		("SeparatorActive", "0.463,0.725,0,1"),
		("ResizeGrip", "0.463,0.725,0,0.15"),
		("ResizeGripHovered", "0.463,0.725,0,0.6"),
		("ResizeGripActive", "0.463,0.725,0,1"),
		("InputTextCursor", "0.463,0.725,0,1"),
		("TabHovered", "0.463,0.725,0,0.45"),
		("Tab", "0.09,0.102,0.125,1"),
		("TabSelected", "0.463,0.725,0,0.3"),
		("TabSelectedOverline", "0.463,0.725,0,1"),
		("TabDimmed", "0.09,0.102,0.125,1"),
		("TabDimmedSelected", "0.463,0.725,0,0.18"),
		("TabDimmedSelectedOverline", "0.463,0.725,0,0.5"),
		("DockingPreview", "0.463,0.725,0,0.4"),
		("DockingEmptyBg", "0.055,0.063,0.078,1"),
		("PlotLines", "0.463,0.725,0,0.8"),
		("PlotLinesHovered", "0.463,0.725,0,1"),
		("PlotHistogram", "0.463,0.725,0,0.8"),
		("PlotHistogramHovered", "0.463,0.725,0,1"),
		("TableHeaderBg", "0.09,0.102,0.125,1"),
		("TableBorderStrong", "0.157,0.173,0.208,1"),
		("TableBorderLight", "0.157,0.173,0.208,1"),
		("TableRowBg", "0,0,0,0"),
		("TableRowBgAlt", "1,1,1,0.03"),
		("TextLink", "0.463,0.725,0,1"),
		("TextSelectedBg", "0.463,0.725,0,0.35"),
		("TreeLines", "0.157,0.173,0.208,1"),
		("DragDropTarget", "0.463,0.725,0,1"),
		("DragDropTargetBg", "0.463,0.725,0,0.15"),
		("UnsavedMarker", "0.463,0.725,0,1"),
		("NavCursor", "0.463,0.725,0,1"),
		("NavWindowingHighlight", "1,1,1,0.7"),
		("NavWindowingDimBg", "0,0,0,0.55"),
		("ModalWindowDimBg", "0,0,0,0.55")
	};

	public static readonly string[] Dlss5Required = new string[12]
	{
		"BeamNGNative.dll", "version.dll", "nvngx.dll_BeamNGBridge.dll", "nvngx_dlss.dll", "nvngx_dlssnr.dll", "BeamNGNative\\streamline\\sl.interposer.dll", "BeamNGNative\\streamline\\sl.common.dll", "BeamNGNative\\streamline\\sl.dlss_g.dll", "BeamNGNative\\streamline\\sl.reflex.dll", "BeamNGNative\\streamline\\sl.nvperf.dll",
		"BeamNGNative\\streamline\\nvngx_dlss.dll", "BeamNGNative\\streamline\\nvngx_dlssg.dll"
	};

	public static void InstallHub(string bin64, Manifest manifest, Action<string> log)
	{
		string hubPath = Path.Combine(bin64, "FrameWarpHub.addon64");
		WriteResource("FrameWarpHub.addon64", hubPath);
		manifest.Add("file:FrameWarpHub.addon64");
		// Read it back: if Windows kept the old file (the game or another app still had it open), say so now
		// rather than leaving the old version in place without a word.
		byte[] expected;
		using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("FrameWarpHub.addon64"))
		using (MemoryStream ms = new MemoryStream())
		{
			s.CopyTo(ms);
			expected = ms.ToArray();
		}
		if (!File.ReadAllBytes(hubPath).SequenceEqual(expected))
		{
			throw new Exception("FrameWarpHub.addon64 in Bin64 wasn't replaced. Close BeamNG and anything else using the game folder, then click Reinstall.");
		}
		log("Checked: the Frame Warp add-on in Bin64 is now version " + V3.AppVersion);
		string text = Installer.UserFolder(bin64);
		File.WriteAllText(Path.Combine(bin64, "FrameWarpHub.ini"), V3.HubIni(text), new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
		manifest.Add("file:FrameWarpHub.ini");
		string text2 = Path.Combine(text, "mods");
		Directory.CreateDirectory(text2);
		WriteResource("framewarp_bridge.zip", Path.Combine(text2, "framewarp_bridge.zip"));
		manifest.Add("user:mods\\framewarp_bridge.zip");
		V3.RemoveOldPanelMod(text, log);
		log("In-game Frame Warp panel installed (press F3 in game)");
	}

	private static void WriteResource(string name, string dest)
	{
		using Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name) ?? throw new Exception("Missing embedded " + name);
		using FileStream destination = File.Create(dest);
		stream.CopyTo(destination);
	}

	public static void ThemeReShade(string bin64, Action<string> log)
	{
		string path = Path.Combine(bin64, "ReShade.ini");
		List<string> list = (File.Exists(path) ? File.ReadAllLines(path).ToList() : new List<string>());
		List<(string, string, string)> list2 = new List<(string, string, string)>
		{
			("OVERLAY", "TutorialProgress", "4"),
			("OVERLAY", "ShowClock", "0"),
			("OVERLAY", "ShowFPS", "0"),
			("OVERLAY", "ShowFrameTime", "0"),
			("OVERLAY", "ShowPresetName", "0"),
			("OVERLAY", "ShowForceLoadEffectsButton", "0"),
			("OVERLAY", "ShowScreenshotMessage", "0"),
			("OVERLAY", "ShowPresetTransitionMessage", "0"),
			("STYLE", "StyleIndex", "4"),
			("STYLE", "WindowRounding", "10"),
			("STYLE", "ChildRounding", "8"),
			("STYLE", "FrameRounding", "6"),
			("STYLE", "PopupRounding", "8"),
			("STYLE", "GrabRounding", "6"),
			("STYLE", "TabRounding", "6"),
			("STYLE", "ScrollbarRounding", "6"),
			("STYLE", "Alpha", "1")
		};
		// With ray tracing, ReShade skips effects that are off, so its "Load all effects" button stays visible.
		if (bin64 != null && RayTracing.Installed(bin64)) list2.RemoveAll(x => x.Item2 == "ShowForceLoadEffectsButton");
		(string, string)[] palette = Palette;
		for (int i = 0; i < palette.Length; i++)
		{
			var (item, item2) = palette[i];
			list2.Add(("STYLE", item, item2));
		}
		foreach (var (section, key, value) in list2)
		{
			IniSet(list, section, key, value);
		}
		V3.MoveReShadeKey(list, log);
		File.WriteAllLines(path, list, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
		log("ReShade menu themed to match (dark + green) and simplified");
	}

	public static void IniSet(List<string> lines, string section, string key, string value)
	{
		int num = lines.FindIndex((string l) => l.Trim().Equals("[" + section + "]", StringComparison.OrdinalIgnoreCase));
		if (num < 0)
		{
			if (lines.Count > 0 && lines[lines.Count - 1].Trim().Length > 0)
			{
				lines.Add("");
			}
			lines.Add("[" + section + "]");
			lines.Add(key + "=" + value);
			return;
		}
		int num2 = lines.FindIndex(num + 1, (string l) => l.TrimStart(Array.Empty<char>()).StartsWith("["));
		if (num2 < 0)
		{
			num2 = lines.Count;
		}
		for (int i = num + 1; i < num2; i++)
		{
			string text = lines[i];
			int num3 = text.IndexOf('=');
			if (num3 > 0 && text.Substring(0, num3).Trim().Equals(key, StringComparison.OrdinalIgnoreCase))
			{
				lines[i] = key + "=" + value;
				return;
			}
		}
		int num4 = num2;
		while (num4 > num + 1 && lines[num4 - 1].Trim().Length == 0)
		{
			num4--;
		}
		lines.Insert(num4, key + "=" + value);
	}

	public static bool IsRtx50(string gpu)
	{
		if (gpu != null)
		{
			return Regex.IsMatch(gpu, "RTX\\s*50\\d0", RegexOptions.IgnoreCase);
		}
		return false;
	}

	public static bool Dlss5Installed(string bin64)
	{
		if (bin64 != null && Dlss5Required.All((string f) => File.Exists(Path.Combine(bin64, f))))
		{
			return FindZipMod(Installer.UserFolder(bin64)) != null;
		}
		return false;
	}

	public static string DisabledLoader(string bin64)
	{
		if (bin64 == null)
		{
			return null;
		}
		string text = Path.Combine(bin64, "_dlss5mod_disabled", "version.dll");
		if (!File.Exists(text) || File.Exists(Path.Combine(bin64, "version.dll")))
		{
			return null;
		}
		return text;
	}

	private static string FindZipMod(string user)
	{
		string text = Path.Combine(user, "mods");
		if (!Directory.Exists(text))
		{
			return null;
		}
		try
		{
			string text2 = Directory.EnumerateFiles(text, "*.zip").FirstOrDefault((string f) => Path.GetFileName(f).IndexOf("NativeDLSS", StringComparison.OrdinalIgnoreCase) >= 0 || Path.GetFileName(f).IndexOf("NativDLSS", StringComparison.OrdinalIgnoreCase) >= 0);
			if (text2 != null)
			{
				return text2;
			}
			string path = Path.Combine(text, "unpacked");
			if (Directory.Exists(path))
			{
				return Directory.EnumerateDirectories(path).FirstOrDefault((string d) => Path.GetFileName(d).IndexOf("NativDLSS", StringComparison.OrdinalIgnoreCase) >= 0 || Path.GetFileName(d).IndexOf("NativeDLSS", StringComparison.OrdinalIgnoreCase) >= 0);
			}
		}
		catch
		{
		}
		return null;
	}

	public static string FindDlss5Package()
	{
		string folderPath = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
		string[] array = new string[2]
		{
			Path.Combine(folderPath, "Downloads"),
			Environment.GetFolderPath(Environment.SpecialFolder.Desktop)
		};
		foreach (string path in array)
		{
			if (!Directory.Exists(path))
			{
				continue;
			}
			try
			{
				foreach (string item in from f in Directory.EnumerateFileSystemEntries(path)
					orderby File.GetLastWriteTime(f) descending
					select f)
				{
					string fileName = Path.GetFileName(item);
					if ((fileName.IndexOf("dlss", StringComparison.OrdinalIgnoreCase) >= 0 || fileName.IndexOf("zip", StringComparison.OrdinalIgnoreCase) >= 0) && LooksLikeDlss5Package(item))
					{
						return item;
					}
				}
			}
			catch
			{
			}
		}
		return null;
	}

	public static bool LooksLikeDlss5Package(string path)
	{
		try
		{
			if (Directory.Exists(path))
			{
				return FindRoot(path) != null;
			}
			if (path.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) && new FileInfo(path).Length > 1000000)
			{
				using (ZipArchive zipArchive = ZipFile.OpenRead(path))
				{
					return zipArchive.Entries.Any((ZipArchiveEntry e) => e.FullName.Replace('\\', '/').IndexOf("Bin64/BeamNGNative/streamline/sl.interposer.dll", StringComparison.OrdinalIgnoreCase) >= 0);
				}
			}
		}
		catch
		{
		}
		return false;
	}

	private static string FindRoot(string dir)
	{
		try
		{
			string text = Directory.EnumerateFiles(dir, "sl.interposer.dll", SearchOption.AllDirectories).FirstOrDefault((string f) => f.Replace('/', '\\').IndexOf("Bin64\\BeamNGNative\\streamline", StringComparison.OrdinalIgnoreCase) >= 0);
			if (text == null)
			{
				return null;
			}
			return Path.GetDirectoryName(text.Substring(0, text.IndexOf("BeamNGNative\\streamline", StringComparison.OrdinalIgnoreCase)).TrimEnd(new char[1] { '\\' }));
		}
		catch
		{
			return null;
		}
	}

	public static void InstallDlss5(string bin64, string package, Manifest manifest, Action<int, string> step, Action<string> log, string temp)
	{
		string text = package;
		if (File.Exists(package))
		{
			step(10, "Unpacking DLSS 5…");
			text = Path.Combine(temp, "dlss5");
			if (Directory.Exists(text))
			{
				Directory.Delete(text, recursive: true);
			}
			ZipFile.ExtractToDirectory(package, text);
		}
		string text2 = Path.Combine(FindRoot(text) ?? throw new Exception("That doesn't look like Zip's DLSS 5 download. Pick the zip you downloaded (it contains Game_files\\Bin64)."), "Bin64");
		List<string> list = Directory.EnumerateFiles(text2, "*", SearchOption.AllDirectories).ToList();
		long num = list.Sum((string f) => new FileInfo(f).Length);
		long num2 = 0L;
		foreach (string item in list)
		{
			string text3 = item.Substring(text2.Length).TrimStart('\\', '/');
			string text4 = Path.Combine(bin64, text3);
			Directory.CreateDirectory(Path.GetDirectoryName(text4));
			if (File.Exists(text4) && !manifest.Has("file:" + text3) && !manifest.Has("backup:" + text3))
			{
				File.Copy(text4, text4 + ".framewarp-backup", overwrite: true);
				manifest.Add("backup:" + text3);
			}
			File.Copy(item, text4, overwrite: true);
			manifest.Add("file:" + text3);
			num2 += new FileInfo(item).Length;
			step(10 + (int)(80 * num2 / Math.Max(1L, num)), "Copying DLSS 5 files…  " + (num2 >> 20) + " / " + (num >> 20) + " MB");
		}
		string text5 = Installer.UserFolder(bin64);
		string text6 = Path.Combine(text5, "mods");
		Directory.CreateDirectory(text6);
		List<string> list2 = (from z in Directory.EnumerateFiles(text, "*.zip", SearchOption.AllDirectories)
			where z.Replace('/', '\\').IndexOf("\\mods\\", StringComparison.OrdinalIgnoreCase) >= 0 || Path.GetFileName(z).IndexOf("DLSS", StringComparison.OrdinalIgnoreCase) >= 0
			select z).ToList();
		if (list2.Count == 0 && FindZipMod(text5) == null)
		{
			throw new Exception("Zip's BeamNG mod (the .zip inside User_files\\mods) wasn't found in that download.");
		}
		foreach (string item2 in list2)
		{
			string destFileName = Path.Combine(text6, Path.GetFileName(item2));
			File.Copy(item2, destFileName, overwrite: true);
			manifest.Add("user:mods\\" + Path.GetFileName(item2));
		}
		step(95, "DLSS 5 installed");
		log("DLSS 5 (ZipNativeDLSS by Zip) installed - " + list.Count + " files");
	}

	public static void ExportDlss5(string bin64, string destZip, Action<int, string> step)
	{
		string text = FindZipMod(Installer.UserFolder(bin64)) ?? throw new Exception("Zip's BeamNG mod wasn't found in your mods folder.");
		if (File.Exists(destZip))
		{
			File.Delete(destZip);
		}
		List<string> list = new List<string>(Dlss5Required);
		if (File.Exists(Path.Combine(bin64, "BeamNGNative", "nr-310.8.0", "nvngx_dlssnr.dll")))
		{
			list.Add("BeamNGNative\\nr-310.8.0\\nvngx_dlssnr.dll");
		}
		using (ZipArchive zipArchive = ZipFile.Open(destZip, ZipArchiveMode.Create))
		{
			int num = 0;
			foreach (string item in list)
			{
				string text2 = Path.Combine(bin64, item);
				if (!File.Exists(text2) && item == "version.dll")
				{
					text2 = DisabledLoader(bin64) ?? text2;
				}
				if (!File.Exists(text2))
				{
					throw new Exception("Missing " + item + " - is DLSS 5 fully installed?");
				}
				step(5 + 85 * num++ / list.Count, "Packing " + item);
				zipArchive.CreateEntryFromFile(text2, "Game_files/Bin64/" + item.Replace('\\', '/'), CompressionLevel.Fastest);
			}
			if (File.Exists(text))
			{
				zipArchive.CreateEntryFromFile(text, "User_files/mods/" + Path.GetFileName(text), CompressionLevel.NoCompression);
			}
			else
			{
				string text3 = Path.Combine(Path.GetTempPath(), Path.GetFileName(text) + ".zip");
				if (File.Exists(text3))
				{
					File.Delete(text3);
				}
				ZipFile.CreateFromDirectory(text, text3, CompressionLevel.Optimal, includeBaseDirectory: false);
				zipArchive.CreateEntryFromFile(text3, "User_files/mods/" + Path.GetFileName(text) + ".zip", CompressionLevel.NoCompression);
				File.Delete(text3);
			}
			using StreamWriter streamWriter = new StreamWriter(zipArchive.CreateEntry("README - ZipNativeDLSS by Zip.txt").Open());
			streamWriter.Write("ZipNativeDLSS (DLSS 5 Neural Rendering + Multi Frame Generation for BeamNG) is a free mod by Zip.\r\nSupport his work: https://ko-fi.com/zipkiev  ·  https://www.patreon.com/c/ZipKiev\r\n\r\nTo install: open Frame Warp for BeamNG, click 'Add DLSS 5' and pick this zip.\r\nRequires an NVIDIA GeForce RTX 50 series card.\r\n");
		}
		step(100, "Saved");
	}

	public static void EnableDisabledLoader(string bin64, Action<string> log)
	{
		string text = DisabledLoader(bin64);
		if (text != null)
		{
			File.Move(text, Path.Combine(bin64, "version.dll"));
			try
			{
				Directory.Delete(Path.GetDirectoryName(text));
			}
			catch
			{
			}
			log("Switched DLSS 5 back on (its loader was turned off)");
		}
	}
}
