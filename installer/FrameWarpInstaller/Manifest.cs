using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace FrameWarpInstaller;

public class Manifest
{
	public readonly List<string> Items = new List<string>();

	public bool Has(string item)
	{
		return Items.Contains<string>(item, StringComparer.OrdinalIgnoreCase);
	}

	public void Add(string item)
	{
		if (!Has(item))
		{
			Items.Add(item);
		}
	}

	public void Remove(string item)
	{
		Items.RemoveAll((string i) => string.Equals(i, item, StringComparison.OrdinalIgnoreCase));
	}

	public static Manifest Load(string bin64)
	{
		Manifest manifest = new Manifest();
		string path = Path.Combine(bin64, "FrameWarpInstaller.manifest.txt");
		if (File.Exists(path))
		{
			string[] array = File.ReadAllLines(path);
			foreach (string text in array)
			{
				if (text.Trim().Length > 0 && !text.StartsWith("#"))
				{
					manifest.Add(text.Trim());
				}
			}
		}
		return manifest;
	}

	public void Save(string bin64)
	{
		if (Items.Count == 0)
		{
			return;
		}
		try
		{
			File.WriteAllLines(Path.Combine(bin64, "FrameWarpInstaller.manifest.txt"), new string[1] { "# Files installed by Frame Warp for BeamNG. Used by Uninstall." }.Concat(Items));
		}
		catch
		{
		}
	}
}
