package lime.app;

import lime.app.Future;
import lime.system.ThreadPool;
import lime.system.WorkOutput;

/**
	`Promise` is an implementation of Futures and Promises, with the exception that
	in addition to "success" and "failure" states (represented as "complete" and "error"),
	Lime `Future` introduces "progress" feedback as well to increase the value of
	`Future` values.

	While `Future` is meant to be read-only, `Promise` can be used to set the state of a future
	for recipients of it's `Future` object. For example:

	```haxe
	function examplePromise():Future<String>
	{
		var promise = new Promise<String>();

		var progress = 0, total = 10;
		var timer = new Timer(100);
		timer.run = function()
		{

			promise.progress (progress, total);
			progress++;

			if (progress == total)
			{

				promise.complete ("Done!");
				timer.stop ();

			}

		};

		return promise.future;
	}

	var future = examplePromise();
	future.onComplete(function(message) { trace(message); });
	future.onProgress(function(loaded, total) { trace("Progress: " + loaded + ", " + total); });
	```
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:allow(lime.app.Future)
#if (!hl && !js && !macro)
@:generic
#end
class Promise<T>
{
	/**
		The `Future` associated with this `Promise`.

		All subsequent calls to set an error, completion or progress state
		will update the status and notify listeners to this `Future`
	**/
	public var future(default, null):Future<T>;

	/**
		Whether the `Promise` (and related `Future`) has finished with a completion state.
		This will be `false` if the `Promise` has not been resolved with a completion or error state.
	**/
	public var isComplete(get, never):Bool;

	/**
		Whether the `Promise` (and related `Future`) has finished with an error state.
		This will be `false` if the `Promise` has not been resolved with a completion or error state.
	**/
	public var isError(get, never):Bool;

	private var jobID:Int = -1;

	#if commonjs
	private static function __init__()
	{
		var p = untyped Promise.prototype;
		untyped Object.defineProperties(p,
			{
				"isComplete": {get: p.get_isComplete},
				"isError": {get: p.get_isError}
			});
	}
	#end

	/**
		Create a new `Promise` instance
	**/
	public function new()
	{
		future = new Future<T>();
	}

	/**
		Resolves this `Promise` with a completion state. Only the first call to
		`complete()` or `error()` settles it, on whichever thread, and later calls
		are ignored. Called on another thread than the main one, it settles the
		`Promise` at once, and its listeners run later, on the main thread.
		@param	data	The completion value
		@return	The current `Promise`
	**/
	public function complete(data:T):Promise<T>
	{
		var onMainThread = __isMainThread();
		if (!__settle(true, data, onMainThread)) return this;

		if (onMainThread)
		{
			__notifyComplete();
		}
		else
		{
			haxe.MainLoop.runInMainThread(__notifyComplete);
		}

		return this;
	}

	/**
		Runs the given function asynchronously, and resolves this `Promise` with
		the complete, error, and/or progress events sent by that function.
		Sample usage:

		```haxe
		function examplePromise():Future<String>
		{
			var promise = new Promise<String>();
			promise.completeAsync(function(state:State, output:WorkOutput):Void
				{
					output.sendProgress({progress:state.progress, total:10});
					state.progress++;

					if (state.progress == 10)
					{
						output.sendComplete("Done!");
					}
				},
				{progress: 0}, MULTI_THREADED);

			return promise.future;
		}

		var future = examplePromise();
		future.onComplete(function(message) { trace(message); });
		future.onProgress(function(loaded, total) { trace("Progress: " + loaded + ", " + total); });
		```

		@param doWork A function to perform work asynchronously. For best results,
		see the guidelines in the `ThreadPool` class overview.
		@param state The value to pass to `doWork`.
		@param mode Which mode to run the job in: `SINGLE_THREADED` or `MULTI_THREADED`.
	**/
	public function completeAsync(doWork:WorkFunction<State->WorkOutput->Void>, ?state:State, ?mode:ThreadMode = MULTI_THREADED):Void
	{
		jobID = FutureWork.run(doWork, {complete: complete, error: error, progress: progress}, state, mode);
	}

	/**
		Resolves this `Promise` with the complete, error and/or progress state
		of another `Future`
		@param	future	The `Future` to use to resolve this `Promise`
		@return	The current `Promise`
	**/
	public function completeWith(future:Future<T>):Promise<T>
	{
		future.onComplete(complete);
		future.onError(error);
		future.onProgress(progress);

		return this;
	}

	/**
		Resolves this `Promise` with an error state. Only the first call to
		`complete()` or `error()` settles it, on whichever thread, and later calls
		are ignored. Called on another thread than the main one, it settles the
		`Promise` at once, and its listeners run later, on the main thread.
		@param	msg	The error value
		@return	The current `Promise`
	**/
	public function error(msg:Dynamic):Promise<T>
	{
		var onMainThread = __isMainThread();
		if (!__settle(false, msg, onMainThread)) return this;

		if (onMainThread)
		{
			__notifyError();
		}
		else
		{
			haxe.MainLoop.runInMainThread(__notifyError);
		}

		return this;
	}

	/**
		Sends progress updates to the related `Future`. Called on another thread
		than the main one, its listeners run later, on the main thread, in the
		order the updates were sent and before those of the completion or error
		that follows them.
		@param	progress	A progress value
		@param	total	A total value. This should be equal or greater to the `progress` value
		@return	The current `Promise`
	**/
	public function progress(progress:Int, total:Int):Promise<T>
	{
		if (__isMainThread())
		{
			if (!future.isError && !future.isComplete)
			{
				__notifyProgress(progress, total);
			}
		}
		else if (!__isSettled())
		{
			haxe.MainLoop.runInMainThread(__notifyQueuedProgress.bind(progress, total));
		}

		return this;
	}

	// In an HTML5 worker the promise is the worker's own, which the page can't reach, so it is settled there (#2531)
	@:noCompletion private inline function __isMainThread():Bool
	{
		return #if html5 true #else ThreadPool.isMainThread() #end;
	}

	// Settles the future if nothing has yet. The outcome is seen at once on every thread, and its listeners wait
	// for the main thread when this isn't it
	@:noCompletion private function __settle(complete:Bool, outcome:Dynamic, onMainThread:Bool):Bool
	{
		#if (lime_threads && !html5)
		Future.__mutex.acquire();
		#end

		var settles = !future.isComplete && !future.isError;
		if (settles)
		{
			future.__listenersPending = !onMainThread;

			if (complete)
			{
				future.value = outcome;
				future.isComplete = true;
			}
			else
			{
				future.error = outcome;
				future.isError = true;
			}
		}

		#if (lime_threads && !html5)
		Future.__mutex.release();
		#end

		return settles;
	}

	@:noCompletion private function __isSettled():Bool
	{
		#if (lime_threads && !html5)
		Future.__mutex.acquire();
		var settled = future.isComplete || future.isError;
		Future.__mutex.release();
		return settled;
		#else
		return future.isComplete || future.isError;
		#end
	}

	@:noCompletion private function __notifyComplete():Void
	{
		future.__listenersPending = false;
		__cancelJob();

		if (future.__completeListeners != null)
		{
			for (listener in future.__completeListeners)
			{
				listener(future.value);
			}

			future.__completeListeners = null;
		}
	}

	@:noCompletion private function __notifyError():Void
	{
		future.__listenersPending = false;
		__cancelJob();

		if (future.__errorListeners != null)
		{
			for (listener in future.__errorListeners)
			{
				listener(future.error);
			}

			future.__errorListeners = null;
		}
	}

	@:noCompletion private function __notifyProgress(progress:Int, total:Int):Void
	{
		if (future.__progressListeners != null)
		{
			for (listener in future.__progressListeners)
			{
				listener(progress, total);
			}
		}
	}

	// Progress another thread sent before the outcome was settled goes to its listeners before the outcome's do
	@:noCompletion private function __notifyQueuedProgress(progress:Int, total:Int):Void
	{
		#if (lime_threads && !html5)
		Future.__mutex.acquire();
		#end
		var sentFirst = (!future.isComplete && !future.isError) || future.__listenersPending;
		#if (lime_threads && !html5)
		Future.__mutex.release();
		#end

		if (sentFirst)
		{
			__notifyProgress(progress, total);
		}
	}

	// Runs on the main thread, as the job's pool isn't thread-safe
	@:noCompletion private inline function __cancelJob():Void
	{
		if (jobID != -1)
		{
			FutureWork.cancelJob(jobID);
			jobID = -1;
		}
	}

	// Get & Set Methods
	@:noCompletion private inline function get_isComplete():Bool
	{
		return future.isComplete;
	}

	@:noCompletion private inline function get_isError():Bool
	{
		return future.isError;
	}
}
