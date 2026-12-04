package system;

#if (cpp || hl)
import haxe.Timer;
import sys.thread.Lock;
import sys.thread.Thread;
#end

/**
	Shows whether a collection on this thread has to wait for a native call on another thread.

	On C++ and HashLink a collection stops every thread at a safe point first. A thread inside a native
	call can't reach one unless the call has told the collector it is blocking, so a collection started
	meanwhile waits for the call to return, or for the call's first allocation when it makes one before
	it returns. `collectDuring` runs two major collections alone first and times the second, as the
	baseline, then runs the call on a new thread, starts a major collection here while the call is under
	way, and reports whether that collection took longer than the baseline by more than half the time the
	call had left. When the call blocks the collector, the collection lasts the baseline and nearly all
	the rest of the call, every time, so a test that asks for less fails every time rather than now and
	then. A call with less than `CollectorWaitResult.MIN_WORK` left is too short to tell, and isn't judged.

	A collection can also outlast the call on its own, on a heap the earlier tests of a full run left large.
	A call that is blocking then ends, and waits as it stops blocking for the collection to finish, so the
	collection and the call take the same time, as when the collection waits for the call. The baseline is
	what tells the two apart: a slow collection is about as slow alone (#2738). It is the second of two, as
	the first pays for the garbage earlier tests left and can be far slower than the collection during the
	call, on the heap the first has cleaned, which would hide a wait.

	Neko's collector stops threads without their help, so the question doesn't arise there.
**/
class CollectorWait
{
	#if (cpp || hl)
	/**
		Runs two major collections on this thread and times the second, then runs `work` on a new thread and,
		`settle` seconds after it has started, runs another.
	**/
	public static function collectDuring(work:Void->Void, settle:Float = 0.005):CollectorWaitResult
	{
		collect();
		var baselineStart = Timer.stamp();
		collect();
		var baseline = Timer.stamp() - baselineStart;

		var started = new Lock();
		var finished = new Lock();
		var workStart = 0.0;
		var workEnd = 0.0;
		var error:Dynamic = null;

		Thread.create(function()
		{
			workStart = Timer.stamp();
			started.release();

			try
			{
				work();
			}
			catch (e:Dynamic)
			{
				error = e;
			}

			workEnd = Timer.stamp();
			finished.release();
		});

		started.wait();
		Sys.sleep(settle);

		var collectStart = Timer.stamp();
		collect();
		var collectEnd = Timer.stamp();

		finished.wait();

		return new CollectorWaitResult(workEnd - workStart - settle, collectEnd - collectStart, baseline, error);
	}

	public static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}
	#end
}

class CollectorWaitResult
{
	/**
		The least time the work can have left when the collection starts for `waited` to tell anything: half
		of less would be within what collections vary by on their own
	**/
	public static inline var MIN_WORK = 0.05;

	/**
		Whether the collection during the work lasted longer than one alone by more than half the time the
		work had left when it started. Where it had less than `MIN_WORK` left, that isn't judged: this is
		false, and says so in a trace
	**/
	public var waited(get, never):Bool;

	/** How long the work had left when the collection started **/
	public var workSeconds(default, null):Float;

	/** How long the collection during the work took **/
	public var collectSeconds(default, null):Float;

	/** How long the second of two collections alone took, just before the work started **/
	public var baselineSeconds(default, null):Float;

	public var error(default, null):Dynamic;

	public function new(workSeconds:Float, collectSeconds:Float, baselineSeconds:Float, error:Dynamic)
	{
		this.workSeconds = workSeconds;
		this.collectSeconds = collectSeconds;
		this.baselineSeconds = baselineSeconds;
		this.error = error;
	}

	public function toString():String
	{
		return "the collection took " + ms(collectSeconds) + " while the work had " + ms(workSeconds) + " left, where one alone took "
			+ ms(baselineSeconds) + (error != null ? " (the work threw " + error + ")" : "");
	}

	private function get_waited():Bool
	{
		if (workSeconds < MIN_WORK)
		{
			// utest takes a warning as a failure, so this is a trace
			trace("The work had " + ms(workSeconds) + " left as the collection started, too little to tell whether the collection waited for it, "
				+ "so that wasn't judged: " + toString());
			return false;
		}

		return collectSeconds - baselineSeconds > workSeconds / 2;
	}

	private static function ms(seconds:Float):String
	{
		return Math.round(seconds * 10000) / 10 + " ms";
	}
}
