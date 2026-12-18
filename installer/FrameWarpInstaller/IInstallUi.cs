namespace FrameWarpInstaller;

public interface IInstallUi
{
	void Log(string line);

	void Step(int percent, string text);

	bool Confirm(string title, string message);

	void ShowQr(bool[,] modules);
}
