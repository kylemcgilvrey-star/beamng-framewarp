using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Management;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;

namespace FrameWarpInstaller;

public class Installer
{
	public const string GameExe = "BeamNG.drive.x64.exe";

	public const string ManifestName = "FrameWarpInstaller.manifest.txt";

	public const string TheFinalsAppId = "2073850";

	public const string KnownRuntimeSha256 = "4CD075C1602458F731480DB39C8C84965FB15C36E77C5ECC3304A6C199A893D2";

	private static readonly HttpClient http = CreateHttp();

	private readonly IInstallUi ui;

	public static string Gpu;

	public Installer(IInstallUi ui)
	{
		this.ui = ui;
	}

	private static HttpClient CreateHttp()
	{
		ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
		HttpClient val = new HttpClient
		{
			Timeout = TimeSpan.FromMinutes(10.0)
		};
		val.DefaultRequestHeaders.UserAgent.ParseAdd("FrameWarp-for-BeamNG-Setup/3.0");
		return val;
	}

	// The newest Frame Warp for BeamNG release, or null (offline, rate-limited, no release yet).
	public static async Task<Version> LatestReleaseAsync()
	{
		try
		{
			Task<string> request = http.GetStringAsync(V3.LatestReleaseApi);
			if (await Task.WhenAny(request, Task.Delay(6000)) != request)
			{
				return null;
			}
			return V3.ParseTag(await request);
		}
		catch
		{
			return null;
		}
	}

	public static List<string> SteamLibraries()
	{
		List<string> list = new List<string>();
		List<string> list2 = new List<string>();
		(string, string)[] array = new(string, string)[3]
		{
			("HKEY_CURRENT_USER\\Software\\Valve\\Steam", "SteamPath"),
			("HKEY_LOCAL_MACHINE\\SOFTWARE\\WOW6432Node\\Valve\\Steam", "InstallPath"),
			("HKEY_LOCAL_MACHINE\\SOFTWARE\\Valve\\Steam", "InstallPath")
		};
		for (int i = 0; i < array.Length; i++)
		{
			var (keyName, valueName) = array[i];
			try
			{
				if (Registry.GetValue(keyName, valueName, null) is string { Length: >0 } text)
				{
					list2.Add(text.Replace('/', '\\'));
				}
			}
			catch
			{
			}
		}
		list2.Add("C:\\Program Files (x86)\\Steam");
		foreach (string item in list2.Distinct<string>(StringComparer.OrdinalIgnoreCase))
		{
			if (!Directory.Exists(item))
			{
				continue;
			}
			list.Add(item);
			string[] array2 = new string[2]
			{
				Path.Combine(item, "steamapps", "libraryfolders.vdf"),
				Path.Combine(item, "config", "libraryfolders.vdf")
			};
			foreach (string path in array2)
			{
				try
				{
					if (File.Exists(path))
					{
						list.AddRange(ParseLibraryFolders(File.ReadAllText(path)));
					}
				}
				catch
				{
				}
			}
		}
		foreach (string item2 in SafeDrives())
		{
			string[] array2 = new string[5] { "SteamLibrary", "Steam", "Program Files (x86)\\Steam", "Games\\Steam", "Games\\SteamLibrary" };
			foreach (string path2 in array2)
			{
				string text2 = Path.Combine(item2, path2);
				if (Directory.Exists(Path.Combine(text2, "steamapps")))
				{
					list.Add(text2);
				}
			}
		}
		return list.Select((string p) => p.TrimEnd(new char[1] { '\\' })).Distinct<string>(StringComparer.OrdinalIgnoreCase).ToList();
	}

	private static IEnumerable<string> SafeDrives()
	{
		try
		{
			return (from d in DriveInfo.GetDrives()
				where d.DriveType == DriveType.Fixed && d.IsReady
				select d.RootDirectory.FullName).ToList();
		}
		catch
		{
			return new string[0];
		}
	}

	public static IEnumerable<string> ParseLibraryFolders(string vdf)
	{
		foreach (Match item in Regex.Matches(vdf, "\"path\"\\s+\"([^\"]+)\""))
		{
			yield return item.Groups[1].Value.Replace("\\\\", "\\");
		}
	}

	public static string FindBeamNG()
	{
		foreach (string item in SteamLibraries())
		{
			string text = Path.Combine(item, "steamapps", "common", "BeamNG.drive", "Bin64");
			if (File.Exists(Path.Combine(text, "BeamNG.drive.x64.exe")))
			{
				return text;
			}
		}
		return null;
	}

