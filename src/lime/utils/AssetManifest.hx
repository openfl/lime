package lime.utils;

import haxe.io.Path;
import haxe.Serializer;
import haxe.Unserializer;
import lime.app.Future;
import lime.utils.Bytes;
#if !macro
import haxe.Json;
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class AssetManifest
{
	public var assets:Array<Dynamic>;
	public var libraryArgs:Array<String>;
	public var libraryType:String;
	public var name:String;
	public var rootPath:String;
	public var version:Int;

	public function new()
	{
		assets = [];
		libraryArgs = [];
		version = 2;
	}

	public static function fromBytes(bytes:Bytes, rootPath:String = null):AssetManifest
	{
		if (bytes != null)
		{
			return parse(bytes.getString(0, bytes.length), rootPath);
		}
		else
		{
			return null;
		}
	}

	public static function fromFile(path:String, rootPath:String = null):AssetManifest
	{
		path = __resolvePath(path);
		rootPath = __resolveRootPath(rootPath, path);

		if (path == null) return null;

		return fromBytes(Bytes.fromFile(path), rootPath);
	}

	public static function loadFromBytes(bytes:Bytes, rootPath:String = null):Future<AssetManifest>
	{
		return Future.withValue(fromBytes(bytes, rootPath));
	}

	public static function loadFromFile(path:String, rootPath:String = null):Future<AssetManifest>
	{
		path = __resolvePath(path);
		rootPath = __resolveRootPath(rootPath, path);

		if (path == null) return null;

		return Bytes.loadFromFile(path).then(function(bytes)
		{
			return Future.withValue(fromBytes(bytes, rootPath));
		});
	}

	public static function parse(data:String, rootPath:String = null):AssetManifest
	{
		if (data == null || data == "") return null;

		#if !macro
		var manifestData:Dynamic;

		try
		{
			manifestData = Json.parse(data);
		}
		catch (e:Dynamic)
		{
			// Not a manifest, as for empty data
			return null;
		}

		if (manifestData == null) return null;

		var manifest = new AssetManifest();

		if (Reflect.hasField(manifestData, "name"))
		{
			manifest.name = manifestData.name;
		}

		if (Reflect.hasField(manifestData, "libraryType"))
		{
			manifest.libraryType = manifestData.libraryType;
		}

		if (Reflect.hasField(manifestData, "libraryArgs"))
		{
			manifest.libraryArgs = manifestData.libraryArgs;
		}

		if (Reflect.hasField(manifestData, "version"))
		{
			manifest.version = manifestData.version;
		}

		if (Reflect.hasField(manifestData, "assets"))
		{
			var assets:Dynamic = manifestData.assets;
			if (Reflect.hasField(manifestData, "version") && manifestData.version <= 2)
			{
				#if lime_asset_access
				// A serialized asset list can name classes and enums, which the unserializer makes by name, so each is
				// asked about as a class a manifest names for its library is (AssetAccessMacro)
				var unserializer = new Unserializer(assets);
				unserializer.setResolver({resolveClass: __resolveClass, resolveEnum: __resolveEnum});
				manifest.assets = unserializer.unserialize();
				#else
				manifest.assets = Unserializer.run(assets);
				#end
			}
			else
			{
				manifest.assets = assets;
			}
		}

		if (Reflect.hasField(manifestData, "rootPath"))
		{
			manifest.rootPath = manifestData.rootPath;
		}

		if (rootPath != null && rootPath != "")
		{
			if (manifest.rootPath == null || manifest.rootPath == "")
			{
				manifest.rootPath = rootPath;
			}
			else if (!__isAbsolutePath(manifest.rootPath))
			{
				manifest.rootPath = rootPath + "/" + manifest.rootPath;
			}
		}

		return manifest;
		#else
		return null;
		#end
	}

	public function serialize():String
	{
		#if !macro
		var manifestData:Dynamic = {};
		manifestData.version = version;
		manifestData.libraryType = libraryType;
		manifestData.libraryArgs = libraryArgs;
		manifestData.name = name;
		manifestData.assets = Serializer.run(assets);
		manifestData.rootPath = rootPath;

		return Json.stringify(manifestData);
		#else
		return null;
		#end
	}

	// A path that a root path shouldn't be put in front of: one from the root of
	// the file system or a drive, a network share or a URL
	#if (lime_asset_access && !macro)
	@:noCompletion private static function __resolveClass(name:String):Class<Dynamic>
	{
		var refusal = @:privateAccess AssetLibrary.__classRefusal(name);
		if (refusal != null) throw refusal;

		return Type.resolveClass(name);
	}

	@:noCompletion private static function __resolveEnum(name:String):Enum<Dynamic>
	{
		var refusal = @:privateAccess AssetLibrary.__classRefusal(name);
		if (refusal != null) throw refusal;

		return Type.resolveEnum(name);
	}
	#end

	@:noCompletion @:allow(lime.utils) private static function __isAbsolutePath(path:String):Bool
	{
		if (path == null || path == "") return false;
		if (Path.isAbsolute(path)) return true;

		var schemeEnd = path.indexOf("://");
		return schemeEnd > 0 && ~/^[A-Za-z][A-Za-z0-9+.-]*$/.match(path.substr(0, schemeEnd));
	}

	private static function __resolvePath(path:String):String
	{
		if (path == null) return null;

		var queryIndex = path.indexOf("?");
		var basePath;

		if (queryIndex > -1)
		{
			basePath = path.substr(0, queryIndex);
		}
		else
		{
			basePath = path;
		}

		basePath = StringTools.replace(basePath, "\\", "/");

		while (StringTools.endsWith(basePath, "/"))
		{
			basePath = basePath.substr(0, basePath.length - 1);
		}

		if (StringTools.endsWith(basePath, ".bundle"))
		{
			if (queryIndex > -1)
			{
				return basePath + "/library.json" + path.substr(queryIndex);
			}
			else
			{
				return basePath + "/library.json";
			}
		}
		else
		{
			return path;
		}
	}

	private static function __resolveRootPath(rootPath:String, path:String):String
	{
		if (rootPath != null) return rootPath;

		var queryIndex = path.indexOf("?");

		if (queryIndex > -1)
		{
			rootPath = path.substr(0, queryIndex);
		}
		else
		{
			rootPath = path;
		}

		rootPath = StringTools.replace(rootPath, "\\", "/");

		while (StringTools.endsWith(rootPath, "/"))
		{
			if (rootPath == "/") return rootPath;
			rootPath = rootPath.substr(0, rootPath.length - 1);
		}

		if (StringTools.endsWith(rootPath, ".bundle"))
		{
			return rootPath;
		}
		else
		{
			return Path.directory(rootPath);
		}

		return rootPath;
	}
}
