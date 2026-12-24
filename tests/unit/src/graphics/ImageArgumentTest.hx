package graphics;

import graphics.ImageFixture.*;
import haxe.crypto.Base64;
import haxe.io.Bytes;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.utils.BytePointer;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;

/**
	What `Image` does with arguments out of the ordinary: the image itself as the source or the alpha image of an
	operation that writes over what is still to be read, rectangles with nothing in them, and no arguments at all.
	Operations on pixels run through the native code and through the Haxe loop that HTML5 runs.
**/
class ImageArgumentTest extends Test
{
	private static var SHIFTS = [[0, 0], [1, 0], [0, 1], [1, 1], [-1, 0], [0, -1], [-1, -1], [1, -1], [-1, 1]];

	public function new()
	{
		super();
	}

	public function testMergeWithinOneImageBlendsThePixelsAsTheyWere():Void
	{
		forEachShift(function(name, rect, point)
		{
			var image = varied(5, 5);
			var expected = varied(5, 5);
			expected.merge(varied(5, 5), rect, point, 128, 64, 192, 128);

			image.merge(image, rect, point, 128, 64, 192, 128);
			samePixels(expected, image, name);
		});
	}

	#if (js && html5)
	public function testMergeAndThresholdWithinOneCanvasReadThePixelsAsTheyWere():Void
	{
		var rect = new Rectangle(0, 0, 4, 4);
		var point = new Vector2(1, 1);

		for (threshold in [false, true])
		{
			var results = [for (own in [false, true])
			{
				var image = new Image(null, 0, 0, 5, 5, 0xFF, CANVAS);
				for (i in 0...25) image.setPixel(i % 5, Std.int(i / 5), number(i, 24 - i) & 0xFFFFFF, ARGB32);
				var source = own ? image : image.clone();

				if (threshold) image.threshold(source, rect, point, ">", 0x00080000, 0xFF00FF00, 0x00FF0000, true, ARGB32);
				else image.merge(source, rect, point, 128, 64, 192, 128);
				[for (i in 0...25) StringTools.hex(image.getPixel32(i % 5, Std.int(i / 5), ARGB32), 8)].join(" ");
			}];
			Assert.equals(results[0], results[1], threshold ? "threshold" : "merge");
		}
	}
	#end

	public function testThresholdWithinOneImageReadsThePixelsAsTheyWere():Void
	{
		forEachShift(function(name, rect, point)
		{
			var image = varied(5, 5);
			var expected = varied(5, 5);
			var expectedCount = expected.threshold(varied(5, 5), rect, point, ">", 0x00600000, 0xFF00FF00, 0x00FF0000, true, ARGB32);

			var count = image.threshold(image, rect, point, ">", 0x00600000, 0xFF00FF00, 0x00FF0000, true, ARGB32);
			samePixels(expected, image, name);
			Assert.equals(expectedCount, count, name);
		});
	}

	public function testCopyPixelsThroughTheImagesOwnAlphaReadsItAsItWas():Void
	{
		// The alpha image is the one written to, and its alpha is read from one corner as pixels are written at another
		forEachShift(function(name, rect, point)
		{
			for (merge in [false, true])
			{
				for (alphaPoint in [null, new Vector2(1, 1), new Vector2(0, 2)])
				{
					var source = numbered(5, 5);
					var image = varied(5, 5);
					var expected = varied(5, 5);
					expected.copyPixels(source, rect, point, varied(5, 5), alphaPoint, merge);

					image.copyPixels(source, rect, point, image, alphaPoint, merge);
					samePixels(expected, image, name + ", another source, alpha from " + alphaPoint + ", mergeAlpha " + merge);
				}
			}
		});
	}

	public function testCopyPixelsWithinOneImageReadsAlphaFromTheAlphaPoint():Void
	{
		forEachShift(function(name, rect, point)
		{
			for (merge in [false, true])
			{
				// Another corner than the source rectangle's, so the alpha is of other pixels than those copied
				for (alphaPoint in [new Vector2(rect.x + 1, rect.y), new Vector2(rect.x, rect.y + 1), new Vector2(0, 0)])
				{
					var image = varied(5, 5);
					var expected = varied(5, 5);
					expected.copyPixels(varied(5, 5), rect, point, varied(5, 5), alphaPoint, merge);

					image.copyPixels(image, rect, point, image, alphaPoint, merge);
					samePixels(expected, image, name + ", alpha from " + alphaPoint + ", mergeAlpha " + merge);
				}
			}
		});
	}

