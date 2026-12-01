package lime.system;

import haxe.Timer;
import lime.app.Event;

/**
	The device's location, as a latitude and longitude in WGS 84 with its
	accuracy, and the altitude, speed and heading where the device knows them.

	`start` watches the location, and each location the device works out is
	dispatched through `onUpdate`, on the main thread, until `stop`. The first
	may take a while to come, as the device finds where it is. Calling `start`
	again while it runs carries on with the new options.

	Available on Android (`LocationManager`, its GPS and network providers),
	iOS and macOS (CoreLocation) and HTML5 (`navigator.geolocation`, which
	needs a secure context). Windows and Linux report that it is not
	supported, as AIR does on the desktop, and so does Flash.

	The user is asked before an application reads the location.
	`permissionStatus` tells whether they have allowed it, and
	`requestPermission` asks them, with the answer dispatched through
	`onPermission`. `start` asks too where the user has not answered yet, and
	begins once they allow it. A refusal ends the watch with
	`GeolocationError.PERMISSION_DENIED` through `onError`.

	Two things differ from `CameraInput` and `AudioInput`. `running` is `true`
	from `start` until `stop` or a refusal, while the user is still being asked
	too. And `onPermission` and `onError` are never dispatched before the call
	that caused them returns, but on a later update, even where the answer or
	the error is known at once.

	iOS and macOS ask only an application that says why it reads the location,
	and give one that doesn't none, with its permission `DENIED`. Give the
	reason in project.xml with
	`<config:ios location-usage-description="..." />` or
	`<config:mac location-usage-description="..." />`. An iOS application links
	CoreLocation only when it has one, as App Store Connect asks an application
	that links the calls asking for the location to say why it reads it.

	Android needs `<android permission="android.permission.ACCESS_FINE_LOCATION" />`
	for the GPS's accuracy, or
	`<android permission="android.permission.ACCESS_COARSE_LOCATION" />` for
	the network's, and both can be listed. Android 12 and later let the user
	allow an approximate location only, which the network's accuracy then
	gives. Listing any permission replaces Lime's default ones, so list
	`android.permission.INTERNET` and the others the application still needs.

	@see lime.system.GeolocationPosition
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class Geolocation
{
	/**
		Whether the device can report its location. On iOS, this needs
		CoreLocation, which an application links with a
		`location-usage-description`.
	**/
	public static var isSupported(get, never):Bool;

	/**
		Dispatched on the main thread with what went wrong and a message to
		show or log. `PERMISSION_DENIED` ends the watch, and `running` becomes
		`false`. `POSITION_UNAVAILABLE` leaves it running, as the device may find
		its location later, as when its location is switched on again. An error
		`start` finds, as where the location is not supported or was refused,
		is dispatched on a later update, after `start` returns.
	**/
	public static var onError(default, null) = new Event<GeolocationError->String->Void>();

	/**
		Dispatched on the main thread with `GRANTED` when the location is
		allowed and `DENIED` when it is refused: once for each call to
		`requestPermission`, and once more when the user answers a prompt that
		`start` showed, so two calls to `requestPermission` and a `start` made
		before the user answered give three. The answer comes even where
		`stop` was called while the user was asked. On HTML5 it is also
		dispatched when the user changes it in the browser. It is never
		dispatched before the call that caused it returns.
	**/
	public static var onPermission(default, null) = new Event<PermissionStatus->Void>();

	/**
		Dispatched on the main thread with each location the device reports,
		from `start` until `stop`.
	**/
	public static var onUpdate(default, null) = new Event<GeolocationPosition->Void>();

	/**
		Whether the user has allowed the application to read the location. It
		is `DENIED` where the location is not supported, and on iOS and macOS for
		an application without a `location-usage-description`.
	**/
	public static var permissionStatus(get, never):PermissionStatus;

	/**
		Whether the location is watched, from `start` until `stop`, or until it
		is refused. It is `true` while `start` waits for the user to allow it.
	**/
	public static var running(default, null):Bool = false;

	// Counts each start and stop, so an error start leaves for a later update is dropped once another comes
	@:noCompletion private static var __generation:Int = 0;

	/**
		Asks the user to allow the location, if they have not answered yet, and
		dispatches `onPermission` with the answer on a later update. It does not
		watch the location. A browser only asks when a page reads the location,
		so on HTML5 this reads it once.
	**/
	public static function requestPermission():Void
	{
		GeolocationBackend.requestPermission();
	}

	/**
		Watches the location, and dispatches each one the device reports through
		`onUpdate`. Where the user has not answered yet, they are asked first.
		Calling it while running carries on with the new options.

		@param options The accuracy wanted and the time between updates. Without
		them, the best accuracy is asked for, every second.
	**/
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

	/**
		Stops watching the location. Nothing more is dispatched through
		`onUpdate` or `onError` until `start`.
	**/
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
