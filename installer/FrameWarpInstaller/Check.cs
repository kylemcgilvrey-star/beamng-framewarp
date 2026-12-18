namespace FrameWarpInstaller;

public class Check
{
	public string Name;

	public string Detail;

	public CheckState State;

	public Check(string name, CheckState state, string detail)
	{
		Name = name;
		State = state;
		Detail = detail;
	}
}
