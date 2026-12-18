using System;
using System.Threading;
using System.Windows.Forms;

namespace FrameWarpInstaller;

internal static class Program
{
	[STAThread]
	private static void Main()
	{
		Application.EnableVisualStyles();
		Application.SetCompatibleTextRenderingDefault(false);
		Application.ThreadException += delegate(object s, ThreadExceptionEventArgs e)
		{
			MessageBox.Show(e.Exception.Message, "Frame Warp for BeamNG", (MessageBoxButtons)0, (MessageBoxIcon)16);
		};
		Application.Run((Form)(object)new MainForm());
	}
}
