package lime.system;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class GeolocationPosition
{
	public var altitude(default, null):Float;
	public var heading(default, null):Float;
	public var horizontalAccuracy(default, null):Float;
	public var latitude(default, null):Float;
	public var longitude(default, null):Float;
	public var speed(default, null):Float;
	public var timestamp(default, null):Float;
	public var verticalAccuracy(default, null):Float;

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
