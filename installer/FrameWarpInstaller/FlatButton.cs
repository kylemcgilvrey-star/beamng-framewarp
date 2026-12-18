using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Windows.Forms;

namespace FrameWarpInstaller;

internal class FlatButton : Control
{
	public bool Primary;

	private bool hover;

	private bool down;

	public FlatButton()
	{
		this.SetStyle((ControlStyles)141330, true);
		((Control)this).Cursor = Cursors.Hand;
		((Control)this).BackColor = Color.Transparent;
	}

	protected override void OnMouseEnter(EventArgs e)
	{
		hover = true;
		((Control)this).Invalidate();
		base.OnMouseEnter(e);
	}

	protected override void OnMouseLeave(EventArgs e)
	{
		hover = (down = false);
		((Control)this).Invalidate();
		base.OnMouseLeave(e);
	}

	protected override void OnMouseDown(MouseEventArgs e)
	{
		down = true;
		((Control)this).Invalidate();
		base.OnMouseDown(e);
	}

	protected override void OnMouseUp(MouseEventArgs e)
	{
		down = false;
		((Control)this).Invalidate();
		base.OnMouseUp(e);
	}

	protected override void OnEnabledChanged(EventArgs e)
	{
		((Control)this).Cursor = (((Control)this).Enabled ? Cursors.Hand : Cursors.Default);
		((Control)this).Invalidate();
		base.OnEnabledChanged(e);
	}

	protected override void OnTextChanged(EventArgs e)
	{
		((Control)this).Invalidate();
		base.OnTextChanged(e);
	}

	protected override void OnPaint(PaintEventArgs e)
	{
		Graphics graphics = e.Graphics;
		graphics.SmoothingMode = (SmoothingMode)4;
		graphics.TextRenderingHint = (TextRenderingHint)5;
		RectangleF r = new RectangleF(0.5f, 0.5f, (float)((Control)this).Width - 1.5f, (float)((Control)this).Height - 1.5f);
		Color color;
		Color color2;
		Color color3;
		if (Primary)
		{
			color = ((!((Control)this).Enabled) ? Color.FromArgb(52, 64, 34) : (down ? Color.FromArgb(100, 160, 0) : (hover ? Theme.AccentHover : Theme.Accent)));
			color2 = (((Control)this).Enabled ? Color.FromArgb(12, 16, 6) : Color.FromArgb(120, 130, 110));
			color3 = color;
		}
		else
		{
			color = ((!((Control)this).Enabled) ? Theme.Card : (hover ? Color.FromArgb(34, 38, 46) : Theme.Card));
			color2 = (((Control)this).Enabled ? Theme.Text : Theme.Muted);
			color3 = ((hover && ((Control)this).Enabled) ? Color.FromArgb(70, 76, 88) : Theme.Border);
		}
		GraphicsPath val = Theme.Round(r, (float)((Control)this).Height * 0.22f);
		try
		{
			SolidBrush val2 = new SolidBrush(color);
			try
			{
				Pen val3 = new Pen(color3);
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
		TextRenderer.DrawText((IDeviceContext)(object)graphics, ((Control)this).Text, ((Control)this).Font, ((Control)this).ClientRectangle, color2, (TextFormatFlags)32773);
	}
}