	public static string NormalizeGamePath(string path)
	{
		if (string.IsNullOrWhiteSpace(path))
		{
			return null;
		}
		try
		{
			path = path.Trim().Trim(new char[1] { '"' });
			if (File.Exists(path))
			{
				path = Path.GetDirectoryName(path);
			}
			string[] array = new string[2]
			{
				path,
				Path.Combine(path, "Bin64")
			};
			foreach (string text in array)
			{
				if (File.Exists(Path.Combine(text, "BeamNG.drive.x64.exe")))
				{
					return Path.GetFullPath(text);
				}
			}
		}
		catch
		{
		}
		return null;
	}

	public static string UserFolder(string bin64)
	{
		try
		{
			string directoryName = Path.GetDirectoryName(bin64);
			string path = Path.Combine(directoryName, "startup.ini");
			if (File.Exists(path))
			{
				Match match = Regex.Match(File.ReadAllText(path), "^\\s*UserPath\\s*=\\s*(.+?)\\s*$", RegexOptions.Multiline);
				if (match.Success)
				{
					string text = match.Groups[1].Value.Trim(new char[1] { '"' });
					if (!Path.IsPathRooted(text))
					{
						text = Path.GetFullPath(Path.Combine(directoryName, text));
					}
					if (Directory.Exists(Path.Combine(text, "current")))
					{
						return Path.Combine(text, "current");
					}
					if (Directory.Exists(text))
					{
						return text;
					}
				}
			}
		}
		catch
		{
		}
		string folderPath = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
		string text2 = Path.Combine(folderPath, "BeamNG", "BeamNG.drive", "current");
		if (Directory.Exists(text2))
		{
			return text2;
		}
		string path2 = Path.Combine(folderPath, "BeamNG.drive");
		try
		{
			if (Directory.Exists(path2))
			{
				return (from d in Directory.GetDirectories(path2)
					where Regex.IsMatch(Path.GetFileName(d), "^\\d+\\.\\d+")
					orderby new Version(Regex.Match(Path.GetFileName(d), "^\\d+\\.\\d+").Value) descending
					select d).FirstOrDefault();
			}
		}
		catch
		{
		}
		return text2;
	}

	public static bool HasDlssMod(string bin64)
	{
		return File.Exists(Path.Combine(bin64, "BeamNGNative", "streamline", "sl.interposer.dll"));
	}

	public static bool HasGameDlss(string bin64)
	{
		return File.Exists(Path.Combine(bin64, "nvngx_dlss.dll"));
	}

	public static bool GameRunning()
	{
		return Process.GetProcessesByName(Path.GetFileNameWithoutExtension("BeamNG.drive.x64.exe")).Length != 0;
	}

	private static (string name, string driver) FindNvidiaGpu()
	{
		try
		{
			ManagementObjectSearcher val = new ManagementObjectSearcher("SELECT Name, DriverVersion FROM Win32_VideoController");
			try
			{
				ManagementObjectCollection.ManagementObjectEnumerator enumerator = val.Get().GetEnumerator();
				try
				{
					while (enumerator.MoveNext())
					{
						ManagementObject val2 = (ManagementObject)enumerator.Current;
						string text = (((ManagementBaseObject)val2)["Name"] as string) ?? "";
						if (text.IndexOf("NVIDIA", StringComparison.OrdinalIgnoreCase) >= 0)
						{
							string text2 = (((ManagementBaseObject)val2)["DriverVersion"] as string) ?? "";
							string text3 = text2.Replace(".", "");
							string item = ((text3.Length >= 5) ? (text3.Substring(text3.Length - 5, 3) + "." + text3.Substring(text3.Length - 2)) : text2);
							return (name: text, driver: item);
						}
					}
				}
				finally
				{
					((IDisposable)enumerator)?.Dispose();
				}
			}
			finally
			{
				((IDisposable)val)?.Dispose();
			}
		}
		catch
		{
		}
		return (name: null, driver: null);
	}

	private static string LastRenderer(string userFolder)
	{
		try
		{
			string path = Path.Combine(userFolder, "beamng.log");
			if (!File.Exists(path))
			{
				return null;
			}
			string input;
			using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
			{
				using StreamReader streamReader = new StreamReader(stream);
				input = streamReader.ReadToEnd();
			}
			MatchCollection matchCollection = Regex.Matches(input, "Attempting to create GFX device \\d+: .*?\\((D3D12|D3D11|Vulkan)\\)", RegexOptions.IgnoreCase);
			return (matchCollection.Count > 0) ? matchCollection[matchCollection.Count - 1].Groups[1].Value : null;
		}
		catch
		{
			return null;
		}
	}

