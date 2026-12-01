package system;

#if (lime_cffi && lime_cairo && !macro)
import lime.graphics.cairo.Cairo;
import lime.graphics.cairo.CairoFormat;
import lime.graphics.cairo.CairoImageSurface;
#end
import lime.system.System;
import utest.Assert;
import utest.Test;

/**
	`System.privateMemory` is the memory of the whole process that belongs to it alone, as the system counts it, so
	it counts what native libraries hold as well as the garbage collector's heap. HTML5 has no such figure, and gives
	`0`.
**/
class PrivateMemoryTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testAProcessHoldsSomePrivateMemory():Void
	{
		// Lime's own library alone is several megabytes
		var memory = System.privateMemory;
		Assert.isTrue(memory > 1024 * 1024, "privateMemory is " + memory + " bytes");
	}

	#if lime_cairo
	public function testMemoryANativeLibraryHoldsIsCounted():Void
	{
		var before = System.privateMemory;

		// 64 MB that Cairo allocates outside the garbage collector, written so the system gives it pages
		var width = 4096;
		var height = 4096;
		var surface = new CairoImageSurface(CairoFormat.ARGB32, width, height);
		var cairo = new Cairo(surface);
		cairo.setSourceRGB(1, 0, 0);
		cairo.paint();
		surface.flush();

		var after = System.privateMemory;
		var size = width * height * 4;

		Assert.isTrue(after - before >= size * 0.75, "privateMemory grew by " + (after - before) + " bytes with a " + size
			+ "-byte Cairo surface drawn, from " + before + " bytes");

		cairo = null;
		surface = null;
	}
	#end
	#end

	#if (js && html5)
	public function testTheWebHasNoPrivateMemory():Void
	{
		Assert.equals(0.0, System.privateMemory);
	}
	#end
}
