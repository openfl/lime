package lime.utils;

import haxe.CallStack;
import haxe.Unserializer;
import lime.app.Application;
import lime.app.Event;
import lime.app.Promise;
import lime.app.Future;
import lime.media.AudioBuffer;
import lime.graphics.Image;
import lime.text.Font;
import lime.utils.Bytes;
import lime.utils.Log;
#if !macro
import haxe.Json;
#end

@:access(lime.media.AudioBuffer)
/**
 * <p>The Assets class provides a cross-platform interface to access
 * embedded images, fonts, sounds and other resource files.</p>
 *
 * <p>The contents are populated automatically when an application
 * is compiled using the Lime command-line tools, based on the
 * contents of the project file.</p>
 *
 * <p>For most platforms, the assets are included in the same directory
 * or package as the application, and the paths are handled
 * automatically. For web content, the assets are preloaded before
 * the start of the rest of the application.</p>
 */
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.utils.AssetLibrary)
class Assets
{
	public static var cache:AssetCache = new AssetCache();
	public static var onChange = new Event<Void->Void>();

	private static var bundlePaths = new Map<String, String>();
	private static var libraries(default, null) = new Map<String, AssetLibrary>();
	private static var libraryPaths = new Map<String, String>();

	public static function exists(id:String, type:AssetType = null):Bool
	{
		#if (tools && !display)
		if (type == null)
		{
			type = BINARY;
		}

		var symbol = new LibrarySymbol(id);

		if (symbol.library != null)
		{
			return symbol.exists(type);
		}
		#end

		return false;
	}

	/**
	 * Gets an instance of a cached or embedded asset
	 * @usage		var sound = Assets.getAsset("sound.wav", SOUND);
	 * @param	id		The ID or asset path for the asset
	 * @return		An Asset object, or null.
	 */
	public static function getAsset(id:String, type:AssetType, useCache:Bool):Dynamic
	{
		#if (tools && !display)
		if (useCache && cache.enabled)
		{
			switch (type)
			{
				case BINARY:
					var bytes = cache.bytes.get(id);

					if (bytes != null)
					{
						return bytes;
					}

				case TEXT:
					var text = cache.text.get(id);

					if (text != null)
					{
						return text;
					}

				case FONT:
					var font = cache.font.get(id);

					if (font != null)
					{
						return font;
					}

				case IMAGE:
					var image = cache.image.get(id);

					if (isValidImage(image))
					{
						return image;
					}

				case MUSIC, SOUND:
					var audio = cache.audio.get(id);

					if (isValidAudio(audio))
					{
						return audio;
					}

				case TEMPLATE:
					throw "Not sure how to get template: " + id;

				default:
					return null;
			}
		}

		var symbol = new LibrarySymbol(id);

		if (symbol.library != null)
		{
			if (symbol.exists(type))
			{
				if (symbol.isLocal(type))
				{
					var asset = symbol.library.getAsset(symbol.symbolName, type);

					if (asset == null)
					{
						Log.error(type + " asset \"" + id + "\" exists, but failed to load");
						return null;
					}

					if (useCache && cache.enabled)
					{
						cache.set(id, type, asset);
					}

					return asset;
				}
				else
				{
					Log.error(type + " asset \"" + id + "\" exists, but only asynchronously");
				}
			}
			else
			{
				Log.error("There is no " + type + " asset with an ID of \"" + id + "\"");
			}
		}
		else
		{
			Log.error(__libraryNotFound(symbol.libraryName));
		}
		#end

		return null;
	}

	/**
	 * Gets an instance of an embedded sound
	 * @usage		var sound = Assets.getAudioBuffer ("sound.wav");
	 * @param	id		The ID or asset path for the sound
	 * @return		A new Sound object
	 */
	public static function getAudioBuffer(id:String, useCache:Bool = true):AudioBuffer
	{
		return cast getAsset(id, SOUND, useCache);
	}

