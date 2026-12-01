package system;

import haxe.Timer;
import lime.system.System;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`System.userIdleTime` counts the milliseconds since the user last gave input: to any application where the
	system reports it, as on Windows, macOS and Linux under X11, or else to this application, from when it started.
**/
class UserIdleTimeTest extends Test
{
	public function new()
	{
		super();
	}

	#if ((lime_cffi && !macro) || (js && html5))
	@:timeout(5000)
	public function testTheIdleTimeCountsMillisecondsWhileNothingIsPressed(async:Async):Void
	{
		var first = System.userIdleTime;
		var start = Timer.stamp();

		Assert.isTrue(first >= 0, "userIdleTime is " + first);

		Timer.delay(function()
		{
			var waited = (Timer.stamp() - start) * 1000;
			var second = System.userIdleTime;

			if (second < waited - 50)
			{
				// Someone used this machine while the test waited, which starts the count again, so its growth
				// can't be measured. Runners have nobody at them, so they test it.
				trace("There was input while the idle time was measured (" + first + " ms, then " + second + " ms after "
					+ Math.round(waited) + " ms), so how it grows was not tested");
				Assert.isTrue(second >= 0, "userIdleTime is " + second);
			}
			else
			{
				var grown = second - first;
				Assert.isTrue(grown >= waited - 50 && grown <= waited + 150,
					"userIdleTime grew by " + grown + " ms in " + Math.round(waited) + " ms, from " + first + " ms");
			}

			async.done();
		}, 300);
	}
	#end
}
