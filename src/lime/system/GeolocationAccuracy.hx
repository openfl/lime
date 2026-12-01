package lime.system;

/**
	How accurate the locations from `Geolocation` should be, from the finest
	to the coarsest, as `GeolocationOptions.accuracy` asks for them.

	iOS and macOS take each as CoreLocation's accuracy of the same name. Android
	uses the GPS for `NEAREST_TEN_METERS` and finer, which needs
	`ACCESS_FINE_LOCATION`, with the network's location until the GPS has a
	fix, and the network for the coarser ones. Browsers ask for high accuracy
	for `NEAREST_TEN_METERS` and finer.
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract GeolocationAccuracy(Int) from Int to Int
{
	/**
		The best the device can give, with more of its sensors, for navigation
		while the device is plugged in.
	**/
	public var BEST_FOR_NAVIGATION = 0;

	/**
		The best the device can give.
	**/
	public var BEST = 1;

	/**
		Within ten meters.
	**/
	public var NEAREST_TEN_METERS = 2;

	/**
		Within a hundred meters.
	**/
	public var HUNDRED_METERS = 3;

	/**
		Within a kilometer.
	**/
	public var KILOMETER = 4;

	/**
		Within three kilometers.
	**/
	public var THREE_KILOMETERS = 5;
}
