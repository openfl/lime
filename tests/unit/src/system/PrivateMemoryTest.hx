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
	// Two surfaces, held at once, after a collection, as one alone can be hidden: on an arm64 macOS runner, Neko saw
	// privateMemory grow by 0.4 MB with a 64 MB surface drawn, which a block of about that size freed between the
	// readings would give, or the surface being given a freed block the system still counted. The second can't be
	// given memory the first holds, and a block freed at the wrong moment can't cancel both
	public function testMemoryANativeLibraryHoldsIsCounted():Void
	{
		collect();
		var before = System.privateMemory;

		var first = drawSurface();
		var afterFirst = System.privateMemory;
		var second = drawSurface();
		var afterSecond = System.privateMemory;

		var size = SURFACE_SIZE * SURFACE_SIZE * 4;
		var firstGrowth = afterFirst - before;
		var secondGrowth = afterSecond - afterFirst;

		Assert.isTrue(Math.max(firstGrowth, secondGrowth) >= size * 0.75, "privateMemory grew by " + firstGrowth + " bytes with a " + size
			+ "-byte Cairo surface drawn, and by " + secondGrowth + " bytes with a second drawn while the first was held, from " + before
			+ " bytes");

		first = null;
		second = null;
	}

	private static inline var SURFACE_SIZE = 4096;

	// 64 MB that Cairo allocates outside the garbage collector, written so the system gives it pages
	private static function drawSurface():CairoImageSurface
	{
		var surface = new CairoImageSurface(CairoFormat.ARGB32, SURFACE_SIZE, SURFACE_SIZE);
		var cairo = new Cairo(surface);
		cairo.setSourceRGB(1, 0, 0);
		cairo.paint();
		surface.flush();
		return surface;
	}
	#end

	private static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}
	#end

	#if (js && html5)
	public function testTheWebHasNoPrivateMemory():Void
	{
		Assert.equals(0.0, System.privateMemory);
	}
	#end
}