	/**
	 * Gets a sound that is decoded as it plays, rather than all at once
	 * @usage		var music = Assets.getAudioBufferStream ("music.ogg");
	 * @param	id		The ID or asset path for the sound
	 * @param	useCache	Whether a sound already in the cache can be given instead. A sound
	 * 	given decoded plays as it would streamed. Streamed sounds are not cached themselves,
	 * 	as getAudioBuffer would then give one with no data.
	 * @return		An AudioBuffer for an AudioSource to stream
	 */
	public static function getAudioBufferStream(id:String, useCache:Bool = true):AudioBuffer
	{
		#if (tools && !display && !macro)
		var type:AssetType = SOUND;

		if (useCache && cache.enabled)
		{
			var audio = cache.audio.get(id);

			if (isValidAudio(audio))
			{
				return audio;
			}
		}

		var symbol = new LibrarySymbol(id);

		if (symbol.library != null)
		{
			if (symbol.exists(type))
			{
				if (symbol.isLocal(type))
				{
					return symbol.library.getAudioBufferStream(symbol.symbolName);
				}
				else
				{
					Log.error(type + " asset \"" + id + "\" exists, but only asynchronously");
				}
			}
			else
			{
				Log.error("There is no " + type + " asset with an ID of \"" + id + "\"");
			}
		}
		else
		{
			Log.error(__libraryNotFound(symbol.libraryName));
		}
		#end

		return null;
	}

	/**
	 * Gets an instance of an embedded binary asset
	 * @usage		var bytes = Assets.getBytes("file.zip");
	 * @param	id		The ID or asset path for the file
	 * @param	useCache	(Optional) Whether to give the bytes from the cache, and keep them
	 * 	there once read (Default: false). Cached bytes are shared, so a change to them is seen
	 * 	wherever they are given from the cache.
	 * @return		A new Bytes object
	 */
	public static function getBytes(id:String, useCache:Bool = false):Bytes
	{
		return cast getAsset(id, BINARY, useCache);
	}

	/**
	 * Gets an instance of an embedded font
	 * @usage		var fontName = Assets.getFont("font.ttf").fontName;
	 * @param	id		The ID or asset path for the font
	 * @return		A new Font object
	 */
	public static function getFont(id:String, useCache:Bool = true):Font
	{
		return getAsset(id, FONT, useCache);
	}

	/**
	 * Gets an instance of an embedded bitmap.
	 *
	 * _Note:_ This method may behave differently, depending on the target
	 * platform. On targets that can quickly create a new image synchronously,
	 * every call to `Assets.getImage()` with the same ID will return a new
	 * `Image` instance. However, on other targets where creating images
	 * synchronously is unacceptably slow, or where images may not be created
	 * synchronously and must be created asynchronously, every call to
	 * `Assets.getImage()` with the same ID may return a single, shared `Image`
	 * instance.
	 *
	 * With that in mind, modifying or disposing the contents of the `Image`
	 * returned by `Assets.getImage()` may affect the results of future calls to
	 * Assets.getImage()` on some targets. To access an `Image` instance that
	 * may be modified without affecting future calls to `Assets.getImage()`,
	 * call the `Image` instance's `clone()` method to manually create a copy.
	 *
	 * @usage		var bitmap = new Bitmap(Assets.getBitmapData("image.jpg"));
	 * @param	id		The ID or asset path for the bitmap
	 * @param	useCache		(Optional) Whether to use BitmapData from the cache(Default: true)
	 * @return		A new BitmapData object
	 */
	public static function getImage(id:String, useCache:Bool = true):Image
	{
		return getAsset(id, IMAGE, useCache);
	}

	public static function getLibrary(name:String):AssetLibrary
	{
		if (name == null || name == "")
		{
			name = "default";
		}

		return libraries.get(name);
	}

	/**
	 * Gets the file path (if available) for an asset
	 * @usage		var path = Assets.getPath("image.jpg");
	 * @param	id		The ID or asset path for the asset
	 * @return		The path to the asset (or null)
	 */
	public static function getPath(id:String):String
	{
		#if (tools && !display)
		var symbol = new LibrarySymbol(id);

		if (symbol.library != null)
		{
			if (symbol.exists())
			{
				return symbol.library.getPath(symbol.symbolName);
			}
			else
			{
				Log.error("There is no asset with an ID of \"" + id + "\"");
			}
		}
		else
		{
			Log.error(__libraryNotFound(symbol.libraryName));
		}
		#end

		return null;
	}

