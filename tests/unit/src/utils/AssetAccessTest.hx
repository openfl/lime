package utils;

#if (sys && lime_asset_access)
import haxe.Json;
import haxe.Serializer;
import haxe.crypto.Crc32;
import haxe.ds.StringMap;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.zip.Entry;
import haxe.zip.Writer;
import lime.app.Future;
import lime.utils.AssetBundle;
import lime.utils.AssetLibrary;
import lime.utils.AssetManifest;
import lime.utils.Assets;
import lime.utils.Log;
import sys.FileSystem;
#if lime_cffi
import lime.graphics.Image;
import lime.graphics.ImageFileFormat;
#end
#if target.threaded
import net.ScriptedServer;
#end
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	An application built with `-D lime_asset_access=<class>` decides what its
	asset libraries may reach. The class's `check` is given each path a library
	is about to read, as a `"file"` or, for an `http` or `https` URL, an
	`"address"`, each `"class"` a manifest names, and each class a library holds,
	where an object of it is made. `null` lets the library go on. Any other text is an error: a call that gets an asset throws it, a call
	that loads one ends in it, and nothing is read, requested or made.

	The class is asked where a library acts, so its answer holds however the
	library came by the path. The tests' project names `AssetAccessGate`.
**/
class AssetAccessTest extends Test
{
	#if (sys && lime_asset_access)
	private static inline var BUNDLE = "asset-access-bundle";
	private static inline var REFUSED = "refused by the test";

	private var files:AssetTestFiles;
	#if target.threaded
	private var servers:Array<ScriptedServer> = [];
	#end
	#end

	public function new()
	{
		super();
	}

	#if (sys && lime_asset_access)
	public function setupClass():Void
	{
		files = new AssetTestFiles("access");
		files.writeText("a.txt", "alpha");
		files.write("data.bin", Bytes.ofString("0123456789"));

		#if lime_cffi
		files.write("image.png", new Image(null, 0, 0, 2, 3, 0xFF0000FF).encode(PNG));
		files.copy("assets/mono.ttf", "mono.ttf");
		files.copy("assets/tone.wav", "tone.wav");
		files.copy("assets/tone.wav", "other.wav");
		#end
	}

	public function teardownClass():Void
	{
		files.remove();
	}

	public function teardown():Void
	{
		AssetAccessGate.refuse = null;
		AssetAccessGate.asked = [];
		Log.throwErrors = true;

		@:privateAccess Assets.bundlePaths.remove(BUNDLE);
		if (Assets.hasLibrary(BUNDLE)) Assets.unloadLibrary(BUNDLE);

		#if target.threaded
		for (server in servers) server.stop();
		servers = [];
		#end
	}

	public function testALibraryReadsWhatTheClassLetsThrough():Void
	{
		listen();
		var library = everyType();

		Assert.equals("alpha", library.getText("text"));
		Assert.equals(10, library.getBytes("binary").length);
		Assert.same(["file " + library.getPath("text"), "file " + library.getPath("binary")], AssetAccessGate.asked);
	}

	public function testEachCallThatGetsARefusedFileThrowsTheError():Void
	{
		refuse(["file"]);
		var library = everyType();
		var expected = [];

		Assert.equals(REFUSED, thrown(function() library.getText("text")));
		expected.push("file " + library.getPath("text"));
		Assert.equals(REFUSED, thrown(function() library.getBytes("binary")));
		expected.push("file " + library.getPath("binary"));
		Assert.equals(REFUSED, thrown(function() library.getAsset("binary", "BINARY")));
		expected.push("file " + library.getPath("binary"));

		#if lime_cffi
		Assert.equals(REFUSED, thrown(function() library.getImage("image")));
		expected.push("file " + library.getPath("image"));
		Assert.equals(REFUSED, thrown(function() library.getFont("font")));
		expected.push("file " + library.getPath("font"));
		Assert.equals(REFUSED, thrown(function() library.getAudioBuffer("sound")));
		expected.push("file " + library.getPath("sound"));
		Assert.equals(REFUSED, thrown(function() library.getAudioBufferStream("sound")));
		expected.push("file " + library.getPath("sound"));
		#end

		Assert.same(expected, AssetAccessGate.asked);

		// Nothing was kept of a refused asset, so it is read once the class lets it through
		listen();
		Assert.equals("alpha", library.getText("text"));
	}

