package system;

import utest.Assert;
import utest.Test;

/**
	The copies of the application the other tests run their riskier calls in. A copy that never comes back has to
	fail the test that started it, at that test's time limit, not hold up the run.
**/
class TestChildTest extends Test
{
	public function new()
	{
		super();
	}

	#if (sys && target.threaded && !mobile)
	// A copy whose main thread never gets back to the event loop, as one waiting on a collection another thread
	// holds up doesn't. On C++, Process.kill() sends such a copy SIGTERM on macOS and Linux, which SDL only notes
	// for the loop to read, so the copy went on, and so did the run's wait for the rest of what the copy would write
	public function testACopyThatNeverComesBackIsEndedAtItsTimeLimit():Void
	{
		if (TestChild.isChild())
		{
			while (true)
			{
				Sys.sleep(1);
			}
		}

		var start = haxe.Timer.stamp();
		var result = TestChild.run("testACopyThatNeverComesBackIsEndedAtItsTimeLimit", 3);
		var seconds = haxe.Timer.stamp() - start;

		Assert.equals("the copy gave no report in 3 s", result);
		Assert.isTrue(seconds < 30, "ending the copy took " + Math.round(seconds) + " s");
	}
	#end
}