	public static List<Check> RunChecks(string bin64)
	{
		List<Check> list = new List<Check>();
		list.Add(Environment.Is64BitOperatingSystem ? new Check("Windows", CheckState.Ok, "64-bit Windows") : new Check("Windows", CheckState.Fail, "64-bit Windows 10 or 11 is required"));
		(string name, string driver) tuple = FindNvidiaGpu();
		string item = tuple.name;
		string item2 = tuple.driver;
		Gpu = item;
		if (item == null)
		{
			list.Add(new Check("Graphics card", CheckState.Fail, "No NVIDIA GPU found - Frame Warp needs a GeForce RTX card"));
		}
		else if (item.IndexOf("RTX", StringComparison.OrdinalIgnoreCase) < 0)
		{
			list.Add(new Check("Graphics card", CheckState.Fail, item + " - an RTX card is required"));
		}
		else
		{
			list.Add(new Check("Graphics card", CheckState.Ok, item + ((item2 != null) ? ("  ·  driver " + item2) : "")));
		}
		if (bin64 == null)
		{
			list.Add(new Check("BeamNG.drive", CheckState.Fail, "Not found - click Change folder and pick BeamNG.drive.exe"));
			return list;
		}
		list.Add(new Check("BeamNG.drive", CheckState.Ok, Path.GetDirectoryName(bin64)));
		if (Extras.Dlss5Installed(bin64))
		{
			list.Add(new Check("DLSS", CheckState.Ok, "DLSS 5 installed - Neural Rendering + Multi Frame Generation"));
		}
		else if (Extras.DisabledLoader(bin64) != null)
		{
			list.Add(new Check("DLSS", CheckState.Info, "DLSS 5 is switched off - Install turns it back on"));
		}
		else if (!HasGameDlss(bin64))
		{
			list.Add(new Check("DLSS", CheckState.Fail, "This BeamNG version has no DLSS - update the game"));
		}
		else if (Extras.IsRtx50(item))
		{
			list.Add(new Check("DLSS", CheckState.Info, "Built-in DLSS - your RTX 50 card can also use DLSS 5 (Add DLSS 5 below)"));
		}
		else
		{
			list.Add(new Check("DLSS", CheckState.Ok, "Game's built-in DLSS - switched on for you"));
		}
		string text = LastRenderer(UserFolder(bin64));
		if (text == null)
		{
			list.Add(new Check("Renderer", CheckState.Info, "Unknown until the game has run once - DirectX 12 is required"));
		}
		else if (text.Equals("D3D12", StringComparison.OrdinalIgnoreCase))
		{
			list.Add(new Check("Renderer", CheckState.Ok, "DirectX 12"));
		}
		else
		{
			list.Add(new Check("Renderer", CheckState.Warn, text + " - pick DirectX 12 in the BeamNG launcher"));
		}
		List<string> list2 = new string[4] { "d3d12.dll", "d3d11.dll", "dinput8.dll", "opengl32.dll" }.Where((string f) => File.Exists(Path.Combine(bin64, f))).ToList();
		string text2 = Path.Combine(bin64, "dxgi.dll");
		if (File.Exists(text2) && !IsReShade(text2))
		{
			list2.Add("dxgi.dll");
		}
		list.Add((list2.Count == 0) ? new Check("Other mods", CheckState.Ok, "No conflicting graphics hooks") : new Check("Other mods", CheckState.Warn, string.Join(", ", list2) + " found - backed up if it would clash"));
		bool flag = File.Exists(Path.Combine(bin64, "reflex2warp.addon64")) && File.Exists(Path.Combine(bin64, "nvngx_latewarp.dll")) && IsReShade(text2);
		list.Add(flag ? new Check("Frame Warp", CheckState.Ok, "Installed") : new Check("Frame Warp", CheckState.Info, "Not installed yet"));
		return list;
	}

	public static bool IsInstalled(string bin64)
	{
		if (bin64 != null && File.Exists(Path.Combine(bin64, "reflex2warp.addon64")) && File.Exists(Path.Combine(bin64, "nvngx_latewarp.dll")))
		{
			return IsReShade(Path.Combine(bin64, "dxgi.dll"));
		}
		return false;
	}

	private static bool IsReShade(string dll)
	{
		if (!File.Exists(dll))
		{
			return false;
		}
		try
		{
			FileVersionInfo versionInfo = FileVersionInfo.GetVersionInfo(dll);
			return (versionInfo.ProductName ?? "").IndexOf("ReShade", StringComparison.OrdinalIgnoreCase) >= 0 || (versionInfo.FileDescription ?? "").IndexOf("ReShade", StringComparison.OrdinalIgnoreCase) >= 0;
		}
		catch
		{
			return false;
		}
	}

