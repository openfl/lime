package graphics;

import graphics.ImageFixture.*;
#if (js && html5)
import lime._internal.graphics.ImageCanvasUtil;
#end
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

	public function testABlurWithoutARectOrAPointChangesNothing():Void
	{
		for (native in paths())
		{
			var image = spots(9, 7, RGBA32, true);
			var before = ImageFixture.pixels(image);
			var version = image.version;

			blur(native, image, image, null, new Vector2(), 4, 4, 1);
			blur(native, image, image, image.rect, null, 4, 4, 1);

			assertPixels(before, image, 0, pathName(native));
			Assert.equals(version, image.version, pathName(native) + ": version");

			// Without a source, the image is blurred as it is
			var itself = spots(9, 7, RGBA32, true);
			blur(native, itself, itself, itself.rect, new Vector2(), 4, 4, 1);
			blur(native, image, null, image.rect, new Vector2(), 4, 4, 1);
			assertPixels(ImageFixture.pixels(itself), image, 0, pathName(native) + ", no source");
		}
	}

	public function testAPremultipliedImageBlursToTheSameColors():Void
	{
		for (native in paths())
		{
			var straight = spots(9, 7, RGBA32, false);
			var image = spots(9, 7, RGBA32, true);
			blur(native, straight, straight, straight.rect, new Vector2(), 4, 4, 2);
			blur(native, image, image, image.rect, new Vector2(), 4, 4, 2);

			for (y in 0...7)
			{
				for (x in 0...9)
				{
					var color = ImageFixture.read(straight, x, y);
					var a = color >>> 24;
					var expected = ImageFixture.argb(a, ImageFixture.premultiply((color >>> 16) & 0xFF, a), ImageFixture.premultiply((color >>> 8) & 0xFF, a),
						ImageFixture.premultiply(color & 0xFF, a));
					ImageFixture.assertColor(expected, ImageFixture.peek(image, x, y), 1, pathName(native) + ", pixel " + x + "," + y);
				}
			}
		}
	}

	/** An even color blurs to itself whatever its alpha **/
	public function testABlurOfAnEvenTranslucentColorKeepsIt():Void
	{
		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (premultiplied in [false, true])
				{
					for (color in [0x80408020, 0x40404040])
					{
						var image = ImageFixture.create(7, 5, color, format, premultiplied);
						blur(native, image, image, image.rect, new Vector2(), 4, 4, 2);
						assertPixels([for (i in 0...35) color], image, 4,
							pathName(native) + ", " + formatName(format) + (premultiplied ? " premultiplied" : ""));
					}
				}
			}
		}
	}

	/** What there is nothing to blur of keeps its colors: a size below 0, or a part under a pixel wide or tall **/
	public function testABlurThatBlursNothingKeepsTranslucentColors():Void
	{
		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (premultiplied in [false, true])
				{
					var label = pathName(native) + ", " + formatName(format) + (premultiplied ? " premultiplied" : "");
					var color = 0x80408020;
					var expected = [for (i in 0...35) color];

					var image = ImageFixture.create(7, 5, color, format, premultiplied);
					blur(native, image, image, image.rect, new Vector2(), -4, 4, 1);
					assertPixels(expected, image, 1, label + ", -4 by 4");
					Assert.equals(premultiplied, image.premultiplied);

					image = ImageFixture.create(7, 5, color, format, premultiplied);
					blur(native, image, image, new Rectangle(0, 0, 0.5, 5), new Vector2(), 4, 4, 1);
					assertPixels(expected, image, 1, label + ", half a pixel wide");

					image = ImageFixture.create(7, 5, color, format, premultiplied);
					blur(native, image, image, new Rectangle(0, 0, 7, 0.5), new Vector2(), 4, 4, 1);
					assertPixels(expected, image, 1, label + ", half a pixel tall");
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

	/**
		A blur into a part of an image: the pixels there are those of the same blur in an image of their
		own, and no other pixel changes. OpenFL's `DropShadowFilter` blurs a bitmap to its distance from the
		corner, which is rarely a whole number of pixels.
	**/
	public function testABlurIntoAPartOfAnImageBlursThatPartAlone():Void
	{
		var cases = [
			{name: "moved by a shadow's distance", rect: new Rectangle(0, 0, 14, 11), point: new Vector2(2.83, 2.83), x: 3, y: 3, width: 11, height: 8},
			{name: "a part to the corner", rect: new Rectangle(4, 3, 6, 5), point: new Vector2(), x: 0, y: 0, width: 6, height: 5},
			{name: "a part to the middle", rect: new Rectangle(1, 2, 7, 6), point: new Vector2(5, 3), x: 5, y: 3, width: 7, height: 6},
			{name: "whole rows below the first", rect: new Rectangle(0, 0, 14, 11), point: new Vector2(0, 4), x: 0, y: 4, width: 14, height: 7}
		];

		for (native in paths())
		{
			for (format in FORMATS)
			{
				for (premultiplied in [false, true])
				{
					for (alphaOnly in [false, true])
					{
						for (c in cases)
						{
							var label = pathName(native) + ", " + formatName(format) + (premultiplied ? " premultiplied" : "") + (alphaOnly ? ", alpha only" : "")
								+ ", " + c.name;
							var source = spots(14, 11, format, premultiplied);
							var image = ImageFixture.create(14, 11, OPAQUE, format, premultiplied);

							var own = ImageFixture.create(c.width, c.height, 0, format, premultiplied);
							var from = new Rectangle(c.rect.x, c.rect.y, c.width, c.height);
							blur(native, own, source, from, new Vector2(), 4, 6, 2, 0.8, alphaOnly);

							blur(native, image, source, c.rect, c.point, 4, 6, 2, 0.8, alphaOnly);

							assertPixels(within(14, 11, OPAQUE, own, c.x, c.y), image, 0, label);
							Assert.equals(premultiplied, image.premultiplied, label + ": premultiplied");
						}
					}
				}
			}
		}
	}

	#if (js && html5)
	/** An image drawn on a canvas, as most are on HTML5, blurs as one whose pixels are in memory **/
	public function testABlurIntoAPartOfACanvasBlursThatPartAlone():Void
	{
		for (alphaOnly in [false, true])
		{
			// Opaque or clear, as a canvas keeps those colors exactly
			var own = ImageFixture.create(7, 6, 0);
			blur(false, own, spots(14, 11, RGBA32, false), new Rectangle(1, 2, 7, 6), new Vector2(), 4, 6, 2, 1, alphaOnly);

			var source = spots(14, 11, RGBA32, false);
			var image = ImageFixture.create(14, 11, OPAQUE);
			ImageCanvasUtil.convertToCanvas(source);
			ImageCanvasUtil.convertToCanvas(image);
			blur(false, image, source, new Rectangle(1, 2, 7, 6), new Vector2(5.5, 3), 4, 6, 2, 1, alphaOnly);

			// A canvas takes the whole part of the point
			ImageCanvasUtil.convertToData(image);
			assertPixels(within(14, 11, OPAQUE, own, 5, 3), image, 0, alphaOnly ? "alpha only" : null);
		}
	}
	#end

	/**
		An image that is a part of a larger buffer blurs as it does in a buffer of its own, and the rest
		of the buffer keeps its pixels.
	**/
	public function testABlurOfAnImageWithinALargerBufferBlursTheImageAlone():Void
	{
		for (native in paths())
		{
			for (alphaOnly in [false, true])
			{
				var label = pathName(native) + (alphaOnly ? ", alpha only" : "");
				var whole = ImageFixture.create(15, 12, OPAQUE);
				var image = new Image(whole.buffer, 3, 2, 9, 7, null, DATA);
				var own = spots(9, 7, RGBA32, false);

				for (y in 0...7)
				{
					for (x in 0...9)
					{
						ImageFixture.poke(image, x, y, ImageFixture.read(own, x, y));
					}
				}

				blur(native, own, own, own.rect, new Vector2(), 4, 4, 1, 1, alphaOnly);
				blur(native, image, image, image.rect, new Vector2(), 4, 4, 1, 1, alphaOnly);

				assertPixels(within(15, 12, OPAQUE, own, 3, 2), whole, 0, label);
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

	// Opaque spots on nothing, one of them at an edge
	private static function spots(width:Int, height:Int, format:PixelFormat, premultiplied:Bool):Image
	{
		var image = ImageFixture.create(width, height, 0, format, premultiplied);
		ImageFixture.poke(image, 0, 4, 0xFFFF0000);
		ImageFixture.poke(image, 5, 3, 0xFF80C040);
		ImageFixture.poke(image, 6, 4, 0xFF2040FF);
		ImageFixture.poke(image, width - 1, height - 1, 0xFF00FF80);
		return image;
	}

	// The pixels of an image of one color with another image at x, y
	private static function within(width:Int, height:Int, color:Int, part:Image, x:Int, y:Int):Array<Int>
	{
		var pixels = [for (i in 0...width * height) color];

		for (row in 0...part.height)
		{
			for (column in 0...part.width)
			{
				pixels[(y + row) * width + x + column] = ImageFixture.read(part, column, row);
			}
		}

		return pixels;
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
