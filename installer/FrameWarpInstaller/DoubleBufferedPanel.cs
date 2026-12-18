using System.Windows.Forms;

namespace FrameWarpInstaller;

internal class DoubleBufferedPanel : Panel
{
	public DoubleBufferedPanel()
	{
		this.SetStyle((ControlStyles)139282, true);
	}
}
