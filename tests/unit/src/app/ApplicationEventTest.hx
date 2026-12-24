package app;

import utest.Assert;
import utest.Async;
import utest.Test;
#if (lime_cffi && !macro)
import haxe.Timer;
import lime._internal.backend.native.NativeApplication;
import lime.app.Application;
import lime.system.Display;
import lime.system.System;
import lime.ui.Joystick;
import lime.ui.JoystickHatPosition;
import lime.ui.Touch;
import lime.ui.Window;
#end

/**
	What the native application does with the events its loop hands it. SDL queues events, so one can come for a
	gamepad, a joystick, a finger, a display or a local socket that is gone by then, and it goes nowhere. The time
	before a frame is given to one listener, which says when it wants more of it. A window whose fullscreen changed is
	exposed again while it settles, and a frame a listener cancels isn't shown.
**/
@:access(haxe.Timer)
@:access(lime._internal.backend.native.NativeApplication)
@:access(lime._internal.backend.native.NativeWindow)
@:access(lime.app.Application)
@:access(lime.system.System)
@:access(lime.ui.Joystick)
@:access(lime.ui.Window)
class ApplicationEventTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	private static inline var GONE = 0x3FFFF0;

	private var backend(get, never):NativeApplication;

	private function get_backend():NativeApplication
	{
		return Application.current.__backend;
	}

	/**
		The first tests of a run start before the application has made its window, and a window made here first would be
		taken for it
	**/
	public function setup(async:Async):Void
	{
		async.setTimeout(10000);
		var wait:Void->Void = null;
		wait = function()
		{
			if (Application.current != null && Application.current.window != null) async.done();
			else Timer.delay(wait, 50);
		};
		wait();
	}

	public function testGamepadEventsForAGamepadThatIsGoneAreIgnored():Void
	{
		// Every type but connecting and disconnecting
		for (type in [0, 1, 2, 5, 6, 7, 8])
		{
			quietly("a gamepad event of type " + type, function()
			{
				var info = backend.gamepadEventInfo;
				info.type = cast type;
				info.id = GONE;
				backend.handleGamepadEvent();
			});
		}
	}

	public function testAJoysticksEventsReachItUntilItIsDisconnected():Void
	{
		var heard = [];
		var connected = function(joystick:Joystick)
		{
			heard.push("connect " + joystick.id);
			joystick.onAxisMove.add(function(axis:Int, value:Float) heard.push("axis " + axis + " " + value));
			joystick.onHatMove.add(function(hat:Int, position:JoystickHatPosition) heard.push("hat " + hat + " " + (position : Int)));
			joystick.onButtonDown.add(function(button:Int) heard.push("down " + button));
			joystick.onButtonUp.add(function(button:Int) heard.push("up " + button));
			joystick.onDisconnect.add(function() heard.push("disconnect"));
		};

		Joystick.onConnect.add(connected);
		joystick(CONNECT, 0);
		Joystick.onConnect.remove(connected);

		joystick(AXIS_MOVE, 3, 0, -0.5);
		joystick(HAT_MOVE, 1, JoystickHatPosition.DOWN_LEFT);
		joystick(BUTTON_DOWN, 7);
		joystick(BUTTON_UP, 7);
		joystick(DISCONNECT, 0);

		Assert.isFalse(Joystick.devices.exists(GONE), "a joystick is still listed once it is disconnected");

		for (type in [AXIS_MOVE, HAT_MOVE, BUTTON_DOWN, BUTTON_UP, DISCONNECT])
		{
			quietly("a joystick event of type " + type, function() joystick(type, 1));
		}

		Assert.equals("connect " + GONE + "|axis 3 -0.5|hat 1 12|down 7|up 7|disconnect", heard.join("|"));
	}

	public function testLocalSocketEventsForASocketThatIsGoneAreIgnored():Void
	{
		NativeApplication.deferredException = null;
		NativeApplication.deferredExceptionPending = false;

		// Accept, close, connect, data and error
		for (type in 0...5)
		{
			var info = backend.localSocketEventInfo;
			info.type = cast type;
			info.id = GONE;
			info.length = 0;
			info.error = 0;
			backend.handleLocalSocketEvent();

			// What is thrown there is kept for the next update
			Assert.isFalse(NativeApplication.deferredExceptionPending, "a local socket event of type " + type + " threw " + NativeApplication.deferredException);
			NativeApplication.deferredException = null;
			NativeApplication.deferredExceptionPending = false;
		}
	}

	public function testADisplayThatIsGoneAgainIsNotConnected():Void
	{
		var heard = 0;
		var connected = function(_) heard++;
		Display.onConnect.add(connected);

		quietly("a display event", function()
		{
			var info = backend.orientationEventInfo;
			info.type = cast 2;
			info.display = GONE;
			backend.handleOrientationEvent();
		});

		Display.onConnect.remove(connected);
		Assert.equals(0, heard, "a display that can't be read was given to onConnect");
	}

	public function testAFingerIsFollowedFromItsStartToItsEnd():Void
	{
		var heard = [];
		var say = function(name:String) return function(touch:Touch) heard.push(name + " " + [touch.id, touch.x, touch.y, touch.dx, touch.dy, touch.pressure, touch.device].join(","));
		var start = say("start"), move = say("move"), end = say("end");
		Touch.onStart.add(start);
		Touch.onMove.add(move);
		Touch.onEnd.add(end);

		touch(TOUCH_MOVE, 71, 0.5);
		touch(TOUCH_END, 71, 0.5);
		touch(TOUCH_START, 72, 0.25);
		touch(TOUCH_START, 73, 0.5);
		touch(TOUCH_MOVE, 72, 0.75);
		touch(TOUCH_END, 72, 1);
		touch(TOUCH_MOVE, 72, 0.5);
		touch(TOUCH_END, 72, 0.5);
		// Another finger, which may be given the Touch the first one had
		touch(TOUCH_START, 74, 0.125);
		touch(TOUCH_END, 73, 0.5);
		touch(TOUCH_END, 74, 0.5);

		Touch.onStart.remove(start);
		Touch.onMove.remove(move);
		Touch.onEnd.remove(end);

		Assert.same([
			"start 72,0.25,1.25,2.25,3.25,4.25,72",
			"start 73,0.5,1.5,2.5,3.5,4.5,73",
			"move 72,0.75,1.75,2.75,3.75,4.75,72",
			"end 72,1,2,3,4,5,72",
			"start 74,0.125,1.125,2.125,3.125,4.125,74",
			"end 73,0.5,1.5,2.5,3.5,4.5,73",
			"end 74,0.5,1.5,2.5,3.5,4.5,74"
		], heard);
	}

	// Below zero asks the loop for another idle event before the frame, and anything else lets it sleep
	public function testTheTimeBeforeAFrameIsGivenAgainOnlyWhenAskedFor():Void
	{
		var callback = backend.__idleCallback;
		var calls = 0;
		var more = 2;

		backend.__idleCallback = function()
		{
			calls++;
			if (more-- > 0) backend.__idleAgain = true;
		};
		var answers = [idle(), idle(), idle(), idle()];

		// One that was on its way as the listener was taken off
		backend.__idleCallback = null;
		quietly("an idle event without a listener", function() answers.push(idle()));

		backend.__idleCallback = callback;
		backend.__idleAgain = false;

		Assert.same([true, true, false, false, false], answers);
		Assert.equals(4, calls);
	}

	public function testATimerRunsOnceItIsDueAndIsLetGoOnceItStopped():Void
	{
		// The timers of these events only
		lime._internal.backend.native.NativeTimers.take();
		var others = Timer.sRunningTimers;
		Timer.sRunningTimers = [];

		var runs = 0;
		var kept = [];

		for (i in 0...20)
		{
			var timer = new Timer(60000);
			timer.run = function() runs++;
			lime._internal.backend.native.NativeTimers.take();
			timer.mFireAt = System.__getTimer();
			backend.updateTimer();
			timer.stop();
		}

		var going = new Timer(60000);
		going.run = function() runs++;
		backend.updateTimer();
		for (timer in Timer.sRunningTimers) kept.push(timer == going);
		going.stop();

		Timer.sRunningTimers = others;

		Assert.equals(20, runs, "of 20 timers due at once, " + runs + " ran, or one ran before it was due");
		Assert.same([true], kept, "the timers kept, by whether they still run: " + kept);
	}

	#if (haxe_ver >= 4.2)
	#if target.threaded
	// The thread waits for as long as the application runs, and one for each change of the frame rate would add up
	public function testOneThreadWatchesTheMainThreadsEvents():Void
	{
		backend.__watchMainThreadEvents();
		var watcher = NativeApplication.__eventWatcher;
		backend.__watchMainThreadEvents();

		Assert.notNull(watcher);
		Assert.isTrue(watcher == NativeApplication.__eventWatcher, "a second thread was started");
	}
	#end
	#end

	#if (windows && !winrt)
	/**
		While Windows runs a loop of its own, as while a window is resized, the application's callbacks run from native
		code that can't be thrown through. The first exception is kept until the application's loop has control again,
		and nothing more of the application runs before that.
	**/
	public function testNothingRunsInAModalLoopAfterACallbackThrew():Void
	{
		var calls = 0;
		var callback = function() calls++;

		backend.runModalCallback(callback);
		Assert.equals(1, calls, "a callback did not run");

		// As it is left once a callback threw, without telling the native loop, which would throw it from the run
		backend.modalException = "thrown while a window was resized";
		backend.modalExceptionPending = true;
		backend.runModalCallback(callback);
		Assert.equals(1, calls, "a callback ran after one threw");

		var thrown:Dynamic = null;
		try
		{
			backend.rethrowModalException();
		}
		catch (e:Dynamic)
		{
			thrown = e;
		}

		Assert.equals("thrown while a window was resized", Std.string(thrown));
		backend.runModalCallback(callback);
		Assert.equals(2, calls, "callbacks did not run again once the exception was thrown");
	}
	#end

	#if ((windows || mac || linux) && !rpi && !lime_skip_invisible_windows)
	public function testAWindowThatChangedFullscreenIsExposedForTwoFrames():Void
	{
		var window = create();
		if (window == null) return;

		var exposed = [];
		var frame = 0;
		window.onExpose.add(function() exposed.push(frame));
		window.__backend.__exposeFrames = 2;

		for (i in 0...4)
		{
			frame = i;
			render(window);
		}

		window.onExpose.removeAll();
		Assert.same([0, 1], exposed);
	}

	// The frame goes over the windows there were as it began, and one closed since has nothing to draw to
	public function testAWindowClosedWhileAnotherRendersIsNotRendered():Void
	{
		var first = create();
		var second = create();
		if (first == null || second == null) return;

		var heard = [];
		first.onRender.add(function(_)
		{
			heard.push("first");
			second.close();
		});
		second.onRender.add(function(_) heard.push("second"));

		render(first, second);
		first.onRender.removeAll();

		Assert.equals("first", heard.join(","));
	}

	#if lime_cairo
	// Canceling onRender keeps what the window shows, as for an application that found nothing to draw
	public function testACanceledFrameIsNotShown():Void
	{
		var window = create();
		if (window == null) return;

		var color = "";
		var cancel = false;
		var drawn = false;
		window.onRender.add(function(context)
		{
			var cairo = context.cairo;
			drawn = cairo != null;
			if (!drawn) return;
			cairo.setSourceRGB(color == "red" ? 1 : 0, color == "green" ? 1 : 0, color == "blue" ? 1 : 0);
			cairo.paint();
			if (cancel) window.onRender.cancel();
		});

		var shown = [];
		for (step in [{color: "red", cancel: false}, {color: "green", cancel: true}, {color: "blue", cancel: false}])
		{
			color = step.color;
			cancel = step.cancel;
			render(window);
			if (!drawn)
			{
				// As on GitHub's Intel Macs, where SDL has no renderer
				trace("Nothing can be drawn with Cairo here, so a canceled frame was not tested");
				window.onRender.removeAll();
				Assert.pass();
				return;
			}
			var image = window.readPixels();
			shown.push(image != null ? StringTools.hex(image.getPixel32(8, 8, RGBA32), 8) : "nothing");
		}

		window.onRender.removeAll();
		Assert.same(["FF0000FF", "FF0000FF", "0000FFFF"], shown);
	}
	#end

	private static function create():Window
	{
		// Left open, hidden, as closing the last window of the application ends it
		var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "ApplicationEventTest", context: {type: CAIRO}});

		if (window == null || window.context == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("No window can be drawn here, so its frames were not tested");
			Assert.pass();
			return null;
		}

		return window;
	}

	/** Renders one frame of the application, with these windows alone **/
	private function render(window:Window, other:Window = null):Void
	{
		var application = Application.current;
		var windows = application.__windows;
		application.__windows = other != null ? [window, other] : [window];

		quietly("a frame", function()
		{
			backend.renderEventInfo.type = cast 0;
			backend.handleRenderEvent();
		});

		if (other != null && application.windows.indexOf(other) == -1) windows.remove(other);
		application.__windows = windows;
	}
	#end

	private static inline var AXIS_MOVE = 0;
	private static inline var HAT_MOVE = 1;
	private static inline var BUTTON_DOWN = 3;
	private static inline var BUTTON_UP = 4;
	private static inline var CONNECT = 5;
	private static inline var DISCONNECT = 6;

	private static inline var TOUCH_START = 0;
	private static inline var TOUCH_END = 1;
	private static inline var TOUCH_MOVE = 2;

	private function joystick(type:Int, index:Int, value:Int = 0, x:Float = 0):Void
	{
		// The event as native code fills it in, then the handler it calls
		var info = backend.joystickEventInfo;
		info.type = cast type;
		info.id = GONE;
		info.index = index;
		info.eventValue = value;
		info.x = x;
		backend.handleJoystickEvent();
	}

	private function touch(type:Int, id:Int, x:Float):Void
	{
		var info = backend.touchEventInfo;
		info.type = cast type;
		info.id = id;
		info.x = x;
		info.y = x + 1;
		info.dx = x + 2;
		info.dy = x + 3;
		info.pressure = x + 4;
		info.device = id;
		info.timestamp = 0;

		quietly("a touch event of type " + type, backend.handleTouchEvent);
	}

	/** Whether the loop is asked for another idle event **/
	private function idle():Bool
	{
		var info = backend.applicationEventInfo;
		info.type = cast 2;
		info.deltaTime = 0;
		backend.handleApplicationEvent();
		return info.deltaTime < 0;
	}

	private static function quietly(what:String, event:Void->Void):Void
	{
		try
		{
			event();
			Assert.pass();
		}
		catch (e:Dynamic)
		{
			Assert.fail(what + " threw " + e);
		}
	}
	#end
}
