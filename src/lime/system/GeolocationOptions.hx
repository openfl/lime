package lime.system;

/**
	What `Geolocation.start` asks the device for.
**/
typedef GeolocationOptions =
{
	/**
		How accurate the locations should be, `BEST` by default. A finer
		accuracy uses more power, and a device gives what it can.
	**/
	@:optional var accuracy:GeolocationAccuracy;

	/**
		The time between updates asked for, in milliseconds, 1000 by default.
		It is a hint, to save power, and updates may come more or less often.
		Android asks for updates no more often than this. iOS and macOS report as
		the location changes, and browsers give a location as old as this where
		they have one.
	**/
	@:optional var interval:Int;
}
