package lime._internal.backend.native;

import haxe.Timer;
import lime.system.Geolocation;
import lime.system.GeolocationAccuracy;
import lime.system.GeolocationPosition;
import lime.system.PermissionStatus;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.system.Geolocation)
@:access(lime._internal.backend.native.NativeCFFI)
class NativeGeolocation
{
	private static inline var PERMISSION_POLL_MS = 100;

	private static var permissionRequests:Int = 0;
	private static var permissionTimer:Timer;
	// A prompt that start showed, whose answer is dispatched through onPermission too
	private static var startAsked:Bool = false;
	// What start asked for while the user had not answered, which begins once they allow it
	private static var waiting:Bool = false;
	private static var waitingAccuracy:GeolocationAccuracy = BEST;
	private static var waitingInterval:Int = 0;

	// For the unit tests, where no system asks a user: the status the system would report (0 undetermined, 1 granted,
	// 2 denied), and what begins the watch once it is allowed. While the second is set, the platform is stood in for,
	// and the location is supported
	@:noCompletion private static var __testPermissionStatus:Null<Int> = null;
	@:noCompletion private static var __testBegin:GeolocationAccuracy->Int->Bool = null;

	public static function getPermissionStatus():PermissionStatus
	{
		if (__testPermissionStatus != null) return toPermissionStatus(__testPermissionStatus);

		#if (lime_cffi && !macro)
		return toPermissionStatus(NativeCFFI.lime_geolocation_get_permission_status());
		#else
		return DENIED;
		#end
	}

	public static function isSupported():Bool
	{
		if (__testBegin != null) return true;

		#if (lime_cffi && !macro)
		return NativeCFFI.lime_geolocation_is_supported();
		#else
		return false;
		#end
	}

	public static function requestPermission():Void
	{
		permissionRequests++;
		ask();
	}

	public static function start(accuracy:GeolocationAccuracy, interval:Int):Bool
	{
		waiting = false;

		if (!isSupported())
		{
			stop();
			Geolocation.__dispatchErrorLater(POSITION_UNAVAILABLE, "Geolocation is not supported on this platform");
			return false;
		}

		switch (getPermissionStatus())
		{
			case GRANTED:
				return begin(accuracy, interval);

			case DENIED:
				stop();
				Geolocation.__dispatchErrorLater(PERMISSION_DENIED, null);
				return false;

			default:
				// The user is asked first, as a browser asks when a page watches the location
				waiting = true;
				waitingAccuracy = accuracy;
				waitingInterval = interval;
				startAsked = true;
				ask();
				return true;
		}
	}

	public static function stop():Void
	{
		waiting = false;

		#if (lime_cffi && !macro)
		NativeCFFI.lime_geolocation_stop();
		#end
	}

	public static function handleError(code:Int):Void
	{
		Geolocation.__dispatchError(code, null);
	}

	public static function handleUpdate(position:GeolocationPosition):Void
	{
		Geolocation.__dispatchUpdate(position);
	}

	private static function ask():Void
	{
		#if (lime_cffi && !macro)
		if (__testPermissionStatus == null && getPermissionStatus() == UNDETERMINED) NativeCFFI.lime_geolocation_request_permission();
		#end

		// The answer comes on another thread or activity, so it is polled here and dispatched on the main thread,
		// never before the call that asked returns
		if (permissionTimer == null)
		{
			permissionTimer = new Timer(PERMISSION_POLL_MS);
			permissionTimer.run = poll;
		}
	}

	private static function begin(accuracy:GeolocationAccuracy, interval:Int):Bool
	{
		if (__testBegin != null)
		{
			if (__testBegin(accuracy, interval)) return true;
		}
		#if (lime_cffi && !macro)
		else if (NativeCFFI.lime_geolocation_start(accuracy, interval)) return true;
		#end

		Geolocation.__dispatchErrorLater(POSITION_UNAVAILABLE, null);
		return false;
	}

	private static function poll():Void
	{
		var status = getPermissionStatus();
		if (status == UNDETERMINED) return;

		permissionTimer.stop();
		permissionTimer = null;

		// One for each request, and one for the prompt start showed
		var answers = permissionRequests + (startAsked ? 1 : 0);
		permissionRequests = 0;
		startAsked = false;

		for (i in 0...answers)
		{
			Geolocation.onPermission.dispatch(status);
		}

		// A listener above may have stopped or started again
		if (!waiting || !Geolocation.running) return;
		waiting = false;

		if (status == GRANTED)
		{
			if (!begin(waitingAccuracy, waitingInterval)) Geolocation.running = false;
		}
		else
		{
			Geolocation.__dispatchError(PERMISSION_DENIED, null);
		}
	}

	// 0 is undetermined, 1 granted and 2 denied
	private static function toPermissionStatus(value:Int):PermissionStatus
	{
		return switch (value)
		{
			case 1: GRANTED;
			case 2: DENIED;
			default: UNDETERMINED;
		}
	}
}
