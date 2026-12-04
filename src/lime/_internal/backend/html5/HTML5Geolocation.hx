package lime._internal.backend.html5;

import haxe.Timer;
import js.Browser;
import lime.system.Geolocation;
import lime.system.GeolocationAccuracy;
import lime.system.GeolocationPosition;
import lime.system.PermissionStatus;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.system.Geolocation)
class HTML5Geolocation
{
	private static var permissionQueried:Bool = false;
	private static var permissionRequests:Int = 0;
	private static var permissionState:PermissionStatus = UNDETERMINED;
	// A start made before the user answered, whose watch's first answer is dispatched through onPermission, as each
	// request's is
	private static var startAsked:Bool = false;
	// The watch whose positions are the application's, so those of a watch cleared since are dropped
	private static var watch:Dynamic;
	private static var watchID:Dynamic;

	public static function getPermissionStatus():PermissionStatus
	{
		if (!isSupported()) return DENIED;

		queryPermission();
		return permissionState;
	}

	public static function isSupported():Bool
	{
		var navigator:Dynamic = Browser.navigator;
		return navigator != null && navigator.geolocation != null;
	}

	public static function requestPermission():Void
	{
		if (!isSupported())
		{
			Timer.delay(Geolocation.onPermission.dispatch.bind(PermissionStatus.DENIED), 0);
			return;
		}

		queryPermission();
		permissionRequests++;

		// Browsers only ask when a page reads the location. The timeout counts from when the page is allowed, so an
		// allowed page is answered at once, from the browser's last position or with a timeout, without the device
		// working out where it is
		var navigator:Dynamic = Browser.navigator;
		navigator.geolocation.getCurrentPosition(function(position:Dynamic)
		{
			permissionRequests--;
			permissionState = GRANTED;
			Geolocation.onPermission.dispatch(PermissionStatus.GRANTED);
		}, function(error:Dynamic)
		{
			permissionRequests--;
			// Only an allowed page is told that there is no position
			permissionState = isRefusal(error) ? DENIED : GRANTED;
			Geolocation.onPermission.dispatch(permissionState);
		}, {enableHighAccuracy: false, maximumAge: Math.POSITIVE_INFINITY, timeout: 0});
	}

	public static function start(accuracy:GeolocationAccuracy, interval:Int):Bool
	{
		clearWatch();

		if (!isSupported())
		{
			Geolocation.__dispatchErrorLater(POSITION_UNAVAILABLE, "Geolocation is not supported here");
			return false;
		}

		queryPermission();

		var highAccuracy = switch (accuracy)
		{
			case BEST_FOR_NAVIGATION, BEST, NEAREST_TEN_METERS: true;
			default: false;
		}

		var thisWatch:Dynamic = {};
		watch = thisWatch;
		startAsked = (permissionState == UNDETERMINED);

		// A position as old as the interval may be given, where the browser has one
		var navigator:Dynamic = Browser.navigator;
		watchID = navigator.geolocation.watchPosition(function(position:Dynamic)
		{
			if (watch != thisWatch) return;

			answerWatch(GRANTED);
			Geolocation.__dispatchUpdate(toPosition(position));
		}, function(error:Dynamic)
		{
			if (watch != thisWatch) return;

			var message:String = error != null ? error.message : null;

			if (isRefusal(error))
			{
				answerWatch(DENIED);
				Geolocation.__dispatchError(PERMISSION_DENIED, message);
			}
			else
			{
				// Only an allowed page is told that there is no position
				answerWatch(GRANTED);
				Geolocation.__dispatchError(POSITION_UNAVAILABLE, message);
			}
		}, {enableHighAccuracy: highAccuracy, maximumAge: interval});

		return true;
	}

	public static function stop():Void
	{
		clearWatch();
	}

	// What a watch hears tells whether the page is allowed. The first answer to a start that asked is dispatched, and
	// a change it shows otherwise, as when the user stops allowing it, unless a request is to dispatch it
	private static function answerWatch(status:PermissionStatus):Void
	{
		var changed = (status != permissionState);
		permissionState = status;

		if (startAsked)
		{
			startAsked = false;
			Geolocation.onPermission.dispatch(status);
		}
		else if (changed && permissionRequests == 0)
		{
			Geolocation.onPermission.dispatch(status);
		}
	}

	private static function clearWatch():Void
	{
		// A prompt still open for a watch that is cleared is answered through the Permissions API's change
		startAsked = false;
		watch = null;

		if (watchID != null)
		{
			var navigator:Dynamic = Browser.navigator;
			if (isSupported()) navigator.geolocation.clearWatch(watchID);
			watchID = null;
		}
	}

	// GeolocationPositionError.PERMISSION_DENIED, which insecure pages get too
	private static function isRefusal(error:Dynamic):Bool
	{
		return error != null && error.code == 1;
	}

	private static function number(value:Dynamic):Float
	{
		return value == null ? Math.NaN : value;
	}

	private static function queryPermission():Void
	{
		if (permissionQueried) return;
		permissionQueried = true;

		var navigator:Dynamic = Browser.navigator;
		if (navigator == null || navigator.permissions == null || navigator.permissions.query == null) return;

		try
		{
			var promise:Dynamic = navigator.permissions.query({name: "geolocation"});

			promise.then(function(status:Dynamic)
			{
				if (permissionState == UNDETERMINED) permissionState = toPermissionStatus(status.state);

				status.onchange = function(event)
				{
					// A pending request or watch dispatches the answer itself
					setPermissionState(toPermissionStatus(status.state), permissionRequests == 0 && !startAsked);
				};
			}, function(error) {});
		}
		catch (e:Dynamic)
		{
			// Some browsers throw for a permission name they do not know
		}
	}

	private static function setPermissionState(status:PermissionStatus, dispatch:Bool):Void
	{
		if (status == permissionState) return;

		permissionState = status;

		if (dispatch && status != UNDETERMINED)
		{
			Geolocation.onPermission.dispatch(status);
		}
	}

	private static function toPermissionStatus(state:String):PermissionStatus
	{
		return switch (state)
		{
			case "granted": GRANTED;
			case "denied": DENIED;
			default: UNDETERMINED;
		}
	}

	private static function toPosition(position:Dynamic):GeolocationPosition
	{
		var coords:Dynamic = position.coords;

		return new GeolocationPosition(coords.latitude, coords.longitude, number(coords.altitude), number(coords.accuracy),
			number(coords.altitudeAccuracy), number(coords.speed), number(coords.heading), number(position.timestamp));
	}
}
