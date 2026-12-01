package app;

#if (js && html5)
import haxe.Timer;
import lime.app.Application;
import lime.app.FrameOptions;
import lime.system.ThreadPool;
import lime.system.WorkOutput;
import lime.system.WorkOutput.ThreadMode;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	How often an HTML5 application updates: on the browser's animation frames, at most once each,
	at the frame rate, or at the idle frame rate until a frame is asked for.

	`Window.frameRate` and `FrameOptions.idleFrameRate` say what the rate is, the 8.4.0 changelog
	that 0 updates on every animation frame and that 60 fps is paced right, and `Application.onUpdate`
	and `frameDeltaTime` what each update is given. FrameLoopTest checks the same on native targets,
	and none of it runs in a browser.

	Counts are of updates against the animation frames the browser ran in the same time, so a page
	that runs slowly, as a headless one on a busy machine does, has fewer of both.
**/
class HTML5FrameRateTest extends Test
{
	public function new()
	{
		super();
	}

	#if (js && html5)
	private var cleanups:Array<Void->Void> = [];

	public function teardown():Void
	{
		for (cleanup in cleanups) cleanup();
		cleanups = [];
	}

	/** The 8.4.0 changelog: an application with a frame rate of 0 updates on every animation frame **/
	@:timeout(10000)
	public function testAFrameRateOf0UpdatesOnEveryAnimationFrame(async:Async):Void
	{
		withWindow(function()
		{
			setFrameRate(0);

			count(1000, function(frames, updates, _)
			{
				Assert.isTrue(frames >= 10, "only " + frames + " animation frames came in a second");
				Assert.isTrue(Math.abs(updates - frames) <= 2, "at a frame rate of 0 there were " + updates + " updates in " + frames + " animation frames");
				async.done();
			});
		});
	}

	/**
		A frame rate is a cap (#2241): at 60 every animation frame of a 60 Hz display updates, and at
		120 there is still no more than one update for each.
	**/
	@:timeout(15000)
	public function testAFrameRateAtOrAboveTheDisplaysUpdatesOnEveryAnimationFrame(async:Async):Void
	{
		withWindow(function()
		{
			displayInterval(function(interval)
			{
				if (interval < 15 || interval > 18.5)
				{
					trace("The browser's animation frames come every " + round(interval) + " ms here, not at 60 Hz, so 60 fps pacing was not tested");
					Assert.pass();
					async.done();
					return;
				}

				setFrameRate(60);

				count(1000, function(frames, updates, _)
				{
					Assert.isTrue(updates >= frames - 3, "at 60 fps on a 60 Hz display there were " + updates + " updates in " + frames + " animation frames");

					setFrameRate(120);

					count(1000, function(frames, updates, _)
					{
						Assert.isTrue(updates >= frames - 3 && updates <= frames + 1, "at 120 fps on a 60 Hz display there were " + updates + " updates in "
							+ frames + " animation frames");
						async.done();
					});
				});
			});
		});
	}

	/** Below the display's rate, every other animation frame at 30 fps on 60 Hz, evenly (#2241) **/
	@:timeout(15000)
	public function testAFrameRateOfHalfTheDisplaysUpdatesOnEveryOtherAnimationFrame(async:Async):Void
	{
		withWindow(function()
		{
			displayInterval(function(interval)
			{
				if (interval < 15 || interval > 18.5)
				{
					trace("The browser's animation frames come every " + round(interval) + " ms here, not at 60 Hz, so 30 fps pacing was not tested");
					Assert.pass();
					async.done();
					return;
				}

				setFrameRate(30);

				count(1500, function(frames, updates, times)
				{
					var ratio = updates / frames;
					Assert.isTrue(ratio >= 0.4 && ratio <= 0.6, "at 30 fps on a 60 Hz display there were " + updates + " updates in " + frames
						+ " animation frames");

					var gap = median(intervals(times));
					Assert.isTrue(gap >= 28 && gap <= 40, "and the usual time between them was " + round(gap) + " ms");
					async.done();
				});
			});
		});
	}

