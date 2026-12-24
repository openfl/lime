package lime.system;

import lime.app.Application;
import lime.app.Event;
#if sys
#if haxe4
import sys.thread.Deque;
import sys.thread.Thread;
import sys.thread.Tls;
#elseif cpp
import cpp.vm.Deque;
import cpp.vm.Thread;
import cpp.vm.Tls;
#elseif neko
import neko.vm.Deque;
import neko.vm.Thread;
import neko.vm.Tls;
#end
#end
/**
	A `BackgroundWorker` allows the execution of a function on a background thread, 
	avoiding the blocking of the main thread. This is particularly useful for long-running 
	operations like file I/O, network requests, or computationally intensive tasks.

	### Notes:
	- **Thread Support:** Only system targets (such as C++, Neko) support threading. 
	  Elsewhere, WebAssembly included, `run()` does the work on the calling thread,
	  and each `send` function dispatches its event at once.
	- **Events:** The class uses the `Event` class to dispatch completion, error, 
	  and progress notifications.

	@see `ThreadPool` for more advanced threading capabilities, including thread 
	safety, HTML5 threads, and more robust handling of tasks.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
@:access(lime.app.Application)
#end
class BackgroundWorker
{
	// The share of a frame that hearing the worker's messages may take, so a worker that reports
	// progress without pause can't hold the frame up
	private static inline var UPDATE_FRAME_SHARE = 0.5;

	/**
		Indicates whether the worker has been canceled. Read from the thread of a run,
		it says whether that run was canceled, even once `run()` has started another.
	**/
	@:isVar public var canceled(get, null):Bool;

	/**
		Indicates whether the worker has completed its task.
	**/
	public var completed(default, null):Bool;

	/**
		Dispatched when the worker is about to perform its task.
		The function to execute should be added as a listener to this event.
	**/
	public var doWork = new Event<Dynamic->Void>();

	/**
		Dispatched when the worker has successfully completed its task.
	**/
	public var onComplete = new Event<Dynamic->Void>();

	/**
		Dispatched if an error occurs during the execution of the worker's task.
	**/
	public var onError = new Event<Dynamic->Void>();

	/**
		Dispatched periodically during the worker's task to provide progress updates.
	**/
	public var onProgress = new Event<Dynamic->Void>();

	@:noCompletion private var __runMessage:Dynamic;
	#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
	// The run on the current thread, so what a canceled run's thread sends goes to that run, unheard
	@:noCompletion private static var __threadRun:Tls<BackgroundWorkerRun> = new Tls();

	@:noCompletion private var __messageQueue:Deque<BackgroundWorkerMessage>;
	@:noCompletion private var __run:BackgroundWorkerRun;
	@:noCompletion private var __workerThread:Thread;
	#end

	/**
		Creates a new `BackgroundWorker` instance.
	**/
	public function new() {}

	/**
		Cancels the worker's task if it is still running. This won't stop the thread 
		immediately.
	**/
	public function cancel():Void
	{
		canceled = true;

		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		if (__run != null) __run.canceled = true;
		__workerThread = null;
		#end
	}

	/**
		Starts the worker's task, optionally passing a message to the task.
		@param message An optional message to pass to the worker's task.
	**/
	public function run(message:Dynamic = null):Void
	{
		canceled = false;
		completed = false;
		__runMessage = message;

		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		// Each run has its own messages and canceled flag, and its thread is given its own message
		var run = new BackgroundWorkerRun(this, message);
		__run = run;
		__messageQueue = run.queue;
		__workerThread = Thread.create(function() __doRun(run));

		// TODO: Better way to do this

		if (Application.current != null && !Application.current.onUpdate.has(__update))
		{
			Application.current.onUpdate.add(__update);
			Application.current.__onDeliver.add(__deliver);
		}
		#else
		__doWork();
		#end
	}

	/**
		Sends a completion message, indicating that the worker has finished its task.
		@param message An optional message to pass to the `onComplete` event.
	**/
	public function sendComplete(message:Dynamic = null):Void
	{
		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		// A canceled run may end once run() has started another, which has not completed
		var run = __sendingRun();
		if (run == __run) completed = true;

		run.queue.add(COMPLETE(message));
		__requestDelivery();
		#else
		completed = true;

		if (!canceled)
		{
			canceled = true;
			onComplete.dispatch(message);
		}
		#end
	}

	/**
		Sends an error message, indicating that an error occurred during the worker's task.
		@param message An optional message to pass to the `onError` event.
	**/
	public function sendError(message:Dynamic = null):Void
	{
		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		__sendingRun().queue.add(ERROR(message));
		__requestDelivery();
		#else
		if (!canceled)
		{
			canceled = true;
			onError.dispatch(message);
		}
		#end
	}

	/**
		Sends a progress update message.
		@param message An optional message to pass to the `onProgress` event.
	**/
	public function sendProgress(message:Dynamic = null):Void
	{
		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		__sendingRun().queue.add(PROGRESS(message));
		__requestDelivery();
		#else
		if (!canceled)
		{
			onProgress.dispatch(message);
		}
		#end
	}

	// What the worker sends is heard in the application's next update. An idle frame rate may
	// have put that a long way off, so it is asked to be heard between frames. From the
	// worker's thread.
	@:noCompletion private static inline function __requestDelivery():Void
	{
		if (Application.current != null) Application.current.__requestDelivery();
	}

	@:noCompletion private function __stopListening():Void
	{
		Application.current.onUpdate.remove(__update);
		Application.current.__onDeliver.remove(__deliver);
	}

	// The same as an update hears, between frames, where they come at an idle rate
	@:noCompletion private function __deliver():Void
	{
		__update(0);
	}

	#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
	@:noCompletion private function __doRun(run:BackgroundWorkerRun):Void
	{
		__threadRun.value = run;
		doWork.dispatch(run.message);
	}

	// The run of the thread that calls, or the current run when called from elsewhere
	@:noCompletion private function __sendingRun():BackgroundWorkerRun
	{
		var run = __threadRun.value;
		return (run != null && run.worker == this) ? run : __run;
	}
	#end

	@:noCompletion private function get_canceled():Bool
	{
		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		var run = __threadRun.value;
		if (run != null && run.worker == this) return run.canceled;
		#end

		return canceled;
	}

	@:noCompletion private function __doWork():Void
	{
		doWork.dispatch(__runMessage);

		// #if (cpp || neko)
		//
		// __messageQueue.add (MESSAGE_COMPLETE);
		//
		// #else
		//
		// if (!canceled) {
		//
		// canceled = true;
		// onComplete.dispatch (null);
		//
		// }
		//
		// #end
	}

	@:noCompletion private function __update(deltaTime:Int):Void
	{
		#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
		// Every message that has arrived is heard this frame, unless hearing them takes longer than
		// the frame's share, and the rest are heard in the frames after
		var frameRate = 60.0;
		var window = Application.current.window;
		if (window != null && window.frameRate > 0) frameRate = window.frameRate;
		var endTime = haxe.Timer.stamp() + UPDATE_FRAME_SHARE / frameRate;

		var queue = __messageQueue;
		var entry:BackgroundWorkerMessage;

		while (!canceled && (entry = queue.pop(false)) != null)
		{
			switch (entry)
			{
				case PROGRESS(message):
					onProgress.dispatch(message);

				case COMPLETE(message):
					__stopListening();
					canceled = true;
					onComplete.dispatch(message);
					return;

				case ERROR(message):
					__stopListening();
					canceled = true;
					onError.dispatch(message);
					return;
			}

			// A listener ran the worker again, and the new run is heard from the next frame
			if (__messageQueue != queue) return;

			if (haxe.Timer.stamp() >= endTime)
			{
				// The rest may be all the worker sends, so they are asked for by name
				__requestDelivery();
				return;
			}
		}

		// Nothing more is heard from a canceled run, and a job that returns once it sees it was
		// canceled sends no completion to stop the listening
		if (canceled) __stopListening();
		#end
	}
}

#if ((cpp || neko || (haxe4 && hl)) && !emscripten)
private class BackgroundWorkerRun
{
	public var canceled:Bool = false;
	public var message:Dynamic;
	public var queue:Deque<BackgroundWorkerMessage>;
	public var worker:BackgroundWorker;

	public function new(worker:BackgroundWorker, message:Dynamic)
	{
		this.worker = worker;
		this.message = message;
		queue = new Deque();
	}
}

// One entry each, so a completion or error can't be read apart from its message, and a null
// progress message is still heard
private enum BackgroundWorkerMessage
{
	PROGRESS(message:Dynamic);
	COMPLETE(message:Dynamic);
	ERROR(message:Dynamic);
}
#end
