package app;

import haxe.Timer;
import lime.app.Application;
import utest.Assert;
import utest.Async;
import utest.Test;

class ApplicationTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	private var idleTimeChanged:Bool = false;
	// The window events that came while counting, which the failures give
	private var windowEvents:String = "";
	// The share of a processor the application used while its minimised updates were counted
	private var minimisedProcessorUse:Float = 0;
	private var previousIdleCallback:Void->Void;

	public function teardown():Void
	{
		restoreIdleTime();
	}

	@:timeout(5000)
	public function testTheTimeBeforeAFrameIsReported(async:Async):Void
	{
		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		previousIdleCallback = @:privateAccess backend.__idleCallback;
		idleTimeChanged = true;

		// Frames this far apart leave idle time however long a frame takes here
		backend.configureFrameTiming(application.frameProfile, 10, application.frameOptions);

		@:privateAccess backend.__setIdleCallback(function()
		{
			var remaining = @:privateAccess backend.applicationEventInfo.deltaTime;
			restoreIdleTime();

			// The tests go on from here, so they leave the wait for a frame first
			Timer.delay(function()
			{
				Assert.isTrue(remaining >= 1, "an idle event left " + remaining + " ms before the frame");
				async.done();
			}, 1);
		});
	}

	// While every window is minimised, frames come at backgroundFrameRate, 30 by default,
	// however fast the application asks for them. The counts are per second of time
	// measured, as a timer's second may run long on a busy machine. macOS, which saves energy
	// for an application nobody can see, may give fewer, as FrameOptions says, so there only
	// the cap is held, and that frames still come.
	@:timeout(15000)
	public function testAMinimisedApplicationUpdatesAtItsBackgroundFrameRate(async:Async):Void
	{
		countMinimisedUpdates(null, function(count)
		{
			if (count < 0)
			{
				async.done();
				return;
			}

			// 10 where lime_strict_timing is set, and 5 elsewhere, as an Intel macOS runner gave 9 on HashLink. 5 still
			// tells frames coming at a fraction of the cap from an application that got none or one
			var floor = floorOf(Std.int(StrictTiming.atLeast(10, 5)), 1);
			Assert.isTrue(count >= floor && count <= 40, "a minimised application asking for 120 frames a second updated " + count + " times in a second; window events:" + windowEvents);
			async.done();
		});
	}

	@:timeout(15000)
	public function testABackgroundFrameRateOfItsOwnIsKept(async:Async):Void
	{
		countMinimisedUpdates(withBackgroundFrameRate(10), function(count)
		{
			// 4 where lime_strict_timing is set, and 2 elsewhere, in proportion to the default rate's floors: the Intel
			// macOS runner's 9 of 30 would be 3 of 10
			var floor = floorOf(Std.int(StrictTiming.atLeast(4, 2)), 1);
			if (count >= 0) Assert.isTrue(count >= floor && count <= 14, "with a background frame rate of 10, a minimised application updated " + count + " times in a second; window events:" + windowEvents);
			async.done();
		});
	}

	@:timeout(15000)
	public function testABackgroundFrameRateOf0KeepsTheFullRate(async:Async):Void
	{
		countMinimisedUpdates(withBackgroundFrameRate(0), function(count)
		{
			// Above the default cap of 30, but well below 120. macOS slows a minimised application on its
			// own, and minimised Intel runners have given 79, 42, 31 and 30, so there the count can't tell no
			// cap from the default one. It still shows that 0 isn't taken as a cap of its own: it is well
			// above what testABackgroundFrameRateOfItsOwnIsKept allows a cap of 10.
			var floor = floorOf(36, 20);
			if (count >= 0) Assert.isTrue(count >= floor, "with a background frame rate of 0, a minimised application asking for 120 frames a second updated " + count + " times in a second");
			async.done();
		});
	}

	// The uncap modes start each frame as the last one ends, which uses a whole processor. A
	// minimised application's frames are still held to its background frame rate, and between them
	// it sleeps as any other does. Five frames a second, so that what the frames themselves cost
	// is little beside the waits between them.
	@:timeout(15000)
	public function testAMinimisedApplicationWaitsForItsFramesInTheHardUncapMode(async:Async):Void
	{
		var options = withBackgroundFrameRate(5);
		options.uncapMode = lime.app.UncapMode.HARD;

		countMinimisedUpdates(options, function(count)
		{
			if (count >= 0)
			{
				Assert.isTrue(count >= 2 && count <= 8, "with a background frame rate of 5, a minimised application in the hard uncap mode updated " + count + " times in a second; window events:" + windowEvents);
				Assert.isTrue(minimisedProcessorUse < 0.6, "a minimised application in the hard uncap mode, updating " + count + " times a second, used "
					+ Math.round(minimisedProcessorUse * 100) + "% of a processor");
			}

			async.done();
		});
	}

	/**
		The least a test's count may be: `usual`, or on macOS, which slows an application nobody can
		see on its own, `slowed`. Those floors couldn't tell a background frame rate of 0 from the
		default cap, or a cap far below the one asked for (#2653), so where LIME_TEST_APP_NAP is "off",
		as where CI turns App Nap off with NSAppSleepDisabled, macOS has the usual floors too.
	**/
	private static function floorOf(usual:Int, slowed:Int):Int
	{
		#if mac
		if (Sys.getEnv("LIME_TEST_APP_NAP") == "off") return usual;
		if (!saidAppNap) trace("LIME_TEST_APP_NAP is not off, so the background frame rates were held to macOS's lower floors");
		saidAppNap = true;
		return slowed;
		#else
		return usual;
		#end
	}

	private static var saidAppNap = false;

	private static function withBackgroundFrameRate(rate:Float):lime.app.FrameOptions
	{
		var options = Application.current.frameOptions;
		options.backgroundFrameRate = rate;
		return options;
	}

	// Minimises every window, asks for 120 frames a second with options, and gives
	// how many updates a second came after, or -1 where windows can't be
	// minimised here. Everything is put back before done is called. A window is
	// minimised once its onMinimize comes: the minimized property says so as
	// soon as it is set, even where nothing minimises it, as on X11 without a
	// window manager.
	private function countMinimisedUpdates(options:lime.app.FrameOptions, done:Int->Void):Void
	{
		#if android
		// Minimising the window goes to the home screen, which pauses the activity, and SDL holds the main loop
		// until it is resumed, so there are no frames to count and nothing left running to bring it back
		trace("On Android a minimised application gets no frames until it comes back, so the background frame rate was not tested");
		Assert.pass();
		done(-1);
		return;
		#end

		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		var windows = [for (window in application.windows) if (!window.hidden && !window.minimized) window];

		if (windows.length == 0)
		{
			trace("There is no window to minimise here, so the background frame rate was not tested");
			Assert.pass();
			done(-1);
			return;
		}

		var minimisedWindows = 0;
		var onMinimize = function() minimisedWindows++;
		for (window in windows) window.onMinimize.add(onMinimize);

		// Each window event until the count ends is noted with its time, for the failures
		var eventStart = Timer.stamp();
		var recording = true;
		windowEvents = "";
		var note = function(name:String) if (recording) windowEvents += " " + name + "@" + Math.round((Timer.stamp() - eventStart) * 1000);
		var onShow = function() note("show");
		var onHide = function() note("hide");
		var onRestoreEvent = function() note("restore");
		var onMinimizeEvent = function() note("minimize");
		var onMaximize = function() note("maximize");
		var onExpose = function() note("expose");
		var onFocusIn = function() note("focusIn");
		var onFocusOut = function() note("focusOut");
		var onResize = function(w:Int, h:Int) note("resize");
		for (window in windows)
		{
			window.onShow.add(onShow);
			window.onHide.add(onHide);
			window.onRestore.add(onRestoreEvent);
			window.onMinimize.add(onMinimizeEvent);
			window.onMaximize.add(onMaximize);
			window.onExpose.add(onExpose);
			window.onFocusIn.add(onFocusIn);
			window.onFocusOut.add(onFocusOut);
			window.onResize.add(onResize);
		}

		var restore = function()
		{
			recording = false;
			for (window in windows)
			{
				window.onShow.remove(onShow);
				window.onHide.remove(onHide);
				window.onRestore.remove(onRestoreEvent);
				window.onMinimize.remove(onMinimizeEvent);
				window.onMaximize.remove(onMaximize);
				window.onExpose.remove(onExpose);
				window.onFocusIn.remove(onFocusIn);
				window.onFocusOut.remove(onFocusOut);
				window.onResize.remove(onResize);
			}
			for (window in windows) window.onMinimize.remove(onMinimize);
			for (window in windows) window.minimized = false;
			backend.configureFrameTiming(application.frameProfile, @:privateAccess application.__frameRate, application.frameOptions);
		};

		backend.configureFrameTiming(application.frameProfile, 120, options != null ? options : application.frameOptions);
		for (window in windows) window.minimized = true;

		var start = Timer.stamp();
		var wait:Void->Void = null;

		wait = function()
		{
			if (minimisedWindows < windows.length)
			{
				if (Timer.stamp() - start > 3)
				{
					restore();
					trace("Windows could not be minimised here, so the background frame rate was not tested");
					Assert.pass();
					done(-1);
				}
				else
				{
					Timer.delay(wait, 50);
				}

				return;
			}

			// Counted once the change has settled
			Timer.delay(function()
			{
				var count = 0;
				var listener = function(_:Int) count++;
				var countStart = Timer.stamp();
				var processorStart = Sys.cpuTime();
				note("count");
				application.onUpdate.add(listener);

				Timer.delay(function()
				{
					application.onUpdate.remove(listener);
					var rate = Math.round(count / (Timer.stamp() - countStart));
					minimisedProcessorUse = (Sys.cpuTime() - processorStart) / (Timer.stamp() - countStart);
					restore();

					// The tests go on once the windows are back
					Timer.delay(function() done(rate), 200);
				}, 1000);
			}, 300);
		};

		Timer.delay(wait, 50);
	}

	private function restoreIdleTime():Void
	{
		if (!idleTimeChanged) return;
		idleTimeChanged = false;

		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		@:privateAccess backend.__setIdleCallback(previousIdleCallback);
		backend.configureFrameTiming(application.frameProfile, @:privateAccess application.__frameRate, application.frameOptions);
	}
	#end

	#if (cpp && libhxcpp && HXCPP_GC_INCREMENTAL && !no_idle_gc)
	public function testTheTimeBeforeAFrameAdvancesACollection():Void
	{
		finishCollection();

		// Too short to finish, so that a cycle is left to advance
		hxcpp.gc.Incremental.step(0.001);

		if (!hxcpp.gc.Incremental.isActive())
		{
			trace("A step finished the whole collection, so advancing one was not tested");
			Assert.pass();
			return;
		}

		var pauses:Float = hxcpp.gc.Incremental.getStats().pauses;
		idle();
		var advanced:Float = hxcpp.gc.Incremental.getStats().pauses;

		finishCollection();
		Assert.isTrue(advanced > pauses, "the collection was not advanced");
	}

	public function testTheTimeBeforeAFrameStartsNoCollection():Void
	{
		finishCollection();
		idle();

		var active = hxcpp.gc.Incremental.isActive();
		finishCollection();
		Assert.isFalse(active, "a collection started with nothing asking for one");
	}

	private static function finishCollection():Void
	{
		while (hxcpp.gc.Incremental.isActive())
		{
			hxcpp.gc.Incremental.step(1);
		}
	}

	private static function idle():Void
	{
		var backend = @:privateAccess Application.current.__backend;
		@:privateAccess backend.applicationEventInfo.type = IDLE;
		@:privateAccess backend.handleApplicationEvent();
	}
	#end
}