	/**
		A frame was due 2 ms early, so a cap whose period was within 2 ms of the display's let every animation
		frame through: 120 fps on a 144 Hz display ran at 144, and 100 fps on 120 Hz at 120 (#2621). The frames
		are given a steady display's times, which a real page's frames are too uneven to show. Each frame that is
		due dispatches the application's onUpdate and every window's onRender, the first with a delta of up to a
		minute, which listeners other tests left see too
	**/
	public function testACapJustBelowTheDisplaysRateIsApplied():Void
	{
		var backend:Dynamic = @:privateAccess Application.current.__backend;
		var application:Dynamic = Application.current;
		var window = Application.current.window;
		var previousRate = window.frameRate;
		// What the frames change, put back after them
		var saved = {
			nextUpdate: backend.nextUpdate,
			lastUpdate: backend.lastUpdate,
			deltaRemainder: backend.deltaRemainder,
			lastDelivery: backend.lastDelivery,
			deliveryRequested: backend.deliveryRequested,
			frameRequested: backend.frameRequested,
			frameDeltaTime: application.frameDeltaTime
		};
		// Each frame asks for the next animation frame, and each of those would start a loop of its own for the
		// rest of the page's life, so for these the request goes to a stand-in
		var requestAnimationFrame:Dynamic = js.Syntax.code("window.requestAnimationFrame");
		js.Syntax.code("window.requestAnimationFrame = function() { return 0; }");

		function restore():Void
		{
			js.Syntax.code("window.requestAnimationFrame = {0}", requestAnimationFrame);
			window.frameRate = previousRate;
			backend.nextUpdate = saved.nextUpdate;
			backend.lastUpdate = saved.lastUpdate;
			backend.deltaRemainder = saved.deltaRemainder;
			backend.lastDelivery = saved.lastDelivery;
			backend.deliveryRequested = saved.deliveryRequested;
			backend.frameRequested = saved.frameRequested;
			application.frameDeltaTime = saved.frameDeltaTime;
		}

		var updates = 0;
		// Later than any real frame, and all in one task, so none comes between them
		var start:Float = js.Browser.window.performance.now() + 60000;

		try
		{
			for (pair in [[120, 144], [100, 120]])
			{
				var cap = pair[0];
				var refresh = pair[1];
				window.frameRate = cap;
				updates = 0;

				// Two seconds on from the last, so each starts afresh
				start += 2000;
				for (i in 0...refresh)
				{
					// A frame that updates is the one the next is timed from
					var time = start + i * 1000 / refresh;
					backend.handleApplicationEvent(time);
					if (backend.lastUpdate == time) updates++;
				}

				Assert.isTrue(updates <= cap + 1, "at " + cap + " fps on a " + refresh + " Hz display there were " + updates + " updates in a second");
			}
		}
		catch (e:Dynamic)
		{
			restore();
			throw e;
		}

		restore();
	}

	/**
		`Application.frameDeltaTime`: `onUpdate` "gives the same time rounded to whole milliseconds,
		carrying what it rounds off to the next update", so its times add up to the time that passed,
		as `frameDeltaTime`'s do. Only Flash and AIR are said to give whole milliseconds.
	**/
	@:timeout(10000)
	public function testTheTimesUpdatesAreGivenAddUpToTheTimeThatPassed(async:Async):Void
	{
		withWindow(function()
		{
			setFrameRate(0);

			var application = Application.current;
			var given = 0;
			var measured = 0.0;
			var updates = 0;
			var listener = function(deltaTime:Int)
			{
				// The first is from an update before this one began
				if (++updates == 1) return;
				given += deltaTime;
				measured += application.frameDeltaTime;
			};

			// Settled at the new rate first
			waitFrames(5, function()
			{
				application.onUpdate.add(listener);
				cleanups.push(function() application.onUpdate.remove(listener));

				Timer.delay(function()
				{
					application.onUpdate.remove(listener);
					Assert.isTrue(updates > 10, "only " + updates + " updates came in a second");
					Assert.isTrue(Math.abs(given - measured) <= 1.5, "over " + (updates - 1) + " updates onUpdate gave " + given + " ms, where frameDeltaTime added up to "
						+ round(measured) + " ms");
					async.done();
				}, 1000);
			});
		});
	}

