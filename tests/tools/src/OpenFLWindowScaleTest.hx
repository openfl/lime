import hxp.Haxelib;
import hxp.Path;
import sys.io.Process;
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

	// Haxe takes a define's dashes as underscores, so -D lime-window-scale-change is lime_window_scale_change
	// to the code that reads it, as project.xml often spells defines
	public function testLimeWindowScaleChangeWithDashesFollowsTheScaleWithOlderOpenFL():Void
	{
		var project = projectWithOpenFL("9.5.2", '<haxedef name="lime-window-scale-change" />');
		Assert.isFalse(project.haxedefs.exists(DISABLE));
	}

	public function testAProjectThatKeepsTheScaleStillDoesWithNewerOpenFL():Void
	{
		var project = projectWithOpenFL("9.6.0", '<haxedef name="$DISABLE" />');
		Assert.isTrue(project.haxedefs.exists(DISABLE));
	}

	// What the tools give the compiler, from `lime display`, so a define given on the command
	// line counts as one in the project does
	public function testTheToolsDefineItForOpenFL952():Void
	{
		Assert.isTrue(displayDefinesIt("9.5.2", []));
	}

	public function testTheToolsLeaveItOutForOpenFL953():Void
	{
		Assert.isFalse(displayDefinesIt("9.5.3", []));
	}

	public function testACommandLineDefineFollowsTheScaleWithOlderOpenFL():Void
	{
		Assert.isFalse(displayDefinesIt("9.5.2", ["-Dlime_window_scale_change"]));
	}

	public function testACommandLineDefineWithDashesFollowsTheScaleWithOlderOpenFL():Void
	{
		Assert.isFalse(displayDefinesIt("9.5.2", ["-Dlime-window-scale-change"]));
	}

	private function displayDefinesIt(version:String, arguments:Array<String>):Bool
	{
		var openfl = fixture.addHaxelib("openfl", "<project />", ["haxelib.json" => '{"name": "openfl", "version": "$version"}']);
		fixture.write("project.xml", '<project>
			<meta title="Window Scale" />
			<app main="Main" file="WindowScale" path="Export" />
			<haxelib name="openfl" />
		</project>');
		fixture.write("Main.hx", "class Main {}");

		var output = runTools(["display", "html5", "--haxelib-openfl=" + openfl].concat(arguments));

		if (output.indexOf("-D tools=") == -1)
		{
			Assert.fail("the tools displayed no arguments: " + StringTools.trim(output));
		}

		return output.indexOf(DISABLE) > -1;
	}

	// As LaunchArgumentsTest runs them
	private function runTools(arguments:Array<String>):String
	{
		var program = Path.combine(LimeRepo.path(), "tests/tools/bin/tools-tests.n");
		var previousConfig = Sys.getEnv("LIME_CONFIG");
		var cwd = Sys.getCwd();

		Sys.putEnv(LaunchArgumentsTest.RUN_TOOLS, "1");
		Sys.putEnv("LIME_CONFIG", Path.combine(fixture.directory, "config.xml"));
		Sys.setCwd(LimeRepo.path());

		var output = "";

		try
		{
			var process = new Process("neko", [program, "--haxelib-lime=" + LimeRepo.path()].concat(arguments).concat([fixture.directory]));
			output = process.stdout.readAll().toString() + process.stderr.readAll().toString();
			process.exitCode();
			process.close();
		}
		catch (e:Dynamic)
		{
			output = "the tools could not be started: " + e;
		}

		Sys.setCwd(cwd);
		Environment.restore("LIME_CONFIG", previousConfig);
		Environment.restore(LaunchArgumentsTest.RUN_TOOLS, null);

		return output;
	}
}
