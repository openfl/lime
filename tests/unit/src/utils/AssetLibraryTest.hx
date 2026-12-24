package utils;

#if sys
import haxe.io.Bytes;
import lime.app.Future;
import lime.utils.AssetLibrary;
import lime.utils.AssetManifest;
import lime.utils.AssetType;
import lime.utils.Log;
import lime.utils.PackedAssetLibrary;
import sys.FileSystem;
import sys.io.File;
#if lime_cffi
import lime.graphics.Image;
import lime.graphics.ImageFileFormat;
#end
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	A library made from a manifest has an asset for each the manifest lists, read
	from the file its path names under the manifest's root path. `load()` loads the
	assets marked to preload, and completes with the library.
**/
class AssetLibraryTest extends Test
{
	#if sys
	private static inline var TEXT_SIZE = 5;

	private var binary:Bytes;
	private var files:AssetTestFiles;
	#end

	public function new()
	{
		super();
	}

	#if sys
	public function setupClass():Void
	{
		files = new AssetTestFiles("library");
		files.writeText("a.txt", "alpha");

		binary = Bytes.alloc(256);
		for (i in 0...binary.length)
		{
			binary.set(i, i);
		}
		files.write("data.bin", binary);

		#if lime_cffi
		files.write("image.png", new Image(null, 0, 0, 2, 3, 0xFF0000FF).encode(PNG));
		files.copy("assets/mono.ttf", "mono.ttf");
		files.copy("assets/tone.wav", "tone.wav");
		#end
	}

	public function teardownClass():Void
	{
		files.remove();
	}

	public function teardown():Void
	{
		Log.throwErrors = true;
	}

	public function testManifestLibrariesHaveEachAssetAsItsType():Void
	{
		var library = everyType();

		Assert.isTrue(library.exists("text", AssetType.TEXT));
		Assert.isTrue(library.exists("binary", AssetType.BINARY));
		Assert.isTrue(library.exists("text", null));
		Assert.isTrue(library.exists("binary", null));
		Assert.isFalse(library.exists("missing", null));
		Assert.isFalse(library.exists("missing", AssetType.TEXT));

		#if lime_cffi
		Assert.isTrue(library.exists("image", AssetType.IMAGE));
		Assert.isTrue(library.exists("font", AssetType.FONT));
		Assert.isTrue(library.exists("sound", AssetType.SOUND));
		#end
	}

	public function testExistsMatchesTheType():Void
	{
		var library = everyType();

		Assert.isFalse(library.exists("text", AssetType.FONT), "a text asset exists as a font");
		Assert.isFalse(library.exists("text", AssetType.IMAGE), "a text asset exists as an image");
		Assert.isFalse(library.exists("binary", AssetType.SOUND), "a binary asset exists as a sound");

		#if lime_cffi
		Assert.isFalse(library.exists("image", AssetType.FONT), "an image exists as a font");
		Assert.isFalse(library.exists("font", AssetType.IMAGE), "a font exists as an image");
		#end
	}

	public function testTextAndBinaryAssetsRead():Void
	{
		var library = everyType();

		Assert.equals("alpha", library.getText("text"));
		Assert.isTrue(AssetTestFiles.sameBytes(binary, library.getBytes("binary")), "getBytes() gave other bytes");
		Assert.isTrue(AssetTestFiles.sameBytes(Bytes.ofString("alpha"), library.getBytes("text")), "a text asset gave other bytes");
	}

	#if lime_cffi
	public function testImageFontAndSoundAssetsRead():Void
	{
		var library = everyType();

		var image = library.getImage("image");
		Assert.notNull(image);
		if (image != null)
		{
			Assert.equals(2, image.width);
			Assert.equals(3, image.height);
		}

		var font = library.getFont("font");
		Assert.notNull(font);
		if (font != null) Assert.isTrue(font.unitsPerEM > 0);

		var sound = library.getAudioBuffer("sound");
		Assert.notNull(sound);
		if (sound != null) Assert.notNull(sound.data);
	}
	#end

	public function testListGivesTheIdsOfAType():Void
	{
		var library = everyType();

		// Binary assets can be read as text too, so exists() and list() give them for TEXT
		var text = library.list(AssetType.TEXT);
		Assert.contains("text", text);
		for (id in text)
		{
			Assert.isTrue(library.exists(id, AssetType.TEXT), "list() gave \"" + id + "\", which exists() doesn't find as text");
		}

		var all = library.list(null);
		Assert.contains("text", all);
		Assert.contains("binary", all);

		#if lime_cffi
		Assert.same(["image"], library.list(AssetType.IMAGE));
		Assert.same(["font"], library.list(AssetType.FONT));
		Assert.same(["sound"], library.list(AssetType.SOUND));
		Assert.equals(5, all.length);
		#end
	}

