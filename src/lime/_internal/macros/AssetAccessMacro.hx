package lime._internal.macros;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;
#end

/**
	Binds the `lime_asset_access` define to the class it names.

	An application built with `-D lime_asset_access=my.pack.AssetAccess` decides what its asset libraries may
	reach. `AssetLibrary` and `PackedAssetLibrary` give that class's `check` each path they are about to read, and
	each class a manifest names: one for its library, one for an asset, and any class or enum in the serialized
	asset list of a manifest of version 2 or earlier. A class a library holds for an asset is asked about again
	where an object of it is made, however it came to be held.

	```haxe
	class AssetAccess
	{
		public static function check(kind:String, value:String):String
		{
			// kind is "file", "address" or "class", and value the path, the URL or the class's name
			return null; // or the text of an error
		}
	}
	```

	`null` lets the library go on. Any other text is an error: a call that gets an asset throws it, and a call
	that loads one ends its `Future` in it, and nothing is read, requested or made. An `"address"` is what a
	request sends to the network, an `http` or `https` URL, and every other path is a `"file"`, which a native
	target reads from disk and HTML5 requests relative to the page.

	The class is named when the application is compiled and is asked where a library acts, not where it is
	made, so its answer holds however a library came by a path or a manifest. Without the define, nothing is
	asked and no call is added.
**/
class AssetAccessMacro
{
	public static macro function check(kind:ExprOf<String>, value:ExprOf<String>):ExprOf<String>
	{
		var name = Context.definedValue("lime_asset_access");

		if (name == null || !~/^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*$/.match(name))
		{
			Context.error("lime_asset_access must name a class, as in -D lime_asset_access=my.pack.AssetAccess", Context.currentPos());
		}

		try
		{
			Context.getType(name);
		}
		catch (error:Dynamic)
		{
			Context.error("lime_asset_access names " + name + ", which is not a type of this application", Context.currentPos());
		}

		var check = Context.parse(name + ".check", Context.currentPos());

		return macro($check($kind, $value) : String);
	}
}
