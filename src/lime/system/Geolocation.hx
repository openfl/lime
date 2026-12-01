package lime.system;

import haxe.Timer;
import lime.app.Event;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class Geolocation
{
	public static var isSupported(get, never):Bool;
	public static var onError(default, null) = new Event<GeolocationError->String->Void>();
	public static var onPermission(default, null) = new Event<PermissionStatus->Void>();
	public static var onUpdate(default, null) = new Event<GeolocationPosition->Void>();
	public static var permissionStatus(get, never):PermissionStatus;
	public static var running(default, null):Bool = false;

	// Counts each start and stop, so an error start leaves for a later update is dropped once another comes
	@:noCompletion private static var __generation:Int = 0;

	public static function requestPermission():Void
	{
		GeolocationBackend.requestPermission();
	}

	public static function start(options:GeolocationOptions = null):Void
	{
		var accuracy:Null<GeolocationAccuracy> = options != null ? options.accuracy : null;
		var interval:Null<Int> = options != null ? options.interval : null;
		if (accuracy == null) accuracy = BEST;
		if (interval == null || interval < 0) interval = 1000;

		__generation++;

		// A backend that can't start leaves its error for a later update
		running = GeolocationBackend.start(accuracy, interval);
	}

	public static function stop():Void
	{
		__generation++;
		running = false;
		GeolocationBackend.stop();
	}

	// What the backends report. A refusal ends the watch, and an unavailable location leaves it to carry on
	@:noCompletion private static function __dispatchError(error:GeolocationError, message:String):Void
	{
		if (!running) return;

		if (error == PERMISSION_DENIED)
		{
			__generation++;
			running = false;
			GeolocationBackend.stop();
		}

		onError.dispatch(error, message != null && message != "" ? message : __defaultMessage(error));
	}

	// For what start finds before it returns, which the application hears on a later update, as it hears the rest
	@:noCompletion private static function __dispatchErrorLater(error:GeolocationError, message:String):Void
	{
		var generation = __generation;

		Timer.delay(function()
		{
			if (generation != __generation) return;
			onError.dispatch(error, message != null && message != "" ? message : __defaultMessage(error));
		}, 0);
	}

	@:noCompletion private static function __dispatchUpdate(position:GeolocationPosition):Void
	{
		if (running) onUpdate.dispatch(position);
	}

	@:noCompletion private static function __defaultMessage(error:GeolocationError):String
	{
		return error == PERMISSION_DENIED ? "The location was refused" : "The location is not available";
	}

	// Get & Set Methods
	@:noCompletion private static function get_isSupported():Bool
	{
		return GeolocationBackend.isSupported();
	}

	@:noCompletion private static function get_permissionStatus():PermissionStatus
	{
		return GeolocationBackend.getPermissionStatus();
	}
}

#if (js && html5)
@:noCompletion private typedef GeolocationBackend = lime._internal.backend.html5.HTML5Geolocation;
#else
@:noCompletion private typedef GeolocationBackend = lime._internal.backend.native.NativeGeolocation;
#end
