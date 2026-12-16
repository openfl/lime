#if (sys && !macro)
import sys.io.Process;
import sys.thread.Deque;
import sys.thread.Thread;
#end

/**
	A copy of the test application, for the tests whose calls may crash, hang, or leave state for the
	rest of the run. Each test's hook in `TestMain` has the copy do what the environment names.
**/
class ChildProcess
{
	#if (sys && !macro)
	/**
		Starts a copy of the application, with what it reads from the environment as it is now. On HashLink
		the program is hl, which looks for its bytecode in the working directory unless it is given it, and
		on macOS Lime has moved the working directory to the bundle's Resources folder by then, so the copy
		is given its bytecode.
	**/
	public static function start():Process
	{
		// Not programPath() alone: on HashLink that is the bytecode, hlboot.dat, not the program
		#if hl
		var bytecode = Sys.programPath();
		if (bytecode != null && bytecode != Sys.executablePath()) return new Process(Sys.executablePath(), [bytecode]);
		#end
		return new Process(Sys.executablePath(), []);
	}

	/**
		Ends a copy that is still running. On C++, `Process.kill()` sends SIGTERM where there are signals,
		which SDL takes for the application and hands to its event loop as a request to quit, so a copy whose
		main thread is stuck never ends, and neither does the wait for the rest of its output. SIGKILL ends it.
	**/
	public static function end(process:Process):Void
	{
		if (Sys.systemName() == "Windows")
		{
			process.kill();
		}
		else
		{
			Sys.command("kill", ["-KILL", Std.string(process.getPid())]);
		}
	}

	/**
		Starts a copy with `environment` set, and gives what it wrote and how it ended. A copy still
		running after `seconds` is killed, so a hang fails its test instead of stopping the run, and
		`finished` is false.
	**/
	public static function run(environment:Map<String, String>, seconds:Float):{output:String, code:Int, finished:Bool}
	{
		for (name in environment.keys())
		{
			Sys.putEnv(name, environment.get(name));
		}

		var process = start();

		// Haxe 4.2 can't unset a variable, and the hooks take "" as unset
		for (name in environment.keys())
		{
			Sys.putEnv(name, "");
		}

		// Each stream is read on a thread, as only some targets can ask whether a process has ended without waiting,
		// and a copy that filled the stream no one read would wait on it until it was killed
		var read = new Deque<String>();
		var errors = new Deque<String>();
		for (stream in [{input: process.stdout, output: read}, {input: process.stderr, output: errors}])
		{
			Thread.create(function()
			{
				var text = "";
				try
				{
					text = stream.input.readAll().toString();
				}
				catch (_:Dynamic) {}
				stream.output.add(text);
			});
		}

		var output:String = null;
		var end = haxe.Timer.stamp() + seconds;
		while ((output = read.pop(false)) == null && haxe.Timer.stamp() < end)
		{
			Sys.sleep(0.05);
		}

		var finished = output != null;
		if (!finished)
		{
			ChildProcess.end(process);
			output = read.pop(true);
		}

		// What it wrote to stderr after what it wrote to stdout, where a crash's message is
		output += errors.pop(true);
		var code = finished ? process.exitCode() : -1;
		process.close();
		return {output: output, code: code, finished: finished};
	}
	#end
}