	/** `FrameOptions.idleFrameRate`: frames come that seldom for as long as none is asked for **/
	@:timeout(10000)
	public function testAnIdleFrameRateHoldsFramesUntilOneIsAskedFor(async:Async):Void
	{
		withWindow(function()
		{
			setFrameRate(60);
			setIdleFrameRate(5);

			count(1600, function(frames, updates, _)
			{
				var rate = updates / 1.6;
				// At most a little over the idle frame rate, far below the 60 it would be without it. soak.py runs native
				// builds only, so the floor of 3 is held only in a browser build made by hand with lime_strict_timing
				Assert.isTrue(rate >= StrictTiming.atLeast(3, 1.5) && rate <= 7, "at 60 fps with an idle frame rate of 5 there were " + round(rate) + " updates a second, in "
					+ frames + " animation frames");
				async.done();
			}, 2);
		});
	}

	/**
		`Application.requestFrame()`: a frame that is asked for "comes as soon as the frame rate allows",
		so on the next animation frame, not at the next idle one. Several requests before it give one frame.
	**/
	@:timeout(15000)
	public function testAFrameAskedForComesOnTheNextAnimationFrameAndOnlyOnce(async:Async):Void
	{
		withWindow(function()
		{
			var application = Application.current;
			setFrameRate(60);
			setIdleFrameRate(1);

			var update = 0;
			var asked = 0.0;
			var after:Array<Float> = [];
			var listener:Int->Void = null;
			listener = function(_)
			{
				// The first can be one that was due before the idle frame rate was set
				if (++update < 2) return;

				if (update == 2)
				{
					// From a timer, between frames, so all five are in before the frame can come
					Timer.delay(function()
					{
						asked = Timer.stamp();
						for (i in 0...5) application.requestFrame();
					}, 150);
					return;
				}

				after.push(Timer.stamp());
				if (after.length < 2) return;

				application.onUpdate.remove(listener);
				var waited = (after[0] - asked) * 1000;
				var gap = (after[1] - after[0]) * 1000;
				Assert.isTrue(asked > 0 && after[0] >= asked, "an update came before the frame was asked for");
				// The next idle frame is 850 ms away; the bound leaves room for a page held up a moment
				Assert.isTrue(waited < 400, "the frame asked for came " + round(waited) + " ms later, with an idle frame rate of 1");
				Assert.isTrue(gap >= 600, "five requests for a frame gave updates " + round(gap) + " ms apart, with an idle frame rate of 1");
				async.done();
			};

			application.onUpdate.add(listener);
			cleanups.push(function() application.onUpdate.remove(listener));
		});
	}

	/**
		`FrameOptions.idleFrameRate`: "the work of a `lime.system.ThreadPool` ... deliver[s] as [it] would
		with frames coming", in a web worker and on the main thread. The job starts just after an idle
		frame, so the next is two seconds away.
	**/
	@:timeout(20000)
	public function testAThreadPoolsJobIsHeardOfWhenItEndsWithAnIdleFrameRate(async:Async):Void
	{
		withWindow(function()
		{
			var application = Application.current;
			setFrameRate(60);
			setIdleFrameRate(0.5);

			var modes:Array<ThreadMode> = [SINGLE_THREADED, MULTI_THREADED];
			var next:Void->Void = null;
			next = function()
			{
				if (modes.length == 0)
				{
					async.done();
					return;
				}

				var mode = modes.shift();
				var name = mode == MULTI_THREADED ? "web worker's" : "main thread's";
				// A worker that has run a job before, so starting one is not what is timed. The first job
				// a page sends a worker may never complete (see HTML5ThreadPoolTest), so it isn't waited on long.
				var pool = new ThreadPool(0, 1, mode);
				var warm = false;
				var timed = function()
				{
					if (warm) return;
					warm = true;

					afterAnUpdate(function()
					{
						var started = Timer.stamp();
						var heard = -1.0;
						pool.onComplete.removeAll();
						pool.onComplete.add(function(_) heard = (Timer.stamp() - started) * 1000);
						pool.run(finishAtOnce, {});

						Timer.delay(function()
						{
							Assert.isTrue(heard >= 0 && heard < 500, "a " + name + " job that ended at once was heard of "
								+ (heard < 0 ? "not at all in 1.5 s" : round(heard) + " ms later") + ", with an idle frame rate of 0.5");
							next();
						}, 1500);
					});
				};
				pool.onComplete.add(function(_) timed());
				pool.run(finishAtOnce, {});
				Timer.delay(timed, 3000);
			};

			next();
		});
	}

