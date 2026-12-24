package utils;

#if sys
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import lime.app.Future;
import lime.utils.AssetLibrary;
import lime.utils.AssetManifest;
import lime.utils.AssetType;
import lime.utils.Assets;
import lime.utils.Bytes as LimeBytes;
import lime.utils.CompressionAlgorithm;
import lime.utils.PackedAssetLibrary;
#if lime_cffi
import lime.graphics.Image;
import lime.graphics.ImageFileFormat;
#end
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	A packed library keeps its assets in one file, which the command-line tools
	write as "lime-asset-pack" followed by each asset, compressed one by one for
	the deflate and gzip types. Its manifest names lime.utils.PackedAssetLibrary,
	with the pack's path and type as arguments, and gives each asset's position
	and length in the pack.
**/
class PackedAssetLibraryTest extends Test
{
	#if sys
	private static inline var NAME = "packedtest";

	private var binary:Bytes;
	private var files:AssetTestFiles;
	#if lime_cffi
	private var png:Bytes;
	#end
	#end

	public function new()
	{
		super();
	}

	#if sys
	public function setupClass():Void
	{
		files = new AssetTestFiles("packed");

		binary = Bytes.alloc(3000);
		for (i in 0...binary.length)
		{
			binary.set(i, (i * 13) & 0xFF);
		}

		#if lime_cffi
		png = new Image(null, 0, 0, 4, 5, 0x00FF00FF).encode(PNG);
		#end
	}

	public function teardownClass():Void
	{
		files.remove();
	}

	public function teardown():Void
	{
		if (Assets.hasLibrary(NAME)) Assets.unloadLibrary(NAME);
	}

	public function testPackedManifestsMakePackedLibraries():Void
	{
		Assert.isOfType(AssetLibrary.fromManifest(pack("made.pak", "pak")), PackedAssetLibrary);
		Assert.isOfType(PackedAssetLibrary.fromManifest(pack("made.pak", "pak")), PackedAssetLibrary);
	}

	@:timeout(5000)
	public function testUncompressedPacksRead(async:Async):Void
	{
		assertReads(pack("plain.pak", "pak"), async);
	}

	@:timeout(5000)
	public function testPackTypePacksRead(async:Async):Void
	{
		assertReads(pack("plain.pack", "pack"), async);
	}

	#if windows
	@:timeout(5000)
	public function testPacksOnANetworkShareRead(async:Async):Void
	{
		var manifest = pack("share.pak", "pak");
		manifest.rootPath = files.share();

		if (manifest.rootPath == null)
		{
			trace("Skipped, as this computer doesn't share its drives");
			Assert.pass();
			async.done();
			return;
		}

		assertReads(manifest, async);
	}
	#end

	@:timeout(5000)
	public function testDeflatePacksRead(async:Async):Void
	{
		assertReads(pack("deflate.pak", "deflate"), async);
	}

	@:timeout(5000)
	public function testGzipPacksRead(async:Async):Void
	{
		assertReads(pack("gzip.pak", "gzip"), async);
	}

	// The tools write "zip" libraries as "deflate", and the library reads "zip" as "deflate" too
	@:timeout(5000)
	public function testZipPacksRead(async:Async):Void
	{
		assertReads(pack("zip.pak", "zip"), async);
	}

	@:timeout(5000)
	public function testATrailingSlashOnTheRootPathIsAllowed(async:Async):Void
	{
		var manifest = pack("slash.pak", "pak");
		manifest.rootPath += "/";
		assertReads(manifest, async);
	}

	@:timeout(5000)
	public function testPackedLibrariesReportLoadProgress(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("progress.pak", "pak"));
		var progress = [];