	public function testEachCallThatLoadsARefusedFileEndsInTheError():Void
	{
		refuse(["file"]);
		var library = everyType();
		var expected = [];

		Assert.equals(REFUSED, failed(library.loadText("text")));
		expected.push("file " + library.getPath("text"));
		Assert.equals(REFUSED, failed(library.loadBytes("binary")));
		expected.push("file " + library.getPath("binary"));
		Assert.equals(REFUSED, failed(library.loadAsset("binary", "BINARY")));
		expected.push("file " + library.getPath("binary"));

		#if lime_cffi
		Assert.equals(REFUSED, failed(library.loadImage("image")));
		expected.push("file " + library.getPath("image"));
		Assert.equals(REFUSED, failed(library.loadFont("font")));
		expected.push("file " + library.getPath("font"));
		Assert.equals(REFUSED, failed(library.loadAudioBuffer("sound")));
		expected.push("file " + library.getPath("sound"));
		Assert.equals(REFUSED, failed(library.loadAudioBufferStream("sound")));
		expected.push("file " + library.getPath("sound"));
		#end

		Assert.same(expected, AssetAccessGate.asked);
	}

	public function testALibrarysOwnLoadFailsWhenAnAssetItPreloadsIsRefused():Void
	{
		refuse(["file"]);
		var library = AssetTestFiles.library(files.directory, [{id: "text", path: "a.txt", type: "TEXT", preload: true}]);
		var error = failed(library.load());

		Assert.notNull(error);
		Assert.isTrue(Std.string(error).indexOf(REFUSED) > -1, "load() failed with: " + error);
		Assert.same(["file " + library.getPath("text")], AssetAccessGate.asked);
	}

	public function testAnAssetThatIsNotInTheLibraryAsksNothing():Void
	{
		refuse(["file", "address", "class"]);
		var library = everyType();

		Assert.isNull(library.getBytes("missing"));
		Assert.same([], AssetAccessGate.asked);
	}

	// A subclass can give a path of its own, so the class is asked for the path that is read, not the manifest's
	public function testThePathASubclassGivesIsTheOneAsked():Void
	{
		listen();
		var library = new AssetAccessOtherPath();
		library.other = files.path("a.txt");

		Assert.equals("alpha", library.getText("anything"));
		Assert.same(["file " + files.path("a.txt")], AssetAccessGate.asked);

		refuse(["address"]);
		library.other = "HTTP://127.0.0.1:9/a.txt";

		Assert.equals(REFUSED, failed(library.loadBytes("anything")));
		Assert.same(["address HTTP://127.0.0.1:9/a.txt"], AssetAccessGate.asked);
	}

	#if lime_cffi
	public function testEachPathOfAGroupIsAsked():Void
	{
		var library = AssetTestFiles.library(files.directory, [{id: "music", pathGroup: ["tone.wav", "other.wav"], type: "MUSIC"}]);
		var group:Array<String> = @:privateAccess library.pathGroups.get("music");

		refuseWhere(function(kind, value) return StringTools.endsWith(value, "other.wav"));
		Assert.equals(REFUSED, thrown(function() library.getAudioBufferStream("music")));
		Assert.same(["file " + group[0], "file " + group[1]], AssetAccessGate.asked);

		refuseWhere(function(kind, value) return StringTools.endsWith(value, "other.wav"));
		Assert.equals(REFUSED, failed(library.loadAudioBuffer("music")));
		Assert.equals(REFUSED, failed(library.loadAudioBufferStream("music")));
		Assert.same(["file " + group[0], "file " + group[1], "file " + group[0], "file " + group[1]], AssetAccessGate.asked);
	}
	#end

