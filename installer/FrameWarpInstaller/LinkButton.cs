using System.Drawing;
using System.Windows.Forms;

namespace FrameWarpInstaller;

internal class LinkButton : Label
{
	public LinkButton()
	{
		((Control)this).AutoSize = true;
		((Control)this).Cursor = Cursors.Hand;
		((Control)this).ForeColor = Theme.Muted;
		((Control)this).BackColor = Color.Transparent;
		((Control)this).MouseEnter += delegate
		{
			if (((Control)this).Enabled)
			{
				((Control)this).ForeColor = Theme.Text;
			}
		};
		((Control)this).MouseLeave += delegate
		{
			((Control)this).ForeColor = Theme.Muted;
		};
	}
}
