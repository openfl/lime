package system;

import lime.app.Application;
import lime.system.BackgroundWorker;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`BackgroundWorker` hands its worker's messages to the main thread as the application updates. Every
	message has to arrive, in the order it was sent, with completion last. On C++, Neko and HashLink one
	message is taken each frame, so a worker that reports progress often finishes long before its
	completion is heard. Elsewhere, WebAssembly included, the worker runs on the calling thread.
**/
class BackgroundWorkerTest extends Test
{
	public function new()
	{
		super();
	}

	// Where there is no thread to run the work on, as on HTML5 and WebAssembly, run() does it on the calling thread and
	// each message is heard as it is sent. On WebAssembly, a C++ target, run() threw "Threads are not supported on
	// Emscripten" from Thread.create, where a ThreadPool job ran without a thread (#2787)
	#if !(sys && target.threaded && !emscripten)
	public function testWithoutAThreadTheWorkIsDoneBeforeRunReturns():Void
	{
		var worker = new BackgroundWorker();
		var heard = [];

		worker.doWork.add(function(message:Dynamic)
		{
			worker.sendProgress(message);
			worker.sendComplete(message + 1);
		});
		worker.onProgress.add(function(message:Dynamic) heard.push("progress " + message));
		worker.onError.add(function(message:Dynamic) heard.push("error " + message));
		worker.onComplete.add(function(message:Dynamic) heard.push("complete " + message));

		worker.run(41);

		Assert.equals("progress 41, complete 42", heard.join(", "));
		Assert.isTrue(worker.completed, "completed is false after sendComplete()");
	}
	#end

	#if (sys && target.threaded && !emscripten)
	@:timeout(30000)
	public function testEveryProgressMessageArrivesInOrderBeforeCompletion(async:Async):Void
	{
		var worker = new BackgroundWorker();
		var heard = [];

		worker.doWork.add(function(message:Dynamic)
		{
			for (i in 0...20)
			{
				worker.sendProgress(message + i);
			}
			worker.sendComplete("done");
		});
		worker.onProgress.add(function(message:Dynamic) heard.push(Std.string(message)));
		worker.onError.add(function(message:Dynamic) heard.push("error " + message));
		worker.onComplete.add(function(message:Dynamic)
		{
			heard.push("complete " + message);
			Assert.equals([for (i in 0...20) Std.string(100 + i)].concat(["complete done"]).join(","), heard.join(","));
			async.done();
		});

		worker.run(100);
	}

	@:timeout(30000)
	public function testAnErrorEndsTheWork(async:Async):Void
	{
		var worker = new BackgroundWorker();
		var heard = [];

		worker.doWork.add(function(_)
		{
			worker.sendProgress(1);
			worker.sendError("broken");
			worker.sendProgress(2);
			worker.sendComplete("too late");
		});
		worker.onProgress.add(function(message:Dynamic) heard.push(Std.string(message)));
		worker.onComplete.add(function(message:Dynamic) heard.push("complete " + message));
		worker.onError.add(function(message:Dynamic) heard.push("error " + message));
		worker.run();

		waitFrames(30, function()
		{
			Assert.equals("1,error broken", heard.join(","));
			async.done();
		});
	}

	@:timeout(30000)
	public function testACanceledWorkerIsHeardNoMore(async:Async):Void
	{
		var worker = new BackgroundWorker();
		var heard = [];
		var release = new sys.thread.Lock();

		worker.doWork.add(function(_)
		{
			release.wait(10);
			worker.sendProgress(1);
			worker.sendComplete("done");
		});
		worker.onProgress.add(function(message:Dynamic) heard.push(Std.string(message)));
		worker.onComplete.add(function(message:Dynamic) heard.push("complete " + message));
		worker.run();
		worker.cancel();
		release.release();

		waitFrames(30, function()
		{
			Assert.isTrue(worker.canceled);
			Assert.equals("", heard.join(","));
			async.done();
		});
	}

	@:timeout(30000)
	public function testACanceledRunThatEndsLaterLeavesTheNewRunUncompleted(async:Async):Void
	{
		// completed is of the run going on, and the canceled one before it can still send its completion
		var worker = new BackgroundWorker();
		var firstSent = new sys.thread.Lock();
		var releases = [new sys.thread.Lock(), new sys.thread.Lock()];

		worker.doWork.add(function(index:Dynamic)
		{
			releases[index].wait(10);
			worker.sendComplete(index);
			if (index == 0) firstSent.release();
		});
		worker.onComplete.add(function(index:Dynamic)
		{
			Assert.equals(1, index);
			Assert.isTrue(worker.completed);
			async.done();
		});

		worker.run(0);
		worker.cancel();
		worker.run(1);
		Assert.isFalse(worker.completed);

		releases[0].release();
		Assert.isTrue(firstSent.wait(10));
		Assert.isFalse(worker.completed, "the canceled run's completion was taken as the new run's");
		releases[1].release();
	}

	@:timeout(30000)
	public function testAListenerThatCancelsHearsNoMoreOfWhatWasSent(async:Async):Void
	{
		var worker = new BackgroundWorker();
		var heard = [];

		worker.doWork.add(function(_)
		{
			worker.sendProgress(1);
			worker.sendProgress(2);
			worker.sendComplete("done");
		});
		worker.onProgress.add(function(message:Dynamic)
		{
			heard.push(Std.string(message));
			worker.cancel();
		});
		worker.onComplete.add(function(message:Dynamic) heard.push("complete " + message));
		worker.run();

		waitFrames(30, function()
		{
			Assert.equals("1", heard.join(","));
			async.done();
		});
	}

