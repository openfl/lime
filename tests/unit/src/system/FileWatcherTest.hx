package system;

#if (sys && lime_cffi && !macro && target.threaded && (windows || linux) && !hl)
import haxe.io.Path;
import lime.app.Application;
import lime.system.FileWatcher;
import sys.FileSystem;
import sys.io.File;
import sys.thread.Lock;
import sys.thread.Thread;
#end
import utest.Assert;
import utest.Test;

/**
	`FileWatcher` hears of changes on a thread of efsw's, and hands them to its listeners as it is
	updated, on the thread that updates it. A listener is the application's own code, and may watch a
	directory, or stop watching one, as it hears of a change, as a tool that reloads a project does when
	a folder is added to it. Doing that while more changes come in must not stop the watcher, or the
	thread that updates it.

	Not on HashLink, where `addDirectory()` ends in an access violation (see FrameLoopTest), nor on
	macOS, whose file events come a while after the change. The listener only watches more directories:
	on Windows, efsw frees a watch it stops while a read of it can still complete, so stopping and
	watching again thousands of times crashes there now and then, a fault of its own.
**/
class FileWatcherTest extends Test
{
	#if (sys && lime_cffi && !macro && target.threaded && (windows || linux) && !hl)
	// A watcher whose threads are stuck is kept, so that it is never collected, which would wait for them
	private static var stuck:Array<FileWatcher> = [];
	#end

	public function new()
	{
		super();
	}

	#if (sys && lime_cffi && !macro && target.threaded && (windows || linux) && !hl)
	/**
		A thread of the test's own adds files to one watched directory, and for each change it hears of
		the listener watches one more directory, up to 200. The thread updating the watcher has to get
		through its updates in the four seconds it runs for.
	**/
	@:timeout(40000)
	public function testAListenerCanChangeWhatIsWatchedWhileChangesComeIn():Void
	{
		var root = Path.join([Sys.getCwd(), "FileWatcherTest"]);
		var busy = Path.join([root, "busy"]);
		var other = Path.join([root, "other"]);

		for (directory in [root, busy, other])
		{
			if (!FileSystem.exists(directory)) FileSystem.createDirectory(directory);
		}

		clear(busy);

		var watcher = new FileWatcher();

		if (!watcher.addDirectory(busy, false) || !watcher.addDirectory(other, false))
		{
			watcher.removeDirectory(busy);
			watcher.removeDirectory(other);
			trace("The directories could not be watched, so changing what is watched from a listener was not tested");
			Assert.pass();
			return;
		}

		// Updated by a thread of the test's own rather than the application, so that a watcher that is
		// stuck leaves the main thread free to say so
		var application = Application.current;
		application.onUpdate.remove(@:privateAccess watcher.this_onUpdate);
		@:privateAccess application.__onDeliver.remove(@:privateAccess watcher.this_onDeliver);

		var heard = 0;
		var added:Array<String> = [];
		var listener = function(_:String)
		{
			heard++;
			if (added.length >= 200) return;

			var directory = Path.join([root, "added" + added.length]);
			if (!FileSystem.exists(directory)) FileSystem.createDirectory(directory);
			added.push(directory);
			watcher.addDirectory(directory, false);
		};
		watcher.onAdd.add(listener);
		watcher.onModify.add(listener);

		var writing = true;
		var written = 0;
		var writerDone = new Lock();

		Thread.create(function()
		{
			try
			{
				while (writing && written < 4000)
				{
					File.saveContent(Path.join([busy, "file" + written + ".txt"]), "x");
					written++;
					Sys.sleep(0.001);
				}
			}
			catch (e:Dynamic) {}

			writerDone.release();
		});

		var updates = 0;
		var updateError:Dynamic = null;
		var updaterDone = new Lock();

		Thread.create(function()
		{
			var end = Sys.time() + 4;

			try
			{
				while (Sys.time() < end)
				{
					@:privateAccess watcher.this_onUpdate(0);
					updates++;
					Sys.sleep(0.005);
				}
			}
			catch (e:Dynamic)
			{
				updateError = e;
			}

			updaterDone.release();
		});

		var finished = updaterDone.wait(20);
		writing = false;
		writerDone.wait(20);

		if (!finished)
		{
			stuck.push(watcher);
			Assert.fail("the thread updating the watcher was stuck after " + updates + " updates, with " + heard + " changes heard, "
				+ added.length + " directories watched and " + written + " files added");
			return;
		}

		Assert.isNull(updateError, "updating the watcher threw " + updateError);
		Assert.isTrue(heard > 0, "no change was heard of, with " + written + " files added");

		watcher.removeDirectory(busy);
		watcher.removeDirectory(other);

		for (directory in added)
		{
			watcher.removeDirectory(directory);
		}

		clear(busy);
	}

