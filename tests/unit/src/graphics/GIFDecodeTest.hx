package graphics;

import haxe.io.Bytes;
import lime.graphics.Image;
import lime.graphics.PixelFormat;
import utest.Assert;
import utest.Test;

/**
	Native targets decode a GIF's first frame, as Flash's Loader shows a GIF, where they decoded only PNG and JPEG:
	its palette, its transparent colour, interlaced rows, a frame placed inside a larger screen, and codes that grow
	to 12 bits. What the frame doesn't cover is transparent, as browsers draw it.
**/
class GIFDecodeTest extends Test
{
	// The fixtures: image-transparent.gif, 4x3 from Pillow, palette red, green, blue, white with white transparent,
	// rows 0 1 2 3, 3 2 1 0, 1 1 3 2; image-interlaced.gif, 3x20, interlaced, row y red, green or blue as y % 3 is 0, 1
	// or 2; image-offset.gif, a 4x4 screen with a 2x2 frame at (1, 2), green, blue, then blue, green; image-frames.gif,
	// two 2x2 frames from Pillow, green then blue
	private static inline var RED = 0xFFFF0000;
	private static inline var GREEN = 0xFF00FF00;
	private static inline var BLUE = 0xFF0000FF;
	private static inline var CLEAR = 0x00000000;

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testAGIFsPaletteAndTransparentColourAreDecoded():Void
	{
		var image = Image.fromBytes(sys.io.File.getBytes("assets/image-transparent.gif"));
		Assert.notNull(image, "the GIF was not decoded");
		if (image == null) return;

		Assert.equals(4, image.width);
		Assert.equals(3, image.height);
		Assert.isTrue(image.transparent);
		Assert.same([RED, GREEN, BLUE, CLEAR], row(image, 0));
		Assert.same([CLEAR, BLUE, GREEN, RED], row(image, 1));
		Assert.same([GREEN, GREEN, CLEAR, BLUE], row(image, 2));
	}

	public function testInterlacedRowsArePutInPlace():Void
	{
		var image = Image.fromFile(fixture("image-interlaced.gif"));
		Assert.notNull(image, "the GIF was not decoded");
		if (image == null) return;

		var colors = [RED, GREEN, BLUE];

		for (y in 0...20)
		{
			Assert.equals(colors[y % 3], image.getPixel32(1, y, ARGB32), "row " + y);
		}
	}

	public function testAFrameInsideTheScreenLeavesTheRestTransparent():Void
	{
		var image = Image.fromFile(fixture("image-offset.gif"));
		Assert.notNull(image, "the GIF was not decoded");
		if (image == null) return;

		Assert.equals(4, image.width);
		Assert.equals(4, image.height);
		Assert.same([CLEAR, CLEAR, CLEAR, CLEAR], row(image, 0));
		Assert.same([CLEAR, CLEAR, CLEAR, CLEAR], row(image, 1));
		Assert.same([CLEAR, GREEN, BLUE, CLEAR], row(image, 2));
		Assert.same([CLEAR, BLUE, GREEN, CLEAR], row(image, 3));
	}

	public function testOnlyTheFirstFrameIsShown():Void
	{
		var image = Image.fromFile(fixture("image-frames.gif"));
		Assert.notNull(image, "the GIF was not decoded");
		if (image != null) Assert.same([GREEN, GREEN], row(image, 1));
	}

	public function testCodesGrowingToTwelveBitsAreDecoded():Void
	{
		// 64x64 random colours of a random palette, from Pillow, with the colours Pillow decodes at these points
		var image = Image.fromFile(fixture("image-noise.gif"));
		Assert.notNull(image, "the GIF was not decoded");
		if (image == null) return;

		Assert.equals(64, image.width);
		Assert.equals(64, image.height);
		Assert.equals(0xFF65274B, image.getPixel32(0, 0, ARGB32));
		Assert.equals(0xFFA161BF, image.getPixel32(63, 0, ARGB32));
		Assert.equals(0xFFEE4AF2, image.getPixel32(31, 40, ARGB32));
		Assert.equals(0xFFF59317, image.getPixel32(63, 63, ARGB32));
		Assert.equals(0xFF9C6994, image.getPixel32(5, 60, ARGB32));
	}

	public function testBytesThatAreNotAWholeGIFGiveNoImage():Void
	{
		var bytes = sys.io.File.getBytes("assets/image-transparent.gif");

		Assert.isNull(Image.fromBytes(bytes.sub(0, 12)), "a GIF cut off in its header was decoded");
		Assert.isNull(Image.fromBytes(Bytes.ofString("GIF89a, but not an image")), "text was decoded as a GIF");
	}

	// By its full path, as Lime's native code opens files: iOS keeps the assets in a folder of the bundle that a
	// relative path reaches only from the working directory TestMain sets
	private static function fixture(name:String):String
	{
		return sys.FileSystem.fullPath("assets/" + name);
	}

	private static function row(image:Image, y:Int):Array<Int>
	{
		return [for (x in 0...image.width) image.getPixel32(x, y, ARGB32)];
	}
	#end
}
