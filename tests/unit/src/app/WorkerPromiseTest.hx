package app;

import haxe.Timer;
import lime.app.Future;
import lime.app.Promise;
import lime.system.ThreadPool;
import utest.Assert;
import utest.Async;
import utest.Test;
#if (target.threaded && !html5)
import sys.thread.Deque;
import sys.thread.Thread;
#end

/**
	A `Promise` settled on a thread the application made itself, rather than one of a `ThreadPool`, as code that
	loads or computes on its own threads does. Since 8.4 its listeners run on the main thread, later, where in 8.3
	they ran on the worker as it settled it, and its outcome is settled at once on the worker. Nothing ran a promise
	from such a thread.
**/
class WorkerPromiseTest extends Test
{
	public function new()
	{
		super();
	}

	#if (target.threaded && !html5 && !macro)
	// What 8.4 promises: a listener can touch the display, as it runs on the main thread
	@:timeout(5000)
	public function testListenersOfAPromiseCompletedOnAWorkerRunOnTheMainThread(async:Async):Void
	{
		var promise = new Promise<String>();
		promise.future.onComplete(function(value)
		{
			Assert.equals("done", value);
			Assert.isTrue(ThreadPool.isMainThread(), "the listener of a promise a worker completed ran on another thread than the main one");
			async.done();
		});
		Thread.create(function() promise.complete("done"));
	}

	@:timeout(5000)
	public function testListenersOfAPromiseFailedOnAWorkerRunOnTheMainThread(async:Async):Void
	{
		var promise = new Promise<String>();
		promise.future.onError(function(error)
		{
			Assert.equals("failed", error);
			Assert.isTrue(ThreadPool.isMainThread(), "the listener of a promise a worker failed ran on another thread than the main one");
			async.done();
		});
		Thread.create(function() promise.error("failed"));
	}

	// Progress and completion go to the main thread one by one, and must keep the order the worker sent them in, or
	// a progress bar would go back, or fill after the work it shows was done
	@:timeout(5000)
	public function testProgressFromAWorkerArrivesInOrderBeforeItsCompletion(async:Async):Void
	{
		var promise = new Promise<Int>();
		var heard:Array<Float> = [];
		promise.future.onProgress(function(progress, total) heard.push(progress));
		promise.future.onComplete(function(value)
		{
			Assert.equals(50, heard.length, "the progress a worker sent before completing did not all arrive first");
			for (i in 0...heard.length)
			{
				if (heard[i] != i + 1)
				{
					Assert.fail("progress arrived out of order: " + heard.join(","));
					break;
				}
			}
			async.done();
		});
		Thread.create(function()
		{
			for (i in 1...51)
				promise.progress(i, 50);
			promise.complete(1);
		});
	}

	// result() waits only for work Lime runs itself, as it says, and returns at once for other futures, as
	// FutureTest.testWaitingReturnsAtOnceForOtherFutures checks: Lime can't know that a thread of the application's
	// own is about to complete a promise. Polling isComplete on the main thread waits for one. A worker's outcome
	// waited for the main thread's loop, which doesn't turn while the main thread polls, so it waited for good (#2727)
	@:timeout(10000)
	public function testPollingWaitsForAPromiseAWorkerCompletes():Void
	{
		var promise = new Promise<String>();
		var finished = new Deque<Bool>();
		Thread.create(function()
		{
			Sys.sleep(0.05);
			promise.complete("done");
			finished.add(true);
		});

		var start = Timer.stamp();
		while (!promise.future.isComplete && Timer.stamp() - start < 3)
		{
			Sys.sleep(0.01);
		}
		var waited = Timer.stamp() - start;
		finished.pop(true);

		Assert.isTrue(promise.future.isComplete, "isComplete was still false after " + Math.round(waited * 1000) + " ms, for a promise a worker completed 50 ms in");
		Assert.equals("done", promise.future.value);
	}

	// The same once the worker has finished: the promise was completed before result() was called, and still it gave
	// null, as the outcome was waiting for the main thread's loop. Code that waits for a worker's promise by polling
	// isComplete on the main thread waits for good (#2727)
	@:timeout(10000)
	public function testResultGivesAPromiseAWorkerHasCompleted():Void
	{
		var promise = new Promise<String>();
		var finished = new Deque<Bool>();
		Thread.create(function()
		{
			promise.complete("done");
			finished.add(true);
		});
		finished.pop(true);

		Assert.equals("done", promise.future.result(1000), "result(1000) did not give the value of a promise a worker had completed");
	}

	// Only the first call to complete() or error() settles a promise, its documentation says. A worker's call now
	// waits for the main thread's loop, so a call the main thread made after it, before the loop turned, came first (#2727)
	@:timeout(5000)
	public function testTheFirstOfAWorkersAndTheMainThreadsCompletionsSettlesThePromise(async:Async):Void
	{
		var promise = new Promise<String>();
		var finished = new Deque<Bool>();
		Thread.create(function()
		{
			promise.complete("worker");
			finished.add(true);
		});
		finished.pop(true);
		promise.complete("main thread");

		Timer.delay(function()
		{
			Assert.equals("worker", promise.future.value, "the promise was settled by the main thread's completion, which came after the worker's");
			async.done();
		}, 100);
	}
	#else
	public function testWorkersAreNativeOnly():Void
	{
		Assert.pass();
	}
	#end
}
