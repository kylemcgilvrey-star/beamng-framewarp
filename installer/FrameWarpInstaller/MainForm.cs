using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace FrameWarpInstaller;

internal class MainForm : Form, IInstallUi
{
	private float scale = 1f;

	private readonly Font fTitle;

	private readonly Font fSub;

	private readonly Font fBody;

	private readonly Font fBodyBold;

	private readonly Font fSmall;

	private readonly Font fButton;

	private readonly Font fBig;

	private readonly FlatButton installBtn;

	private readonly FlatButton cancelBtn;

	private readonly LinkButton folderLink;

	private readonly LinkButton finalsLink;

	private readonly LinkButton dlssLink;

	private readonly LinkButton rtLink;

	private readonly LinkButton rtRemoveLink;

	private readonly LinkButton shareLink;

	private readonly LinkButton uninstallLink;

	private readonly LinkButton detailsLink;

	private readonly LinkButton updateLink;

	private readonly TextBox logBox;

	private readonly Panel card;

	private string bin64;

	private List<Check> checks;

	private int progress;

	private string statusText;

	private bool busy;

	private bool done;

	private bool[,] qr;

	private CancellationTokenSource cts;

	private Image appIcon;

	private Rectangle CardRect => new Rectangle(S(28f), S(112f), ((Form)this).ClientSize.Width - S(56f), ((Control)logBox).Visible ? S(250f) : S(348f));