	public async Task InstallAsync(string bin64, CancellationToken ct)
	{
		if (GameRunning())
		{
			throw new Exception("Close BeamNG.drive first, then click Install again.");
		}
		CheckWritable(bin64);
		Manifest manifest = Manifest.Load(bin64);
		string temp = Path.Combine(Path.GetTempPath(), "BeamNG-FrameWarp-" + Guid.NewGuid().ToString("N").Substring(0, 8));
		Directory.CreateDirectory(temp);
		try
		{
			ui.Step(5, "Installing ReShade…");
			await InstallReShade(bin64, temp, manifest);
			manifest.Save(bin64);
			ui.Step(30, "Installing the Frame Warp add-on…");
			await InstallReflex2Warp(bin64, temp, manifest);
			manifest.Save(bin64);
			ui.Step(42, "Adding the Frame Warp panel…");
			Extras.InstallHub(bin64, manifest, ui.Log);
			Extras.ThemeReShade(bin64, ui.Log);
			Extras.EnableDisabledLoader(bin64, ui.Log);
			manifest.Save(bin64);
			ui.Step(50, "Getting NVIDIA's Frame Warp runtime…");
			await InstallRuntime(bin64, temp, manifest, ct);
			V3.PlaceRuntimeNextToDlss(bin64, manifest, ui.Log);
			manifest.Save(bin64);
			if (RayTracing.Installed(bin64))
			{
				// 3.1.4: ray tracing is out (every way of loading it crashed with frame generation): remove an earlier copy.
				ui.Step(88, "Removing ray tracing…");
				RayTracing.Remove(bin64, manifest, ui.Log);
				RayTracing.TidyFolders(bin64);
				manifest.Save(bin64);
			}
			if (false)
			{
				if (!RayTracing.Current(bin64))
				{
					ui.Step(88, "Updating ray tracing…");
					await RayTracing.InstallAsync(bin64, temp, manifest, Download, delegate(int p, string t) { ui.Step(88, t); }, ui.Log);
					manifest.Save(bin64);
				}
				else
				{
					RayTracing.EnsureSearchPaths(bin64, ui.Log);
				}
			}
			ui.Step(92, "Setting up BeamNG…");
			ConfigureGame(bin64);
			ui.Step(100, "Done");
		}
		finally
		{
			manifest.Save(bin64);
			ui.ShowQr(null);
			try
			{
				Directory.Delete(temp, recursive: true);
			}
			catch
			{
			}
		}
	}

	private void CheckWritable(string bin64)
	{
		string path = Path.Combine(bin64, ".fw-write-test");
		try
		{
			File.WriteAllText(path, "x");
			File.Delete(path);
		}
		catch (UnauthorizedAccessException)
		{
			throw new Exception("Windows won't let the app write to the game folder.\n\nClose it, right-click it and choose \"Run as administrator\".");
		}
	}

	private async Task InstallReShade(string bin64, string temp, Manifest manifest)
	{
		string dxgi = Path.Combine(bin64, "dxgi.dll");
		Match match = Regex.Match(await http.GetStringAsync("https://reshade.me/"), "downloads/ReShade_Setup_([0-9.]+)_Addon\\.exe");
		if (!match.Success)
		{
			throw new Exception("Couldn't find ReShade on reshade.me. Check your internet connection and try again.");
		}
		ui.Log("ReShade " + match.Groups[1].Value + " (add-on support) from reshade.me");
		string setup = Path.Combine(temp, "reshade_setup.exe");
		await Download("https://reshade.me/" + match.Value, setup);
		string text = Path.Combine(temp, "ReShade64.dll");
		using (ZipArchive zipArchive = ZipUtil.OpenWithPrefix(setup))
		{
			(zipArchive.Entries.FirstOrDefault((ZipArchiveEntry x) => x.FullName.Equals("ReShade64.dll", StringComparison.OrdinalIgnoreCase)) ?? throw new Exception("The ReShade download didn't contain ReShade64.dll.")).ExtractToFile(text, overwrite: true);
		}
		if (File.Exists(dxgi) && !IsReShade(dxgi) && !manifest.Has("backup:dxgi.dll"))
		{
			File.Copy(dxgi, dxgi + ".framewarp-backup", overwrite: true);
			manifest.Add("backup:dxgi.dll");
			ui.Log("Backed up another mod's dxgi.dll (restored if you uninstall)");
		}
		File.Copy(text, dxgi, overwrite: true);
		manifest.Add("file:dxgi.dll");
		string path = Path.Combine(bin64, "ReShade.ini");
		if (!File.Exists(path))
		{
			File.WriteAllText(path, "[GENERAL]\r\nEffectSearchPaths=.\\reshade-shaders\\Shaders\\**\r\nTextureSearchPaths=.\\reshade-shaders\\Textures\\**\r\nNoReloadOnInit=0\r\n\r\n[INPUT]\r\nKeyOverlay=114,0,1,0\r\n\r\n[OVERLAY]\r\nTutorialProgress=4\r\n");
			manifest.Add("file:ReShade.ini");
		}
	}

