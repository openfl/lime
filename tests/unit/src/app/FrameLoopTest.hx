package app;

#if (lime_cffi && !macro && (windows || mac || linux) && !rpi)
import haxe.Timer;
import lime.app.Application;
import lime.app.FrameOptions;
import lime.app.FrameProfile;
import lime.app.Future;
import lime.app.UncapMode;
import lime.app.VSyncMode;
import lime.graphics.RenderContextType;
import lime.net.WebSocket;
import lime.net.WebSocketServer;
import lime.system.BackgroundWorker;
import lime.system.FileWatcher;
import lime.system.ThreadPool;
import lime.system.WorkOutput;
import lime.ui.WebView;
import lime.ui.Window;
import sys.thread.Thread;
#if windows
import haxe.Int64;
import haxe.crypto.Base64;
import haxe.io.Bytes;
#end
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	The frame loop of native desktop applications, by what an application sees of it.

	Order. A turn of the loop handles every event that has arrived, then runs a frame if one is
	due: an update, then a render. So a frame never starts with an event that came before it left
	to handle, however long frames or listeners take, and events reach their listeners in the
	order they arrived.

	Timing. `Window.frameRate` is a cap: updates come that often and no more often, whichever
	profile waits for them. An update's `deltaTime` is the whole milliseconds since the one
	before, with what rounding leaves carried over, and `Application.frameDeltaTime` is that time
	with its fractions. A frame that ran long is not made up for, and the frame after it is a whole
	period away.

	Cost. Between frames the application sleeps, unless it asked to busy wait. Input wakes it no
	more often than its profile allows, and an idle listener with nothing to do isn't called
	through the wait.

	Say. `FrameOptions.idleFrameRate` holds frames to a low rate until `Application.requestFrame()`
	asks for one, from any thread, and a frame that is asked for comes as soon as the frame rate
	allows.

	Vertical sync holds frames to the display where the display makes each swap wait.