		library.load().onProgress(function(loaded, total) progress.push({loaded: loaded, total: total})).onComplete(function(_)
		{
			Assert.isTrue(progress.length > 0, "load() reported no progress");

			if (progress.length > 0)
			{
				var last = progress[progress.length - 1];
				Assert.isTrue(last.total > 0, "load() reported progress out of " + last.total);
				Assert.equals(last.total, last.loaded, "load() completed at " + last.loaded + "/" + last.total);
			}

			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	// Loading the pack first, or failing the future, but not throwing out of a loader
	@:timeout(5000)
	public function testLoadingAnAssetBeforeItsPackDoesNotThrow(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("early.pak", "deflate"));
		var future:Future<String> = null;

		try
		{
			future = library.loadText("text");
		}
		catch (e:Dynamic)
		{
			Assert.fail("loadText() threw before the library was loaded: " + e);
			async.done();
			return;
		}

		future.onComplete(function(text)
		{
			Assert.equals("alpha", text);
			async.done();
		}).onError(function(error)
		{
			Assert.notNull(error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testPackedLibrariesLoadFromManifestBytes(async:Async):Void
	{
		var manifest = pack("bytes.pak", "deflate");
		var rootPath = manifest.rootPath;
		manifest.rootPath = null;

		var library = PackedAssetLibrary.fromBytes(Bytes.ofString(manifest.serialize()), rootPath);
		Assert.notNull(library);
		if (library == null)
		{
			async.done();
			return;
		}

		library.load().onComplete(function(_)
		{
			Assert.equals("alpha", library.getText("text"));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testPackedAssetsAreFoundThroughAssets(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("assets.pak", "pak"));
		Assets.registerLibrary(NAME, library);

		Assets.loadLibrary(NAME).onComplete(function(_)
		{
			Assert.isTrue(Assets.exists(NAME + ":text", TEXT));
			Assert.equals("alpha", Assets.getText(NAME + ":text"));
			Assert.isTrue(AssetTestFiles.sameBytes(binary, Assets.getBytes(NAME + ":binary")));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("loadLibrary() failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testAMissingPackIsNamedWhenItFailsToLoad(async:Async):Void
	{
		var manifest = pack("present.pak", "pak");
		manifest.libraryArgs = ["lib/absent.pak", "pak"];

		AssetLibrary.fromManifest(manifest).load().onComplete(function(_)
		{
			Assert.fail("load() completed without its pack");
			async.done();
		}).onError(function(error)
		{
			Assert.stringContains("absent.pak", Std.string(error), "the error doesn't name the pack: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testUnloadReleasesTheCachedAssetsAndThePack(async:Async):Void
	{
		var manifest = pack("unload.pak", "pak");
		var packPath:String = manifest.libraryArgs[0];

		// Preloaded assets are cached as the library loads
		for (asset in manifest.assets)
		{
			Reflect.setField(asset, "preload", true);
		}

		var library = AssetLibrary.fromManifest(manifest);

		library.load().onComplete(function(_)
		{
			// Until it's unloaded, a getter gives what the library cached, and the pack is kept under its own path
			var bytes = library.getBytes("binary");
			var packed = library.getBytes(packPath);
			Assert.isTrue(bytes != null && bytes == library.getBytes("binary"), "the bytes were not cached as the library loaded");
			Assert.isTrue(packed != null && packed == library.getBytes(packPath), "the pack was not kept as the library loaded");
			#if lime_cffi
			var image = library.getImage("image");
			Assert.isTrue(image != null && image == library.getImage("image"), "the image was not cached as the library loaded");
			#end

			library.unload();

			// AssetLibrary.unload() clears its caches, so a getter may read an asset again, but not give what was cached
			var kept = [];
			if (getQuietly(function() return library.getBytes("binary")) == bytes) kept.push("the bytes");
			if (getQuietly(function() return library.getBytes(packPath)) == packed) kept.push("the pack");
			#if lime_cffi
			if (getQuietly(function() return library.getImage("image")) == image) kept.push("the image");
			#end

			Assert.equals("", kept.join(", "), "unload() kept " + kept.join(", "));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	// An asset is local where a getter gives it now, as for every other library, where an id the library
	// doesn't have, or doesn't have as that type, is not local (CHANGELOG 8.4.0: "isLocal() and
	// Assets.list() giving ids that don't work")
	@:timeout(5000)
	public function testOnlyWhatThePackHoldsIsLocal(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("local.pak", "deflate"));
		Assets.registerLibrary(NAME, library);

		library.load().onComplete(function(_)
		{
			Assert.isTrue(library.isLocal("text", AssetType.TEXT), "the packed text isn't local");
			Assert.isFalse(library.isLocal("missing", null), "an id the pack doesn't hold is local");
			Assert.isFalse(library.isLocal("missing", AssetType.TEXT), "an id the pack doesn't hold is local as text");
			Assert.isFalse(library.isLocal("text", AssetType.IMAGE), "the packed text is local as an image");
			Assert.isFalse(Assets.isLocal(NAME + ":missing"), "Assets.isLocal() gives an id the pack doesn't hold");
			async.done();
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	// Asked for an id it doesn't have, a loaded packed library gives nothing, as other libraries do, and its
	// loaders fail rather than throwing
	@:timeout(5000)
	public function testAnIdThePackDoesNotHoldGivesNothing(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("unknown.pak", "deflate"));

		library.load().onComplete(function(_)
		{
			Assert.isNull(getOrThrown(function() return library.getBytes("missing")), "getBytes()");
			Assert.isNull(getOrThrown(function() return library.getText("missing")), "getText()");

			var future:Future<String> = null;

			try
			{
				future = library.loadText("missing");
			}
			catch (e:Dynamic)
			{
				Assert.fail("loadText() of an id the pack doesn't hold threw " + e);
				async.done();
				return;
			}

			future.onComplete(function(text)
			{
				Assert.isNull(text, "loadText() of an id the pack doesn't hold gave " + text);
				async.done();
			}).onError(function(_)
			{
				Assert.pass();
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	// A pack shorter than its manifest says, as a download cut short or a stale .pak beside a newer manifest
	// gives, made reading an asset throw from inside the pack's completion listener, so the preloads after
	// it never started and load() neither completed nor failed (#2558). It fails the load instead
	@:timeout(5000)
	public function testAPackShorterThanItsManifestFailsTheLoad(async:Async):Void
	{
		#if target.threaded
		// Where the report holds, the throw comes from inside the pack's completion listener and ends the
		// application, so the test runs itself in a copy of it, which can't take the rest of the run with it
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testAPackShorterThanItsManifestFailsTheLoad");
			Assert.equals("ok", result, "in a copy of the application, " + result);
			async.done();
			return;
		}
		#end

		var manifest = shortPack("short-preloaded.pak");
		for (asset in manifest.assets) asset.preload = true;

		var library = AssetLibrary.fromManifest(manifest);
		var future:Future<AssetLibrary> = null;
		// A waiter queued while the pack loads, past its end, which the issue's third case is about (a
		// preloaded sound is one too, through loadAudioBuffer())
		var waiter:Future<lime.utils.Bytes> = null;

		try
		{
			future = library.load();
			waiter = library.loadBytes("binary");
		}
		catch (e:Dynamic)
		{
			Assert.fail("load() of a short pack, or loadBytes() while it loaded, threw " + e);
			async.done();
			return;
		}

		var settled = 0;
		function done():Void
		{
			if (++settled == 2) async.done();
		}

		future.onComplete(function(_)
		{
			Assert.fail("load() completed, though its pack doesn't hold what the manifest says");
			done();
		}).onError(function(_)
		{
			Assert.pass();
			done();
		});

		waiter.onComplete(function(bytes)
		{
			Assert.fail("loadBytes() asked for while the pack loaded gave " + bytes + " for an asset past its end");
			done();
		}).onError(function(_)
		{
			Assert.pass();
			done();
		});
	}

	// The same with the pack at hand: a pack in the library's cache is read inside load(), so the throw came
	// out of load() itself, into its caller (#2558)
	@:timeout(5000)
	public function testAPackAtHandShorterThanItsManifestFailsTheLoad(async:Async):Void
	{
		var manifest = shortPack("short-at-hand.pak");
		for (asset in manifest.assets) asset.preload = true;

		var library:PackedAssetLibrary = cast AssetLibrary.fromManifest(manifest);
		@:privateAccess library.cachedBytes.set(@:privateAccess library.id, sys.io.File.getBytes(files.path(manifest.libraryArgs[0])));
		var future:Future<AssetLibrary> = null;

		try
		{
			future = library.load();
		}
		catch (e:Dynamic)
		{
			Assert.fail("load() of a short pack at hand threw " + e);
			async.done();
			return;
		}

		future.onComplete(function(_)
		{
			Assert.fail("load() completed, though its pack doesn't hold what the manifest says");
			async.done();
		}).onError(function(_)
		{
			Assert.pass();
			async.done();
		});
	}

	// And an asset the pack doesn't hold all of fails its own load, and the getters give null (#2558)
	@:timeout(5000)
	public function testAnAssetPastTheEndOfItsPackFailsItsLoad(async:Async):Void
	{
		assertTheBinaryFailsToLoad(AssetLibrary.fromManifest(shortPack("short.pak")), "an asset past the end of its pack", async);
	}

	// And a damaged compressed asset fails its own load (#2558). The throw the report names is pako's, on HTML5,
	// where this class doesn't run: on native, decompress() gives null, which loadBytes() completed with
	@:timeout(5000)
	public function testADamagedCompressedAssetFailsItsLoad(async:Async):Void
	{
		var manifest = pack("damaged.pak", "gzip");
		var bytes = sys.io.File.getBytes(files.path("lib/damaged.pak"));

		for (asset in manifest.assets)
		{
			// Its deflate data and trailer zeroed, after the 10 bytes of its gzip header
			if (asset.id == "binary") bytes.fill(Std.int(asset.position) + 10, Std.int(asset.length) - 10, 0);
		}

		files.write("lib/damaged.pak", bytes);
		assertTheBinaryFailsToLoad(AssetLibrary.fromManifest(manifest), "a damaged compressed asset", async);
	}

	// unload() while the pack was loading left its read to finish into a library with no promise, and its
	// completion listener threw at the null promise (#2544). A packed library has an unload() and an
	// __assetLoaded() of its own
	@:timeout(10000)
	public function testUnloadingWhileThePackLoadsLeavesTheNextLoadWorking(async:Async):Void
	{
		#if target.threaded
		// Where the report holds, the throw comes from the pack's completion listener, which ends the
		// application, so the test runs itself in a copy of it
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testUnloadingWhileThePackLoadsLeavesTheNextLoadWorking");
			Assert.equals("ok", result, "in a copy of the application, " + result);
			async.done();
			return;
		}
		#end

		var library:PackedAssetLibrary = cast AssetLibrary.fromManifest(pack("unload-loading.pak", "pak"));

		try
		{
			library.load();
			library.unload();
		}
		catch (e:Dynamic)
		{
			Assert.fail("load() then unload() threw " + e);
			async.done();
			return;
		}

		// Until the first read of the pack has finished into the unloaded library, whose completion keeps the
		// pack before anything else, or 2 s pass, as a fix may keep nothing from a read it drops. A load() made
		// while the first read was still going would take its completion for its own, and pass
		var end = haxe.Timer.stamp() + 2;
		var timer = new haxe.Timer(20);
		timer.run = function()
		{
			if (!@:privateAccess library.cachedBytes.exists(@:privateAccess library.id) && haxe.Timer.stamp() < end) return;
			timer.stop();

			library.load().onComplete(function(_)
			{
				Assert.equals("alpha", getOrThrown(function() return library.getText("text")), "the library loaded again");
				async.done();
			}).onError(function(error)
			{
				Assert.fail("load() after an unload() during a load failed: " + error);
				async.done();
			});
		};
	}

	// The library loads, as nothing is preloaded, and its binary asset's getter gives null and its loader fails
	private static function assertTheBinaryFailsToLoad(library:AssetLibrary, what:String, async:Async, ?pos:haxe.PosInfos):Void
	{
		library.load().onComplete(function(_)
		{
			Assert.isNull(getOrThrown(function() return library.getBytes("binary")), "getBytes() of " + what, pos);

			var future:Future<lime.utils.Bytes> = null;

			try
			{
				future = library.loadBytes("binary");
			}
			catch (e:Dynamic)
			{
				Assert.fail("loadBytes() of " + what + " threw " + e, pos);
				async.done();
				return;
			}

			future.onComplete(function(bytes)
			{
				Assert.fail("loadBytes() of " + what + " gave " + bytes, pos);
				async.done();
			}).onError(function(_)
			{
				Assert.pass();
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("load() failed, though nothing was preloaded: " + error, pos);
			async.done();
		});
	}

	// A pack whose file stops partway through its second asset
	private function shortPack(name:String):AssetManifest
	{
		var manifest = pack(name, "pak");
		var full = sys.io.File.getBytes(files.path("lib/" + name));
		files.write("lib/" + name, full.sub(0, "lime-asset-pack".length + 5 + 10));
		return manifest;
	}

	#if lime_cffi
	// Sounds are packed as other assets are, as their files, and decoded when asked for
	@:timeout(5000)
	public function testAPackedSoundIsDecoded(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("sound.pak", "deflate"));

		library.load().onComplete(function(_)
		{
			Assert.isTrue(library.exists("sound", AssetType.SOUND));
			assertTheTone(library.getAudioBuffer("sound"), "getAudioBuffer()");

			library.loadAudioBuffer("sound").onComplete(function(buffer)
			{
				assertTheTone(buffer, "loadAudioBuffer()");
				async.done();
			}).onError(function(error)
			{
				Assert.fail("loadAudioBuffer() failed: " + error);
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error);
			async.done();
		});
	}

	// Assets.getAudioBufferStream() "Gets a sound that is decoded as it plays" from any library that holds it,
	// as CHANGELOG 8.4.0 adds it for streamed sound assets: a packed sound streams from its bytes in the pack
	@:timeout(5000)
	public function testAPackedSoundStreams(async:Async):Void
	{
		var library = AssetLibrary.fromManifest(pack("stream.pak", "deflate"));
		Assets.registerLibrary(NAME, library);

		Assets.loadLibrary(NAME).onComplete(function(_)
		{
			assertStreamsTheTone(Assets.getAudioBufferStream(NAME + ":sound", false), "Assets.getAudioBufferStream()");
			assertStreamsTheTone(library.getAudioBufferStream("sound"), "getAudioBufferStream()");

			library.loadAudioBufferStream("sound").onComplete(function(buffer)
			{
				assertStreamsTheTone(buffer, "loadAudioBufferStream()");
				async.done();
			}).onError(function(error)
			{
				Assert.fail("loadAudioBufferStream() failed: " + error);
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("loadLibrary() failed: " + error);
			async.done();
		});
	}

	private static function assertStreamsTheTone(buffer:lime.media.AudioBuffer, what:String, ?pos:haxe.PosInfos):Void
	{
		Assert.notNull(buffer, what + " gave nothing for the packed sound", pos);
		if (buffer == null) return;

		Assert.equals(1, buffer.channels, what, pos);
		Assert.equals(22050, buffer.sampleRate, what, pos);

		// Its samples, read as a source playing it reads them
		var samples = Bytes.alloc(2205 * 2);
		Assert.equals(2205, buffer.readSamples(0, 2205, samples), what + " has other samples", pos);
	}

	private static function assertTheTone(buffer:lime.media.AudioBuffer, what:String, ?pos:haxe.PosInfos):Void
	{
		Assert.notNull(buffer, what + " gave nothing", pos);
		if (buffer == null) return;

		Assert.equals(1, buffer.channels, what, pos);
		Assert.equals(22050, buffer.sampleRate, what, pos);
		Assert.equals(16, buffer.bitsPerSample, what, pos);
		Assert.isTrue(buffer.data != null && buffer.data.length == 2205 * 2, what + " decoded " + (buffer.data == null ? "nothing" : buffer.data.length + " bytes"), pos);
	}
	#end

	/** What `get` gives, or a description of what it threw, which is not null **/
	private static function getOrThrown(get:Void->Dynamic):Dynamic
	{
		try
		{
			return get();
		}
		catch (e:Dynamic)
		{
			return "threw " + Std.string(e);
		}
	}

	private static function getQuietly(get:Void->Dynamic):Dynamic
	{
		try
		{
			return get();
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	private function assertReads(manifest:AssetManifest, async:Async, ?pos:haxe.PosInfos):Void
	{
		var library = AssetLibrary.fromManifest(manifest);
		Assert.notNull(library, pos);

		if (library == null)
		{
			async.done();
			return;
		}

		library.load().onComplete(function(loaded)
		{
			Assert.equals(library, loaded, "load() completed with another library", pos);
			Assert.isTrue(library.exists("text", AssetType.TEXT), pos);
			Assert.isTrue(library.exists("binary", AssetType.BINARY), pos);
			Assert.isFalse(library.exists("text", AssetType.IMAGE), pos);
			Assert.isFalse(library.exists("missing", null), pos);
			Assert.equals("alpha", library.getText("text"), pos);
			Assert.isTrue(AssetTestFiles.sameBytes(binary, library.getBytes("binary")), "the packed asset gave other bytes", pos);
			Assert.contains("text", library.list(AssetType.TEXT), pos);
			Assert.contains("binary", library.list(AssetType.BINARY), pos);

			#if lime_cffi
			var image = library.getImage("image");
			Assert.notNull(image, "the packed image can't be read", pos);
			if (image != null) Assert.equals(5, image.height, pos);
			#end

			// The loaders give what the getters give
			library.loadText("text").onComplete(function(text)
			{
				Assert.equals("alpha", text, "loadText() gave other text", pos);

				library.loadBytes("binary").onComplete(function(bytes)
				{
					Assert.isTrue(AssetTestFiles.sameBytes(binary, bytes), "loadBytes() gave other bytes", pos);
					async.done();
				}).onError(function(error)
				{
					Assert.fail("loadBytes() failed: " + error, pos);
					async.done();
				});
			}).onError(function(error)
			{
				Assert.fail("loadText() failed: " + error, pos);
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("load() failed: " + error, pos);
			async.done();
		});
	}

	// Packs the assets as the command-line tools do (AssetHelper.processPackedLibraries)
	private function pack(name:String, type:String):AssetManifest
	{
		var contents:Array<{id:String, type:String, data:Bytes}> = [
			{id: "text", type: "TEXT", data: Bytes.ofString("alpha")},
			{id: "binary", type: "BINARY", data: binary}
		];

		#if lime_cffi
		contents.push({id: "image", type: "IMAGE", data: png});
		contents.push({id: "sound", type: "SOUND", data: media.AudioBufferTest.createWAV(media.AudioBufferTest.tone(2205))});
		#end

		var output = new BytesOutput();
		output.writeString("lime-asset-pack");
		var assets:Array<Dynamic> = [];

		for (asset in contents)
		{
			var data:Bytes = switch (type)
			{
				case "deflate", "zip": (asset.data : LimeBytes).compress(DEFLATE);
				case "gzip": (asset.data : LimeBytes).compress(GZIP);
				default: asset.data;
			}

			var position = output.length;
			output.writeBytes(data, 0, data.length);
			assets.push({id: asset.id, size: 0, type: asset.type, position: position, length: data.length});
		}

		files.write("lib/" + name, output.getBytes());

		var manifest = new AssetManifest();
		manifest.libraryType = "lime.utils.PackedAssetLibrary";
		manifest.libraryArgs = ["lib/" + name, type];
		manifest.rootPath = files.directory;
		manifest.assets = assets;
		return manifest;
	}
	#end
}
