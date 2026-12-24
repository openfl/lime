import hxp.Haxelib;
import hxp.Log;
import hxp.Path;
import hxp.System;
import lime.tools.CPPHelper;
import lime.tools.HXProject;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What hxcpp is told when the tools build the C++ that Haxe generated, with `CPPHelper.compile()`, and a
	library's native project, with `CPPHelper.rebuildSingle()`: its build file, defines and flags on
	`haxelib run hxcpp`, and the variables it reads from its environment
	(https://github.com/HaxeFoundation/hxcpp/blob/master/docs/build_xml/Defines.md). A stand-in for haxelib
	writes them down.

	Haxe writes the defines of a build to Options.txt beside the C++, so hxcpp reads them from there, and
	is given the project's only where that file is missing.
**/
class HxcppCommandTest extends Test
{
	private static var VARIABLES = ["HAXELIB_PATH", "HXCPP_COMPILE_THREADS", "HXCPP_EXIT_ON_ERROR", "HXCPP_NO_COLOR"];

	private var fixture:Fixture;
	private var standIn:StandIn;

	// What the tests change, which they put back
	private var enableColor:Bool;
	private var environment:Map<String, Null<String>>;
	private var repositoryPath:String;
	private var verbose:Bool;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("obj/Build.xml", "<xml />");

		environment = [for (name in VARIABLES) name => Sys.getEnv(name)];
		repositoryPath = @:privateAccess Haxelib.repositoryPath;
		enableColor = Log.enableColor;
		verbose = Log.verbose;

		// haxelib isn't asked where its repository is
		@:privateAccess Haxelib.repositoryPath = "";
		Log.enableColor = true;
		Log.verbose = false;
		for (name in VARIABLES) if (name != "HAXELIB_PATH") Environment.restore(name, null);

		standIn = new StandIn(fixture);
		standIn.installHaxelib();
	}

	public function teardown():Void
	{
		standIn.dispose();
		for (name in environment.keys()) if (name != "HAXELIB_PATH" || environment.get(name) != null) Environment.restore(name, environment.get(name));
		@:privateAccess Haxelib.repositoryPath = repositoryPath;
		Log.enableColor = enableColor;
		Log.verbose = verbose;
		fixture.dispose();
	}

	public function testHxcppRunsInTheBuildFolderWithItsBuildFile():Void
	{
		var run = compile(project());

		Fixture.assertSame(["run", "hxcpp", "Build.xml"], run.args.slice(0, 3));
		Assert.isTrue(StringTools.endsWith(run.directory, Path.withoutDirectory(fixture.directory) + "/obj"), "ran in " + run.directory);

		CPPHelper.compile(project(), folder(), null, "BuildMain.xml");
		Assert.equals("BuildMain.xml", standIn.runs()[1].args[2]);
	}

	// <config:cpp buildLibrary="..." />
	public function testAnotherHxcppRunsWhenTheProjectNamesOne():Void
	{
		var run = compile(fixture.parse('<project><config:cpp buildLibrary="libhxcpp" /></project>'));

		Fixture.assertSame(["run", "libhxcpp", "Build.xml"], run.args.slice(0, 3));
	}

	// <config:cpp requireBuild="false" /> leaves the C++ for something else to build
	public function testNothingRunsWhenTheBuildIsNotRequired():Void
	{
		var project = project();
		project.config.set("cpp.requireBuild", false);

		CPPHelper.compile(project, folder());
		Assert.equals(0, standIn.runs().length);
	}

	public function testTheDefinesOfTheBuildAreReadFromOptionsTxt():Void
	{
		fixture.write("obj/Options.txt", "-Dfrom_haxe=1");
		var run = compile(project(["from_project" => ""]), ["-DHXCPP_M64"]);

		var path = StandIn.StandInRun.valueAfter(run.args, "-options");
		Assert.notNull(path, "hxcpp was not told of Options.txt: " + run.args);
		if (path != null)
		{
			Assert.isTrue(Path.isAbsolute(path), "hxcpp runs in the build folder, and was given " + path);
			Assert.isTrue(FileSystem.exists(path) && File.getContent(path) == "-Dfrom_haxe=1", path);
		}

		Assert.isFalse(run.has("-Dfrom_project"), "the defines were given as well as Options.txt");
		Assert.isTrue(run.has("-DHXCPP_M64"), "the flags of the target were lost");
	}

	public function testTheProjectsDefinesAreGivenWithoutOptionsTxt():Void
	{
		var run = compile(project(["bare" => "", "unset" => null, "valued" => "2"]), ["-DHXCPP_M64"]);

		Assert.isFalse(run.has("-options"));
		Assert.isTrue(run.has("-Dbare"), Std.string(run.args));
		Assert.isTrue(run.has("-Dunset"), Std.string(run.args));
		Assert.isTrue(run.has("-Dvalued=2"), Std.string(run.args));
		Assert.isTrue(run.has("-DHXCPP_M64"), Std.string(run.args));
	}

	public function testADebugBuildIsADebugBuildOfHxcpp():Void
	{
		var debug = project();
		debug.debug = true;

		Assert.isTrue(compile(debug).has("-debug"));
		Assert.isFalse(compile(project()).has("-debug"));
	}

	public function testAVerboseBuildIsVerboseInHxcpp():Void
	{
		Assert.isFalse(compile(project()).has("-verbose"));

		Log.verbose = true;
		Assert.isTrue(compile(project()).has("-verbose"));
	}

	// hxcpp asks only whether HXCPP_NO_COLOR is set, and an empty value removes a variable on Windows
	public function testNoColorReachesHxcpp():Void
	{
		Assert.isNull(set(compile(project()), "HXCPP_NO_COLOR"), "hxcpp was told to leave color out of a build with color");

		Log.enableColor = false;
		Assert.notNull(compile(project()).variable("HXCPP_NO_COLOR"), "-nocolor did not reach hxcpp");
	}

	public function testNoColorReachesTheRebuildOfALibrary():Void
	{
		Assert.isNull(set(rebuild(), "HXCPP_NO_COLOR"), "hxcpp was told to leave color out of a rebuild with color");

		Log.enableColor = false;
		Assert.notNull(rebuild().variable("HXCPP_NO_COLOR"), "-nocolor did not reach hxcpp");
	}

	// Windows is left one processor, so it can still be used during a build. A number of threads set in
	// the environment or the project is the user's
	public function testABuildOnWindowsLeavesAProcessorFree():Void
	{
		var threads = set(compile(project()), "HXCPP_COMPILE_THREADS");

		if (System.hostPlatform == WINDOWS)
		{
			Assert.equals(Std.string(System.processorCores > 1 ? System.processorCores - 1 : 1), threads);
		}
		else
		{
			Assert.isNull(threads, "hxcpp was told to use " + threads + " threads");
		}
	}

	public function testAChosenNumberOfThreadsIsKept():Void
	{
		Sys.putEnv("HXCPP_COMPILE_THREADS", "3");
		var project = project();
		project.environment.set("HXCPP_COMPILE_THREADS", "3");

		Assert.equals("3", compile(project).variable("HXCPP_COMPILE_THREADS"));
	}

	private function compile(project:HXProject, flags:Array<String> = null):StandIn.StandInRun
	{
		var before = standIn.runs().length;
		CPPHelper.compile(project, folder(), flags);
		return latest(before);
	}

	private function rebuild():StandIn.StandInRun
	{
		var before = standIn.runs().length;
		CPPHelper.rebuildSingle(project(), [], folder());
		return latest(before);
	}

	private function latest(before:Int):StandIn.StandInRun
	{
		var runs = standIn.runs();
		if (runs.length != before + 1) throw "hxcpp ran " + (runs.length - before) + " times";
		return runs[before];
	}

	private function folder():String
	{
		return Path.combine(fixture.directory, "obj");
	}

	private function project(haxedefs:Map<String, String> = null):HXProject
	{
		var project:HXProject = fixture.parse("<project />");
		if (haxedefs != null) for (name in haxedefs.keys()) project.haxedefs.set(name, haxedefs.get(name));
		return project;
	}

	// Neko before 2.4 can't remove a variable, which is then empty
	private static function set(run:StandIn.StandInRun, name:String):Null<String>
	{
		var value = run.variable(name);
		return value == "" ? null : value;
	}
}
