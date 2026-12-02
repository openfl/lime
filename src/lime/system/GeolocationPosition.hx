package lime.system;

/**
	A location the device reported, from `Geolocation.onUpdate`. A value the
	device doesn't know, as the altitude of a location from the network, is
	`NaN`.

	@see lime.system.Geolocation
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class GeolocationPosition
{
	/**
		The height in meters: above sea level on iOS and macOS, and above the
		WGS 84 ellipsoid on Android and in browsers. `NaN` when not known.
	**/
	public var altitude(default, null):Float;

	/**
		The direction the device is moving in, in degrees clockwise from true
		north, from 0 up to 360. `NaN` when not known, as when it is not moving.
	**/
	public var heading(default, null):Float;

	/**
		The radius in meters of the circle around `latitude` and `longitude` that
		the device's true location is likely to be in.
	**/
	public var horizontalAccuracy(default, null):Float;

	/**
		The latitude in degrees, from -90 at the South Pole to 90 at the North
		Pole.
	**/
	public var latitude(default, null):Float;

	/**
		The longitude in degrees, from -180 to 180, east of the prime meridian
		being positive.
	**/
	public var longitude(default, null):Float;

	/**
		How fast the device is moving, in meters a second. `NaN` when not known.
	**/
	public var speed(default, null):Float;

	/**
		When the device worked out the location, in milliseconds since midnight
		on 1 January 1970, UTC, as `Date.getTime()` gives. A location the device
		had kept can be older than the update that carries it.
	**/
	public var timestamp(default, null):Float;

	/**
		How far in meters the true `altitude` is likely to be from it. `NaN` when
		the altitude is not known.
	**/
	public var verticalAccuracy(default, null):Float;

	/**
		Creates a new `GeolocationPosition` instance.
	**/
	public function new(latitude:Float, longitude:Float, altitude:Float, horizontalAccuracy:Float, verticalAccuracy:Float, speed:Float, heading:Float,
			timestamp:Float)
	{
		this.latitude = latitude;
		this.longitude = longitude;
		this.altitude = altitude;
		this.horizontalAccuracy = horizontalAccuracy;
		this.verticalAccuracy = verticalAccuracy;
		this.speed = speed;
		this.heading = heading;
		this.timestamp = timestamp;
	}
}