	/**
	 * Gets an instance of an embedded text asset
	 * @usage		var text = Assets.getText("text.txt");
	 * @param	id		The ID or asset path for the file
	 * @param	useCache	(Optional) Whether to give the text from the cache, and keep it there
	 * 	once read (Default: false)
	 * @return		A new String object
	 */
	public static function getText(id:String, useCache:Bool = false):String
	{
		return getAsset(id, TEXT, useCache);
	}

	public static function hasLibrary(name:String):Bool
	{
		if (name == null || name == "")
		{
			name = "default";
		}

		return libraries.exists(name);
	}

	public static function isLocal(id:String, type:AssetType = null, useCache:Bool = true):Bool
	{
		#if (tools && !display)
		if (useCache && cache.enabled)
		{
			if (cache.exists(id, type)) return true;
		}

		var symbol = new LibrarySymbol(id);
		return symbol.library != null && symbol.isLocal(type);
		#else
		return false;
		#end
	}

	private static function isValidAudio(buffer:AudioBuffer):Bool
	{
		return (buffer != null && !buffer.__isDisposed);
	}

	private static function isValidImage(image:Image):Bool
	{
		// TODO: Check disposed

		return (image != null && image.buffer != null);
	}

	/**
		The IDs of every asset of `type` in the registered libraries, or of every asset when `type`
		is `null`. Those of libraries other than the default are given as `"library:id"`, so each
		can be passed to `exists()` and the getters.
	**/
	public static function list(type:AssetType = null):Array<String>
	{
		var items = [];

		for (name in libraries.keys())
		{
			var libraryItems = libraries.get(name).list(type);

			if (libraryItems != null)
			{
				if (name != "default")
				{
					libraryItems = [for (id in libraryItems) name + ":" + id];
				}

				items = items.concat(libraryItems);
			}
		}

		return items;
	}

	public static function loadAsset(id:String, type:AssetType, useCache:Bool):Future<Dynamic>
	{
		#if (tools && !display)
		if (useCache && cache.enabled)
		{
			switch (type)
			{
				case BINARY:
					var bytes = cache.bytes.get(id);

					if (bytes != null)
					{
						return Future.withValue(bytes);
					}

				case TEXT:
					var text = cache.text.get(id);

					if (text != null)
					{
						return Future.withValue(text);
					}

				case FONT:
					var font = cache.font.get(id);

					if (font != null)
					{
						return Future.withValue(font);
					}

				case IMAGE:
					var image = cache.image.get(id);

					if (isValidImage(image))
					{
						return Future.withValue(image);
					}

				case MUSIC, SOUND:
					var audio = cache.audio.get(id);

					if (isValidAudio(audio))
					{
						return Future.withValue(audio);
					}

				case TEMPLATE:
					throw "Not sure how to get template: " + id;

				default:
					return null;
			}
		}

		var symbol = new LibrarySymbol(id);

		if (symbol.library != null)
		{
			if (symbol.exists(type))
			{
				var library = symbol.library;
				var libraryName = symbol.libraryName;
				var future = library.loadAsset(symbol.symbolName, type);

				if (useCache && cache.enabled)
				{
					// As in getAsset(), an asset that loads as null is not kept. Nor is one that finishes
					// once the cache is disabled, or once its library is unloaded or replaced, which
					// cleared what the cache had for it
					future.onComplete(function(asset)
					{
						if (asset != null && cache.enabled && getLibrary(libraryName) == library) cache.set(id, type, asset);
					});
				}

				return future;
			}
			else
			{
				return Future.withError("There is no " + type + " asset with an ID of \"" + id + "\"");
			}
		}
		else
		{
			return Future.withError(__libraryNotFound(symbol.libraryName));
		}
		#else
		return null;
		#end
	}

	public static function loadAudioBuffer(id:String, useCache:Bool = true):Future<AudioBuffer>
	{
		return cast loadAsset(id, SOUND, useCache);
	}