	#if target.threaded
	@:timeout(10000)
	public function testARefusedAddressIsNotRequested(async:Async):Void
	{
		var server = serve();
		var url = server.url("/a.txt");
		var library = AssetTestFiles.library(files.directory, [{id: "remote", path: url, type: "TEXT"}]);

		refuse(["address"]);
		Assert.equals(REFUSED, failed(library.loadText("remote")));
		Assert.equals(REFUSED, failed(library.loadBytes("remote")));
		Assert.same(["address " + url, "address " + url], AssetAccessGate.asked);

		// Long enough for a request that had been made to arrive
		ScriptedServer.poll(function() return server.requests().length > 0, 0.5, function(arrived)
		{
			Assert.isFalse(arrived, "the server was asked for " + [for (request in server.requests()) request.target].join(", "));
			async.done();
		});
	}

	@:timeout(10000)
	public function testAnAddressTheClassLetsThroughIsRequested(async:Async):Void
	{
		var server = serve();
		var url = server.url("/a.txt");
		var library = AssetTestFiles.library(files.directory, [{id: "remote", path: url, type: "TEXT"}]);

		listen();

		LoadOutcome.watch(library.loadText("remote"), async, function(outcome)
		{
			Assert.isTrue(outcome.completed, "the load failed: " + outcome.error);
			Assert.equals("from the server", outcome.value);
			Assert.equals(1, server.requests().length);
			Assert.same(["address " + url], AssetAccessGate.asked);
			async.done();
		});
	}
	#end

	public function testAClassAManifestNamesForItsLibraryIsAsked():Void
	{
		var manifest = AssetTestFiles.manifest(files.directory, [{id: "text", path: "a.txt", type: "TEXT"}]);
		manifest.libraryType = "utils.AssetAccessLibrary";
		var made = AssetAccessLibrary.made;

		refuse(["class"]);
		Assert.equals(REFUSED, thrown(function() AssetLibrary.fromManifest(manifest)));
		Assert.equals(REFUSED, failed(AssetLibrary.loadFromManifest(manifest)));
		Assert.equals(made, AssetAccessLibrary.made);
		Assert.same(["class utils.AssetAccessLibrary", "class utils.AssetAccessLibrary"], AssetAccessGate.asked);

		listen();
		Assert.isTrue(Std.isOfType(AssetLibrary.fromManifest(manifest), AssetAccessLibrary));
		Assert.equals(made + 1, AssetAccessLibrary.made);
		Assert.same(["class utils.AssetAccessLibrary"], AssetAccessGate.asked);
	}

	public function testAClassAManifestNamesForAnAssetIsAsked():Void
	{
		var manifest = AssetTestFiles.manifest(files.directory, [{id: "embedded", type: "BINARY", className: "utils.AssetAccessLibrary"}]);

		refuse(["class"]);
		Assert.equals(REFUSED, thrown(function() AssetLibrary.fromManifest(manifest)));
		Assert.equals(REFUSED, failed(AssetLibrary.loadFromManifest(manifest)));
		Assert.same(["class utils.AssetAccessLibrary", "class utils.AssetAccessLibrary"], AssetAccessGate.asked);

		listen();
		Assert.notNull(AssetLibrary.fromManifest(manifest));
		Assert.same(["class utils.AssetAccessLibrary"], AssetAccessGate.asked);
	}

	public function testAClassABundlesManifestNamesIsAsked():Void
	{
		var bundle = new AssetBundle();
		bundle.paths.push("library.json");
		bundle.data.set("library.json", Bytes.ofString(Json.stringify({version: 3, libraryType: "utils.AssetAccessLibrary", libraryArgs: [], assets: []})));
		var made = AssetAccessLibrary.made;

		refuse(["class"]);
		Assert.equals(REFUSED, thrown(function() AssetLibrary.fromBundle(bundle)));
		Assert.equals(made, AssetAccessLibrary.made);
		Assert.same(["class utils.AssetAccessLibrary"], AssetAccessGate.asked);

		listen();
		Assert.isTrue(Std.isOfType(AssetLibrary.fromBundle(bundle), AssetAccessLibrary));
		Assert.equals(made + 1, AssetAccessLibrary.made);
	}