	@:timeout(30000)
	public function testAWorkerCanRunAgainAsItCompletes(async:Async):Void
	{
		var worker = new BackgroundWorker();
		var heard = [];

		worker.doWork.add(function(message:Dynamic) worker.sendComplete(message));
		worker.onComplete.add(function(message:Dynamic)
		{
			heard.push(message);
			if (message < 3)
			{
				worker.run(message + 1);
				return;
			}

			Assert.equals("1,2,3", heard.join(","));
			async.done();
		});
		worker.run(1);
	}

	@:timeout(30000)
	public function testARunCanceledAndRunAgainHearsOnlyTheNewRun(async:Async):Void
	{
		// The canceled job's thread keeps going, and run() gave the worker a new queue and cleared
		// canceled, so the old job's completion was heard as the new run's, which then went unheard,
		// and a job that polls canceled saw false again (#2553). The old job reads worker.canceled while
		// the new run goes on, and doWork is given only the message, so a fix that keeps one canceled flag
		// a run has to answer it for the thread that asks
		var worker = new BackgroundWorker();
		var heard = [];
		var releaseOld = new sys.thread.Lock();
		var releaseNew = new sys.thread.Lock();
		var oldSawCanceled = new sys.thread.Deque<Bool>();

		worker.doWork.add(function(message:Dynamic)
		{
			if (message == "old")
			{
				releaseOld.wait(10);
				oldSawCanceled.add(worker.canceled);
				worker.sendProgress("old");
				worker.sendComplete("old");
			}
			else
			{
				releaseNew.wait(10);
				worker.sendComplete("new");
			}
		});
		worker.onProgress.add(function(message:Dynamic) heard.push(Std.string(message)));
		worker.onComplete.add(function(message:Dynamic) heard.push("complete " + message));

		worker.run("old");
		worker.cancel();
		worker.run("new");
		releaseOld.release();

		// Until the old job has read canceled, or 5 s pass. It reads it before it posts, so the frames after
		// are for anything it posted to be delivered. Not a blocking wait: a thread reads the worker's message
		// once it has started, so the old one can be given "new", and then it never reads canceled at all
		var sawCanceled:Null<Bool> = null;
		var end = haxe.Timer.stamp() + 5;
		var timer = new haxe.Timer(20);
		timer.run = function()
		{
			sawCanceled = oldSawCanceled.pop(false);
			if (sawCanceled == null && haxe.Timer.stamp() < end) return;
			timer.stop();

			waitFrames(30, function()
			{
				Assert.equals("", heard.join(","), "the canceled run's messages were heard while the new run worked");
				if (sawCanceled == null) Assert.fail("the canceled job didn't read canceled within 5 s, so its thread was given the new run's message");
				else Assert.isTrue(sawCanceled, "the canceled job did not see that it was canceled once run() was called again");
				releaseNew.release();

				// Until the new run's completion is heard, or 5 s pass
				var end = haxe.Timer.stamp() + 5;
				var timer = new haxe.Timer(20);
				timer.run = function()
				{
					if (heard.length == 0 && haxe.Timer.stamp() < end) return;
					timer.stop();
					Assert.equals("complete new", heard.join(","));
					async.done();
				};
			});
		};
	}

	@:timeout(30000)
	public function testMessagesSentTogetherArriveWithinAFewFrames(async:Async):Void
	{
		// 600 progress messages, which at one a frame take ten seconds at 60 frames a second
		var worker = new BackgroundWorker();
		var progress = 0;
		var frames = 0;
		var finished = false;
		var counting = function(_:Int) if (finished) frames++;

		worker.doWork.add(function(_)
		{
			for (i in 0...600)
			{
				worker.sendProgress(i);
			}
			worker.sendComplete(null);
			finished = true;
		});
		worker.onProgress.add(function(_) progress++);
		worker.onComplete.add(function(_)
		{
			Application.current.onUpdate.remove(counting);
			Assert.equals(600, progress);
			Assert.isTrue(frames <= 5, "completion was heard " + frames + " frames after the worker finished");
			async.done();
		});

		Application.current.onUpdate.add(counting);
		worker.run();
	}

	@:timeout(30000)
	public function testACanceledWorkerStopsListeningToUpdates(async:Async):Void
	{
		// A job that returns when it sees it was canceled sends nothing more, so no message ends the
		// listening (#2240). The worker stops at its next update, not in cancel() itself, which may be
		// called from the worker's own thread, where onUpdate isn't to be changed
		var worker = new BackgroundWorker();
		var release = new sys.thread.Lock();
		var listening = function() return Application.current.onUpdate.has(@:privateAccess worker.__update);

		worker.doWork.add(function(_)
		{
			release.wait(10);
		});
		worker.run();
		Assert.isTrue(listening(), "the worker did not listen to updates while it ran");
		worker.cancel();
		release.release();

		// The worker's listener was added before this one, so it has heard the update by then
		waitFrames(1, function()
		{
			Assert.isFalse(listening(), "a canceled worker was still listening to updates the frame after");

			waitFrames(10, function()
			{
				Assert.isFalse(listening(), "a canceled worker was listening to updates 10 frames later");
				async.done();
			});
		});
	}

	// Helpers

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
	#end
}
