import haxe.PosInfos;
import hxp.Path;
import lime.tools.HXProject;
import lime.tools.Platform;
import lime.tools.PlatformTarget;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	`PlatformTarget`, the base of every target the tools build: which of its steps each command runs, as
	`lime help` describes the commands and flags, and which files of an earlier update it removes.
	CHANGELOG 8.2.0: "Added automatic deletion of "stale" assets and dependency files."
**/
class PlatformTargetTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = HTML5;
		fixture.write("Main.hx", "class Main {}");
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testEachCommandRunsItsSteps():Void
	{
		assertSteps("clean", ["clean"]);
		assertSteps("update", ["update"]);
		assertSteps("build", ["update", "build"]);
		assertSteps("test", ["update", "build", "install", "run", "trace"]);
		assertSteps("run", ["install", "run", "trace"]);
		assertSteps("rerun", ["run", "trace"]);
		assertSteps("install", ["install"]);
		assertSteps("uninstall", ["uninstall"]);
		assertSteps("trace", ["trace"]);
		assertSteps("deploy", ["deploy"]);
		assertSteps("display", ["display"]);
		assertSteps("rebuild", ["rebuild"]);
	}

	// "-clean -- Add a "clean" action before running the current command", and -rebuild the same way
	public function testCleanAndRebuildCanComeBeforeABuild():Void
	{
		assertSteps("build", ["clean", "update", "build"], ["clean"]);
		assertSteps("update", ["clean", "update"], ["clean"]);
		assertSteps("test", ["clean", "update", "build", "install", "run", "trace"], ["clean"]);
		assertSteps("build", ["rebuild", "update", "build"], ["rebuild"]);

		// There would be nothing left to run
		assertSteps("run", ["install", "run", "trace"], ["clean"]);
	}

	// "-noupdate -- Disable the "update" action before running the current command"
	public function testNoupdateLeavesOutTheUpdateOfABuild():Void
	{
		assertSteps("build", ["build"], ["noupdate"]);
		assertSteps("test", ["build", "install", "run", "trace"], ["noupdate"]);
		assertSteps("update", ["update"], ["noupdate"]);
	}

	// "-notrace -- Disable trace output during run or test command"
	public function testNotraceLeavesOutTheTraceUnlessItIsTheCommand():Void
	{
		for (command in ["test", "run", "rerun"])
		{
			var target = create(command);
			target.traceEnabled = false;
			target.execute([]);
			Assert.isTrue(target.steps.indexOf("trace") == -1, command + " traced with -notrace");
		}

		var target = create("trace");
		target.traceEnabled = false;
		target.execute([]);
		Fixture.assertSame(["trace"], target.steps);
	}

	// `lime build` runs a watch in place of the command, which the watch runs again for each change
	public function testWatchTakesThePlaceOfTheCommand():Void
	{
		assertSteps("build", ["watch"], ["watch"]);
	}

	// A rebuild the command line asks for with -rebuild is of Lime, not of the native folder of the project
	public function testTheRebuildFlagForgetsTheProjectsRebuildPath():Void
	{
		var target = create("rebuild");
		target.project.config.set("project.rebuild.path", "native");
		target.execute([]);
		Assert.equals("native", target.project.config.getString("project.rebuild.path"));

		target = create("build", ["rebuild"]);
		target.project.config.set("project.rebuild.path", "native");
		target.execute([]);
		Assert.isFalse(target.project.config.exists("project.rebuild.path"));
	}

	// A tools extension's own target may leave out the last arguments, which have defaults
	public function testATargetNeedsNoTargetFlagsOfItsOwn():Void
	{
		fixture.prepare();
		FileSystem.createDirectory(Path.combine(fixture.directory, "Export"));
		var target = new RecordingTarget("build", new HXProject());
		target.targetDirectory = Path.combine(fixture.directory, "Export");
		target.execute([]);

		Fixture.assertSame(["update", "build"], target.steps);
	}

	public function testATargetCanBeMadeWithoutAProject():Void
	{
		var target = new PlatformTarget();

		Assert.isNull(target.project);
		Assert.equals("release", target.buildType);
	}

	public function testTheBuildTypeFollowsDebugAndFinal():Void
	{
		Assert.equals("release", create("build").buildType);
		Assert.equals("final", create("build", ["final"]).buildType);

		fixture.debug = true;
		Assert.equals("debug", create("build").buildType);
	}

	// <haxeflag name="--no-output" />
	public function testTheNoOutputFlagOfHaxeIsSeen():Void
	{
		fixture.prepare();
		var project = new HXProject();
		Assert.isFalse(new PlatformTarget("build", project).noOutput == true);

		project.haxeflags.push("--no-output");
		Assert.isTrue(new PlatformTarget("build", project).noOutput == true);
	}

	public function testCleanRemovesTheTargetDirectory():Void
	{
		var file = fixture.write("Export/html5/bin/index.html", "page");
		var kept = fixture.write("Export/windows/bin/app.exe", "app");

		fixture.prepare();
		var target = new PlatformTarget("clean", new HXProject(), new Map());
		target.targetDirectory = Path.combine(fixture.directory, "Export/html5");
		target.execute([]);

		Assert.isFalse(FileSystem.exists(file));
		Assert.isFalse(FileSystem.exists(target.targetDirectory));
		Assert.isTrue(FileSystem.exists(kept), "clean removed another target's output");

		// Cleaning what was never built does nothing
		target.execute([]);
		Assert.isFalse(FileSystem.exists(target.targetDirectory));
	}

	// Files a target copies for a setting of project.xml go when the setting does
	public function testAFileThatIsNoLongerCopiedIsDeleted():Void
	{
		var source = fixture.write("lib/one.js", "one");
		var other = fixture.write("lib/two.js", "two");
		fixture.write("folder/a.txt", "a");
		fixture.write("folder/inner/b.txt", "b");
		fixture.write("folder/.hidden", "hidden");

		var output = Path.combine(fixture.directory, "Export");

		var target = create("update");
		target.onUpdate = function()
		{
			target.copyFile(source, output + "/lib/one.js");
			target.copyFile(other, output + "/lib/two.js");
			target.copyFolder(Path.combine(fixture.directory, "folder"), output + "/folder");
		};
		target.execute([]);

		// A file of someone else's is not the tools' to delete
		fixture.write("Export/lib/user.js", "user");
		assertExists(["lib/one.js", "lib/two.js", "folder/a.txt", "folder/inner/b.txt"], []);

		target = create("update");
		target.onUpdate = function() target.copyFile(source, output + "/lib/one.js");
		target.execute([]);

		assertExists(["lib/one.js", "lib/user.js"], ["lib/two.js", "folder/a.txt", "folder/inner/b.txt"]);

		target = create("update");
		target.execute([]);
		assertExists(["lib/user.js"], ["lib/one.js"]);
	}

	// "lime-ignore-stale-files" keeps them
	public function testStaleFilesCanBeKept():Void
	{
		var source = fixture.write("lib/one.js", "one");
		var output = Path.combine(fixture.directory, "Export");

		var target = create("update");
		target.onUpdate = function() target.copyFile(source, output + "/lib/one.js");
		target.execute([]);

		target = create("update");
		target.project.defines.set("lime-ignore-stale-files", "1");
		target.execute([]);
		assertExists(["lib/one.js"], []);
	}

	// An asset taken out of project.xml is not left in the application, on any target
	public function testAnAssetThatIsNoLongerInTheProjectIsDeleted():Void
	{
		fixture.write("assets/kept.txt", "kept");
		fixture.write("assets/dropped.txt", "dropped");

		var folders:Array<{target:Platform, flags:Map<String, String>, folder:String}> = [
			{target: HTML5, flags: new Map(), folder: "bin/"},
			{target: WINDOWS, flags: ["cpp" => ""], folder: "bin/"},
			{target: LINUX, flags: new Map(), folder: "bin/"},
			{target: MAC, flags: new Map(), folder: "bin/MyApplication.app/Contents/Resources/"},
			{target: ANDROID, flags: new Map(), folder: "bin/app/src/main/assets/"},
			{target: IOS, flags: new Map(), folder: "MyApplication/assets/"},
			{target: TVOS, flags: new Map(), folder: "MyApplication/assets/"}
		];

		for (entry in folders)
		{
			var name = Std.string(entry.target);
			fixture.target = entry.target;
			fixture.targetFlags = entry.flags;
			var output = new PlatformFixture(fixture);

			output.update(projectWith('<assets path="assets/kept.txt" embed="false" /><assets path="assets/dropped.txt" embed="false" />'));
			Assert.isTrue(output.exists(entry.folder + "assets/dropped.txt"), name + ": the asset was not copied to " + entry.folder);

			output.update(projectWith('<assets path="assets/kept.txt" embed="false" />'));
			Assert.isFalse(output.exists(entry.folder + "assets/dropped.txt"), name + ": the asset taken out of the project is still in " + entry.folder);
			Assert.isTrue(output.exists(entry.folder + "assets/kept.txt"), name + ": an asset still in the project was deleted");
		}
	}

	// Windows and macOS keep one file for both names, which the update left under its old one and then deleted
	public function testAnAssetWhoseNameChangesItsCaseIsKeptUnderTheNewName():Void
	{
		fixture.write("assets/file.txt", "file");
		var output = new PlatformFixture(fixture);

		output.update(projectWith('<assets path="assets/file.txt" rename="data/File.txt" />'));
		Fixture.assertSame(["File.txt"], FileSystem.readDirectory(output.path("bin/data")));

		output.update(projectWith('<assets path="assets/file.txt" rename="data/file.txt" />'));
		Fixture.assertSame(["file.txt"], FileSystem.readDirectory(output.path("bin/data")));

		// A folder's name too, though the folder itself stays as it was
		output.update(projectWith('<assets path="assets/file.txt" rename="Data/file.txt" />'));
		Assert.isTrue(output.exists("bin/Data/file.txt"), "the asset in a folder whose name changed its case was deleted");
	}

	// A project's own copy of one of Lime's templates, such as index.html, replaces it. Taken out again,
	// Lime's is written in its place, and that is not a file the last update left
	public function testLimesTemplateComesBackWhenTheProjectsOwnIsTakenOut():Void
	{
		fixture.write("own.html", "<html>of the project</html>");

		var output = new PlatformFixture(fixture);
		output.update(projectWith('<template path="own.html" rename="index.html" />'));
		Assert.equals("<html>of the project</html>", output.read("bin/index.html"));

		output.update(projectWith(""));
		Assert.isTrue(output.exists("bin/index.html"), "index.html was written, then deleted");
		if (output.exists("bin/index.html")) Assert.isTrue(output.read("bin/index.html").indexOf("of the project") == -1);
	}

	// An absolute folder is used as it is, and any other is in the output folder
	public function testAssetsCanGoToAFolderOfTheirOwn():Void
	{
		fixture.write("assets/a.txt", "a");
		var target = create("update", [], '<assets path="assets/a.txt" embed="false" />');
		var output = Path.combine(fixture.directory, "Export/bin");
		var elsewhere = Path.combine(fixture.directory, "Elsewhere");

		target.copyAssets(output, "res");
		Assert.isTrue(FileSystem.exists(output + "/res/assets/a.txt"));

		target.copyAssets(output, elsewhere);
		Assert.isTrue(FileSystem.exists(elsewhere + "/assets/a.txt"));

		target.copyAssets(output, Path.combine(target.targetDirectory, "app/assets"));
		Assert.isTrue(FileSystem.exists(target.targetDirectory + "/app/assets/assets/a.txt"));

		target.copyAssets(output);
		Assert.isTrue(FileSystem.exists(output + "/assets/a.txt"));
	}

	// An asset a haxelib or an HXP project gives as text has no file for the build to embed, so one is made
	public function testAnEmbeddedAssetGivenAsTextGetsAFile():Void
	{
		fixture.write("assets/a.txt", "from a file");
		var target = create("update");

		var given = asset("given.txt", true);
		var loaded = asset("loaded.txt", false);
		var file = asset("file.txt", true);
		file.sourcePath = Path.combine(fixture.directory, "assets/a.txt");
		var template = asset("template.txt", true);
		template.type = TEMPLATE;

		target.project.assets = [given, loaded, file, template];
		target.prepareAssets();

		Assert.isTrue(given.sourcePath != "");
		Assert.equals("text of given.txt", given.sourcePath != "" ? File.getContent(given.sourcePath) : null);
		Assert.equals("", loaded.sourcePath);
		Assert.equals(Path.combine(fixture.directory, "assets/a.txt"), file.sourcePath);
		Assert.equals("", template.sourcePath);
	}

	private function asset(name:String, embed:Bool):lime.tools.Asset
	{
		var asset = new lime.tools.Asset("", name, TEXT, embed);
		asset.data = "text of " + name;
		return asset;
	}

	private function assertExists(files:Array<String>, deleted:Array<String>, ?pos:PosInfos):Void
	{
		for (file in files)
		{
			Assert.isTrue(FileSystem.exists(Path.combine(fixture.directory, "Export/" + file)), file + " is not there", pos);
		}

		for (file in deleted)
		{
			Assert.isFalse(FileSystem.exists(Path.combine(fixture.directory, "Export/" + file)), file + " was not deleted", pos);
		}
	}

	private function assertSteps(command:String, steps:Array<String>, flags:Array<String> = null, ?pos:PosInfos):Void
	{
		var target = create(command, flags);
		target.execute([]);
		Assert.equals(steps.join(" "), target.steps.join(" "), command + (flags != null ? " -" + flags.join(" -") : "") + " ran " + target.steps.join(", "), pos);
	}

	private function create(command:String, flags:Array<String> = null, tags:String = ""):RecordingTarget
	{
		fixture.command = command;
		fixture.targetFlags = [for (flag in (flags != null ? flags : [])) flag => ""];

		var project:HXProject = fixture.parse('<project>' + tags + '</project>');

		for (asset in project.assets)
		{
			asset.sourcePath = Path.combine(fixture.directory, asset.sourcePath);
		}

		var target = new RecordingTarget(command, project, fixture.targetFlags);
		target.targetDirectory = Path.combine(fixture.directory, "Export");
		FileSystem.createDirectory(target.targetDirectory);
		return target;
	}

	private static function projectWith(tags:String):String
	{
		return '<project>
			<meta title="My Application" package="com.example.app" version="1.0.0" company="My Company" />
			<app main="Main" file="MyApplication" path="Export" />
			$tags
		</project>';
	}
}

/**
	A target that records its steps in place of building anything.
**/
private class RecordingTarget extends PlatformTarget
{
	public var onUpdate:Void->Void;
	public var steps:Array<String> = [];

	public function copyAssets(outputDirectory:String, assetDirectory:String = null):Void copyProjectAssets(outputDirectory, assetDirectory);

	public function copyFile(source:String, destination:String):Void copyIfNewer(source, destination);

	public function copyFolder(source:String, destination:String):Void recursiveCopy(source, destination);

	public function prepareAssets():Void prepareEmbeddedAssets();

	public override function build():Void steps.push("build");

	public override function clean():Void steps.push("clean");

	public override function deploy():Void steps.push("deploy");

	public override function display():Void steps.push("display");

	public override function install():Void steps.push("install");

	public override function rebuild():Void steps.push("rebuild");

	public override function run():Void steps.push("run");

	public override function trace():Void steps.push("trace");

	public override function uninstall():Void steps.push("uninstall");

	public override function update():Void
	{
		steps.push("update");
		if (onUpdate != null) onUpdate();
	}

	public override function watch():Void steps.push("watch");
}
