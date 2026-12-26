import haxe.Json;
import hxp.HostPlatform;
import hxp.Path;
import hxp.System;
import lime.tools.HXProject;
import lime.tools.Platform;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the `zest` target asks of the `zest` command: a script compiled against the Zest SDK of the
	project's profile, from the project's sources and the libraries the host doesn't hold, a `.zest` file
	with its descriptor and assets, and a run on the host.

	The zest library here is one the test writes, with SDKs that hold no more than the two files the tools
	read, and `ZestCommand` in place of its command, so no host is needed. The host platform is set as hxp
	detects it, as the target runs on Windows, so these run the same on any host.
**/
class ZestTargetTest extends Test
{
	private static inline var PROJECT_START = '<project>
		<meta title="Zest Target" package="com.example.zest" version="1.2.3" company="Example" />
		<app main="Main" file="ZestTarget" path="Export" />
		<window width="640" height="480" fps="30" background="#102030" />
		<source path="Source" />';

	private var fixture:Fixture;
	private var host:HostPlatform;
	private var output:PlatformFixture;
	private var zest:String;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = WINDOWS;
		fixture.targetFlags.set("zest", "");
		fixture.write("Source/Main.hx", "class Main {}");
		fixture.addHaxelib("held", '<project><haxeflag name="--macro" value="held.Macro.run()" /></project>');

		zest = fixture.addHaxelib("zest", "<project />");
		addSDK("lime", "Windows64", "windows");
		System.mkdir(Path.combine(zest, "bin/Windows64"));
		bootZestCommand(Path.combine(zest, "bin/Windows64"));

