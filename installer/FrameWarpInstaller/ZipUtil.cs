using System;
using System.IO;
using System.IO.Compression;

namespace FrameWarpInstaller;

public static class ZipUtil
{
	public static ZipArchive OpenWithPrefix(string path)
	{
		byte[] array = File.ReadAllBytes(path);
		int num = -1;
		for (int num2 = array.Length - 22; num2 >= Math.Max(0, array.Length - 22 - 65535); num2--)
		{
			if (array[num2] == 80 && array[num2 + 1] == 75 && array[num2 + 2] == 5 && array[num2 + 3] == 6)
			{
				num = num2;
				break;
			}
		}
		if (num < 0)
		{
			throw new InvalidDataException("Not a zip archive.");
		}
		long num3 = BitConverter.ToUInt32(array, num + 12);
		long num4 = BitConverter.ToUInt32(array, num + 16);
		long num5 = num - num3 - num4;
		if (num5 < 0 || num5 > array.Length)
		{
			num5 = 0L;
		}
		return new ZipArchive(new MemoryStream(array, (int)num5, array.Length - (int)num5, writable: false), ZipArchiveMode.Read);
	}
}