	/**
	 * Loads a sound that is decoded as it plays, rather than all at once
	 * @param	id		The ID or asset path for the sound
	 * @param	useCache	Whether a sound already in the cache can be given instead. Streamed
	 * 	sounds are not cached themselves.
	 * @return		A Future for an AudioBuffer for an AudioSource to stream
	 */
	public static function loadAudioBufferStream(id:String, useCache:Bool = true):Future<AudioBuffer>
	{
		#if (tools && !display && !macro)
		var type:AssetType = SOUND;

		if (useCache && cache.enabled)
		{
			var audio = cache.audio.get(id);

			if (isValidAudio(audio))
			{
				return Future.withValue(audio);
			}
		}

		var symbol = new LibrarySymbol(id);

		if (symbol.library != null)
		{
			if (symbol.exists(type))
			{
				return symbol.library.loadAudioBufferStream(symbol.symbolName);
			}
			else
			{
				return cast Future.withError("There is no " + type + " asset with an ID of \"" + id + "\"");
			}
		}
		else
		{
			return cast Future.withError(__libraryNotFound(symbol.libraryName));
		}
		#else
		return null;
		#end
	}

	/**
	 * Loads an embedded binary asset
	 * @param	id		The ID or asset path for the file
	 * @param	useCache	(Optional) Whether to give the bytes from the cache, and keep them
	 * 	there once loaded (Default: false). Cached bytes are shared, so a change to them is seen
	 * 	wherever they are given from the cache.
	 * @return		A Future for a Bytes object
	 */
	public static function loadBytes(id:String, useCache:Bool = false):Future<Bytes>
	{
		return cast loadAsset(id, BINARY, useCache);
	}

	public static function loadFont(id:String, useCache:Bool = true):Future<Font>
	{
		return cast loadAsset(id, FONT, useCache);
	}

	public static function loadImage(id:String, useCache:Bool = true):Future<Image>
	{
		return cast loadAsset(id, IMAGE, useCache);
	}

	public static function loadLibrary(id:String):Future<AssetLibrary>
	{
		var promise = new Promise<AssetLibrary>();

		#if (tools && !display && !macro)
		var library = getLibrary(id);

		if (library != null)
		{
			return library.load();
		}

		var path = id;
		var rootPath = null;

		if (bundlePaths.exists(id))
		{
			AssetBundle.loadFromFile(bundlePaths.get(id)).onComplete(function(bundle)
			{
				if (bundle == null)
				{
					promise.error("Cannot load bundle for library \"" + id + "\"");
					return;
				}

				#if lime_asset_access
				// A class the bundle's manifest names is asked about first, so that a refusal fails this load, where
				// fromBundle() throws it
				var refusal = @:privateAccess AssetLibrary.__bundleRefusal(bundle);

				if (refusal != null)
				{
					promise.error(refusal);
					return;
				}
				#end

				var library = AssetLibrary.fromBundle(bundle);

				if (library == null)
				{
					promise.error("Cannot open library \"" + id + "\"");
				}
				else
				{
					libraries.set(id, library);
					library.onChange.add(library_onChange);
					promise.completeWith(library.load());
				}
			}).onError(function(error)
			{
					promise.error("Unable to load asset library \"" + id + "\" from bundle \"" + bundlePaths.get(id) + "\": " + Std.string(error) + ". Verify that the bundle exists and is readable.");
			});
		}
		else
		{
			if (libraryPaths.exists(id))
			{
				path = libraryPaths[id];
				rootPath = @:privateAccess AssetManifest.__resolveRootPath(null, path);
			}
			else
			{
				rootPath = @:privateAccess AssetManifest.__resolveRootPath(null, path);

				if (StringTools.endsWith(path, ".bundle"))
				{
					path += "/library.json";
				}

				path = __cacheBreak(path);
			}

			AssetManifest.loadFromFile(path, rootPath).onComplete(function(manifest)
			{
				if (manifest == null)
				{
					promise.error("Cannot parse asset manifest \"" + path + "\" for library \"" + id + "\": it is empty or isn't a manifest");
					return;
				}

				#if lime_asset_access
				// As for a bundle above, where fromManifest() throws it
				var refusal = @:privateAccess AssetLibrary.__manifestRefusal(manifest);

				if (refusal != null)
				{
					promise.error(refusal);
					return;
				}
				#end

				var library = AssetLibrary.fromManifest(manifest);

				if (library == null)
				{
					promise.error("Cannot open library \"" + id + "\"");
				}
				else
				{
					libraries.set(id, library);
					library.onChange.add(library_onChange);
					promise.completeWith(library.load());
				}
			}).onError(function(error)
			{
					promise.error("Unable to load asset library \"" + id + "\" from manifest \"" + path + "\" (root \"" + rootPath + "\"): " + Std.string(error) + ". Verify that the manifest and its packaged assets exist relative to this path.");
			});
		}
		#end

		return promise.future;
	}

