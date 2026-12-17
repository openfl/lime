package graphics;

import graphics.ImageFixture.*;
import haxe.io.Bytes;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.PixelFormat;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.utils.BytePointer;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;

/**
	Cases at the edges of `Image` operations that the other image tests leave out: whole color offsets
	and multipliers in tenths through the native color tables, and `resize()` rounding each color and
	scaling a part of a larger buffer. Each runs through the native code and through the Haxe loop that
	HTML5 runs.
**/
class ImageEdgeCaseTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	private static inline var BLUE = 0xFF0000FF;
	private static inline var GREEN = 0xFF00FF00;
	private static inline var RED = 0xFFFF0000;

	public function new()
	{
		super();
	}

	public function testColorTransformMovesEachValueByAWholeOffset():Void
	{
		// 8.4 made a whole offset with a multiplier of 1 move each table entry by exactly that offset,
		// i + offset clamped to a byte. The native colorTransform builds its tables in C++, so each
		// offset is checked on every value through the image, not through ColorMatrix's own tables.
		forEachPath(function(path)
		{
			var failures = [];

			for (offset in -255...256)
			{
				var image = create(256, 1);
				for (i in 0...256)
				{
					// Red, green and blue are each i, and the alpha is i as well, but never 0
					poke(image, i, 0, argb(i == 0 ? 1 : i, i, i, i));
				}

				var matrix = new ColorMatrix();
				matrix.redOffset = offset;
				matrix.greenOffset = offset;
				matrix.blueOffset = offset;
				matrix.alphaOffset = offset;

				image.colorTransform(new Rectangle(0, 0, 256, 1), matrix);

				for (i in 0...256)
				{
					var expected = clamp(i + offset);
					var alpha = clamp((i == 0 ? 1 : i) + offset);
					var actual = peek(image, i, 0);
					if (actual != argb(alpha, expected, expected, expected) && failures.length < 6)
					{
						failures.push("offset " + offset + " of " + i + " gave " + hex(actual) + ", not " + hex(argb(alpha, expected, expected, expected)));
					}
				}
			}

			Assert.isTrue(failures.length == 0, path + ": " + failures.join("; "));
		});
	}

	public function testColorTransformScalesByMultipliersOfTenths():Void
	{
		// Flash's ColorTransform: each channel is multiplied by its multiplier. A multiplier of a
		// tenth times a value that is a multiple of ten is a whole number, which is the result
		// whichever way the rest is rounded, and the native tables are in single precision.
		forEachPath(function(path)
		{
			var failures = [];

			for (tenths in 1...30)
			{
				var image = create(26, 1);
				for (i in 0...26)
				{
					poke(image, i, 0, argb(0xFF, i * 10 > 255 ? 250 : i * 10, i * 10 > 255 ? 250 : i * 10, i * 10 > 255 ? 250 : i * 10));
				}

				var matrix = new ColorMatrix();
				matrix.redMultiplier = tenths / 10;
				matrix.greenMultiplier = tenths / 10;
				matrix.blueMultiplier = tenths / 10;

				image.colorTransform(new Rectangle(0, 0, 26, 1), matrix);

				for (i in 0...26)
				{
					var value = i * 10 > 255 ? 250 : i * 10;
					var expected = clamp(Std.int(value * tenths / 10));
					var actual = peek(image, i, 0);
					if (actual != argb(0xFF, expected, expected, expected) && failures.length < 6)
					{
						failures.push("multiplier " + (tenths / 10) + " of " + value + " gave " + hex(actual) + ", not " + hex(argb(0xFF, expected, expected, expected)));
					}
				}
			}

			Assert.isTrue(failures.length == 0, path + ": " + failures.join("; "));
		});
	}

	public function testResizeRoundsEachColorToTheNearestOfItsBilinearValue():Void
	{
		// Bilinear scaling, with the pixel centres lined up and the samples held at the edges, as
		// resize() samples: each color is the exact blend of its four neighbours, which is a
		// fraction of whole numbers, rounded to the nearest. The expected values are worked out
		// in whole numbers, so no rounding of the test's own can put them a step out. A value
		// exactly half way may go either way, as the weights are worked out in floating point.
		forEachPath(function(path)
		{
			var seed = 7;
			var failures = [];
			var differing = 0;

			for (round in 0...40)
			{
				seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
				var width = 1 + (seed >> 8) % 6;
				var height = 1 + (seed >> 12) % 6;
				var newWidth = 1 + (seed >> 16) % 13;
				var newHeight = 1 + (seed >> 20) % 13;

				var image = create(width, height);
				var channels = [];
				for (i in 0...width * height * 3)
				{
					seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
					channels.push((seed >> 16) & 0xFF);
				}
				for (y in 0...height)
				{
					for (x in 0...width)
					{
						var c = (y * width + x) * 3;
						poke(image, x, y, argb(0xFF, channels[c], channels[c + 1], channels[c + 2]));
					}
				}

				image.resize(newWidth, newHeight);

				for (y in 0...newHeight)
				{
					// v = ((y + 0.5) / newHeight) * height - 0.5, as vn / vd, held at 0
					var vd = 2 * newHeight;
					var vn = (2 * y + 1) * height - newHeight;
					if (vn < 0) vn = 0;
					var sy = Std.int(vn / vd);
					var vr = vn - sy * vd;
					var sy1 = sy < height - 1 ? sy + 1 : sy;

					for (x in 0...newWidth)
					{
						var ud = 2 * newWidth;
						var un = (2 * x + 1) * width - newWidth;
						if (un < 0) un = 0;
						var sx = Std.int(un / ud);
						var ur = un - sx * ud;
						var sx1 = sx < width - 1 ? sx + 1 : sx;

						var actual = read(image, x, y);

						for (k in 0...3)
						{
							var p00 = channels[(sy * width + sx) * 3 + k];
							var p10 = channels[(sy * width + sx1) * 3 + k];
							var p01 = channels[(sy1 * width + sx) * 3 + k];
							var p11 = channels[(sy1 * width + sx1) * 3 + k];
							var numerator = (p00 * (ud - ur) + p10 * ur) * (vd - vr) + (p01 * (ud - ur) + p11 * ur) * vr;
							var denominator = ud * vd;
							var expected = Std.int((2 * numerator + denominator) / (2 * denominator));
							var value = (actual >>> (16 - k * 8)) & 0xFF;
							// Exactly half way, either neighbour is the nearest
							var tie = (2 * numerator) % denominator == 0 && numerator % denominator != 0;

							if (value != expected && !(tie && value == expected - 1))
							{
								differing++;
								if (failures.length < 4)
								{
									failures.push(width + "x" + height + " to " + newWidth + "x" + newHeight + " at " + x + "," + y + " channel " + k + ": "
										+ value + ", not " + expected + " (" + numerator + "/" + denominator + ")");
								}
							}
						}
					}
				}
			}

			Assert.isTrue(differing == 0, path + ": " + differing + " colors differ, such as " + failures.join("; "));
		});
	}

	public function testResizeTakesAlphaFromThePixelEachSampleFallsOn():Void
	{
		// resize() takes alpha from the source pixel at or before each sample, not blended, while no
		// pixel around it is transparent. A sample that falls on a source pixel is that pixel: one
		// worked out a hair before it took its alpha from the pixel before, for some sizes only (#2808).
		// Keeping a width, 7 and 11 among them, keeps every column's alpha.
		forEachPath(function(path)
		{
			var seed = 11;
			var failures = [];
			var differing = 0;
			var sizes = [[11, 1, 11, 2], [7, 5, 7, 9], [9, 1, 3, 1], [1, 11, 2, 11], [9, 9, 9, 4]];

			for (round in 0...60)
			{
				seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
				var size = round < sizes.length ? sizes[round] : [
					1 + (seed >> 8) % 16,
					1 + (seed >> 12) % 16,
					1 + (seed >> 16) % 16,
					1 + (seed >> 20) % 16
				];
				var width = size[0], height = size[1], newWidth = size[2], newHeight = size[3];

				var image = create(width, height);
				var alphas = [];
				for (i in 0...width * height)
				{
					seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
					var alpha = 1 + (seed >> 16) % 255;
					alphas.push(alpha);
					poke(image, i % width, Std.int(i / width), argb(alpha, 0x40, 0x40, 0x40));
				}

				image.resize(newWidth, newHeight);

				for (y in 0...newHeight)
				{
					// v = ((y + 0.5) / newHeight) * height - 0.5, as vn / vd, held at 0
					var vn = (2 * y + 1) * height - newHeight;
					var sy = vn < 0 ? 0 : Std.int(vn / (2 * newHeight));

					for (x in 0...newWidth)
					{
						var un = (2 * x + 1) * width - newWidth;
						var sx = un < 0 ? 0 : Std.int(un / (2 * newWidth));

						var expected = alphas[sy * width + sx];
						var value = peek(image, x, y) >>> 24;

						if (value != expected)
						{
							differing++;
							if (failures.length < 4)
							{
								failures.push(width + "x" + height + " to " + newWidth + "x" + newHeight + " at " + x + "," + y + ": alpha " + value
									+ ", not " + expected + ", source pixel " + sx + "," + sy + "'s");
							}
						}
					}
				}
			}

			Assert.isTrue(differing == 0, path + ": " + differing + " alphas differ, such as " + failures.join("; "));
		});
	}

	public function testResizeOfAPartOfABufferScalesOnlyThatPart():Void
	{
		// An image that is part of a larger buffer is its own pixels alone, as every other operation
		// takes it. Resizing it scales those, whichever size it goes to, the buffer's own included.
		forEachPath(function(path)
		{
			for (size in [[3, 3], [2, 2], [4, 4], [5, 2]])
			{
				var buffer = new ImageBuffer(new UInt8Array(4 * 4 * 4), 4, 4);
				var whole = new Image(buffer, 0, 0, 4, 4, null, DATA);
				fill(whole, BLUE);
				var image = new Image(buffer, 2, 2, 2, 2, null, DATA);
				fill(image, RED);

				image.resize(size[0], size[1]);

				Assert.equals(size[0], image.width, path + " width");
				Assert.equals(size[1], image.height, path + " height");
				assertPixels([for (i in 0...size[0] * size[1]) RED], image, 0, path + " " + size[0] + "x" + size[1]);
			}
		});
	}

	private static inline function clamp(value:Int):Int
	{
		return value < 0 ? 0 : (value > 0xFF ? 0xFF : value);
	}

	/**
		Runs `test` through the native code where there is some, and through the Haxe loop, which is
		what HTML5 runs, with the native library turned off.
	**/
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
