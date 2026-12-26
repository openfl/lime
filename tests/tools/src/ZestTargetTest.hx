import haxe.Json;
import hxp.Haxelib;
import hxp.HostArchitecture;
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

	The zest libraries here are ones the test writes, with SDKs that hold no more than the two files the tools
	read, and `ZestCommand` in place of its command, so no host is needed. The host platform is set as hxp
	detects it, to Windows unless a test names another, so these run the same on any host.
**/
class ZestTargetTest extends Test
{
	private static inline var PROJECT_START = '<project>
		<meta title="Zest Target" package="com.example.zest" version="1.2.3" company="Example" />
		<app main="Main" file="ZestTarget" path="Export" />
		<window width="640" height="480" fps="30" background="#102030" />
		<source path="Source" />';

	private var fixture:Fixture;
	private var architecture:HostArchitecture;
	private var commandFolder:String;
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
		fixture.targetFlags.set("zest", "");
		fixture.write("Source/Main.hx", "class Main {}");
		fixture.addHaxelib("held", '<project><haxeflag name="--macro" value="held.Macro.run()" /></project>');

		zest = fixture.addHaxelib("zest", "<project />");
		output = new PlatformFixture(fixture);
		host = System.hostPlatform;
		architecture = System.hostArchitecture;
		useMachine(WINDOWS, X64);
	}

	public function teardown():Void
	{
		@:privateAccess System._hostPlatform = host;
		@:privateAccess System._hostArchitecture = architecture;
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

	// The library's folders are named as Lime names its native folders, and its command has a name of its own on Windows alone
	public function testEachMachineRunsItsOwnHost():Void
	{
		for (machine in machines())
		{
			useMachine(machine.host, machine.architecture);
			var commands = run("test", PROJECT_START + "</project>");
			var sdk = "zest/hosts/lime/" + machine.name + "/sdk";

			Fixture.assertSame(["build " + sdk, "pack " + sdk, "run " + sdk], [for (command in commands) command[0] + " " + given(command, "--sdk").join(" ")]);
			if (commands.length == 3) Fixture.assertSame(["run", "--sdk", sdk, "--release", "Export/zest/bin/ZestTarget.zest"], commands[2]);
		}
	}

	// A build for every platform starts with the machine's own, whichever that is
	public function testBuildOnAnotherMachineMakesTheOtherPlatformsFilesToo():Void
	{
		useMachine(LINUX, X64);
		addSDK("lime", "Windows64", "windows");
		var commands = run("build", PROJECT_START + '<haxedef name="on-windows" if="windows" /></project>');
		var packs = [for (command in commands) if (command[0] == "pack") command];

		Fixture.assertSame(["Export/zest/bin/ZestTarget.zest", "Export/zest/bin/ZestTarget-Windows64.zest"], [for (pack in packs) given(pack, "--out").join(" ")]);
		Fixture.assertSame(["Linux64", "Windows64"], [for (pack in packs) given(pack, "--sdk").join(" ").split("/")[3]]);
	}

	// haxelib writes a library's files without the mode that lets a program be run
	public function testACommandThatHaxelibUnpackedIsRun():Void
	{
		if (host == WINDOWS)
		{
			haxe.Log.trace("Windows has no such mode, so this isn't tested here");
			Assert.pass();
			return;
		}

		useMachine(host, architecture);
		var command = Path.combine(zest, "bin/" + nameOf(host, architecture) + "/zest");
		Sys.command("chmod", ["644", command]);
		var commands = run("test", PROJECT_START + "</project>");

		Fixture.assertSame(["build", "pack", "run"], [for (command in commands) command[0]]);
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

	// A host holds one version of OpenFL, so an OpenFL project's has a library of its own, with its own command
	public function testAProjectThatNamesOpenFLRunsOnItsHost():Void
	{
		addSDK("openfl", "Windows64", "windows", ["held", "openfl"]);
		commandFolder = Path.combine(fixture.addHaxelib("zest-openfl", "<project />"), "bin/Windows64");
		System.mkdir(commandFolder);
		bootZestCommand(commandFolder, WINDOWS);
		fixture.addHaxelib("openfl", "<project />");
		var commands = run("test", PROJECT_START + '<haxelib name="openfl" /></project>');

		Assert.equals(3, commands.length);
		for (command in commands)
		{
			Assert.equals("zest-openfl/hosts/openfl/Windows64/sdk", command[command.indexOf("--sdk") + 1], command[0]);
		}
		Assert.equals("openfl", Json.parse(output.read("obj/app.json")).entry.type);
	}

	// The host's own OpenFL is what the project runs on, whichever version haxelib has set
	public function testAnotherVersionOfOpenFLThanTheHostsIsWarnedAbout():Void
	{
		runWithOpenFL("1.0.1");
		Assert.isTrue(PlatformFixture.warned("runs on OpenFL 1.0.0 here, which the zest host holds, and not on the installed OpenFL 1.0.1"));
	}

	public function testTheHostsOwnVersionOfOpenFLIsNotWarnedAbout():Void
	{
		runWithOpenFL("1.0.0");
		Assert.isFalse(PlatformFixture.warned("not on the installed"));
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
		for (machine in machines())
		{
			useMachine(machine.host, machine.architecture);
			output.update(PROJECT_START + "</project>");
			var hxml = @:privateAccess output.platform.getDisplayHXML().toString();

			Assert.stringContains("-cppia ", hxml, machine.name);
			Assert.isTrue(hxml.indexOf("-cpp ") == -1, machine.name + ": " + hxml);
			Assert.equals("Export/zest/bin/ZestTarget.zest", Reflect.field(output.platform, "executablePath"), machine.name);
		}
	}

	// The tools exit on an error, so they are started again, on the machine as it is, to read what they say

	public function testAPackageThatIsNoApplicationIdStopsAndNamesIt():Void
	{
		useMachine(host, architecture);

		for (id in ["oneword", "com.9lives.game", "com.my-company.game", "con.example.game"])
		{
			var said = tools(["build", "zest"], '<project><meta title="Zest" package="$id" version="1.0.0" /><app main="Main" file="App" path="Export" /><source path="Source" /></project>');
			Assert.stringContains("<meta package>", said, id);
			Assert.stringContains('"$id"', said, id);
		}

		Assert.isFalse(FileSystem.exists(Path.combine(fixture.directory, "Export/zest/bin/App.zest")));
	}

	// The zest command reads the project's assets from the file itself, and only as XML
	// Reading one takes an installed Lime, so this also passes where there is none
	public function testAnHxpProjectIsRefusedBeforeItsScriptIsCompiled():Void
	{
		useMachine(host, architecture);

		fixture.write("project.hxp", 'class Project extends lime.tools.HXProject
		{
			public function new()
			{
				super();
				Sys.println("project.hxp was run");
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
			Assert.isTrue(said.indexOf("project.hxp was run") < 0, command + ": the project is compiled and run before it is refused");
		}

		Fixture.assertSame([], commandsRun());
	}

	public function testWithoutTheZestLibraryTheTargetSaysHowToInstallIt():Void
	{
		var said = toolsWithNoLibrary(["test", "zest"], PROJECT_START + "</project>");

		Assert.stringContains("run \"haxelib install zest\"", said);
	}

	// The zest library is not the one an OpenFL project runs on, so having it is not enough
	public function testWithoutItsOwnLibraryAnOpenFLProjectSaysHowToInstallIt():Void
	{
		useMachine(host, architecture);
		var openfl = fixture.addHaxelib("openfl", "<project />");
		var said = toolsWithNoLibrary(["--haxelib-zest=" + zest, "--haxelib-openfl=" + openfl, "test", "zest"],
			PROJECT_START + '<haxelib name="openfl" /></project>');

		Assert.stringContains("run \"haxelib install zest-openfl\"", said);
	}

	public function testALibraryWithNoHostForThisMachineSaysWhich():Void
	{
		// The library as it is for a machine of another kind
		useMachine(host == WINDOWS ? LINUX : WINDOWS, X64);
		var said = tools(["test", "zest"], PROJECT_START + "</project>");

		Assert.stringContains("has no lime host for " + nameOf(host, architecture), said);
	}

	public function testAnotherPlatformThanTheMachinesOwnIsRefusedRatherThanBuiltAsCpp():Void
	{
		useMachine(host, architecture);

		for (target in [WINDOWS, LINUX, MAC])
		{
			if (target == host) continue;
			var said = tools(["update", Std.string(target), "-zest"], PROJECT_START + "</project>");
			Assert.stringContains("The zest target runs on this machine's own platform", said, Std.string(target));
		}

		Assert.isFalse(FileSystem.exists(Path.combine(fixture.directory, "Export")));
	}

	/** Every machine the target knows, with the name of its folder in the zest library **/
	private static function machines():Array<{host:HostPlatform, architecture:HostArchitecture, name:String}>
	{
		return [
			{host: WINDOWS, architecture: X64, name: "Windows64"},
			{host: LINUX, architecture: X64, name: "Linux64"},
			{host: LINUX, architecture: ARM64, name: "LinuxArm64"},
			// Neither can start the x64 host, so neither may be taken for Linux64
			{host: LINUX, architecture: X86, name: "Linux"},
			{host: LINUX, architecture: ARMV7, name: "LinuxArm"},
			{host: MAC, architecture: ARM64, name: "MacArm64"},
			{host: MAC, architecture: X64, name: "Mac64"}
		];
	}

	private static function nameOf(host:HostPlatform, architecture:HostArchitecture):String
	{
		for (machine in machines())
		{
			if (machine.host == host && (machine.host == WINDOWS || machine.architecture == architecture)) return machine.name;
		}

		return "Linux64";
	}

	/** Has the tools take this machine for another, with a zest library that holds that one's host alone **/
	private function useMachine(machine:HostPlatform, processor:HostArchitecture):Void
	{
		@:privateAccess System._hostPlatform = machine;
		@:privateAccess System._hostArchitecture = processor;
		fixture.target = machine;

		for (folder in ["bin", "hosts"])
		{
			if (FileSystem.exists(Path.combine(zest, folder))) System.removeDirectory(Path.combine(zest, folder));
		}

		var name = nameOf(machine, processor);
		addSDK("lime", name, Std.string(machine));
		commandFolder = Path.combine(zest, "bin/" + name);
		System.mkdir(commandFolder);
		bootZestCommand(commandFolder, machine);
	}

	private function addSDK(profile:String, name:String, platform:String, holds:Array<String> = null):Void
	{
		if (holds == null) holds = ["held"];
		var folder = "haxelib/" + (profile == "lime" ? "zest" : "zest-" + profile) + "/hosts/" + profile + "/" + name + "/sdk/";
		fixture.write(folder + "script.hxml", "-D " + platform + "=1\n-D given_define=1\n");
		fixture.write(folder + "profile.json",
			Json.stringify({profile: profile, libraries: [for (library in holds) {name: library, version: "1.0.0"}], defines: {host_define: "1"}}));
	}

	/** Runs an OpenFL project whose host holds OpenFL 1.0.0, with `version` of it installed **/
	private function runWithOpenFL(version:String):Void
	{
		addSDK("openfl", "Windows64", "windows", ["held", "openfl"]);
		commandFolder = Path.combine(fixture.addHaxelib("zest-openfl", "<project />"), "bin/Windows64");
		System.mkdir(commandFolder);
		bootZestCommand(commandFolder, WINDOWS);
		fixture.addHaxelib("openfl", "<project />", ["haxelib.json" => '{"name": "openfl", "version": "$version"}']);
		// hxp keeps the version another test's library of this name had, and the log what it warned about
		@:privateAccess Haxelib.versions.remove("openfl");
		PlatformFixture.forgetWarnings("not on the installed");

		Assert.equals(3, run("test", PROJECT_START + '<haxelib name="openfl" /></project>', [], false).length, "the project is built and run");
	}

	private function addLibrary(name:String, dependencies:String, extraParams:String):Void
	{
		fixture.addHaxelib(name, "<project />", [
			"haxelib.json" => '{"name": "$name", "version": "2.0.0", "classPath": "src", "dependencies": $dependencies}',
			"extraParams.hxml" => extraParams,
			"src/" + name + ".txt" => ""
		]);
	}

	private function bootZestCommand(folder:String, machine:HostPlatform):Void
	{
		var program = Path.combine(folder, "zest.n");
		File.copy(Path.combine(LimeRepo.path(), "tests/tools/bin/tools-tests.n"), program);
		Sys.command("nekotools", ["boot", program]);

		// Neko names it for the machine it is on. Windows starts zest.exe for zest, and the tools look for zest there first
		var booted = Path.combine(folder, host == WINDOWS ? "zest.exe" : "zest");
		var named = Path.combine(folder, machine == WINDOWS ? "zest.exe" : "zest");
		if (host == WINDOWS && machine != WINDOWS) File.copy(booted, named);
		else if (booted != named) FileSystem.rename(booted, named);
	}

	/**
		Runs a command of the target in this process, and gives the command lines of the `zest` command,
		with the paths under the fixture's folder from there.
	**/
	private function run(command:String, xml:String, arguments:Array<String> = null, mute:Bool = true):Array<Array<String>>
	{
		var log = Path.combine(commandFolder, ZestCommand.LOG);
		if (FileSystem.exists(log)) FileSystem.deleteFile(log);
		PlatformFixture.forgetWarnings("leaves out");

		output.mute = mute;
		@:privateAccess output.execute(xml, command, false, null, null, arguments);
		return commandsRun();
	}

	private function commandsRun():Array<Array<String>>
	{
		var log = Path.combine(commandFolder, ZestCommand.LOG);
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
							StringTools.startsWith(inside, "haxelib/zest") ? inside.substr("haxelib/".length) : inside;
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

	private function tools(arguments:Array<String>, xml:String):String
	{
		fixture.write("project.xml", xml);
		return fixture.runTools(["--haxelib-zest=" + zest].concat(arguments));
	}

	/** Runs the tools with a haxelib folder that holds nothing **/
	private function toolsWithNoLibrary(arguments:Array<String>, xml:String):String
	{
		var previous = Sys.getEnv("HAXELIB_PATH");
		System.mkdir(Path.combine(fixture.directory, "empty"));
		Sys.putEnv("HAXELIB_PATH", Path.combine(fixture.directory, "empty"));
		fixture.write("project.xml", xml);
		var said = fixture.runTools(arguments);
		Environment.restore("HAXELIB_PATH", previous);
		return said;
	}
}