	private async Task InstallReflex2Warp(string bin64, string temp, Manifest manifest)
	{
		// Pinned to the release the in-game panel is tested against; the newest release if that one is gone.
		string input;
		try
		{
			input = await http.GetStringAsync("https://api.github.com/repos/JeanueOW/reflex2warp/releases/tags/" + V3.Reflex2WarpTag);
		}
		catch (HttpRequestException)
		{
			input = await http.GetStringAsync("https://api.github.com/repos/JeanueOW/reflex2warp/releases/latest");
		}
		string value = Regex.Match(input, "\"tag_name\"\\s*:\\s*\"([^\"]+)\"").Groups[1].Value;
		string? url = (from Match x in Regex.Matches(input, "\"browser_download_url\"\\s*:\\s*\"([^\"]+)\"")
			select x.Groups[1].Value).FirstOrDefault((string u) => Regex.IsMatch(Path.GetFileName(u), "^reflex2warp-v.*\\.zip$", RegexOptions.IgnoreCase)) ?? throw new Exception("Couldn't find the Reflex2Warp download on GitHub. Try again in a few minutes.");
		ui.Log("Reflex2Warp " + value + " from github.com/JeanueOW/reflex2warp");
		string zip = Path.Combine(temp, "reflex2warp.zip");
		await Download(url, zip);
		Process[] processesByName = Process.GetProcessesByName("reflex2warp_input");
		foreach (Process process in processesByName)
		{
			try
			{
				process.Kill();
				process.WaitForExit(2000);
			}
			catch
			{
			}
		}
		int num = 0;
		using (ZipArchive zipArchive = ZipFile.OpenRead(zip))
		{
			foreach (ZipArchiveEntry entry in zipArchive.Entries)
			{
				string fileName = Path.GetFileName(entry.FullName);
				if (fileName.Equals("reflex2warp.addon64", StringComparison.OrdinalIgnoreCase) || fileName.Equals("reflex2warp_input.exe", StringComparison.OrdinalIgnoreCase))
				{
					entry.ExtractToFile(Path.Combine(bin64, fileName), overwrite: true);
					manifest.Add("file:" + fileName);
					num++;
				}
			}
		}
		if (num < 2)
		{
			throw new Exception("The Reflex2Warp download was missing files.");
		}
		if (V3.ConfigureReflex2Warp(bin64, ui.Log))
		{
			manifest.Add("file:Reflex2Warp.ini");
		}
	}

	private async Task InstallRuntime(string bin64, string temp, Manifest manifest, CancellationToken ct)
	{
		string target = Path.Combine(bin64, "nvngx_latewarp.dll");
		if (File.Exists(target))
		{
			ui.Log("Frame Warp runtime already present (" + Describe(target) + ")");
			return;
		}
		foreach (string item in SteamLibraries())
		{
			string text = Path.Combine(item, "steamapps", "common", "THE FINALS");
			string text2 = (Directory.Exists(text) ? SafeFind(text, "nvngx_latewarp.dll") : null);
			if (text2 != null)
			{
				File.Copy(text2, target, overwrite: true);
				manifest.Add("file:nvngx_latewarp.dll");
				ui.Log("Frame Warp runtime copied from THE FINALS (" + Describe(target) + ")");
				return;
			}
		}
		if (!ui.Confirm("One quick Steam step", "NVIDIA's Frame Warp file comes with THE FINALS, which is free on Steam.\n\n1.  Click \"Open THE FINALS\" and choose \"Add to library\" in Steam (no need to install it). Skip this if it's already in your library.\n2.  Click Continue, then scan the QR code with the Steam app on your phone.\n\nOnly that one ~1 MB file is downloaded - not the game."))
		{
			throw new OperationCanceledException();
		}
		ui.Step(55, "Downloading the Steam helper…");
		string? url = (from Match x in Regex.Matches(await http.GetStringAsync("https://api.github.com/repos/SteamRE/DepotDownloader/releases/latest"), "\"browser_download_url\"\\s*:\\s*\"([^\"]+)\"")
			select x.Groups[1].Value).FirstOrDefault((string u) => u.EndsWith(Environment.Is64BitOperatingSystem ? "windows-x64.zip" : "windows-x86.zip", StringComparison.OrdinalIgnoreCase)) ?? throw new Exception("Couldn't find DepotDownloader on GitHub.");
		string ddDir = Path.Combine(temp, "dd");
		string ddZip = Path.Combine(temp, "dd.zip");
		await Download(url, ddZip);
		ZipFile.ExtractToDirectory(ddZip, ddDir);
		string exe = SafeFind(ddDir, "DepotDownloader.exe") ?? throw new Exception("DepotDownloader.exe was missing from its download.");
		string text3 = Path.Combine(temp, "filelist.txt");
		File.WriteAllText(text3, "regex:(?i).*nvngx_latewarp\\.dll$\r\n");
		string outDir = Path.Combine(temp, "finals");
		string args = "-app 2073850 -qr -filelist \"" + text3 + "\" -dir \"" + outDir + "\"";
		ui.Step(60, "Scan the QR code with the Steam app");
		string text4 = await RunDepotDownloader(exe, args, temp, ct);
		ui.ShowQr(null);
		string obj = (Directory.Exists(outDir) ? SafeFind(outDir, "nvngx_latewarp.dll") : null);
		if (obj == null)
		{
			if (text4.IndexOf("is not available from this account", StringComparison.OrdinalIgnoreCase) >= 0 || text4.IndexOf("No subscription", StringComparison.OrdinalIgnoreCase) >= 0 || (text4.IndexOf("Access token", StringComparison.OrdinalIgnoreCase) >= 0 && text4.IndexOf("denied", StringComparison.OrdinalIgnoreCase) >= 0))
			{
				throw new Exception("THE FINALS isn't in this Steam account's library yet.\n\nClick \"Open THE FINALS\", choose \"Add to library\", then click Install again.");
			}
			throw new Exception("The Frame Warp file wasn't downloaded. Make sure you approved the sign-in in the Steam app and that THE FINALS is in your library, then click Install again.\n\n(Everything else is already installed.)");
		}
		File.Copy(obj, target, overwrite: true);
		manifest.Add("file:nvngx_latewarp.dll");
		ui.Log("Frame Warp runtime downloaded (" + Describe(target) + ")");
	}

