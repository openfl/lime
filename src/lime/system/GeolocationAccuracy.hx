package lime.system;

#if (haxe_ver >= 4.0) enum #else @:enum #end abstract GeolocationAccuracy(Int) from Int to Int
{
	public var BEST_FOR_NAVIGATION = 0;
	public var BEST = 1;
	public var NEAREST_TEN_METERS = 2;
	public var HUNDRED_METERS = 3;
	public var KILOMETER = 4;
	public var THREE_KILOMETERS = 5;
}
