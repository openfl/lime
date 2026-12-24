package lime.utils;

import haxe.io.Path;
import lime.app.Event;
import lime.app.Future;
import lime.app.Promise;
import lime.media.AudioBuffer;
import lime.graphics.Image;
import lime.net.HTTPRequest;
import lime.text.Font;
import lime.utils.AssetType;
#if flash
import flash.display.BitmapData;
import flash.media.Sound;
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.media.AudioBuffer)
@:access(lime.text.Font)
@:access(lime.utils.Assets)
class AssetLibrary
{
	public var onChange = new Event<Void->Void>();

	@:noCompletion private var assetsLoaded:Int;
	@:noCompletion private var assetsTotal:Int;
	@:noCompletion private var bytesLoaded:Int;
	@:noCompletion private var bytesLoadedCache:Map<String, Int>;
	@:noCompletion private var bytesTotal:Int;
	@:noCompletion private var cachedAudioBuffers = new Map<String, AudioBuffer>();
	@:noCompletion private var cachedBytes = new Map<String, Bytes>();
	@:noCompletion private var cachedFonts = new Map<String, Font>();
	@:noCompletion private var cachedImages = new Map<String, Image>();
	@:noCompletion private var cachedText = new Map<String, String>();
	@:noCompletion private var classTypes = new Map<String, Class<Dynamic>>();
	@:noCompletion private var loaded:Bool;
	@:noCompletion private var pathGroups = new Map<String, Array<String>>();
	@:noCompletion private var paths = new Map<String, String>();
	@:noCompletion private var preload = new Map<String, Bool>();
	@:noCompletion private var promise:Promise<AssetLibrary>;
	@:noCompletion private var sizes = new Map<String, Int>();
	@:noCompletion private var types = new Map<String, AssetType>();

	public function new()
	{
		bytesLoaded = 0;
		bytesTotal = 0;
	}

	public function exists(id:String, type:String):Bool
	{
		var requestedType = type != null ? cast(type, AssetType) : null;
		var assetType = types.get(id);

		if (assetType != null)
		{
			if (assetType == requestedType
				|| ((requestedType == SOUND || requestedType == MUSIC) && (assetType == MUSIC || assetType == SOUND)))
			{
				return true;
			}

			#if flash
			if (requestedType == BINARY && (assetType == BINARY || assetType == TEXT || assetType == IMAGE))
			{
				return true;
			}
			else if (requestedType == TEXT && assetType == BINARY)
			{
				return true;
			}
			else if (requestedType == null || paths.exists(id))
			{
				return true;
			}
			#else
			if (requestedType == BINARY || requestedType == null || (assetType == BINARY && requestedType == TEXT))
			{
				return true;
			}
			#end
		}

		return false;
	}

	public static function fromBytes(bytes:Bytes, rootPath:String = null):AssetLibrary
	{
		return fromManifest(AssetManifest.fromBytes(bytes, rootPath));
	}

	public static function fromFile(path:String, rootPath:String = null):AssetLibrary
	{
		return fromManifest(AssetManifest.fromFile(path, rootPath));
	}

	public static function fromBundle(bundle:AssetBundle):AssetLibrary
	{
		if (bundle.data.exists("library.json"))
		{
			var manifest = AssetManifest.fromBytes(bundle.data.get("library.json"));
			if (manifest != null)
			{
				var library:AssetLibrary = null;

				if (manifest.libraryType == null)
				{
					library = new AssetLibrary();
				}
				else
				{
					#if lime_asset_access
					var refusal = __classRefusal(manifest.libraryType);
					if (refusal != null) throw refusal;
					#end

					var libraryClass = Type.resolveClass(manifest.libraryType);

					if (libraryClass != null)
					{
						library = Type.createInstance(libraryClass, manifest.libraryArgs);
					}
					else
					{
						Log.warn("Could not find library type: " + manifest.libraryType);
						return null;
					}
				}

				library.__fromBundle(bundle, manifest);
				return library;
			}
		}
		else
		{
			var library = new AssetLibrary();
			library.__fromBundle(bundle);
			return library;
		}
		return null;
	}

	public static function fromManifest(manifest:AssetManifest):AssetLibrary
	{
		if (manifest == null) return null;

		var library:AssetLibrary = null;

		if (manifest.libraryType == null)
		{
			library = new AssetLibrary();
		}
		else
		{
			#if lime_asset_access
			var refusal = __classRefusal(manifest.libraryType);
			if (refusal != null) throw refusal;
			#end

			var libraryClass = Type.resolveClass(manifest.libraryType);

			if (libraryClass != null)
			{
				library = Type.createInstance(libraryClass, manifest.libraryArgs);
			}
			else
			{
				Log.warn("Could not find library type: " + manifest.libraryType);
				return null;
			}
		}

		library.__fromManifest(manifest);

		return library;
	}

