import lime.tools.HXProject;
import lime.tools.Platform;
import utest.Assert;
import utest.Test;
import utils.BuildEnvironment;

/**
	The warning native builds give about the hxcpp haxelib, from the 8.4.0 changelog:

	`lime build` and `lime test` warn when `-lib hxcpp` is not libhxcpp (its haxelib.json is
	named "libhxcpp") where that is a setup mistake: Lime is a git checkout, which is built
	and tested with libhxcpp, or libhxcpp is installed but `haxelib run libhxcpp setup` has
	not pointed hxcpp at it.
**/
class BuildEnvironmentTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// `lime build` and `lime test` check the hxcpp haxelib through BuildEnvironment.checkHxcpp(), which the
	// other tests here don't run, as they give getHxcppWarning its paths themselves (#2698). The tools run
	// as a process, given an hxcpp that isn't libhxcpp with --haxelib-hxcpp. Lime is a git checkout here,
	// so the warning is given whether or not libhxcpp is installed.
	public function testABuildWithAnHxcppThatIsNotLibhxcppWarns():Void
	{
		var hxcpp = writeHxcppProject("hxcpp");

		for (command in ["build", "test"])
		{
			var printed = fixture.runTools([command, hostTarget(), "-cpp", "-dryrun", "-nolaunch", "--haxelib-hxcpp=" + hxcpp]);
			Assert.isTrue(printed.indexOf("The hxcpp haxelib is hxcpp 4.3.2") > -1, "lime " + command + " didn't warn about the hxcpp haxelib: " + printed);
		}

		// An update builds nothing with hxcpp
		var printed = fixture.runTools(["update", hostTarget(), "-cpp", "-dryrun", "--haxelib-hxcpp=" + hxcpp]);
		Assert.isTrue(printed.indexOf("The hxcpp haxelib is") == -1, "lime update warned about the hxcpp haxelib: " + printed);
	}

	public function testABuildWithLibhxcppDoesNotWarn():Void
	{
		var hxcpp = writeHxcppProject("libhxcpp");

		var printed = fixture.runTools(["build", hostTarget(), "-cpp", "-dryrun", "--haxelib-hxcpp=" + hxcpp]);
		Assert.isTrue(printed.indexOf("The hxcpp haxelib is") == -1, "lime build warned about libhxcpp: " + printed);
	}

	// An hxcpp haxelib named `name` in its haxelib.json, and a project that builds with it, for runTools()
	private function writeHxcppProject(name:String):String
	{
		var hxcpp = fixture.addHaxelib("toolstest-" + name, "<project />", [
			"haxelib.json" => '{"name": "$name", "version": "4.3.2"}'
		]);

		fixture.write("Main.hx", "class Main {}");
		fixture.write("project.xml", '<project>
			<app main="Main" file="MyApplication" path="Export" />
			<haxelib name="lime" />
		</project>');

		return hxcpp;
	}

	public function testAHaxeOlderThanTheMinimumIsAnError():Void
	{
		for (version in ["3.4.7", "4.0.5", "4.2.5", "4.3.6", "4.3"])
		{
			var error = BuildEnvironment.getHaxeError(version);
			Assert.isTrue(error != null && error.indexOf("requires Haxe 4.3.7 or later, and this is Haxe " + version) > -1, version + ": " + error);
		}

		// A build from a branch may say more than its version, or none at all
		for (version in ["4.3.7", "4.3.7+e0b355c", "4.3.8", "4.4.0", "5.0.0-preview.1", "10.0.0", "nightly", "", null])
		{
			Assert.isNull(BuildEnvironment.getHaxeError(version), version);
		}
	}

	public function testAnHxcppOlderThanTheMinimumIsAnError():Void
	{
		for (version in ["3.4.188", "4.0.64", "4.2.1"])
		{
			var error = BuildEnvironment.getHxcppError(addHaxelib("hxcpp-" + StringTools.replace(version, ".", "-"), "hxcpp", version));
			Assert.isTrue(error != null && error.indexOf("requires libhxcpp, or hxcpp 4.3.0 or later") > -1, version + ": " + error);
		}

		Assert.isNull(BuildEnvironment.getHxcppError(addHaxelib("hxcpp-new", "hxcpp", "4.3.2")));
		Assert.isNull(BuildEnvironment.getHxcppError(addHaxelib("libhxcpp-any", "libhxcpp", "1.0.0")));
		Assert.isNull(BuildEnvironment.getHxcppError(null));
		Assert.isNull(BuildEnvironment.getHxcppError(""));
	}

	// The desktop target of the host the tests run on, which builds C++ there
	private static function hostTarget():String
	{
		return switch (hxp.System.hostPlatform)
		{
			case WINDOWS: "windows";
			case MAC: "mac";
			default: "linux";
		}
	}

	public function testLibHxcppIsNotWarnedAbout():Void
	{
		var hxcpp = addHaxelib("libhxcpp", "libhxcpp", "6.0.0");

		Assert.isNull(BuildEnvironment.getHxcppWarning(hxcpp, true, hxcpp));
		Assert.isNull(BuildEnvironment.getHxcppWarning(hxcpp, true, null));
	}

	public function testStockHxcppBesideLibHxcppSaysToRunItsSetup():Void
	{
		var hxcpp = addHaxelib("hxcpp", "hxcpp", "4.3.2");
		var libhxcpp = addHaxelib("libhxcpp", "libhxcpp", "6.0.0");

		var message = BuildEnvironment.getHxcppWarning(hxcpp, false, libhxcpp);
		Assert.notNull(message);
		Assert.stringContains("hxcpp 4.3.2", message);
		Assert.stringContains(fixture.directory + "/haxelib/hxcpp", message);
		Assert.stringContains("haxelib run libhxcpp setup", message);
	}

	public function testStockHxcppWithLimeFromGitSaysToInstallLibHxcpp():Void
	{
		var hxcpp = addHaxelib("hxcpp", "hxcpp", "4.3.2");

		var message = BuildEnvironment.getHxcppWarning(hxcpp, true, "");
		Assert.notNull(message);
		Assert.stringContains("hxcpp 4.3.2", message);
		Assert.stringContains("haxelib git libhxcpp https://github.com/openfl/libhxcpp", message);
		Assert.stringContains("haxelib run libhxcpp setup", message);
	}

	// A Lime release with stock hxcpp, and no libhxcpp, is a setup Lime still builds with
	public function testStockHxcppWithLimeReleaseAndNoLibHxcppIsNotWarnedAbout():Void
	{
		var hxcpp = addHaxelib("hxcpp", "hxcpp", "4.3.2");

		Assert.isNull(BuildEnvironment.getHxcppWarning(hxcpp, false, null));
		Assert.isNull(BuildEnvironment.getHxcppWarning(hxcpp, false, ""));
	}

	// An hxcpp checkout of the developer's own, set with haxelib dev
	public function testHxcppCheckoutIsWarnedAboutWithLimeFromGit():Void
	{
		var hxcpp = addHaxelib("hxcpp", "hxcpp", "4.3.150");

		Assert.notNull(BuildEnvironment.getHxcppWarning(hxcpp, true, null));
	}

	public function testHaxelibNameIsReadFromHaxelibJson():Void
	{
		Assert.equals("libhxcpp", BuildEnvironment.getHaxelibName(addHaxelib("hxcpp", "libhxcpp", "6.0.0")));
		Assert.equals("6.0.0", BuildEnvironment.getHaxelibVersion(fixture.directory + "/haxelib/hxcpp"));
		Assert.isNull(BuildEnvironment.getHaxelibName(fixture.directory + "/missing"));
	}

	public function testCppBuildsUseHxcpp():Void
	{
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(WINDOWS)));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(MAC, ["cpp" => ""])));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(LINUX)));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(ANDROID)));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(IOS)));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(TVOS)));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(WEB_ASSEMBLY)));
	}

	public function testOtherBuildsDoNotUseHxcpp():Void
	{
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(WINDOWS, ["neko" => ""])));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(WINDOWS, ["hl" => ""])));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(LINUX, ["hl" => "", "hlc" => ""])));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(MAC, ["java" => ""])));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(HTML5)));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(FLASH)));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(AIR)));
	}

	// The native libraries for Neko and HashLink are compiled with hxcpp
	public function testRebuildsForNekoAndHashLinkUseHxcpp():Void
	{
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(WINDOWS, ["neko" => ""]), true));
		Assert.isTrue(BuildEnvironment.usesHxcpp(project(LINUX, ["hl" => ""]), true));
		Assert.isFalse(BuildEnvironment.usesHxcpp(project(HTML5), true));
	}

	private function addHaxelib(folder:String, name:String, version:String):String
	{
		fixture.write("haxelib/" + folder + "/haxelib.json", '{"name": "$name", "version": "$version"}');
		return fixture.directory + "/haxelib/" + folder;
	}

	private function project(target:Platform, targetFlags:Map<String, String> = null):HXProject
	{
		fixture.target = target;
		fixture.targetFlags = (targetFlags != null ? targetFlags : new Map());
		fixture.prepare();

		var project = new HXProject();
		project.target = target;
		project.targetFlags = fixture.targetFlags;
		return project;
	}
}
