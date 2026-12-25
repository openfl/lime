package app;

import haxe.Timer;
import lime.app.Event;
import lime.app.Future;
import lime.app.Promise;
import lime.graphics.Image;
import lime.media.AudioBuffer;
import lime.system.WorkOutput;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Futures run with `new Future(work, true)` or `Promise.completeAsync()` report
	back when the pool behind them updates. Waiting on them with `ready()` or
	`result()` blocks the application's loop, so it updates the pool itself.
**/
class FutureTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_threads && !html5)
	public function testThreadedFuturesCanBeWaitedFor():Void
	{
		var future = new Future(function() return 42, true);
		Assert.equals(42, future.result(3000), "Future.result() gave up waiting for its threaded work");
	}

	public function testThreadedFutureErrorsCanBeWaitedFor():Void
	{
		var future = new Future(function():Int
		{
			throw "failed";
		}, true);

		future.ready(3000);
		Assert.isTrue(future.isError, "Future.ready() gave up waiting for its threaded work to fail");
		Assert.equals("failed", future.error);
	}

	public function testThreadedPromiseWorkReportsProgressAndCompletes():Void
	{
		var promise = new Promise<Int>();
		var progress = [];
		promise.future.onProgress(function(loaded, total) progress.push(loaded + "/" + total));
		promise.completeAsync(countToThree, {count: 0}, MULTI_THREADED);

		Assert.equals(3, promise.future.result(3000), "Future.result() gave up waiting for threaded work");
		Assert.equals("1/3,2/3", progress.join(","));
	}

	// What a job sends isn't typed, so an Int, a Float and a count too large for an Int all have to arrive
	public function testAJobReportsProgressInIntsAndFloats():Void
	{
		var promise = new Promise<String>();
		var heard:Array<Float> = [];
		promise.future.onProgress(function(loaded, total)
		{
			heard.push(loaded);
			heard.push(total);
		});
		promise.completeAsync(function(state:Dynamic, output:WorkOutput):Void
		{
			output.sendProgress({progress: 1, total: 3});
			output.sendProgress({progress: 1.5, total: 3});
			output.sendProgress({progress: 3000000000.0, total: 5000000000.0});
			output.sendComplete("done");
		}, {}, SINGLE_THREADED);

		Assert.equals("done", promise.future.result(1000));
		Assert.equals(6, heard.length, heard.join(","));

		var expected = [1.0, 3.0, 1.5, 3.0, 3000000000.0, 5000000000.0];
		for (i in 0...heard.length)
		{
			Assert.floatEquals(expected[i], heard[i]);
		}
	}

	public function testSingleThreadedPromiseWorkCanBeWaitedFor():Void
	{
		var promise = new Promise<Int>();
		promise.completeAsync(countToThree, {count: 0}, SINGLE_THREADED);
		Assert.equals(3, promise.future.result(3000), "Future.result() gave up waiting for single-threaded work");
	}

	public function testFuturesCanBeWaitedForWhileHandlingAnother():Void
	{
		var first = new Future(function() return 1, true);
		var second = new Future(function() return 2, true);
		var nested:Null<Int> = null;
		first.onComplete(function(value) nested = second.result(3000));

		Assert.equals(1, first.result(3000));
		Assert.equals(2, nested, "a future waited for while handling another gave up");
	}

	public function testWaitingReturnsAtOnceForOtherFutures():Void
	{
		// Nothing runs that would complete this future, so waiting can't help
		var promise = new Promise<Int>();
		var start = Timer.stamp();

		Assert.isNull(promise.future.result(2000));
		Assert.isTrue(Timer.stamp() - start < 0.5, "Future.result() waited " + Math.round((Timer.stamp() - start) * 1000) + " ms for a future nothing would complete");
	}

	public function testWaitingDoesNotWaitByDefault():Void
	{
		var future = new Future(function()
		{
			Sys.sleep(0.5);
			return true;
		}, true);

		var start = Timer.stamp();
		Assert.isNull(future.result());
		Assert.isTrue(Timer.stamp() - start < 0.25, "Future.result() waited without a wait time");

		Assert.isTrue(future.result(3000));
	}

	#if lime_cffi
	@:timeout(20000)
	public function testImagesAndSoundsLoadWhileAUserFutureRuns(async:Async):Void
	{
		// loadFromFile() decodes with new Future(work, true), on FutureWork's one thread, so every image
		// and sound loaded by path waited behind the application's own futures (#2527)
		var held = 5.0;
		var released = false;
		var userWork = new Future(function()
		{
			var end = Timer.stamp() + 10;
			while (!released && Timer.stamp() < end)
			{
				Sys.sleep(0.01);
			}
			return true;
		}, true);

		var start = Timer.stamp();
		var loaded = [];
		var finished = false;

		function finish():Void
		{
			if (finished) return;
			finished = true;
			released = true;
			loaded.sort(Reflect.compare);
			Assert.equals("image,sound", loaded.join(","),
				"what loaded within " + held + " s while a user future ran was [" + loaded.join(",") + "], after "
				+ Math.round((Timer.stamp() - start) * 1000) + " ms");
			userWork.onComplete(function(_) async.done());
		}

		function heard(name:String):Void
		{
			if (finished) return;
			loaded.push(name);
			if (loaded.length == 2) finish();
		}

		Image.loadFromFile("assets/image-rgba.png").onComplete(function(image)
		{
			heard(image != null ? "image" : "null image");
		}).onError(function(error) heard("image error " + error));

		AudioBuffer.loadFromFile("assets/tone.wav").onComplete(function(buffer)
		{
			heard(buffer != null ? "sound" : "null sound");
		}).onError(function(error) heard("sound error " + error));

		Timer.delay(finish, Std.int(held * 1000));
	}
	#end

	private static function countToThree(state:Dynamic, output:WorkOutput):Void
	{
		state.count++;

		if (state.count < 3)
		{
			output.sendProgress({progress: state.count, total: 3});
		}
		else
		{
			output.sendComplete(state.count);
		}
	}
	#end

	// Documented as Bools, so false rather than null on every target
	public function testStateFlagsAreFalseUntilSet():Void
	{
		var pending = new Future<Int>();
		Assert.equals(false, pending.isComplete, "isComplete of a pending future");
		Assert.equals(false, pending.isError, "isError of a pending future");
		Assert.equals(false, Future.withValue(1).isError, "isError of a complete future");
		Assert.equals(false, Future.withError("failed").isComplete, "isComplete of a failed future");
	}

	public function testWithValueIsAlreadyComplete():Void
	{
		var future = Future.withValue(5);

		Assert.isTrue(future.isComplete);
		assertUnset(future.isError);
		Assert.equals(5, future.value);
		Assert.isNull(future.error);
	}

	public function testWithErrorIsAlreadyFailed():Void
	{
		var future = Future.withError("failed");

		Assert.isTrue(future.isError);
		assertUnset(future.isComplete);
		Assert.equals("failed", future.error);
		Assert.isNull(future.value);
	}

	public function testWorkWithoutThreadsRunsAtOnce():Void
	{
		var future = new Future(function() return 3);

		Assert.isTrue(future.isComplete);
		Assert.equals(3, future.value);
	}

	// Documented for threaded work only, and tested in the threaded tests above
	public function testWorkWithoutThreadsThatThrowsFails():Void
	{
		var future = new Future(function():Int
		{
			throw "failed";
		});

		Assert.isTrue(future.isError);
		assertUnset(future.isComplete);
		Assert.equals("failed", future.error);
	}

	public function testCompleteListenersAddedAfterCompletionRunOnce():Void
	{
		var future = Future.withValue("done");
		var received:Array<String> = [];

		Assert.equals(future, future.onComplete(function(value) received.push("first " + value)));
		Assert.same(["first done"], received);

		future.onComplete(function(value) received.push("second " + value));
		Assert.same(["first done", "second done"], received);
	}

	public function testErrorListenersAddedAfterFailureRunOnce():Void
	{
		var future = Future.withError("failed");
		var received:Array<String> = [];

		Assert.equals(future, future.onError(function(error) received.push("first " + error)));
		Assert.same(["first failed"], received);

		future.onError(function(error) received.push("second " + error));
		Assert.same(["first failed", "second failed"], received);
	}

	public function testListenersForTheOtherOutcomeAreNotCalled():Void
	{
		var calls = 0;

		Future.withValue(1).onError(function(_) calls++);
		Future.withError("failed").onComplete(function(_) calls++);

		Assert.equals(0, calls);
	}

	public function testProgressListenersAddedAfterCompletionAreNotCalled():Void
	{
		var future = Future.withValue(1);
		var calls = 0;

		Assert.equals(future, future.onProgress(function(loaded, total) calls++));
		Assert.equals(0, calls);
	}

	public function testReadyAndResultReturnAtOnceForCompleteFutures():Void
	{
		var future = Future.withValue(7);
		var start = Timer.stamp();

		Assert.equals(future, future.ready());
		Assert.equals(future, future.ready(1000));
		Assert.equals(7, future.result());
		Assert.equals(7, future.result(1000));
		Assert.isTrue(Timer.stamp() - start < 0.5, "waiting on a complete future took " + Math.round((Timer.stamp() - start) * 1000) + " ms");
	}

	public function testResultIsNullForFailedFutures():Void
	{
		var future = Future.withError("failed");
		var start = Timer.stamp();

		Assert.equals(future, future.ready(1000));
		Assert.isNull(future.result());
		Assert.isNull(future.result(1000));
		Assert.isTrue(Timer.stamp() - start < 0.5, "waiting on a failed future took " + Math.round((Timer.stamp() - start) * 1000) + " ms");
	}

	public function testThenMapsTheValue():Void
	{
		var future = Future.withValue(2).then(function(value) return Future.withValue("value " + (value * 10)));

		Assert.isTrue(future.isComplete);
		Assert.equals("value 20", future.value);
	}

	public function testThenWaitsForBothFutures():Void
	{
		var first = new Promise<Int>();
		var second = new Promise<String>();
		var received:Array<Int> = [];

		var chained = first.future.then(function(value)
		{
			received.push(value);
			return second.future;
		});

		assertUnset(chained.isComplete);
		first.complete(1);
		Assert.same([1], received);
		assertUnset(chained.isComplete, "the chained future completed before the future its callback returned");

		second.complete("two");
		Assert.isTrue(chained.isComplete);
		Assert.equals("two", chained.value);
	}

	public function testThenCallbacksRunOncePerChain():Void
	{
		var promise = new Promise<Int>();
		var calls = 0;
		var received:Array<Int> = [];

		promise.future.then(function(value)
		{
			calls++;
			return Future.withValue(value + 1);
		}).onComplete(function(value) received.push(value));

		promise.complete(1);
		promise.complete(5);
		Assert.equals(1, calls);
		Assert.same([2], received);
	}

	public function testThenIsSkippedAfterAnError():Void
	{
		var called = false;
		var chained = Future.withError("failed").then(function(value)
		{
			called = true;
			return Future.withValue(1);
		});

		Assert.isFalse(called);
		Assert.isTrue(chained.isError);
		assertUnset(chained.isComplete);
		Assert.equals("failed", chained.error);
	}

	public function testErrorsPropagateThroughAChain():Void
	{
		var promise = new Promise<Int>();
		var calls = 0;
		var errors:Array<String> = [];

		promise.future.then(function(value)
		{
			calls++;
			return Future.withValue(value + 1);
		}).then(function(value)
		{
			calls++;
			return Future.withValue(value + 1);
		}).onError(function(error) errors.push(error));

		promise.error("failed");
		Assert.equals(0, calls);
		Assert.same(["failed"], errors);
	}

	public function testThenTakesTheErrorOfTheFutureItsCallbackReturns():Void
	{
		var chained = Future.withValue(1).then(function(value):Future<Int>
		{
			return cast Future.withError("inner");
		});

		Assert.isTrue(chained.isError);
		Assert.equals("inner", chained.error);
	}

	// The docs say errors propagate along a chain; as with other promise
	// libraries, an exception from a callback is taken to be that error
	public function testThenCallbackThatThrowsFailsTheChain():Void
	{
		var chained:Future<Int> = null;
		var escaped:Dynamic = null;

		try
		{
			chained = Future.withValue(1).then(function(value):Future<Int>
			{
				throw "thrown";
			});
		}
		catch (e:Dynamic)
		{
			escaped = e;
		}

		Assert.isNull(escaped, "the exception escaped then(): " + escaped);

		if (chained != null)
		{
			Assert.isTrue(chained.isError);
			Assert.equals("thrown", chained.error);
		}
	}

	public function testThenCallbackThatThrowsLaterFailsTheChain():Void
	{
		var promise = new Promise<Int>();
		var errors:Array<String> = [];
		var escaped:Dynamic = null;

		promise.future.then(function(value):Future<Int>
		{
			throw "thrown";
		}).onError(function(error) errors.push(Std.string(error)));

		try
		{
			promise.complete(1);
		}
		catch (e:Dynamic)
		{
			escaped = e;
		}

		Assert.isNull(escaped, "the exception escaped Promise.complete(): " + escaped);
		Assert.same(["thrown"], errors);
		Assert.isTrue(promise.future.isComplete, "the first future did not keep its value");
	}

	// ofEvents() takes concrete events without a cast on every target
	public function testOfEventsCompletesWithTheCompleteEvent():Void
	{
		var complete = new Event<Int->Void>();
		var error = new Event<Dynamic->Void>();
		var progress = new Event<Float->Float->Void>();
		var future:Future<Int> = Future.ofEvents(complete, error, progress);
		var progressed:Array<String> = [];

		future.onProgress(function(loaded, total) progressed.push(loaded + "/" + total));
		assertUnset(future.isComplete);

		progress.dispatch(1, 2);
		complete.dispatch(5);

		Assert.isTrue(future.isComplete);
		Assert.equals(5, future.value);
		Assert.same(["1/2"], progressed);
	}

	public function testOfEventsForwardsEveryProgressUpdate():Void
	{
		var complete = new Event<Int->Void>();
		var progress = new Event<Float->Float->Void>();
		var future:Future<Int> = Future.ofEvents(complete, null, progress);
		var progressed:Array<String> = [];

		future.onProgress(function(loaded, total) progressed.push(loaded + "/" + total));

		progress.dispatch(1, 3);
		progress.dispatch(2, 3);
		complete.dispatch(3);

		Assert.same(["1/3", "2/3"], progressed);
	}

	public function testOfEventsFailsWithTheErrorEvent():Void
	{
		var complete = new Event<Int->Void>();
		var error = new Event<Dynamic->Void>();
		var future:Future<Int> = Future.ofEvents(complete, error);

		error.dispatch("failed");

		Assert.isTrue(future.isError);
		assertUnset(future.isComplete);
		Assert.equals("failed", future.error);
	}

	public function testOfEventsWorksWithACompleteEventAlone():Void
	{
		var complete = new Event<String->Void>();
		var future:Future<String> = Future.ofEvents(complete);

		complete.dispatch("done");
		Assert.equals("done", future.value);
	}

	public function testOfEventsKeepsTheFirstOutcome():Void
	{
		var complete = new Event<Int->Void>();
		var error = new Event<Dynamic->Void>();
		var progress = new Event<Float->Float->Void>();
		var future:Future<Int> = Future.ofEvents(complete, error, progress);
		var calls:Array<String> = [];

		future.onComplete(function(value) calls.push("complete " + value));
		future.onError(function(error) calls.push("error " + error));
		future.onProgress(function(loaded, total) calls.push("progress " + loaded));

		complete.dispatch(5);
		complete.dispatch(6);
		error.dispatch("late");
		progress.dispatch(3, 3);

		Assert.equals(5, future.value);
		assertUnset(future.isError);
		Assert.same(["complete 5"], calls);
	}

	public function testOfEventsLetsGoOfTheEventsOnceSettled():Void
	{
		var complete = new Event<Int->Void>();
		var error = new Event<Dynamic->Void>();
		var progress = new Event<Float->Float->Void>();
		var future:Future<Int> = Future.ofEvents(complete, error, progress);

		progress.dispatch(1, 2);
		Assert.equals(1, progress.__listeners.length, "progress keeps its listener until the future settles");

		error.dispatch("failed");

		Assert.equals("failed", future.error);
		// HashLink wraps the complete listener anew for each call through ofEvents()'s
		// structure type, so remove() can't find it there; it no longer holds the promise
		#if !hl
		Assert.equals(0, complete.__listeners.length, "listeners left on complete");
		#end
		Assert.equals(0, error.__listeners.length, "listeners left on error");
		Assert.equals(0, progress.__listeners.length, "listeners left on progress");
	}

	// Only whether a flag was set; that the flags start out false is tested on its own
	private static function assertUnset(flag:Bool, ?message:String, ?pos:haxe.PosInfos):Void
	{
		Assert.isTrue(flag != true, message != null ? message : "the flag was set", pos);
	}
}