	private async Task<string> RunDepotDownloader(string exe, string args, string workDir, CancellationToken ct)
	{
		StringBuilder output = new StringBuilder();
		List<string> qrLines = new List<string>();
		bool qrShown = false;
		bool signedIn = false;
		ProcessStartInfo processStartInfo = new ProcessStartInfo(exe, args)
		{
			UseShellExecute = false,
			CreateNoWindow = true,
			WorkingDirectory = workDir,
			RedirectStandardOutput = true,
			RedirectStandardError = true,
			RedirectStandardInput = true,
			StandardOutputEncoding = Encoding.UTF8,
			StandardErrorEncoding = Encoding.UTF8
		};
		processStartInfo.EnvironmentVariables["DOTNET_SYSTEM_CONSOLE_ALLOW_ANSI_COLOR_REDIRECTION"] = "0";
		using (Process p = new Process
		{
			StartInfo = processStartInfo,
			EnableRaisingEvents = true
		})
		{
			DataReceivedEventHandler value = delegate(object s, DataReceivedEventArgs e)
			{
				if (e.Data != null)
				{
					string text = Regex.Replace(e.Data, "\\x1B\\[[0-9;]*[A-Za-z]", "");
					lock (output)
					{
						output.AppendLine(text);
					}
					if (QrParser.IsQrLine(text))
					{
						lock (qrLines)
						{
							qrLines.Add(text);
							return;
						}
					}
					lock (qrLines)
					{
						if (qrLines.Count >= 8 && !signedIn)
						{
							bool[,] array2 = QrParser.Parse(qrLines);
							if (array2 != null)
							{
								qrShown = true;
								ui.ShowQr(array2);
							}
						}
						qrLines.Clear();
					}
					if (text.StartsWith("Success!", StringComparison.OrdinalIgnoreCase) || (text.IndexOf("Logging in", StringComparison.OrdinalIgnoreCase) >= 0 && qrShown))
					{
						signedIn = true;
						ui.ShowQr(null);
						ui.Step(75, "Signed in - downloading the Frame Warp file…");
					}
					if (text.StartsWith("Got") || text.StartsWith("Downloading") || text.StartsWith("Total downloaded") || text.IndexOf("error", StringComparison.OrdinalIgnoreCase) >= 0)
					{
						ui.Log("  " + text.Trim());
					}
				}
			};
			p.OutputDataReceived += value;
			p.ErrorDataReceived += value;
			p.Start();
			p.BeginOutputReadLine();
			p.BeginErrorReadLine();
			DateTime start = DateTime.UtcNow;
			while (!p.HasExited)
			{
				if (ct.IsCancellationRequested)
				{
					try
					{
						p.Kill();
					}
					catch
					{
					}
					throw new OperationCanceledException();
				}
				lock (qrLines)
				{
					if (!qrShown && qrLines.Count >= 8)
					{
						bool[,] array = QrParser.Parse(qrLines);
						if (array != null)
						{
							qrShown = true;
							ui.ShowQr(array);
						}
					}
				}
				if (!qrShown && !signedIn && (DateTime.UtcNow - start).TotalSeconds > 25.0)
				{
					break;
				}
				if ((DateTime.UtcNow - start).TotalMinutes > 6.0)
				{
					try
					{
						p.Kill();
					}
					catch
					{
					}
					break;
				}
				await Task.Delay(250);
			}
			if (!p.HasExited && !qrShown && !signedIn)
			{
				try
				{
					p.Kill();
					p.WaitForExit(3000);
				}
				catch
				{
				}
				ui.Log("Showing the Steam sign-in in a separate window instead.");
				return await RunDepotDownloaderConsole(exe, args, workDir, ct);
			}
			try
			{
				p.WaitForExit(5000);
			}
			catch
			{
			}
		}
		lock (output)
		{
			return output.ToString();
		}
	}

