package lime.app;

import lime.system.System;
import lime.system.ThreadPool;
import lime.system.WorkOutput;
import lime.utils.Log;
#if (lime_threads && !html5)
#if target.threaded
import sys.thread.Mutex;
#elseif cpp
import cpp.vm.Mutex;
#else
import neko.vm.Mutex;
#end
#end

/**
	`Future` is an implementation of Futures and Promises, with the exception that
	in addition to "success" and "failure" states (represented as "complete" and "error"),
	Lime `Future` introduces "progress" feedback as well to increase the value of
	`Future` values.

	```haxe
	var future = Image.loadFromFile ("image.png");
	future.onComplete (function (image) { trace ("Image loaded"); });
	future.onProgress (function (loaded, total) { trace ("Loading: " + loaded + ", " + total); });
	future.onError (function (error) { trace (error); });

	Image.loadFromFile ("image.png").then (function (image) {

		return Future.withValue (image.width);

	}).onComplete (function (width) { trace (width); })
	```

	`Future` values can be chained together for asynchronous processing of values.

	If an error occurs earlier in the chain, the error is propagated to all `onError` callbacks.

	`Future` will call `onComplete` callbacks, even if completion occurred before registering the
	callback. This resolves race conditions, so even functions that return immediately can return
	values using `Future`.

	`Future` values are meant to be immutable, if you wish to update a `Future`, you should create one
	using a `Promise`, and use the `Promise` interface to influence the error, complete or progress state
	of a `Future`.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.system.System)
@:allow(lime.app.Promise) /*@:generic*/ class Future<T>
{
	/**
		If the `Future` has finished with an error state, the `error` value
	**/
	public var error(default, null):Dynamic;

	/**
		Whether the `Future` finished with a completion state
	**/
	public var isComplete(default, null):Bool = false;

	/**
		Whether the `Future` finished with an error state
	**/
	public var isError(default, null):Bool = false;

	/**
		If the `Future` has finished with a completion state, the completion `value`
	**/
	public var value(default, null):T;

	@:noCompletion private var __completeListeners:Array<T->Void>;
	@:noCompletion private var __errorListeners:Array<Dynamic->Void>;
	@:noCompletion private var __progressListeners:Array<Int->Int->Void>;

	// Set while an outcome settled on another thread waits for the main thread to call its listeners
	@:noCompletion private var __listenersPending:Bool = false;

	#if (lime_threads && !html5)
	// Settles a promise on whichever thread completes or fails it first
	@:noCompletion private static var __mutex:Mutex = new Mutex();
	#end

	/**
		@param work			Optional: a function to compute this future's value.
		@param useThreads	Whether to run `work` on a background thread, where supported.
		If false or if this isn't a system target, it will run immediately on the main thread.
	**/
	public function new(work:Void->T = null, useThreads:Bool = false)
	{
		if (work != null)
		{
			#if (lime_threads && !html5)
			if (useThreads)
			{
				var promise = new Promise<T>();
				promise.future = this;

				FutureWork.runSimpleJob(work, promise);
			}
			else
			#end
			{
				try
				{
					value = work();
					isComplete = true;
				}
				catch (e:Dynamic)
				{
					error = e;
					isError = true;
				}
			}
		}
	}

	/**
		Create a new `Future` instance based on complete and (optionally) error and/or progress `Event` instances.
		Every progress update is forwarded until the `Future` completes or fails, and its listeners are
		then removed from all three events.
	**/
	public static function ofEvents<T>(onComplete:{function add(listener:T->Void, ?once:Bool, ?priority:Int):Void; function remove(listener:T->Void):Void;},
			onError:Event<Dynamic->Void> = null, onProgress:Event<Int->Int->Void> = null):Future<T>
	{
		var promise = new Promise<T>();

		// Cleared once settled, so a listener that can't be removed doesn't keep the
		// promise alive. On HashLink, a function passed through onComplete's structure
		// type is wrapped anew on each call, so remove() can't find the one add() got.
		var pending = promise;
		var completeListener:T->Void = null;
		var errorListener:Dynamic->Void = null;
		var progressListener:Int->Int->Void = null;

		function removeListeners():Void
		{
			pending = null;
			onComplete.remove(completeListener);
			if (onError != null) onError.remove(errorListener);
			if (onProgress != null) onProgress.remove(progressListener);
		}

		completeListener = function(value:T):Void
		{
			if (pending == null) return;
			var promise = pending;
			removeListeners();
			promise.complete(value);
		};
		errorListener = function(error:Dynamic):Void
		{
			if (pending == null) return;
			var promise = pending;
			removeListeners();
			promise.error(error);
		};
		progressListener = function(progress:Int, total:Int):Void
		{
			if (pending != null) pending.progress(progress, total);
		};

		onComplete.add(completeListener, true);
		if (onError != null) onError.add(errorListener, true);
		if (onProgress != null) onProgress.add(progressListener);

		return promise.future;
	}

	/**
		Register a listener for when the `Future` completes.

		If the `Future` has already completed, this is called immediately with the result
		@param	listener	A callback method to receive the result value
		@return	The current `Future`
	**/
	public function onComplete(listener:T->Void):Future<T>
	{
		if (listener != null)
		{
			// A listener added while those added before it wait for the main thread waits with them
			if (isComplete && !__listenersPending)
			{
				listener(value);
			}
			else if (!isError)
			{
				if (__completeListeners == null)
				{
					__completeListeners = new Array();
				}

				__completeListeners.push(listener);
			}
		}

		return this;
	}

	/**
		Register a listener for when the `Future` ends with an error state.

		If the `Future` has already ended with an error, this is called immediately with the error value
		@param	listener	A callback method to receive the error value
		@return	The current `Future`
	**/
	public function onError(listener:Dynamic->Void):Future<T>
	{
		if (listener != null)
		{
			if (isError && !__listenersPending)
			{
				listener(error);
			}
			else if (!isComplete)
			{
				if (__errorListeners == null)
				{
					__errorListeners = new Array();
				}

				__errorListeners.push(listener);
			}
		}

		return this;
	}

	/**
		Register a listener for when the `Future` updates progress.

		If the `Future` is already completed, this will not be called.
		@param	listener	A callback method to receive the progress value
		@return	The current `Future`
	**/
	public function onProgress(listener:Int->Int->Void):Future<T>
	{
		if (listener != null)
		{
			if (__progressListeners == null)
			{
				__progressListeners = new Array();
			}

			__progressListeners.push(listener);
		}

		return this;
	}

	/**
		Attempts to block on an asynchronous `Future`, returning when it is completed.

		Only work run with `new Future(work, true)` or `Promise.completeAsync()` can
		be waited for; for other futures this returns at once. A `Promise` completed
		or failed on another thread is settled as soon as it is, so a thread of the
		application's own can be waited for by checking `isComplete` and `isError`.
		@param	waitTime	(Optional) How long to wait at most, in milliseconds. By
		default, or when negative, this doesn't wait.
		@return	This current `Future`
	**/
	public function ready(waitTime:Int = -1):Future<T>
	{
		#if (lime_threads && !html5)
		if (isComplete || isError)
		{
			return this;
		}
		else
		{
			// Compared as Ints, the times would go wrong where System.getTimer wraps
			var time = System.__getTimer();
			var end = time + waitTime;

			while (!isComplete && !isError && time <= end && FutureWork.pendingJobs > 0)
			{
				// Threaded work only reports back when its pool updates, which the
				// application's loop can't do while this waits on the main thread
				FutureWork.update();
				if (isComplete || isError) break;

				#if sys
				Sys.sleep(0.01);
				#end

				time = System.__getTimer();
			}

			return this;
		}
		#else
		return this;
		#end
	}

	/**
		Attempts to block on an asynchronous `Future`, returning the completion value when it is finished.
		@param	waitTime	(Optional) How long to wait at most, in milliseconds. By
		default, or when negative, this doesn't wait.
		@return	The completion value, or `null` if the request timed out or blocking is not possible
	**/
	public function result(waitTime:Int = -1):Null<T>
	{
		ready(waitTime);

		#if (lime_threads && !html5)
		// Read under the lock another thread settles it with, so its value is seen with its state
		__mutex.acquire();
		var result:Null<T> = isComplete ? value : null;
		__mutex.release();
		return result;
		#else
		if (isComplete)
		{
			return value;
		}
		else
		{
			return null;
		}
		#end
	}

	/**
		Chains two `Future` instances together, passing the result from the first
		as input for creating/returning a new `Future` instance of a new or the same type.
		If `next` throws, the returned `Future` fails with what it threw.
	**/
	public function then<U>(next:T->Future<U>):Future<U>
	{
		if (isComplete)
		{
			try
			{
				return next(value);
			}
			catch (e:Dynamic)
			{
				var future = new Future<U>();
				future.isError = true;
				future.error = e;
				return future;
			}
		}
		else if (isError)
		{
			var future = new Future<U>();
			future.isError = true;
			future.error = error;
			return future;
		}
		else
		{
			var promise = new Promise<U>();

			onError(promise.error);
			onProgress(promise.progress);

			onComplete(function(val)
			{
				var future:Future<U>;

				try
				{
					future = next(val);
				}
				catch (e:Dynamic)
				{
					promise.error(e);
					return;
				}

				future.onError(promise.error);
				future.onComplete(promise.complete);
			});

			return promise.future;
		}
	}

	/**
		Decodes one of Lime's own assets on a background thread where threads are available. The
		decodes have a pool of their own, so an image or sound doesn't wait behind the application's
		futures, nor they behind it.
	**/
	@:allow(lime.graphics.Image)
	@:allow(lime.media.AudioBuffer)
	private static function __decode<T>(work:Void->T):Future<T>
	{
		#if (lime_threads && !html5)
		var promise = new Promise<T>();
		FutureWork.runSimpleJob(work, promise, true);
		return promise.future;
		#else
		return new Future(work, true);
		#end
	}

	/**
		Creates a `Future` instance which has finished with an error value
		@param	error	The error value to set
		@return	A new `Future` instance
	**/
	public static function withError(error:Dynamic):Future<Dynamic>
	{
		var future = new Future<Dynamic>();
		future.isError = true;
		future.error = error;
		return future;
	}

	/**
		Creates a `Future` instance which has finished with a completion value
		@param	value	The completion value to set
		@return	A new `Future` instance
	**/
	public static function withValue<T>(value:T):Future<T>
	{
		var future = new Future<T>();
		future.isComplete = true;
		future.value = value;
		return future;
	}

	// Aggregation functions

	/**
	 * Creates a `Future` which completes once all the input `Future`s complete
	 * successfully. Its completion value will be an array of the input
	 * `Future`s' completion values, in the order they happened.
	 *
	 * If any of the input `Future`s encounter an error, the output `Future`
	 * fails with the first encountered error message.
	 */
	public static function all<T>(futures:Array<Future<T>>):Future<Array<T>>
	{
		var promise:Promise<Array<T>> = new Promise<Array<T>>();
		var results:Array<T> = [];

		if (futures.length == 0)
		{
			promise.complete(results);
			return promise.future;
		}

		for (future in futures)
		{
			future.onComplete(function(result)
			{
				results.push(result);
				if (results.length == futures.length)
				{
					promise.complete(results);
				}
			});
			future.onError(promise.error);
		}

		return promise.future;
	}

	/**
	 * Creates a promise which completes when all the input `Future`s resolve
	 * (whether success or failure). The completion value will be the array of
	 * resolved `Future`s, whose states can be examined.
	 */
	public static function allResolved<T>(futures:Array<Future<T>>):Future<Array<Future<T>>>
	{
		var promise:Promise<Array<Future<T>>> = new Promise<Array<Future<T>>>();

		if (futures.length == 0)
		{
			promise.complete(futures);
			return promise.future;
		}

		var resolved:Int = 0;

		for (future in futures)
		{
			future.onComplete(function(value)
			{
				resolved += 1;
				if (resolved == futures.length)
				{
					promise.complete(futures);
				}
			});
			future.onError(function(error)
			{
				resolved += 1;
				if (resolved == futures.length)
				{
					promise.complete(futures);
				}
			});
		}

		return promise.future;
	}

	/**
	 * Creates a `Future` which completes when any of the input `Future`s
	 * complete, with that `Future`'s completion value. If all input `Future`s
	 * encounter an error, the output `Future` will be rejected with an array
	 * containing the error messages.
	 */
	public static function any<T>(futures:Array<Future<T>>):Future<T>
	{
		var promise:Promise<T> = new Promise<T>();
		var errors:Array<Dynamic> = [];

		if (futures.length == 0)
		{
			promise.error(errors);
			return promise.future;
		}

		for (future in futures)
		{
			future.onComplete(promise.complete);
			future.onError(function(error)
			{
				errors.push(error);
				if (errors.length == futures.length)
				{
					promise.error(errors);
				}
			});
		}

		return promise.future;
	}

	/**
	 * Creates a `Future` that resolves once any of the input `Future`s resolve,
	 * with the same result as the first one to do so.
	 *
	 * If `futures` is empty, the returned `Future` will wait forever.
	 */
	public static function race<T>(futures:Array<Future<T>>):Future<T>
	{
		var promise:Promise<T> = new Promise<T>();

		for (future in futures)
		{
			future.onComplete(promise.complete);
			future.onError(promise.error);
		}

		return promise.future;
	}
}

