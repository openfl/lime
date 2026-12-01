package lime.system;

// The W3C Geolocation API's codes
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract GeolocationError(Int) from Int to Int
{
	public var PERMISSION_DENIED = 1;
	public var POSITION_UNAVAILABLE = 2;
}
