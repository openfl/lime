package utils;

import haxe.io.Bytes;
import lime.app.Future;
import lime.app.Promise;
import lime.graphics.Image;
import lime.utils.AssetCache;
import lime.utils.AssetLibrary;
import lime.utils.AssetType;
import lime.utils.Assets;
import lime.utils.Log;
import utest.Assert;
import utest.Test;

/**
	`Assets.getBytes()`, `getText()`, `loadBytes()` and `loadText()` keep what
	they give in `Assets.cache` when `useCache` is true, as the getters and
	loaders of images, sounds and fonts do, and give it from there again. Without
	`useCache`, bytes and text are neither read from the cache nor kept in it.
**/
class AssetsLoadCacheTest extends Test
{
	private static inline var NAME = "assetsloadcache";
	private static inline var BIN = NAME + ":data.bin";
	private static inline var TXT = NAME + ":data.txt";
	private static inline var PNG = NAME + ":image.png";

	private var library:CountingLibrary;
	private var shared:AssetCache;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		shared = Assets.cache;
		Assets.cache = new AssetCache();

		library = new CountingLibrary();
		Assets.registerLibrary(NAME, library);
	}

	public function teardown():Void
	{
		Log.throwErrors = true;

		if (Assets.hasLibrary(NAME)) Assets.unloadLibrary(NAME);

		Assets.cache = shared;
		Assets.cache.enabled = true;
	}

	public function testBytesAndTextAreNotCachedUnlessAskedFor():Void
	{
		var first = Assets.getBytes(BIN);
		var second = Assets.getBytes(BIN);
		Assert.notNull(first);
		Assert.notEquals(first, second, "getBytes() gave the same bytes twice");

		Assert.notEquals(Assets.getText(TXT), Assets.getText(TXT), "getText() gave the text it read before");

		var first = valueOf(Assets.loadBytes(BIN));
		var second = valueOf(Assets.loadBytes(BIN));
		Assert.notNull(first);
		Assert.notEquals(first, second, "loadBytes() gave the same bytes twice");

		Assert.notEquals(valueOf(Assets.loadText(TXT)), valueOf(Assets.loadText(TXT)), "loadText() gave the text it loaded before");

		Assert.equals(8, library.loads, "the library wasn't asked each time");
		Assert.isFalse(Assets.cache.exists(BIN), "the bytes were cached");
		Assert.isFalse(Assets.cache.exists(TXT), "the text was cached");
		Assert.equals(0, count(Assets.cache.bytes));
		Assert.equals(0, count(Assets.cache.text));
	}

	public function testBytesReadWithTheCacheAreGivenAgain():Void
	{
		var bytes = Assets.getBytes(BIN, true);

		Assert.notNull(bytes);
		Assert.isTrue(Assets.cache.exists(BIN, BINARY), "getBytes(id, true) didn't cache the bytes");
		Assert.equals(bytes, Assets.cache.bytes.get(BIN));
		Assert.equals(bytes, Assets.getBytes(BIN, true));
		Assert.equals(bytes, valueOf(Assets.loadBytes(BIN, true)), "loadBytes(id, true) didn't give the bytes getBytes(id, true) cached");
		Assert.equals(1, library.loads, "the library was asked again for bytes the cache had");
	}

	public function testTextReadWithTheCacheIsGivenAgain():Void
	{
		var text = Assets.getText(TXT, true);

		Assert.notNull(text);
		Assert.isTrue(Assets.cache.exists(TXT, TEXT), "getText(id, true) didn't cache the text");
		Assert.equals(text, Assets.cache.text.get(TXT));
		Assert.equals(text, Assets.getText(TXT, true));
		Assert.equals(text, valueOf(Assets.loadText(TXT, true)), "loadText(id, true) didn't give the text getText(id, true) cached");
		Assert.equals(1, library.loads, "the library was asked again for text the cache had");
	}

	public function testBytesLoadedWithTheCacheAreGivenAgain():Void
	{
		var bytes = valueOf(Assets.loadBytes(BIN, true));

		Assert.notNull(bytes);
		Assert.isTrue(Assets.cache.exists(BIN, BINARY), "loadBytes(id, true) didn't cache the bytes");
		Assert.equals(bytes, Assets.cache.bytes.get(BIN));
		Assert.equals(bytes, valueOf(Assets.loadBytes(BIN, true)));
		Assert.equals(bytes, Assets.getBytes(BIN, true), "getBytes(id, true) didn't give the bytes loadBytes(id, true) cached");
		Assert.equals(1, library.loads, "the library was asked again for bytes the cache had");
	}

	public function testTextLoadedWithTheCacheIsGivenAgain():Void
	{
		var text = valueOf(Assets.loadText(TXT, true));

		Assert.notNull(text);
		Assert.isTrue(Assets.cache.exists(TXT, TEXT), "loadText(id, true) didn't cache the text");
		Assert.equals(text, Assets.cache.text.get(TXT));
		Assert.equals(text, valueOf(Assets.loadText(TXT, true)));
		Assert.equals(text, Assets.getText(TXT, true), "getText(id, true) didn't give the text loadText(id, true) cached");
		Assert.equals(1, library.loads, "the library was asked again for text the cache had");
	}

	public function testBytesAndTextAreCachedWhenTheirLoadCompletes():Void
	{
		library.deferred = true;

		var bytes = Assets.loadBytes(BIN, true);
		var text = Assets.loadText(TXT, true);

		Assert.isFalse(bytes.isComplete);
		Assert.isFalse(text.isComplete);
		Assert.isFalse(Assets.cache.exists(BIN), "the bytes were cached before they loaded");
		Assert.isFalse(Assets.cache.exists(TXT), "the text was cached before it loaded");

		library.completeLoads();

		Assert.isTrue(bytes.isComplete);
		Assert.isTrue(text.isComplete);
		Assert.notNull(bytes.value);
		Assert.notNull(text.value);
		Assert.equals(bytes.value, Assets.cache.bytes.get(BIN), "the loaded bytes weren't cached");
		Assert.equals(text.value, Assets.cache.text.get(TXT), "the loaded text wasn't cached");
	}

	public function testAskingWithoutTheCacheGivesNewBytesAndTextAndLeavesTheCachedOnes():Void
	{
		var bytes = Assets.getBytes(BIN, true);
		var text = Assets.getText(TXT, true);

		Assert.notEquals(bytes, Assets.getBytes(BIN), "getBytes(id) gave the cached bytes");
		Assert.notEquals(bytes, Assets.getBytes(BIN, false), "getBytes(id, false) gave the cached bytes");
		Assert.notEquals(bytes, valueOf(Assets.loadBytes(BIN)), "loadBytes(id) gave the cached bytes");
		Assert.notEquals(text, Assets.getText(TXT), "getText(id) gave the cached text");
		Assert.notEquals(text, valueOf(Assets.loadText(TXT)), "loadText(id) gave the cached text");

		Assert.equals(bytes, Assets.getBytes(BIN, true), "reading without the cache replaced the cached bytes");
		Assert.equals(text, Assets.getText(TXT, true), "reading without the cache replaced the cached text");
	}

	public function testADisabledCacheIsNeitherReadNorFilledWithBytesOrText():Void
	{
		var cached = Bytes.ofString("cached");
		Assets.cache.set(BIN, BINARY, cached);
		Assets.cache.set(TXT, TEXT, "cached");
		Assets.cache.enabled = false;

		Assert.notEquals(cached, Assets.getBytes(BIN, true), "getBytes(id, true) read a disabled cache");
		Assert.notEquals(cached, valueOf(Assets.loadBytes(BIN, true)), "loadBytes(id, true) read a disabled cache");
		Assert.notEquals("cached", Assets.getText(TXT, true), "getText(id, true) read a disabled cache");
		Assert.notEquals("cached", valueOf(Assets.loadText(TXT, true)), "loadText(id, true) read a disabled cache");

		Assert.equals(cached, Assets.cache.bytes.get(BIN), "a disabled cache was filled with bytes");
		Assert.equals("cached", Assets.cache.text.get(TXT), "a disabled cache was filled with text");
		Assert.equals(4, library.loads);
	}

	public function testBytesAndTextSetInTheCacheAreGiven():Void
	{
		var bytes = Bytes.ofString("set");
		Assets.cache.set(BIN, BINARY, bytes);
		Assets.cache.set(TXT, TEXT, "set");

		Assert.equals(bytes, Assets.getBytes(BIN, true));
		Assert.equals(bytes, valueOf(Assets.loadBytes(BIN, true)));
		Assert.equals("set", Assets.getText(TXT, true));
		Assert.equals("set", valueOf(Assets.loadText(TXT, true)));
		Assert.equals(0, library.loads, "the library was asked for what the cache had");
	}

	public function testCachedBytesAndTextAreLocal():Void
	{
		// As a library on the web has them: loaded, never read at once
		library.local = false;

		var bytes = valueOf(Assets.loadBytes(BIN, true));
		var text = valueOf(Assets.loadText(TXT, true));

		Assert.isTrue(Assets.isLocal(BIN, BINARY), "cached bytes aren't local");
		Assert.isTrue(Assets.isLocal(TXT, TEXT), "cached text isn't local");
		Assert.isFalse(Assets.isLocal(BIN, BINARY, false), "bytes only the cache has are local without it");
		Assert.equals(bytes, Assets.getBytes(BIN, true), "the cached bytes can't be read at once");
		Assert.equals(text, Assets.getText(TXT, true), "the cached text can't be read at once");

		Log.throwErrors = false;
		var uncached = Assets.getBytes(BIN);
		Log.throwErrors = true;
		Assert.isNull(uncached, "bytes only the library has, which only loads them, were read at once");
	}

	public function testUnloadingALibraryClearsItsCachedBytesAndText():Void
	{
		Assets.getBytes(BIN, true);
		Assets.getText(TXT, true);
		Assets.cache.set("kept", TEXT, "kept");

		Assets.unloadLibrary(NAME);

		Assert.isFalse(Assets.cache.exists(BIN), "the unloaded library's bytes are still cached");
		Assert.isFalse(Assets.cache.exists(TXT), "the unloaded library's text is still cached");
		Assert.isTrue(Assets.cache.exists("kept", TEXT), "text of the default library was cleared with another library");
	}

	// removeLibrary() cleared the cache by the prefix "default:", but the default library's assets are asked
	// for by their bare IDs, so none of theirs was cleared, and the next default library was given the
	// removed one's assets (#2543). The application's own default library is set aside and put back.
	public function testRemovingTheDefaultLibraryClearsWhatItsBareIDsCached():Void
	{
		var original = Assets.getLibrary("default");
		if (original != null) Assets.removeLibrary("default", false);

		var first = new CountingLibrary();
		var second = new CountingLibrary();
		// So the second library's text can be told from the first's
		second.loads = 100;
		// Each lists the ID it serves, so a fix that clears the library's own IDs, not a prefix, can pass
		@:privateAccess first.types.set("data.txt", TEXT);
		@:privateAccess second.types.set("data.txt", TEXT);

		try
		{
			Assets.registerLibrary("default", first);
			var cached = Assets.getText("data.txt", true);
			Assert.isTrue(Assets.cache.exists("data.txt", TEXT), "the text wasn't cached under its bare ID");

			Assets.removeLibrary("default", false);
			Assert.isFalse(Assets.cache.exists("data.txt", TEXT), "the removed default library's text is still cached");

			Assets.registerLibrary("default", second);
			Assert.notEquals(cached, Assets.getText("data.txt", true), "the next default library was given the removed one's text");
		}
		catch (e:Dynamic)
		{
			Assert.fail("replacing the default library failed: " + e);
		}

		Assets.removeLibrary("default", false);
		if (original != null) Assets.registerLibrary("default", original);
	}

	/**
		`unloadLibrary()` clears what the cache keeps for the library's IDs, so they are the next
		library's of that name to give. A load the unloaded library had under way, finishing after,
		keeps nothing for those IDs either: the bytes and text are those of a library that is gone.
	**/
	public function testBytesAndTextLoadingWhenTheirLibraryIsUnloadedAreNotCached():Void
	{
		library.deferred = true;

		var bytes = Assets.loadBytes(BIN, true);
		var text = Assets.loadText(TXT, true);

		Assets.unloadLibrary(NAME);
		library.completeLoads();

		Assert.isTrue(bytes.isComplete && text.isComplete, "the loads didn't complete");
		Assert.isFalse(Assets.cache.exists(BIN), "bytes of the unloaded library were cached after it was unloaded");
		Assert.isFalse(Assets.cache.exists(TXT), "text of the unloaded library was cached after it was unloaded");

		var next = new CountingLibrary();
		next.loads = 100;
		Assets.registerLibrary(NAME, next);

		Assert.equals("data.txt 101", Assets.getText(TXT, true), "the next library of the name was given the unloaded one's text");
		Assert.equals("data.bin 102", Std.string(Assets.getBytes(BIN, true)), "the next library of the name was given the unloaded one's bytes");
	}

	/**
		`registerLibrary()` with another library of a registered name unloads the first, as
		`unloadLibrary()` does, so a load the first had under way caches nothing once it finishes.
	**/
	public function testBytesAndTextLoadingWhenTheirLibraryIsReplacedAreNotCached():Void
	{
		library.deferred = true;

		Assets.loadBytes(BIN, true);
		Assets.loadText(TXT, true);

		var next = new CountingLibrary();
		next.loads = 100;
		Assets.registerLibrary(NAME, next);
		library.completeLoads();

		Assert.equals("data.txt 101", Assets.getText(TXT, true), "the replacing library was given the replaced one's text");
		Assert.equals("data.bin 102", Std.string(Assets.getBytes(BIN, true)), "the replacing library was given the replaced one's bytes");
	}

	// Images are loaded into the cache as bytes and text are, so one of a library unloaded while it loads isn't kept either
	public function testAnImageLoadingWhenItsLibraryIsUnloadedIsNotCached():Void
	{
		library.deferred = true;

		var image = Assets.loadImage(PNG, true);

		Assets.unloadLibrary(NAME);
		library.completeLoads();

		Assert.isTrue(image.isComplete, "the load didn't complete");
		Assert.isFalse(Assets.cache.exists(PNG), "the image of the unloaded library was cached after it was unloaded");
	}

	/**
		While `Assets.cache.enabled` is false, `Assets` neither reads the cache nor fills it, as the
		class comment says: a load that finishes while it is disabled keeps nothing, whenever the load began.
	**/
	public function testBytesAndTextThatFinishLoadingWhileTheCacheIsDisabledAreNotCached():Void
	{
		library.deferred = true;

		Assets.loadBytes(BIN, true);
		Assets.loadText(TXT, true);

		Assets.cache.enabled = false;
		library.completeLoads();

		Assert.isFalse(Assets.cache.exists(BIN), "bytes were cached while the cache was disabled");
		Assert.isFalse(Assets.cache.exists(TXT), "text was cached while the cache was disabled");
	}

	public function testBytesAndTextThatLoadAsNullAreNotCached():Void
	{
		library.giveNull = true;
		Log.throwErrors = false;

		Assert.isNull(Assets.getBytes(BIN, true));
		Assert.isNull(Assets.getText(TXT, true));
		Log.throwErrors = true;

		for (load in [function():Future<Dynamic> return Assets.loadBytes(BIN, true), function():Future<Dynamic> return Assets.loadText(TXT, true)])
		{
			var future:Future<Dynamic> = null;

			try
			{
				future = load();
			}
			catch (e:Dynamic)
			{
				Assert.fail("loading what loads as null threw: " + e);
				continue;
			}

			Assert.isTrue(future.isComplete, "the load didn't complete");
			Assert.isNull(future.value);
		}

		Assert.isFalse(Assets.cache.exists(BIN), "null was cached as bytes");
		Assert.isFalse(Assets.cache.exists(TXT), "null was cached as text");
	}

	public function testAnImageThatLoadsAsNullIsNotCached():Void
	{
		library.giveNull = true;
		var future:Future<Image> = null;

		try
		{
			future = Assets.loadImage(PNG, true);
		}
		catch (e:Dynamic)
		{
			Assert.fail("loading an image that loads as null threw: " + e);
			return;
		}

		Assert.isTrue(future.isComplete, "the load didn't complete");
		Assert.isNull(future.value);
		Assert.isFalse(Assets.cache.exists(PNG), "null was cached as an image");
	}

	private static function valueOf<T>(future:Future<T>, ?pos:haxe.PosInfos):T
	{
		Assert.isTrue(future.isComplete, "the load didn't complete" + (future.isError ? ": " + future.error : ""), pos);
		return future.value;
	}

	private static function count<T>(map:Map<String, T>):Int
	{
		var count = 0;
		for (key in map.keys()) count++;
		return count;
	}
}