/**
	The class that handles asynchronous `work` functions passed to `new Future()`.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.system.ThreadPool)
@:dox(hide) class FutureWork
{
	private static var threadPool:ThreadPool;
	// Lime's own decodes, apart from the application's futures
	private static var decodePool:ThreadPool;
	// For both pools, as job IDs are unique across pools
	private static var promises:Map<Int, PromiseCallbacks>;

	/**
		The number of background threads kept alive for futures made with
		`useThreads`, even while none has work. 0 by default.
	**/
	public static var minThreads(default, set):Int = 0;

	/**
		The most background threads that futures made with `useThreads` run on
		at once. 1 by default, so their work runs one job after another.
	**/
	public static var maxThreads(default, set):Int = 1;

	/**
		The number of futures' jobs running on background threads now, leaving
		out Lime's own image and sound decodes, which have threads of their own.
	**/
	public static var activeJobs(get, never):Int;

	/**
		The number of jobs run that have yet to complete or fail, including
		those still waiting for a thread.
	**/
	@:allow(lime.app.Future)
	private static var pendingJobs:Int = 0;

	@:allow(lime.app.Promise)
	private static inline function cancelJob(id:Int):Void
	{
		if ((threadPool == null || !threadPool.cancelJob(id)) && decodePool != null)
		{
			decodePool.cancelJob(id);
		}

		if (promises.remove(id))
		{
			pendingJobs--;
		}
	}

	#if (lime_threads && !html5)
	@:allow(lime.app.Future)
	private static function runSimpleJob<T>(work:Void->T, promise:Promise<T>, decode:Bool = false):Void
	{
		var callbacks:PromiseCallbacks = {complete: promise.complete, error: promise.error, progress: promise.progress};

		if (decode)
		{
			if (decodePool == null)
			{
				decodePool = new ThreadPool(0, 2, MULTI_THREADED);
				decodePool.onComplete.add(function(result) settle(decodePool, true, result));
				decodePool.onError.add(function(error) settle(decodePool, false, error));
			}

			startJob(decodePool, threadPool_doWork, callbacks, work, MULTI_THREADED);
		}
		else
		{
			run(threadPool_doWork, callbacks, work, MULTI_THREADED);
		}
	}
	#end

	/**
		Updates the pool on the main thread, reporting what its jobs have sent.
	**/
	@:allow(lime.app.Future)
	private static function update():Void
	{
		if (!ThreadPool.isMainThread()) return;

		if (threadPool != null)
		{
			threadPool.__update(0);
		}

		if (decodePool != null)
		{
			decodePool.__update(0);
		}
	}

	@:allow(lime.app.Promise)
	private static function run(work:WorkFunction<State->WorkOutput->Void>, promise:PromiseCallbacks, state:State, mode:ThreadMode):Int
	{
		if (threadPool == null)
		{
			threadPool = new ThreadPool(minThreads, maxThreads, MULTI_THREADED);
			threadPool.onComplete.add(threadPool_onComplete);
			threadPool.onError.add(threadPool_onError);
			threadPool.onProgress.add(threadPool_onProgress);
		}

		return startJob(threadPool, work, promise, state, mode);
	}

	private static function startJob(pool:ThreadPool, work:WorkFunction<State->WorkOutput->Void>, promise:PromiseCallbacks, state:State,
			mode:ThreadMode):Int
	{
		if (promises == null)
		{
			promises = new Map();
		}

		var jobID:Int = pool.run(work, state, mode);
		promises[jobID] = promise;
		pendingJobs++;
		return jobID;
	}

	private static function settle(pool:ThreadPool, complete:Bool, value:Dynamic):Void
	{
		var promise = promises[pool.activeJob.id];
		if (promise == null) return;

		promises.remove(pool.activeJob.id);
		pendingJobs--;

		if (complete)
		{
			promise.complete(value);
		}
		else
		{
			promise.error(value);
		}
	}

	// Event Handlers
	private static function threadPool_doWork(work:Void->Dynamic, output:WorkOutput):Void
	{
		try
		{
			output.sendComplete(work());
		}
		catch (e:Dynamic)
		{
			output.sendError(e);
		}
	}

	private static function threadPool_onComplete(result:Dynamic):Void
	{
		settle(threadPool, true, result);
	}

	private static function threadPool_onError(error:Dynamic):Void
	{
		settle(threadPool, false, error);
	}

	private static function threadPool_onProgress(progress:{progress:Int, total:Int}):Void
	{
		// ThreadPool doesn't enforce types, so check manually
		if (Type.typeof(progress) == TObject && Type.typeof(progress.progress) == TInt && Type.typeof(progress.total) == TInt)
		{
			promises[threadPool.activeJob.id].progress(progress.progress, progress.total);
		}
	}

	// Getters & Setters
	@:noCompletion private static inline function set_minThreads(value:Int):Int
	{
		if (threadPool != null)
		{
			threadPool.minThreads = value;
		}
		return minThreads = value;
	}

	@:noCompletion private static inline function set_maxThreads(value:Int):Int
	{
		if (threadPool != null)
		{
			threadPool.maxThreads = value;
		}
		return maxThreads = value;
	}

	@:noCompletion private static inline function get_activeJobs():Int
	{
		return threadPool != null ? threadPool.activeJobs : 0;
	}
}

/**
	The functions that resolve a `Promise`. `Promise` is `@:generic`, so it passes
	these rather than itself, whose type outside it is a different class.
**/
private typedef PromiseCallbacks =
{
	var complete:Dynamic->Dynamic;
	var error:Dynamic->Dynamic;
	var progress:Int->Int->Dynamic;
}
