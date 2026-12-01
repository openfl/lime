package lime.system;

/**
	What went wrong, as `Geolocation.onError` dispatches it. The values are
	those of the W3C Geolocation API's codes.
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract GeolocationError(Int) from Int to Int
{
	/**
		The user or the system refused the location, or stopped allowing it,
		which ends the watch.
	**/
	public var PERMISSION_DENIED = 1;

	/**
		The device can't tell where it is now, as before its first fix or while
		its location is switched off. The watch goes on, and locations come once
		the device has them. `start` also reports this where the location is not
		supported, and doesn't run.
	**/
	public var POSITION_UNAVAILABLE = 2;
}
