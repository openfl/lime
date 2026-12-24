package utils;

#if sys
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.zip.Entry;
import haxe.zip.Writer;
import lime.app.Future;
import lime.utils.AssetBundle;
import lime.utils.AssetLibrary;
import lime.utils.AssetManifest;
import lime.utils.AssetType;
import lime.utils.Assets;
import sys.FileSystem;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	An asset bundle is a zip file. With a library.json manifest in it, its files
	are the assets the manifest lists; without one, each file is an asset of its
	own path.
**/
class AssetBundleTest extends Test
{
	#if sys
	private static inline var NAME = "bundletest";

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
		files = new AssetTestFiles("bundle");

		binary = Bytes.alloc(1000);
		for (i in 0...binary.length)
		{
			binary.set(i, (i * 7) & 0xFF);
		}
	}

	public function teardownClass():Void
	{
		files.remove();
	}

	public function teardown():Void
	{
		@:privateAccess Assets.bundlePaths.remove(NAME);
		if (Assets.hasLibrary(NAME)) Assets.unloadLibrary(NAME);
	}

	public function testBundlesGiveTheirFilesByPath():Void
	{
		assertGivesItsFiles(false);
	}

	public function testCompressedBundlesGiveTheirFilesDecompressed():Void
	{
		assertGivesItsFiles(true);
	}

	public function testBundleLibrariesHaveTheAssetsTheirManifestLists():Void
	{
		for (compressed in [false, true])
		{
			var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(withManifest(compressed)));
			Assert.notNull(library);
			if (library == null) continue;

			Assert.isTrue(library.exists("text", AssetType.TEXT));
			Assert.isTrue(library.exists("binary", AssetType.BINARY));
			Assert.isFalse(library.exists("text", AssetType.FONT));
			Assert.equals("alpha", library.getText("text"));
			Assert.isTrue(AssetTestFiles.sameBytes(binary, library.getBytes("binary")), "the bundle's asset gave other bytes");
			Assert.contains("text", library.list(AssetType.TEXT));
			Assert.contains("binary", library.list(AssetType.BINARY));
		}
	}

	#if (lime_cffi && !macro)
	// A bundle's images, sounds and fonts are decoded as they are asked for, as a manifest's are
	public function testBundleAssetsAreDecodedWhenAskedFor():Void
	{
		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(withMedia(false)));
		Assert.notNull(library);
		if (library == null) return;

		Assert.isFalse(@:privateAccess library.cachedImages.exists("image"), "the image was decoded before it was asked for");
		Assert.isFalse(@:privateAccess library.cachedAudioBuffers.exists("sound"), "the sound was decoded before it was asked for");
		Assert.isFalse(@:privateAccess library.cachedFonts.exists("font"), "the font was decoded before it was asked for");
		Assert.isTrue(library.isLocal("image", AssetType.IMAGE));

		var image = library.getImage("image");
		Assert.notNull(image);
		if (image != null) Assert.isTrue(image.width > 0 && image.height > 0);
		Assert.equals(image, library.getImage("image"), "the image was decoded again");

		var sound = library.getAudioBuffer("sound");
		Assert.notNull(sound);
		if (sound != null) Assert.notNull(sound.data, "the sound was not decoded");

		var font = library.getFont("font");
		Assert.notNull(font);
		if (font != null) Assert.isTrue(font.getGlyphs("A").length > 0);
	}

	// Decoding a bundled image or font removed its bytes, and getBytes() then looked for a file at its path,
	// which a bundled asset doesn't have, so it gave the bytes before the asset was shown and null after (#2539).
	// loadBytes() asked for a file at that path too
	@:timeout(30000)
	public function testABundledImageOrFontKeepsItsBytesOnceDecoded(async:Async):Void
	{
		#if target.threaded
		// Where the report holds, the C++ build ends there, so it runs in a copy of the application
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testABundledImageOrFontKeepsItsBytesOnceDecoded", 20);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			async.done();
			return;
		}
		#end

		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(withMedia(false)));
		Assert.notNull(library);
		if (library == null)
		{
			async.done();
			return;
		}

		var ids = ["image", "font"];
		var loading = ids.length;
		function loaded():Void
		{
			if (--loading == 0) async.done();
		}

		for (id in ids)
		{
			var before = library.getBytes(id);
			Assert.notNull(before, "the " + id + "'s bytes before it was decoded");

			var decoded:Dynamic = (id == "image") ? library.getImage(id) : library.getFont(id);
			Assert.notNull(decoded, "the " + id + " didn't decode");

			var after = library.getBytes(id);
			Assert.notNull(after, "the " + id + "'s bytes once it was decoded");
			if (before != null && after != null) Assert.equals(before.length, after.length, "the " + id + "'s bytes changed");

			var length = before != null ? before.length : -1;
			library.loadBytes(id).onComplete(function(bytes)
			{
				Assert.equals(length, bytes != null ? bytes.length : -1, "the " + id + "'s bytes from loadBytes() once it was decoded");
				loaded();
			}).onError(function(error)
			{
				Assert.fail("loadBytes() of the " + id + " once it was decoded failed with " + error);
				loaded();
			});
		}
	}

	// loadImage() and loadFont() cached whatever decoding gave, which is null for bytes that don't decode, and
	// dropped the bytes, so the load completed with null and every later one gave that null without trying
	// again (#2536). A failed decode fails the load, caches nothing and keeps the bytes, as the getters do.
	// The image decodes on FutureWork's one thread, which a test before may still hold for a while
	@:timeout(5000)
	public function testABundledImageOrFontThatDoesNotDecodeFailsItsLoad(async:Async):Void
	{
		var manifest = new AssetManifest();
		manifest.name = "bundle";
		manifest.assets = [
			{id: "image", path: "image.png", size: 11, type: "IMAGE"},
			{id: "font", path: "font.ttf", size: 10, type: "FONT"}
		];

		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(zip([
			"library.json" => Bytes.ofString(manifest.serialize()),
			"image.png" => Bytes.ofString("not a png!!"),
			"font.ttf" => Bytes.ofString("not a font")
		], false)));
		Assert.notNull(library);
		if (library == null)
		{
			async.done();
			return;
		}

		function after(id:String, next:Void->Void):Void
		{
			var cache:Map<String, Dynamic> = id == "image" ? cast @:privateAccess library.cachedImages : cast @:privateAccess library.cachedFonts;
			Assert.isFalse(cache.exists(id), "the " + id + " that doesn't decode was cached");
			Assert.notNull(library.getBytes(id), "the " + id + "'s bytes were dropped");
			next();
		}

		function check(id:String, future:Future<Dynamic>, next:Void->Void):Void
		{
			future.onComplete(function(value)
			{
				Assert.fail("the " + id + " that doesn't decode loaded, as " + value);
				after(id, next);
			}).onError(function(_) after(id, next));
		}

		check("image", cast library.loadImage("image"), function()
		{
			check("font", cast library.loadFont("font"), function() async.done());
		});
	}

	// Music streams from the bundle's bytes rather than being decoded whole
	@:timeout(5000)
	public function testBundleMusicStreams(async:Async):Void
	{
		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(withMedia(false)));
		Assert.notNull(library);
		if (library == null)
		{
			async.done();
			return;
		}

		var stream = library.getAudioBufferStream("music");
		Assert.notNull(stream);
		if (stream != null) Assert.isNull(stream.data, "the music was decoded whole");

		library.loadAudioBufferStream("music").onComplete(function(buffer)
		{
			Assert.notNull(buffer);
			if (buffer != null) Assert.isNull(buffer.data, "the music was decoded whole");
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loading the music as a stream failed: " + error);
			async.done();
		});
	}

	// Assets marked to preload are decoded by load(), the rest are left
	@:timeout(5000)
	public function testBundleAssetsMarkedToPreloadAreDecodedAtLoad(async:Async):Void
	{
		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(withMedia(true)));
		Assert.notNull(library);
		if (library == null)
		{
			async.done();
			return;
		}

		library.load().onComplete(function(_)
		{
			Assert.isTrue(@:privateAccess library.cachedImages.exists("image"), "the image marked to preload was not decoded");
			Assert.isFalse(@:privateAccess library.cachedFonts.exists("font"), "the font was decoded though not marked to preload");
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loading the library failed: " + error);
			async.done();
		});
	}

	private function withMedia(preloadImage:Bool):Bytes
	{
		var image = sys.io.File.getBytes("assets/image-rgba.png");
		var sound = sys.io.File.getBytes("assets/tone.wav");
		var music = sys.io.File.getBytes("assets/tone.ogg");
		var font = sys.io.File.getBytes("assets/mono.ttf");

		var manifest = new AssetManifest();
		manifest.name = "bundle";
		manifest.assets = [
			{id: "image", path: "image.png", size: image.length, type: "IMAGE", preload: preloadImage},
			{id: "sound", path: "tone.wav", size: sound.length, type: "SOUND"},
			{id: "music", path: "tone.ogg", size: music.length, type: "MUSIC"},
			{id: "font", path: "mono.ttf", size: font.length, type: "FONT"}
		];

		return zip([
			"library.json" => Bytes.ofString(manifest.serialize()),
			"image.png" => image,
			"tone.wav" => sound,
			"tone.ogg" => music,
			"mono.ttf" => font
		], true);
	}
	#end

	public function testBundlesWithoutAManifestHaveEachFileAsAnAsset():Void
	{
		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(zip(["a.txt" => Bytes.ofString("alpha"), "dir/data.bin" => binary], false)));
		Assert.notNull(library);
		if (library == null) return;

		Assert.isTrue(library.exists("a.txt", null));
		Assert.isTrue(library.exists("dir/data.bin", null));
		Assert.isTrue(AssetTestFiles.sameBytes(Bytes.ofString("alpha"), library.getBytes("a.txt")));
		Assert.isTrue(AssetTestFiles.sameBytes(binary, library.getBytes("dir/data.bin")));
	}

	public function testBundlesReadFromFiles():Void
	{
		var path = files.write("file.zip", withManifest(true));
		var bundle = AssetBundle.fromFile(path);

		Assert.notNull(bundle);
		if (bundle == null) return;

		var library = AssetLibrary.fromBundle(bundle);
		Assert.notNull(library);
		if (library != null) Assert.equals("alpha", library.getText("text"));
	}

	public function testReadingABundleFromAFileLetsGoOfTheFile():Void
	{
		var path = files.write("released.zip", withManifest(false));
		Assert.notNull(AssetBundle.fromFile(path));

		// Windows doesn't delete a file that is still open
		try
		{
			FileSystem.deleteFile(path);
		}
		catch (e:Dynamic) {}

		Assert.isFalse(FileSystem.exists(path), "the bundle's file is still open after fromFile()");
	}

	@:timeout(5000)
	public function testBundlesLoadFromFiles(async:Async):Void
	{
		var path = files.write("loaded.zip", withManifest(true));

		AssetBundle.loadFromFile(path).onComplete(function(bundle)
		{
			Assert.notNull(bundle);
			if (bundle != null) Assert.isTrue(AssetTestFiles.sameBytes(binary, bundle.data.get("data.bin")));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loadFromFile() failed: " + error);
			async.done();
		});
	}

	public function testBytesThatAreNotAZipGiveNoBundle():Void
	{
		var bundle:AssetBundle = null;

		try
		{
			bundle = AssetBundle.fromBytes(Bytes.ofString("this is not a zip file"));
		}
		catch (e:Dynamic)
		{
			Assert.fail("fromBytes() threw: " + e);
			return;
		}

		Assert.isNull(bundle);
	}

	public function testAMissingFileGivesNoBundle():Void
	{
		var bundle:AssetBundle = null;

		try
		{
			bundle = AssetBundle.fromFile(files.path("missing.zip"));
		}
		catch (e:Dynamic)
		{
			Assert.fail("fromFile() threw: " + e);
			return;
		}

		Assert.isNull(bundle);
	}

	@:timeout(5000)
	public function testLoadingAMissingFileFails(async:Async):Void
	{
		AssetBundle.loadFromFile(files.path("missing.zip")).onComplete(function(bundle)
		{
			Assert.fail("loadFromFile() completed for a missing file, with " + bundle);
			async.done();
		}).onError(function(error)
		{
			Assert.notNull(error);
			async.done();
		});
	}

	// ManifestResources registers a bundle that isn't embedded by its path, for Assets.loadLibrary()
	@:timeout(5000)
	public function testRegisteredBundlesLoadAsLibraries(async:Async):Void
	{
		@:privateAccess Assets.bundlePaths.set(NAME, files.write("registered.zip", withManifest(true)));

		Assets.loadLibrary(NAME).onComplete(function(library)
		{
			Assert.notNull(library);
			Assert.equals(library, Assets.getLibrary(NAME));
			Assert.equals("alpha", Assets.getText(NAME + ":text"));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loadLibrary() failed: " + error);
			async.done();
		});
	}

	// The changelog: "asset library load errors ... say which bundle or manifest failed to load, and why"
	@:timeout(5000)
	public function testAMissingBundleIsNamedWhenItsLibraryFails(async:Async):Void
	{
		var path = files.path("missing.zip");
		assertLibraryFails(path, "missing.zip", async);
	}

	@:timeout(5000)
	public function testLoadingBytesThatAreNotAZipFails(async:Async):Void
	{
		var future:Future<AssetBundle> = null;

		try
		{
			future = AssetBundle.loadFromBytes(Bytes.ofString("this is not a zip file"));
		}
		catch (e:Dynamic)
		{
			Assert.fail("loadFromBytes() threw rather than failing its future: " + e);
			async.done();
			return;
		}

		future.onComplete(function(bundle)
		{
			Assert.fail("loadFromBytes() completed for bytes that aren't a zip, with " + bundle);
			async.done();
		}).onError(function(error)
		{
			Assert.notNull(error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testABrokenBundleIsNamedWhenItsLibraryFails(async:Async):Void
	{
		// loadFromFile() reads the bundle with loadFromBytes(), from the application's event loop,
		// where what it throws ends the application
		try
		{
			AssetBundle.loadFromBytes(Bytes.ofString("this is not a zip file"));
		}
		catch (e:Dynamic)
		{
			Assert.fail("a bundle that isn't a zip throws out of loadFromBytes(), so loading it from a file or as a library would end the application: " + e);
			async.done();
			return;
		}

		var path = files.writeText("broken.zip", "this is not a zip file");
		assertLibraryFails(path, "broken.zip", async);
	}

	// A bundle has no file of its own for an asset, so what getBytes() gives, loadBytes() has to as well
	@:timeout(5000)
	public function testABundledTextLoadsAsBytes(async:Async):Void
	{
		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(withManifest(false)));

		library.loadBytes("text").onComplete(function(bytes)
		{
			Assert.isTrue(AssetTestFiles.sameBytes(Bytes.ofString("alpha"), bytes), "the text was loaded as other bytes");
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loadBytes() failed for a bundled text that getBytes() gives: " + error);
			async.done();
		});
	}

	// The manifest can name a file the bundle doesn't have
	public function testAnAssetMissingFromItsBundleGivesNull():Void
	{
		var manifest = AssetTestFiles.manifest(null, [{id: "text", path: "gone.txt", type: "TEXT"}, {id: "binary", path: "gone.bin", type: "BINARY"}]);
		var library = AssetLibrary.fromBundle(AssetBundle.fromBytes(zip(["library.json" => Bytes.ofString(manifest.serialize())], false)));

		Assert.isNull(library.getText("text"));
		Assert.isNull(library.getBytes("text"));
		Assert.isNull(library.getBytes("binary"));
		Assert.isNull(library.getText("binary"));
	}

	private function assertLibraryFails(path:String, named:String, async:Async, ?pos:haxe.PosInfos):Void
	{
		@:privateAccess Assets.bundlePaths.set(NAME, path);

		// What the bundle fails with on its own
		var why:Dynamic = null;
		var cause = AssetBundle.loadFromFile(path);
		cause.onError(function(error) why = error);

		function check():Void
		{
			var future:Future<AssetLibrary> = null;

			try
			{
				future = Assets.loadLibrary(NAME);
			}
			catch (e:Dynamic)
			{
				Assert.fail("loadLibrary() threw rather than failing its future: " + e, pos);
				async.done();
				return;
			}

			future.onComplete(function(library)
			{
				Assert.fail("loadLibrary() completed for a bundle that can't load", pos);
				async.done();
			}).onError(function(error)
			{
				var message = Std.string(error);
				Assert.stringContains(named, message, "the error doesn't name the bundle: " + message, pos);
				Assert.isFalse(message.indexOf("There is no asset library") == 0, "the error blames the library's name: " + message, pos);

				if (why != null)
				{
					Assert.stringContains(Std.string(why), message, "the error doesn't say why (" + why + "): " + message, pos);
				}

				async.done();
			});
		}

		cause.onComplete(function(_) check()).onError(function(_) check());
	}

	private function assertGivesItsFiles(compressed:Bool, ?pos:haxe.PosInfos):Void
	{
		var bundle = AssetBundle.fromBytes(zip(["a.txt" => Bytes.ofString("alpha"), "dir/data.bin" => binary], compressed));
		Assert.notNull(bundle, pos);
		if (bundle == null) return;

		Assert.contains("a.txt", bundle.paths, pos);
		Assert.contains("dir/data.bin", bundle.paths, pos);
		Assert.isTrue(AssetTestFiles.sameBytes(Bytes.ofString("alpha"), bundle.data.get("a.txt")), "a.txt was given other bytes", pos);
		Assert.isTrue(AssetTestFiles.sameBytes(binary, bundle.data.get("dir/data.bin")), "dir/data.bin was given other bytes", pos);
	}

	private function withManifest(compressed:Bool):Bytes
	{
		var manifest = new AssetManifest();
		manifest.name = "bundle";
		manifest.assets = [
			{id: "text", path: "a.txt", size: 5, type: "TEXT"},
			{id: "binary", path: "data.bin", size: binary.length, type: "BINARY"}
		];

		return zip(["library.json" => Bytes.ofString(manifest.serialize()), "a.txt" => Bytes.ofString("alpha"), "data.bin" => binary], compressed);
	}

	private static function zip(contents:Map<String, Bytes>, compressed:Bool):Bytes
	{
		var entries = new List<Entry>();

		for (name in contents.keys())
		{
			var data = contents.get(name);
			var entry:Entry = {
				fileName: name,
				fileSize: data.length,
				fileTime: Date.now(),
				compressed: false,
				dataSize: data.length,
				data: data,
				crc32: Crc32.make(data)
			};

			if (compressed) haxe.zip.Tools.compress(entry, 9);
			entries.add(entry);
		}

		var output = new BytesOutput();
		new Writer(output).write(entries);
		return output.getBytes();
	}
	#end
}
