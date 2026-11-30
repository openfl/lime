package system;

import lime.app.Application;
import lime.system.Display;
import lime.system.System;
import utest.Assert;
import utest.Test;

/**
	Monitors can't be plugged in during a test, so the events SDL sends are
	handed to the application as its event loop would, and are checked to reach
	the right Display events.
**/
class DisplayTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testConnectingADisplayDispatchesIt():Void
	{
		if (System.numDisplays == 0)
		{
			// Without a display, as on the Linux runners, none can be read
			Assert.pass();
			return;
		}

		var connected:Display = null;
		var listener = function(display:Display) connected = display;
		Display.onConnect.add(listener);
		dispatch(2, 0);
		Display.onConnect.remove(listener);

		Assert.notNull(connected, "Display.onConnect was not dispatched");
		if (connected != null) Assert.equals(0, connected.id);
	}

	public function testDisconnectingADisplayDispatchesItsID():Void
	{
		var disconnected = -1;
		var listener = function(id:Int) disconnected = id;
		Display.onDisconnect.add(listener);
		dispatch(3, 1);
		Display.onDisconnect.remove(listener);

		Assert.equals(1, disconnected);
	}

	public function testMovingADisplayDispatchesItsID():Void
	{
		var moved = -1;
		var listener = function(id:Int) moved = id;
		Display.onMove.add(listener);
		dispatch(4, 2);
		Display.onMove.remove(listener);

		Assert.equals(2, moved);
	}

	// The tests above start at the Haxe handler, so SDL's display events were translated by no test, and they passed
	// with the translation deleted or connect and disconnect mixed up (#2643). SDL's own events are pushed here, and
	// the application's loop takes and translates them
	@:timeout(5000)
	public function testSDLsDisplayEventsReachTheDisplayEvents(async:utest.Async):Void
	{
		var heard = [];
		var connect = function(display:Display) heard.push("connect " + display.id);
		var disconnect = function(id:Int) heard.push("disconnect " + id);
		var move = function(id:Int) heard.push("move " + id);
		var orientation = function(display:Int, orientation:lime.system.Orientation) heard.push("orientation " + display + " " + (cast orientation : Int));
		Display.onConnect.add(connect);
		Display.onDisconnect.add(disconnect);
		Display.onMove.add(move);
		Application.current.onDisplayOrientationChange.add(orientation);

		// SDL_DISPLAYEVENT_CONNECTED, _DISCONNECTED, _MOVED and _ORIENTATION, the last to SDL_ORIENTATION_PORTRAIT
		var pushed = push(DISPLAY_CONNECTED, 0) && push(DISPLAY_DISCONNECTED, 1) && push(DISPLAY_MOVED, 2) && push(DISPLAY_ORIENTATION, 0, 3);

		haxe.Timer.delay(function()
		{
			Display.onConnect.remove(connect);
			Display.onDisconnect.remove(disconnect);
			Display.onMove.remove(move);
			Application.current.onDisplayOrientationChange.remove(orientation);

			Assert.isTrue(pushed, "SDL's display events could not be pushed");
			// Display 0 is connected only where there is a display to read, unlike on the Linux runners without one.
			// It is a display Lime already has, and the fix of #2550, which stops finding a connected display by the
			// event's index, decides what a connect for one gives, so that fix settles this part
			var connected = System.numDisplays > 0 ? "connect 0|" : "";
			Assert.equals(connected + "disconnect 1|move 2|orientation 0 3", heard.join("|"));
			async.done();
		}, 300);
	}

	private static inline var SDL_DISPLAYEVENT = 0x150;
	private static inline var DISPLAY_ORIENTATION = 1;
	private static inline var DISPLAY_CONNECTED = 2;
	private static inline var DISPLAY_DISCONNECTED = 3;
	private static inline var DISPLAY_MOVED = 4;

	/** Pushes an SDL_DisplayEvent, for the application's loop to take **/
	private static function push(event:Int, display:Int, data:Int = 0):Bool
	{
		return @:privateAccess lime._internal.backend.native.NativeCFFI.lime_application_test_push_event(SDL_DISPLAYEVENT, display, event, data, 0.0, 0.0, 0.0,
			"");
	}

	private static function dispatch(type:Int, display:Int):Void
	{
		// The event as native code fills it in, then the handler it calls
		var backend = @:privateAccess Application.current.__backend;
		var info = @:privateAccess backend.orientationEventInfo;
		info.type = cast type;
		info.orientation = 0;
		info.display = display;
		@:privateAccess backend.handleOrientationEvent();
	}
	#end
}
