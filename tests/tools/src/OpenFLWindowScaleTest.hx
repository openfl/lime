import hxp.Haxelib;
import lime.tools.HXProject;
import lime.tools.ProjectHelper;
import utest.Assert;
import utest.Test;

/**
	OpenFL 9.5.2 and earlier read a window's scale once, when the stage makes its renderer,
	so a window that follows a change of the display's scale is drawn at the old one. The
	tools keep each window's scale as it was created for them, with
	`lime_disable_window_scale_change`, unless the project defines `lime_window_scale_change`.
**/
class OpenFLWindowScaleTest extends Test
{
	private static inline var DISABLE = "lime_disable_window_scale_change";

	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		@:privateAccess Haxelib.versions.remove("openfl");
	}

	public function teardown():Void
	{
		@:privateAccess Haxelib.versions.remove("openfl");
		fixture.dispose();
	}

	private function projectWithOpenFL(version:String, defines:String = ""):HXProject
	{
		fixture.addHaxelib("openfl", "<project />", ["haxelib.json" => '{"name": "openfl", "version": "$version"}']);

		var project = fixture.parse('<project>
			$defines
			<haxelib name="openfl" />
		</project>');

		ProjectHelper.keepWindowScaleForOlderOpenFL(project);
		return project;
	}

	public function testOpenFL952KeepsTheScale():Void
	{
		var project = projectWithOpenFL("9.5.2");
		Assert.isTrue(project.haxedefs.exists(DISABLE));
	}

	public function testOpenFL950KeepsTheScale():Void
	{
		var project = projectWithOpenFL("9.5.0");
		Assert.isTrue(project.haxedefs.exists(DISABLE));
	}

	public function testOpenFL953FollowsTheScale():Void
	{
		var project = projectWithOpenFL("9.5.3");
		Assert.isFalse(project.haxedefs.exists(DISABLE));
	}

	public function testOpenFL960FollowsTheScale():Void
	{
		var project = projectWithOpenFL("9.6.0");
		Assert.isFalse(project.haxedefs.exists(DISABLE));
	}

	public function testAProjectWithoutOpenFLFollowsTheScale():Void
	{
		var project = fixture.parse("<project />");
		ProjectHelper.keepWindowScaleForOlderOpenFL(project);
		Assert.isFalse(project.haxedefs.exists(DISABLE));
	}

	public function testLimeWindowScaleChangeFollowsTheScaleWithOlderOpenFL():Void
	{
		var project = projectWithOpenFL("9.5.2", '<haxedef name="lime_window_scale_change" />');
		Assert.isFalse(project.haxedefs.exists(DISABLE));
	}

	public function testAProjectThatKeepsTheScaleStillDoesWithNewerOpenFL():Void
	{
		var project = projectWithOpenFL("9.6.0", '<haxedef name="$DISABLE" />');
		Assert.isTrue(project.haxedefs.exists(DISABLE));
	}
}