		output = new PlatformFixture(fixture);
		host = @:privateAccess System._hostPlatform;
		@:privateAccess System._hostPlatform = WINDOWS;
	}

	public function teardown():Void
	{
		@:privateAccess System._hostPlatform = host;
		fixture.dispose();
	}

	// A script takes the place of a C++ build's code, so what a project gives a C++ build it gives this one
	public function testTheProjectIsReadAsACppBuildOfThePlatform():Void
	{
		for (target in [WINDOWS, LINUX, MAC])
		{
			fixture.target = target;
			var project:HXProject = fixture.parse('<project>
				<haxedef name="for-cpp" if="cpp" />
				<haxedef name="for-neko" if="neko" />
			</project>');

			Assert.isTrue(project.haxedefs.exists("for-cpp"), target + ": if=\"cpp\"");
			Assert.equals("cpp", project.defines.get("targetType"), target + ": targetType");
			Assert.isFalse(project.haxedefs.exists("for-neko"), target + ": if=\"neko\"");
			Assert.isTrue(project.defines.exists(Std.string(target)), target + ": its own name");
			Assert.equals(Std.string(target), project.defines.get("host"), target + ": the host");
		}
	}

	public function testTestMakesOneFileForThisPlatformAndRunsIt():Void
	{
		addSDK("lime", "Linux64", "linux");
		var commands = run("test", PROJECT_START + '<haxelib name="held" /><haxedef name="mine" value="1" /><haxedef name="named" value="text" /></project>');

		Fixture.assertSame(["build", "pack", "run"], [for (command in commands) command[0]]);
		if (commands.length != 3) return;

		Fixture.assertSame([
			"build", "--sdk", "zest/hosts/lime/Windows64/sdk", "--main", "Main", "--out", "Export/zest/obj/script.cppia", "--cp", "Source", "-D", "mine=1", "-D",
			"named=text"
		], commands[0]);
		Fixture.assertSame([
			"pack", "--sdk", "zest/hosts/lime/Windows64/sdk", "--descriptor", "Export/zest/obj/app.json", "--script", "Export/zest/obj/script.cppia", "--out",
			"Export/zest/bin/ZestTarget.zest", "--project", "project.xml"
		], commands[1]);
		Fixture.assertSame(["run", "--sdk", "zest/hosts/lime/Windows64/sdk", "--release", "Export/zest/bin/ZestTarget.zest"], commands[2]);
	}

	public function testADebugBuildIsCompiledWithDebugAndRunOnTheDebugHost():Void
	{
		fixture.debug = true;
		var commands = run("test", PROJECT_START + "</project>");

		Assert.equals("--debug", commands[0][commands[0].length - 1]);
		Fixture.assertSame(["run", "--sdk", "zest/hosts/lime/Windows64/sdk", "Export/zest/bin/ZestTarget.zest"], commands[2]);
	}

	// The first -- ends the command's own options and the second the host's, so neither reads the application's
	public function testArgumentsGoToTheApplicationAfterTwoSeparators():Void
	{
		var commands = run("run", PROJECT_START + "</project>", ["--release", "two"]);

		Assert.equals(1, commands.length);
		Fixture.assertSame(["Export/zest/bin/ZestTarget.zest", "--", "--", "--release", "two"], commands[0].slice(4));
	}

	public function testTheDescriptorIsTheProjects():Void
	{
		run("test", PROJECT_START + "</project>");
		var descriptor:Dynamic = Json.parse(output.read("obj/app.json"));

		Assert.equals("com.example.zest", descriptor.id);
		Assert.equals("Zest Target", descriptor.name);
		Assert.equals("1.2.3", descriptor.version);
		Assert.equals("lime", descriptor.entry.type);
		Assert.equals("Main", descriptor.entry.main);
		Assert.equals(640, descriptor.window.width);
		Assert.equals(480, descriptor.window.height);
		Assert.equals(30, descriptor.window.fps);
		Assert.equals("#102030", descriptor.window.background);
	}

	public function testAProjectThatNamesOpenFLRunsOnItsHost():Void
	{
		addSDK("openfl", "Windows64", "windows", ["held", "openfl"]);
		fixture.addHaxelib("openfl", "<project />");
		var commands = run("test", PROJECT_START + '<haxelib name="openfl" /></project>');

		for (command in commands)
		{
			Assert.equals("zest/hosts/openfl/Windows64/sdk", command[command.indexOf("--sdk") + 1], command[0]);
		}
		Assert.equals("openfl", Json.parse(output.read("obj/app.json")).entry.type);
	}

	// Lime's tools build every other target with what `haxelib path` lists, a library's own dependencies among it
	public function testALibraryIsCompiledInWithTheLibrariesItDependsOn():Void
	{
		addLibrary("outer", '{"inner": "", "held": ""}', "-D outer_flag\n--macro outer.Macro.run()\n");
		addLibrary("inner", "{}", "# a comment\n-D inner_value=5\n");
		var commands = run("test", PROJECT_START + '<haxelib name="held" /><haxelib name="outer" /></project>', [], false);
		var build = commands[0];

		Fixture.assertSame(["Source", "haxelib/outer/src", "haxelib/inner/src"], given(build, "--cp"));
		Fixture.assertSame(["inner=2.0.0", "inner_value=5", "outer=2.0.0", "outer_flag"], given(build, "-D"));
		Assert.isTrue(PlatformFixture.warned("--macro outer.Macro.run() of outer"), "what outer asks of the compiler is left out, and nothing says so");
	}

	// The zest command takes class paths and defines, so what else a project gives the compiler is left out
	public function testCompilerArgumentsAScriptCannotTakeAreWarnedAbout():Void
	{
		var commands = run("test", PROJECT_START + '<haxelib name="held" />
			<haxeflag name="--macro" value="Mine.run()" />
			<haxeflag name="-D" value="by-flag=1" />
			<ndll name="native-code" haxelib="other" />
		</project>', [], false);

		Assert.isTrue(PlatformFixture.warned("--macro Mine.run()"), "the project's macro");
		Assert.isTrue(PlatformFixture.warned("the native library native-code of other"), "a native library the host doesn't hold");
		Assert.isFalse(PlatformFixture.warned("held.Macro.run()"), "the host's compile had this one");
		Assert.isFalse(PlatformFixture.warned("by-flag"), "a define is given");
		Fixture.assertSame(["by-flag=1"], given(commands[0], "-D"));
	}

	public function testNothingIsWarnedAboutWhenNothingIsLeftOut():Void
	{
		run("test", PROJECT_START + '<haxelib name="held" /></project>', [], false);
		Assert.isFalse(PlatformFixture.warned("leaves out"));
	}

	public function testDefinesOfTheHostsCompileAreNotGiven():Void
	{
		var commands = run("test", PROJECT_START + '<haxedef name="host-define" value="2" /><haxedef name="given_define" /><haxedef name="debug" />
			<haxedef name="mine" /></project>');
		Fixture.assertSame(["mine"], given(commands[0], "-D"));
	}

	public function testBuildMakesOneFileForEveryPlatformWhenTheirScriptsAreTheSame():Void
	{
		addSDK("lime", "Linux64", "linux");
		addSDK("lime", "MacArm64", "mac");
		var commands = run("build", PROJECT_START + "</project>");

		Fixture.assertSame(["build", "build", "build", "pack", "package"], [for (command in commands) command[0]]);
		if (commands.length != 5) return;

		var sdks = [for (name in ["Windows64", "Linux64", "MacArm64"]) "zest/hosts/lime/" + name + "/sdk"];
		Fixture.assertSame(sdks, [for (command in commands.slice(0, 3)) given(command, "--sdk")[0]]);
		Fixture.assertSame(sdks, given(commands[3], "--sdk"));
		Fixture.assertSame(["Export/zest/bin/ZestTarget.zest"], given(commands[3], "--out"));
		Fixture.assertSame(["package", "Export/zest/bin/ZestTarget.zest", "--sdk", sdks[0], "--out", "Export/zest/bin/ZestTarget", "--program", "ZestTarget"],
			commands[4].slice(0, 8));
		Fixture.assertSame(["Example"], given(commands[4], "--company"));
	}

	public function testBuildMakesAFileForEachPlatformWhenAScriptDiffers():Void
	{
		addSDK("lime", "Linux64", "linux");
		addSDK("lime", "MacArm64", "mac");
		var commands = run("build", PROJECT_START + '<haxedef name="on-mac" if="mac" /></project>');
		var packs = [for (command in commands) if (command[0] == "pack") command];

		Fixture.assertSame(["Export/zest/bin/ZestTarget.zest", "Export/zest/bin/ZestTarget-Linux64.zest", "Export/zest/bin/ZestTarget-MacArm64.zest"],
			[for (pack in packs) given(pack, "--out").join(" ")]);
		Fixture.assertSame(["Windows64", "Linux64", "MacArm64"], [for (pack in packs) given(pack, "--sdk").join(" ").split("/")[3]]);
	}

	public function testBuildMakesAFileForEachPlatformWhenAnAssetOrTheWindowDiffers():Void
	{
		addSDK("lime", "Linux64", "linux");
		fixture.write("Assets/one.txt", "1");

		for (difference in ['<assets path="Assets/one.txt" if="linux" />', '<window width="800" if="linux" />'])
		{
			var commands = run("build", PROJECT_START + difference + "</project>");
			Assert.equals(2, [for (command in commands) if (command[0] == "pack") command].length, difference);
		}

		Assert.equals(640, Json.parse(output.read("obj/app.json")).window.width);
		Assert.equals(800, Json.parse(output.read("obj/Linux64/app.json")).window.width);
	}

	public function testADryRunGoesThroughABuildForEveryPlatform():Void
	{
		addSDK("lime", "Linux64", "linux");
		output.update(PROJECT_START + "</project>");
		output.build(PROJECT_START + "</project>", null, true);

		Assert.equals(0, commandsRun().length);
	}

	// An IDE reads the build's arguments and its output file from `lime display`
	public function testDisplayGivesTheScriptsTargetAndFile():Void
	{
		output.update(PROJECT_START + "</project>");
		var hxml = @:privateAccess cast(output.platform, WindowsPlatform).getDisplayHXML().toString();

		Assert.stringContains("-cppia ", hxml);
		Assert.isTrue(hxml.indexOf("-cpp ") == -1, hxml);
		Assert.equals("Export/zest/bin/ZestTarget.zest", @:privateAccess cast(output.platform, WindowsPlatform).executablePath);
	}

	// The tools exit on an error, so they are started again to read what they say

	public function testAPackageThatIsNoApplicationIdStopsAndNamesIt():Void
	{
		if (System.hostPlatform != host) return skip();

		for (id in ["oneword", "com.9lives.game", "com.my-company.game", "con.example.game"])
		{
			var said = tools(["build", "windows", "-zest"], '<project><meta title="Zest" package="$id" version="1.0.0" /><app main="Main" file="App" path="Export" /><source path="Source" /></project>');
			Assert.stringContains("<meta package>", said, id);
			Assert.stringContains('"$id"', said, id);
		}

		Assert.isFalse(FileSystem.exists(Path.combine(fixture.directory, "Export/zest/bin/App.zest")));
	}

	// The zest command reads the project's assets from the file itself, and only as XML
	public function testAnHxpProjectIsRefusedBeforeItsScriptIsCompiled():Void
	{
		if (System.hostPlatform != host) return skip();

		fixture.write("project.hxp", 'class Project extends lime.tools.HXProject
		{
			public function new()
			{
				super();
				meta.packageName = "com.example.zest";
				app.main = "Main";
				app.file = "App";
				app.path = "Export";
				sources.push("Source");
			}
		}');

		for (command in ["test", "build"])
		{
			var said = tools([command, "project.hxp", "zest"], PROJECT_START + "</project>");
			Assert.stringContains("project.hxp", said, command);
			Assert.stringContains("The zest target takes a project.xml", said, command);
		}

		Fixture.assertSame([], commandsRun());
	}

	public function testWithoutTheZestLibraryTheTargetSaysHowToInstallIt():Void
	{
		if (System.hostPlatform != host) return skip();

		// A haxelib folder that holds nothing
		var previous = Sys.getEnv("HAXELIB_PATH");
		System.mkdir(Path.combine(fixture.directory, "empty"));
		Sys.putEnv("HAXELIB_PATH", Path.combine(fixture.directory, "empty"));
		var said = tools(["test", "zest"], PROJECT_START + "</project>", false);
		Environment.restore("HAXELIB_PATH", previous);

		Assert.stringContains("haxelib install zest", said);
	}

	public function testAnotherPlatformThanWindowsIsRefusedRatherThanBuiltAsCpp():Void
	{
		for (target in ["linux", "mac"])
		{
			var said = tools(["update", target, "-zest"], PROJECT_START + "</project>");
			Assert.stringContains("The zest target runs on Windows", said, target);
		}

		if (host != WINDOWS)
		{
			Assert.stringContains("The zest target runs on Windows", tools(["update", "zest"], PROJECT_START + "</project>"));
		}

		Assert.isFalse(FileSystem.exists(Path.combine(fixture.directory, "Export")));
	}

	/** A test of the tools as a process, which sees the machine's own platform, only runs on Windows **/
	private function skip():Void
	{
		haxe.Log.trace("The zest target runs on Windows, so this isn't tested here");
		Assert.pass();
	}

	private function addSDK(profile:String, name:String, platform:String, holds:Array<String> = null):Void
	{
		if (holds == null) holds = ["held"];
		var folder = "haxelib/zest/hosts/" + profile + "/" + name + "/sdk/";
		fixture.write(folder + "script.hxml", "-D " + platform + "=1\n-D given_define=1\n");
		fixture.write(folder + "profile.json",
			Json.stringify({profile: profile, libraries: [for (library in holds) {name: library, version: "1.0.0"}], defines: {host_define: "1"}}));
	}

	private function addLibrary(name:String, dependencies:String, extraParams:String):Void
	{
		fixture.addHaxelib(name, "<project />", [
			"haxelib.json" => '{"name": "$name", "version": "2.0.0", "classPath": "src", "dependencies": $dependencies}',
			"extraParams.hxml" => extraParams,
			"src/" + name + ".txt" => ""
		]);
	}

	private static function bootZestCommand(folder:String):Void
	{
		var program = Path.combine(folder, "zest.n");
		File.copy(Path.combine(LimeRepo.path(), "tests/tools/bin/tools-tests.n"), program);
		Sys.command("nekotools", ["boot", program]);
		// Neko names it for the machine it is on
		var booted = Path.combine(folder, "zest");
		if (FileSystem.exists(booted)) FileSystem.rename(booted, Path.combine(folder, ZestCommand.FILE_NAME));
	}

	/**
		Runs a command of the target in this process, and gives the command lines of the `zest` command,
		with the paths under the fixture's folder from there.
	**/
	private function run(command:String, xml:String, arguments:Array<String> = null, mute:Bool = true):Array<Array<String>>
	{
		var log = Path.combine(zest, "bin/Windows64/" + ZestCommand.LOG);
		if (FileSystem.exists(log)) FileSystem.deleteFile(log);
		PlatformFixture.forgetWarnings("leaves out");

		output.mute = mute;
		@:privateAccess output.execute(xml, command, false, null, null, arguments);
		return commandsRun();
	}

	private function commandsRun():Array<Array<String>>
	{
		var log = Path.combine(zest, "bin/Windows64/" + ZestCommand.LOG);
		if (!FileSystem.exists(log)) return [];

		var folder = Path.withoutDirectory(fixture.directory) + "/";

		return [
			for (line in File.getContent(log).split("\n"))
				if (line != "")
				{
					var command:Array<String> = Json.parse(line);
					[
						for (argument in command)
						{
							var path = StringTools.replace(argument, "\\", "/");
							var start = path.indexOf(folder);
							var inside = start < 0 ? argument : path.substr(start + folder.length);
							if (StringTools.endsWith(inside, "/")) inside = inside.substr(0, inside.length - 1);
							StringTools.startsWith(inside, "haxelib/zest/") ? inside.substr("haxelib/".length) : inside;
						}
					];
				}
		];
	}

	/** The value of each option of a command line named so **/
	private static function given(command:Array<String>, option:String):Array<String>
	{
		return [for (i in 1...command.length) if (command[i - 1] == option) command[i]];
	}

	private function tools(arguments:Array<String>, xml:String, withZest:Bool = true):String
	{
		fixture.write("project.xml", xml);
		return fixture.runTools(withZest ? ["--haxelib-zest=" + zest].concat(arguments) : arguments);
	}
}