	private async Task<string> RunDepotDownloaderConsole(string exe, string args, string workDir, CancellationToken ct)
	{
		string arguments = "/c color F0 & title Steam sign-in - scan the QR code with the Steam app & \"" + exe + "\" " + args + " & echo. & echo You can close this window. & timeout /t 4 >nul";
		using (Process p = Process.Start(new ProcessStartInfo("cmd.exe", arguments)
		{
			UseShellExecute = true,
			WorkingDirectory = workDir
		}))
		{
			while (!p.HasExited)
			{
				if (ct.IsCancellationRequested)
				{
					try
					{
						p.Kill();
					}
					catch
					{
					}
					throw new OperationCanceledException();
				}
				await Task.Delay(300);
			}
		}
		return "";
	}

	private void ConfigureGame(string bin64)
	{
		try
		{
			string text = Path.Combine(UserFolder(bin64), "settings");
			Directory.CreateDirectory(text);
			string text2 = Path.Combine(text, "settings.json");
			string text3 = (File.Exists(text2) ? File.ReadAllText(text2) : "{}");
			string text4 = text3;
			text3 = SettingsJson.Set(text3, "GraphicAntialiasType", "\"dlss\"");
			text3 = SettingsJson.Set(text3, "GraphicDisplayModes", "\"Borderless\"");
			if (text3 != text4)
			{
				if (File.Exists(text2))
				{
					File.Copy(text2, text2 + ".framewarp-backup", overwrite: true);
				}
				File.WriteAllText(text2, text3, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
				ui.Log("Turned on DLSS and borderless window in BeamNG's settings");
			}
			else
			{
				ui.Log("BeamNG already uses DLSS and borderless window");
			}
		}
		catch (Exception ex)
		{
			ui.Log("Couldn't change BeamNG's settings (" + ex.Message + "). In the game, set Anti-aliasing to DLSS and Display mode to Borderless.");
		}
	}

	public async Task AddDlss5Async(string bin64, string package)
	{
		if (GameRunning())
		{
			throw new Exception("Close BeamNG.drive first, then try again.");
		}
		CheckWritable(bin64);
		Manifest manifest = Manifest.Load(bin64);
		string temp = Path.Combine(Path.GetTempPath(), "BeamNG-FrameWarp-" + Guid.NewGuid().ToString("N").Substring(0, 8));
		Directory.CreateDirectory(temp);
		try
		{
			await Task.Run(delegate
			{
				Extras.InstallDlss5(bin64, package, manifest, ui.Step, ui.Log, temp);
				V3.PlaceRuntimeNextToDlss(bin64, manifest, ui.Log);
			});
			if (File.Exists(Path.Combine(bin64, "FrameWarpHub.addon64")))
			{
				Extras.InstallHub(bin64, manifest, ui.Log);
			}
			ConfigureGame(bin64);
			ui.Step(100, "DLSS 5 added - press F3 in game to pick its options");
		}
		finally
		{
			manifest.Save(bin64);
			try
			{
				Directory.Delete(temp, recursive: true);
			}
			catch
			{
			}
		}
	}

	public async Task AddRayTracingAsync(string bin64)
	{
		if (GameRunning())
		{
			throw new Exception("Close BeamNG.drive first, then try again.");
		}
		CheckWritable(bin64);
		Manifest manifest = Manifest.Load(bin64);
		string temp = Path.Combine(Path.GetTempPath(), "BeamNG-FrameWarp-" + Guid.NewGuid().ToString("N").Substring(0, 8));
		Directory.CreateDirectory(temp);
		try
		{
			await RayTracing.InstallAsync(bin64, temp, manifest, Download, ui.Step, ui.Log);
			ui.Step(100, "Ray tracing added - it's off until you turn it on with F3 > Ray tracing");
		}
		finally
		{
			manifest.Save(bin64);
			try
			{
				Directory.Delete(temp, recursive: true);
			}
			catch
			{
			}
		}
	}

	public void RemoveRayTracing(string bin64)
	{
		if (GameRunning())
		{
			throw new Exception("Close BeamNG.drive first, then try again.");
		}
		Manifest manifest = Manifest.Load(bin64);
		RayTracing.Remove(bin64, manifest, ui.Log);
		manifest.Save(bin64);
		ui.Step(-1, "Ray tracing removed. Everything else is as it was.");
	}

	public void Uninstall(string bin64)
	{
		if (GameRunning())
		{
			throw new Exception("Close BeamNG.drive first, then try again.");
		}
		Process[] processesByName = Process.GetProcessesByName("reflex2warp_input");
		foreach (Process process in processesByName)
		{
			try
			{
				process.Kill();
				process.WaitForExit(2000);
			}
			catch
			{
			}
		}
		Manifest manifest = Manifest.Load(bin64);
		List<string> list = (from i in manifest.Items
			where i.StartsWith("file:")
			select i.Substring(5)).ToList();
		if (list.Count == 0)
		{
			list = new List<string> { "reflex2warp.addon64", "reflex2warp_input.exe", "nvngx_latewarp.dll" };
			if (IsReShade(Path.Combine(bin64, "dxgi.dll")))
			{
				list.Add("dxgi.dll");
			}
		}
		foreach (string item in list)
		{
			string path = Path.Combine(bin64, item);
			if (File.Exists(path))
			{
				File.Delete(path);
				ui.Log("Removed " + item);
			}
		}
		string path2 = UserFolder(bin64);
		foreach (string item2 in from i in manifest.Items
			where i.StartsWith("user:")
			select i.Substring(5))
		{
			string path3 = Path.Combine(path2, item2);
			if (File.Exists(path3))
			{
				File.Delete(path3);
				ui.Log("Removed " + item2);
			}
		}
		foreach (string item3 in (from i in manifest.Items
			where i.StartsWith("backup:")
			select i.Substring(7)).Concat(new string[1] { "dxgi.dll" }).Distinct<string>(StringComparer.OrdinalIgnoreCase))
		{
			string text = Path.Combine(bin64, item3);
			string text2 = text + ".framewarp-backup";
			if (File.Exists(text2) && !File.Exists(text))
			{
				File.Move(text2, text);
				ui.Log("Restored your previous " + item3);
			}
		}
		if (RayTracing.Installed(bin64)) RayTracing.Remove(bin64, manifest, ui.Log);
		RayTracing.TidyFolders(bin64);
		V3.TidyAfterUninstall(bin64, manifest.Has("file:ReShade.ini"), ui.Log);
		string path4 = Path.Combine(bin64, "FrameWarpInstaller.manifest.txt");
		if (File.Exists(path4))
		{
			File.Delete(path4);
		}
		ui.Log("Frame Warp removed. Your other mods and game settings were left as they are.");
	}

	internal static async Task Download(string url, string dest)
	{
		Exception last = null;
		for (int attempt = 0; attempt < 3; attempt++)
		{
			try
			{
				HttpResponseMessage r = await http.GetAsync(url, (HttpCompletionOption)1);
				try
				{
					r.EnsureSuccessStatusCode();
					using Stream s = await r.Content.ReadAsStreamAsync();
					using FileStream f = File.Create(dest);
					await s.CopyToAsync(f);
				}
				finally
				{
					((IDisposable)r)?.Dispose();
				}
				return;
			}
			catch (Exception ex)
			{
				last = ex;
				await Task.Delay(1500 * (attempt + 1));
			}
		}
		throw new Exception("Download failed (" + new Uri(url).Host + "): " + last?.Message);
	}

	private static string SafeFind(string root, string name)
	{
		try
		{
			return Directory.EnumerateFiles(root, name, SearchOption.AllDirectories).FirstOrDefault();
		}
		catch
		{
			return null;
		}
	}

	private static string Describe(string file)
	{
		string text;
		using (FileStream inputStream = File.OpenRead(file))
		{
			using SHA256 sHA = SHA256.Create();
			text = BitConverter.ToString(sHA.ComputeHash(inputStream)).Replace("-", "");
		}
		string text2 = "";
		try
		{
			text2 = FileVersionInfo.GetVersionInfo(file).FileVersion;
		}
		catch
		{
		}
		return (string.IsNullOrEmpty(text2) ? "" : ("v" + text2 + ", ")) + ((text == "4CD075C1602458F731480DB39C8C84965FB15C36E77C5ECC3304A6C199A893D2") ? "verified build" : ("SHA-256 " + text.Substring(0, 12) + "…"));
	}
}