	public function testARectangleWithNothingInItReadsAndWritesNothing():Void
	{
		forEachPath(function(path)
		{
			var rects = [
				new Rectangle(1, 1, 0, 2), new Rectangle(1, 1, 2, 0), new Rectangle(3, 1, -2, 2), new Rectangle(1, 3, 2, -2), new Rectangle(3, 3, -2, -2),
				new Rectangle(5, 0, 2, 2), new Rectangle(0, 5, 2, 2), new Rectangle(-3, 0, 2, 2), new Rectangle(0, -3, 2, 2)
			];

			for (rect in rects)
			{
				var name = path + ", " + rect.x + ", " + rect.y + ", " + rect.width + ", " + rect.height;
				var image = varied(4, 4);

				var bytes:Bytes = null;
				try
				{
					bytes = image.getPixels(rect);
				}
				catch (e:Dynamic)
				{
					Assert.fail(name + ": getPixels() threw " + e);
				}
				Assert.equals(0, bytes == null ? -1 : bytes.length, name + ": bytes from getPixels()");

				image.setPixels(rect, new BytePointer(Bytes.alloc(64)));
				image.fillRect(rect, 0xFF00FFFF);
				var matrix = new ColorMatrix();
				matrix.redMultiplier = 0;
				image.colorTransform(rect, matrix);
				samePixels(varied(4, 4), image, name);
			}
		});
	}

	public function testOperationsWithoutASourceRectOrPointChangeNothing():Void
	{
		var source = numbered(4, 4);
		var rect = new Rectangle(0, 0, 4, 4);
		var point = new Vector2();
		var image = varied(4, 4);

		for (missing in 0...3)
		{
			var s = missing == 0 ? null : source;
			var r = missing == 1 ? null : rect;
			var p = missing == 2 ? null : point;

			image.copyPixels(s, r, p);
			image.copyChannel(s, r, p, RED, BLUE);
			image.merge(s, r, p, 256, 256, 256, 256);
			Assert.equals(0, image.threshold(s, r, p, "!=", 0, 0xFFFFFFFF));
		}

		Assert.isNull(image.getPixels(null));
		image.fillRect(null, 0xFFFFFFFF);
		image.setPixels(null, new BytePointer(Bytes.alloc(64)));
		samePixels(varied(4, 4), image, "");
	}

	public function testAnImageWithoutABufferTakesNoOperation():Void
	{
		var image = new Image();
		var source = numbered(4, 4);
		var rect = new Rectangle(0, 0, 4, 4);
		var point = new Vector2();

		image.copyPixels(source, rect, point);
		image.copyChannel(source, rect, point, RED, BLUE);
		image.merge(source, rect, point, 256, 256, 256, 256);
		Assert.equals(0, image.threshold(source, rect, point, "!=", 0, 0xFFFFFFFF));
		image.fillRect(rect, 0xFFFFFFFF);
		image.scroll(1, 1);
		image.resize(2, 2);
		Assert.isNull(image.getPixels(rect));
		Assert.isNull(image.buffer);
	}

	public function testResizingAnImageThatLeavesOutAnySideOfItsBuffer():Void
	{
		forEachPath(function(path)
		{
			// x, y, width and height in a buffer of 6 by 6
			for (part in [[1, 0, 5, 6], [0, 1, 6, 5], [0, 0, 5, 6], [0, 0, 6, 5], [1, 2, 3, 2]])
			{
				var whole = varied(6, 6);
				var image = new Image(whole.buffer, part[0], part[1], part[2], part[3], null, DATA);
				var alone = create(part[2], part[3]);
				alone.copyPixels(whole, new Rectangle(part[0], part[1], part[2], part[3]), new Vector2());

				image.resize(6, 6);
				alone.resize(6, 6);

				samePixels(alone, image, path + ", " + part);
				samePixels(varied(6, 6), whole, path + ", " + part + ", the image over the whole buffer");
			}
		});
	}

