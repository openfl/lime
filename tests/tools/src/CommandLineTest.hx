import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the command line itself does, read from the tools started again as a process, as
	`LaunchArgumentsTest` starts them, since the tools read their own command line and exit on errors.

	CHANGELOG 8.4.0: "Added the `-noupdate` flag to `lime build` and `lime test` to skip the update
	step", so the files an earlier update wrote, and any changes made to them, are built as they are.
	And "Changed the error when the main class isn't found to also mention a missing `<source />`
	path" (#2090).

	The HTML5 target is used, as its build has nothing to run in `-dryrun` but the compiler, so
	it completes on any host.
**/
class CommandLineTest extends Test
{
	private static inline var APPLICATION_MAIN = "Export/html5/haxe/ApplicationMain.hx";

	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("Main.hx", "class Main {}");
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testBuildWithNoUpdateSkipsTheUpdate():Void
	{
		writeProject("First Title");

		runTools(["build", "html5", "-dryrun", "-noupdate"]);
		Assert.isFalse(exists(APPLICATION_MAIN), "build -noupdate wrote the update's files");

		runTools(["build", "html5", "-dryrun"]);
		Assert.isTrue(exists(APPLICATION_MAIN), "build without -noupdate did not update");
	}

	public function testTestWithNoUpdateSkipsTheUpdate():Void
	{
		writeProject("First Title");

		// These tools have no CrossByte to serve the build with, so the run after the build ends in an error
		runTools(["test", "html5", "-dryrun", "-noupdate", "-nolaunch"]);
		Assert.isFalse(exists(APPLICATION_MAIN), "test -noupdate wrote the update's files");

		runTools(["test", "html5", "-dryrun", "-nolaunch"]);
		Assert.isTrue(exists(APPLICATION_MAIN), "test without -noupdate did not update");
	}

	// What an earlier update wrote, and what was changed in it since, is built as it is
	public function testBuildWithNoUpdateLeavesTheUpdatesFilesAsTheyAre():Void
	{
		writeProject("First Title");
		runTools(["update", "html5", "-dryrun"]);
		if (!exists(APPLICATION_MAIN))
		{
			Assert.fail("the update wrote no " + APPLICATION_MAIN);
			return;
		}

		var edited = "// edited by hand\n" + read(APPLICATION_MAIN);
		fixture.write(APPLICATION_MAIN, edited);
		writeProject("Second Title");

		runTools(["build", "html5", "-dryrun", "-noupdate"]);
		Assert.equals(edited, read(APPLICATION_MAIN), "build -noupdate changed the file an earlier update wrote");
		Assert.isTrue(read("Export/html5/bin/index.html").indexOf("First Title") > -1, "build -noupdate wrote the new title into index.html");

		runTools(["build", "html5", "-dryrun"]);
		Assert.isTrue(read(APPLICATION_MAIN).indexOf("edited by hand") == -1, "build without -noupdate kept the edited file");
		Assert.isTrue(read("Export/html5/bin/index.html").indexOf("Second Title") > -1, "build without -noupdate did not write the new title");
	}

	public function testAMissingMainClassSaysToIncludeASourcePath():Void
	{
		FileSystem.deleteFile(Path.combine(fixture.directory, "Main.hx"));
		writeProject("No Main");

		var output = runTools(["update", "html5"]);

		Assert.stringContains("Main class \"Main\" not found", output);
		Assert.stringContains("<source />", output, "the error does not mention <source />: " + output);
		Assert.stringContains("Main.hx", output, "the error does not say where the class was looked for: " + output);
		Assert.isFalse(exists(APPLICATION_MAIN), "the update went on without a main class");
	}

	public function testAMainClassInASourcePathIsFound():Void
	{
		FileSystem.deleteFile(Path.combine(fixture.directory, "Main.hx"));
		fixture.write("src/Main.hx", "class Main {}");
		writeProject("Main In Source", '<source path="src" />');

		var output = runTools(["update", "html5"]);

		Assert.isTrue(output.indexOf("not found") == -1, "the main class in the source path was not found: " + output);
		Assert.isTrue(exists(APPLICATION_MAIN), "the update did not run: " + output);
	}

	// An IDE reads the build's arguments from `lime display`, which gives those of the last update unless the
	// project file has changed since. The user's config is merged into the project, and its own date says nothing
	public function testDisplayReadsAProjectFileChangedSinceTheLastUpdate():Void
	{
		var hxml = Path.combine(fixture.directory, "Export/html5/haxe/release.hxml");
		var project = Path.combine(fixture.directory, "project.xml");

		// A user's config is older than any build
		var config = fixture.write("config.xml", "<project />");
		waitUntilAfter(config);

		writeProject("First Title");
		runTools(["update", "html5", "-dryrun"]);

		if (!FileSystem.exists(hxml))
		{
			Assert.fail("the update wrote no " + hxml);
			return;
		}

		waitUntilAfter(hxml);
		writeProject("First Title", '<haxedef name="added-since" />');
		Assert.isTrue(FileSystem.stat(project).mtime.getTime() > FileSystem.stat(hxml).mtime.getTime(), "the project file is not newer");

		Assert.stringContains("-D added-since", runTools(["display", "html5"]));
	}

	// The tools change into the project's folder, where a path given from another folder leads nowhere
	public function testDisplayReadsAChangedProjectFileNamedFromAnotherFolder():Void
	{
		var hxml = Path.combine(fixture.directory, "sub/Export/html5/haxe/release.hxml");

		var config = fixture.write("config.xml", "<project />");
		waitUntilAfter(config);

		fixture.write("sub/Main.hx", "class Main {}");
		writeProject("First Title", "", "sub/project.xml");
		runTools(["update", "sub/project.xml", "html5", "-dryrun"]);

		if (!FileSystem.exists(hxml))
		{
			Assert.fail("the update wrote no " + hxml);
			return;
		}

		waitUntilAfter(hxml);
		writeProject("First Title", '<haxedef name="added-since" />', "sub/project.xml");

		for (path in ["sub/project.xml", "sub"])
		{
			Assert.stringContains("-D added-since", runTools(["display", path, "html5"]), "display " + path);
		}
	}

	/** Waits until a file written now has a later date than `file`: dates are read in whole seconds **/
	private static function waitUntilAfter(file:String):Void
	{
		var next = FileSystem.stat(file).mtime.getTime() + 1000;
		while (Date.now().getTime() < next) Sys.sleep(0.05);
	}

	private function writeProject(title:String, extra:String = "", file:String = "project.xml"):Void
	{
		fixture.write(file, '<project>
			<meta title="$title" />
			<app main="Main" file="CommandLine" path="Export" />
			<haxelib name="lime" />
			$extra
		</project>');
	}

	private function exists(file:String):Bool
	{
		return FileSystem.exists(Path.combine(fixture.directory, file));
	}

	private function read(file:String):String
	{
		return File.getContent(Path.combine(fixture.directory, file));
	}

	/**
		Runs the tools on the fixture's project, as `haxelib run lime` does with Lime's folder as the
		working directory and the project's last, and gives what they printed.
	**/
	private function runTools(arguments:Array<String>):String
	{
		return fixture.runTools(arguments);
	}
}