	// A manifest of version 2 or earlier lists its assets as a serialized string, which can name a class
	public function testAClassASerializedAssetListNamesIsAsked():Void
	{
		var named = Json.stringify({version: 2, assets: Serializer.run([new AssetAccessSerialized()])});

		refuse(["class"]);
		Assert.equals(REFUSED, thrown(function() AssetManifest.parse(named)));
		Assert.same(["class utils.AssetAccessSerialized"], AssetAccessGate.asked);

		listen();
		var manifest = AssetManifest.parse(named);
		Assert.notNull(manifest);
		Assert.isTrue(Std.isOfType(manifest.assets[0], AssetAccessSerialized));
		Assert.same(["class utils.AssetAccessSerialized"], AssetAccessGate.asked);

		// The list a manifest has in practice holds plain values, and names nothing
		refuse(["class"]);
		var assets:Array<Dynamic> = [{id: "text", path: "a.txt", type: "TEXT"}];
		var plain = AssetManifest.parse(Json.stringify({version: 2, assets: Serializer.run(assets)}));
		Assert.equals("a.txt", plain.assets[0].path);
		Assert.same([], AssetAccessGate.asked);
	}

	// An enum is made by its name as a class is, and asked about as one
	public function testAnEnumASerializedAssetListNamesIsAsked():Void
	{
		var named = Json.stringify({version: 2, assets: Serializer.run([AssetAccessKind.Named])});

		refuse(["class"]);
		Assert.equals(REFUSED, thrown(function() AssetManifest.parse(named)));
		Assert.same(["class utils.AssetAccessKind"], AssetAccessGate.asked);

		listen();
		var manifest = AssetManifest.parse(named);
		Assert.notNull(manifest);
		Assert.equals(AssetAccessKind.Named, manifest.assets[0]);
		Assert.same(["class utils.AssetAccessKind"], AssetAccessGate.asked);
	}

	// A class the library holds for an asset is asked about where an object of it is made, however it came there
	public function testEachCallThatGetsAHeldClassThatIsRefusedThrowsTheError():Void
	{
		var library = holding(AssetAccessHeld);
		var made = AssetAccessHeld.made;

		refuse(["class"]);
		Assert.equals(REFUSED, thrown(function() library.getBytes("held")));
		Assert.equals(REFUSED, thrown(function() library.getText("held")));
		Assert.equals(REFUSED, thrown(function() library.getAsset("held", "BINARY")));
		Assert.equals(REFUSED, thrown(function() library.getImage("held")));
		Assert.equals(REFUSED, thrown(function() library.getFont("held")));
		Assert.equals(REFUSED, thrown(function() library.getAudioBuffer("held")));
		Assert.equals(REFUSED, thrown(function() library.getAudioBufferStream("held")));

		Assert.equals(made, AssetAccessHeld.made);
		Assert.same([for (i in 0...7) "class utils.AssetAccessHeld"], AssetAccessGate.asked);
	}

	public function testEachCallThatLoadsAHeldClassThatIsRefusedEndsInTheError():Void
	{
		var library = holding(AssetAccessHeld);
		var made = AssetAccessHeld.made;

		refuse(["class"]);
		Assert.equals(REFUSED, failed(library.loadBytes("held")));
		Assert.equals(REFUSED, failed(library.loadText("held")));
		Assert.equals(REFUSED, failed(library.loadAsset("held", "BINARY")));
		Assert.equals(REFUSED, failed(library.loadImage("held")));
		Assert.equals(REFUSED, failed(library.loadFont("held")));
		Assert.equals(REFUSED, failed(library.loadAudioBuffer("held")));
		Assert.equals(REFUSED, failed(library.loadAudioBufferStream("held")));

		Assert.equals(made, AssetAccessHeld.made);
		Assert.same([for (i in 0...7) "class utils.AssetAccessHeld"], AssetAccessGate.asked);
	}

	public function testAHeldClassTheClassLetsThroughIsMade():Void
	{
		var library = holding(AssetAccessHeld);
		var made = AssetAccessHeld.made;

		listen();
		var value:Dynamic = null;
		// Dynamic, as a callback that takes Bytes is given null for another object on a C++ target
		library.loadBytes("held").onComplete(function(made:Dynamic) value = made);

		Assert.isTrue(Std.isOfType(value, AssetAccessHeld));
		Assert.equals(made + 1, AssetAccessHeld.made);
		Assert.same(["class utils.AssetAccessHeld"], AssetAccessGate.asked);
	}

