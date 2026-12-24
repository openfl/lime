import hxp.Haxelib;
import hxp.Path;
import hxp.System;
import lime.tools.ProjectHelper;
import lime.tools.SourceWatcher;
import lime.tools.SourceWatcher.SourceWatcherRun;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What `-watch` reruns its command for: a Haxe source file added, changed or
	removed, in the project's class paths. Other files, and dot files and folders,
	are left out, as the Node.js watcher Lime bundled until 8.4.0 left them out.
**/
class SourceWatcherTest extends Test
{
	private var directory:String;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		directory = Path.combine(Sys.getCwd(), "lime-test-watch-" + Std.random(0x3FFFFFFF));
		FileSystem.createDirectory(Path.combine(directory, "pkg"));
		FileSystem.createDirectory(Path.combine(directory, ".hidden"));
		write("Main.hx", "class Main {}");
		write("pkg/A.hx", "class A {}");
		write(".hidden/B.hx", "class B {}");
		write("notes.txt", "notes");
	}

	public function teardown():Void
	{
		System.removeDirectory(directory);
	}

	public function testOnlyHaxeSourceFilesOutsideDotFoldersAreWatched():Void
	{
		var watcher = new SourceWatcher([directory]);
		var files = [for (path in watcher.scan().keys()) Path.standardize(path)];
		files.sort(Reflect.compare);

		Assert.same([Path.standardize(Path.combine(directory, "Main.hx")), Path.standardize(Path.combine(directory, "pkg/A.hx"))], files);
		Assert.isFalse(watcher.poll(), "nothing changed, and a change was found");
	}

	public function testAChangedSourceFileIsAChangeOnce():Void
	{
		var watcher = new SourceWatcher([directory]);

		write("Main.hx", "class Main { static function main() {} }");
		Assert.isTrue(watcher.poll(), "a changed source file was not found");
		Assert.isFalse(watcher.poll(), "a change was found again with nothing changed since");
	}

	public function testAnAddedOrRemovedSourceFileIsAChange():Void
	{
		var watcher = new SourceWatcher([directory]);

		write("pkg/New.hx", "class New {}");
		Assert.isTrue(watcher.poll(), "an added source file was not found");

		FileSystem.deleteFile(Path.combine(directory, "pkg/A.hx"));
		Assert.isTrue(watcher.poll(), "a removed source file was not found");
	}

	public function testOtherFilesAndDotFilesAreNotChanges():Void
	{
		var watcher = new SourceWatcher([directory]);

		write("notes.txt", "other notes");
		write(".hidden/B.hx", "class B { var b:Int; }");
		write(".Dot.hx", "class Dot {}");
		write("pkg/data.json", "{}");
		Assert.isFalse(watcher.poll(), "a file that is not watched was taken for a change");
	}

	public function testAMissingDirectoryIsLeftOut():Void
	{
		var watcher = new SourceWatcher([Path.combine(directory, "missing"), directory]);
		Assert.equals(2, [for (path in watcher.scan().keys()) path].length);
		Assert.isFalse(watcher.poll());
	}

	// What a run prints is passed on whole, however much of it there is
	@:timeout(20000)
	public function testEverythingARunPrintsIsPassedOn():Void
	{
		var printed = haxe.io.Bytes.alloc(10000);
		for (i in 0...printed.length) printed.set(i, i % 251);

		var output = new haxe.io.BytesOutput();
		@:privateAccess SourceWatcher.pipe(new SlowInput(printed), output);

		var waited = 0.0;
		while (output.length < printed.length && waited < 10)
		{
			Sys.sleep(0.05);
			waited += 0.05;
		}

		Assert.equals(0, printed.compare(output.getBytes()));
	}

	@:timeout(30000)
	public function testStoppingARunEndsWhatItStarted():Void
	{
		// The command starts a process of its own, which writes a file after a moment, as lime test
		// starts a server or the application. Stopped, neither the command nor it may go on. The
		// file is written by that one process, so the test can't depend on the order the tree is
		// ended in: a shell that runs the next command once its child is ended would write it
		var marker = Path.combine(directory, "marker.txt");
		var command = System.hostPlatform == WINDOWS ? 'powershell -NoProfile -NonInteractive -Command "Start-Sleep -Seconds 2; Set-Content -LiteralPath \'$marker\' done"' : "sh -c 'sleep 2; echo done > \"" + marker + "\"'";

		var process = SourceWatcher.run(command);
		Sys.sleep(0.5);
		SourceWatcher.stop(process);

		Sys.sleep(4);
		Assert.isFalse(FileSystem.exists(marker), "what the stopped command started went on to write " + marker);

		// And a run that is left alone finishes
		var finished = SourceWatcher.run(command);
		Sys.sleep(8);
		Assert.isTrue(FileSystem.exists(marker), "the command never wrote " + marker + ", so stopping it showed nothing");
		SourceWatcher.stop(finished);
	}

	@:timeout(30000)
	public function testAnArgumentWithSpacesIsPassedWhole():Void
	{
		// A project's path may have spaces in it, and -watch runs its command again with it. Haxe
		// finds the class only in the folder it is given, and fails for a folder that isn't there
		var folder = Path.combine(directory, "with spaces");
		FileSystem.createDirectory(folder);
		File.saveContent(Path.combine(folder, "Spaced.hx"), "class Spaced { static function main() {} }");

		Assert.equals(0, finish(SourceWatcher.run("haxe", ["--cwd", folder, "-main", "Spaced", "--no-output"])),
			"haxe was not given the folder with spaces as one argument");
		Assert.notEquals(0, finish(SourceWatcher.run("haxe", ["--cwd", folder + " missing", "-main", "Spaced", "--no-output"])),
			"haxe found the class in a folder that isn't there, so the first check showed nothing");
	}

	private static function finish(run:SourceWatcherRun):Null<Int>
	{
		var waited = 0.0;

		while (!run.ended && waited < 20)
		{
			Sys.sleep(0.1);
			waited += 0.1;
		}

		SourceWatcher.stop(run);
		return run.exitCode;
	}

	public function testTheCurrentCommandKeepsAPathWithSpacesAsOneArgument():Void
	{
		var hadTools = Haxelib.pathOverrides.exists("lime-tools");
		var tools = Haxelib.pathOverrides.get("lime-tools");

		try
		{
			// Run by haxelib, which gives the directory it was run from last
			Haxelib.pathOverrides.set("lime-tools", "/lime/tools");
			Assert.same(["neko", "/lime/tools/tools.n", "test", "html5", "C:\\My Projects\\Game"],
				ProjectHelper.getCurrentCommandArgs(["test", "html5", "-watch", "C:\\My Projects\\Game"]));

			// Run as lime, which leaves that last directory to haxelib
			Haxelib.pathOverrides.remove("lime-tools");
			Assert.same(["lime", "test", "html5", "-debug"], ProjectHelper.getCurrentCommandArgs(["test", "html5", "-watch", "-debug", "/My Projects/Game"]));
		}
		catch (e:Dynamic)
		{
			Assert.fail(Std.string(e));
		}

		if (hadTools) Haxelib.pathOverrides.set("lime-tools", tools) else Haxelib.pathOverrides.remove("lime-tools");
	}

	private function write(file:String, content:String):Void
	{
		File.saveContent(Path.combine(directory, file), content);
	}
}

/**
	Input that gives less at a time than it is asked for, as a pipe does.
**/
private class SlowInput extends haxe.io.BytesInput
{
	override public function readBytes(buffer:haxe.io.Bytes, position:Int, length:Int):Int
	{
		return super.readBytes(buffer, position, length > 1500 ? 1500 : length);
	}
}
