using System;
using System.Drawing;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace FrameWarpInstaller;

internal class ConfirmDialog : Form
{
	private readonly string title;

	private readonly string message;

	private readonly float scale;

	[DllImport("dwmapi.dll")]
	private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);

	private int S(float v)
	{
		return (int)Math.Round(v * scale);
	}

	public ConfirmDialog(string title, string message, float scale, string okText, string extraText, Action extra)
	{
		ConfirmDialog confirmDialog = this;
		this.title = title;
		this.message = message;
		this.scale = scale;
		((ContainerControl)this).AutoScaleMode = (AutoScaleMode)0;
		this.SetStyle((ControlStyles)139266, true);
		((Control)this).Text = "Frame Warp for BeamNG";
		((Form)this).FormBorderStyle = (FormBorderStyle)3;
		bool maximizeBox = (((Form)this).MinimizeBox = false);
		((Form)this).MaximizeBox = maximizeBox;
		((Form)this).ShowInTaskbar = false;
		((Form)this).StartPosition = (FormStartPosition)4;
		((Control)this).BackColor = Theme.Card;
		((Control)this).ForeColor = Theme.Text;
		((Form)this).ClientSize = new Size(S(500f), S(300f));
		FlatButton obj = new FlatButton
		{
			Primary = true
		};
		((Control)obj).Text = okText;
		((Control)obj).Font = new Font("Segoe UI Semibold", 10f);
		((Control)obj).Bounds = new Rectangle(((Form)this).ClientSize.Width - S(148f), ((Form)this).ClientSize.Height - S(58f), S(124f), S(38f));
		FlatButton flatButton = obj;
		FlatButton flatButton2 = new FlatButton();
		((Control)flatButton2).Text = "Cancel";
		((Control)flatButton2).Font = new Font("Segoe UI", 9.75f);
		((Control)flatButton2).Bounds = new Rectangle(((Control)flatButton).Left - S(104f), ((Control)flatButton).Top, S(94f), S(38f));
		FlatButton flatButton3 = flatButton2;
		FlatButton flatButton4 = new FlatButton();
		((Control)flatButton4).Text = extraText;
		((Control)flatButton4).Font = new Font("Segoe UI", 9.75f);
		((Control)flatButton4).Bounds = new Rectangle(S(24f), ((Control)flatButton).Top, S(160f), S(38f));
		FlatButton flatButton5 = flatButton4;
		((Control)flatButton).Click += delegate
		{
			((Form)confirmDialog).DialogResult = (DialogResult)1;
			((Form)confirmDialog).Close();
		};
		((Control)flatButton3).Click += delegate
		{
			((Form)confirmDialog).DialogResult = (DialogResult)2;
			((Form)confirmDialog).Close();
		};
		((Control)flatButton5).Click += delegate
		{
			if (extra != null)
			{
				extra();
			}
			else
			{
				((Form)confirmDialog).DialogResult = (DialogResult)4;
				((Form)confirmDialog).Close();
			}
		};
		((Control)this).Controls.AddRange((Control[])(object)new Control[3] { flatButton, flatButton3, flatButton5 });
		((Form)this).AcceptButton = null;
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
	}

	protected override void OnPaint(PaintEventArgs e)
	{
		Graphics graphics = e.Graphics;
		graphics.TextRenderingHint = (TextRenderingHint)5;
		Font val = new Font("Segoe UI Semibold", 13f);
		try
		{
			TextRenderer.DrawText((IDeviceContext)(object)graphics, title, val, new Point(S(24f), S(20f)), Theme.Text);
		}
		finally
		{
			((IDisposable)val)?.Dispose();
		}
		Font val2 = new Font("Segoe UI", 9.75f);
		try
		{
			TextRenderer.DrawText((IDeviceContext)(object)graphics, message, val2, new Rectangle(S(24f), S(60f), ((Form)this).ClientSize.Width - S(48f), ((Form)this).ClientSize.Height - S(130f)), Theme.Muted, (TextFormatFlags)16);
		}
		finally
		{
			((IDisposable)val2)?.Dispose();
		}
	}
}
