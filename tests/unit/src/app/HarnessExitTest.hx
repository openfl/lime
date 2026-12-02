package app;

import lime.app.Application;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Closes every window of the application while its test waits, as a broken window test could, which
	ends the application through `System.exit(0)` before the run's report is printed. A run cut short
	like that must not pass, or every test after it is skipped without a trace in CI (#2700).

	Only in a build with `-Dlime_test_harness_exit`, which the CI step that checks such a run fails
	makes on its own. Any other run leaves its windows open.
**/
class HarnessExitTest extends Test
{
	public function new()
	{
		super();
	}

	@:timeout(10000)
	public function testClosingTheLastWindowEndsTheRunBeforeItsReport(async:Async):Void
	{
		#if lime_test_harness_exit
		// The run starts before the application makes its window, so the test waits for it
		var checks = 0;
		var timer = new haxe.Timer(50);
		timer.run = function()
		{
			var windows = Application.current.windows;
			if (windows.length == 0 && ++checks < 100) return;
			timer.stop();

			Assert.isTrue(windows.length > 0, "the application made no window to close");

			for (window in windows.copy())
			{
				window.close();
			}

			// The application ends while this test waits, so the run never gets to its report
			haxe.Timer.delay(function()
			{
				Assert.fail("the application went on running once its last window was closed");
				async.done();
			}, 5000);
		};
		#else
		Assert.pass();
		async.done();
		#end
	}
}