	/**
	 * Loads an embedded text asset
	 * @param	id		The ID or asset path for the file
	 * @param	useCache	(Optional) Whether to give the text from the cache, and keep it there
	 * 	once loaded (Default: false)
	 * @return		A Future for a String
	 */
	public static function loadText(id:String, useCache:Bool = false):Future<String>
	{
		return cast loadAsset(id, TEXT, useCache);
	}

	public static function registerLibrary(name:String, library:AssetLibrary):Void
	{
		if (name == null || name == "")
		{
			name = "default";
		}

		if (libraries.exists(name))
		{
			if (libraries.get(name) == library)
			{
				return;
			}
			else
			{
				unloadLibrary(name);
			}
		}

		if (library != null)
		{
			library.onChange.add(library_onChange);
		}

		libraries.set(name, library);
	}

	public static function unloadLibrary(name:String):Void
	{
		removeLibrary(name, true);
	}

	public static function removeLibrary(name:String, unload:Bool = true):Void
	{
		#if (tools && !display)
		if (name == null || name == "")
		{
			name = "default";
		}

		var library = libraries.get(name);

		if (library != null)
		{
			cache.clear(name + ":");

			if (name == "default")
			{
				// The default library's assets are cached by their bare IDs
				for (id in library.list(null))
				{
					cache.audio.remove(id);
					cache.bytes.remove(id);
					cache.font.remove(id);
					cache.image.remove(id);
					cache.text.remove(id);
				}
			}

			library.onChange.remove(library_onChange);
			if (unload)
			{
				library.unload();
			}
		}

		libraries.remove(name);
		#end
	}

	/**
		Adds the version that makes a browser load `path` again once it changes: the
		asset's own `version`, which the manifest gives from its content, or the build's,
		which changes with every build unless `lime-assets-version` sets it.
	**/
	@:noCompletion private static function __cacheBreak(path:String, version:String = null):String
	{
		#if web
		#if (!lime_assets_version && !lime_disable_assets_version)
		if (version != null && version != "") return __addVersion(path, version);
		#end

		if (cache.version > 0) return __addVersion(path, Std.string(cache.version));
		#end

		return path;
	}

	@:noCompletion private static function __addVersion(path:String, version:String):String
	{
		return path + (path.indexOf("?") > -1 ? "&" : "?") + version;
	}

	@:noCompletion private static function __libraryNotFound(name:String):String
	{
		if (name == null || name == "")
		{
			name = "default";
		}

		if (Application.current != null && Application.current.preloader != null && !Application.current.preloader.complete)
		{
			return "There is no asset library named \"" + name + "\", or it is not yet preloaded";
		}
		else
		{
			return "There is no asset library named \"" + name + "\"";
		}
	}

	// Event Handlers
	@:noCompletion private static function library_onChange():Void
	{
		cache.clear();
		onChange.dispatch();
	}
}

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
private class LibrarySymbol
{
	public var library(default, null):AssetLibrary;
	public var libraryName(default, null):String;
	public var symbolName(default, null):String;

	public inline function new(id:String)
	{
		var colonIndex = id.indexOf(":");
		libraryName = id.substring(0, colonIndex);
		symbolName = id.substring(colonIndex + 1);
		library = Assets.getLibrary(libraryName);
	}

	public inline function isLocal(?type)
		return library.isLocal(symbolName, type);

	public inline function exists(?type)
		return library.exists(symbolName, type);
}
