package utils;

import haxe.io.Bytes;
import utest.Assert;
import utest.Test;
#if (hl && lime_cffi && !macro)
import lime._internal.backend.native.NativeCFFI;
import lime._internal.format.Deflate;
#end

/**
	On HashLink a `haxe.io.Bytes` that native code fills, as compressing does, is the
	collector's object, and the memory it is given has to be the collector's too:
	memory from malloc would never be freed with it, and realloc can't take what the
	collector gave it (#2054). Compressing resizes its result while the collector runs
	without waiting for the thread, so the memory is asked for from outside that.
**/
class HashLinkBytesTest extends Test
{
	public function new()
	{
		super();
	}

	#if (hl && lime_cffi && !macro)
	public function testAResultThatHasMemoryAlreadyIsResized():Void
	{
		var data = random(1 << 16);

		// The result is given 16 bytes of the collector's, which the result is then resized from
		var compressed:Bytes = @:privateAccess NativeCFFI.lime_deflate_compress_level(data, Bytes.alloc(16), -1);

		Assert.notNull(compressed);
		if (compressed == null) return;
		Assert.equals(0, Deflate.decompress(compressed).compare(data), "what was compressed into a result with memory of its own did not decompress to the data");
	}

	public function testTheMemoryOfResultsIsFreedWithThem():Void
	{
		var data = random(1 << 20);

		// Once first, so the baseline has what compressing keeps for itself
		Deflate.compress(data);
		Deflate.compress(data);
		hl.Gc.major();

		var before = residentBytes();
		if (before < 0)
		{
			trace("The memory a process holds can't be read here, so the memory of results was not tested");
			Assert.pass();
			return;
		}

		// Random data doesn't compress, so each result is about 1 MB
		for (i in 0...128)
		{
			Deflate.compress(data);
		}

		hl.Gc.major();

		var after = residentBytes();
		var grown = Math.round((after - before) / (1024 * 1024));
		trace("128 results of 1 MB, each dropped, left the process holding " + grown + " MB more");
		Assert.isTrue(after >= 0 && grown < 48, "128 results of 1 MB, each dropped, left the process holding " + grown + " MB more");
	}

	private static function random(length:Int):Bytes
	{
		var bytes = Bytes.alloc(length);

		for (i in 0...length)
		{
			bytes.set(i, Std.random(256));
		}

		return bytes;
	}

	// The memory the process holds, from Linux's /proc, or -1 elsewhere. A file there
	// says its size is 0, so it is read to its end rather than for that many bytes
	private static function residentBytes():Float
	{
		#if linux
		try
		{
			var input = sys.io.File.read("/proc/self/statm", false);
			var statm = StringTools.trim(input.readAll().toString()).split(" ");
			input.close();

			var pages = Std.parseFloat(statm[1]);
			if (!Math.isNaN(pages)) return pages * 4096;
		}
		catch (e:Dynamic) {}
		#end

		return -1;
	}
	#else
	public function testOnlyHashLinkHasBytesOfTheCollectors():Void
	{
		// hxcpp and Neko hand native code a copy, or a buffer of their own, so there is nothing to test
		Assert.pass();
	}
	#end
}
