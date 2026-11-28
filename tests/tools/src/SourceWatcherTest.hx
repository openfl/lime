import hxp.Path;
import hxp.System;
import lime.tools.SourceWatcher;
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

	@:timeout(20000)
	public function testStoppingARunEndsWhatItStarted():Void
	{
		// The command starts a shell of its own, which writes a file after a moment, as lime test
		// starts a server or the application. Stopped, neither the command nor it may go on
		var marker = Path.combine(directory, "marker.txt");
		var command = System.hostPlatform == WINDOWS ? 'cmd /C "ping -n 3 127.0.0.1 > NUL & echo done> "$marker""' : "sh -c 'sleep 2; echo done > \"" + marker + "\"'";

		var process = SourceWatcher.run(command);
		Sys.sleep(0.5);
		SourceWatcher.stop(process);

		Sys.sleep(4);
		Assert.isFalse(FileSystem.exists(marker), "what the stopped command started went on to write " + marker);

		// And a run that is left alone finishes
		var finished = SourceWatcher.run(command);
		Sys.sleep(5);
		Assert.isTrue(FileSystem.exists(marker), "the command never wrote " + marker + ", so stopping it showed nothing");
		SourceWatcher.stop(finished);
	}

	private function write(file:String, content:String):Void
	{
		File.saveContent(Path.combine(directory, file), content);
	}
}