// A library whose bytes and text are read anew each time it is asked, so what the cache gives can be told apart
private class CountingLibrary extends AssetLibrary
{
	public var deferred:Bool = false;
	public var giveNull:Bool = false;
	public var loads:Int = 0;
	public var local:Bool = true;

	private var waiting:Array<Void->Void> = [];

	public function new()
	{
		super();
	}

	public function completeLoads():Void
	{
		var loads = waiting;
		waiting = [];
		for (complete in loads) complete();
	}

	override public function exists(id:String, type:String):Bool
	{
		return true;
	}

	override public function isLocal(id:String, type:String):Bool
	{
		return local;
	}

	override public function getBytes(id:String):lime.utils.Bytes
	{
		loads++;
		return giveNull ? null : Bytes.ofString(id + " " + loads);
	}

	override public function getText(id:String):String
	{
		loads++;
		return giveNull ? null : id + " " + loads;
	}

	override public function loadBytes(id:String):Future<lime.utils.Bytes>
	{
		if (!deferred) return Future.withValue(getBytes(id));

		var promise = new Promise<lime.utils.Bytes>();
		var bytes = getBytes(id);
		waiting.push(function() promise.complete(bytes));
		return promise.future;
	}

	override public function loadText(id:String):Future<String>
	{
		if (!deferred) return Future.withValue(getText(id));

		var promise = new Promise<String>();
		var text = getText(id);
		waiting.push(function() promise.complete(text));
		return promise.future;
	}

	override public function loadImage(id:String):Future<Image>
	{
		loads++;
		var image = giveNull ? null : new Image(null, 0, 0, 1, 1);
		if (!deferred) return Future.withValue(image);

		var promise = new Promise<Image>();
		waiting.push(function() promise.complete(image));
		return promise.future;
	}
}