	[DllImport("dwmapi.dll")]
	private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);

	private int S(float v)
	{
		return (int)Math.Round(v * scale);
	}

	public MainForm()
	{
		FlatButton obj = new FlatButton
		{
			Primary = true
		};
		((Control)obj).Text = "Install";
		installBtn = obj;
		FlatButton flatButton = new FlatButton();
		((Control)flatButton).Text = "Cancel";
		((Control)flatButton).Visible = false;
		cancelBtn = flatButton;
		LinkButton linkButton = new LinkButton();
		((Control)linkButton).Text = "Change game folder";
		folderLink = linkButton;
		LinkButton linkButton2 = new LinkButton();
		((Control)linkButton2).Text = "THE FINALS on Steam";
		finalsLink = linkButton2;
		LinkButton linkButton3 = new LinkButton();
		((Control)linkButton3).Text = "Add DLSS 5";
		dlssLink = linkButton3;
		rtLink = new LinkButton();
		((Control)rtLink).Text = "Add ray tracing";
		rtRemoveLink = new LinkButton();
		((Control)rtRemoveLink).Text = "Remove ray tracing";
		LinkButton linkButton4 = new LinkButton();
		((Control)linkButton4).Text = "Save DLSS 5 for another PC";
		shareLink = linkButton4;
		LinkButton linkButton5 = new LinkButton();
		((Control)linkButton5).Text = "Uninstall";
		uninstallLink = linkButton5;
		LinkButton linkButton6 = new LinkButton();
		((Control)linkButton6).Text = "Show details";
		detailsLink = linkButton6;
		LinkButton linkButton7 = new LinkButton();
		((Control)linkButton7).Text = "Update available";
		((Control)linkButton7).Visible = false;
		updateLink = linkButton7;
		logBox = new TextBox
		{
			Multiline = true,
			ReadOnly = true,
			ScrollBars = (ScrollBars)2,
			BorderStyle = (BorderStyle)0,
			Visible = false
		};
		card = (Panel)(object)new DoubleBufferedPanel();
		checks = new List<Check>();
		progress = -1;
		statusText = "";
		((ContainerControl)this).AutoScaleMode = (AutoScaleMode)0;
		this.SetStyle((ControlStyles)139266, true);
		((Control)this).Text = "Frame Warp for BeamNG";
		((Form)this).FormBorderStyle = (FormBorderStyle)1;
		((Form)this).MaximizeBox = false;
		((Form)this).StartPosition = (FormStartPosition)1;
		((Control)this).BackColor = Theme.Bg;
		((Control)this).ForeColor = Theme.Text;
		try
		{
			((Form)this).Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
			appIcon = (Image)(object)new Icon(((Form)this).Icon, 64, 64).ToBitmap();
		}
		catch
		{
		}
		Graphics val = ((Control)this).CreateGraphics();
		try
		{
			scale = val.DpiX / 96f;
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
		fTitle = new Font("Segoe UI Semibold", 17f, (GraphicsUnit)3);
		fSub = new Font("Segoe UI", 9.75f);
		fBody = new Font("Segoe UI", 9.75f);
		fBodyBold = new Font("Segoe UI Semibold", 9.75f);
		fSmall = new Font("Segoe UI", 8.75f);
		fButton = new Font("Segoe UI Semibold", 11f);
		fBig = new Font("Segoe UI Semibold", 13f);
		((Control)installBtn).Font = fButton;
		((Control)cancelBtn).Font = fBody;
		Label[] array = (Label[])(object)new Label[9] { folderLink, finalsLink, dlssLink, rtLink, rtRemoveLink, shareLink, uninstallLink, detailsLink, updateLink };
		for (int i = 0; i < array.Length; i++)
		{
			((Control)array[i]).Font = fSmall;
		}
		((Control)logBox).Font = new Font("Consolas", 8.5f);
		((Control)logBox).BackColor = Theme.Card;
		((Control)logBox).ForeColor = Theme.Muted;
		((Form)this).ClientSize = new Size(S(680f), S(630f));
		((Control)card).BackColor = Theme.Bg;
		((Control)card).Paint += new PaintEventHandler(PaintCard);
		((Control)this).Controls.AddRange((Control[])(object)new Control[13]
		{
			(Control)rtLink,
			(Control)rtRemoveLink,
			(Control)updateLink,
			(Control)card,
			installBtn,
			cancelBtn,
			(Control)folderLink,
			(Control)finalsLink,
			(Control)dlssLink,
			(Control)shareLink,
			(Control)uninstallLink,
			(Control)detailsLink,
			(Control)logBox
		});
		Layout_();
		((Control)installBtn).Click += async delegate
		{
			if (done)
			{
				((Form)this).Close();
			}
			else
			{
				await Install();
			}
		};
		((Control)cancelBtn).Click += delegate
		{
			cts?.Cancel();
		};
		((Control)folderLink).Click += delegate
		{
			PickFolder();
		};
		((Control)finalsLink).Click += delegate
		{
			OpenFinals();
		};
		((Control)uninstallLink).Click += async delegate
		{
			await Uninstall();
		};
		((Control)dlssLink).Click += async delegate
		{
			await AddDlss5();
		};
		((Control)shareLink).Click += async delegate
		{
			await ShareDlss5();
		};
		((Control)rtLink).Click += async delegate
		{
			await AddRayTracing();
		};
		((Control)rtRemoveLink).Click += delegate
		{
			RemoveRayTracing();
		};
		((Control)detailsLink).Click += delegate
		{
			((Control)logBox).Visible = !((Control)logBox).Visible;
			((Control)detailsLink).Text = (((Control)logBox).Visible ? "Hide details" : "Show details");
			Layout_();
			((Control)this).Invalidate();
			((Control)card).Invalidate();
		};
		((Control)updateLink).Click += delegate
		{
			try
			{
				Process.Start(V3.ReleasesPage);
			}
			catch
			{
			}
		};
		CheckForUpdate();
		bin64 = Installer.FindBeamNG();
		Log((bin64 != null) ? ("Found BeamNG.drive: " + bin64) : "BeamNG.drive wasn't found automatically.");
		RefreshChecks();
	}

	// Links report Visible=false until the window is shown, so they are placed again once it is.
	protected override void OnShown(EventArgs e)
	{
		base.OnShown(e);
		Layout_();
		((Control)this).Invalidate();
	}

	protected override void OnHandleCreated(EventArgs e)
	{
		base.OnHandleCreated(e);
		try
		{
			int value = 1;
			if (DwmSetWindowAttribute(((Control)this).Handle, 20, ref value, 4) != 0)
			{
				DwmSetWindowAttribute(((Control)this).Handle, 19, ref value, 4);
			}
		}
		catch
		{
		}
		try
		{
			int value2 = 1314574;
			DwmSetWindowAttribute(((Control)this).Handle, 35, ref value2, 4);
		}
		catch
		{
		}
	}

	private void Layout_()
	{
		Rectangle cardRect = CardRect;
		((Control)card).Bounds = cardRect;
		int num = cardRect.Bottom + S(18f);
		int num2 = S(220f);
		int num3 = S(46f);
		((Control)installBtn).Bounds = new Rectangle((((Form)this).ClientSize.Width - num2) / 2, num, num2, num3);
		((Control)cancelBtn).Bounds = new Rectangle(((Control)installBtn).Right + S(10f), num + S(8f), S(90f), S(30f));
		num += num3 + S(28f);
		if (((Control)logBox).Visible)
		{
			((Control)logBox).Bounds = new Rectangle(S(28f), num + S(26f), ((Form)this).ClientSize.Width - S(56f), S(90f));
		}
		int y = ((Form)this).ClientSize.Height - S(30f);
		int x = S(28f);
		Label[] array = (Label[])(object)new Label[7] { folderLink, finalsLink, dlssLink, rtLink, shareLink, rtRemoveLink, uninstallLink };
		foreach (Label val in array)
		{
			if (((Control)val).Visible)
			{
				((Control)val).Location = new Point(x, y);
				x = ((Control)val).Right + S(16f);
			}
		}
		((Control)detailsLink).Location = new Point(((Form)this).ClientSize.Width - S(28f) - ((Control)detailsLink).Width, y);
		((Control)updateLink).Location = new Point(((Form)this).ClientSize.Width - S(28f) - ((Control)updateLink).Width, S(58f));
	}

	protected override void OnPaint(PaintEventArgs e)
	{
		Graphics graphics = e.Graphics;
		graphics.SmoothingMode = (SmoothingMode)4;
		graphics.TextRenderingHint = (TextRenderingHint)5;
		if (appIcon != null)
		{
			graphics.DrawImage(appIcon, S(28f), S(28f), S(52f), S(52f));
		}
		TextRenderer.DrawText((IDeviceContext)(object)graphics, "Frame Warp for BeamNG", fTitle, new Point(S(92f), S(26f)), Theme.Text);
		TextRenderer.DrawText((IDeviceContext)(object)graphics, "DLSS 5 and Reflex 2 Frame Warp for BeamNG.drive, set up in one click", fSub, new Point(S(94f), S(62f)), Theme.Muted);
		string badge = "v" + V3.AppVersion + "  \u00b7  UNOFFICIAL COMMUNITY MOD";
		Size badgeSize = TextRenderer.MeasureText(badge, fSmall);
		Rectangle badgeRect = new Rectangle(((Form)this).ClientSize.Width - S(28f) - badgeSize.Width - S(16f), S(30f), badgeSize.Width + S(16f), S(22f));
		using (GraphicsPath badgePath = Theme.Round(badgeRect, S(4f)))
		using (Pen badgePen = new Pen(Theme.Border))
		{
			graphics.DrawPath(badgePen, badgePath);
		}
		TextRenderer.DrawText((IDeviceContext)(object)graphics, badge, fSmall, new Point(badgeRect.X + S(8f), badgeRect.Y + S(3f)), Theme.Muted);
		TextRenderer.DrawText((IDeviceContext)(object)graphics, "Not affiliated with NVIDIA or BeamNG. NVIDIA, DLSS and Reflex are trademarks of NVIDIA Corporation.", fSmall, new Point(S(28f), ((Form)this).ClientSize.Height - S(58f)), Color.FromArgb(96, 101, 112));
		SolidBrush val = new SolidBrush(Theme.Accent);
		try
		{
			graphics.FillRectangle((Brush)(object)val, S(28f), S(96f), S(40f), S(3f));
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
		int num = ((Control)installBtn).Bottom + S(14f);
		if (progress >= 0)
		{
			RectangleF r = new RectangleF(S(140f), num, ((Form)this).ClientSize.Width - S(280f), S(4f));
			SolidBrush val2 = new SolidBrush(Theme.Border);
			try
			{
				GraphicsPath val3 = Theme.Round(r, S(2f));
				try
				{
					graphics.FillPath((Brush)(object)val2, val3);
				}
				finally
				{
					((IDisposable)val3)?.Dispose();
				}
			}
			finally
			{
				((IDisposable)val2)?.Dispose();
			}
			if (progress > 0)
			{
				RectangleF r2 = new RectangleF(r.X, r.Y, Math.Max(S(4f), r.Width * (float)progress / 100f), r.Height);
				SolidBrush val4 = new SolidBrush(Theme.Accent);
				try
				{
					GraphicsPath val5 = Theme.Round(r2, S(2f));
					try
					{
						graphics.FillPath((Brush)(object)val4, val5);
					}
					finally
					{
						((IDisposable)val5)?.Dispose();
					}
				}
				finally
				{
					((IDisposable)val4)?.Dispose();
				}
			}
		}
		if (statusText.Length > 0)
		{
			TextRenderer.DrawText((IDeviceContext)(object)graphics, statusText, fSmall, new Rectangle(0, num + S(8f), ((Form)this).ClientSize.Width, S(20f)), Theme.Muted, (TextFormatFlags)1);
		}
	}

	private void PaintCard(object sender, PaintEventArgs e)
	{
		Graphics graphics = e.Graphics;
		graphics.SmoothingMode = (SmoothingMode)4;
		graphics.TextRenderingHint = (TextRenderingHint)5;
		GraphicsPath val = Theme.Round(new RectangleF(0.5f, 0.5f, (float)((Control)card).Width - 1.5f, (float)((Control)card).Height - 1.5f), S(12f));
		try
		{
			SolidBrush val2 = new SolidBrush(Theme.Card);
			try
			{
				Pen val3 = new Pen(Theme.Border);
				try
				{
					graphics.FillPath((Brush)(object)val2, val);
					graphics.DrawPath(val3, val);
				}
				finally
				{
					((IDisposable)val3)?.Dispose();
				}
			}
			finally
			{
				((IDisposable)val2)?.Dispose();
			}
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
		if (qr != null)
		{
			PaintQr(graphics);
			return;
		}
		if (done)
		{
			PaintDone(graphics);
			return;
		}
		TextRenderer.DrawText((IDeviceContext)(object)graphics, "SYSTEM CHECK", fSmall, new Point(S(22f), S(16f)), Theme.Muted);
		int num = S(44f);
		int num2 = (((Control)logBox).Visible ? S(28f) : S(40f));
		foreach (Check check in checks)
		{
			Color color = ((check.State == CheckState.Ok) ? Theme.Accent : ((check.State == CheckState.Warn) ? Theme.Warn : ((check.State == CheckState.Fail) ? Theme.Fail : Theme.Info)));
			RectangleF rectangleF = new RectangleF(S(22f), num + S(3f), S(16f), S(16f));
			SolidBrush val4 = new SolidBrush(Color.FromArgb(40, color));
			try
			{
				graphics.FillEllipse((Brush)(object)val4, rectangleF);
			}
			finally
			{
				((IDisposable)val4)?.Dispose();
			}
			Pen val5 = new Pen(color, (float)S(2f))
			{
				StartCap = (LineCap)2,
				EndCap = (LineCap)2
			};
			try
			{
				float num3 = rectangleF.X + rectangleF.Width / 2f;
				float num4 = rectangleF.Y + rectangleF.Height / 2f;
				float num5 = rectangleF.Width / 16f;
				if (check.State == CheckState.Ok)
				{
					graphics.DrawLines(val5, new PointF[3]
					{
						new PointF(num3 - 4f * num5, num4),
						new PointF(num3 - 1f * num5, num4 + 3f * num5),
						new PointF(num3 + 4f * num5, num4 - 3f * num5)
					});
				}
				else if (check.State == CheckState.Fail)
				{
					graphics.DrawLine(val5, num3 - 3f * num5, num4 - 3f * num5, num3 + 3f * num5, num4 + 3f * num5);
					graphics.DrawLine(val5, num3 + 3f * num5, num4 - 3f * num5, num3 - 3f * num5, num4 + 3f * num5);
				}
				else if (check.State == CheckState.Warn)
				{
					graphics.DrawLine(val5, num3, num4 - 4f * num5, num3, num4 + 1f * num5);
					graphics.DrawLine(val5, num3, num4 + 4f * num5, num3, num4 + 4.2f * num5);
				}
				else
				{
					graphics.DrawLine(val5, num3, num4 - 1f * num5, num3, num4 + 4f * num5);
					graphics.DrawLine(val5, num3, num4 - 4f * num5, num3, num4 - 3.8f * num5);
				}
			}
			finally
			{
				((IDisposable)val5)?.Dispose();
			}
			TextRenderer.DrawText((IDeviceContext)(object)graphics, check.Name, fBodyBold, new Point(S(50f), num), Theme.Text);
			TextRenderer.DrawText((IDeviceContext)(object)graphics, check.Detail, fBody, new Rectangle(S(170f), num, ((Control)card).Width - S(190f), S(22f)), (check.State == CheckState.Fail) ? Theme.Fail : Theme.Muted, (TextFormatFlags)49152);
			num += num2;
		}
	}

	private void PaintQr(Graphics g)
	{
		int length = qr.GetLength(0);
		int num = Math.Min(((Control)card).Height - S(40f), S(280f));
		int num2 = S(26f);
		int num3 = (((Control)card).Height - num) / 2;
		SolidBrush val = new SolidBrush(Color.White);
		try
		{
			GraphicsPath val2 = Theme.Round(new RectangleF(num2, num3, num, num), S(10f));
			try
			{
				g.FillPath((Brush)(object)val, val2);
			}
			finally
			{
				((IDisposable)val2)?.Dispose();
			}
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
		float num4 = 3f;
		float num5 = (float)(num - S(8f)) / ((float)length + num4 * 2f);
		float num6 = (float)num2 + ((float)num - num5 * (float)length) / 2f;
		float num7 = (float)num3 + ((float)num - num5 * (float)length) / 2f;
		g.SmoothingMode = (SmoothingMode)3;
		SolidBrush val3 = new SolidBrush(Color.Black);
		try
		{
			for (int i = 0; i < length; i++)
			{
				for (int j = 0; j < length; j++)
				{
					if (qr[i, j])
					{
						g.FillRectangle((Brush)(object)val3, num6 + (float)j * num5, num7 + (float)i * num5, (float)Math.Ceiling(num5), (float)Math.Ceiling(num5));
					}
				}
			}
		}
		finally
		{
			((IDisposable)val3)?.Dispose();
		}
		g.SmoothingMode = (SmoothingMode)4;
		int num8 = num2 + num + S(28f);
		int width = ((Control)card).Width - num8 - S(22f);
		int num9 = num3 + S(10f);
		TextRenderer.DrawText((IDeviceContext)(object)g, "Sign in with Steam", fBig, new Point(num8, num9), Theme.Text);
		num9 += S(38f);
		string[] array = new string[4] { "1   Open the Steam app on your phone", "2   Tap the shield (Steam Guard) at the bottom", "3   Tap \"Scan a QR code\" and point it here", "4   Approve the sign-in" };
		foreach (string text in array)
		{
			TextRenderer.DrawText((IDeviceContext)(object)g, text, fBody, new Rectangle(num8, num9, width, S(40f)), Theme.Text, (TextFormatFlags)16);
			num9 += S(30f);
		}
		num9 += S(10f);
		TextRenderer.DrawText((IDeviceContext)(object)g, "Only NVIDIA's ~1 MB Frame Warp file is downloaded from THE FINALS. Your password is never seen by this app.", fSmall, new Rectangle(num8, num9, width, S(60f)), Theme.Muted, (TextFormatFlags)16);
	}

	private void PaintDone(Graphics g)
	{
		int num = S(26f);
		RectangleF rectangleF = new RectangleF(S(24f), num, S(30f), S(30f));
		SolidBrush val = new SolidBrush(Theme.Accent);
		try
		{
			g.FillEllipse((Brush)(object)val, rectangleF);
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
		Pen val2 = new Pen(Color.FromArgb(12, 16, 6), (float)S(3f))
		{
			StartCap = (LineCap)2,
			EndCap = (LineCap)2,
			LineJoin = (LineJoin)2
		};
		try
		{
			g.DrawLines(val2, new PointF[3]
			{
				new PointF(rectangleF.X + (float)S(8f), rectangleF.Y + (float)S(15f)),
				new PointF(rectangleF.X + (float)S(13f), rectangleF.Y + (float)S(20f)),
				new PointF(rectangleF.X + (float)S(22f), rectangleF.Y + (float)S(10f))
			});
		}
		finally
		{
			((IDisposable)val2)?.Dispose();
		}
		TextRenderer.DrawText((IDeviceContext)(object)g, "You're all set", fBig, new Point(S(66f), num + S(1f)), Theme.Text);
		num += S(56f);
		(string, string)[] array = new(string, string)[5]
		{
			("Start BeamNG", "Launch it from Steam as usual. DLSS and borderless window are already switched on."),
			("F3", "Opens the Frame Warp panel in game: DLSS 5 and Frame Warp settings, live, plus a setup guide."),
			("F4", "Turns Frame Warp on and off - flick it while turning the camera to feel the difference."),
			("F9", "Calibrate: press, turn exactly one full circle with the mouse, press again (or just turn a few times - it learns by itself)."),
			("Note", "Single-player only. Don't use it on BeamMP servers with anti-cheat.")
		};
		for (int i = 0; i < array.Length; i++)
		{
			(string, string) tuple = array[i];
			string item = tuple.Item1;
			string item2 = tuple.Item2;
			Rectangle rectangle = new Rectangle(S(24f), num, S(100f), S(24f));
			SolidBrush val3 = new SolidBrush(Color.FromArgb(34, 38, 46));
			try
			{
				GraphicsPath val4 = Theme.Round(new RectangleF(rectangle.X, rectangle.Y, TextRenderer.MeasureText(item, fBodyBold).Width + S(14f), S(24f)), S(6f));
				try
				{
					g.FillPath((Brush)(object)val3, val4);
				}
				finally
				{
					((IDisposable)val4)?.Dispose();
				}
			}
			finally
			{
				((IDisposable)val3)?.Dispose();
			}
			TextRenderer.DrawText((IDeviceContext)(object)g, item, fBodyBold, new Point(rectangle.X + S(7f), rectangle.Y + S(3f)), (item == "Note") ? Theme.Warn : Theme.Accent);
			TextRenderer.DrawText((IDeviceContext)(object)g, item2, fBody, new Rectangle(S(140f), num + S(2f), ((Control)card).Width - S(160f), S(44f)), Theme.Text, (TextFormatFlags)16);
			num += S(50f);
		}
	}

	private async void CheckForUpdate()
	{
		Version latest = await Installer.LatestReleaseAsync();
		if (latest != null && latest > Version.Parse(V3.AppVersion))
		{
			((Control)updateLink).Text = "Version " + latest + " is out - get it";
			((Control)updateLink).ForeColor = Theme.Accent;
			((Control)updateLink).Visible = true;
			Layout_();
		}
	}

	private void RefreshChecks()
	{
		checks = Installer.RunChecks(bin64);
		bool flag = checks.Exists((Check c) => c.State == CheckState.Fail);
		bool flag2 = Installer.IsInstalled(bin64);
		((Control)installBtn).Text = (flag ? "Can't install yet" : (flag2 ? "Reinstall / Update" : "Install"));
		((Control)installBtn).Enabled = !flag && !busy;
		((Control)uninstallLink).Visible = bin64 != null && (flag2 || File.Exists(Path.Combine(bin64, "FrameWarpInstaller.manifest.txt")));
		bool flag3 = Extras.Dlss5Installed(bin64);
		((Control)dlssLink).Visible = bin64 != null && !flag3 && Extras.DisabledLoader(bin64) == null && Extras.IsRtx50(Installer.Gpu);
		((Control)shareLink).Visible = flag3;
		bool rtIn = RayTracing.Installed(bin64);
		((Control)rtLink).Visible = false;  // ray tracing is out for now; Reinstall removes an earlier copy
		((Control)rtRemoveLink).Visible = rtIn;
		((Control)finalsLink).Visible = !flag2;
		statusText = (flag ? "Fix the red items above, then reopen this app or change the game folder." : (flag2 ? InstalledText() : "Takes about a minute. You'll scan one QR code with the Steam app."));
		Layout_();
		((Control)card).Invalidate();
		((Control)this).Invalidate();
	}

	private string InstalledText()
	{
		string have = V3.InstalledVersion(bin64);
		if (have == V3.AppVersion) return "Version " + have + " is installed. Reinstall repairs every part.";
		return "Installed now: " + (have ?? "an older version") + ". Click Reinstall / Update to install " + V3.AppVersion + ".";
	}

	private void PickFolder()
	{
		if (busy)
		{
			return;
		}
		OpenFileDialog val = new OpenFileDialog
		{
			Filter = "BeamNG.drive|BeamNG.drive.exe;BeamNG.drive.x64.exe",
			Title = "Select BeamNG.drive.exe (in the game's folder)"
		};
		try
		{
			if ((int)((CommonDialog)val).ShowDialog((IWin32Window)(object)this) == 1)
			{
				string text = Installer.NormalizeGamePath(((FileDialog)val).FileName);
				if (text == null)
				{
					MessageBox.Show((IWin32Window)(object)this, "That doesn't look like a BeamNG.drive folder.", ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
					return;
				}
				bin64 = text;
				done = false;
				Log("Game folder: " + bin64);
				RefreshChecks();
			}
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
	}

	private void OpenFinals()
	{
		try
		{
			Process.Start("steam://store/2073850");
		}
		catch
		{
			try
			{
				Process.Start("https://store.steampowered.com/app/2073850/");
			}
			catch
			{
			}
		}
	}

	private async Task Install()
	{
		if (busy || bin64 == null)
		{
			return;
		}
		SetBusy(b: true);
		cts = new CancellationTokenSource();
		try
		{
			Installer ins = new Installer(this);
			await Task.Run(() => ins.InstallAsync(bin64, cts.Token));
			done = true;
			Log("Install finished.");
		}
		catch (OperationCanceledException)
		{
			Log("Cancelled.");
			Step(-1, "Cancelled - click Install to try again.");
		}
		catch (Exception ex2)
		{
			Log("Error: " + ex2.Message);
			Step(-1, "Something went wrong - see the message.");
			MessageBox.Show((IWin32Window)(object)this, ex2.Message, ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
		}
		finally
		{
			qr = null;
			SetBusy(b: false);
			if (done)
			{
				((Control)installBtn).Text = "Close";
				((Control)installBtn).Enabled = true;
				statusText = "Installed - enjoy the drive.";
				progress = 100;
				((Control)card).Invalidate();
				((Control)this).Invalidate();
			}
		}
	}

	private async Task Uninstall()
	{
		if (busy || bin64 == null || (int)MessageBox.Show((IWin32Window)(object)this, "Remove Frame Warp, Reflex2Warp and ReShade from BeamNG?\n\nYour other mods and game settings stay as they are.", ((Control)this).Text, (MessageBoxButtons)4, (MessageBoxIcon)32) != 6)
		{
			return;
		}
		SetBusy(b: true);
		try
		{
			Installer ins = new Installer(this);
			await Task.Run(delegate
			{
				ins.Uninstall(bin64);
			});
			done = false;
			Step(-1, "Frame Warp was removed.");
		}
		catch (Exception ex)
		{
			Log("Error: " + ex.Message);
			MessageBox.Show((IWin32Window)(object)this, ex.Message, ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
		}
		finally
		{
			SetBusy(b: false);
		}
	}

	private async Task AddDlss5()
	{
		if (busy || bin64 == null)
		{
			return;
		}
		string text = Extras.FindDlss5Package();
		string text2 = null;
		if (text != null)
		{
			ConfirmDialog confirmDialog = new ConfirmDialog("Add DLSS 5", "Found Zip's DLSS 5 download:\n\n" + Path.GetFileName(text) + "\n\nInstall it now? About 500 MB is copied into BeamNG.", scale, "Install", "Pick another file", null);
			try
			{
				DialogResult val = ((Form)confirmDialog).ShowDialog((IWin32Window)(object)this);
				if ((int)val == 1)
				{
					text2 = text;
				}
				else if ((int)val != 4)
				{
					return;
				}
			}
			finally
			{
				((IDisposable)confirmDialog)?.Dispose();
			}
		}
		if (text2 == null)
		{
			ConfirmDialog confirmDialog2 = new ConfirmDialog("Add DLSS 5", "DLSS 5 is ZipNativeDLSS, a free mod by Zip for RTX 50 series cards.\n\n1.  Download it (Open download page), or get the 'ZipNativeDLSS for BeamNG' zip from a friend who saved it with this app.\n2.  Click Choose file and pick the zip. You don't need to unzip it.", scale, "Choose file", "Open download page", delegate
			{
				try
				{
					Process.Start("https://www.modland.net/beamng.drive-mods/other/beamng-drive-zips-native-dlss-5-and-framegen-2.html");
				}
				catch
				{
				}
			});
			try
			{
				if ((int)((Form)confirmDialog2).ShowDialog((IWin32Window)(object)this) != 1)
				{
					return;
				}
			}
			finally
			{
				((IDisposable)confirmDialog2)?.Dispose();
			}
			OpenFileDialog val2 = new OpenFileDialog
			{
				Title = "Pick Zip's DLSS 5 download",
				Filter = "Zip file|*.zip|All files|*.*"
			};
			try
			{
				if ((int)((CommonDialog)val2).ShowDialog((IWin32Window)(object)this) != 1)
				{
					return;
				}
				text2 = ((FileDialog)val2).FileName;
			}
			finally
			{
				((IDisposable)val2)?.Dispose();
			}
			if (!Extras.LooksLikeDlss5Package(text2))
			{
				MessageBox.Show((IWin32Window)(object)this, "That zip isn't Zip's DLSS 5 download (it should contain Game_files\\Bin64\\BeamNGNative).\n\nIf the download is a .rar or .7z, extract it first and pick the zip inside, or the folder's contents zipped.", ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
				return;
			}
		}
		SetBusy(b: true);
		try
		{
			await new Installer(this).AddDlss5Async(bin64, text2);
			Log("DLSS 5 added.");
			MessageBox.Show((IWin32Window)(object)this, "DLSS 5 is installed.\n\nIn BeamNG choose DLSS as anti-aliasing, then press F3 in game to set neural rendering and frame generation in the Frame Warp panel.", ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)64);
		}
		catch (Exception ex)
		{
			Log("Error: " + ex.Message);
			Step(-1, "DLSS 5 wasn't added - see the message.");
			MessageBox.Show((IWin32Window)(object)this, ex.Message, ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
		}
		finally
		{
			SetBusy(b: false);
		}
	}

	private async Task AddRayTracing()
	{
		if (busy || bin64 == null)
		{
			return;
		}
		ConfirmDialog confirmDialog = new ConfirmDialog("Add ray tracing (optional)", "BeamNG has no ray tracing of its own. This adds NiceGuy Lighting, a free ReShade effect that traces rays through what's on screen for bounce light and reflections, steadied by Vortigern's motion vectors.\n\nIt starts off each time you start BeamNG: turn it on in game with F3 > Ray tracing once the map has loaded. Expect 10 to 25% fewer rendered frames. About 4 MB from GitHub. Experimental.", scale, "Add it", "About the shaders", delegate
		{
			try
			{
				Process.Start("https://github.com/mj-ehsan/NiceGuy-Shaders");
			}
			catch
			{
			}
		});
		try
		{
			if ((int)((Form)confirmDialog).ShowDialog((IWin32Window)(object)this) != 1)
			{
				return;
			}
		}
		finally
		{
			((IDisposable)confirmDialog)?.Dispose();
		}
		SetBusy(b: true);
		try
		{
			await new Installer(this).AddRayTracingAsync(bin64);
			Log("Ray tracing added.");
			MessageBox.Show((IWin32Window)(object)this, "Ray tracing is installed and switched off.\n\nIn BeamNG press F3, open Ray tracing and turn it on. If the lighting looks wrong (dark sky, light on the wrong side), try the depth fixes on that tab.", ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)64);
		}
		catch (Exception ex)
		{
			Log("Error: " + ex.Message);
			Step(-1, "Ray tracing wasn't added - see the message.");
			MessageBox.Show((IWin32Window)(object)this, ex.Message, ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
		}
		finally
		{
			SetBusy(b: false);
		}
	}

	private void RemoveRayTracing()
	{
		if (busy || bin64 == null)
		{
			return;
		}
		try
		{
			new Installer(this).RemoveRayTracing(bin64);
		}
		catch (Exception ex)
		{
			Log("Error: " + ex.Message);
			MessageBox.Show((IWin32Window)(object)this, ex.Message, ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
		}
		RefreshChecks();
	}

	private async Task ShareDlss5()
	{
		if (busy || bin64 == null)
		{
			return;
		}
		SaveFileDialog f = new SaveFileDialog
		{
			Title = "Save DLSS 5 for another PC",
			FileName = "ZipNativeDLSS for BeamNG.zip",
			Filter = "Zip file|*.zip",
			InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.Desktop)
		};
		try
		{
			if ((int)((CommonDialog)f).ShowDialog((IWin32Window)(object)this) != 1)
			{
				return;
			}
			SetBusy(b: true);
			try
			{
				await Task.Run(delegate
				{
					Extras.ExportDlss5(bin64, ((FileDialog)f).FileName, delegate(int p, string t)
					{
						Step(p, t);
					});
				});
				Step(-1, "Saved - on the other PC, click Add DLSS 5 and pick this zip.");
				MessageBox.Show((IWin32Window)(object)this, "Saved " + Path.GetFileName(((FileDialog)f).FileName) + ".\n\nCopy it to the other PC (USB stick, etc.). There, open Frame Warp for BeamNG, click Add DLSS 5 and pick it.\n\nDLSS 5 is Zip's free mod - please credit him if you share it.", ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)64);
			}
			catch (Exception ex)
			{
				Log("Error: " + ex.Message);
				MessageBox.Show((IWin32Window)(object)this, ex.Message, ((Control)this).Text, (MessageBoxButtons)0, (MessageBoxIcon)48);
			}
			finally
			{
				SetBusy(b: false);
			}
		}
		finally
		{
			if (f != null)
			{
				((IDisposable)f).Dispose();
			}
		}
	}

	private void SetBusy(bool b)
	{
		busy = b;
		((Control)cancelBtn).Visible = b;
		LinkButton linkButton = folderLink;
		LinkButton linkButton2 = uninstallLink;
		LinkButton linkButton3 = dlssLink;
		((Control)rtLink).Enabled = !b;
		((Control)rtRemoveLink).Enabled = !b;
		bool flag2 = (((Control)shareLink).Enabled = !b);
		bool flag4 = (((Control)linkButton3).Enabled = flag2);
		bool enabled = (((Control)linkButton2).Enabled = flag4);
		((Control)linkButton).Enabled = enabled;
		if (b)
		{
			((Control)installBtn).Enabled = false;
			((Control)installBtn).Text = "Installing…";
		}
		else if (!done)
		{
			string text = statusText;
			RefreshChecks();
			if (text.StartsWith("Something") || text.StartsWith("Cancelled") || text.StartsWith("Frame Warp was"))
			{
				statusText = text;
			}
			progress = -1;
			((Control)this).Invalidate();
		}
	}

	public void Log(string line)
	{
		if (((Control)this).InvokeRequired)
		{
			((Control)this).BeginInvoke((Delegate)(Action)delegate
			{
				Log(line);
			});
		}
		else
		{
			((TextBoxBase)logBox).AppendText(DateTime.Now.ToString("HH:mm:ss  ") + line + Environment.NewLine);
		}
	}

	public void Step(int percent, string text)
	{
		if (((Control)this).InvokeRequired)
		{
			((Control)this).BeginInvoke((Delegate)(Action)delegate
			{
				Step(percent, text);
			});
			return;
		}
		progress = percent;
		statusText = text ?? "";
		Log(statusText);
		((Control)this).Invalidate();
	}

	public bool Confirm(string title, string message)
	{
		if (((Control)this).InvokeRequired)
		{
			return (bool)((Control)this).Invoke((Delegate)(Func<bool>)(() => Confirm(title, message)));
		}
		ConfirmDialog confirmDialog = new ConfirmDialog(title, message, scale, "Continue", "Open THE FINALS", OpenFinals);
		try
		{
			return (int)((Form)confirmDialog).ShowDialog((IWin32Window)(object)this) == 1;
		}
		finally
		{
			((IDisposable)confirmDialog)?.Dispose();
		}
	}

	public void ShowQr(bool[,] modules)
	{
		if (((Control)this).InvokeRequired)
		{
			((Control)this).BeginInvoke((Delegate)(Action)delegate
			{
				ShowQr(modules);
			});
			return;
		}
		qr = modules;
		if (modules != null)
		{
			((Form)this).Activate();
		}
		((Control)card).Invalidate();
	}

	protected override void OnFormClosing(FormClosingEventArgs e)
	{
		if (busy && (int)MessageBox.Show((IWin32Window)(object)this, "Installation is still running. Stop it and close?", ((Control)this).Text, (MessageBoxButtons)4, (MessageBoxIcon)32) != 6)
		{
			((CancelEventArgs)(object)e).Cancel = true;
			return;
		}
		cts?.Cancel();
		base.OnFormClosing(e);
	}
}
