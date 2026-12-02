package system;

#if (js && html5 && lime_threads)
import lime.app.Promise;
import lime.system.ThreadPool;
import lime.system.WorkOutput;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Thread pool jobs in web workers, with `lime-threads` on HTML5.

	A worker calls its job's work function again and again, and reads its messages in between. It waits
	on a zero-delay timer before each call, and browsers hold nested zero-delay timers to about 4 ms, so a
	work function is called at most about 250 times a second however little it does. The job's progress
	and completion still have to arrive in order.

	These run only in a browser, built with `-Dlime-threads`, which CI doesn't do. The first job a page
	sends to a worker never completes there today, so each test sends one that it doesn't wait for first.
**/
class HTML5ThreadPoolTest extends Test
{
	public function new()
	{
		super();
	}

	#if (js && html5 && lime_threads)
	@:timeout(10000)
	public function testAWorkerJobsProgressAndCompletionArriveInOrder(async:Async):Void
	{
		afterAFirstJob(function() inOrder(async));
	}

	private static function inOrder(async:Async):Void
	{
		var pool = new ThreadPool(0, 1, MULTI_THREADED);
		var heard = [];

		pool.onProgress.add(function(message) heard.push(Std.string(message)));
		pool.onError.add(function(error)
		{
			Assert.fail("the job failed: " + error);
			async.done();
		});
		pool.onComplete.add(function(message)
		{
			heard.push("complete " + message);
			Assert.equals("1,2,3,4,complete 5", heard.join(","));
			async.done();
		});

		pool.run(countToFive, {count: 0});
	}

	@:timeout(10000)
	public function testAWorkerCallsItsWorkFunctionMoreOftenThanATimerAllows(async:Async):Void
	{
		afterAFirstJob(function() callsOften(async));
	}

	private static function callsOften(async:Async):Void
	{
		var pool = new ThreadPool(0, 1, MULTI_THREADED);

		pool.onError.add(function(error)
		{
			Assert.fail("the job failed: " + error);
			async.done();
		});
		pool.onComplete.add(function(calls:Int)
		{
			// A clamped timer allows about 250 a second
			Assert.isTrue(calls > 1000, "the work function was called " + calls + " times in a second");
			async.done();
		});

		pool.run(countCallsForASecond, {calls: 0, start: -1.0});
	}

	// complete() hands itself to the main thread when called on another, and a worker has none it can reach:
	// runInMainThread() queued it on the worker's own event loop, which nothing runs, so a promise settled in a
	// worker never told its listeners, and a job waiting on one never finished (#2531). error() and progress()
	// take the same way, so each is a job of its own
	@:timeout(15000)
	public function testAPromiseSettledInAWorkerNotifiesItsListeners(async:Async):Void
	{
		afterAFirstJob(function()
		{
			var kinds = ["complete", "error", "progress"];

			function next():Void
			{
				if (kinds.length == 0)
				{
					async.done();
					return;
				}

				var kind = kinds.shift();
				var pool = new ThreadPool(0, 1, MULTI_THREADED);
				var finished = false;

				pool.onError.add(function(error)
				{
					if (finished) return;
					finished = true;
					Assert.fail("the " + kind + "() job failed: " + error);
					next();
				});
				pool.onComplete.add(function(message)
				{
					if (finished) return;
					finished = true;
					Assert.equals("heard " + kind, message);
					next();
				});

				pool.run(settleAPromise, {settled: false, kind: kind});

				haxe.Timer.delay(function()
				{
					if (finished) return;
					finished = true;
					pool.cancel();
					Assert.fail("the listener of a promise given " + kind + "() in the worker was not called within 3 s");
					next();
				}, 3000);
			}

			next();
		});
	}

	// The page queued every message from its workers for readMessage(), which only a worker calls, on top of
	// handing it to onMessage, so it kept every progress and completion message for good (#2545)
	@:timeout(10000)
	public function testThePageKeepsNoMessagesItsWorkersSent(async:Async):Void
	{
		afterAFirstJob(function()
		{
			var kept = function() return @:privateAccess lime._internal.backend.html5.HTML5Thread.__messages.length;
			var before = kept();
			var pool = new ThreadPool(0, 1, MULTI_THREADED);

			pool.onError.add(function(error)
			{
				Assert.fail("the job failed: " + error);
				async.done();
			});
			pool.onComplete.add(function(message)
			{
				// Messages to the page are dispatched in its own event handlers, so the last has been handled
				haxe.Timer.delay(function()
				{
					var added = kept() - before;
					Assert.equals(0, added, "the page kept " + added + " more of its workers' messages after a job sent " + message + " to it");
					async.done();
				}, 100);
			});

			pool.run(countToFive, {count: 0});
		});
	}

	// Helpers

	private static var firstJobSent = false;

	private static function afterAFirstJob(next:Void->Void):Void
	{
		if (firstJobSent)
		{
			next();
			return;
		}

		firstJobSent = true;
		new ThreadPool(0, 1, MULTI_THREADED).run(countToFive, {count: 0});
		haxe.Timer.delay(next, 1000);
	}

	private static function countToFive(state:Dynamic, output:WorkOutput):Void
	{
		state.count++;
		if (state.count < 5) output.sendProgress(state.count);
		else output.sendComplete(state.count);
	}

	private static function settleAPromise(state:Dynamic, output:WorkOutput):Void
	{
		// Called again until the job ends, and the promise is settled the first time only
		if (state.settled) return;
		state.settled = true;

		var promise = new Promise<String>();
		var kind:String = state.kind;

		switch (kind)
		{
			case "error":
				promise.future.onError(function(error) output.sendComplete("heard " + error));
				promise.error("error");

			case "progress":
				promise.future.onProgress(function(loaded, total) output.sendComplete("heard progress"));
				promise.progress(1, 2);

			default:
				promise.future.onComplete(function(value) output.sendComplete("heard " + value));
				promise.complete("complete");
		}
	}

	private static function countCallsForASecond(state:Dynamic, output:WorkOutput):Void
	{
		var now:Float = js.Syntax.code("performance.now()");
		if (state.start < 0) state.start = now;
		state.calls++;
		if (now - state.start >= 1000) output.sendComplete(state.calls);
	}
	#end
}
