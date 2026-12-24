import haxe.PosInfos;
import hxp.Haxelib;
import hxp.Path;
import hxp.System;
import lime.tools.Architecture;
import lime.tools.Asset;
import lime.tools.Dependency;
import lime.tools.HXProject;
import lime.tools.Keystore;
import lime.tools.LaunchStoryboard;
import lime.tools.Platform;
import lime.tools.PlatformType;
import sys.FileSystem;
import utest.Assert;
import utest.Test;

/**
	`HXProject` itself, as an HXP project and the platform classes use it: the values a new project
	starts with for each target, what `merge()` keeps of the two projects, what `clone()` copies, and
	what `setenv()`, `fromPath()` and `fromHaxelib()` give.

	The default values are the ones Lime's documentation lists for conditions
	(https://lime.openfl.org/docs/project-files/conditionals/) and the help of `lime build` names for
	each flag. A merge is what a platform does with its own defaults and the project, and what an
	`<include>` and a haxelib's include.xml go through, so nothing either side holds may go missing.
**/
class HXProjectTest extends Test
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

	// "(windows|mac|linux) -hl -- Build for HashLink/JIT instead of C++", "-hlc -- Build for HashLink/C instead of C++"
	public function testHashLinkBuildsAreMarkedAsHashLink():Void
	{
		assertValues(create(System.hostPlatform, ["hl"]), ["targetType" => "hl", "hl" => "1", "native" => "1", "desktop" => "1"], ["hlc", "cpp", "neko"]);
		assertValues(create(System.hostPlatform, ["hl", "hlc"]), ["targetType" => "hl", "hl" => "1", "hlc" => "1", "native" => "1"], ["cpp", "neko"]);
	}

	// "-java -- Build for Java instead of C++", and the same for -nodejs and -cs
	public function testTheOtherLanguagesTakeThePlaceOfCpp():Void
	{
		for (flag in ["java", "nodejs", "cs"])
		{
			assertValues(create(System.hostPlatform, [flag]), ["targetType" => flag, flag => "1", "native" => "1"], ["cpp", "neko", "hl"]);
		}
	}

	// CHANGELOG 5.9.0: "Fixed setting of "ios" and "android" project values when using AIR iOS/Android"
	public function testAirBuildsForADeviceNameItsPlatform():Void
	{
		var project = create(AIR);
		Assert.equals(PlatformType.DESKTOP, project.platformType);
		assertValues(project, ["targetType" => "swf", "flash" => "1", "air" => "1", "desktop" => "1"], ["ios", "android", "mobile", "cpp"]);

		project = create(AIR, ["ios"]);
		Assert.equals(PlatformType.MOBILE, project.platformType);
		assertValues(project, ["targetType" => "swf", "flash" => "1", "ios" => "1", "mobile" => "1"], ["android", "desktop"]);

		project = create(AIR, ["android"]);
		Assert.equals(PlatformType.MOBILE, project.platformType);
		assertValues(project, ["targetType" => "swf", "flash" => "1", "android" => "1", "mobile" => "1"], ["ios", "desktop"]);
	}

	public function testFlashBuildsAreSwfBuilds():Void
	{
		assertValues(create(FLASH), ["targetType" => "swf", "flash" => "1", "web" => "1"], ["js", "html5", "native", "cpp"]);
	}

	// "(windows) -winjs -- Build for WinJS instead of C++ (implies UWP)", "uwp/winjs -- Alias for windows -uwp".
	// It is Haxe's JavaScript running Lime's HTML5 code, so both conditions hold as they do for HTML5
	public function testUWPBuildsAreJavaScriptBuilds():Void
	{
		for (flag in ["uwp", "winjs"])
		{
			var project = create(WINDOWS, [flag]);

			assertValues(project, ["targetType" => "js", "html5" => "1", "js" => "1", "uwp" => "1", "winjs" => "1", "windows" => "1"], ["cpp", "neko", "native"]);
			Assert.isTrue(project.targetFlags.exists("uwp"), "-" + flag + " did not set the uwp flag");
			Assert.isTrue(project.targetFlags.exists("winjs"), "-" + flag + " did not set the winjs flag");
		}

		assertValues(create(WINDOWS, ["cpp"]), ["targetType" => "cpp"], ["html5", "js", "uwp", "winjs"]);
	}

	public function testFirefoxBuildsAreJavaScriptBuilds():Void
	{
		assertValues(create(FIREFOX), ["targetType" => "js", "html5" => "1", "js" => "1", "web" => "1"], ["cpp", "native"]);
	}

	// WebAssembly is C++ built by Emscripten, for the web
	public function testWebAssemblyBuildsAreCppBuildsForTheWeb():Void
	{
		assertValues(create(WEB_ASSEMBLY), [
			"targetType" => "cpp",
			"cpp" => "1",
			"native" => "1",
			"webassembly" => "1",
			"wasm" => "1",
			"emscripten" => "1",
			"web" => "1"
		], ["js", "html5", "desktop"]);
	}

	// A desktop other than this one is built as Neko, unless -cpp asks for its C++ cross build
	public function testAnotherDesktopIsBuiltWithNekoUnlessCppIsAskedFor():Void
	{
		for (target in [WINDOWS, MAC, LINUX])
		{
			if (target == System.hostPlatform) continue;

			var project = create(target);
			assertValues(project, ["targetType" => "neko", "neko" => "1", "native" => "1", "desktop" => "1"], ["cpp", "mingw"]);
			Assert.isTrue(project.targetFlags.exists("neko"), Std.string(target) + " was not given the neko flag");
		}

		assertValues(create(LINUX, ["cpp"]), ["targetType" => "cpp", "cpp" => "1", "native" => "1", "linux" => "1"], ["neko", "mingw"]);

		if (System.hostPlatform != WINDOWS)
		{
			assertValues(create(WINDOWS, ["cpp"]), ["targetType" => "cpp", "cpp" => "1", "native" => "1", "mingw" => "1"], ["neko"]);
			assertValues(create(WINDOWS, ["mingw"]), ["targetType" => "cpp", "cpp" => "1", "native" => "1", "mingw" => "1"], ["neko"]);
		}
	}

	// "-debug -- Use debug configuration instead of release", "-final -- Use final configuration instead of release"
	public function testTheBuildTypeIsAValue():Void
	{
		assertValues(create(HTML5), ["buildType" => "release", "release" => "1"], ["debug", "final"]);
		assertValues(create(HTML5, ["final"]), ["buildType" => "final", "final" => "1"], ["debug", "release"]);

		fixture.debug = true;
		assertValues(create(HTML5), ["buildType" => "debug", "debug" => "1"], ["final", "release"]);
	}

	// "-static -- Compile as a static C++ executable"
	public function testStaticBuildsAreMarked():Void
	{
		assertValues(create(System.hostPlatform, ["static"]), ["static_link" => "1"], []);
		assertValues(create(System.hostPlatform), new Map(), ["static_link"]);
	}

	// The tools read the player's path from the environment, so -DSWF_PLAYER=... goes there
	public function testASwfPlayerDefineIsPutInTheEnvironment():Void
	{
		fixture.prepare();
		Assert.isFalse(new HXProject().environment.exists("SWF_PLAYER"));
		Assert.equals("player.exe", new HXProject(["SWF_PLAYER" => "player.exe"]).environment.get("SWF_PLAYER"));
	}

	// The defines the tools were given with -D are the ones an HXP project, made without any, has
	public function testANewProjectHasTheDefinesOfTheCommandLine():Void
	{
		fixture.prepare();
		HXProject._userDefines = ["color" => "red"];

		var project = new HXProject();
		Assert.equals("red", project.defines.get("color"));

		// A copy, so one project's defines don't reach the next
		project.defines.set("size", "3");
		Assert.isFalse(HXProject._userDefines.exists("size"));
		Assert.isFalse(new HXProject().defines.exists("size"));

		HXProject._userDefines = null;
	}

	// CHANGELOG 8.1.3: "Fixed system environment variables with the same name as common targets conflicting with
	// other targets", so <section if="cpp"> holds only in a C++ build
	public function testASystemVariableNamedAsATargetIsNotInTheEnvironment():Void
	{
		var previousTarget = Sys.getEnv("android");
		var previousOther = Sys.getEnv("LIME_TOOLS_TEST_OTHER");
		Sys.putEnv("android", "1");
		Sys.putEnv("LIME_TOOLS_TEST_OTHER", "kept");

		fixture.prepare();
		HXProject._environment = null;
		var environment = new HXProject().environment;

		Environment.restore("android", previousTarget);
		Environment.restore("LIME_TOOLS_TEST_OTHER", previousOther);

		Assert.isFalse(environment.exists("android"));
		Assert.equals("kept", environment.get("LIME_TOOLS_TEST_OTHER"));
	}

	// The same from the command line, whose tools read the environment before the project
	public function testASystemVariableNamedAsATargetIsNoConditionFromTheCommandLine():Void
	{
		fixture.write("Main.hx", "class Main {}");
		fixture.write("project.xml", '<project>
			<app main="Main" file="MyApplication" path="Export" />
			<echo value="for android" if="android" />
			<echo value="for html5" if="html5" />
			<echo value="has the other" if="LIME_TOOLS_TEST_OTHER" />
		</project>');

		var previousTarget = Sys.getEnv("android");
		var previousOther = Sys.getEnv("LIME_TOOLS_TEST_OTHER");
		Sys.putEnv("android", "1");
		Sys.putEnv("LIME_TOOLS_TEST_OTHER", "kept");

		var printed = fixture.runTools(["update", "html5"]);

		Environment.restore("android", previousTarget);
		Environment.restore("LIME_TOOLS_TEST_OTHER", previousOther);

		Assert.stringContains("for html5", printed);
		Assert.stringContains("has the other", printed);
		Assert.isTrue(printed.indexOf("for android") == -1, "if=\"android\" held in an HTML5 build, for a system variable of that name: " + printed);
	}

	// The tools merge what the command line overrides into the project, which must not give an HTML5 build the
	// values of a C++ build for this host: "Values are available in templates as ::SET_CUSTOM_VALUE::", and with
	// HXCPP_GC_INCREMENTAL a C++ build has hxcpp's Haxe arguments
	public function testABuildHasNoValuesOfTheHostsOwnTarget():Void
	{
		var hxcpp = fixture.addHaxelib("hxcpp", "<project />", ["extraParams.hxml" => "-D toolstest-collector"]);
		fixture.write("Main.hx", "class Main {}");
		fixture.write("values.txt", "::SET_TARGET:: ::SET_TARGET_TYPE:: ::SET_PLATFORM_TYPE::"
			+ "::if (SET_DESKTOP != null):: desktop::end::::if (SET_CPP != null):: cpp::end::::if (SET_NATIVE != null):: native::end::"
			+ "::if (SET_WEB != null):: web::end::::if (SET_JS != null):: js::end:: ::SET_COLOR::\n::HAXE_FLAGS::");
		fixture.write("project.xml", '<project>
			<app main="Main" file="MyApplication" path="Export" />
			<haxedef name="HXCPP_GC_INCREMENTAL" />
			<template path="values.txt" />
		</project>');

		var printed = fixture.runTools(["update", "html5", "-Dcolor=red", "--haxelib-hxcpp=" + hxcpp]);
		var output = Path.combine(fixture.directory, "Export/html5/bin/values.txt");
		var values = FileSystem.exists(output) ? sys.io.File.getContent(output) : printed;

		Assert.equals("html5 js web web js red", StringTools.trim(values.split("\n")[0]));
		Assert.isTrue(values.indexOf("toolstest-collector") == -1, "an HTML5 build was given hxcpp's Haxe arguments: " + values);
	}

	// <unset name="..." /> removes a system variable for the templates too, not only for the tags after it
	public function testAVariableTheProjectUnsetsDoesNotReachTheTemplates():Void
	{
		fixture.write("Main.hx", "class Main {}");
		fixture.write("values.txt", "::if (ENV_LIME_TOOLS_TEST_UNSET != null)::unset ::ENV_LIME_TOOLS_TEST_UNSET::::end::"
			+ "::if (ENV_LIME_TOOLS_TEST_OTHER != null)::other ::ENV_LIME_TOOLS_TEST_OTHER::::end::");
		fixture.write("project.xml", '<project>
			<app main="Main" file="MyApplication" path="Export" />
			<unset name="LIME_TOOLS_TEST_UNSET" />
			<template path="values.txt" />
		</project>');

		var previousUnset = Sys.getEnv("LIME_TOOLS_TEST_UNSET");
		var previousOther = Sys.getEnv("LIME_TOOLS_TEST_OTHER");
		Sys.putEnv("LIME_TOOLS_TEST_UNSET", "value");
		Sys.putEnv("LIME_TOOLS_TEST_OTHER", "value");

		var printed = fixture.runTools(["update", "html5"]);

		Environment.restore("LIME_TOOLS_TEST_UNSET", previousUnset);
		Environment.restore("LIME_TOOLS_TEST_OTHER", previousOther);

		var output = Path.combine(fixture.directory, "Export/html5/bin/values.txt");
		Assert.equals("other value", FileSystem.exists(output) ? sys.io.File.getContent(output) : printed);
	}

	public function testMergeAddsEveryListOfTheOtherProject():Void
	{
		var project = create(HTML5);
		var other = create(HTML5);

		for (each in [project, other])
		{
			var name = (each == project ? "first" : "second");

			each.assets.push(new Asset(name + ".txt"));
			each.dependencies.push(new Dependency(name, ""));
			each.haxeflags.push("--" + name);
			each.haxelibs.push(new Haxelib(name));
			each.javaPaths.push(name);
			each.languages.push(name);
			each.ndlls.push(new hxp.NDLL(name));
			each.samplePaths.push(name);
			each.sources.push(name);
			each.templatePaths.push(name);
			each.haxedefs.set(name, "1");
			each.defines.set(name, "1");
			each.targetFlags.set(name, "1");
			each.targetHandlers.set(name, "handler");
			each.libraryHandlers.set(name, "handler");
		}

		project.architectures = [Architecture.ARM64];
		other.architectures = [Architecture.X64, Architecture.ARM64];
		other.excludeArchitectures = [Architecture.ARMV7];

		project.merge(other);

		Fixture.assertSame(["first.txt", "second.txt"], Fixture.targetPaths(project));
		Fixture.assertSame(["first", "second"], [for (dependency in project.dependencies) dependency.name]);
		Fixture.assertSame(["--first", "--second"], project.haxeflags);
		Fixture.assertSame(["first", "second"], [for (haxelib in project.haxelibs) haxelib.name]);
		Fixture.assertSame(["first", "second"], project.javaPaths);
		Fixture.assertSame(["first", "second"], project.languages);
		Fixture.assertSame(["first", "second"], [for (ndll in project.ndlls) ndll.name]);
		Fixture.assertSame(["first", "second"], project.samplePaths);
		Fixture.assertSame(["first", "second"], project.sources);
		Fixture.assertSame(["first", "second"], project.templatePaths);
		Assert.isTrue(project.architectures.length == 2 && project.architectures.indexOf(Architecture.X64) > -1);
		Assert.isTrue(project.excludeArchitectures.length == 1);

		for (map in [project.targetFlags, project.targetHandlers, project.libraryHandlers])
		{
			Assert.isTrue(map.exists("first") && map.exists("second"));
		}

		Assert.isTrue(project.haxedefs.exists("first") && project.haxedefs.exists("second"));
		Assert.isTrue(project.defines.exists("first") && project.defines.exists("second"));
	}

	// Haxe and hxp take the last class path and template folder that has a file, so a folder both projects
	// name is the merged one's to place, after the folders of the project it is merged into
	public function testAPathBothProjectsNameGoesWhereTheMergedProjectHasIt():Void
	{
		var project = create(HTML5);
		project.sources = ["shared", "base"];
		project.templatePaths = ["shared", "base"];
		project.javaPaths = ["shared", "base"];
		project.samplePaths = ["shared", "base"];

		var other = create(HTML5);
		other.sources = ["shared"];
		other.templatePaths = ["shared"];
		other.javaPaths = ["shared"];
		other.samplePaths = ["shared"];

		project.merge(other);

		Fixture.assertSame(["base", "shared"], project.sources);
		Fixture.assertSame(["base", "shared"], project.templatePaths);
		Fixture.assertSame(["base", "shared"], project.javaPaths);
		Fixture.assertSame(["base", "shared"], project.samplePaths);
	}

	public function testMergeOfNoProjectChangesNothing():Void
	{
		var project = create(HTML5);
		project.sources.push("src");
		project.merge(null);

		Fixture.assertSame(["src"], project.sources);
	}

	// <window id="1" /> in an included file: windows both have are merged, and the rest added
	public function testMergeAddsTheWindowsTheProjectLacks():Void
	{
		var project = create(HTML5);
		project.window.width = 800;
		project.window.height = 600;

		var other = create(HTML5);
		other.window.width = 1024;
		other.windows.push({title: "Second"});

		project.merge(other);

		Assert.equals(2, project.windows.length);
		Assert.equals(1024, project.window.width);
		Assert.equals(600, project.window.height);
		Assert.equals("Second", project.windows[1].title);

		// The added window is a copy
		project.windows[1].title = "Changed";
		Assert.equals("Second", other.windows[1].title);
	}

	// The platform merges a project's launch storyboard and certificate into its own defaults, which have none
	public function testMergeTakesTheStoryboardAndCertificateTheProjectLacks():Void
	{
		var other = create(IOS);
		other.keystore = new Keystore("app.p12", "1234", "alias", "4321");
		other.keystore.type = "pkcs12";
		other.launchStoryboard = new LaunchStoryboard();
		other.launchStoryboard.template = "launch.storyboard";

		var project = create(IOS);
		project.merge(other);

		Assert.equals("app.p12", project.keystore.path);
		Assert.equals("pkcs12", project.keystore.type);
		Assert.equals("launch.storyboard", project.launchStoryboard.template);

		// ...and a project without either leaves them
		project.merge(create(IOS));

		Assert.equals("app.p12", project.keystore.path);
		Assert.equals("launch.storyboard", project.launchStoryboard.template);
	}

	// A certificate in the user's config.xml, or given on the command line, and one in the project: the merged
	// project's values are used, its type too, which AIR signs with
	public function testMergeTakesEachValueOfTheMergedCertificate():Void
	{
		var project = create(AIR);
		project.keystore = new Keystore("user.p12", "1234", "user");

		var other = create(AIR);
		other.keystore = new Keystore("app.jks", "4321");
		other.keystore.type = "jks";

		project.merge(other);

		Assert.equals("app.jks", project.keystore.path);
		Assert.equals("4321", project.keystore.password);
		Assert.equals("user", project.keystore.alias);
		Assert.equals("jks", project.keystore.type);
	}

	public function testMergeKeepsTheProjectFileThatWasRead():Void
	{
		var other = create(HTML5);
		other.projectFilePath = "project.xml";

		var project = create(HTML5);
		project.merge(other);
		Assert.equals("project.xml", project.projectFilePath);

		var included = create(HTML5);
		included.projectFilePath = "include.xml";
		project.merge(included);
		Assert.equals("project.xml", project.projectFilePath);
	}

	public function testCloneIsEqualAndIndependent():Void
	{
		var project = create(IOS, ["simulator"]);
		project.window.width = 800;
		project.windows.push({title: "Second"});
		project.defines.set("color", "red");
		project.haxedefs.set("level", "3");
		project.keystore = new Keystore("app.p12", "1234");
		project.keystore.type = "pkcs12";
		project.launchStoryboard = new LaunchStoryboard();
		project.launchStoryboard.template = "launch.storyboard";
		project.sources.push("src");
		project.environment.set("COLOR", "red");

		var clone = project.clone();

		Assert.equals(800, clone.window.width);
		Assert.equals(2, clone.windows.length);
		Assert.equals("Second", clone.windows[1].title);
		Assert.equals("red", clone.defines.get("color"));
		Assert.equals("3", clone.haxedefs.get("level"));
		Assert.equals("app.p12", clone.keystore.path);
		Assert.equals("pkcs12", clone.keystore.type);
		Assert.equals("launch.storyboard", clone.launchStoryboard.template);
		Assert.isTrue(clone.targetFlags.exists("simulator"));
		Assert.equals("red", clone.environment.get("COLOR"));

		clone.window.width = 1024;
		clone.windows[1].title = "Changed";
		clone.defines.set("color", "blue");
		clone.keystore.path = "other.p12";
		clone.launchStoryboard.template = "other.storyboard";
		clone.sources.push("more");
		clone.targetFlags.set("ipad", "");
		clone.environment.set("COLOR", "blue");

		Assert.equals(800, project.window.width);
		Assert.equals("Second", project.windows[1].title);
		Assert.equals("red", project.defines.get("color"));
		Assert.equals("app.p12", project.keystore.path);
		Assert.equals("launch.storyboard", project.launchStoryboard.template);
		Fixture.assertSame(["src"], project.sources);
		Assert.isFalse(project.targetFlags.exists("ipad"));
		Assert.equals("red", project.environment.get("COLOR"), "a change to the clone's environment reached the project");
	}

	// <unset name="web" /> removes a value, one the project starts with too, and a clone doesn't have it either
	public function testCloneLeavesOutValuesTheProjectRemoved():Void
	{
		fixture.target = HTML5;
		fixture.targetFlags.set("minify", "");
		var project = fixture.parse('<project><unset name="web" /></project>');
		project.targetFlags.remove("minify");
		Assert.isFalse(project.defines.exists("web"));

		var clone = project.clone();
		Assert.isFalse(clone.defines.exists("web"), "the clone has a value the project removed");
		Assert.isFalse(clone.targetFlags.exists("minify"), "the clone has a target flag the project removed");
	}

	public function testSetenvSetsAndRemovesAVariable():Void
	{
		fixture.prepare();
		var name = "LIME_TOOLS_TEST_SETENV";
		var previous = Sys.getEnv(name);
		var project = new HXProject();

		project.setenv(name, "first");
		Assert.equals("first", project.environment.get(name));
		Assert.equals("first", Sys.getEnv(name));

		project.setenv(name, "second");
		Assert.equals("second", project.environment.get(name));

		project.setenv(name, null);
		Assert.isFalse(project.environment.exists(name));
		Assert.isTrue(isEmpty(Sys.getEnv(name)));

		Environment.restore(name, previous);
	}

	// The environment an HXP project ends with is put back by the tools that ran it, so a variable the project
	// emptied must not have its old value there
	public function testSetenvToAnEmptyValueReplacesTheOldOne():Void
	{
		fixture.prepare();
		var name = "LIME_TOOLS_TEST_SETENV";
		var previous = Sys.getEnv(name);
		var project = new HXProject();

		project.setenv(name, "first");
		project.setenv(name, "");

		Assert.isTrue(isEmpty(Sys.getEnv(name)));
		Assert.isTrue(isEmpty(project.environment.get(name)), "the environment still has \"" + project.environment.get(name) + "\"");

		Environment.restore(name, previous);
	}

	// A project.hxp runs in a process of its own, and its setenv() calls count in the tools as a project.xml's
	// <setenv> tags do: in the commands they run, and in the platform's project, which it is merged into
	public function testTheEnvironmentOfAnHxpProjectIsTheOneTheToolsGoOnWith():Void
	{
		fixture.prepare();

		var names = ["LIME_TOOLS_TEST_CHANGED", "LIME_TOOLS_TEST_REMOVED", "LIME_TOOLS_TEST_ADDED", "LIME_TOOLS_TEST_KEPT"];
		var previous = [for (name in names) Sys.getEnv(name)];

		for (name in names)
		{
			if (name == "LIME_TOOLS_TEST_ADDED") continue;
			HXProject._environment.set(name, "before");
			Sys.putEnv(name, "before");
		}

		// The project has a copy, which its process gives back
		var project = new HXProject();
		project.environment = ["LIME_TOOLS_TEST_CHANGED" => "after", "LIME_TOOLS_TEST_ADDED" => "after", "LIME_TOOLS_TEST_KEPT" => "before"];
		@:privateAccess HXProject.useEnvironment(project.environment);

		var variables = [for (name in names) Sys.getEnv(name)];
		var platformProject = new HXProject();
		platformProject.merge(project);

		for (i in 0...names.length)
		{
			Environment.restore(names[i], previous[i]);
		}

		Assert.equals("after", variables[0]);
		Assert.isTrue(isEmpty(variables[1]));
		Assert.equals("after", variables[2]);
		Assert.equals("before", variables[3]);

		Assert.equals("after", platformProject.environment.get(names[0]));
		Assert.isFalse(platformProject.environment.exists(names[1]));
		Assert.equals("after", platformProject.environment.get(names[2]));
		Assert.equals("before", platformProject.environment.get(names[3]));
	}

	// <haxelib repository="..." />: the tools start again when the project's repository is another one
	public function testAnotherHaxelibRepositoryStartsTheToolsAgain():Void
	{
		fixture.prepare();
		var previous = Sys.getEnv("HAXELIB_PATH");
		var repository = Path.combine(fixture.directory, "repository");
		FileSystem.createDirectory(repository);

		var project = new HXProject();
		project.setenv("LIME_TOOLS_TEST_SETENV", "value");
		Assert.isFalse(@:privateAccess project.needRerun == true, "another variable started the tools again");

		project.setenv("HAXELIB_PATH", repository);
		var needRerun = @:privateAccess project.needRerun == true;
		var environment = project.environment.get("HAXELIB_PATH");

		// The same repository again changes nothing
		var same = new HXProject();
		same.setenv("HAXELIB_PATH", repository);
		var sameNeedsRerun = @:privateAccess same.needRerun == true;

		Environment.restore("LIME_TOOLS_TEST_SETENV", null);
		Environment.restore("HAXELIB_PATH", previous);
		Haxelib.getRepositoryPath(true);

		Assert.isTrue(needRerun);
		Assert.equals(repository, environment);
		Assert.isFalse(sameNeedsRerun);
	}

	// "Haxelib authors can place an include.xml in the top-level directory"
	public function testFromPathReadsTheIncludeFileOfAFolder():Void
	{
		fixture.prepare();
		var file = fixture.write("library/include.xml", '<project><haxedef name="from-library" /></project>');
		var folder = Path.directory(file);

		var project = HXProject.fromPath(folder, new Map());

		Assert.isTrue(project.haxedefs.exists("from-library"));
		// `lime rebuild` builds the folder named project, unless the include file names another
		Assert.equals(Path.standardize(folder + "/project"), Path.standardize(project.config.getString("project.rebuild.path")));

		fixture.write("library/include.xml", '<project><config:project><rebuild path="native" /></config:project></project>');
		Assert.equals("native", HXProject.fromPath(folder, new Map()).config.getString("project.rebuild.path"));
	}

	public function testFromPathOfAFolderWithoutAnIncludeFileIsNothing():Void
	{
		fixture.prepare();
		var file = fixture.write("library/readme.txt", "no include file here");

		Assert.isNull(HXProject.fromPath(Path.directory(file), new Map()));
		Assert.isNull(HXProject.fromPath(Path.combine(fixture.directory, "missing"), new Map()));
		// A file is not a folder to look in
		Assert.isNull(HXProject.fromPath(file, new Map()));
	}

	public function testFromHaxelibReadsTheIncludeFileOfTheHaxelib():Void
	{
		fixture.prepare();
		fixture.addHaxelib("toolstest-included", '<project><haxedef name="from-library" /></project>');

		Assert.isTrue(HXProject.fromHaxelib(new Haxelib("toolstest-included"), new Map()).haxedefs.exists("from-library"));
		Assert.isNull(HXProject.fromHaxelib(new Haxelib(""), new Map()));
		Assert.isNull(HXProject.fromHaxelib(new Haxelib(null), new Map()));
	}

	// Two versions of a haxelib are two include files, and one asked for without a version is the third
	public function testAHaxelibsIncludeIsKnownByItsNameAndVersion():Void
	{
		Assert.equals("toolstest", HXProject.getHaxelibIncludeKey(new Haxelib("toolstest")));
		Assert.equals("toolstest", HXProject.getHaxelibIncludeKey(new Haxelib("toolstest", null)));
		Assert.equals("toolstest:1.2.3", HXProject.getHaxelibIncludeKey(new Haxelib("toolstest", "1.2.3")));
	}

	/**
		A new project for a target, with the flags given on the command line.
	**/
	private function create(target:Platform, flags:Array<String> = null):HXProject
	{
		fixture.target = target;
		fixture.targetFlags = new Map();

		if (flags != null)
		{
			for (flag in flags)
			{
				fixture.targetFlags.set(flag, "");
			}
		}

		fixture.prepare();
		return new HXProject();
	}

	private function assertValues(project:HXProject, expected:Map<String, String>, missing:Array<String>, ?pos:PosInfos):Void
	{
		for (name in expected.keys())
		{
			Assert.equals(expected.get(name), project.defines.get(name), Std.string(project.target) + ": " + name + " is " + project.defines.get(name), pos);
		}

		for (name in missing)
		{
			Assert.isFalse(project.defines.exists(name), Std.string(project.target) + ": " + name + " is set", pos);
		}
	}

	private static function isEmpty(value:String):Bool
	{
		return value == null || value == "";
	}
}
