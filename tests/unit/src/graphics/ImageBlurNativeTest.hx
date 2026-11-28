package graphics;

import haxe.PosInfos;
#if (lime_cffi && !disable_cffi && !macro)
import lime._internal.backend.native.NativeCFFI;
#end
import lime._internal.graphics.ImageDataUtil;
import lime._internal.graphics.StackBlur;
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
	`ImageDataUtil.gaussianBlur`, which runs natively where it can, against the blur in
	Haxe that it ran before: each byte of each buffer must be the one the Haxe blur writes.

	The images are random, seeded so that a failure comes back the same, and their
	pixels are mostly semi-transparent. On a target with no native code both sides run
	the same Haxe blur.
**/
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime._internal.graphics.StackBlur)
class ImageBlurNativeTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	private var seed:Float;

	public function new()
	{
		super();
	}

	// on Flash, the pixels of an Image are in a flash.display.BitmapData, not in the data this blur reads
	#if !flash
	public function testEachFormatAndOption():Void
	{
		#if (lime_cffi && !disable_cffi && !macro)
		Assert.isTrue(CFFI.enabled, "CFFI is not enabled, so the native blur is not compared");
		#end

		seed = 2222;

		for (format in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				for (alphaOnly in [false, true])
				{
					for (quality in [0, 1, 2, 3, 4])
					{
						for (sameImage in [false, true])
						{
							var dest = randomImage(23 + next(9), 17 + next(7), format, premultiplied);
							var source = sameImage ? null : randomImage(19 + next(9), 15 + next(7), FORMATS[next(3)], next(2) == 0);
							var sourceWidth = sameImage ? dest.width : source.width;
							var sourceHeight = sameImage ? dest.height : source.height;
							var blurX = [0, 1, 2, 3, 4, 5, 8, 13, 20][next(9)];
							var blurY = [0, 1, 2, 3, 4, 5, 8, 13, 20][next(9)];
							var strength = [1, 1, 0.5, 2, 1.3, 0][next(6)];
							var label = formatName(format) + (premultiplied ? " premultiplied" : "") + (alphaOnly ? " alpha only" : "") + ", quality "
								+ quality + (sameImage ? ", onto itself" : " from " + formatName(source.format) + (source.premultiplied ? " premultiplied" : ""))
								+ ", blur " + blurX + "x" + blurY + ", strength " + strength;

							var width = Std.int(Math.min(sourceWidth, dest.width));
							var height = Std.int(Math.min(sourceHeight, dest.height));

							check(label + ", whole", dest, source, new Rectangle(0, 0, width, height), new Vector2(), blurX, blurY, quality, strength,
								alphaOnly);

							// a part of the source, written away from the corner
							check(label + ", part", dest, source, new Rectangle(2, 3, width - 6, height - 7), new Vector2(3, 2), blurX, blurY, quality,
								strength, alphaOnly);
						}
					}
				}
			}
		}
	}

	public function testRectanglesAndPoints():Void
	{
		seed = 7;

		for (format in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				for (alphaOnly in [false, true])
				{
					var label = formatName(format) + (premultiplied ? " premultiplied" : "") + (alphaOnly ? " alpha only" : "");
					var dest = randomImage(26, 21, format, premultiplied);
					var source = randomImage(24, 18, FORMATS[next(3)], next(2) == 0);

					// One row: StackBlur also reads the row after it, which the buffer holds
					check(label + ", one row", dest, source, new Rectangle(1, 4, 20, 1), new Vector2(2, 5), 6, 6, 2, 1, alphaOnly);
					check(label + ", one row, no blur down", dest, source, new Rectangle(1, 4, 20, 1), new Vector2(2, 5), 6, 0, 2, 1.5, alphaOnly);
					check(label + ", one column", dest, source, new Rectangle(5, 1, 1, 15), new Vector2(0, 3), 6, 6, 3, 1, alphaOnly);
					check(label + ", one pixel", dest, source, new Rectangle(5, 5, 1, 1), new Vector2(7, 7), 4, 4, 1, 0.5, alphaOnly);
					check(label + ", two rows", dest, source, new Rectangle(0, 0, 24, 2), new Vector2(1, 1), 9, 9, 3, 1, alphaOnly);

					// Past the source's edges and the destination's, which the copy clips
					check(label + ", from past the top left", dest, source, new Rectangle(-3, -2, 14, 11), new Vector2(4, 4), 5, 7, 2, 1, alphaOnly);
					check(label + ", to past the top left", dest, source, new Rectangle(3, 2, 14, 11), new Vector2(-4, -5), 5, 7, 2, 1, alphaOnly);
					check(label + ", to past the bottom right", dest, source, new Rectangle(0, 0, 20, 16), new Vector2(15, 12), 4, 4, 3, 1, alphaOnly);
					check(label + ", from past the bottom right", dest, source, new Rectangle(10, 9, 20, 16), new Vector2(), 4, 4, 1, 2, alphaOnly);

					// Copied far from the corner: StackBlur still blurs the first pixels of the buffer
					check(label + ", away from the pixels blurred", dest, source, new Rectangle(0, 0, 8, 5), new Vector2(17, 15), 6, 6, 2, 1, alphaOnly);

					// Fractions, which StackBlur's size truncates and the copy rounds its own way
					check(label + ", fractions", dest, source, new Rectangle(1.5, 2.25, 15.75, 11.5), new Vector2(2.5, 1.75), 4.5, 3.49, 2, 1,
						alphaOnly);

					// Onto itself, where the copy reads pixels it also writes
					check(label + ", onto itself, overlapping", dest, null, new Rectangle(2, 2, 16, 12), new Vector2(4, 3), 6, 6, 2, 1, alphaOnly);
					check(label + ", onto itself, moved up", dest, null, new Rectangle(4, 5, 16, 12), new Vector2(1, 0), 6, 6, 2, 0.7, alphaOnly);

					// Images that are a part of a larger buffer
					var destPart = randomImage(18, 13, format, premultiplied, true, 25, 20, 4, 3);
					var sourcePart = randomImage(15, 12, FORMATS[next(3)], next(2) == 0, true, 21, 17, 3, 2);
					check(label + ", parts of buffers", destPart, sourcePart, new Rectangle(1, 1, 13, 10), new Vector2(2, 1), 5, 5, 2, 1, alphaOnly);
					check(label + ", part of a buffer onto itself", destPart, null, new Rectangle(0, 0, 18, 13), new Vector2(), 5, 5, 3, 1.4, alphaOnly);
				}
			}
		}
	}

	public function testBlurSizes():Void
	{
		seed = 31;

		var sizes:Array<Float> = [0, 0.4, 0.5, 1, 1.49, 1.5, 2, 2.5, 3, 7, 7.5, 31, 64, 300, 513, 514, 515, 1000, 40000, -0.5, -1, -2, -3.7];

		for (format in FORMATS)
		{
			for (alphaOnly in [false, true])
			{
				for (size in sizes)
				{
					var dest = randomImage(21, 16, format, next(2) == 0);
					var source = randomImage(21, 16, FORMATS[next(3)], next(2) == 0);
					var other = sizes[next(sizes.length)];
					var quality = next(4);
					var label = formatName(format) + (dest.premultiplied ? " premultiplied" : "") + (alphaOnly ? " alpha only" : "") + ", quality "
						+ quality + ", blur ";

					// A negative blur blurs nothing, and the strength still applies
					check(label + size + "x" + size, dest, source, source.rect, new Vector2(), size, size, quality, 0.6, alphaOnly);
					check(label + size + "x" + other, dest, source, source.rect, new Vector2(), size, other, quality, 1, alphaOnly);
					check(label + other + "x" + size, dest, source, new Rectangle(1, 2, 17, 12), new Vector2(2, 1), other, size, quality, 1.8, alphaOnly);
				}
			}
		}
	}

	public function testStrengths():Void
	{
		seed = 119;

		for (format in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				for (alphaOnly in [false, true])
				{
					for (strength in [0, 0.25, 0.5, 0.999, 1.0001, 1.5, 2, 3.7, 255, 1000, -0.5, -2])
					{
						var dest = randomImage(19, 14, format, premultiplied);
						var source = randomImage(17, 15, FORMATS[next(3)], next(2) == 0);
						var label = formatName(format) + (premultiplied ? " premultiplied" : "") + (alphaOnly ? " alpha only" : "") + ", strength "
							+ strength;

						check(label, dest, source, new Rectangle(0, 0, 17, 14), new Vector2(), 6, 4, 2, strength, alphaOnly);
						check(label + ", part", dest, source, new Rectangle(2, 1, 11, 9), new Vector2(5, 3), 4, 6, 1, strength, alphaOnly);
						check(label + ", no blur", dest, source, new Rectangle(1, 1, 12, 10), new Vector2(1, 2), 0, 0, 1, strength, alphaOnly);
					}
				}
			}
		}
	}

	public function testOpaqueImages():Void
	{
		seed = 5;

		for (format in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				for (alphaOnly in [false, true])
				{
					var label = formatName(format) + (premultiplied ? " premultiplied" : "") + (alphaOnly ? " alpha only" : "");
					var dest = randomImage(22, 17, format, premultiplied, false);
					var source = randomImage(20, 15, FORMATS[next(3)], next(2) == 0, next(2) == 0);

					check(label + ", opaque", dest, source, source.rect, new Vector2(1, 1), 8, 8, 3, 1, alphaOnly);
					check(label + ", opaque, strength", dest, source, new Rectangle(1, 2, 14, 10), new Vector2(3, 3), 5, 5, 2, 0.4, alphaOnly);
					check(label + ", opaque onto itself", dest, null, dest.rect, new Vector2(), 6, 6, 2, 1, alphaOnly);
				}
			}
		}
	}

	public function testRandomCases():Void
	{
		seed = 8406;

		for (round in 0...120)
		{
			var transparent = next(8) != 0;
			var dest = randomImage(1 + next(40), 2 + next(30), FORMATS[next(3)], next(2) == 0, transparent);
			var sameImage = next(3) == 0;
			var source = sameImage ? null : randomImage(1 + next(40), 1 + next(30), FORMATS[next(3)], next(2) == 0, next(8) != 0);
			var from = sameImage ? dest : source;

			// No larger than either image, so that the pixels StackBlur reads are in the buffer
			var width = 1 + next(Std.int(Math.min(from.width, dest.width)));
			var height = 1 + next(Std.int(Math.min(from.height, dest.height)));
			var sourceRect = new Rectangle(next(from.width + 6) - 3, next(from.height + 6) - 3, width, height);
			var destPoint = new Vector2(next(dest.width + 6) - 3, next(dest.height + 6) - 3);
			var blurX = next(5) == 0 ? next(100) / 4 : next(24);
			var blurY = next(5) == 0 ? next(100) / 4 : next(24);
			var quality = next(5);
			var strength = next(3) == 0 ? next(300) / 100 : 1;
			var alphaOnly = next(4) == 0;

			var label = "round " + round + ", " + formatName(dest.format) + " " + dest.width + "x" + dest.height + (dest.premultiplied ? " premultiplied" : "")
				+ (transparent ? "" : " opaque") + (sameImage ? ", onto itself" : ", from " + formatName(source.format) + " " + source.width + "x"
					+ source.height + (source.premultiplied ? " premultiplied" : ""))
				+ ", rect " + sourceRect.x + "," + sourceRect.y + " " + width + "x" + height + " to " + destPoint.x + "," + destPoint.y + ", blur " + blurX + "x"
				+ blurY + ", quality " + quality + ", strength " + strength + (alphaOnly ? ", alpha only" : "");

			check(label, dest, source, sourceRect, destPoint, blurX, blurY, quality, strength, alphaOnly);
		}
	}

	public function testTiming():Void
	{
		seed = 1;
		var size = #if neko 256 #else 512 #end;
		var image = randomImage(size, size, RGBA32, true);

		for (alphaOnly in [false, true])
		{
			for (quality in [1, 3])
			{
				var expected = copy(image);
				var actual = copy(image);
				var start = haxe.Timer.stamp();
				haxeGaussianBlur(expected, expected, expected.rect, new Vector2(), 16, 16, quality, 1.5, alphaOnly);
				var middle = haxe.Timer.stamp();
				ImageDataUtil.gaussianBlur(actual, actual, actual.rect, new Vector2(), 16, 16, quality, 1.5, null, alphaOnly);
				var end = haxe.Timer.stamp();
				trace("TIMING gaussianBlur " + size + "x" + size + " premultiplied, blur 16, quality " + quality + (alphaOnly ? ", alpha only" : "")
					+ ": Haxe " + Std.int((middle - start) * 1000) + " ms, native " + Std.int((end - middle) * 1000) + " ms");
				assertSameBytes(expected.buffer.data, actual.buffer.data, "timing");
			}
		}
	}

	#if (lime_cffi && !disable_cffi && !macro)
	// The native blur on its own, called as gaussianBlur calls it, against StackBlur's
	public function testNativeBlurWritesTheBytesStackBlurWrites():Void
	{
		seed = 64;

		for (round in 0...48)
		{
			var image = randomImage(3 + next(30), 2 + next(24), FORMATS[next(3)], false);
			var width = 1 + next(image.width);
			var height = 1 + next(image.height);
			var blurX:Float = [0, 1, 2, 5, 9, 16, 40, 600][next(8)];
			var blurY:Float = [0, 1, 2, 5, 9, 16, 40, 600][next(8)];
			var quality = next(5);
			var strength = next(2) == 0 ? 1 : next(400) / 100;
			var alphaOnly = next(2) == 0;
			var label = "round " + round + ", " + formatName(image.format) + " " + image.width + "x" + image.height + ", blurring " + width + "x" + height
				+ ", blur " + blurX + "x" + blurY + ", quality " + quality + ", strength " + strength + (alphaOnly ? ", alpha only" : "");

			var expected = copy(image);
			var actual = copy(image);

			if (alphaOnly)
			{
				StackBlur.__stackBlurCanvasAlpha(expected, width, height, blurX, blurY, quality);
			}
			else
			{
				StackBlur.__stackBlurCanvasRGBA(expected, width, height, blurX, blurY, quality);
			}

			applyStrength(expected, new Rectangle(0, 0, width, height), strength);

			// StackBlur takes the blur sizes and halves them into radii itself, as gaussianBlur does for the native blur
			NativeCFFI.lime_image_data_util_gaussian_blur(actual, width, height, Math.round(blurX) >> 1, Math.round(blurY) >> 1, quality, strength, alphaOnly);

			assertSameBytes(expected.buffer.data, actual.buffer.data, label);
		}
	}
	#end

	/**
		Blurs copies of `dest` and `source` both ways and compares every byte of both
		buffers. A null `source` blurs `dest` onto itself.
	**/
	private function check(label:String, dest:Image, source:Image, sourceRect:Rectangle, destPoint:Vector2, blurX:Float, blurY:Float, quality:Int,
			strength:Float, alphaOnly:Bool, ?pos:PosInfos):Void
	{
		var expectedDest = copy(dest);
		var actualDest = copy(dest);
		var expectedSource = source == null ? expectedDest : copy(source);
		var actualSource = source == null ? actualDest : copy(source);

		haxeGaussianBlur(expectedDest, expectedSource, sourceRect.clone(), destPoint.clone(), blurX, blurY, quality, strength, alphaOnly);
		var result = ImageDataUtil.gaussianBlur(actualDest, actualSource, sourceRect.clone(), destPoint.clone(), blurX, blurY, quality, strength, null,
			alphaOnly);

		Assert.isTrue(result == actualDest, label + ": returned another image", pos);
		assertSameBytes(expectedDest.buffer.data, actualDest.buffer.data, label, pos);
		Assert.equals(expectedDest.buffer.premultiplied, actualDest.buffer.premultiplied, label + ": premultiplied", pos);

		if (source != null)
		{
			assertSameBytes(expectedSource.buffer.data, actualSource.buffer.data, label + ", the source", pos);
			Assert.equals(expectedSource.buffer.premultiplied, actualSource.buffer.premultiplied, label + ": the source premultiplied", pos);
		}
	}

	// ImageDataUtil.gaussianBlur as it was before it ran natively
	private static function haxeGaussianBlur(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, blurX:Float, blurY:Float,
			quality:Int, strength:Float, alphaOnly:Bool):Image
	{
		var imagePremultiplied = !alphaOnly && image.premultiplied;
		if (imagePremultiplied) image.premultiplied = false;

		if (alphaOnly)
		{
			StackBlur.blurAlpha(image, sourceImage, sourceRect, destPoint, blurX, blurY, quality);
		}
		else
		{
			StackBlur.blur(image, sourceImage, sourceRect, destPoint, blurX, blurY, quality);
		}

		applyStrength(image, sourceRect, strength);

		image.dirty = true;
		image.version++;

		if (imagePremultiplied) image.premultiplied = true;

		return image;
	}

	private static function applyStrength(image:Image, sourceRect:Rectangle, strength:Float):Void
	{
		if (strength != 1)
		{
			var data = image.data;
			var alphaOffset = image.buffer.format == ARGB32 ? 0 : 3;
			var end = Std.int(Math.min(Std.int(sourceRect.width) * Std.int(sourceRect.height) * 4, data.length));
			var i = alphaOffset;
			var alpha:Float;

			while (i < end)
			{
				alpha = data[i] * strength;
				data[i] = alpha >= 0xFF ? 0xFF : (alpha <= 0 ? 0 : Std.int(alpha));
				i += 4;
			}
		}
	}

	private static function assertSameBytes(expected:UInt8Array, actual:UInt8Array, label:String, ?pos:PosInfos):Void
	{
		if (expected.length != actual.length)
		{
			Assert.fail(label + ": " + actual.length + " bytes, not " + expected.length, pos);
			return;
		}

		var first = -1;
		var differences = 0;

		for (i in 0...expected.length)
		{
			if (expected[i] != actual[i])
			{
				if (first < 0) first = i;
				differences++;
			}
		}

		if (differences == 0)
		{
			Assert.pass(label, pos);
		}
		else
		{
			Assert.fail(label + ": " + differences + " bytes differ, the first byte " + (first & 3) + " of pixel " + (first >> 2) + ", " + expected[first]
				+ " in Haxe and " + actual[first] + " here", pos);
		}
	}

	/**
		A random image, in a buffer of its own or a part of a larger one, of colors that
		are mostly semi-transparent: one in six is clear and one in six opaque.
	**/
	private function randomImage(width:Int, height:Int, format:PixelFormat, premultiplied:Bool, transparent:Bool = true, bufferWidth:Int = -1,
			bufferHeight:Int = -1, offsetX:Int = 0, offsetY:Int = 0):Image
	{
		if (bufferWidth < 0) bufferWidth = width;
		if (bufferHeight < 0) bufferHeight = height;

		var buffer = new ImageBuffer(new UInt8Array(bufferWidth * bufferHeight * 4), bufferWidth, bufferHeight, 32, format);
		buffer.premultiplied = premultiplied;
		buffer.transparent = transparent;

		var whole = new Image(buffer, 0, 0, bufferWidth, bufferHeight, null, DATA);
		var alpha:Int;

		for (y in 0...bufferHeight)
		{
			for (x in 0...bufferWidth)
			{
				alpha = switch (next(6))
				{
					case 0: 0;
					case 1: 0xFF;
					default: 1 + next(254);
				}

				if (!transparent) alpha = 0xFF;
				ImageFixture.poke(whole, x, y, ImageFixture.argb(alpha, next(256), next(256), next(256)));
			}
		}

		return new Image(buffer, offsetX, offsetY, width, height, null, DATA);
	}

	private static function copy(image:Image):Image
	{
		var buffer = image.buffer;
		var data = new UInt8Array(buffer.data.length);

		for (i in 0...data.length)
		{
			data[i] = buffer.data[i];
		}

		var copyBuffer = new ImageBuffer(data, buffer.width, buffer.height, buffer.bitsPerPixel, buffer.format);
		copyBuffer.premultiplied = buffer.premultiplied;
		copyBuffer.transparent = buffer.transparent;

		return new Image(copyBuffer, image.offsetX, image.offsetY, image.width, image.height, null, DATA);
	}

	// Park and Miller's generator. Its products are under 2^53, which a Float holds exactly. The
	// arithmetic is in Float on every target: Neko keeps an Int given to a Float variable as an
	// Int, whose products overflow its 31 bits.
	private function next(n:Int):Int
	{
		var product = seed * 16807.0;
		seed = product - Math.ffloor(product / 2147483647.0) * 2147483647.0;
		return Std.int(seed - Math.ffloor(seed / n) * n);
	}

	private static function formatName(format:PixelFormat):String
	{
		return ImageFixture.formatName(format);
	}
	#end
}
