package lime._internal.backend.native;

import haxe.Timer;
#if lime_threads
#if (haxe_ver >= 4.0)
import sys.thread.Deque;
#elseif cpp
import cpp.vm.Deque;
#elseif neko
import neko.vm.Deque;
#end
#end

/**
	The timers made on any thread since the main thread's last update, which the main thread alone
	moves to the running ones, where a timer made on another thread was pushed onto the list while
	the main thread replaced it (#2628).

	The queue is kept here rather than in `haxe.Timer`, as a library on the same classpath may give a
	`haxe.Timer` of its own in Lime's shape, as CrossByte does, and the application loop must still
	compile against it. That one's timers go straight onto the running list, as Lime's did before.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(haxe.Timer)
class NativeTimers
{
	#if lime_threads
	private static var made:Deque<Timer> = new Deque<Timer>();
	#end

	/** Queues a new timer for the main thread to run, from any thread **/
	public static function add(timer:Timer):Void
	{
		#if lime_threads
		made.add(timer);
		#else
		Timer.sRunningTimers.push(timer);
		#end
	}

	/** Moves the timers made since the last update to the running ones, on the main thread **/
	public static function take():Void
	{
		#if lime_threads
		var timer:Timer;
		while ((timer = made.pop(false)) != null)
		{
			Timer.sRunningTimers.push(timer);
		}
		#end
	}
}