**/
class FrameLoopTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && (windows || mac || linux) && !rpi)
	private static var isRunning:Bool = false;

	private var paced:Bool = false;
	private var cleanups:Array<Void->Void> = [];
	private var hiddenWindow:Window;
	private var reported:Bool = false;

	// The first test of a run starts as the application is made, before it has a window, and before
	// it sets the frame rate of its window, which would replace a pace set here. In a run of every
	// class it follows whatever the class before left to finish, windows closing among it, so it
	// waits for frames to come evenly, or for five seconds.
	public function setup(async:Async):Void
	{
		if (isRunning)
		{
			async.done();
			return;
		}

		async.setTimeout(20000);

		var application = Application.current;
		var started = 0.0;
		var last = 0.0;
		var even = 0;
		var first:Int->Void = null;

		first = function(_:Int)
		{
			var now = Timer.stamp();
			if (started == 0) started = now;

			// The application asks for 30 frames a second
			even = (last > 0 && now - last < 0.05) ? even + 1 : 0;
			last = now;
			if (even < 20 && now - started < 5) return;

			application.onUpdate.remove(first);
			isRunning = true;
			Timer.delay(function() async.done(), 1);
		};

		application.onUpdate.add(first);
	}

	public function teardown():Void
	{
		for (cleanup in cleanups) cleanup();
		cleanups = [];
		restorePace();
	}

	// Order

	public function testAnUpdateIsFollowedByItsRender(async:Async):Void
	{
		var application = Application.current;
		var window = application.window;

		if (window == null || window.context == null)
		{
			trace("There is no window to draw here, so the order of update and render was not tested");
			Assert.pass();
			async.done();
			return;
		}

		async.setTimeout(10000);
		pace(FrameProfile.BALANCED, 60);

		var order = "";
		var onRender = function(_) order += "r";
		var onUpdate:Int->Void = null;

		onUpdate = function(_:Int)
		{
			order += "u";
			if (order.length < 40) return;

			application.onUpdate.remove(onUpdate);
			window.onRender.remove(onRender);
			restorePace();

			Timer.delay(function()
			{
				Assert.isTrue(order.indexOf("uu") == -1 && order.indexOf("rr") == -1, "updates and renders came in the order " + order);
				async.done();
			}, 1);
		};

		window.onRender.add(onRender);
		application.onUpdate.add(onUpdate);
		cleanups.push(function()
		{
			application.onUpdate.remove(onUpdate);
			window.onRender.remove(onRender);
		});
	}

	#if windows
	/**
		Mouse messages are posted to a window while its application is busy, so they are all
		waiting when its loop next looks. Every update takes longer than the frame rate allows, so
		a frame is always due. Each frame must still come after all the input before it: handling
		one event for each frame would leave the application acting on input from seconds before,
		and further behind for as long as input kept coming.
	**/
	@:timeout(30000)
	public function testEventsThatCameBeforeAFrameAreAllHandledBeforeItWhenFramesRunLate(async:Async):Void
	{
		// Each update takes 30 ms of a frame of under 17
		inputBehindFrames(0.03, 0, async, function(heard:Array<Int>, frames:Array<Int>)
		{
			var spread = frames[frames.length - 1] - frames[0] + 1;
			Assert.isTrue(spread <= 2, "with updates of 30 ms at 60 frames a second, " + frames.length + " mouse moves posted together were spread over "
				+ spread + " frames");
		});
	}

	/**
		Here the frames are on time, with a few milliseconds to spare, and it is the listeners that
		are slow: the moves take more time to handle than one frame has to spare. A frame that
		comes due part way through them waits for the rest. Were it to go first, with what is left
		over handled in the time the next frame has to spare, the input would again fall behind.
	**/
	@:timeout(30000)
	public function testEventsThatTakeLongToHandleAreAllHandledBeforeTheNextFrame(async:Async):Void
	{
		// Each update takes 10 ms of a frame of under 17, and each of the 40 moves a millisecond or two
		inputBehindFrames(0.01, 0.002, async, function(heard:Array<Int>, frames:Array<Int>)
		{
			var spread = frames[frames.length - 1] - frames[0] + 1;
			Assert.isTrue(spread <= 2, "with updates of 10 ms at 60 frames a second, and listeners of 1 to 2 ms, " + frames.length
				+ " mouse moves posted together were spread over " + spread + " frames");
		});
	}

	@:timeout(30000)
	public function testEventsReachTheirListenersInTheOrderTheyArrived(async:Async):Void
	{
		inputBehindFrames(0.02, 0, async, function(heard:Array<Int>, frames:Array<Int>)
		{
			var inOrder = true;
			for (i in 1...heard.length) if (heard[i] != heard[i - 1] + 1) inOrder = false;
			Assert.isTrue(inOrder, "mouse moves posted at 1 to " + MOVES + " were heard as " + heard.join(" "));
		});
	}

	/**
		Input wakes a waiting application at once, and input that follows within the interval its
		profile sets waits for the interval to pass, so a mouse that reports thousands of times a
		second wakes the application as often as one that reports hundreds. The low energy
		profile's interval is 8 ms. Every move is still heard.
	**/
	@:timeout(40000)
	public function testInputWakesTheLowEnergyProfileNoMoreThanEvery8Milliseconds(async:Async):Void
	{
		inputStream(FrameProfile.LOW_ENERGY, async, function(posted:Int, heard:Int, wakes:Int, seconds:Float)
		{
			Assert.equals(posted, heard);

			// 125 a second by the interval, and a turn for each of the 10 frames a second besides
			var limit = Math.ceil(seconds * (125 + 10) * 1.3);
			Assert.isTrue(wakes <= limit, heard + " mouse moves posted over " + round(seconds) + " seconds woke the low energy profile " + wakes
				+ " times, where its interval allows " + limit);
		});
	}

	/** The precision profile hears each event as it comes **/
	@:timeout(40000)
	public function testInputWakesThePrecisionProfileAsItComes(async:Async):Void
	{
		inputStream(FrameProfile.PRECISION, async, function(posted:Int, heard:Int, wakes:Int, seconds:Float)
		{
			Assert.equals(posted, heard);

			// Posted about 2 ms apart, where an interval of 8 ms would allow 125 wakes a second
			Assert.isTrue(wakes >= seconds * 200 || wakes >= posted * 0.6, heard + " mouse moves posted over " + round(seconds)
				+ " seconds woke the precision profile " + wakes + " times");
		});
	}

	/**
		What is held for the interval is a stream of input. A message that another process sent
		and is waiting on the answer to, as a screen reader or the shell does, is answered at
		once, also while mouse moves are coming faster than the interval.
	**/
	@:timeout(40000)
	public function testAMessageSentDuringAStreamOfInputIsAnsweredAtOnce(async:Async):Void
	{
		var application = Application.current;
		var window = openHiddenWindow();

		if (window == null)
		{
			async.done();
			return;
		}

		// The profile whose interval is the longest, 8 ms
		pace(FrameProfile.LOW_ENERGY, 10);

		var waits:Array<Float> = null;
		var finished = false;

		Thread.create(function()
		{
			waits = sendDuringMoves(window, 400, 2, 10);
		});

		var onUpdate:Int->Void = null;
		onUpdate = function(_:Int)
		{
			if (finished || waits == null) return;

			finished = true;
			application.onUpdate.remove(onUpdate);
			restorePace();

			Timer.delay(function()
			{
				if (waits.length == 0)
				{
					Assert.fail("the messages could not be sent");
				}
				else
				{
					waits.sort(Reflect.compare);
					var median = waits[waits.length >> 1];

					// Held for the interval with the moves, one waits 4 ms on average
					Assert.isTrue(median < 2, "a message sent while mouse moves came 2 ms apart waited " + round3(median)
						+ " ms for its answer, the median of " + waits.length);
				}

				async.done();
			}, 1);
		};

		application.onUpdate.add(onUpdate);
		cleanups.push(function() application.onUpdate.remove(onUpdate));
	}
	#end

	// Timing

	// The lower bounds were wide enough that a loop whose waits were rounded up to Windows' 15.6 ms timer tick passed
	// all three of these tests: 32 frames a second at 40, 21.3 at 30 and 64 at 75 (#2676). The usual time between
	// updates is held below what that tick gives, 31.25 ms at 40, 46.9 at 30 and 15.6 at 75, as a stall or two on a
	// busy runner doesn't move it, where it would pull the mean rate down. The mean rate keeps its wider bounds: no more
	// than the frame rate, and at least half of it, or within 30% where soak.py holds the tight bounds
	@:timeout(10000)
	public function testUpdatesComeAtTheFrameRate(async:Async):Void
	{
		pace(FrameProfile.BALANCED, 40);

		frames(2, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(28, 20) && rate <= 41, "at 40 frames a second there were " + round(rate) + " updates a second");

			// And evenly, a frame apart, not in twos with a gap between, nor a 15.6 ms tick's 31.25 ms
			var interval = median(intervals(times));
			Assert.isTrue(interval >= 22 && interval <= 28, "at 40 frames a second the usual time between updates was " + round(interval) + " ms");
			async.done();
		});
	}

	@:timeout(10000)
	public function testTheLowEnergyProfileKeepsTheFrameRate(async:Async):Void
	{
		pace(FrameProfile.LOW_ENERGY, 30);

		frames(2, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(20, 15) && rate <= 31, "at 30 frames a second the low energy profile gave " + round(rate) + " updates a second");

			var interval = median(intervals(times));
			Assert.isTrue(interval <= 37, "at 30 frames a second the low energy profile's usual time between updates was " + round(interval) + " ms");
			async.done();
		});
	}

	@:timeout(10000)
	public function testThePrecisionProfileKeepsTheFrameRate(async:Async):Void
	{
		pace(FrameProfile.PRECISION, 75);

		frames(2, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(50, 37.5) && rate <= 76.5, "at 75 frames a second the precision profile gave " + round(rate) + " updates a second");

			var interval = median(intervals(times));
			Assert.isTrue(interval <= 14.7, "at 75 frames a second the precision profile's usual time between updates was " + round(interval) + " ms");
			async.done();
		});
	}

	// An update's deltaTime is whole milliseconds, and what rounding leaves over is carried to the
	// next one, so they neither gain nor lose time. A frame rate whose frames aren't whole
	// milliseconds apart would drift by a third of a millisecond a frame otherwise.
	@:timeout(10000)
	public function testTheTimesBetweenUpdatesAddUpToTheTimeThatPassed(async:Async):Void
	{
		pace(FrameProfile.BALANCED, 60);

		frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var drifted = drift(times, [for (delta in deltas) delta * 1.0]);
			Assert.isTrue(Math.abs(drifted) <= 4, "the times between " + times.length + " updates, which added up to " + sum(deltas) + " ms over "
				+ round(elapsed(times)) + " ms, drifted " + round(drifted) + " ms from the time that passed");

			pace(FrameProfile.PRECISION, 90);

			frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
			{
				var drifted = drift(times, [for (delta in deltas) delta * 1.0]);
				Assert.isTrue(Math.abs(drifted) <= 4, "with the precision profile the times between " + times.length + " updates, which added up to "
					+ sum(deltas) + " ms over " + round(elapsed(times)) + " ms, drifted " + round(drifted) + " ms from the time that passed");
				async.done();
			});
		});
	}

	/**
		`frameDeltaTime` is the time `deltaTime` rounds: never more than a millisecond from it, with
		the fractions that 60 frames a second leave, and adding up to the time that passed.
	**/
	@:timeout(10000)
	public function testTheFrameDeltaTimeIsTheTimeBetweenUpdatesWithItsFractions(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 60);

		var precise:Array<Float> = [];
		var whole:Array<Int> = [];
		var stamps:Array<Float> = [];
		var settle = 5;
		var listener:Int->Void = null;

		listener = function(deltaTime:Int)
		{
			if (settle-- > 0) return;

			precise.push(application.frameDeltaTime);
			whole.push(deltaTime);
			stamps.push(Timer.stamp());
			if (precise.length < 60) return;

			application.onUpdate.remove(listener);
			restorePace();

			Timer.delay(function()
			{
				var total = 0.0;
				var fractions = 0;
				var apart = 0.0;

				for (i in 1...precise.length)
				{
					total += precise[i];
					if (Math.abs(precise[i] - Math.round(precise[i])) > 0.001) fractions++;
					apart = Math.max(apart, Math.abs(precise[i] - whole[i]));
				}

				var passed = (stamps[stamps.length - 1] - stamps[0]) * 1000;
				var drifted = drift(stamps, precise);
				Assert.isTrue(Math.abs(drifted) <= 3, "the frame delta times of " + precise.length + " updates, which added up to " + round(total) + " ms over "
					+ round(passed) + " ms, drifted " + round(drifted) + " ms from the time that passed");
				Assert.isTrue(apart <= 1.001, "a frame delta time was " + round(apart) + " ms from the deltaTime of its update");
				Assert.isTrue(fractions > precise.length / 2, "of " + precise.length + " frame delta times at 60 frames a second, " + fractions
					+ " had a fraction: " + [for (i in 1...8) round3(precise[i])].join(" "));
				async.done();
			}, 1);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	@:timeout(10000)
	public function testAFrameThatRanLongIsNotMadeUpForWithABurst(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 50);

		var settle = 5;
		var stalled = false;
		var after:Array<Float> = [];
		var end = 0.0;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (settle-- > 0) return;

			if (!stalled)
			{
				// Ten and a half frames' worth
				stalled = true;
				spin(0.21);
				end = Timer.stamp() + 0.2;
				return;
			}

			if (Timer.stamp() <= end)
			{
				after.push(Timer.stamp());
				return;
			}

			application.onUpdate.remove(listener);
			restorePace();

			Timer.delay(function()
			{
				// Ten more at this rate, and the one that was due while the long frame ran
				Assert.isTrue(after.length >= 4 && after.length <= 12,
					"in the 200 ms after a frame of 210 ms, at 50 frames a second, there were " + after.length + " updates");

				// The late frame starts the count afresh: the next is a whole period after it, not
				// at what is left of the period it came in
				var gap = after.length > 1 ? (after[1] - after[0]) * 1000 : 0;
				Assert.isTrue(gap >= 15, "the update after a frame that came late, at 50 frames a second, followed it by " + round(gap) + " ms");
				async.done();
			}, 1);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	// Applications that set the frame rate as they run, some of them every frame, get the rate
	// they set, not a frame for each time they set it
	@:timeout(10000)
	public function testSettingTheFrameRateOftenAddsNoFrames(async:Async):Void
	{
		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		pace(FrameProfile.BALANCED, 40);

		var toggle = false;
		var setter = function(_:Int)
		{
			toggle = !toggle;
			backend.configureFrameTiming(FrameProfile.BALANCED, toggle ? 41 : 40, application.frameOptions);
		};

		application.onUpdate.add(setter);
		cleanups.push(function() application.onUpdate.remove(setter));

		frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			application.onUpdate.remove(setter);

			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(28, 20) && rate <= 42, "setting the frame rate to 40 or 41 on every update gave " + round(rate) + " updates a second");

			// The usual time between updates, which a stall doesn't move, is a frame, not two
			var interval = median(intervals(times));
			Assert.isTrue(interval <= 28, "setting the frame rate to 40 or 41 on every update, the usual time between updates was " + round(interval) + " ms");
			async.done();
		});
	}

	// Uncapped loops

	@:timeout(10000)
	public function testTheUncappedProfileIgnoresTheFrameRate(async:Async):Void
	{
		pace(FrameProfile.UNCAPPED, 10);

		frames(0.5, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var rate = rateOf(times);
			Assert.isTrue(rate > 30, "the uncapped profile, asked for 10 frames a second, gave " + round(rate) + " updates a second");
			async.done();
		});
	}

	@:timeout(10000)
	public function testTheUncapModesIgnoreTheFrameRate(async:Async):Void
	{
		var application = Application.current;
		var soft = application.frameOptions;
		soft.uncapMode = UncapMode.SOFT;
		pace(FrameProfile.BALANCED, 10, soft);

		frames(0.5, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var rate = rateOf(times);
			Assert.isTrue(rate > 30, "with the soft uncap mode, asked for 10 frames a second, there were " + round(rate) + " updates a second");

			var hard = application.frameOptions;
			hard.uncapMode = UncapMode.HARD;
			pace(FrameProfile.BALANCED, 10, hard);

			frames(0.5, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
			{
				var rate = rateOf(times);
				Assert.isTrue(rate > 30, "with the hard uncap mode, asked for 10 frames a second, there were " + round(rate) + " updates a second");
				async.done();
			});
		});
	}

	// The wait for a frame

	// Five frames a second, so that what the frames themselves cost is little beside the waits
	// between them. A loop that spun until each frame was due would use a whole processor.
	@:timeout(15000)
	public function testTheWaitForAFrameUsesNoProcessor(async:Async):Void
	{
		pace(FrameProfile.BALANCED, 5);

		frames(1.2, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var balanced = cpu / (elapsed(times) / 1000);
			pace(FrameProfile.LOW_ENERGY, 5);

			frames(1.2, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
			{
				var lowEnergy = cpu / (elapsed(times) / 1000);
				Assert.isTrue(balanced < 0.6, "waiting for 5 frames a second, the balanced profile used " + percent(balanced) + " of a processor");
				Assert.isTrue(lowEnergy < 0.6, "waiting for 5 frames a second, the low energy profile used " + percent(lowEnergy) + " of a processor");
				async.done();
			}, 2);
		}, 2);
	}

	/**
		The time before a frame is offered to an idle listener as the wait for it begins. One with
		nothing to do isn't called again through that wait: calling it would wake the application
		for nothing, many times a frame.
	**/
	@:timeout(15000)
	public function testAnIdleListenerWithNothingToDoIsCalledOnceInAWait(async:Async):Void
	{
		idleCalls(false, function(calls:Int, updates:Int)
		{
			// Once for each wait, and a wait for each frame where nothing else wakes the application
			Assert.isTrue(calls >= updates - 2, "over " + updates + " frames 200 ms apart, an idle listener was called " + calls + " times");
			Assert.isTrue(calls <= updates * 3 + 2, "over " + updates + " frames 200 ms apart, an idle listener with nothing to do was called " + calls
				+ " times");
			async.done();
		});
	}

	/** One that says it has more to do, as a collector part way through a cycle does, is called again while there is time **/
	@:timeout(15000)
	public function testAnIdleListenerWithMoreToDoIsCalledAgainBeforeTheFrame(async:Async):Void
	{
		idleCalls(true, function(calls:Int, updates:Int)
		{
			// A millisecond apart, through waits of 200 ms
			Assert.isTrue(calls >= updates * 20, "over " + updates + " frames 200 ms apart, an idle listener with more to do was called " + calls + " times");
			async.done();
		});
	}

	// An uncapped loop starts each frame as the last one ends, so it has no time before a frame to report
	@:timeout(10000)
	public function testAnUncappedLoopReportsNoTimeBeforeAFrame(async:Async):Void
	{
		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		var previous = @:privateAccess backend.__idleCallback;
		var idles:Array<Float> = [];

		cleanups.push(function() @:privateAccess backend.__setIdleCallback(previous));
		@:privateAccess backend.__setIdleCallback(function() idles.push(Timer.stamp()));
		pace(FrameProfile.UNCAPPED, 10);

		frames(0.3, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			@:privateAccess backend.__setIdleCallback(previous);

			// The loop is capped again once the last update has been counted
			var counted = 0;
			for (time in idles) if (time >= times[0] && time < times[times.length - 1]) counted++;

			Assert.equals(0, counted);
			async.done();
		});
	}

	// Frames that are asked for

	/** With an idle frame rate, frames come that often for as long as none is asked for **/
	@:timeout(15000)
	public function testAnIdleFrameRateHoldsFramesUntilOneIsAskedFor(async:Async):Void
	{
		pace(FrameProfile.BALANCED, 60, idleAt(5));

		frames(1.6, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var rate = rateOf(times);
			// At most a little over the idle frame rate, far below the 60 it would be without it
			Assert.isTrue(rate >= StrictTiming.atLeast(3, 1.5) && rate <= 7, "at 60 frames a second with an idle frame rate of 5, and no frame asked for, there were " + round(rate)
				+ " updates a second");
			async.done();
		}, 2);
	}

	#if linux
	/**
		Outside Windows, each wait for an event was cut to 8 ms, or 16 where the profile doesn't busy
		wait, however far off the next frame was, so an application resting at an idle frame rate of 1
		still woke 62 to 125 times a second (#2633). It wakes for its idle frames, timers and input
		only: here utest's timer, every 100 ms. The main thread's voluntary context switches count its
		waits, and some more for the locks it shares with other threads: in WSL, 162 a second with
		the 8 ms waits and 50 with waits that run to the idle frame. The bound comes from WSL, so it is
		to be confirmed on CI's Linux. macOS, which the issue also names, waits on a path of its own,
		and isn't counted here.

		The bound of 75 is held where soak.py builds with lime_strict_timing, and 100 everywhere else,
		which is still below the 125 and 162 of #2633's cut waits. CI's Linux runners gave 125 to 130
		a second in the full suite in runs on 2026-11-30, inside #2633's range, and that hasn't been
		seen since: the flake census at 026fb788b passed these tests under 75 in every full-suite Linux
		run, x64 and arm64, Neko and C++.
	**/
	@:timeout(20000)
	public function testAnIdleFrameRateLetsTheLoopSleepBetweenFrames(async:Async):Void
	{
		idleWakes(FrameProfile.BALANCED, async);
	}

	@:timeout(20000)
	public function testAnIdleFrameRateLetsTheLowEnergyLoopSleepBetweenFrames(async:Async):Void
	{
		idleWakes(FrameProfile.LOW_ENERGY, async);
	}

	private function idleWakes(profile:FrameProfile, async:Async):Void
	{
		if (mainThreadWaits() < 0)
		{
			trace("/proc/self/status has no voluntary_ctxt_switches here, so the loop's waits at an idle frame rate were not counted");
			Assert.pass();
			async.done();
			return;
		}

		pace(profile, 60, idleAt(1));

		// After the frame that was due before the idle frame rate was set
		Timer.delay(function()
		{
			var before = mainThreadWaits();
			var threadsBefore = threadWaits();
			var timersBefore = runningTimers();
			var started = Timer.stamp();

			Timer.delay(function()
			{
				var perSecond = (mainThreadWaits() - before) / (Timer.stamp() - started);
				var busiest = busiestThreads(threadsBefore, threadWaits(), Timer.stamp() - started);
				restorePace();
				Assert.isTrue(perSecond < StrictTiming.atMost(75, 100), "at an idle frame rate of 1 with nothing asked for, the main thread of the " + profile
					+ " profile waited " + round(perSecond) + " times a second, with timers every " + timersBefore + " ms as it began and "
					+ runningTimers() + " ms as it ended; " + pendingEvents()
					+ "; busiest threads " + busiest);
				async.done();
			}, 2000);
		}, 1500);
	}

	/**
		The intervals of the timers running, as each one ends the loop's wait when it is due, with when each is due
		next. One that is overdue is run at every turn of the timers until it has caught up.
	**/
	private static function runningTimers():String
	{
		var timers:Array<Dynamic> = @:privateAccess haxe.Timer.sRunningTimers;
		var now:Float = @:privateAccess lime.system.System.__getTimer();
		return timers == null ? "?" : "[" + [for (timer in timers) timer.mTime + " due in " + round(timer.mFireAt - now) + (timer.mRunning ? "" : " stopped")].join(", ") + "]";
	}

	/**
		What the main thread's event loop holds. One that is always due, as any blocking MainLoop event is to
		Haxe's EventLoop.progress(), or an open WebSocket, has the timers run each frame period.
	**/
	private static function pendingEvents():String
	{
		var parts = [];
		var blocking = [];
		var event:Dynamic = @:privateAccess haxe.MainLoop.pending;
		while (event != null)
		{
			if (event.isBlocking) blocking.push(Std.string(event.nextRun));
			event = event.next;
		}
		parts.push("blocking MainLoop events at [" + blocking.join(", ") + "]");
		#if (haxe_ver >= 4.2)
		#if target.threaded
		var loop = sys.thread.Thread.current().events;
		var regular = [];
		var current:Dynamic = @:privateAccess loop.regularEvents;
		while (current != null)
		{
			if (!current.cancelled) regular.push(Std.string(current.interval));
			current = current.next;
		}
		parts.push("repeating events every [" + regular.join(", ") + "] s");
		parts.push(@:privateAccess loop.promisedEventsCount + " promised");
		#end
		#end
		var webSockets = @:privateAccess lime._internal.backend.native.NativeApplication.__webSocketsPollDelay;
		var delay = webSockets != null ? webSockets() : Math.POSITIVE_INFINITY;
		if (delay != Math.POSITIVE_INFINITY)
		{
			var loop:Dynamic = @:privateAccess lime._internal.backend.native.NativeWebSocket.loop;
			var count = function(name:String)
			{
				var list:Array<Dynamic> = Reflect.field(loop, name);
				return list != null ? list.length : -1;
			};
			parts.push("WebSockets polled in " + delay + " ms: " + count("__connections") + " connections, " + count("__servers") + " servers, "
				+ count("__abandoned") + " abandoned");
		}
		else
		{
			parts.push("WebSockets closed");
		}
		return parts.join(", ");
	}

	/** Each thread's name and voluntary context switches so far, by its id **/
	private static function threadWaits():Map<String, String>
	{
		var waits = new Map<String, String>();
		try
		{
			for (task in sys.FileSystem.readDirectory("/proc/self/task"))
			{
				try
				{
					var input = sys.io.File.read("/proc/self/task/" + task + "/status");
					var status = input.readAll().toString();
					input.close();
					var name = "?";
					var count = "0";
					for (line in status.split("\n"))
					{
						if (StringTools.startsWith(line, "Name:")) name = StringTools.trim(line.substr(5));
						if (StringTools.startsWith(line, "voluntary_ctxt_switches:")) count = StringTools.trim(line.substr(24));
					}
					waits.set(task, name + " " + count);
				}
				catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		return waits;
	}

	/** The threads that waited most often between two readings, with how often a second, and how many there are **/
	private static function busiestThreads(before:Map<String, String>, after:Map<String, String>, seconds:Float):String
	{
		var rates = [];
		var count = 0;
		for (task in after.keys())
		{
			count++;
			var now = after.get(task).split(" ");
			var then = before.exists(task) ? Std.parseInt(before.get(task).split(" ").pop()) : 0;
			var rate = (Std.parseInt(now.pop()) - then) / seconds;
			rates.push({name: now.join(" ") + " (" + task + ")", rate: rate});
		}
		rates.sort(function(a, b) return a.rate < b.rate ? 1 : a.rate > b.rate ? -1 : 0);
		return [for (i in 0...Std.int(Math.min(4, rates.length))) rates[i].name + " " + round(rates[i].rate) + "/s"].join(", ") + " of " + count;
	}

	/** The main thread's voluntary context switches so far, or -1 **/
	private static function mainThreadWaits():Int
	{
		try
		{
			// Read to its end: Neko's getContent() takes the file's size first, and /proc's files have none
			var input = sys.io.File.read("/proc/self/status");
			var status = input.readAll().toString();
			input.close();

			for (line in status.split("\n"))
			{
				if (StringTools.startsWith(line, "voluntary_ctxt_switches:")) return Std.parseInt(StringTools.trim(line.substr(24)));
			}
		}
		catch (error:Dynamic) {}
		return -1;
	}
	#end

	/**
		A frame that is asked for doesn't wait out the idle frame. It is asked for here from another
		thread, while the application sleeps, which has to wake it.
	**/
	@:timeout(20000)
	public function testAFrameAskedForFromAnotherThreadWakesTheApplication(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 60, idleAt(1));

		var update = 0;
		var asked = 0.0;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			// The first update may be one that was due before the idle frame rate was set
			if (++update < 2) return;

			if (update == 2)
			{
				// 150 ms into a wait of a second
				Thread.create(function()
				{
					Sys.sleep(0.15);
					asked = Timer.stamp();
					application.requestFrame();
				});

				return;
			}

			var waited = asked > 0 ? (Timer.stamp() - asked) * 1000 : -1;
			application.onUpdate.remove(listener);
			restorePace();

			Timer.delay(function()
			{
				Assert.isTrue(waited >= 0, "an update came before the frame was asked for, with an idle frame rate of 1");
				// Waiting out the idle frame would be 850 ms
				Assert.isTrue(waited < StrictTiming.atMost(120, 500), "a frame asked for from another thread, with an idle frame rate of 1, came " + round(waited) + " ms later");
				async.done();
			}, 1);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	/** An application that animates asks for a frame from each update, and gets its frames at the frame rate **/
	@:timeout(15000)
	public function testAskingForAFrameFromEachUpdateGivesTheFrameRate(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 40, idleAt(2));

		var asker = function(_:Int) application.requestFrame();
		application.onUpdate.add(asker);
		cleanups.push(function() application.onUpdate.remove(asker));

		frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			application.onUpdate.remove(asker);

			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(28, 20) && rate <= 41, "asking for a frame from each update, at 40 frames a second with an idle frame rate of 2, gave "
				+ round(rate) + " updates a second");

			var interval = median(intervals(times));
			Assert.isTrue(interval >= 20 && interval <= 36, "and the usual time between them was " + round(interval) + " ms");
			async.done();
		});
	}

	/** Asking never brings frames closer than the frame rate allows, however often, and from whichever thread **/
	@:timeout(15000)
	public function testAskingForFramesOftenAddsNoneBeyondTheFrameRate(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 30, idleAt(2));

		var asking = true;
		cleanups.push(function() asking = false);

		Thread.create(function()
		{
			while (asking)
			{
				application.requestFrame();
				Sys.sleep(0.0005);
			}
		});

		var asker = function(_:Int) for (i in 0...10) application.requestFrame();
		application.onUpdate.add(asker);
		cleanups.push(function() application.onUpdate.remove(asker));

		frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			asking = false;
			application.onUpdate.remove(asker);

			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(20, 15) && rate <= 31.5, "asking for frames all the time, at 30 frames a second, gave " + round(rate) + " updates a second");

			// The usual time between updates, which a stall doesn't move, is a frame, not two
			var interval = median(intervals(times));
			Assert.isTrue(interval <= 37, "asking for frames all the time, at 30 frames a second, the usual time between updates was " + round(interval) + " ms");
			async.done();
		});
	}

	/** Without an idle frame rate, frames already come at the frame rate, and asking changes nothing **/
	@:timeout(15000)
	public function testAskingForAFrameWithoutAnIdleFrameRateChangesNothing(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 20);

		var asker = function(_:Int) application.requestFrame();
		application.onUpdate.add(asker);
		cleanups.push(function() application.onUpdate.remove(asker));

		frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			application.onUpdate.remove(asker);

			var rate = rateOf(times);
			Assert.isTrue(rate >= StrictTiming.atLeast(14, 10) && rate <= 21, "asking for a frame from each update at 20 frames a second gave " + round(rate) + " updates a second");

			// The usual time between updates, which a stall doesn't move, is a frame, not two
			var interval = median(intervals(times));
			Assert.isTrue(interval <= 55, "asking for a frame from each update at 20 frames a second, the usual time between updates was " + round(interval) + " ms");
			async.done();
		});
	}

	/** Several requests before the frame comes give one frame **/
	@:timeout(20000)
	public function testAskingSeveralTimesGivesOneFrame(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 60, idleAt(1));

		var update = 0;
		var asked = 0.0;
		var after:Array<Float> = [];
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (++update < 2) return;

			if (update == 2)
			{
				// From a timer, which runs between frames, so all five are in before the frame
				// can come. A thread that asked could be held up part way through them.
				Timer.delay(function()
				{
					asked = Timer.stamp();
					for (i in 0...5) application.requestFrame();
				}, 100);

				return;
			}

			// The frame asked for, and then the next idle one, a second later
			after.push(Timer.stamp());
			if (after.length < 2) return;

			application.onUpdate.remove(listener);
			restorePace();

			Timer.delay(function()
			{
				var gap = (after[1] - after[0]) * 1000;
				Assert.isTrue(asked > 0 && after[0] >= asked, "an update came before the frame was asked for");
				Assert.isTrue(gap >= 600, "five requests for a frame, with an idle frame rate of 1, gave updates " + round(gap) + " ms apart");
				async.done();
			}, 1);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	/**
		Timers run from the application's updates. With an idle frame rate the next update may be a
		long way off, so a timer that is due before it fires on time, between the updates.
	**/
	@:timeout(20000)
	public function testATimerFiresOnTimeWithAnIdleFrameRate(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 60, idleAt(1));

		var update = 0;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (++update != 2) return;
			application.onUpdate.remove(listener);

			// Made in an update, with the next idle frame a second away
			var started = Timer.stamp();

			Timer.delay(function()
			{
				var waited = (Timer.stamp() - started) * 1000;
				restorePace();

				Timer.delay(function()
				{
					// Waiting for the idle frame would be a second
					Assert.isTrue(waited >= 140 && waited < StrictTiming.atMost(400, 700), "a timer of 150 ms, with an idle frame rate of 1, fired after " + round(waited) + " ms");
					async.done();
				}, 1);
			}, 150);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	/**
		A timer that repeats keeps its interval, and its firing is no frame: frames still come at
		the idle rate, and what a timer changes is drawn by the frame it asks for.
	**/
	@:timeout(20000)
	public function testATimerThatRepeatsKeepsItsIntervalAndAddsNoFramesToAnIdleFrameRate(async:Async):Void
	{
		var application = Application.current;
		pace(FrameProfile.BALANCED, 60, idleAt(2));

		var update = 0;
		var updates = 0;
		var timing = false;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (timing) updates++;
			if (++update != 2) return;

			var fired:Array<Float> = [];
			// Measured from before the timer is made, which it is first due 50 ms after: a first firing
			// that comes late, and the ones that catch up after it, can't then read as firing too often
			var started = Timer.stamp();
			var timer = new Timer(50);
			cleanups.push(function() timer.stop());
			timing = true;

			timer.run = function()
			{
				fired.push(Timer.stamp());
				if (fired.length < 21) return;

				timer.stop();
				timing = false;
				application.onUpdate.remove(listener);
				restorePace();

				Timer.delay(function()
				{
					var passed = (fired[20] - started) * 1000;
					// Firing only with the idle frames, twice a second, would take ten seconds, and at twice the interval 2.1
					Assert.isTrue(passed >= 1049.5 && passed < StrictTiming.atMost(1450, 2000), "a timer of 50 ms, with an idle frame rate of 2, fired twenty-one times in " + round(passed)
						+ " ms");
					Assert.isTrue(updates <= 5, "while a timer of 50 ms fired for " + round(passed) + " ms, with an idle frame rate of 2, there were " + updates
						+ " updates");
					async.done();
				}, 1);
			};
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	/** A window that changes size is drawn at its new size without waiting out an idle frame **/
	@:timeout(20000)
	public function testAResizedWindowIsDrawnWithoutWaitingOutAnIdleFrame(async:Async):Void
	{
		var application = Application.current;
		var window = openHiddenWindow();

		if (window == null)
		{
			async.done();
			return;
		}

		pace(FrameProfile.BALANCED, 60, idleAt(1));

		var update = 0;
		var resized = 0.0;
		var heard = false;
		var onResize = function(width:Int, height:Int) heard = true;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (++update < 2) return;

			if (update == 2)
			{
				// A frame asked for from another thread, part way through a wait of a second,
				// is where the window is resized, with the next idle frame a second away
				Thread.create(function()
				{
					Sys.sleep(0.15);
					application.requestFrame();
				});

				return;
			}

			if (update == 3)
			{
				resized = Timer.stamp();
				window.resize(window.width + 16, window.height + 8);
				return;
			}

			var waited = (Timer.stamp() - resized) * 1000;
			application.onUpdate.remove(listener);
			window.onResize.remove(onResize);
			restorePace();

			Timer.delay(function()
			{
				if (!heard)
				{
					trace("A hidden window gives no resize event here, so drawing a resized window was not tested");
					Assert.pass();
				}
				else
				{
					// Waiting out the idle frame would be most of a second
					Assert.isTrue(waited < StrictTiming.atMost(300, 600), "a window resized with an idle frame rate of 1 had its next frame " + round(waited) + " ms later");
				}

				async.done();
			}, 1);
		};

		window.onResize.add(onResize);
		application.onUpdate.add(listener);
		cleanups.push(function()
		{
			application.onUpdate.remove(listener);
			window.onResize.remove(onResize);
		});
	}

	/** A window the application resizes in every update keeps the frame rate, as any change it makes does **/
	@:timeout(15000)
	public function testAWindowResizedInEveryUpdateKeepsTheFrameRate(async:Async):Void
	{
		var application = Application.current;
		var window = application.createWindow({
			width: 200,
			height: 150,
			title: "FrameLoopTest resized"
		});

		if (window == null)
		{
			trace("No window can be created here, so a window resized in every update was not tested");
			Assert.pass();
			async.done();
			return;
		}

		cleanups.push(function() window.close());
		pace(FrameProfile.BALANCED, 30);

		var settle = 5;
		var times:Array<Float> = [];
		var resizes = 0;
		var onResize = function(width:Int, height:Int) resizes++;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (settle-- > 0) return;

			times.push(Timer.stamp());

			if (times.length <= 60)
			{
				window.resize(window.width + 1, window.height + 1);
				return;
			}

			application.onUpdate.remove(listener);
			window.onResize.remove(onResize);
			restorePace();

			Timer.delay(function()
			{
				var period = 1000 / 30;
				var mean = elapsed(times) / (times.length - 1);

				if (resizes == 0)
				{
					trace("A resized window gives no resize event here, so a window resized in every update was not tested");
					Assert.pass();
				}
				else
				{
					Assert.isTrue(mean >= period * 0.8, "a window resized in every update at 30 frames a second had updates " + round(mean) + " ms apart, with " + resizes + " resize events");
				}

				async.done();
			}, 1);
		};

		window.onResize.add(onResize);
		application.onUpdate.add(listener);
		cleanups.push(function()
		{
			application.onUpdate.remove(listener);
			window.onResize.remove(onResize);
		});
	}

	/**
		While every window is hidden, updates come at no more than the background frame rate, and a
		`haxe.Timer` still runs as often as it did at the full frame rate
	**/
	@:timeout(15000)
	public function testATimerKeepsItsTimeWhileEveryWindowIsHidden(async:Async):Void
	{
		backgroundTimer(true, function(updates:Float, ticks:Float)
		{
			Assert.isTrue(updates <= 35, "with every window hidden there were " + round(updates) + " updates a second, at a background frame rate of 30");
			#if mac
			// macOS slows an application with no window shown, its timers too (App Nap), as ApplicationTest
			// finds for its updates, and Lime leaves it to save what it can. Runners gave 10 and 19 runs
			// a second here, so the timer is only held to run at least as often as the updates.
			Assert.isTrue(ticks >= updates - 2, "with every window hidden a timer of 10 ms ran " + round(ticks) + " times a second, with " + round(updates) + " updates");
			#else
			// With the updates, at the background frame rate, it would run 30 times
			Assert.isTrue(ticks >= StrictTiming.atLeast(50, 40), "with every window hidden a timer of 10 ms ran " + round(ticks) + " times a second, at a frame rate of 60");
			#end
			async.done();
		});
	}

	/** While a window is shown, a timer that is always due runs with the updates, once in each **/
	@:timeout(15000)
	public function testATimerRunsWithTheUpdatesWhileAWindowIsShown(async:Async):Void
	{
		backgroundTimer(false, function(updates:Float, ticks:Float)
		{
			Assert.isTrue(Math.abs(ticks - updates) <= 2, "with a window shown a timer of 10 ms ran " + round(ticks) + " times a second, with " + round(updates) + " updates");
			async.done();
		});
	}

	// Counts the updates and the runs of a timer of 10 ms for a second, a second each, at 60 frames
	// a second and a background frame rate of 30, with every window hidden or as they are
	private function backgroundTimer(hide:Bool, done:Float->Float->Void):Void
	{
		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		var options = application.frameOptions;
		options.backgroundFrameRate = 30;
		options.idleFrameRate = 0;
		paced = true;
		backend.configureFrameTiming(FrameProfile.BALANCED, 60, options);
		backend.setVSyncMode(VSyncMode.OFF);

		var hidden = hide ? [for (window in application.windows) if (window.visible) window] : [];
		var show = function()
		{
			for (window in hidden) window.visible = true;
			hidden = [];
		};

		for (window in hidden) window.visible = false;
		cleanups.push(show);

		var updates = 0;
		var ticks = 0;
		var counting = false;
		var listener = function(_:Int) if (counting) updates++;
		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));

		Timer.delay(function()
		{
			var start = Timer.stamp();
			var timer = new Timer(10);
			counting = true;

			timer.run = function()
			{
				ticks++;

				var seconds = Timer.stamp() - start;
				if (seconds < 1) return;

				timer.stop();
				counting = false;
				application.onUpdate.remove(listener);
				show();
				restorePace();

				done(updates / seconds, ticks / seconds);
			};

			cleanups.push(function() timer.stop());
		}, 300);
	}

	// What is delivered between frames

	/**
		With an idle frame rate, what ends off the main thread or between frames is heard of when
		it ends, and not in the next idle frame, by an application that asks for no frame itself.
		It brings no frame either: a listener that changes what is drawn asks for one. A job of a
		thread pool reports on the main thread, between frames as well.
	**/
	@:timeout(30000)
	public function testAThreadPoolsJobIsHeardOfWhenItEndsWithAnIdleFrameRate(async:Async):Void
	{
		var pool = new ThreadPool(0, 1, MULTI_THREADED);

		delivery(async, "a job of a thread pool", function(heard:Void->Void)
		{
			pool.onComplete.add(function(_) heard());
			pool.run(sleepThenComplete);
		});
	}

	private static function sleepThenComplete(state:Dynamic, output:WorkOutput):Void
	{
		Sys.sleep(0.3);
		workEnded = Timer.stamp();
		output.sendComplete();
	}

	/** A future's work is done by a thread pool **/
	@:timeout(30000)
	public function testAFuturesWorkIsHeardOfWhenItEndsWithAnIdleFrameRate(async:Async):Void
	{
		delivery(async, "the work of a future", function(heard:Void->Void)
		{
			new Future<Int>(function()
			{
				Sys.sleep(0.3);
				workEnded = Timer.stamp();
				return 1;
			}, true).onComplete(function(_) heard());
		});
	}

	/** A file is loaded by a thread pool, as an asset is **/
	@:timeout(30000)
	public function testAFileThatWasLoadedIsHeardOfWhenItIsReadWithAnIdleFrameRate(async:Async):Void
	{
		var path = haxe.io.Path.join([Sys.getCwd(), "FrameLoopTestLoad.txt"]);
		sys.io.File.saveContent(path, "loaded");

		delivery(async, "a file that was loaded", function(heard:Void->Void)
		{
			// When the read ends can't be seen from here, so the time it was asked for stands for
			// it. A file that was just written may be held up as it is opened, by a virus
			// scanner for one, so what is asked is that it doesn't take until the idle frame.
			workEnded = Timer.stamp();
			lime.utils.Bytes.loadFromFile(path).onComplete(function(_) heard());
		}, function()
		{
			try sys.FileSystem.deleteFile(path) catch (error:Dynamic) {}
		}, null, 850, StrictTiming.atMost(HEARD_IN_A_REFRESH, Math.POSITIVE_INFINITY));
	}

	/** A background worker's messages are heard on the main thread the same way **/
	@:timeout(30000)
	public function testABackgroundWorkersMessageIsHeardWhenItIsSentWithAnIdleFrameRate(async:Async):Void
	{
		var worker = new BackgroundWorker();
		var heardNow:Void->Void = null;

		// Once, as every listener of doWork runs for each delivery
		worker.doWork.add(function(_)
		{
			Sys.sleep(0.3);
			workEnded = Timer.stamp();
			worker.sendComplete();
		});
		worker.onComplete.add(function(_) if (heardNow != null) heardNow());

		delivery(async, "the completion a background worker sent", function(heard:Void->Void)
		{
			heardNow = heard;
			worker.run();
		});
	}

	#if (haxe_ver >= 4.2)
	/**
		The main thread's events are run with the timers, between frames as well, and the loop is
		woken for one another thread gives it. The frame loop bench has the time an event waits
		where no timer runs.
	**/
	@:timeout(30000)
	public function testAnEventAnotherThreadGivesTheMainThreadRunsWhenItIsGivenWithAnIdleFrameRate(async:Async):Void
	{
		var main = Thread.current();

		delivery(async, "an event another thread gave the main thread", function(heard:Void->Void)
		{
			Thread.create(function()
			{
				Sys.sleep(0.3);
				workEnded = Timer.stamp();
				main.events.run(heard);
			});
		});
	}
	#end

	/** WebSockets are polled, between frames as well while any is open **/
	@:timeout(30000)
	public function testAWebSocketsMessageIsHeardWhenItComesWithAnIdleFrameRate(async:Async):Void
	{
		if (!WebSocketServer.isSupported)
		{
			Assert.pass();
			async.done();
			return;
		}

		var server = new WebSocketServer();
		var client = new WebSocket();
		var accepted:WebSocket = null;
		var connected = false;

		server.onConnect.add(function(socket) accepted = socket);
		Assert.isTrue(server.listen(0, "127.0.0.1"), "the server did not listen");
		client.onConnect.add(function() connected = true);
		client.connect("ws://127.0.0.1:" + server.localPort + "/");

		delivery(async, "a message that came to a WebSocket", function(heard:Void->Void)
		{
			accepted.onText.add(function(_) heard());

			// A timer runs on its own with an idle frame rate
			Timer.delay(function()
			{
				workEnded = Timer.stamp();
				client.sendText("now");
			}, 300);
		}, function()
		{
			client.close();
			server.close();
		}, function() return connected && accepted != null);
	}

	/** What a web view reports is read between frames as well **/
	@:timeout(45000)
	public function testAWebViewsMessageIsHeardWhenItIsPostedWithAnIdleFrameRate(async:Async):Void
	{
		if (!WebView.isSupported)
		{
			trace("No web engine here, so what a web view reports was not tested");
			Assert.pass();
			async.done();
			return;
		}

		var view = new WebView();
		var loaded = false;
		view.onLoad.add(function() loaded = true);
		view.loadHTML("<!doctype html><html><body></body></html>");

		delivery(async, "a message a web view posted", function(heard:Void->Void)
		{
			view.onMessage.add(function(_) heard());

			Timer.delay(function()
			{
				workEnded = Timer.stamp();
				view.evaluateJavaScript("window.chrome.webview.postMessage('now');");
			}, 300);
		}, function() view.close(), function() return loaded, 150, StrictTiming.atMost(#if windows HEARD_IN_A_REFRESH #else HEARD_FROM_WEBKIT #end, Math.POSITIVE_INFINITY));
	}

	// Not on macOS, whose file events come a while after the change
	#if (windows || linux)
	/** What a file watcher saw is heard on the main thread the same way **/
	@:timeout(30000)
	public function testAChangeAFileWatcherSawIsHeardOfWhenItHappensWithAnIdleFrameRate(async:Async):Void
	{
		var directory = haxe.io.Path.join([Sys.getCwd(), "FrameLoopTestWatched"]);
		if (!sys.FileSystem.exists(directory)) sys.FileSystem.createDirectory(directory);
		for (name in sys.FileSystem.readDirectory(directory)) sys.FileSystem.deleteFile(haxe.io.Path.join([directory, name]));
		var added = 0;

		var watcher = new FileWatcher();

		if (!watcher.addDirectory(directory, false))
		{
			trace("The directory could not be watched, so what a file watcher reports was not tested");
			Assert.pass();
			async.done();
			return;
		}

		// Each delivery comes before the idle frame, within 150 ms. How quickly most come, the median, is checked by
		// soak.py with lime_strict_timing: on ARM64 Linux CI half came at once and half a refresh later, a median of 17 ms
		delivery(async, "a file added to a watched directory", function(heard:Void->Void)
		{
			watcher.onAdd.add(function(_) heard());
			watcher.onModify.add(function(_) heard());

			// A new file each time, as saving the same one again may report nothing
			Timer.delay(function()
			{
				workEnded = Timer.stamp();
				sys.io.File.saveContent(haxe.io.Path.join([directory, "added" + (added++) + ".txt"]), "now");
			}, 300);
		}, function()
		{
			watcher.removeDirectory(directory);

			try
			{
				for (name in sys.FileSystem.readDirectory(directory)) sys.FileSystem.deleteFile(haxe.io.Path.join([directory, name]));
				sys.FileSystem.deleteDirectory(directory);
			}
			catch (error:Dynamic) {}
		}, null, 150, #if lime_strict_timing MEDIAN_WITHIN #else Math.POSITIVE_INFINITY #end);
	}
	#end

	// When the work of a delivery test ended, by Timer.stamp(), from whichever thread it ran on
	private static var workEnded = 0.0;

	// How many times each delivery test delivers, and the median time from the end of the work to it being heard. A
	// loaded file and a web view's message come a refresh after they end, some 17 ms on Windows, so theirs is wider,
	// and so close to what they take that it is held only where soak.py builds with lime_strict_timing, as the file
	// watcher's is. Each delivery is still to be heard within its bound, well before the idle frame
	private static inline var DELIVERIES = 15;
	private static inline var MEDIAN_WITHIN = 15;
	private static inline var HEARD_IN_A_REFRESH = 25;

	// WebKit, on Linux and macOS, evaluates the script and posts the message back through its web process, which on
	// top of the refresh takes from 1 ms to tens of ms: medians of 21 to 24 ms in WSL and 28 to 29 on CI's runners, where
	// waiting for the idle frame would be up to a second
	private static inline var HEARD_FROM_WEBKIT = 40;

	/**
		Sets an idle frame rate of 1 and, as an idle frame ends, calls `start`, which begins work
		that ends some 300 ms later, sets `workEnded` as it does, and has its listener call the
		function it is given. With nothing to bring it forward, the listener would hear in the
		next idle frame, 700 ms after the work ended. `ready` is waited for first, at the frame rate.

		The loop also wakes for every timer, and utest keeps one going every 100 ms while it runs,
		each of which hands over what is waiting, so a single delivery heard within 150 ms passed with
		the delivery's own wake deleted (#2660). So it is delivered `DELIVERIES` times, each from a
		different point between those wakes, and the median time to be heard is to be under
		`medianWithin` milliseconds. With the main thread events' wake deleted, the event test's
		median was 27 ms on Windows, where these wakes came some 70 ms apart, and with it a
		millisecond or two. Outside Windows the loop also wakes every 8 or 16 ms while it rests
		(#2633), so until that is fixed the median stays low there with a wake deleted, and these
		tests can only fail on Windows. Each is to be heard within `within` milliseconds, with one
		late delivery let go, as a busy runner can stall once, and before any update, as nothing
		here asks for a frame. Each call of `start` gets a function of its own, so a listener it
		added for an earlier delivery hears nothing.
	**/
	private function delivery(async:Async, what:String, start:(Void->Void)->Void, ?finish:Void->Void, ?ready:Void->Bool, within:Float = 150,
			medianWithin:Float = MEDIAN_WITHIN):Void
	{
		var application = Application.current;
		var updates = 0;
		var delivered = 0;
		var updatesAtStart = -1;
		var updatesWhenHeard = 0;
		var heardAt = -1.0;
		var startedAt = 0.0;
		var begun = Timer.stamp();
		var idle = false;
		var finished = false;
		var waits:Array<Float> = [];
		var late:Array<String> = [];
		var framesBetween = 0;
		var listener:Int->Void = null;
		workEnded = 0.0;

		var end = function(failure:String)
		{
			if (finished) return;
			finished = true;
			application.onUpdate.remove(listener);
			restorePace();
			if (finish != null) finish();

			Timer.delay(function()
			{
				if (failure != null)
				{
					Assert.fail(failure);
				}
				else
				{
					var usual = median(waits);
					Assert.isTrue(usual < medianWithin, what + ", delivered " + waits.length + " times into a wait of a second for an idle frame, was heard of a median "
						+ round(usual) + " ms after it ended (" + [for (wait in waits) round(wait)].join(", ") + " ms)");
					Assert.isTrue(late.length <= 1, what + " was heard of " + late.join(", ") + " ms after it ended, where " + within
						+ " is allowed, and once over it in " + waits.length);

					// It is handed over between frames, and brings none
					Assert.equals(0, framesBetween, "there were " + framesBetween + " updates between " + what
						+ " being begun and being heard of, over " + waits.length + " deliveries, where no frame was asked for");
				}

				async.done();
			}, 1);
		};

		// Starts the next delivery, in an update, after a delay that moves it to another point between utest's timers
		var begin = function()
		{
			var current = ++delivered;
			heardAt = -1;
			workEnded = 0.0;
			updatesAtStart = updates;
			startedAt = Timer.stamp();

			Timer.delay(function()
			{
				if (finished) return;
				start(function()
				{
					if (current != delivered || heardAt >= 0) return;
					heardAt = Timer.stamp();
					updatesWhenHeard = updates;
				});
			}, (current * 37) % 100);
		};

		listener = function(_:Int)
		{
			var now = Timer.stamp();

			if (!idle)
			{
				// At the frame rate still
				if (ready == null || ready())
				{
					idle = true;
					pace(FrameProfile.BALANCED, 60, idleAt(1));
				}
				else if (now - begun > 8)
				{
					end(what + " could not be set up");
				}

				return;
			}

			updates++;

			if (heardAt >= 0)
			{
				var waited = (heardAt - workEnded) * 1000;
				waits.push(waited);
				if (waited >= within) late.push(Std.string(round(waited)));
				framesBetween += updatesWhenHeard - updatesAtStart;

				// The next starts in this update, which the test asked for once the last was heard
				if (delivered >= DELIVERIES) end(null);
				else begin();
			}
			else if (delivered > 0 && now - startedAt > 4)
			{
				end(what + " was not heard of at all" + (delivered > 1 ? " in delivery " + delivered : ""));
			}
			else if (delivered == 0 && updates == 2)
			{
				// The first update may be one that was due before the idle frame rate was set
				begin();

				// Each delivery ends in an update, which this thread asks for once the listener has
				// heard. A timer that looked for that would run the main thread's events and
				// poll the sockets as it did, which is what is being tested. It asks once for each
				// delivery: asked again just after the update that began the next one, it would
				// bring an update into that one.
				var asked = 0;
				Thread.create(function()
				{
					while (!finished)
					{
						Sys.sleep(0.02);
						var current = delivered;
						if (heardAt >= 0 && asked != current)
						{
							asked = current;
							application.requestFrame();
						}
						else if (delivered > 0 && Timer.stamp() - startedAt > 4)
						{
							application.requestFrame();
						}
					}
				});
			}
		};

		// Ahead of every other listener, so an update that hands something over is counted first
		application.onUpdate.add(listener, false, 1000);
		cleanups.push(function()
		{
			finished = true;
			application.onUpdate.remove(listener);
		});
	}

	// Vertical sync

	/**
		With vertical sync on, each swap waits for the display, so frames come as often as the swaps
		let them, however many more the frame rate allows. That is the display's refresh rate where
		a swap takes one refresh, and less where it takes more, as on CI's macOS runners, whose swaps
		reach about half the rate their displays report. So the frames are held to the refresh rate
		at most, and to no less than the rate an uncapped loop gets from the swaps.

		The test compared a run with vertical sync on only with an uncapped run with it on too, so
		both were held by the swap alone, and where vertical sync held nothing, the uncapped run was
		fast, the swaps were taken not to wait, and the test passed saying so (#2647). The frames are
		now held to the display's refresh rate, a run with vertical sync off at the same frame rate
		must not be, and where LIME_TEST_VSYNC is 1, as on a runner whose shown OpenGL window has a
		swap that waits, swaps that don't wait are a failure.
	**/
	@:timeout(30000)
	public function testVerticalSyncHoldsFramesToTheDisplay(async:Async):Void
	{
		swapsWait(async, function(window:Window, refresh:Float, uncapped:Float, wait:Bool)
		{
			if (!wait)
			{
				var said = "swaps do not wait for the display here (" + round(uncapped) + " frames a second uncapped with vertical sync on, at "
					+ refresh + " Hz)";
				if (Sys.getEnv("LIME_TEST_VSYNC") == "1")
				{
					Assert.fail(said + ", though LIME_TEST_VSYNC says they do");
				}
				else
				{
					trace("S" + said.substr(1) + ", so frames held to the display were not tested");
					Assert.pass();
				}
				async.done();
				return;
			}

			var capped = refresh * 4;
			pace(FrameProfile.BALANCED, capped, null, VSyncMode.OFF);

			frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
			{
				var off = rateOf(times);
				pace(FrameProfile.BALANCED, capped, null, VSyncMode.ON);

				frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
				{
					var on = rateOf(times);
					var label = "at a frame rate of " + capped + " on a " + refresh + " Hz display, where swaps allow " + round(uncapped)
						+ " frames a second, there were " + round(off) + " updates a second with vertical sync off and " + round(on) + " with it on";

					// Held to the display, at most, and as often as the swaps let it. Each rate is taken over a second,
					// which a stall on a busy runner takes a share of, so the rates are held to their tight bounds only
					// where soak.py builds with lime_strict_timing. Everywhere else, on comes to more than half of what
					// the swaps allow, where a loop that waits for the display on top of its own pacing gives half,
					// and off to more than the display holds frames to
					Assert.isTrue(on <= refresh * 1.15, label + ": vertical sync didn't hold frames to the display");
					Assert.isTrue(on >= uncapped * StrictTiming.atLeast(0.7, 0.55), label + ": vertical sync held frames below what the swaps allow");
					// And by vertical sync, not by the frame rate or the drawing
					Assert.isTrue(off >= refresh * StrictTiming.atLeast(1.5, 1.15), label + ": frames were held to the display with vertical sync off too, as a driver that forces vertical sync also does");
					async.done();
				});
			});
		});
	}

	/**
		Idle events, in which the incremental collector takes its steps, were dispatched only from the
		wait for the next frame, and a loop paced by swaps that wait has a period of 0, so it never
		waited and the idle step never ran in the most common setup, a window drawn every refresh with
		vertical sync (#2636). An idle listener is called there too.
	**/
	@:timeout(30000)
	public function testAnIdleListenerIsCalledWhileSwapsPaceTheFrames(async:Async):Void
	{
		swapsWait(async, function(window:Window, refresh:Float, uncapped:Float, wait:Bool)
		{
			if (!wait)
			{
				var said = "swaps do not wait for the display here (" + round(uncapped) + " frames a second uncapped with vertical sync on, at "
					+ refresh + " Hz)";
				if (Sys.getEnv("LIME_TEST_VSYNC") == "1")
				{
					Assert.fail(said + ", though LIME_TEST_VSYNC says they do");
				}
				else
				{
					trace("S" + said.substr(1) + ", so idle listeners while swaps pace the frames were not tested");
					Assert.pass();
				}
				async.done();
				return;
			}

			var application = Application.current;
			var backend = @:privateAccess application.__backend;
			var previous = @:privateAccess backend.__idleCallback;
			var calls = 0;
			var updates = 0;

			// Counted from the first update the frames below measure: the change of pace can leave one wait, and
			// an idle event in it, before the swaps pace the frames
			var counting = function(_:Int) if (++updates == 6) calls = 0;
			application.onUpdate.add(counting);
			cleanups.push(function() application.onUpdate.remove(counting));
			cleanups.push(function() @:privateAccess backend.__setIdleCallback(previous));
			@:privateAccess backend.__setIdleCallback(function() calls++);

			pace(FrameProfile.BALANCED, refresh * 4, null, VSyncMode.ON);

			frames(1, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
			{
				application.onUpdate.remove(counting);
				@:privateAccess backend.__setIdleCallback(previous);
				// The step runs in the time a frame leaves before the next, so on most frames: a quarter of them
				// allows for frames that leave too little
				Assert.isTrue(calls >= times.length / 4, "an idle listener was called " + calls + " times over " + times.length
					+ " frames paced by swaps that wait, at " + refresh + " Hz");
				async.done();
			});
		});
	}

	/**
		Where a swap returns at once, as when a driver forces vertical sync off, in a remote session
		or in a virtual machine, frames are timed at the frame rate until a swap is seen to wait
		again. The time an application takes to draw is not the swap waiting: taken for it, each
		timed frame would end the timing, and frames would come as fast as they are drawn until the
		swaps were seen not to wait again.

		Here drawing takes over a quarter of a refresh, and a frame under half of one.
	**/
	@:timeout(30000)
	public function testVerticalSyncThatDoesNotWaitKeepsTheFrameRateWhileDrawingIsSlow(async:Async):Void
	{
		unpacedSwaps(0.36, async);
	}

	/** And here a frame takes most of a refresh, which is still closer together than a display would pace them **/
	@:timeout(30000)
	public function testVerticalSyncThatDoesNotWaitKeepsTheFrameRateWhileFramesAreLong(async:Async):Void
	{
		unpacedSwaps(0.7, async);
	}

	private function unpacedSwaps(share:Float, async:Async):Void
	{
		swapsWait(async, function(window:Window, refresh:Float, uncapped:Float, wait:Bool)
		{
			if (wait)
			{
				trace("Swaps wait for the display here (" + round(uncapped) + " frames a second uncapped, at " + refresh
					+ " Hz), so vertical sync that does not wait was not tested");
				Assert.pass();
				async.done();
				return;
			}

			var draw = (1 / refresh) * share;
			var slow = function(_) spin(draw);

			window.onRender.add(slow);
			cleanups.push(function() window.onRender.remove(slow));
			pace(FrameProfile.BALANCED, refresh, null, VSyncMode.ON);

			frames(1.5, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
			{
				window.onRender.remove(slow);

				var rate = rateOf(times);
				Assert.isTrue(rate <= refresh * 1.1,
					"with vertical sync on at " + refresh + " frames a second, where swaps do not wait (" + round(uncapped)
					+ " frames a second uncapped), drawing for " + round(draw * 1000) + " ms gave " + round(rate) + " updates a second");
				async.done();
			}, 12);
		});
	}

	/**
		Gives the application's window, its display's refresh rate, the updates a second of an uncapped
		loop with vertical sync on, and whether that shows swaps waiting for the display: nothing else
		holds an uncapped loop to it. Where no window is drawn with OpenGL, whose swap is what waits, the
		test passes saying so, or fails where LIME_TEST_VSYNC says there is one.
	**/
	private function swapsWait(async:Async, check:Window->Float->Float->Bool->Void):Void
	{
		// The tests start before the application's own window opens, so a hidden window another test
		// made first can be Application.current.window: any window shown and drawn with OpenGL will do
		var window:Window = null;
		for (shown in Application.current.windows)
		{
			if (shown.context != null && !shown.hidden && !shown.minimized
				&& (shown.context.type == RenderContextType.OPENGL || shown.context.type == RenderContextType.OPENGLES))
			{
				window = shown;
				break;
			}
		}

		if (window == null)
		{
			if (Sys.getEnv("LIME_TEST_VSYNC") == "1")
			{
				Assert.fail("there is no window drawn with OpenGL here, though LIME_TEST_VSYNC says there is one whose swaps wait");
			}
			else
			{
				trace("There is no window drawn with OpenGL here, so frames paced by vertical sync were not tested");
				Assert.pass();
			}
			async.done();
			return;
		}

		var refresh:Float = window.displayMode != null ? window.displayMode.refreshRate : 0;
		if (refresh <= 0)
		{
			refresh = 60;
			trace("The display gives no refresh rate here, so frames paced by vertical sync were held to 60 Hz");
		}

		pace(FrameProfile.UNCAPPED, refresh, null, VSyncMode.ON);

		frames(0.5, function(times:Array<Float>, deltas:Array<Int>, cpu:Float)
		{
			var uncapped = rateOf(times);
			check(window, refresh, uncapped, uncapped <= refresh * 1.5);
		});
	}

	// Helpers

	#if windows
	private static inline var MOVES = 40;

	// Posts mouse moves to a hidden window together, with updates and mouse move listeners that take
	// as long as given, and gives the place each move heard was posted at, and the frame it came before
	private function inputBehindFrames(update:Float, listener:Float, async:Async, check:Array<Int>->Array<Int>->Void):Void
	{
		var application = Application.current;
		var window = openHiddenWindow();

		if (window == null)
		{
			async.done();
			return;
		}

		pace(FrameProfile.BALANCED, 60);

		var frame = 0;
		var heard:Array<Int> = [];
		var heardAt:Array<Int> = [];
		var start = 0.0;
		var finished = false;

		var onMove = function(x:Float, y:Float)
		{
			// The real cursor is not over the window, so SDL may add a move to its edge
			if (y != 7 || x < 1 || x > MOVES) return;
			heard.push(Std.int(x));
			heardAt.push(frame);
			spin(listener);
		};

		var onUpdate:Int->Void = null;
		onUpdate = function(_:Int)
		{
			frame++;
			spin(update);

			if (finished || start == 0 || (heardAt.length < MOVES && Timer.stamp() - start < 8)) return;

			finished = true;
			application.onUpdate.remove(onUpdate);
			window.onMouseMove.remove(onMove);
			restorePace();

			Timer.delay(function()
			{
				Assert.equals(MOVES, heardAt.length);
				if (heardAt.length > 1) check(heard, heardAt);
				async.done();
			}, 1);
		};

		window.onMouseMove.add(onMove);
		application.onUpdate.add(onUpdate);
		cleanups.push(function()
		{
			application.onUpdate.remove(onUpdate);
			window.onMouseMove.remove(onMove);
		});

		// WM_MOUSEMOVE, each at a place of its own, as SDL drops a move to where the mouse is
		var messages = [for (i in 0...MOVES) [0x0200, 0, i + 1, 7]];

		if (!postMessages(window, messages, 0))
		{
			finished = true;
			Assert.fail("the mouse messages could not be posted");
			async.done();
			return;
		}

		start = Timer.stamp();
	}

	private static inline var STREAM = 400;

	// Posts mouse moves to a hidden window 2 ms apart, at 10 frames a second, and gives how many were
	// posted and heard, how many turns of the loop they were heard in, and the seconds from the first
	// to the last. Moves handled in one turn come within microseconds of each other, and turns are a
	// wait apart.
	private function inputStream(profile:FrameProfile, async:Async, check:Int->Int->Int->Float->Void):Void
	{
		var application = Application.current;
		var window = openHiddenWindow();

		if (window == null)
		{
			async.done();
			return;
		}

		pace(profile, 10);

		var heard = 0;
		var wakes = 0;
		var first = 0.0;
		var last = 0.0;
		var posted = false;
		var postedAt = 0.0;
		var failed = false;
		var finished = false;

		var onMove = function(x:Float, y:Float)
		{
			if (y != 9 || x < 1 || x > 60) return;

			var now = Timer.stamp();
			if (heard == 0) first = now;

			// Half a millisecond or more since the last move heard is another turn
			if (heard == 0 || now - last >= 0.0005) wakes++;
			last = now;
			heard++;
		};

		var onUpdate:Int->Void = null;
		onUpdate = function(_:Int)
		{
			if (finished || !posted) return;

			// Moves that were posted and not heard within three seconds aren't coming
			var unheard = failed || (heard == 0 && Timer.stamp() - postedAt > 3);
			if (!unheard && (heard == 0 || (heard < STREAM && Timer.stamp() - last < 1.5))) return;

			finished = true;
			application.onUpdate.remove(onUpdate);
			window.onMouseMove.remove(onMove);
			restorePace();

			var seconds = last - first;
			Timer.delay(function()
			{
				if (failed) Assert.fail("the mouse messages could not be posted");
				else if (heard == 0) Assert.fail("none of the " + STREAM + " mouse moves posted was heard");
				else check(STREAM, heard, wakes, seconds);
				async.done();
			}, 1);
		};

		window.onMouseMove.add(onMove);
		application.onUpdate.add(onUpdate);
		cleanups.push(function()
		{
			application.onUpdate.remove(onUpdate);
			window.onMouseMove.remove(onMove);
		});

		// Each at another place than the one before, as SDL drops a move to where the mouse is
		var messages = [for (i in 0...STREAM) [0x0200, 0, (i % 60) + 1, 9]];

		Thread.create(function()
		{
			failed = !postMessages(window, messages, 2);
			postedAt = Timer.stamp();
			posted = true;
		});

		// Until the first move is heard
		last = Timer.stamp();
		first = last;
	}

	/**
		Posts each message, wParam and position to the window through PowerShell, the milliseconds given
		apart, and returns once they are in its queue
	**/
	private static function postMessages(window:Window, messages:Array<Array<Int>>, apart:Float):Bool
	{
		var hwnd = Int64.toStr(window.nativeHandle.window);
		var script = "$ErrorActionPreference = 'Stop'\n"
			+ "Add-Type -Namespace LimeTest -Name User32 -MemberDefinition '[DllImport(\"user32.dll\")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);'\n"
			+ "$h = [IntPtr][Int64]" + hwnd + "\n$ok = $true\n";

		if (apart > 0)
		{
			// A loop that keeps time by the clock, as a sleep lasts as long as the system's timer allows
			script += "$m = @(" + [for (message in messages) Std.string(message[2] + (message[3] << 16))].join(",") + ")\n"
				+ "$w = [Diagnostics.Stopwatch]::StartNew()\n"
				+ "for ($i = 0; $i -lt $m.Length; $i++) {\n"
				+ "  while ($w.Elapsed.TotalMilliseconds -lt $i * " + apart + ") { }\n"
				+ "  $ok = [LimeTest.User32]::PostMessage($h, " + messages[0][0] + ", [IntPtr]" + messages[0][1] + ", [IntPtr]$m[$i]) -and $ok\n"
				+ "}\n";
		}
		else
		{
			for (message in messages)
			{
				script += "$ok = [LimeTest.User32]::PostMessage($h, " + message[0] + ", [IntPtr](" + message[1] + "), [IntPtr](" + message[2] + " + ("
					+ message[3] + " -shl 16))) -and $ok\n";
			}
		}

		script += "if (-not $ok) { exit 1 }\n";

		var process = powerShell(script);
		var exitCode = process.exitCode();
		process.close();
		return exitCode == 0;
	}

	/**
		Posts mouse moves to the window through PowerShell, the milliseconds given apart, and after
		every so many sends it a message and waits for the answer. Returns how long each of those
		waited, in milliseconds.
	**/
	private static function sendDuringMoves(window:Window, moves:Int, apart:Float, every:Int):Array<Float>
	{
		var hwnd = Int64.toStr(window.nativeHandle.window);
		var script = "$ErrorActionPreference = 'Stop'\n"
			+ "Add-Type -Namespace LimeTest -Name User32 -MemberDefinition '[DllImport(\"user32.dll\")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);"
			+ " [DllImport(\"user32.dll\")] public static extern IntPtr SendMessageTimeoutW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);'\n"
			+ "$h = [IntPtr][Int64]" + hwnd + "\n"
			+ "$r = [IntPtr]::Zero\n"
			+ "$w = [Diagnostics.Stopwatch]::StartNew()\n"
			+ "for ($i = 0; $i -lt " + moves + "; $i++) {\n"
			+ "  while ($w.Elapsed.TotalMilliseconds -lt $i * " + apart + ") { }\n"
			+ "  [void][LimeTest.User32]::PostMessage($h, 0x0200, [IntPtr]0, [IntPtr](($i % 60) + 1 + (9 -shl 16)))\n"
			+ "  if ($i % " + every + " -eq " + (every - 1) + ") {\n"
			+ "    $t = $w.Elapsed.TotalMilliseconds\n"
			// WM_NULL, which a window answers and does nothing about
			+ "    [void][LimeTest.User32]::SendMessageTimeoutW($h, 0, [IntPtr]0, [IntPtr]0, 0, 2000, [ref]$r)\n"
			+ "    [Console]::Out.WriteLine(($w.Elapsed.TotalMilliseconds - $t).ToString([Globalization.CultureInfo]::InvariantCulture))\n"
			+ "  }\n"
			+ "}\n";

		var process = powerShell(script);
		var output = process.stdout.readAll().toString();
		var exitCode = process.exitCode();
		process.close();

		var waits:Array<Float> = [];

		if (exitCode == 0)
		{
			for (line in output.split("\n"))
			{
				var wait = Std.parseFloat(StringTools.trim(line));
				if (!Math.isNaN(wait)) waits.push(wait);
			}
		}

		return waits;
	}

	private static function powerShell(script:String):sys.io.Process
	{
		// An encoded command is UTF-16, and needs no quoting
		var utf16 = Bytes.alloc(script.length * 2);
		for (i in 0...script.length)
		{
			utf16.setUInt16(i * 2, StringTools.fastCodeAt(script, i));
		}

		// HashLink starts a process by its path, without looking through PATH
		var root = Sys.getEnv("SystemRoot");
		var path = root != null ? root + "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" : null;
		var executable = path != null && sys.FileSystem.exists(path) ? path : "powershell";

		return new sys.io.Process(executable, ["-NoProfile", "-NonInteractive", "-EncodedCommand", Base64.encode(utf16)]);
	}
	#end

	private function openHiddenWindow():Window
	{
		if (hiddenWindow == null)
		{
			// Left open, hidden, as closing the last window of the application ends it
			hiddenWindow = Application.current.createWindow({
				width: 64,
				height: 64,
				hidden: true,
				title: "FrameLoopTest"
			});
		}

		if (hiddenWindow == null)
		{
			if (!reported) trace("No window can be created here, so what needs one was not tested");
			reported = true;
			Assert.pass();
		}

		return hiddenWindow;
	}

	/** Frame options with the idle frame rate given **/
	private static function idleAt(rate:Float):FrameOptions
	{
		var options = Application.current.frameOptions;
		options.idleFrameRate = rate;
		return options;
	}

	// Counts the calls of an idle listener over six frames 200 ms apart, one that says it has more to
	// do or one that doesn't, and the frames
	private function idleCalls(more:Bool, done:Int->Int->Void):Void
	{
		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		var previous = @:privateAccess backend.__idleCallback;
		var calls = 0;
		var counting = false;

		cleanups.push(function() @:privateAccess backend.__setIdleCallback(previous));

		@:privateAccess backend.__setIdleCallback(function()
		{
			if (counting) calls++;
			if (more) @:privateAccess backend.__idleAgain = true;
		});

		pace(FrameProfile.BALANCED, 5);

		var settle = 2;
		var updates = 0;
		var listener:Int->Void = null;

		listener = function(_:Int)
		{
			if (settle-- > 0) return;

			if (!counting)
			{
				counting = true;
				return;
			}

			if (++updates < 6) return;

			counting = false;
			application.onUpdate.remove(listener);
			@:privateAccess backend.__setIdleCallback(previous);
			restorePace();

			Timer.delay(function() done(calls, updates), 1);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	/**
		Frames come as given until `restorePace()`. Vertical sync is off unless it is asked for, so they
		are timed. They keep their rate while every window is minimised or hidden, which a desktop
		that shows no windows makes them, so the background frame rate doesn't stand in for the one set.
	**/
	private function pace(profile:FrameProfile, frameRate:Float, ?options:FrameOptions, ?vsync:VSyncMode):Void
	{
		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		paced = true;
		if (options == null) options = application.frameOptions;
		options.backgroundFrameRate = 0;
		backend.configureFrameTiming(profile, frameRate, options);
		backend.setVSyncMode(vsync != null ? vsync : VSyncMode.OFF);
	}

	private function restorePace():Void
	{
		if (!paced) return;
		paced = false;

		var application = Application.current;
		var backend = @:privateAccess application.__backend;
		backend.configureFrameTiming(application.frameProfile, @:privateAccess application.__frameRate, application.frameOptions);
		backend.setVSyncMode(application.vsyncMode);
	}

	/**
		Gives the time of each update for the seconds given, in seconds, the `deltaTime` of each, and the
		processor time the application used between the first and the last, in seconds. The first
		`settle` updates after a change of pace aren't counted. The pace is restored before `done` is called.
	**/
	private function frames(seconds:Float, done:Array<Float>->Array<Int>->Float->Void, settle:Int = 5):Void
	{
		var application = Application.current;
		var times:Array<Float> = [];
		var deltas:Array<Int> = [];
		var cpuStart = 0.0;
		var listener:Int->Void = null;

		listener = function(deltaTime:Int)
		{
			if (settle-- > 0) return;

			if (times.length == 0) cpuStart = Sys.cpuTime();
			times.push(Timer.stamp());
			deltas.push(deltaTime);

			if (times[times.length - 1] - times[0] < seconds) return;

			var cpu = Sys.cpuTime() - cpuStart;
			application.onUpdate.remove(listener);
			restorePace();

			// The tests go on from here, so they leave the update first
			Timer.delay(function() done(times, deltas, cpu), 1);
		};

		application.onUpdate.add(listener);
		cleanups.push(function() application.onUpdate.remove(listener));
	}

	/**
		Uses the processor for the seconds given, as work would, where a sleep may last longer than asked.
		The clock is in milliseconds, so it may end up to one early.
	**/
	private static function spin(seconds:Float):Void
	{
		if (seconds <= 0) return;

		var until = Timer.stamp() + seconds;
		while (Timer.stamp() < until) {}
	}

	/** Updates a second, by the time from the first to the last **/
	private static function rateOf(times:Array<Float>):Float
	{
		if (times.length < 2) return 0;
		return (times.length - 1) / (times[times.length - 1] - times[0]);
	}

	/** The milliseconds from the first update to the last **/
	private static function elapsed(times:Array<Float>):Float
	{
		if (times.length < 2) return 0;
		return (times[times.length - 1] - times[0]) * 1000;
	}

	/** The milliseconds between each update and the one before **/
	private static function intervals(times:Array<Float>):Array<Float>
	{
		return [for (i in 1...times.length) (times[i] - times[i - 1]) * 1000];
	}

	/**
		How far the deltas of the updates drifted from the time that passed between the first of
		them and the last, in milliseconds. An update's time is taken by its listener, and one that
		is called late once would count as drift, so the least distance of the first ten updates
		is set against the least of the last ten.
	**/
	private static function drift(times:Array<Float>, deltas:Array<Float>):Float
	{
		var window = Std.int(Math.min(10, times.length / 2));
		var first = Math.POSITIVE_INFINITY;
		var last = Math.POSITIVE_INFINITY;
		var total = 0.0;

		for (i in 0...times.length)
		{
			// The delta of the first counts from before it
			if (i > 0) total += deltas[i];

			var behind = (times[i] - times[0]) * 1000 - total;
			if (i < window) first = Math.min(first, behind);
			if (i >= times.length - window) last = Math.min(last, behind);
		}

		return (times.length > 1) ? last - first : 0;
	}

	/** The `deltaTime` of every update after the first, which counts from before the first **/
	private static function sum(deltas:Array<Int>):Int
	{
		var total = 0;
		for (i in 1...deltas.length) total += deltas[i];
		return total;
	}

	private static function median(values:Array<Float>):Float
	{
		if (values.length == 0) return 0;
		var sorted = values.copy();
		sorted.sort(Reflect.compare);
		return sorted[sorted.length >> 1];
	}

	private static function round(value:Float):Float
	{
		return Math.round(value * 10) / 10;
	}

	private static function round3(value:Float):Float
	{
		return Math.round(value * 1000) / 1000;
	}

	private static function percent(value:Float):String
	{
		return Math.round(value * 100) + "%";
	}
	#end
}