	public function testAnImageResizedToNothingIsClearWhenItGrowsAgain():Void
	{
		forEachPath(function(path)
		{
			for (size in [[0, 0], [0, 4], [4, 0]])
			{
				var image = varied(4, 4);
				image.resize(size[0], size[1]);
				Assert.equals(size[0] + "x" + size[1], image.width + "x" + image.height, path);

				image.resize(3, 2);
				Assert.equals("3x2", image.width + "x" + image.height, path);
				samePixels(create(3, 2), image, path + ", from " + size);
			}
		});
	}

	#if (js && html5)
	public function testACanvasResizedToNothingIsClearWhenItGrowsAgain():Void
	{
		for (size in [[0, 0], [0, 4], [4, 0]])
		{
			var image = new Image(null, 0, 0, 4, 4, 0xFF0000FF, CANVAS);
			image.resize(size[0], size[1]);
			image.resize(3, 2);
			Assert.equals("3x2", image.width + "x" + image.height);
			Assert.equals(0, image.getPixel32(1, 1), "from " + size);

			image.setPixel32(1, 1, 0xFF0000FF);
			Assert.equals(0xFF0000FF, image.getPixel32(1, 1), "from " + size);
		}
	}
	#end

	#if !(js && html5)
	public function testBase64ThatIsNotAnImageGivesNull():Void
	{
		// The documentation: "or returns `null` if this is not possible"
		Assert.isNull(Image.fromBase64(Base64.encode(Bytes.ofString("This is not an image, only some text")), "image/png"));
		Assert.isNull(Image.fromBase64("", "image/png"));
		Assert.isNull(Image.fromBase64(null, "image/png"));
	}
	#end

	public function testPowerOfTwoGrowsTheBufferAroundThePixels():Void
	{
		var image = varied(3, 5);
		Assert.isFalse(image.powerOfTwo);
		image.powerOfTwo = true;

		Assert.isTrue(image.powerOfTwo);
		Assert.equals("4x8", image.buffer.width + "x" + image.buffer.height);
		Assert.equals("3x5", image.width + "x" + image.height);
		samePixels(varied(3, 5), image, "the pixels of the image");

		var whole = new Image(image.buffer);
		Assert.equals(0, peek(whole, 3, 0), "beside them");
		Assert.equals(0, peek(whole, 0, 5), "below them");

		var version = image.version;
		image.powerOfTwo = true;
		Assert.equals(version, image.version, "an image whose size is a power of two already");
	}

	// Pixels of different colors and alphas, none of them 0
	private static function varied(width:Int, height:Int):Image
	{
		var image = create(width, height);
		for (y in 0...height)
		{
			for (x in 0...width)
			{
				var i = y * width + x + 1;
				poke(image, x, y, argb(40 + (i * 67) % 216, (i * 83) % 256, (i * 47) % 256, (i * 29) % 256));
			}
		}
		return image;
	}

	private static function samePixels(expected:Image, actual:Image, name:String):Void
	{
		Assert.equals(hex(expected), hex(actual), name);
	}

	private static function hex(image:Image):String
	{
		return [for (color in pixels(image)) StringTools.hex(color, 8)].join(" ");
	}

	private static function forEachShift(test:String->Rectangle->Vector2->Void):Void
	{
		forEachPath(function(path)
		{
			for (shift in SHIFTS)
			{
				test(path + ", moved by " + shift, new Rectangle(1, 1, 3, 3), new Vector2(1 + shift[0], 1 + shift[1]));
			}
		});
	}

	private static function forEachPath(test:String->Void):Void
	{
		#if (lime_cffi && !macro)
		test("native");

		var enabled = lime.system.CFFI.enabled;
		lime.system.CFFI.enabled = false;
		try
		{
			test("Haxe");
		}
		catch (e:Dynamic)
		{
			lime.system.CFFI.enabled = enabled;
			throw e;
		}
		lime.system.CFFI.enabled = enabled;
		#else
		test("Haxe");
		#end
	}
}
