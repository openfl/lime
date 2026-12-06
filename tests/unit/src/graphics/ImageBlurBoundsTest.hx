package graphics;

import graphics.ImageFixture.*;
import lime._internal.graphics.ImageDataUtil;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.PixelFormat;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.system.CFFI;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;

/**
	`ImageDataUtil.gaussianBlur`, which OpenFL's `BlurFilter`, `GlowFilter`, `DropShadowFilter` and
	`BevelFilter` call for `BitmapData.applyFilter`, at the edges of what it is given: a source
	rectangle larger than the image, an image one pixel tall, a rectangle of no size, and colors that
	a blur of an even area keeps.

	As Flash's `applyFilter`, the blur reads and writes the image's own pixels alone, which a rectangle
	reaching past them doesn't change, and an even area blurs to itself: the blur of a color is that
	color. The pixels past an image's data are found here by making the data a view of the start of a
	larger buffer, whose other bytes hold 0xA5, so that what is read or written past the image's data
	is in memory that is the test's, rather than past the end of an allocation.

	Where there is native code, each case runs through the native blur and again with the native
	library turned off, through `StackBlur`.
**/
class ImageBlurBoundsTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	private static inline var OUTSIDE = 0xA5;
	private static inline var OPAQUE = 0xFF3366CC;

	public function new()
	{
		super();
	}

	// on Flash, the pixels of an Image are in a flash.display.BitmapData, not in the data this blur reads
	#if !flash
	public function testABlurOfARectLargerThanTheImageWritesNothingPastItsData():Void
	{
		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (alphaOnly in [false, true])
				{
					var label = pathName(native) + ", " + formatName(format) + (alphaOnly ? ", alpha only" : "");
					var image = viewImage(4, 4, 8 * 8 * 4, format, OPAQUE);

					// As BitmapData.applyFilter passes it on, a rect of the source, here larger than the destination
					var source = ImageFixture.create(8, 8, OPAQUE, format);
					blur(native, image.image, source, new Rectangle(0, 0, 8, 8), new Vector2(), 4, 4, 1, 1, alphaOnly);

					Assert.equals(-1, firstChanged(image.outer, image.length), label + ": the first byte written past the image's " + image.length);

					if (!alphaOnly)
					{
						assertPixels([for (i in 0...16) OPAQUE], image.image, 1, label + ": the blur of an even color");
					}
				}
			}
		}
	}

	public function testABlurOfAnImageOneRowTallReadsNothingPastItsData():Void
	{
		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (size in [[5, 1], [1, 1]])
				{
					var width = size[0];
					var label = pathName(native) + ", " + formatName(format) + ", " + width + "x1";
					var image = viewImage(width, 1, width * 4 * 2, format, OPAQUE);

					// The row after the image's, in the buffer but not the image's, is opaque black
					for (i in image.length...image.outer.length)
					{
						image.outer[i] = (i % 4 == (format == ARGB32 ? 0 : 3)) ? 0xFF : 0x00;
					}

					// Down and across: the only row there is to blur with is the image's
					blur(native, image.image, image.image, image.image.rect, new Vector2(), 0, 8, 1);
					assertPixels([for (i in 0...width) OPAQUE], image.image, 1, label + ", blurred down");

					blur(native, image.image, image.image, image.image.rect, new Vector2(), 8, 8, 2);
					assertPixels([for (i in 0...width) OPAQUE], image.image, 1, label + ", blurred both ways");
				}
			}
		}
	}

	public function testABlurOfARectOfNoSizeChangesNothing():Void
	{
		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (rect in [new Rectangle(0, 0, 0, 0), new Rectangle(0, 0, 0, 3), new Rectangle(0, 0, -2, -3), new Rectangle(1, 1, -3, -1)])
				{
					var label = pathName(native) + ", " + formatName(format) + ", " + rect.x + "," + rect.y + " " + rect.width + "x" + rect.height;
					var image = ImageFixture.create(4, 4, 0xC0408020, format);
					var before = ImageFixture.pixels(image);

					// The strength scales the blurred alpha, and here nothing is blurred
					try
					{
						blur(native, image, image, rect, new Vector2(), 4, 4, 1, 0.5);
					}
					catch (e:Dynamic)
					{
						Assert.fail(label + ": threw " + e);
						continue;
					}

					assertPixels(before, image, 0, label);
				}
			}
		}
	}

	/**
		The blur of an even opaque color is that color in every format, the alpha left opaque. With
		`alphaOnly` the blurred alpha is the image's and the other channels are 0. ARGB32 keeps its
		alpha in the first byte of each pixel, not the last.
	**/
	public function testABlurOfAnEvenOpaqueColorKeepsItInEveryFormat():Void
	{
		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (alphaOnly in [false, true])
				{
					for (strength in [1.0, 0.5])
					{
						var label = pathName(native) + ", " + formatName(format) + (alphaOnly ? ", alpha only" : "") + ", strength " + strength;
						var image = ImageFixture.create(7, 5, OPAQUE, format);

						blur(native, image, image, image.rect, new Vector2(), 4, 4, 2, strength, alphaOnly);

						var alpha = strength == 1 ? 0xFF : 0x7F;
						var expected = alphaOnly ? alpha << 24 : (alpha << 24) | (OPAQUE & 0xFFFFFF);

						// 255 halved is 127.5, which the strength truncates
						assertPixels([for (i in 0...35) expected], image, strength == 1 ? 0 : 1, label);
					}
				}
			}
		}
	}

	/**
		Of an even color with one pixel of another, in every format: the blurred alpha spreads from the
		one pixel and the blur is the same whichever byte the format keeps its alpha in.
	**/
	public function testABlurIsTheSameInEveryFormat():Void
	{
		for (native in paths())
		{
			for (alphaOnly in [false, true])
			{
				var results = [];

				for (format in FORMATS)
				{
					var image = ImageFixture.create(9, 7, 0x00000000, format);
					ImageFixture.poke(image, 4, 3, 0xFF80C040);
					blur(native, image, image, image.rect, new Vector2(), 4, 4, 1, 1, alphaOnly);
					results.push(ImageFixture.pixels(image));
				}

				var label = pathName(native) + (alphaOnly ? ", alpha only" : "");
				Assert.isTrue((results[0][4 + 3 * 9] >>> 24) > 0, label + ": the pixel blurred kept no alpha");
				Assert.isTrue((results[0][3 + 3 * 9] >>> 24) > 0, label + ": its alpha spread to no pixel beside it");

				for (i in 1...FORMATS.length)
				{
					assertPixels(results[0], blurredAs(results[i], 9, 7), 0, label + ", " + formatName(FORMATS[i]) + " against RGBA32");
				}
			}
		}
	}

	private static function blur(native:Bool, image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, blurX:Float, blurY:Float,
			quality:Int, strength:Float = 1, alphaOnly:Bool = false):Void
	{
		var enabled = CFFI.enabled;
		CFFI.enabled = native;

		try
		{
			ImageDataUtil.gaussianBlur(image, sourceImage, sourceRect, destPoint, blurX, blurY, quality, strength, null, alphaOnly);
		}
		catch (e:Dynamic)
		{
			CFFI.enabled = enabled;
			throw e;
		}

		CFFI.enabled = enabled;
	}

	private static function paths():Array<Bool>
	{
		#if (lime_cffi && !disable_cffi && !macro)
		return [true, false];
		#else
		return [false];
		#end
	}

	private static function pathName(native:Bool):String
	{
		return native ? "native" : "Haxe";
	}

	// An RGBA32 image holding the pixels read from another, to compare them with assertPixels
	private static function blurredAs(pixels:Array<Int>, width:Int, height:Int):Image
	{
		var image = ImageFixture.create(width, height, 0, RGBA32);

		for (y in 0...height)
		{
			for (x in 0...width)
			{
				ImageFixture.poke(image, x, y, pixels[x + y * width]);
			}
		}

		return image;
	}

	/**
		An image whose data is the first `width * height * 4` bytes of a buffer of `total` bytes, filled
		with `color`, and the buffer's other bytes with 0xA5.
	**/
	private static function viewImage(width:Int, height:Int, total:Int, format:PixelFormat, color:Int):{image:Image, outer:UInt8Array, length:Int}
	{
		var length = width * height * 4;
		var outer = new UInt8Array(total);

		for (i in 0...total)
		{
			outer[i] = OUTSIDE;
		}

		var buffer = new ImageBuffer(new UInt8Array(outer.buffer, 0, length), width, height, 32, format);
		var image = new Image(buffer, 0, 0, width, height, null, DATA);
		ImageFixture.fill(image, color);

		return {image: image, outer: outer, length: length};
	}

	private static function firstChanged(outer:UInt8Array, from:Int):Int
	{
		for (i in from...outer.length)
		{
			if (outer[i] != OUTSIDE) return i;
		}

		return -1;
	}
	#end
}