	public function testGetPathIsUnderTheRootPath():Void
	{
		var path = everyType().getPath("text");
		Assert.notNull(path);
		if (path != null) Assert.equals("alpha", File.getContent(path));
	}

	@:timeout(5000)
	public function testLoadersGiveWhatGettersGive(async:Async):Void
	{
		var library = everyType();
		var pending = 2;
		function finish():Void
		{
			if (--pending == 0) async.done();
		}
		function failed(what:String):Dynamic->Void
		{
			return function(error)
			{
				Assert.fail(what + " failed: " + error);
				finish();
			};
		}

		library.loadText("text").onComplete(function(text)
		{
			Assert.equals("alpha", text);
			finish();
		}).onError(failed("loadText()"));

		library.loadBytes("binary").onComplete(function(bytes)
		{
			Assert.isTrue(AssetTestFiles.sameBytes(binary, bytes), "loadBytes() gave other bytes");
			finish();
		}).onError(failed("loadBytes()"));

		#if lime_cffi
		pending += 3;

		library.loadImage("image").onComplete(function(image)
		{
			Assert.notNull(image);
			if (image != null) Assert.equals(3, image.height);
			finish();
		}).onError(failed("loadImage()"));

		library.loadFont("font").onComplete(function(font)
		{
			Assert.notNull(font);
			finish();
		}).onError(failed("loadFont()"));

		library.loadAudioBuffer("sound").onComplete(function(sound)
		{
			Assert.notNull(sound);
			if (sound != null) Assert.notNull(sound.data);
			finish();
		}).onError(failed("loadAudioBuffer()"));
		#end
	}

