using System;
using System.Collections.Generic;
using System.Linq;

namespace FrameWarpInstaller;

public static class QrParser
{
	private const string Chars = " █▀▄";

	public static bool IsQrLine(string line)
	{
		string text = line.TrimEnd(Array.Empty<char>());
		if (text.Length < 21)
		{
			return false;
		}
		int num = 0;
		char c = '\0';
		string text2 = text;
		foreach (char c2 in text2)
		{
			if (c2 == ' ')
			{
				continue;
			}
			if (" █▀▄".IndexOf(c2) < 0)
			{
				if (char.IsLetterOrDigit(c2) || (char.IsPunctuation(c2) && c2 != '\ufffd'))
				{
					return false;
				}
				if (c == '\0')
				{
					c = c2;
				}
				else if (c2 != c)
				{
					return false;
				}
			}
			num++;
		}
		return num >= 4;
	}

	public static bool[,] Parse(List<string> lines)
	{
		List<string> list = lines.Select((string l) => l.TrimEnd(new char[1] { '\r' })).ToList();
		bool[,] array;
		if (list.Any((string r) => r.IndexOf('▀') >= 0 || r.IndexOf('▄') >= 0))
		{
			int num = list.Max((string r) => r.Length);
			int num2 = list.Count * 2;
			if (num < 21)
			{
				return null;
			}
			array = new bool[num2, num];
			for (int i = 0; i < list.Count; i++)
			{
				for (int j = 0; j < num; j++)
				{
					char c = ((j < list[i].Length) ? list[i][j] : ' ');
					array[i * 2, j] = c == '█' || c == '▀';
					array[i * 2 + 1, j] = c == '█' || c == '▄';
				}
			}
		}
		else
		{
			int num3 = (list.Max((string r) => r.Length) + 1) / 2;
			int count = list.Count;
			if (num3 < 21)
			{
				return null;
			}
			array = new bool[count, num3];
			for (int k = 0; k < count; k++)
			{
				for (int m = 0; m < num3; m++)
				{
					array[k, m] = 2 * m < list[k].Length && list[k][2 * m] != ' ';
				}
			}
		}
		bool[] array2 = new bool[2] { true, false };
		foreach (bool inkIsDark in array2)
		{
			bool[,] array3 = Crop(array, inkIsDark);
			if (array3 != null && HasFinder(array3))
			{
				return array3;
			}
		}
		return null;
	}

	private static bool[,] Crop(bool[,] ink, bool inkIsDark)
	{
		int length = ink.GetLength(0);
		int length2 = ink.GetLength(1);
		int num = length2;
		int num2 = length;
		int num3 = -1;
		int num4 = -1;
		for (int i = 0; i < length; i++)
		{
			for (int j = 0; j < length2; j++)
			{
				if (ink[i, j])
				{
					num = Math.Min(num, j);
					num2 = Math.Min(num2, i);
					num3 = Math.Max(num3, j);
					num4 = Math.Max(num4, i);
				}
			}
		}
		if (num3 < 0)
		{
			return null;
		}
		int num5 = length2;
		int num6 = length;
		int num7 = -1;
		int num8 = -1;
		for (int k = num2; k <= num4; k++)
		{
			for (int l = num; l <= num3; l++)
			{
				if (ink[k, l] == inkIsDark)
				{
					num5 = Math.Min(num5, l);
					num6 = Math.Min(num6, k);
					num7 = Math.Max(num7, l);
					num8 = Math.Max(num8, k);
				}
			}
		}
		if (num7 < 0)
		{
			return null;
		}
		int num9 = num7 - num5 + 1;
		int num10 = num8 - num6 + 1;
		if (num9 < 21 || num10 < 21 || Math.Abs(num9 - num10) > 2)
		{
			return null;
		}
		int num11 = Math.Min(num9, num10);
		bool[,] array = new bool[num11, num11];
		for (int m = 0; m < num11; m++)
		{
			for (int n = 0; n < num11; n++)
			{
				array[m, n] = ink[num6 + m, num5 + n] == inkIsDark;
			}
		}
		return array;
	}

	private static bool HasFinder(bool[,] g)
	{
		for (int i = 0; i < 7; i++)
		{
			if (!g[0, i] || !g[6, i] || !g[i, 0] || !g[i, 6])
			{
				return false;
			}
		}
		for (int j = 1; j < 6; j++)
		{
			if (g[1, j] || g[5, j])
			{
				return false;
			}
		}
		for (int k = 2; k < 5; k++)
		{
			for (int l = 2; l < 5; l++)
			{
				if (!g[k, l])
				{
					return false;
				}
			}
		}
		return true;
	}
}