	// The class that is asked about is the one made, even where the library's classes give another each time they are read
	#if !neko // A library's map is a StringMap there, whose get() is inline, so it gives what it holds
	public function testTheHeldClassThatIsAskedIsTheOneMade():Void
	{
		var library = holding(AssetAccessHeld);
		var switching:StringMap<Class<Dynamic>> = new AssetAccessSwitchingMap("held", [AssetAccessOther, AssetAccessHeld]);
		@:privateAccess library.classTypes = switching;
		var made = AssetAccessHeld.made;

		refuseWhere(function(kind, value) return value == "utils.AssetAccessHeld");
		var value:Dynamic = null;
		var error:Dynamic = null;
		library.loadBytes("held").onComplete(function(made:Dynamic) value = made).onError(function(e) error = e);

		Assert.equals(made, AssetAccessHeld.made);
		Assert.isTrue(value == null || Std.isOfType(value, AssetAccessOther), "loadBytes() gave: " + value);
		Assert.isTrue(value != null || error == REFUSED, "loadBytes() ended in: " + error);
	}
	#end

	public function testAPackedLibraryIsAskedForItsPack():Void
	{
		var manifest = AssetTestFiles.manifest(files.directory, []);
		manifest.libraryType = "lime.utils.PackedAssetLibrary";
		manifest.libraryArgs = ["lib/pack", "none"];

		refuse(["file"]);
		var library = AssetLibrary.fromManifest(manifest);
		Assert.notNull(library);

		var error = failed(library.load());
		Assert.equals(REFUSED, error);
		Assert.equals(2, AssetAccessGate.asked.length);
		Assert.equals("class lime.utils.PackedAssetLibrary", AssetAccessGate.asked[0]);
		Assert.equals("file " + files.directory + "/lib/pack", AssetAccessGate.asked[1]);
	}

	#if tools
	@:timeout(5000)
	public function testALibraryLoadedByItsPathFailsWithTheError(async:Async):Void
	{
		var path = files.writeText("named/library.json", Json.stringify({version: 3, libraryType: "utils.AssetAccessLibrary", libraryArgs: [], assets: []}));
		var made = AssetAccessLibrary.made;

		refuse(["class"]);

		Assets.loadLibrary(path).onComplete(function(library)
		{
			Assert.fail("the library loaded");
			async.done();
		}).onError(function(error)
		{
			Assert.equals(REFUSED, error);
			Assert.equals(made, AssetAccessLibrary.made);
			Assert.isNull(Assets.getLibrary(path));
			async.done();
		});
	}

	// ManifestResources registers a bundle that isn't embedded by its path, which Assets.loadLibrary() then reads
	@:timeout(5000)
	public function testALibraryLoadedFromARegisteredBundleFailsWithTheError(async:Async):Void
	{
		var json = Json.stringify({version: 3, libraryType: "utils.AssetAccessLibrary", libraryArgs: [], assets: []});
		@:privateAccess Assets.bundlePaths.set(BUNDLE, files.write("registered.zip", zip("library.json", Bytes.ofString(json))));
		var made = AssetAccessLibrary.made;

		refuse(["class"]);

		Assets.loadLibrary(BUNDLE).onComplete(function(library)
		{
			Assert.fail("the library loaded");
			async.done();
		}).onError(function(error)
		{
			Assert.equals(REFUSED, error);
			Assert.equals(made, AssetAccessLibrary.made);
			Assert.isNull(Assets.getLibrary(BUNDLE));
			Assert.same(["class utils.AssetAccessLibrary"], AssetAccessGate.asked);
			async.done();
		});
	}
	#end

	private function everyType():AssetLibrary
	{
		var assets:Array<Dynamic> = [
			{id: "text", path: "a.txt", type: "TEXT"},
			{id: "binary", path: "data.bin", type: "BINARY"}
		];

		#if lime_cffi
		assets.push({id: "image", path: "image.png", type: "IMAGE"});
		assets.push({id: "font", path: "mono.ttf", type: "FONT"});
		assets.push({id: "sound", path: "tone.wav", type: "SOUND"});
		#end

		return AssetTestFiles.library(files.directory, assets);
	}