	public function getAsset(id:String, type:String):Dynamic
	{
		return switch (type)
		{
			case BINARY: getBytes(id);
			case FONT: getFont(id);
			case IMAGE: getImage(id);
			case MUSIC, SOUND: getAudioBuffer(id);
			case TEXT: getText(id);

			case TEMPLATE: throw "Not sure how to get template: " + id;
			default: throw "Unknown asset type: " + type;
		}
	}

	public function getAudioBuffer(id:String):AudioBuffer
	{
		if (cachedAudioBuffers.exists(id))
		{
			var cachedBuffer = cachedAudioBuffers.get(id);

			if (__isValidAudioBuffer(cachedBuffer))
			{
				return cachedBuffer;
			}

			cachedAudioBuffers.remove(id);
		}
		if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			__checkClassType(type);
			#end
			#if flash
			var buffer = new AudioBuffer();
			buffer.src = cast(Type.createInstance(type, []), Sound);
			return buffer;
			#else
			return AudioBuffer.fromBytes(cast(Type.createInstance(type, []), Bytes));
			#end
		}
		else if (cachedBytes.exists(id))
		{
			// A bundle's sound, decoded the first time it is asked for. The bytes
			// are kept, so it can still be streamed, or decoded again once disposed.
			var buffer = AudioBuffer.fromBytes(cachedBytes.get(id));
			if (buffer != null) cachedAudioBuffers.set(id, buffer);
			return buffer;
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			__checkPath(path);
			#end
			return AudioBuffer.fromFile(path);
		}
	}

	/**
		Gets the sound `id` for streaming: an `AudioBuffer` that an `AudioSource`
		decodes as it plays rather than all at once, as
		`AudioBuffer.fromFileStream` makes it. A sound this library has cached,
		decoded, is given instead, and the streamed one isn't cached.
	**/
	public function getAudioBufferStream(id:String):AudioBuffer
	{
		if (cachedAudioBuffers.exists(id))
		{
			var cachedBuffer = cachedAudioBuffers.get(id);

			if (__isValidAudioBuffer(cachedBuffer))
			{
				return cachedBuffer;
			}

			cachedAudioBuffers.remove(id);
		}
		if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			__checkClassType(type);
			#end
			#if flash
			var buffer = new AudioBuffer();
			buffer.src = cast(Type.createInstance(type, []), Sound);
			return buffer;
			#else
			return AudioBuffer.fromBytesStream(cast(Type.createInstance(type, []), Bytes));
			#end
		}
		else if (cachedBytes.exists(id))
		{
			return AudioBuffer.fromBytesStream(cachedBytes.get(id));
		}
		else
		{
			if (pathGroups.exists(id))
			{
				var group = pathGroups.get(id);
				#if lime_asset_access
				__checkPaths(group);
				#end
				return AudioBuffer.fromFilesStream(group);
			}
			else
			{
				var path = getPath(id);
				#if lime_asset_access
				__checkPath(path);
				#end
				return AudioBuffer.fromFileStream(path);
			}
		}
	}

	public function getBytes(id:String):Bytes
	{
		if (cachedBytes.exists(id))
		{
			return cachedBytes.get(id);
		}
		else if (cachedText.exists(id))
		{
			var text = cachedText.get(id);
			// A bundle's manifest can name a file the bundle doesn't have
			if (text == null) return null;

			var bytes = Bytes.ofString(text);
			cachedBytes.set(id, bytes);
			return bytes;
		}
		else if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			__checkClassType(type);
			#end
			#if flash
			var data = Type.createInstance(type, []);

			switch (types.get(id))
			{
				case TEXT, BINARY:
					return Bytes.ofData(cast(Type.createInstance(type, []), flash.utils.ByteArray));

				case IMAGE:
					var bitmapData = cast(Type.createInstance(type, []), BitmapData);
					return Bytes.ofData(bitmapData.getPixels(bitmapData.rect));

				default:
					return null;
			}
			#else
			return cast(Type.createInstance(type, []), Bytes);
			#end
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			__checkPath(path);
			#end
			return Bytes.fromFile(path);
		}
	}

	public function getFont(id:String):Font
	{
		if (cachedFonts.exists(id))
		{
			return cachedFonts.get(id);
		}
		else if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			__checkClassType(type);
			#end
			#if flash
			var src = Type.createInstance(type, []);

			var font = new Font(src.fontName);
			font.src = src;
			return font;
			#else
			return cast(Type.createInstance(type, []), Font);
			#end
		}
		else if (cachedBytes.exists(id))
		{
			// A bundle's font, decoded the first time it is asked for. Its bytes are
			// kept, as a bundled asset has no file to read them from again.
			var font = Font.fromBytes(cachedBytes.get(id));

			if (font != null)
			{
				cachedFonts.set(id, font);
			}

			return font;
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			__checkPath(path);
			#end
			return Font.fromFile(path);
		}
	}

	public function getImage(id:String):Image
	{
		if (cachedImages.exists(id))
		{
			return cachedImages.get(id);
		}
		else if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			__checkClassType(type);
			#end
			#if flash
			return Image.fromBitmapData(cast(Type.createInstance(type, []), BitmapData));
			#else
			return cast(Type.createInstance(type, []), Image);
			#end
		}
		else if (cachedBytes.exists(id))
		{
			// A bundle's image, decoded the first time it is asked for. Its bytes are
			// kept, as a bundled asset has no file to read them from again.
			var image = Image.fromBytes(cachedBytes.get(id));

			if (image != null)
			{
				cachedImages.set(id, image);
			}

			return image;
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			__checkPath(path);
			#end
			return Image.fromFile(path);
		}
	}

	public function getPath(id:String):String
	{
		if (paths.exists(id))
		{
			return paths.get(id);
		}
		else if (pathGroups.exists(id))
		{
			return pathGroups.get(id)[0];
		}
		else
		{
			return null;
		}
	}

	public function getText(id:String):String
	{
		if (cachedText.exists(id))
		{
			return cachedText.get(id);
		}
		else
		{
			var bytes = getBytes(id);

			if (bytes == null)
			{
				return null;
			}
			else
			{
				return bytes.getString(0, bytes.length);
			}
		}
	}

	public function isLocal(id:String, type:String):Bool
	{
		#if sys
		// Everything the library has is in the application or on disk
		return classTypes.exists(id) || exists(id, type);
		#else
		if (classTypes.exists(id))
		{
			return true;
		}

		return switch (cast(type, AssetType))
		{
			case null:
				cachedBytes.exists(id)
				|| cachedText.exists(id)
				|| cachedImages.exists(id)
				|| cachedAudioBuffers.exists(id)
				|| cachedFonts.exists(id);

			case IMAGE:
				// A bundled image's bytes decode in the browser later, so getImage() can't have it
				// until load() or loadImage() has decoded it (#2534)
				cachedImages.exists(id);

			case MUSIC, SOUND:
				cachedAudioBuffers.exists(id) || cachedBytes.exists(id);

			case FONT:
				cachedFonts.exists(id) || cachedBytes.exists(id);

			default: cachedBytes.exists(id) || cachedText.exists(id);
		}
		#end
	}

	public function list(type:String):Array<String>
	{
		var requestedType = type != null ? cast(type, AssetType) : null;
		var items = [];

		for (id in types.keys())
		{
			if (requestedType == null || exists(id, type))
			{
				items.push(id);
			}
		}

		return items;
	}

	public function loadAsset(id:String, type:String):Future<Dynamic>
	{
		return switch (type)
		{
			case BINARY: loadBytes(id);
			case FONT: loadFont(id);
			case IMAGE: loadImage(id);
			case MUSIC, SOUND: loadAudioBuffer(id);
			case TEXT: loadText(id);

			case TEMPLATE: throw "Not sure how to load template: " + id;
			default: throw "Unknown asset type: " + type;
		}
	}

	public function load():Future<AssetLibrary>
	{
		if (loaded)
		{
			return Future.withValue(this);
		}

		if (promise == null)
		{
			promise = new Promise<AssetLibrary>();
			// What this load starts reports to it only while it is the library's load, not after unload()
			var loading = promise;
			bytesLoaded = 0;
			bytesLoadedCache = new Map();

			assetsLoaded = 0;
			assetsTotal = 1;

			for (id in preload.keys())
			{
				if (!preload.get(id)) continue;

				Log.verbose("Preloading asset: " + id + " [" + types.get(id) + "]");

				switch (types.get(id))
				{
					case BINARY:
						assetsTotal++;

						var future = loadBytes(id);
						future.onProgress(__ifLoadingProgress(loading, load_onProgress.bind(id)));
						future.onError(__ifLoading(loading, load_onError.bind(id)));
						future.onComplete(__ifLoading(loading, loadBytes_onComplete.bind(id)));

					case FONT:
						assetsTotal++;

						var future = loadFont(id);
						future.onProgress(__ifLoadingProgress(loading, load_onProgress.bind(id)));
						future.onError(__ifLoading(loading, load_onError.bind(id)));
						future.onComplete(__ifLoading(loading, loadFont_onComplete.bind(id)));

					case IMAGE:
						assetsTotal++;

						var future = loadImage(id);
						future.onProgress(__ifLoadingProgress(loading, load_onProgress.bind(id)));
						future.onError(__ifLoading(loading, load_onError.bind(id)));
						future.onComplete(__ifLoading(loading, loadImage_onComplete.bind(id)));

					case MUSIC, SOUND:
						assetsTotal++;

						var future = loadAudioBuffer(id);
						future.onProgress(__ifLoadingProgress(loading, load_onProgress.bind(id)));
						future.onError(__ifLoading(loading, loadAudioBuffer_onError.bind(id)));
						future.onComplete(__ifLoading(loading, loadAudioBuffer_onComplete.bind(id)));

					case TEXT:
						assetsTotal++;

						var future = loadText(id);
						future.onProgress(__ifLoadingProgress(loading, load_onProgress.bind(id)));
						future.onError(__ifLoading(loading, load_onError.bind(id)));
						future.onComplete(__ifLoading(loading, loadText_onComplete.bind(id)));

					default:
				}
			}

			__assetLoaded(null);
		}

		return promise.future;
	}

	public function loadAudioBuffer(id:String):Future<AudioBuffer>
	{
		if (cachedAudioBuffers.exists(id))
		{
			var cachedBuffer = cachedAudioBuffers.get(id);

			if (__isValidAudioBuffer(cachedBuffer))
			{
				return Future.withValue(cachedBuffer);
			}

			cachedAudioBuffers.remove(id);
		}
		if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			var refusal = __classTypeRefusal(type);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			#if (!flash && !(js && html5))
			// Decoded on a worker, as loading by path is
			return @:privateAccess AudioBuffer.__decodeOnWorker(cast(Type.createInstance(type, []), Bytes));
			#else
			return Future.withValue(AudioBuffer.fromBytes(cast(Type.createInstance(type, []), Bytes)));
			#end
		}
		else if (cachedBytes.exists(id))
		{
			#if (!flash && !(js && html5))
			// A bundle's sound, decoded on a worker and kept as getAudioBuffer() keeps it
			return @:privateAccess AudioBuffer.__decodeOnWorker(cachedBytes.get(id)).then(function(buffer)
			{
				if (buffer != null) cachedAudioBuffers.set(id, buffer);
				return Future.withValue(buffer);
			});
			#else
			return Future.withValue(getAudioBuffer(id));
			#end
		}
		else
		{
			if (pathGroups.exists(id))
			{
				var group = pathGroups.get(id);
				#if lime_asset_access
				var refusal = __pathsRefusal(group);
				if (refusal != null) return cast Future.withError(refusal);
				#end
				return AudioBuffer.loadFromFiles(group);
			}
			else
			{
				var path = paths.get(id);
				#if lime_asset_access
				var refusal = __pathRefusal(path);
				if (refusal != null) return cast Future.withError(refusal);
				#end
				return AudioBuffer.loadFromFile(path);
			}
		}
	}

	/**
		Loads the sound `id` for streaming, as `getAudioBufferStream` gets it. A
		file or URL is opened as `AudioBuffer.loadFromFileStream` opens it, so a
		sound can start playing before all of it has downloaded.
	**/
	public function loadAudioBufferStream(id:String):Future<AudioBuffer>
	{
		if (cachedAudioBuffers.exists(id))
		{
			var cachedBuffer = cachedAudioBuffers.get(id);

			if (__isValidAudioBuffer(cachedBuffer))
			{
				return Future.withValue(cachedBuffer);
			}

			cachedAudioBuffers.remove(id);
		}
		if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			var refusal = __classTypeRefusal(type);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			#if flash
			return Future.withValue(getAudioBufferStream(id));
			#else
			return Future.withValue(AudioBuffer.fromBytesStream(cast(Type.createInstance(type, []), Bytes)));
			#end
		}
		else if (cachedBytes.exists(id))
		{
			return Future.withValue(AudioBuffer.fromBytesStream(cachedBytes.get(id)));
		}
		else
		{
			if (pathGroups.exists(id))
			{
				var group = pathGroups.get(id);
				#if lime_asset_access
				var refusal = __pathsRefusal(group);
				if (refusal != null) return cast Future.withError(refusal);
				#end
				return AudioBuffer.loadFromFilesStream(group);
			}
			else
			{
				var path = paths.get(id);
				#if lime_asset_access
				var refusal = __pathRefusal(path);
				if (refusal != null) return cast Future.withError(refusal);
				#end
				return AudioBuffer.loadFromFileStream(path);
			}
		}
	}

	@:noCompletion private static function __isValidAudioBuffer(buffer:AudioBuffer):Bool
	{
		return (buffer != null && !buffer.__isDisposed);
	}

	public function loadBytes(id:String):Future<Bytes>
	{
		if (cachedBytes.exists(id))
		{
			return Future.withValue(cachedBytes.get(id));
		}
		else if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			var refusal = __classTypeRefusal(type);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			#if flash
			return Future.withValue(Bytes.ofData(Type.createInstance(type, [])));
			#else
			return Future.withValue(Type.createInstance(type, []));
			#end
		}
		else if (cachedText.exists(id) && getPath(id) == null)
		{
			// A bundle's text, which has no file of its own to load
			return Future.withValue(getBytes(id));
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			var refusal = __pathRefusal(path);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			return Bytes.loadFromFile(path);
		}
	}

	public function loadFont(id:String):Future<Font>
	{
		if (cachedFonts.exists(id))
		{
			return Future.withValue(cachedFonts.get(id));
		}
		else if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			var refusal = __classTypeRefusal(type);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			var font:Font = Type.createInstance(type, []);

			#if (js && html5)
			return font.__loadFromName(font.name);
			#else
			return Future.withValue(font);
			#end
		}
		else if (cachedBytes.exists(id))
		{
			// Kept as getFont() keeps it, and failed, with nothing cached, when it doesn't decode
			return Font.loadFromBytes(cachedBytes.get(id)).then(function(font)
			{
				if (font == null) return cast Future.withError("The font \"" + id + "\" doesn't decode");

				cachedFonts.set(id, font);
				return Future.withValue(font);
			});
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			var refusal = __pathRefusal(path);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			#if (js && html5)
			return Font.loadFromName(path);
			#else
			return Font.loadFromFile(path);
			#end
		}
	}

	public static function loadFromBytes(bytes:Bytes, rootPath:String = null):Future<AssetLibrary>
	{
		return AssetManifest.loadFromBytes(bytes, rootPath).then(function(manifest)
		{
			return loadFromManifest(manifest);
		});
	}

	public static function loadFromFile(path:String, rootPath:String = null):Future<AssetLibrary>
	{
		return AssetManifest.loadFromFile(path, rootPath).then(function(manifest)
		{
			return loadFromManifest(manifest);
		});
	}

	public static function loadFromManifest(manifest:AssetManifest):Future<AssetLibrary>
	{
		#if lime_asset_access
		// Asked here first, so that a refusal ends this load in an error, where fromManifest() throws it
		var refusal = __manifestRefusal(manifest);
		if (refusal != null) return cast Future.withError(refusal);
		#end

		var library = fromManifest(manifest);

		if (library != null)
		{
			return library.load();
		}
		else
		{
			return cast Future.withError("Could not load asset manifest");
		}
	}

	public function loadImage(id:String):Future<Image>
	{
		if (cachedImages.exists(id))
		{
			return Future.withValue(cachedImages.get(id));
		}
		else if (classTypes.exists(id))
		{
			var type = classTypes.get(id);
			#if lime_asset_access
			var refusal = __classTypeRefusal(type);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			return Future.withValue(Type.createInstance(type, []));
		}
		else if (cachedBytes.exists(id))
		{
			// Kept as getImage() keeps it, and failed, with nothing cached, when it doesn't decode
			return Image.loadFromBytes(cachedBytes.get(id)).then(function(image)
			{
				if (image == null) return cast Future.withError("The image \"" + id + "\" doesn't decode");

				cachedImages.set(id, image);
				return Future.withValue(image);
			});
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			var refusal = __pathRefusal(path);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			return Image.loadFromFile(path);
		}
	}

	public function loadText(id:String):Future<String>
	{
		if (cachedText.exists(id))
		{
			return Future.withValue(cachedText.get(id));
		}
		else if (cachedBytes.exists(id) || classTypes.exists(id))
		{
			#if lime_asset_access
			// Asked here first, so that a refusal ends this load in an error, where getBytes() throws it
			if (!cachedBytes.exists(id))
			{
				var refusal = __classTypeRefusal(classTypes.get(id));
				if (refusal != null) return cast Future.withError(refusal);
			}
			#end

			var bytes = getBytes(id);

			if (bytes == null)
			{
				return cast Future.withValue(null);
			}
			else
			{
				var text = bytes.getString(0, bytes.length);
				cachedText.set(id, text);
				return Future.withValue(text);
			}
		}
		else
		{
			var path = getPath(id);
			#if lime_asset_access
			var refusal = __pathRefusal(path);
			if (refusal != null) return cast Future.withError(refusal);
			#end
			var request = new HTTPRequest<String>();
			return request.load(path);
		}
	}

	public function unload():Void
	{
		// So the next load() reads what is preloaded again
		loaded = false;
		promise = null;

		#if haxe4
		cachedBytes.clear();
		cachedFonts.clear();
		cachedImages.clear();
		cachedAudioBuffers.clear();
		cachedText.clear();
		#else
		cachedBytes = new Map<String, Bytes>();
		cachedFonts = new Map<String, Font>();
		cachedImages = new Map<String, Image>();
		cachedAudioBuffers = new Map<String, AudioBuffer>();
		cachedText = new Map<String, String>();
		#end
	}

	// A handler of one load() that does nothing once unload() has ended that load
	@:noCompletion private function __ifLoading<T>(loading:Promise<AssetLibrary>, handler:T->Void):T->Void
	{
		return function(value:T):Void
		{
			if (promise == loading) handler(value);
		};
	}

	@:noCompletion private function __ifLoadingProgress(loading:Promise<AssetLibrary>, handler:Int->Int->Void):Int->Int->Void
	{
		return function(loaded:Int, total:Int):Void
		{
			if (promise == loading) handler(loaded, total);
		};
	}

	@:noCompletion private function __assetLoaded(id:String):Void
	{
		assetsLoaded++;

		if (id != null)
		{
			Log.verbose("Loaded asset: " + id + " [" + types.get(id) + "] (" + (assetsLoaded - 1) + "/" + (assetsTotal - 1) + ")");
		}

		if (id != null)
		{
			var size = sizes.exists(id) ? sizes.get(id) : 0;

			if (!bytesLoadedCache.exists(id))
			{
				bytesLoaded += size;
			}
			else
			{
				var cache = bytesLoadedCache.get(id);

				if (cache < size)
				{
					bytesLoaded += (size - cache);
				}
			}

			bytesLoadedCache.set(id, size);
		}

		if (assetsLoaded < assetsTotal)
		{
			promise.progress(bytesLoaded, bytesTotal);
		}
		else
		{
			loaded = true;
			promise.progress(bytesTotal, bytesTotal);
			promise.complete(this);
		}
	}

	@:noCompletion private function __cacheBreak(path:String, version:String = null):String
	{
		return Assets.__cacheBreak(path, version);
	}

	#if lime_asset_access
	// An application built with -D lime_asset_access=<class> decides what its asset libraries may reach. Each path
	// a library is about to read, and each class a manifest names, is given to that class's check(), which returns
	// null to go on or the text of an error (AssetAccessMacro). It is asked here, where a library acts, and not
	// where a library is made, and in no method a subclass could override, so its answer holds however a library
	// came by a path or a manifest
	@:noCompletion private static function __accessRefusal(kind:String, value:String):String
	{
		#if macro
		return null;
		#else
		return lime._internal.macros.AssetAccessMacro.check(kind, value);
		#end
	}

	// A bundle's manifest can name a class for its library
	@:noCompletion private static function __bundleRefusal(bundle:AssetBundle):String
	{
		if (bundle == null || !bundle.data.exists("library.json")) return null;

		var manifest = AssetManifest.fromBytes(bundle.data.get("library.json"));
		return manifest == null ? null : __classRefusal(manifest.libraryType);
	}

	@:noCompletion private static function __checkPath(path:String):Void
	{
		var refusal = __pathRefusal(path);
		if (refusal != null) throw refusal;
	}

	@:noCompletion private static function __checkPaths(paths:Array<String>):Void
	{
		var refusal = __pathsRefusal(paths);
		if (refusal != null) throw refusal;
	}

	@:noCompletion private static function __checkClassType(type:Class<Dynamic>):Void
	{
		var refusal = __classTypeRefusal(type);
		if (refusal != null) throw refusal;
	}

	@:noCompletion private static function __classRefusal(name:String):String
	{
		return name == null ? null : __accessRefusal("class", name);
	}

	// A class a library holds for an asset is asked about again where an object of it is made, since a class can come
	// to be held without a manifest naming it. The caller reads the class once, and makes an object of the one asked
	// about
	@:noCompletion private static function __classTypeRefusal(type:Class<Dynamic>):String
	{
		return type == null ? null : __accessRefusal("class", Type.getClassName(type));
	}

	// Every class a manifest names: one for its library, and one for an asset
	@:noCompletion private static function __manifestRefusal(manifest:AssetManifest):String
	{
		if (manifest == null) return null;

		var refusal = __classRefusal(manifest.libraryType);
		if (refusal != null || manifest.assets == null) return refusal;

		for (asset in manifest.assets)
		{
			if (Reflect.hasField(asset, "className"))
			{
				refusal = __classRefusal(Reflect.field(asset, "className"));
				if (refusal != null) return refusal;
			}
		}

		return null;
	}

	// An address is what a request sends to the network, a URL whose scheme is http or https in any case, as
	// NativeHTTPRequest tells one, and every other path is a file
	@:noCompletion private static function __pathRefusal(path:String):String
	{
		if (path == null) return null;

		return __accessRefusal(~/^https?:\/\//i.match(path) ? "address" : "file", path);
	}

	@:noCompletion private static function __pathsRefusal(paths:Array<String>):String
	{
		if (paths == null) return null;

		for (path in paths)
		{
			var refusal = __pathRefusal(path);
			if (refusal != null) return refusal;
		}

		return null;
	}
	#end

	@:noCompletion private function __fromBundle(bundle:AssetBundle, manifest:AssetManifest = null):Void
	{
		if (manifest != null)
		{
			var id, data, type:AssetType;
			for (asset in manifest.assets)
			{
				id = Reflect.hasField(asset, "id") ? asset.id : asset.path;
				data = bundle.data.get(asset.path);

				if (Reflect.hasField(asset, "type"))
				{
					type = asset.type;
					switch (type)
					{
						// Images, sounds and fonts are kept as bytes, and decoded when
						// they are first asked for, or by load() when marked to preload
						case TEXT:
							cachedText.set(id, data != null ? Std.string(data) : null);
						default:
							cachedBytes.set(id, data);
					}
					types.set(id, asset.type);

					if (Reflect.hasField(asset, "preload"))
					{
						preload.set(id, Reflect.field(asset, "preload"));
					}
				}
				else
				{
					cachedBytes.set(id, data);
					types.set(id, BINARY);
				}
			}
		}
		else
		{
			for (path in bundle.paths)
			{
				cachedBytes.set(path, bundle.data.get(path));
				types.set(path, BINARY);
			}
		}
	}

	@:noCompletion private function __fromManifest(manifest:AssetManifest):Void
	{
		var hasSize = (manifest.version >= 2);
		var size, id, pathGroup:Array<String>, classRef;

		var basePath = manifest.rootPath;
		if (basePath == null) basePath = "";
		if (basePath != "") basePath = Path.addTrailingSlash(basePath);

		for (asset in manifest.assets)
		{
			size = hasSize && Reflect.hasField(asset, "size") ? asset.size : 100;
			id = Reflect.hasField(asset, "id") ? asset.id : asset.path;

			if (Reflect.hasField(asset, "path"))
			{
				paths.set(id, __cacheBreak(__resolvePath(__underBasePath(basePath, Reflect.field(asset, "path"))), Reflect.field(asset, "version")));
			}

			if (Reflect.hasField(asset, "pathGroup"))
			{
				// A copy, as another library can be made from the manifest
				pathGroup = (Reflect.field(asset, "pathGroup") : Array<String>).copy();
				// The version of each path in the group, from its content
				var versionGroup:Array<String> = Reflect.field(asset, "versionGroup");

				for (i in 0...pathGroup.length)
				{
					pathGroup[i] = __cacheBreak(__resolvePath(__underBasePath(basePath, pathGroup[i])),
						versionGroup != null && i < versionGroup.length ? versionGroup[i] : null);
				}

				pathGroups.set(id, pathGroup);
			}

			sizes.set(id, size);
			types.set(id, asset.type);

			if (Reflect.hasField(asset, "preload"))
			{
				preload.set(id, Reflect.field(asset, "preload"));
			}

			if (Reflect.hasField(asset, "className"))
			{
				var className:String = Reflect.field(asset, "className");

				#if lime_asset_access
				var refusal = __classRefusal(className);
				if (refusal != null) throw refusal;
				#end

				classRef = Type.resolveClass(className);

				#if (js && html5 && modular)
				if (classRef == null)
				{
					classRef = untyped $hx_exports[asset.className];
				}
				#end

				classTypes.set(id, classRef);
			}
		}

		bytesTotal = 0;

		for (asset in manifest.assets)
		{
			id = Reflect.hasField(asset, "id") ? asset.id : asset.path;

			if (preload.exists(id) && preload.get(id) && sizes.exists(id))
			{
				bytesTotal += sizes.get(id);
			}
		}
	}

	// An absolute asset path is used as it is, as a path join would
	@:noCompletion private static inline function __underBasePath(basePath:String, path:String):String
	{
		return AssetManifest.__isAbsolutePath(path) ? path : basePath + path;
	}

	@:noCompletion private function __resolvePath(path:String):String
	{
		// What the path's folders are under, which no ".." goes above, and the query of an address, kept as they are
		var root = "";
		var query = "";

		if (~/^[A-Za-z][A-Za-z0-9+.-]+:\/\//.match(path))
		{
			var queryIdx = path.indexOf("?");

			if (queryIdx > -1)
			{
				query = path.substr(queryIdx);
				path = path.substr(0, queryIdx);
			}

			path = StringTools.replace(path, "\\", "/");

			var hostEnd = path.indexOf("/", path.indexOf("://") + 3);
			if (hostEnd == -1) hostEnd = path.length;
			root = path.substr(0, hostEnd);
			path = path.substr(hostEnd);
		}
		else
		{
			path = StringTools.replace(path, "\\", "/");

			#if windows
			// A network share, as "//server/share"
			if (StringTools.startsWith(path, "//") && path.charAt(2) != "/")
			{
				var shareIdx = path.indexOf("/", 2);
				var shareEnd = shareIdx > -1 ? path.indexOf("/", shareIdx + 1) : -1;

				if (shareEnd > -1)
				{
					root = path.substr(0, shareEnd);
					path = path.substr(shareEnd);
				}
			}
			#end
		}

		path = StringTools.replace(path, "//", "/");

		#if android
		if (StringTools.startsWith(path, "./"))
		{
			path = path.substr(2);
		}
		#end

		if (path.indexOf("./") > -1)
		{
			var split = path.split("/");
			var newPath = [];

			for (i in 0...split.length)
			{
				if (split[i] == "..")
				{
					// Compared with the last part kept, and kept when there is
					// nothing left to cancel, so a/../../b is ../b
					var last = newPath.length > 0 ? newPath[newPath.length - 1] : null;

					if (last == null || last == "..")
					{
						newPath.push("..");
					}
					else if (last == ".")
					{
						newPath[newPath.length - 1] = "..";
					}
					else if (last == "" || (newPath.length == 1 && StringTools.endsWith(last, ":")))
					{
						// Nothing is above the root of the file system or a drive
					}
					else
					{
						newPath.pop();
					}
				}
				else if (split[i] == ".")
				{
					if (i == 0)
					{
						newPath.push(".");
					}
				}
				else
				{
					newPath.push(split[i]);
				}
			}
			path = newPath.join("/");
		}

		return root + path + query;
	}

	// Event Handlers
	@:noCompletion private function loadAudioBuffer_onComplete(id:String, audioBuffer:AudioBuffer):Void
	{
		cachedAudioBuffers.set(id, audioBuffer);

		if (pathGroups.exists(id))
		{
			var pathGroup = pathGroups.get(id);

			for (otherID in pathGroups.keys())
			{
				if (otherID == id) continue;

				for (path in pathGroup)
				{
					if (pathGroups.get(otherID).indexOf(path) > -1)
					{
						cachedAudioBuffers.set(otherID, audioBuffer);
						break;
					}
				}
			}
		}

		__assetLoaded(id);
	}

	@:noCompletion private function loadAudioBuffer_onError(id:String, message:Dynamic):Void
	{
		#if (js && html5)
		if (message != null && message != "")
		{
			Log.warn("Could not load \"" + id + "\": " + Std.string(message));
		}
		else
		{
			Log.warn("Could not load \"" + id + "\"");
		}

		loadAudioBuffer_onComplete(id, new AudioBuffer());
		#else
		load_onError(id, message);
		#end
	}

	@:noCompletion private function loadBytes_onComplete(id:String, bytes:Bytes):Void
	{
		cachedBytes.set(id, bytes);
		__assetLoaded(id);
	}

	@:noCompletion private function loadFont_onComplete(id:String, font:Font):Void
	{
		cachedFonts.set(id, font);
		__assetLoaded(id);
	}

	@:noCompletion private function loadImage_onComplete(id:String, image:Image):Void
	{
		cachedImages.set(id, image);
		__assetLoaded(id);
	}

	@:noCompletion private function loadText_onComplete(id:String, text:String):Void
	{
		cachedText.set(id, text);
		__assetLoaded(id);
	}

	@:noCompletion private function load_onError(id:String, message:Dynamic):Void
	{
		if (message != null && message != "")
		{
			promise.error("Error loading asset \"" + id + "\": " + Std.string(message));
		}
		else
		{
			promise.error("Error loading asset \"" + id + "\"");
		}
	}

	@:noCompletion private function load_onProgress(id:String, bytesLoaded:Int, bytesTotal:Int):Void
	{
		if (bytesLoaded > 0)
		{
			var size = sizes.get(id);
			var percent;

			if (bytesTotal > 0)
			{
				// Use a ratio in case the real bytesTotal is different than our precomputed total

				percent = (bytesLoaded / bytesTotal);
				if (percent > 1) percent = 1;
				bytesLoaded = Math.floor(percent * size);
			}
			else if (bytesLoaded > size)
			{
				bytesLoaded = size;
			}

			if (bytesLoadedCache.exists(id))
			{
				var cache = bytesLoadedCache.get(id);

				if (bytesLoaded != cache)
				{
					this.bytesLoaded += (bytesLoaded - cache);
				}
			}
			else
			{
				this.bytesLoaded += bytesLoaded;
			}

			bytesLoadedCache.set(id, bytesLoaded);
			promise.progress(this.bytesLoaded, this.bytesTotal);
		}
	}
}