	// Helpers

	private static function finishAtOnce(state:Dynamic, output:WorkOutput):Void
	{
		output.sendComplete(1);
	}

	/** The tests can start before the application has made its window **/
	private static function withWindow(done:Void->Void):Void
	{
		if (Application.current.window != null) done();
		else Timer.delay(withWindow.bind(done), 50);
	}

	private function setFrameRate(value:Float):Void
	{
		var window = Application.current.window;
		var previous = window.frameRate;
		window.frameRate = value;
		cleanups.push(function() window.frameRate = previous);
	}

	private function setIdleFrameRate(value:Float):Void
	{
		var application = Application.current;
		var previous:FrameOptions = application.frameOptions;
		var options:FrameOptions = application.frameOptions;
		options.idleFrameRate = value;
		application.frameOptions = options;
		cleanups.push(function() application.frameOptions = previous);
	}

	/**
		Counts the browser's animation frames and the application's updates over `ms`, after `settle`
		updates at the new rate, and gives the time of each update in seconds
	**/
	private function count(ms:Int, done:Int->Int->Array<Float>->Void, settle:Int = 5):Void
	{
		var application = Application.current;
		var frames = 0;
		var updates = 0;
		var times:Array<Float> = [];
		var counting = false;
		var running = true;
		cleanups.push(function() running = false);

		var frame:Float->Void = null;
		frame = function(_)
		{
			if (!running) return;
			if (counting) frames++;
			js.Browser.window.requestAnimationFrame(frame);
		};

		var listener = function(_:Int)
		{
			if (!counting) return;
			updates++;
			times.push(Timer.stamp());
		};

		waitFrames(settle, function()
		{
			application.onUpdate.add(listener);
			cleanups.push(function() application.onUpdate.remove(listener));
			counting = true;
			js.Browser.window.requestAnimationFrame(frame);

			Timer.delay(function()
			{
				counting = false;
				running = false;
				application.onUpdate.remove(listener);
				done(frames, updates, times);
			}, ms);
		});
	}

	/** The usual time between the browser's animation frames, in milliseconds **/
	private function displayInterval(done:Float->Void):Void
	{
		var stamps:Array<Float> = [];
		var frame:Float->Void = null;
		frame = function(time:Float)
		{
			stamps.push(time);
			if (stamps.length < 40) js.Browser.window.requestAnimationFrame(frame);
			else done(median([for (i in 1...stamps.length) stamps[i] - stamps[i - 1]]));
		};
		js.Browser.window.requestAnimationFrame(frame);
	}

	private static function afterAnUpdate(done:Void->Void):Void
	{
		var listener:Int->Void = null;
		listener = function(_)
		{
			Application.current.onUpdate.remove(listener);
			done();
		};
		Application.current.onUpdate.add(listener);
	}

	private static function waitFrames(count:Int, done:Void->Void):Void
	{
		var frames = 0;
		var listener:Int->Void = null;
		listener = function(_:Int)
		{
			if (++frames >= count)
			{
				Application.current.onUpdate.remove(listener);
				done();
			}
		};
		Application.current.onUpdate.add(listener);
	}

	private static function intervals(times:Array<Float>):Array<Float>
	{
		return [for (i in 1...times.length) (times[i] - times[i - 1]) * 1000];
	}

	private static function median(values:Array<Float>):Float
	{
		if (values.length == 0) return 0;
		var sorted = values.copy();
		sorted.sort(function(a, b) return a < b ? -1 : (a > b ? 1 : 0));
		return sorted[Std.int(sorted.length / 2)];
	}

	private static function round(value:Float):Float
	{
		return Math.round(value * 10) / 10;
	}
	#end
}