	public function testAWatcherIsUpdatedOnlyWhileItWatches():Void
	{
		var root = Path.join([Sys.getCwd(), "FileWatcherTest"]);
		var folders = [Path.join([root, "first"]), Path.join([root, "second"])];
		for (directory in [root].concat(folders))
		{
			if (!FileSystem.exists(directory)) FileSystem.createDirectory(directory);
		}

		var watcher = new FileWatcher();
		Assert.isFalse(watcher.addDirectory(null), "null was watched");
		Assert.isFalse(watcher.addDirectory(Path.join([root, "missing"])), "a folder that does not exist was watched");
		Assert.isFalse(isUpdated(watcher), "a watcher of nothing is updated");

		if (!watcher.addDirectory(folders[0], false) || !watcher.addDirectory(folders[1], false))
		{
			watcher.dispose();
			trace("The directories could not be watched, so when a watcher is updated was not tested");
			return;
		}

		Assert.isTrue(isUpdated(watcher));
		Assert.isFalse(watcher.removeDirectory(Path.join([root, "missing"])), "a folder that was not watched was removed");
		Assert.isTrue(watcher.removeDirectory(folders[0]));
		Assert.isFalse(watcher.removeDirectory(folders[0]), "a folder was removed twice");
		Assert.isTrue(isUpdated(watcher), "removing one of two folders stopped the watcher");
		Assert.isTrue(watcher.removeDirectory(folders[1]));
		Assert.isFalse(isUpdated(watcher), "a watcher whose folders were removed is updated");

		Assert.isTrue(watcher.addDirectory(folders[0], false), "a folder could not be watched again");
		Assert.isTrue(isUpdated(watcher));

		watcher.dispose();
		watcher.dispose();
		Assert.isFalse(isUpdated(watcher), "a watcher that was disposed of is updated");
		Assert.isFalse(watcher.addDirectory(folders[0], false), "a watcher that was disposed of watched a folder");
		Assert.isFalse(watcher.removeDirectory(folders[0]));
	}

	public function testEachChangeGoesToItsEventWithItsPath():Void
	{
		var separator = #if windows "\\" #else "/" #end;
		var watcher = new FileWatcher();
		var heard = [];
		watcher.onAdd.add(function(path) heard.push("add " + path));
		watcher.onDelete.add(function(path) heard.push("delete " + path));
		watcher.onModify.add(function(path) heard.push("modify " + path));
		watcher.onMove.add(function(from, to) heard.push("move " + from + " to " + to));

		@:privateAccess
		{
			watcher.this_onChange("folder", "new.txt", 1, null);
			watcher.this_onChange("folder/", "old.txt", 2, null);
			watcher.this_onChange("folder/", "/changed.txt", 3, null);
			watcher.this_onChange("folder", "/after.txt", 4, "before.txt");
		}

		Assert.equals("add folder" + separator + "new.txt,delete folder/old.txt,modify folder/changed.txt,move folder" + separator
			+ "before.txt to folder/after.txt", heard.join(","));
		watcher.dispose();
	}

	private static function isUpdated(watcher:FileWatcher):Bool
	{
		return Application.current.onUpdate.has(@:privateAccess watcher.this_onUpdate);
	}

	private static function clear(directory:String):Void
	{
		for (name in FileSystem.readDirectory(directory))
		{
			try
			{
				FileSystem.deleteFile(Path.join([directory, name]));
			}
			catch (e:Dynamic) {}
		}
	}
	#end
}
