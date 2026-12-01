/**
	Runs one test in a copy of the application, for a test whose failure ends the process, as an exception thrown
	from inside the event loop does, so it can't take the rest of the run with it. In the copy, TestMain runs only
	the test named by `LIME_TEST_IN_CHILD`, and the copy's report says how it went.
**/
class TestChild
{
	public static inline var VARIABLE = "LIME_TEST_IN_CHILD";

	/** The test this copy of the application was started to run, or null in the run itself **/
	public static function name():String
	{
		#if sys
		var name = Sys.getEnv(VARIABLE);
		return name != null && name != "" ? name : null;
		#else
		return null;
		#end
	}

	public static function isChild():Bool
	{
		return name() != null;
	}

	#if (sys && target.threaded)
	/**
		"ok" where the test passed in a copy of the application, or how the copy ended, given `seconds`. An Android or
		iOS application can't start a process of itself, so there the test is left to the other targets, and gives "ok"
	**/
	public static function run(test:String, seconds:Float = 60):String
	{
		#if mobile
		trace("A copy of the application can't be started here, so " + test + " was not tested");
		return "ok";
		#else
		Sys.putEnv(VARIABLE, test);
		// Not programPath(): on HashLink that is the bytecode, hlboot.dat, not the program
		var process = new sys.io.Process(Sys.executablePath(), []);
		Sys.putEnv(VARIABLE, "");

		// Each stream is read on a thread, as only some targets can ask whether a process has ended
		// without waiting, and a copy that fills the stream not being read would never end
		var stdout = new sys.thread.Deque<String>();
		var stderr = new sys.thread.Deque<String>();
		for (stream in [{input: process.stdout, output: stdout}, {input: process.stderr, output: stderr}])
		{
			sys.thread.Thread.create(function()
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
		while ((output = stdout.pop(false)) == null && haxe.Timer.stamp() < end)
		{
			Sys.sleep(0.05);
		}

		if (output == null)
		{
			process.kill();
			stdout.pop(true);
			stderr.pop(true);
			process.close();
			return "the copy gave no report in " + seconds + " s";
		}

		output += stderr.pop(true);

		var ended:String;
		try
		{
			ended = "with code " + process.exitCode();
		}
		catch (e:Dynamic)
		{
			// Neko throws for a process that a signal ended
			ended = Std.string(e);
		}
		process.close();

		if (output.indexOf("results: ALL TESTS OK") > -1) return "ok";

		// Without the stack, whose frames would push the exception out of the report on HashLink
		var lines = [
			for (line in output.split("\n"))
				if (StringTools.trim(line) != "" && !StringTools.startsWith(StringTools.trim(line), "Called from")) StringTools.trim(line)
		];
		return "the copy ended " + ended + ": " + lines.slice(Std.int(Math.max(0, lines.length - 6))).join(" | ");
		#end
	}
	#end
}