	// A library that holds `type` for the asset "held", as one made from a manifest that names it for an asset does
	private function holding(type:Class<Dynamic>):AssetLibrary
	{
		var library = AssetTestFiles.library(files.directory, []);
		@:privateAccess library.classTypes.set("held", type);
		return library;
	}

	// The error a Future has already ended in, or null
	private static function failed<T>(future:Future<T>):Dynamic
	{
		var error:Dynamic = null;
		future.onError(function(e) error = e);
		return error;
	}

	// Lets everything through, and keeps what was asked
	private static function listen():Void
	{
		refuseWhere(function(kind, value) return false);
	}

	private static function refuse(kinds:Array<String>):Void
	{
		refuseWhere(function(kind, value) return kinds.indexOf(kind) > -1);
	}

	private static function refuseWhere(refused:String->String->Bool):Void
	{
		AssetAccessGate.asked = [];
		AssetAccessGate.refuse = function(kind, value) return refused(kind, value) ? REFUSED : null;
	}

	#if target.threaded
	private function serve():ScriptedServer
	{
		var server = new ScriptedServer(function(request) return ScriptedResponse.text(200, "from the server"));
		servers.push(server);
		return server;
	}
	#end

	// A zip with one file in it, as a bundle is
	private static function zip(name:String, data:Bytes):Bytes
	{
		var entries = new List<Entry>();
		entries.add({
			fileName: name,
			fileSize: data.length,
			fileTime: Date.now(),
			compressed: false,
			dataSize: data.length,
			data: data,
			crc32: Crc32.make(data)
		});

		var output = new BytesOutput();
		new Writer(output).write(entries);
		return output.getBytes();
	}

	// What a call throws, or null
	private static function thrown(call:Void->Void):Dynamic
	{
		try
		{
			call();
		}
		catch (error:Dynamic)
		{
			return error;
		}

		return null;
	}
	#end
}

#if (sys && lime_asset_access)
/**
	A library class a manifest can name, which counts how many of it were made.
**/
@:keep class AssetAccessLibrary extends AssetLibrary
{
	public static var made:Int = 0;

	public function new()
	{
		super();
		made++;
	}
}

/**
	A library that reads another path than its manifest gave it.
**/
@:keep class AssetAccessOtherPath extends AssetLibrary
{
	public var other:String;

	public function new()
	{
		super();
	}

	public override function getPath(id:String):String
	{
		return other;
	}
}

/**
	A class a serialized asset list can name.
**/
@:keep class AssetAccessSerialized
{
	public var value:Int = 7;

	public function new() {}
}

/**
	An enum a serialized asset list can name.
**/
@:keep enum AssetAccessKind
{
	Named;
}

/**
	Empty bytes, as a class a library holds for an asset is: a subclass of
	`Bytes`, which `loadBytes()` makes. HashLink won't take another object
	where it returns `Bytes`.
**/
@:keep class AssetAccessBytes extends Bytes
{
	public function new()
	{
		var data = Bytes.alloc(0).getData();
		#if hl
		super(data, 0);
		#else
		super(0, data);
		#end
	}
}

/**
	A class a library can hold for an asset, which counts how many of it were made.
**/
@:keep class AssetAccessHeld extends AssetAccessBytes
{
	public static var made:Int = 0;

	public function new()
	{
		super();
		made++;
	}
}

/**
	Another class a library can hold for an asset.
**/
@:keep class AssetAccessOther extends AssetAccessBytes {}

#if !neko
/**
	A library's map of classes that holds one asset and gives the next of its
	classes each time that asset is read, so a test can tell whether the class
	a library asks about is the one it makes. A subclass of `StringMap`, which
	is what a library's own map is on a C++ target.
**/
@:keep class AssetAccessSwitchingMap extends StringMap<Class<Dynamic>>
{
	private var types:Array<Class<Dynamic>>;
	private var reads:Int = 0;

	public function new(id:String, types:Array<Class<Dynamic>>)
	{
		super();
		this.types = types;
		set(id, types[0]);
	}

	public override function get(key:String):Null<Class<Dynamic>>
	{
		if (!exists(key)) return null;

		var type = types[reads < types.length ? reads : types.length - 1];
		reads++;
		return type;
	}
}
#end
#end
