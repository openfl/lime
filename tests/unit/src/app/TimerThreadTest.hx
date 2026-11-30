package app;

#if (lime_cffi && !macro && desktop && (cpp || hl || neko))
import haxe.Timer;
import lime.app.Application;
import sys.thread.Mutex;
import sys.thread.Thread;
#end
import utest.Assert;
import utest.Test;

/**
	Timers made on other threads while the main thread runs the timers that are due.

	Lime's `haxe.Timer` adds itself to the list of running timers as it is made, and the main thread walks that list in
	every update and replaces it with a filtered copy when a timer has stopped. The loop is woken for a timer made on
	another thread, so making one there is meant to work. A list the threads have damaged can stop the main thread, so
	the timers are made in a copy of the application.
**/
class TimerThreadTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && desktop && (cpp || hl || neko))
	private static inline var CHILD = "LIME_TEST_TIMER_THREADS";
	private static inline var THREADS = 4;
	private static inline var TIMERS = 400;

	// The constructor pushed onto the running timers with no lock, while the main thread filtered the list, so a timer
	// made on another thread could land on the list being replaced and never run, and the list could lose one or hold
	// a null as it grew, which stopped the main thread on HashLink, or throw $ablit as it was made on Neko (#2628).
	// Every timer made on another thread is made, and runs. The issue also allows documenting that timers are made on
	// the main thread only, which fails this test: it holds Lime to timers that can be made on any thread
	public function testEveryTimerMadeOnAnotherThreadRuns():Void
	{
		// The copy gives its count after 25 seconds at most, so one still running at 40 is stuck
		var child = ChildProcess.run([CHILD => "1"], 40);
		var output = child.output;

		var unfinished = ~/unfinished (\d+)/;
		if (unfinished.match(output))
		{
			Assert.fail(THREADS + " threads made only " + unfinished.matched(1) + " of their " + (THREADS * TIMERS) + " timers in 25 seconds");
			return;
		}

		var said = ~/timers (\d+) of (\d+), (\d+) threw ?([^\r\n]*)/;
		if (!said.match(output))
		{
			Assert.fail("the copy making timers on " + THREADS + " threads said nothing, and "
				+ (child.finished ? "ended with code " + child.code : "was still running after 40 seconds") + ": " + lastLine(output));
			return;
		}

		var fired = Std.parseInt(said.matched(1));
		var made = Std.parseInt(said.matched(2));
		var threw = Std.parseInt(said.matched(3));
		Assert.equals(0, threw, threw + " of the " + (THREADS * TIMERS) + " timers made on " + THREADS + " other threads threw as they were made: " + said.matched(4));
		Assert.equals(made, fired, (made - fired) + " of the " + made + " timers made on " + THREADS + " other threads never ran");
	}

	/** Whether this is a copy of the application started to make timers on other threads **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode != null && mode != "";
	}

	/**
		In the copy: makes the timers on other threads while the application runs, and says how many ran once the
		threads are done and every timer has run, or none has for two seconds. Updates, not a timer, keep the count,
		as a timer of its own could be lost the same way.
	**/
	public static function startChild(application:Application):Void
	{
		var fired = 0;
		var made = 0;
		var threw = 0;
		var error = "";
		var finished = 0;
		var lock = new Mutex();

		for (t in 0...THREADS)
		{
			Thread.create(function()
			{
				for (i in 0...TIMERS)
				{
					// Callbacks run on the main thread. A timer that throws as it is made isn't counted as made
					var thrown:Dynamic = null;
					try
					{
						Timer.delay(function() fired++, 0);
					}
					catch (e:Dynamic)
					{
						thrown = e;
					}

					lock.acquire();
					if (thrown == null) made++;
					else
					{
						threw++;
						error = Std.string(thrown);
					}
					lock.release();

					// Spread over a few frames of updates, each of which filters out the timers that ran
					if (i % 50 == 49) Sys.sleep(0.02);
				}

				lock.acquire();
				finished++;
				lock.release();
			});
		}

		var start = Timer.stamp();
		var lastChange = start;
		var lastFired = -1;

		application.onUpdate.add(function(_)
		{
			lock.acquire();
			var done = finished == THREADS;
			var total = made;
			var thrown = threw;
			var last = error;
			lock.release();

			var now = Timer.stamp();
			if (fired != lastFired)
			{
				lastFired = fired;
				lastChange = now;
			}

			if (!done && now - start < 25) return;
			if (done && fired < total && now - lastChange < 2) return;

			var stdout = Sys.stdout();
			// Timers made in the last moments may not have run yet, so the count is given once the threads are done
			stdout.writeString(done ? "timers " + fired + " of " + total + ", " + thrown + " threw " + last + "\n" : "unfinished " + total + "\n");
			stdout.flush();
			Sys.exit(0);
		});
	}

	private static function lastLine(output:String):String
	{
		var lines = [for (line in StringTools.trim(output).split("\n")) if (StringTools.trim(line) != "") StringTools.trim(line)];
		return lines.length > 0 ? lines[lines.length - 1] : "";
	}
	#end
}