	@:timeout(5000)
	public function testPreloadedAssetsLoadWithTheLibrary(async:Async):Void
	{
		files.writeText("preload/a.txt", "alpha");
		files.writeText("preload/b.txt", "beta");

		// b's size is large enough that progress counting it would show
		var library = AssetTestFiles.library(files.path("preload"), [
			{id: "a", path: "a.txt", size: TEXT_SIZE, type: "TEXT", preload: true},
			{id: "b", path: "b.txt", size: 1000000, type: "TEXT", preload: false}
		]);

		var progress = [];
		library.load().onProgress(function(loaded, total) progress.push({loaded: loaded, total: total})).onComplete(function(loaded)
		{
			Assert.equals(library, loaded, "load() completed with another library");

			// What was preloaded is kept, not read again
			files.delete("preload/a.txt");
			Assert.equals("alpha", library.getText("a"), "the preloaded asset wasn't kept");
			Assert.isTrue(library.isLocal("a", AssetType.TEXT));

			Assert.isTrue(progress.length > 0, "load() reported no progress");
			if (progress.length > 0)
			{
				var last = progress[progress.length - 1];
				Assert.equals(last.total, last.loaded, "load() completed at " + last.loaded + "/" + last.total);
				Assert.isTrue(last.total < 1000000, "the asset that isn't preloaded was counted: " + last.loaded + "/" + last.total);
			}

			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testLibrariesWithNothingToPreloadLoad(async:Async):Void
	{
		var library = everyType();

		library.load().onComplete(function(loaded)
		{
			Assert.equals(library, loaded);
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testLoadingFailsForAMissingPreloadedAsset(async:Async):Void
	{
		var library = AssetTestFiles.library(files.directory, [
			{id: "text", path: "a.txt", size: TEXT_SIZE, type: "TEXT", preload: true},
			{id: "gone", path: "gone.txt", size: TEXT_SIZE, type: "TEXT", preload: true}
		]);

		library.load().onComplete(function(_)
		{
			Assert.fail("load() completed without a preloaded asset");
			async.done();
		}).onError(function(error)
		{
			var message = Std.string(error);
			Assert.isTrue(message.indexOf("gone") > -1, "the error doesn't name the asset: " + message);
			async.done();
		});
	}

	@:timeout(5000)
	public function testUnloadingDropsWhatWasPreloaded(async:Async):Void
	{
		files.writeText("unload/a.txt", "alpha");
		var library = AssetTestFiles.library(files.path("unload"), [{id: "a", path: "a.txt", size: TEXT_SIZE, type: "TEXT", preload: true}]);

		library.load().onComplete(function(_)
		{
			files.delete("unload/a.txt");
			library.unload();

			Log.throwErrors = false;
			var text = library.getText("a");
			Log.throwErrors = true;
			Assert.isNull(text, "the unloaded library still gave the preloaded text");
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testLibrariesLoadAgainAfterUnloading(async:Async):Void
	{
		files.writeText("again/a.txt", "alpha");
		var library = AssetTestFiles.library(files.path("again"), [{id: "a", path: "a.txt", size: TEXT_SIZE, type: "TEXT", preload: true}]);

		library.load().onComplete(function(_)
		{
			library.unload();

			library.load().onComplete(function(_)
			{
				// What was preloaded again is kept, not read again
				files.delete("again/a.txt");

				Log.throwErrors = false;
				var text = library.getText("a");
				Log.throwErrors = true;
				Assert.equals("alpha", text, "load() after unload() didn't preload the asset again");
				async.done();
			}).onError(function(error)
			{
				Assert.fail("load() after unload() failed: " + error);
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	// The progress of a load counts each preloaded asset as its size in the manifest, whatever its file reports
	public function testProgressCountsEachAssetAsItsSize():Void
	{
		var library = new DeferredLibrary(["a", "b"]);
		@:privateAccess library.sizes.set("a", 10);
		@:privateAccess library.sizes.set("b", 30);
		@:privateAccess library.bytesTotal = 40;

		var loaded = [];
		var totals = [];
		library.load().onProgress(function(bytesLoaded, bytesTotal)
		{
			loaded.push(bytesLoaded);
			totals.push(bytesTotal);
		});

		// Half and then three quarters of a file, then more than there is of it
		library.progress("a", 100, 200);
		library.progress("a", 150, 200);
		library.progress("a", 300, 200);
		library.finish("a", "alpha");
		// A file of unknown length, which can't count as more than its size
		library.progress("b", 12, 0);
		library.progress("b", 99, 0);
		library.finish("b", "beta");

		Assert.same([5, 7, 10, 10, 22, 40, 40], loaded);
		for (total in totals) Assert.equals(40, total);
	}

	public function testAnAssetThatReportsNoProgressCountsOnceLoaded():Void
	{
		var library = new DeferredLibrary(["a", "b"]);
		@:privateAccess library.sizes.set("a", 10);
		@:privateAccess library.sizes.set("b", 30);
		@:privateAccess library.bytesTotal = 40;

		var loaded = [];
		library.load().onProgress(function(bytesLoaded, bytesTotal) loaded.push(bytesLoaded));

		library.progress("a", 0, 200);
		library.finish("a", "alpha");
		library.progress("b", 1, 2);
		library.finish("b", "beta");

		Assert.same([10, 25, 40], loaded);
	}

	public function testOnlyPreloadedAssetsCountToTheTotal():Void
	{
		var assets:Array<Dynamic> = [
			{id: "a", path: "a.txt", size: 5, type: "TEXT", preload: true},
			{id: "b", path: "b.txt", size: 7, type: "TEXT", preload: true},
			{id: "later", path: "c.txt", size: 11, type: "TEXT", preload: false},
			{id: "last", path: "d.txt", size: 13, type: "TEXT"}
		];
		Assert.equals(12, @:privateAccess AssetTestFiles.library(files.directory, assets).bytesTotal);

		// The first version of the manifest had no sizes, so each asset counts the same
		var manifest = AssetTestFiles.manifest(files.directory, assets);
		manifest.version = 1;
		Assert.equals(200, @:privateAccess AssetLibrary.fromManifest(manifest).bytesTotal);
	}

	#if windows
	// An application can be started from a network share, where its root path is one
	public function testAssetsOnANetworkShareAreFound():Void
	{
		var share = files.share();

		if (share == null)
		{
			trace("Skipped, as this computer doesn't share its drives");
			Assert.pass();
			return;
		}

		var library = AssetTestFiles.library(share, [{id: "text", path: "a.txt", type: "TEXT"}, {id: "up", path: "none/../a.txt", type: "TEXT"}]);
		Assert.equals("alpha", library.getText("text"));
		Assert.equals("alpha", library.getText("up"));
	}
	#end

	public function testAManifestCanMakeMoreThanOneLibrary():Void
	{
		var manifest = AssetTestFiles.manifest("root", [{id: "sound", type: "SOUND", pathGroup: ["one.ogg", "one.mp3"]}]);
		var first = AssetLibrary.fromManifest(manifest);
		var second = AssetLibrary.fromManifest(manifest);

		Assert.equals("root/one.ogg", first.getPath("sound"));
		Assert.equals("root/one.ogg", second.getPath("sound"));
		Assert.same(["one.ogg", "one.mp3"], Reflect.field(manifest.assets[0], "pathGroup"));
	}

	#if lime_cffi
	// A sound's files in other formats are a group, and assets that share one of them are the same sound
	@:timeout(5000)
	public function testAPreloadedSoundIsGivenForEachAssetThatSharesAFile(async:Async):Void
	{
		files.copy("assets/tone.wav", "other.wav");
		var library = AssetTestFiles.library(files.directory, [
			{id: "sound", type: "SOUND", pathGroup: ["tone.wav", "tone.ogg"], preload: true},
			{id: "same", type: "SOUND", pathGroup: ["tone.mp3", "tone.wav"]},
			{id: "other", type: "SOUND", pathGroup: ["other.wav"]}
		]);

		library.load().onComplete(function(_)
		{
			var cached = @:privateAccess library.cachedAudioBuffers;
			Assert.notNull(cached.get("sound"));
			Assert.equals(cached.get("sound"), cached.get("same"));
			Assert.isFalse(cached.exists("other"));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}
	#end

	// Only a manifest names an embedded asset's class, and load() doesn't read it again. Haxe 3 dropped them here
	public function testUnloadingKeepsTheClassesOfEmbeddedAssets():Void
	{
		var library = AssetTestFiles.library(files.directory, [{id: "embedded", type: "BINARY", className: "utils.AssetLibraryTest"}]);
		Assert.isTrue(library.isLocal("embedded", "BINARY"));

		library.unload();

		Assert.isTrue(@:privateAccess library.classTypes.exists("embedded"), "unload() dropped the class of an embedded asset");
	}

	#if lime_cffi
	// The changelog: "Changed asset libraries to drop disposed AudioBuffer objects from their caches"
	@:timeout(5000)
	public function testDisposedPreloadedSoundsAreNotGivenAgain(async:Async):Void
	{
		var library = AssetTestFiles.library(files.directory, [
			{id: "sound", path: "tone.wav", size: FileSystem.stat(files.path("tone.wav")).size, type: "SOUND", preload: true}
		]);

		library.load().onComplete(function(_)
		{
			var sound = library.getAudioBuffer("sound");
			Assert.notNull(sound);

			if (sound != null)
			{
				Assert.equals(sound, library.getAudioBuffer("sound"), "the preloaded sound wasn't kept");
				sound.dispose();

				var fresh = library.getAudioBuffer("sound");
				Assert.notNull(fresh);
				Assert.notEquals(sound, fresh, "the library gave its disposed sound");
				if (fresh != null) Assert.notNull(fresh.data, "the sound given after disposing has no data");
			}

			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}
	#end

	public function testFromManifestMakesTheLibraryTypeNamed():Void
	{
		var manifest = AssetTestFiles.manifest(files.directory, []);
		manifest.libraryType = "lime.utils.PackedAssetLibrary";
		manifest.libraryArgs = ["lib/none.pak", "pak"];

		Assert.isOfType(AssetLibrary.fromManifest(manifest), PackedAssetLibrary);
	}

	public function testFromManifestGivesNullForAnUnknownLibraryType():Void
	{
		var manifest = AssetTestFiles.manifest(files.directory, []);
		manifest.libraryType = "no.such.AssetLibrary";

		Assert.isNull(AssetLibrary.fromManifest(manifest));
	}

	public function testFromManifestGivesNullForNoManifest():Void
	{
		Assert.isNull(AssetLibrary.fromManifest(null));
	}

	public function testFromFileReadsAManifestFile():Void
	{
		var path = files.writeText("file.json", textManifest(null).serialize());
		var library = AssetLibrary.fromFile(path);

		Assert.notNull(library);
		if (library != null) Assert.equals("alpha", library.getText("text"));
	}

	public function testFromFileGivesNullForAMissingFile():Void
	{
		Assert.isNull(AssetLibrary.fromFile(files.path("missing.json")));
	}

	public function testFromBytesReadsAManifest():Void
	{
		var library = AssetLibrary.fromBytes(Bytes.ofString(textManifest(null).serialize()), files.directory);

		Assert.notNull(library);
		if (library != null) Assert.equals("alpha", library.getText("text"));
	}

	@:timeout(5000)
	public function testLoadFromFileCompletesWithALoadedLibrary(async:Async):Void
	{
		var path = files.writeText("loaded.json", textManifest(null).serialize());

		AssetLibrary.loadFromFile(path).onComplete(function(library)
		{
			Assert.notNull(library);
			if (library != null) Assert.equals("alpha", library.getText("text"));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loadFromFile() failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testLoadFromManifestCompletesWithALoadedLibrary(async:Async):Void
	{
		AssetLibrary.loadFromManifest(textManifest(files.directory)).onComplete(function(library)
		{
			Assert.notNull(library);
			if (library != null) Assert.equals("alpha", library.getText("text"));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loadFromManifest() failed: " + error);
			async.done();
		});
	}

	// The changelog: "asset library load errors ... say which bundle or manifest failed to load, and why"
	@:timeout(5000)
	public function testLoadFromFileNamesAMissingManifest(async:Async):Void
	{
		var future:Future<AssetLibrary> = null;

		try
		{
			future = AssetLibrary.loadFromFile(files.path("missing.json"));
		}
		catch (e:Dynamic)
		{
			Assert.fail("loadFromFile() threw rather than failing its future: " + e);
			async.done();
			return;
		}

		future.onComplete(function(library)
		{
			Assert.fail("loadFromFile() completed for a missing manifest, with " + library);
			async.done();
		}).onError(function(error)
		{
			Assert.stringContains("missing.json", Std.string(error), "the error doesn't name the manifest: " + error);
			async.done();
		});
	}

	private function everyType():AssetLibrary
	{
		var assets:Array<Dynamic> = [
			{id: "text", path: "a.txt", size: TEXT_SIZE, type: "TEXT"},
			{id: "binary", path: "data.bin", size: binary.length, type: "BINARY"}
		];

		#if lime_cffi
		assets.push({id: "image", path: "image.png", size: FileSystem.stat(files.path("image.png")).size, type: "IMAGE"});
		assets.push({id: "font", path: "mono.ttf", size: FileSystem.stat(files.path("mono.ttf")).size, type: "FONT"});
		assets.push({id: "sound", path: "tone.wav", size: FileSystem.stat(files.path("tone.wav")).size, type: "SOUND"});
		#end

		return AssetTestFiles.library(files.directory, assets);
	}

	private function textManifest(rootPath:String):AssetManifest
	{
		return AssetTestFiles.manifest(rootPath, [{id: "text", path: "a.txt", size: TEXT_SIZE, type: "TEXT"}]);
	}
	#end

	public function testPathsAreResolvedToTheFileTheyLeadTo():Void
	{
		var paths = [
			"a.txt" => "a.txt",
			"dir//a.txt" => "dir/a.txt",
			"dir\\a.txt" => "dir/a.txt",
			"dir/./a.txt" => "dir/a.txt",
			"dir/../a.txt" => "a.txt",
			"one/two/../../a.txt" => "a.txt",
			"one/two/../three/./a.txt" => "one/three/a.txt",
			"../a.txt" => "../a.txt",
			"../../a.txt" => "../../a.txt",
			"dir/../../a.txt" => "../a.txt",
			"./../a.txt" => "../a.txt",
			"/dir/../a.txt" => "/a.txt",
			"/../a.txt" => "/a.txt",
			"C:/dir/../a.txt" => "C:/a.txt",
			"C:/../a.txt" => "C:/a.txt"
		];

		for (path in paths.keys())
		{
			Assert.equals(paths.get(path), resolved(path), path + " was resolved to " + resolved(path));
		}
	}

	public function testAddressesAreKeptWhole():Void
	{
		var paths = [
			"http://example.com/a.txt" => "http://example.com/a.txt",
			"https://example.com/dir/../a.txt" => "https://example.com/a.txt",
			"https://example.com/dir//a.txt" => "https://example.com/dir/a.txt",
			// There is nothing above the host
			"https://example.com/../a.txt" => "https://example.com/a.txt",
			"https://example.com/a.txt?from=https://example.org/../b//c" => "https://example.com/a.txt?from=https://example.org/../b//c",
			"file:///dir/a.txt" => "file:///dir/a.txt",
			"httpfiles/a//b:c.txt" => "httpfiles/a/b:c.txt"
		];

		for (path in paths.keys())
		{
			Assert.equals(paths.get(path), resolved(path), path + " was resolved to " + resolved(path));
		}
	}

	// unload() set the library's promise to null, so the next load() preloads again, and left the loads load()
	// had started running, so the first of them to report progress, fail or finish threw a null access from
	// its handler (#2544). They are ignored now, and the library loads again
	public function testUnloadingDuringALoadIgnoresTheLoadsItStarted():Void
	{
		#if target.threaded
		// Where the report holds, the null access ends a C++ build, which can't catch it, so it runs in a copy of
		// the application
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testUnloadingDuringALoadIgnoresTheLoadsItStarted", 20);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}
		#end

		var library = new DeferredLibrary(["a", "b", "c"]);
		library.load();
		library.unload();

		try
		{
			library.progress("a", 1, 2);
			library.finish("a", "alpha");
			library.fail("b", "failed");
			library.finish("c", "gamma");
			Assert.pass();
		}
		catch (e:Dynamic)
		{
			Assert.fail("a load that unload() left running threw as it ended: " + e);
		}

		var loaded = false;
		library.load().onComplete(function(_) loaded = true);
		for (id in ["a", "b", "c"]) library.finish(id, id);
		Assert.isTrue(loaded, "the library didn't load again after unload()");
	}

	private static function resolved(path:String):String
	{
		var manifest = new lime.utils.AssetManifest();
		manifest.assets = [{id: "a", path: path, type: "TEXT"}];

		// On HTML5 a path ends in the version, which makes a browser load it again
		var version = lime.utils.Assets.cache.version;
		lime.utils.Assets.cache.version = 0;
		var library = lime.utils.AssetLibrary.fromManifest(manifest);
		lime.utils.Assets.cache.version = version;

		return library.getPath("a");
	}

	#if (js && html5)
	// A bundle keeps its images as bytes and decodes one when it is asked for, and isLocal() reported an image
	// local once its bytes were there. Image.fromBytes() decodes in the browser later, so the image a synchronous
	// getter took was 0x0, and that empty image was cached (#2534). An image reported local once the library has
	// loaded is one a getter can have, decoded: either it isn't reported local, or load() decoded it
	@:timeout(5000)
	public function testABundledImageReportedLocalIsDecoded(async:Async):Void
	{
		var manifest = new lime.utils.AssetManifest();
		manifest.name = "bundle";
		manifest.assets = [{id: "image", path: "image.png", size: 0, type: "IMAGE"}];

		// A 1x1 PNG
		var png = haxe.crypto.Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==");
		var bundle = new lime.utils.AssetBundle();
		bundle.data.set("library.json", haxe.io.Bytes.ofString(manifest.serialize()));
		bundle.data.set("image.png", png);
		bundle.paths = ["library.json", "image.png"];

		var library = lime.utils.AssetLibrary.fromBundle(bundle);
		Assert.notNull(library);
		if (library == null)
		{
			async.done();
			return;
		}
		Assert.isTrue(library.exists("image", "IMAGE"), "the bundle's library has no image");

		library.load().onComplete(function(_)
		{
			var local = library.isLocal("image", "IMAGE");
			var image = local ? library.getImage("image") : null;
			var size = image != null ? image.width + "x" + image.height : "null";
			Assert.isTrue(!local || size == "1x1", "an image reported local once the library loaded gave " + size + " where it is 1x1");
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}
	#end
}

// A library of text assets to preload, whose loads report progress, fail or finish when the test says
private class DeferredLibrary extends lime.utils.AssetLibrary
{
	private var loads:Map<String, lime.app.Promise<String>> = new Map();

	public function new(ids:Array<String>)
	{
		super();

		for (id in ids)
		{
			types.set(id, TEXT);
			preload.set(id, true);
		}
	}

	override public function loadText(id:String):lime.app.Future<String>
	{
		var promise = new lime.app.Promise<String>();
		loads.set(id, promise);
		return promise.future;
	}

	public function progress(id:String, loaded:Int, total:Int):Void
	{
		loads.get(id).progress(loaded, total);
	}

	public function finish(id:String, text:String):Void
	{
		loads.get(id).complete(text);
	}

	public function fail(id:String, error:String):Void
	{
		loads.get(id).error(error);
	}
}
