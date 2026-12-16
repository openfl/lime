package utils;

/**
	The class the tests' project names with `lime_asset_access`. It lets every
	asset library of every other test read as it did, and `AssetAccessTest`
	tells it what to refuse and reads what it was asked.
**/
class AssetAccessGate
{
	/**
		What `check` was asked while a test listened, each as `kind value`, in
		the order it was asked.
	**/
	public static var asked:Array<String> = [];

	/**
		Gives the error for what a test refuses, or `null` for what it lets
		through. While this is `null`, everything is let through and nothing
		is kept.
	**/
	public static var refuse:String->String->String = null;

	public static function check(kind:String, value:String):String
	{
		if (refuse == null) return null;

		asked.push(kind + " " + value);
		return refuse(kind, value);
	}
}
