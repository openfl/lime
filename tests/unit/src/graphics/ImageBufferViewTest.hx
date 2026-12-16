package graphics;

import haxe.io.Bytes;
import lime._internal.graphics.ImageDataUtil;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.ImageChannel;
import lime.graphics.PixelFormat;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;

/**
	Image operations on an `ImageBuffer` whose data is a `UInt8Array` viewing a part of a larger
	buffer, from a `byteOffset` past its start. A typed array is its view alone, as in ECMAScript,
	which Lime's typed arrays follow: element 0 is the byte at `byteOffset`, and the bytes before and
	after the view are not the array's. An `ImageBuffer` holds its pixels in `data`, so an operation
	on an image over such a view changes the view's bytes as it changes those of the same image in a
	buffer of its own, reads the pixels it reads from there, and changes no byte outside the view.

	Each case is run on an image in a buffer of its own and on the same pixels in a view, and the
	two compared byte for byte. The buffer around the view is filled with 0xA5.
**/
class ImageBufferViewTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	private static inline var WIDTH = 6;
	private static inline var HEIGHT = 5;
	// Bytes before and after the view, a whole number of pixels so the view is aligned as an image is
	private static inline var BEFORE = 40;
	private static inline var AFTER = 24;
	private static inline var OUTSIDE = 0xA5;

	public function new()
	{
		super();
	}

	// On Flash, an image's pixels are in a BitmapData, not in its buffer's data
	#if !flash
	public function testOperationsOnAnImageOverAViewChangeOnlyTheViewsBytes():Void
	{
		var operations:Array<{name:String, run:Image->Void}> = [
			{name: "fillRect", run: function(image) image.fillRect(new Rectangle(1, 1, 3, 2), 0x80FF2040, ARGB32)},
			{name: "fillRect of the whole image", run: function(image) image.fillRect(image.rect, 0xFF336699, ARGB32)},
			{name: "floodFill", run: function(image) image.floodFill(0, 0, 0xFF10E020, ARGB32)},
			{name: "setPixel32", run: function(image) image.setPixel32(2, 3, 0xC0123456, ARGB32)},
			{
				name: "setPixels",
				run: function(image)
				{
					var bytes = Bytes.alloc(3 * 2 * 4);
					for (i in 0...bytes.length) bytes.set(i, (i * 37 + 11) & 0xFF);
					image.setPixels(new Rectangle(2, 1, 3, 2), bytes, ARGB32);
				}
			},
			{
				name: "colorTransform",
				run: function(image)
				{
					var matrix = new ColorMatrix();
					matrix.redMultiplier = 0.5;
					matrix.greenOffset = 40;
					matrix.alphaMultiplier = 0.75;
					image.colorTransform(new Rectangle(0, 1, 5, 3), matrix);
				}
			},
			{name: "scroll", run: function(image) image.scroll(1, 2)},
			{name: "copyPixels within the image", run: function(image) image.copyPixels(image, new Rectangle(0, 0, 3, 3), new Vector2(2, 1))},
			{
				name: "copyPixels from another image",
				run: function(image) image.copyPixels(other(image.format), new Rectangle(1, 0, 4, 3), new Vector2(1, 1))
			},
			{
				name: "copyPixels merging alpha",
				run: function(image) image.copyPixels(other(image.format), new Rectangle(0, 0, 5, 4), new Vector2(0, 1), null, null, true)
			},
			{
				name: "copyChannel",
				run: function(image) image.copyChannel(other(image.format), new Rectangle(0, 0, 4, 4), new Vector2(1, 0), ImageChannel.RED, ImageChannel.BLUE)
			},
			{name: "merge", run: function(image) image.merge(other(image.format), new Rectangle(0, 0, 5, 5), new Vector2(), 128, 64, 200, 160)},
			{
				name: "threshold",
				run: function(image) image.threshold(other(image.format), new Rectangle(0, 0, 6, 4), new Vector2(), ">", 0x80000000, 0xFF00FF00, 0xFF000000,
					true)
			},
			{name: "premultiplied = true", run: function(image) image.premultiplied = true},
			{name: "format = BGRA32", run: function(image) image.format = (image.format == BGRA32 ? RGBA32 : BGRA32)},
			{
				name: "gaussianBlur",
				run: function(image) ImageDataUtil.gaussianBlur(image, image, new Rectangle(0, 0, WIDTH, HEIGHT), new Vector2(), 4, 4, 1)
			}
		];

		for (format in FORMATS)
		{
			for (operation in operations)
			{
				var seed = 17 + operations.indexOf(operation) * 3 + FORMATS.indexOf(format);
				var own = ownImage(format, seed);
				var viewed = viewedImage(format, seed);

				operation.run(own);
				operation.run(viewed.image);

				compare(formatName(format) + ", " + operation.name, own, viewed);
			}
		}
	}

	public function testAnImageOverAViewIsUnmultipliedFromItsOwnBytes():Void
	{
		for (format in FORMATS)
		{
			var own = ownImage(format, 5, true);
			var viewed = viewedImage(format, 5, true);

			own.premultiplied = false;
			viewed.image.premultiplied = false;

			compare(formatName(format) + ", premultiplied = false", own, viewed);
		}
	}

	public function testOperationsReadTheirSourceFromTheViewsBytes():Void
	{
		var reads:Array<{name:String, run:Image->Image}> = [
			{
				name: "copyPixels",
				run: function(source)
				{
					var dest = blank(source.format);
					dest.copyPixels(source, new Rectangle(1, 1, 4, 3), new Vector2(0, 1));
					return dest;
				}
			},
			{
				name: "copyPixels through it as the alpha image",
				run: function(source)
				{
					var dest = blank(source.format);
					dest.copyPixels(other(source.format), new Rectangle(0, 0, 5, 4), new Vector2(), source, new Vector2(1, 1));
					return dest;
				}
			},
			{
				name: "copyChannel",
				run: function(source)
				{
					var dest = blank(source.format);
					dest.copyChannel(source, new Rectangle(0, 0, 5, 5), new Vector2(), ImageChannel.GREEN, ImageChannel.ALPHA);
					return dest;
				}
			},
			{
				name: "merge",
				run: function(source)
				{
					var dest = blank(source.format);
					dest.merge(source, new Rectangle(1, 0, 5, 4), new Vector2(), 100, 150, 200, 250);
					return dest;
				}
			},
			{
				name: "threshold",
				run: function(source)
				{
					var dest = blank(source.format);
					dest.threshold(source, new Rectangle(0, 0, 6, 5), new Vector2(), "<", 0x80000000, 0xFFFF0000, 0xFF000000, true);
					return dest;
				}
			},
			{
				name: "resize",
				run: function(source)
				{
					source.resize(9, 7);
					return source;
				}
			}
		];

		for (format in FORMATS)
		{
			for (read in reads)
			{
				var seed = 41 + reads.indexOf(read) * 3 + FORMATS.indexOf(format);
				var label = formatName(format) + ", " + read.name;
				var viewed = viewedImage(format, seed);
				var expected = read.run(ownImage(format, seed));
				var actual = read.run(viewed.image);

				Assert.equals(bytesOf(expected.buffer.data).toHex(), bytesOf(actual.buffer.data).toHex(), label + ": the pixels read from the view");
			}

			var seed = 61 + FORMATS.indexOf(format);
			var own = ownImage(format, seed);
			var viewed = viewedImage(format, seed);
			var rect = new Rectangle(1, 1, 4, 3);

			Assert.equals(own.getPixels(rect, ARGB32).toHex(), viewed.image.getPixels(rect, ARGB32).toHex(), formatName(format) + ", getPixels");
			Assert.equals(own.getPixel32(3, 2, ARGB32), viewed.image.getPixel32(3, 2, ARGB32), formatName(format) + ", getPixel32");

			var expectedBounds = own.getColorBoundsRect(0xFF000000, 0xFF000000);
			var actualBounds = viewed.image.getColorBoundsRect(0xFF000000, 0xFF000000);
			Assert.isTrue(expectedBounds.equals(actualBounds), formatName(format) + ", getColorBoundsRect: " + actualBounds + ", not " + expectedBounds);
		}
	}

	private function compare(label:String, own:Image, viewed:{image:Image, outer:UInt8Array}):Void
	{
		var expected = bytesOf(own.buffer.data).toHex();
		var actual = bytesOf(viewed.image.buffer.data).toHex();
		Assert.equals(expected, actual, label + ": the view's bytes");

		var outer = viewed.outer;
		var changed = [];

		for (i in 0...outer.length)
		{
			if ((i < BEFORE || i >= outer.length - AFTER) && outer[i] != OUTSIDE)
			{
				changed.push(i);
			}
		}

		Assert.equals(0, changed.length, label + ": bytes outside the view were written, from byte " + (changed.length > 0 ? changed[0] : -1) + " of "
			+ outer.length + ", the view being bytes " + BEFORE + " to " + (outer.length - AFTER));

		Assert.equals(own.buffer.format, viewed.image.buffer.format, label + ": format");
		Assert.equals(own.buffer.premultiplied, viewed.image.buffer.premultiplied, label + ": premultiplied");
	}

	private static function ownImage(format:PixelFormat, seed:Int, premultiplied:Bool = false):Image
	{
		var buffer = new ImageBuffer(new UInt8Array(WIDTH * HEIGHT * 4), WIDTH, HEIGHT, 32, format);
		fillRandom(buffer.data, seed, premultiplied);
		buffer.premultiplied = premultiplied;
		return new Image(buffer, 0, 0, WIDTH, HEIGHT, null, DATA);
	}

	private static function viewedImage(format:PixelFormat, seed:Int, premultiplied:Bool = false):{image:Image, outer:UInt8Array}
	{
		var length = WIDTH * HEIGHT * 4;
		var outer = new UInt8Array(BEFORE + length + AFTER);

		for (i in 0...outer.length)
		{
			outer[i] = OUTSIDE;
		}

		var view = new UInt8Array(outer.buffer, BEFORE, length);
		fillRandom(view, seed, premultiplied);

		var buffer = new ImageBuffer(view, WIDTH, HEIGHT, 32, format);
		buffer.premultiplied = premultiplied;

		return {image: new Image(buffer, 0, 0, WIDTH, HEIGHT, null, DATA), outer: outer};
	}

	private static function blank(format:PixelFormat):Image
	{
		var buffer = new ImageBuffer(new UInt8Array(WIDTH * HEIGHT * 4), WIDTH, HEIGHT, 32, format);
		return new Image(buffer, 0, 0, WIDTH, HEIGHT, null, DATA);
	}

	// Another image of random pixels, the same each time for a format
	private static function other(format:PixelFormat):Image
	{
		return ownImage(format, 1000 + FORMATS.indexOf(format));
	}

	/**
		Random bytes, mostly of translucent pixels. Premultiplied, no color byte is greater than its
		alpha, which is in the first byte of each pixel or the last, whichever the format puts it in;
		as every format's alpha is first or last, both are kept at or above the other two.
	**/
	private static function fillRandom(data:UInt8Array, seed:Int, premultiplied:Bool):Void
	{
		var state = seed;

		for (i in 0...data.length)
		{
			state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
			data[i] = (state >> 16) & 0xFF;
		}

		if (premultiplied)
		{
			var i = 0;

			while (i < data.length)
			{
				var alpha = data[i] > data[i + 3] ? data[i] : data[i + 3];
				data[i] = alpha;
				data[i + 3] = alpha;
				if (data[i + 1] > alpha) data[i + 1] = alpha;
				if (data[i + 2] > alpha) data[i + 2] = alpha;
				i += 4;
			}
		}
	}

	private static function bytesOf(data:UInt8Array):Bytes
	{
		var bytes = Bytes.alloc(data.length);

		for (i in 0...data.length)
		{
			bytes.set(i, data[i]);
		}

		return bytes;
	}

	private static function formatName(format:PixelFormat):String
	{
		return ImageFixture.formatName(format);
	}
	#end
}
