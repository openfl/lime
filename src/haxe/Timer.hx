package haxe;

#if (!lime_cffi || macro)
// Original haxe.Timer class

/*
 * Copyright (C)2005-2018 Haxe Foundation
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 * DEALINGS IN THE SOFTWARE.
 */
/**
	The Timer class allows you to create asynchronous timers on platforms that
	support events.

	The intended usage is to create an instance of the Timer class with a given
	interval, set its run() method to a custom function to be invoked and
	eventually call stop() to stop the Timer.

	Note that a running Timer may or may not prevent the program to exit
	automatically when main() returns.

	It is also possible to extend this class and override its run() method in
	the child class.
**/
class Timer
{
	#if (flash || js)
	private var id:Null<Int>;
	#elseif java
	private var timer:java.util.Timer;
	private var task:java.util.TimerTask;
	#elseif (haxe_ver >= "3.4.0")
	private var event:MainLoop.MainEvent;
	#end

	/**
		Creates a new timer that will run every `time_ms` milliseconds.

		After creating the Timer instance, it calls `this.run` repeatedly,
		with delays of `time_ms` milliseconds, until `this.stop` is called.

		The first invocation occurs after `time_ms` milliseconds, not
		immediately.

		The accuracy of this may be platform-dependent.
	**/
	public function new(time_ms:Int)
	{
		#if flash
		var me = this;
		id = untyped __global__["flash.utils.setInterval"](function()
		{
			me.run();
		}, time_ms);
		#elseif js
		var me = this;
		id = untyped setInterval(function() me.run(), time_ms);
		#elseif java
		timer = new java.util.Timer();
		timer.scheduleAtFixedRate(task = new TimerTask(this), haxe.Int64.ofInt(time_ms), haxe.Int64.ofInt(time_ms));
		#elseif (haxe_ver >= "3.4.0")
		var dt = time_ms / 1000;
		event = MainLoop.add(function()
		{
			@:privateAccess event.nextRun += dt;
			run();
		});
		event.delay(dt);
		#end
	}

	/**
		Stops `this` Timer.

		After calling this method, no additional invocations of `this.run`
		will occur.

		It is not possible to restart `this` Timer once stopped.
	**/
	public function stop()
	{
		#if (flash || js)
		if (id == null) return;
		#if flash
		untyped __global__["flash.utils.clearInterval"](id);
		#elseif js
		untyped clearInterval(id);
		#end
		id = null;
		#elseif java
		if (timer != null)
		{
			timer.cancel();
			timer = null;
		}
		task = null;
		#elseif (haxe_ver >= "3.4.0")
		if (event != null)
		{
			event.stop();
			event = null;
		}
		#end
	}

	/**
		This method is invoked repeatedly on `this` Timer.

		It can be overridden in a subclass, or rebound directly to a custom
		function:
			var timer = new haxe.Timer(1000); // 1000ms delay
			timer.run = function() { ... }

		Once bound, it can still be rebound to different functions until `this`
		Timer is stopped through a call to `this.stop`.
	**/
	public dynamic function run() {}

	/**
		Invokes `f` after `time_ms` milliseconds.

		This is a convenience function for creating a new Timer instance with
		`time_ms` as argument, binding its run() method to `f` and then stopping
		`this` Timer upon the first invocation.

		If `f` is null, the result is unspecified.
	**/
	public static function delay(f:Void->Void, time_ms:Int)
	{
		var t = new haxe.Timer(time_ms);
		t.run = function()
		{
			t.stop();
			f();
		};
		return t;
	}

	/**
		Measures the time it takes to execute `f`, in seconds with fractions.

		This is a convenience function for calculating the difference between
		Timer.stamp() before and after the invocation of `f`.

		The difference is passed as argument to Log.trace(), with "s" appended
		to denote the unit. The optional `pos` argument is passed through.

		If `f` is null, the result is unspecified.
	**/
	public static function measure<T>(f:Void->T, ?pos:PosInfos):T
	{
		var t0 = stamp();
		var r = f();
		Log.trace((stamp() - t0) + "s", pos);
		return r;
	}

	/**
		Returns a timestamp, in seconds with fractions.

		The value itself might differ depending on platforms, only differences
		between two values make sense.
	**/
	public static inline function stamp():Float
	{
		#if flash
		return flash.Lib.getTimer() / 1000;
		#elseif (neko || php)
		return Sys.time();
		#elseif js
		return Date.now().getTime() / 1000;
		#elseif cpp
		return untyped __global__.__time_stamp();
		#elseif python
		return Sys.cpuTime();
		#elseif sys
		return Sys.time();
		#else
		return 0;
		#end
	}
}

#if java
@:nativeGen
private class TimerTask extends java.util.TimerTask
{
	var timer:Timer;

	public function new(timer:Timer):Void
	{
		super();
		this.timer = timer;
	}

	@:overload override public function run():Void
	{
		timer.run();
	}
}
#end
#else
import lime.system.System;
#if lime_threads
#if (haxe_ver >= 4.0)
import sys.thread.Deque;
#elseif cpp
import cpp.vm.Deque;
#elseif neko
import neko.vm.Deque;
#end
#end

@:access(lime.system.System)
class Timer
{
	private static var sRunningTimers:Array<Timer> = [];

	#if lime_threads
	// Timers made on any thread, which the main thread alone moves to the running ones, at its next update, where a
	// timer made on another thread was pushed onto the list while the main thread replaced it (#2628)
	private static var sMadeTimers:Deque<Timer> = new Deque<Timer>();
	#end

	private var mTime:Float;
	private var mFireAt:Float;
	private var mRunning:Bool;

	public function new(time:Float)
	{
		mTime = time;
		#if lime_threads
		sMadeTimers.add(this);
		#else
		sRunningTimers.push(this);
		#end
		mFireAt = getMS() + mTime;
		mRunning = true;

		// Timers run from the application's updates. With an idle frame rate the next update
		// may be a long way off, so the loop is told when this one is due
		var application = lime.app.Application.current;
		if (application != null && @:privateAccess application.__backend != null) @:privateAccess application.__backend.__requestTimer(mTime);
	}

	public static function delay(f:Void->Void, time:Int)
	{
		var t = new Timer(time);

		t.run = function()
		{
			t.stop();
			f();
		};

		return t;
	}

	private static function getMS():Float
	{
		// System.getTimer wraps after 24.8 days, which would stop every timer
		return System.__getTimer();
	}

	public static function measure<T>(f:Void->T, ?pos:PosInfos):T
	{
		var t0 = stamp();
		var r = f();
		Log.trace((stamp() - t0) + "s", pos);
		return r;
	}

	dynamic public function run() {}

	public static inline function stamp():Float
	{
		var timer = getMS();
		return (timer > 0 ? timer / 1000 : 0);
	}

	public function stop():Void
	{
		mRunning = false;
	}

	/** Moves the timers made since the last update to the running ones, on the main thread. **/
	@:noCompletion private static function __takeMadeTimers():Void
	{
		#if lime_threads
		var timer:Timer;
		while ((timer = sMadeTimers.pop(false)) != null)
		{
			sRunningTimers.push(timer);
		}
		#end
	}

	@:noCompletion private function __check(inTime:Float)
	{
		if (inTime >= mFireAt)
		{
			mFireAt += mTime;
			run();
		}
	}
}
#end
