package lime.tools;

import haxe.io.Bytes;
import haxe.io.Input;
import haxe.io.Output;
import hxp.Log;
import hxp.Path;
import hxp.System;
import sys.FileSystem;
import sys.io.Process;
#if haxe4
import sys.thread.Lock;
import sys.thread.Thread;
#else
import neko.vm.Lock;
import neko.vm.Thread;
#end

/**
	What `-watch` does: runs a command, and runs it again whenever a Haxe source
	file in the given directories is added, changed or removed. A run that is
	still going when a file changes is stopped first, with what it started, as
	`lime test` keeps running while it serves or runs the application.

	Dot files and folders are left out, and folders that can't be read, as the
	Node.js watcher Lime bundled until 8.4.0 left them out.
**/
class SourceWatcher
{
	/**
		The directories this watcher looks in, with the folders in them.
	**/
	public var directories(default, null):Array<String>;

	private var files:Map<String, String>;

	/**
		Creates a watcher of the Haxe source files in `directories`, taking note
		of them as they are now, so that `poll` reports what changes after.
	**/
	public function new(directories:Array<String>)
	{
		this.directories = directories;
		files = scan();
	}

	/**
		Runs `command`, then looks at the directories every `interval` seconds,
		and runs it again after a source file changes. It returns only when the
		process is ended.
	**/
	public static function watch(command:String, args:Array<String>, directories:Array<String>, interval:Float = 0.5):Void
	{
		for (directory in directories)
		{
			Log.info("> Watching " + directory);
		}

		var watcher = new SourceWatcher(directories);
		var process = run(command, args);

		while (true)
		{
			Sys.sleep(interval);

			if (watcher.poll())
			{
				// An editor may save several files one after another
				Sys.sleep(0.1);
				watcher.poll();

				stop(process);
				Log.info("> Rebuilding...");
				process = run(command, args);
			}
		}
	}

	/**
		Whether a source file was added, changed or removed since the last call,
		or since this watcher was made.
	**/
	public function poll():Bool
	{
		var current = scan();
		var changed = false;

		for (path in current.keys())
		{
			if (files.get(path) != current.get(path))
			{
				changed = true;
				break;
			}
		}

		if (!changed)
		{
			for (path in files.keys())
			{
				if (!current.exists(path))
				{
					changed = true;
					break;
				}
			}
		}

		files = current;
		return changed;
	}

	/**
		Each Haxe source file in the directories, with when it last changed and
		its size.
	**/
	public function scan():Map<String, String>
	{
		var result = new Map<String, String>();
		var visited = new Map<String, Bool>();

		for (directory in directories)
		{
			scanDirectory(directory, result, visited);
		}

		return result;
	}

	/**
		Runs `command` with `args`, each passed whole, or with no `args`, runs
		`command` through the shell. What it prints is passed on.
	**/
	public static function run(command:String, args:Array<String> = null):SourceWatcherRun
	{
		return new SourceWatcherRun(command, args);
	}

	/**
		Ends a run that `run` started, and what it started, if it is still going.
	**/
	public static function stop(run:SourceWatcherRun):Void
	{
		if (run == null) return;

		// Only a run that hasn't ended: the number of one that has may be another process's by now
		if (!run.ended)
		{
			killTree(run.process.getPid());
		}

		run.close();
	}

	private static function killTree(pid:Int):Void
	{
		if (System.hostPlatform == WINDOWS)
		{
			System.runProcess("", "taskkill", ["/PID", Std.string(pid), "/T", "/F"], true, true, true);
		}
		else
		{
			// The whole tree is found first: once a process ends, what it started can't be found from it
			var tree = [pid];
			var i = 0;

			while (i < tree.length)
			{
				var children = System.runProcess("", "pgrep", ["-P", Std.string(tree[i])], true, true, true);

				if (children != null)
				{
					for (line in children.split("\n"))
					{
						var child = Std.parseInt(StringTools.trim(line));
						if (child != null && tree.indexOf(child) == -1) tree.push(child);
					}
				}

				i++;
			}

			System.runProcess("", "kill", ["-9"].concat([for (id in tree) Std.string(id)]), true, true, true);
		}
	}

	@:allow(lime.tools.SourceWatcherRun)
	private static function pipe(input:Input, output:Output):Void
	{
		Thread.create(function()
		{
			var buffer = Bytes.alloc(4096);

			try
			{
				while (true)
				{
					var length = input.readBytes(buffer, 0, buffer.length);

					if (length > 0)
					{
						output.writeBytes(buffer, 0, length);
						output.flush();
					}
				}
			}
			catch (e:Dynamic) {}
		});
	}

	private static function scanDirectory(directory:String, result:Map<String, String>, visited:Map<String, Bool>):Void
	{
		// A folder reached again through a link is not read twice, nor forever
		var fullPath = try FileSystem.fullPath(directory) catch (e:Dynamic) directory;
		if (fullPath == null || visited.exists(fullPath)) return;
		visited.set(fullPath, true);

		var entries = try FileSystem.readDirectory(directory) catch (e:Dynamic) null;
		if (entries == null) return;

		for (entry in entries)
		{
			if (StringTools.startsWith(entry, ".")) continue;

			var path = Path.combine(directory, entry);

			try
			{
				if (FileSystem.isDirectory(path))
				{
					scanDirectory(path, result, visited);
				}
				else if (Path.extension(entry) == "hx")
				{
					var stat = FileSystem.stat(path);
					result.set(path, stat.mtime.getTime() + ":" + stat.size);
				}
			}
			catch (e:Dynamic) {}
		}
	}
}

/**
	A command `SourceWatcher` runs. A thread waits for it, as Neko can't ask a
	process whether it has ended without waiting for it.
**/
class SourceWatcherRun
{
	/**
		The process running the command.
	**/
	public var process(default, null):Process;
	/**
		Whether the process has ended.
	**/
	public var ended(default, null):Bool = false;
	/**
		The process's exit code once it has ended, or `null` before then or when
		it can't be read.
	**/
	public var exitCode(default, null):Null<Int> = null;

	private var waited:Lock;

	/**
		Starts `command` with `args`, each passed whole, or through the shell when
		there are no `args`, and passes what it prints on to this process's
		output.
	**/
	public function new(command:String, args:Array<String> = null)
	{
		process = new Process(command, args);
		SourceWatcher.pipe(process.stdout, Sys.stdout());
		SourceWatcher.pipe(process.stderr, Sys.stderr());

		waited = new Lock();
		Thread.create(function()
		{
			try
			{
				exitCode = process.exitCode();
			}
			catch (e:Dynamic) {}

			ended = true;
			waited.release();
		});
	}

	/**
		Closes the process once it has ended, waiting up to ten seconds for that.
		A process still running then is left open.
	**/
	public function close():Void
	{
		// The wait ends once the process has, and the process is only closed after it
		if (waited.wait(10))
		{
			process.close();
		}
	}
}
