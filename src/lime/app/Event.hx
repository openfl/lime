package lime.app;

/**
	Event is a strictly-typed signals and slots implementation, used for
	core event dispatching.

	For example:

	```haxe
	var event = new Event<Int->Void> ();
	event.add (function (value:Int):Void { trace (value); });
	event.dispatch (100);

	var event = new Event<Void->Void> ();
	event.add (function () { trace ("callback"); });
	event.dispatch ();
	```
**/
#if !macro
@:genericBuild(lime._internal.macros.EventMacro.build())
#end
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class Event<T>
{
	/**
		Whether the event was canceled during the previous dispatch
	**/
	public var canceled(default, null):Bool;

	/**
		The timestamp of the most recent dispatch, in milliseconds, on the clock
		of `System.getTimer()`. On native targets, key, mouse, touch and gamepad
		events carry the time the platform took the input; other events, and
		input on other targets, the time they were dispatched. Before the first
		dispatch, this returns the current timer value.
	**/
	public var timestamp(get, never):Int;

	@:noCompletion @:dox(hide) public var __listeners:Array<T>;
	@:noCompletion @:dox(hide) public var __repeat:Array<Bool>;

	@:noCompletion private var __edits:Int;
	@:noCompletion private var __priorities:Array<Int>;
	@:noCompletion private var __timestamp:Int;

	/**
		Creates a new Event instance
	**/
	public function new()
	{
		#if !macro
		canceled = false;
		__listeners = new Array();
		__priorities = new Array<Int>();
		__repeat = new Array<Bool>();
		__edits = 0;
		__timestamp = -1;
		#end
	}

	/**
		Adds a new event listener
		@param	listener	A callback that matches the signature of the event
		@param	once	Whether to receive an event dispatch only once, or each time it is fired
		@param	priority	The priority for this listener, a higher priority will be dispatched sooner
	**/
	public function add(listener:T, once:Bool = false, priority:Int = 0):Void
	{
		#if !macro
		__edits++;

		for (i in 0...__priorities.length)
		{
			if (priority > __priorities[i])
			{
				__listeners.insert(i, cast listener);
				__priorities.insert(i, priority);
				__repeat.insert(i, !once);
				return;
			}
		}

		__listeners.push(cast listener);
		__priorities.push(priority);
		__repeat.push(!once);
		#end
	}

	/**
		Marks the event as canceled, and stops the current event dispatch
	**/
	public function cancel():Void
	{
		canceled = true;
	}

	/**
		Dispatches a new event callback to all listeners. The signature for the
		`dispatch` method depends upon the type of the `Event`. For example, an
		`Event` of type `Int->Int->Void` will create a `dispatch` method that
		takes two `Int` arguments, like `dispatch (1, 2);`
	**/
	public var dispatch:Dynamic;

	@:noCompletion @:dox(hide) public var __dispatchWithTimestamp:Dynamic;

	// macro public function dispatch (ethis:Expr, args:Array<Expr>):Void {
	//
	// return macro {
	//
	// var listeners = $ethis.listeners;
	// var repeat = $ethis.repeat;
	// var i = 0;
	//
	// while (i < listeners.length) {
	//
	// listeners[i] ($a{args});
	//
	// if (!repeat[i]) {
	//
	// $ethis.remove (listeners[i]);
	//
	// } else {
	//
	// i++;
	//
	// }
	//
	// }
	//
	// }
	//
	// }

	/**
		Checks whether a callback is a listener to this event
		@param	listener	A callback that matches the signature of the event
		@return	Whether the callback is a listener
	**/
	public function has(listener:T):Bool
	{
		#if !macro
		for (l in __listeners)
		{
			if (Reflect.compareMethods(l, listener)) return true;
		}
		#end

		return false;
	}

	/**
		Removes an event listener
		@param	listener	A callback that matches the signature of the event
	**/
	public function remove(listener:T):Void
	{
		#if !macro
		var i = __listeners.length;

		while (--i >= 0)
		{
			if (Reflect.compareMethods(__listeners[i], listener))
			{
				__removeAt(i);
			}
		}
		#end
	}

	/**
		Removes all event listeners
	**/
	public function removeAll():Void
	{
		#if !macro
		var len = __listeners.length;

		__listeners.splice(0, len);
		__priorities.splice(0, len);
		__repeat.splice(0, len);
		__edits++;
		#end
	}

	// Finds a listener that was running when listeners were added or removed. Listeners added
	// ahead of it move it forward, and listeners removed ahead of it move it back.
	@:noCompletion private function __indexOf(listener:T, start:Int):Int
	{
		#if !macro
		var i = start;

		while (i < __listeners.length)
		{
			if (Reflect.compareMethods(__listeners[i], listener)) return i;
			i++;
		}

		i = start < __listeners.length ? start : __listeners.length;

		while (--i >= 0)
		{
			if (Reflect.compareMethods(__listeners[i], listener)) return i;
		}
		#end

		return -1;
	}

	@:noCompletion private function __countOf(listener:T):Int
	{
		var count = 0;

		#if !macro
		for (l in __listeners)
		{
			if (Reflect.compareMethods(l, listener)) count++;
		}
		#end

		return count;
	}

	// Takes one of the copies a once listener added of itself during a dispatch, which that dispatch passes over
	@:noCompletion private function __takeCopy(readded:Array<Dynamic>, copies:Array<Int>, listener:T):Bool
	{
		#if !macro
		for (i in 0...readded.length)
		{
			if (copies[i] > 0 && Reflect.compareMethods(readded[i], listener))
			{
				copies[i]--;
				return true;
			}
		}
		#end

		return false;
	}

	@:noCompletion private function __removeAt(index:Int):Void
	{
		#if !macro
		__listeners.splice(index, 1);
		__priorities.splice(index, 1);
		__repeat.splice(index, 1);
		__edits++;
		#end
	}

	private function get_timestamp():Int
	{
		#if (lime_doc_gen || macro)
		return (__timestamp != -1) ? __timestamp : 0;
		#else
		return (__timestamp != -1) ? __timestamp : lime.system.System.getTimer();
		#end
	}
}
