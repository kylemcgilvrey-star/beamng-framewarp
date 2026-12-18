using System.Drawing;
using System.Drawing.Drawing2D;

namespace FrameWarpInstaller;

internal static class Theme
{
	public static readonly Color Bg = Color.FromArgb(14, 16, 20);

	public static readonly Color Card = Color.FromArgb(23, 26, 32);

	public static readonly Color Border = Color.FromArgb(40, 44, 53);

	public static readonly Color Text = Color.FromArgb(234, 236, 240);

	public static readonly Color Muted = Color.FromArgb(150, 156, 168);

	public static readonly Color Accent = Color.FromArgb(118, 185, 0);

	public static readonly Color AccentHover = Color.FromArgb(140, 208, 20);

	public static readonly Color Warn = Color.FromArgb(242, 180, 0);

	public static readonly Color Fail = Color.FromArgb(242, 85, 85);

	public static readonly Color Info = Color.FromArgb(110, 168, 255);

	public static GraphicsPath Round(RectangleF r, float rad)
	{
		GraphicsPath val = new GraphicsPath();
		float num = rad * 2f;
		val.AddArc(r.X, r.Y, num, num, 180f, 90f);
		val.AddArc(r.Right - num, r.Y, num, num, 270f, 90f);
		val.AddArc(r.Right - num, r.Bottom - num, num, num, 0f, 90f);
		val.AddArc(r.X, r.Bottom - num, num, num, 90f, 90f);
		val.CloseFigure();
		return val;
	}
}
