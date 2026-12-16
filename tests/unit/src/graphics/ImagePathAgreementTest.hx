package graphics;

import haxe.io.Bytes;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.ImageChannel;
import lime.graphics.PixelFormat;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.system.Endian;
import lime.utils.BytePointer;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;

/**
	Each `Image` operation that has a native implementation as well as a Haxe one, run both ways on
	the same images and arguments. HTML5 runs the Haxe loops and every native target the C++ ones, so
	`Image`'s documentation, which names no target, asks for the same pixels from both.

	The images cover every combination of format, premultiplied alpha, transparency and being a part of
	a larger buffer, and the rectangles and points reach partly or wholly outside them, or have no size
	or a negative one. Every byte of every buffer is compared, the parts outside the images included,
	which neither operation may write.
**/
class ImagePathAgreementTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];
	private static var CHANNELS:Array<ImageChannel> = [RED, GREEN, BLUE, ALPHA];
	private static var OPERATIONS = ["<", "<=", ">", ">=", "==", "!="];
	private static inline var CASES = 1000;

	private var seed:Int;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		seed = 0x2545F491;
	}

	#if (lime_cffi && !macro)
	public function testColorTransformGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("colorTransform", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].colorTransform(args[0], args[1]);
			return null;
		}, function()
		{
			var image = randomImage();
			var matrix = new ColorMatrix();
			matrix.redMultiplier = randomMultiplier();
			matrix.greenMultiplier = randomMultiplier();
			matrix.blueMultiplier = randomMultiplier();
			matrix.alphaMultiplier = randomMultiplier();
			matrix.redOffset = randomOffset();
			matrix.greenOffset = randomOffset();
			matrix.blueOffset = randomOffset();
			matrix.alphaOffset = randomOffset();
			var rect = randomRect(image);
			return {
				images: [image],
				args: ([rect, matrix] : Array<Dynamic>),
				label: describe(image) + " rect " + rectString(rect) + " matrix " + [for (i in 0...20) matrix[i]].join(",")
			};
		});
	}

	public function testCopyChannelGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("copyChannel", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].copyChannel(images[1], args[0], args[1], args[2], args[3]);
			return null;
		}, function()
		{
			var dest = randomImage();
			var source = next(5) == 0 ? dest : randomImage();
			var rect = randomRect(source);
			var point = randomPoint(dest);
			var from = CHANNELS[next(4)];
			var to = CHANNELS[next(4)];
			return {
				images: [dest, source],
				args: ([rect, point, from, to] : Array<Dynamic>),
				label: "dest " + describe(dest) + (source == dest ? " source itself" : " source " + describe(source)) + " rect " + rectString(rect)
					+ " point " + point.x + "," + point.y + " " + from + " to " + to
			};
		});
	}

	public function testCopyPixelsGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("copyPixels", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].copyPixels(images[1], args[0], args[1], images[2], args[2], args[3]);
			return null;
		}, function()
		{
			var dest = randomImage();
			var source = next(6) == 0 ? dest : randomImage();
			var alpha = next(2) == 0 ? null : randomImage();
			var rect = randomRect(source);
			var point = randomPoint(dest);
			var alphaPoint = alpha == null || next(2) == 0 ? null : randomPoint(alpha);
			var mergeAlpha = next(2) == 0;
			return {
				images: [dest, source, alpha],
				args: ([rect, point, alphaPoint, mergeAlpha] : Array<Dynamic>),
				label: "dest " + describe(dest) + (source == dest ? " source itself" : " source " + describe(source))
					+ (alpha == null ? "" : " alpha " + describe(alpha)) + " rect " + rectString(rect) + " point " + point.x + "," + point.y
					+ (alphaPoint == null ? "" : " alphaPoint " + alphaPoint.x + "," + alphaPoint.y) + " mergeAlpha " + mergeAlpha
			};
		});
	}

	public function testFillRectGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("fillRect", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].fillRect(args[0], args[1], args[2]);
			return null;
		}, function()
		{
			var image = randomImage();
			var rect = next(4) == 0 ? new Rectangle(0, 0, image.width, image.height) : randomRect(image);
			var color = randomColor();
			var format = FORMATS[next(3)];
			return {
				images: [image],
				args: ([rect, color, format] : Array<Dynamic>),
				label: describe(image) + " rect " + rectString(rect) + " color " + ImageFixture.hex(color) + " as " + ImageFixture.formatName(format)
			};
		});
	}

	public function testFloodFillGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("floodFill", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].floodFill(args[0], args[1], args[2], args[3]);
			return null;
		}, function()
		{
			var image = randomImage(true);
			var x = next(image.width + 2) - 1;
			var y = next(image.height + 2) - 1;
			var color = randomColor();
			var format = FORMATS[next(3)];
			return {
				images: [image],
				args: ([x, y, color, format] : Array<Dynamic>),
				label: describe(image) + " at " + x + "," + y + " color " + ImageFixture.hex(color) + " as " + ImageFixture.formatName(format)
			};
		});
	}

	public function testMergeGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("merge", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].merge(images[1], args[0], args[1], args[2], args[3], args[4], args[5]);
			return null;
		}, function()
		{
			var dest = randomImage();
			var source = randomImage();
			var rect = randomRect(source);
			var point = randomPoint(dest);
			var multipliers = [for (i in 0...4) randomMergeMultiplier()];
			return {
				images: [dest, source],
				args: ([rect, point, multipliers[0], multipliers[1], multipliers[2], multipliers[3]] : Array<Dynamic>),
				label: "dest " + describe(dest) + " source " + describe(source) + " rect " + rectString(rect) + " point " + point.x + "," + point.y
					+ " multipliers " + multipliers.join(",")
			};
		});
	}

	public function testThresholdGivesThePixelsAndCountOfTheHaxeLoop():Void
	{
		compare("threshold", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			return images[0].threshold(images[1], args[0], args[1], args[2], args[3], args[4], args[5], args[6], args[7]);
		}, function()
		{
			var dest = randomImage();
			var source = next(5) == 0 ? dest : randomImage();
			var rect = randomRect(source);
			var point = randomPoint(dest);
			var operation = OPERATIONS[next(OPERATIONS.length)];
			var threshold = randomColor();
			var color = randomColor();
			var masks = [0xFFFFFFFF, 0xFF000000, 0x00FF0000, 0x0000FF00, 0x000000FF, 0x00FFFFFF, randomColor()];
			var mask = masks[next(masks.length)];
			var copySource = next(2) == 0;
			var format = FORMATS[next(3)];
			return {
				images: [dest, source],
				args: ([rect, point, operation, threshold, color, mask, copySource, format] : Array<Dynamic>),
				label: "dest " + describe(dest) + (source == dest ? " source itself" : " source " + describe(source)) + " rect " + rectString(rect)
					+ " point " + point.x + "," + point.y + " " + operation + " " + ImageFixture.hex(threshold) + " color " + ImageFixture.hex(color)
					+ " mask " + ImageFixture.hex(mask) + " copySource " + copySource + " as " + ImageFixture.formatName(format)
			};
		});
	}

	public function testGetPixelsGivesTheBytesOfTheHaxeLoop():Void
	{
		compare("getPixels", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			var bytes:Bytes = images[0].getPixels(args[0], args[1], args[2]);
			return bytes == null ? "null" : bytes.toHex();
		}, function()
		{
			var image = randomImage();
			var rect = randomRect(image);
			var format = FORMATS[next(3)];
			var endian = next(2) == 0 ? BIG_ENDIAN : LITTLE_ENDIAN;
			return {
				images: [image],
				args: ([rect, format, endian] : Array<Dynamic>),
				label: describe(image) + " rect " + rectString(rect) + " as " + ImageFixture.formatName(format) + " " + endian
			};
		});
	}

	public function testSetPixelsGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("setPixels", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].setPixels(args[0], new BytePointer(args[1], args[2]), args[3], args[4]);
			return null;
		}, function()
		{
			var image = randomImage();
			var rect = randomRect(image);
			var offset = next(3) * 4 + (next(4) == 0 ? 1 : 0);
			var bytes = Bytes.alloc(offset + 4 * (image.width + 3) * (image.height + 3));
			for (i in 0...bytes.length) bytes.set(i, next(256));
			var format = FORMATS[next(3)];
			var endian = next(2) == 0 ? BIG_ENDIAN : LITTLE_ENDIAN;
			return {
				images: [image],
				args: ([rect, bytes, offset, format, endian] : Array<Dynamic>),
				label: describe(image) + " rect " + rectString(rect) + " from offset " + offset + " as " + ImageFixture.formatName(format) + " " + endian
			};
		});
	}

	public function testPremultiplyingGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("premultiplied", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].premultiplied = args[0];
			return images[0].premultiplied;
		}, function()
		{
			var image = randomImage();
			var value = !image.premultiplied;
			return {
				images: [image],
				args: ([value] : Array<Dynamic>),
				label: describe(image) + " premultiplied = " + value
			};
		});
	}

	public function testChangingTheFormatGivesThePixelsOfTheHaxeLoop():Void
	{
		compare("format", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].format = args[0];
			return images[0].format;
		}, function()
		{
			var image = randomImage();
			var format = FORMATS[next(3)];
			return {
				images: [image],
				args: ([format] : Array<Dynamic>),
				label: describe(image) + " format = " + ImageFixture.formatName(format)
			};
		});
	}

	public function testResizeGivesThePixelsOfTheHaxeLoop():Void
	{
		// The blends are worked out in single precision natively and in double in Haxe, so a value
		// exactly half way between two may round either way: within a step of each other, and
		// ImageEdgeCaseTest checks the values themselves
		compare("resize", function(images:Array<Image>, args:Array<Dynamic>):Dynamic
		{
			images[0].resize(args[0], args[1]);
			return images[0].width + "x" + images[0].height;
		}, function()
		{
			var image = randomImage();
			var width = 1 + next(12);
			var height = 1 + next(12);
			return {
				images: [image],
				args: ([width, height] : Array<Dynamic>),
				label: describe(image) + " to " + width + "x" + height
			};
		}, 1);
	}

	/**
		Runs `CASES` cases made by `make` through `operation` on copies of their images, once with the
		native library and once without, and fails with the first few that differ.
	**/
	private function compare(name:String, operation:Array<Image>->Array<Dynamic>->Dynamic,
			make:Void->{images:Array<Image>, args:Array<Dynamic>, label:String}, tolerance:Int = 0):Void
	{
		var failures = [];
		var count = 0;
		var enabled = lime.system.CFFI.enabled;

		for (i in 0...CASES)
		{
			var testCase = make();
			var native = copyImages(testCase.images);
			var haxe = copyImages(testCase.images);
			var nativeResult:Dynamic = null;
			var haxeResult:Dynamic = null;
			var nativeError:String = null;
			var haxeError:String = null;

			try
			{
				nativeResult = operation(native, copyArgs(testCase.args));
			}
			catch (e:Dynamic)
			{
				nativeError = Std.string(e);
			}

			lime.system.CFFI.enabled = false;

			try
			{
				haxeResult = operation(haxe, copyArgs(testCase.args));
			}
			catch (e:Dynamic)
			{
				haxeError = Std.string(e);
			}

			lime.system.CFFI.enabled = enabled;

			var difference = null;

			if (nativeError != null && nativeError == haxeError)
			{
				// Both refuse the case the same way, which is for another test to judge
			}
			else if (nativeError != null || haxeError != null)
			{
				difference = "native " + (nativeError == null ? "returned" : "threw " + nativeError) + ", Haxe "
					+ (haxeError == null ? "returned" : "threw " + haxeError);
			}
			else if (Std.string(nativeResult) != Std.string(haxeResult))
			{
				difference = "native returned " + Std.string(nativeResult) + ", Haxe " + Std.string(haxeResult);
			}
			else
			{
				for (j in 0...native.length)
				{
					if (native[j] == null) continue;
					difference = compareBuffers(native[j], haxe[j], tolerance);
					if (difference != null)
					{
						difference = "image " + j + ": " + difference;
						break;
					}
				}
			}

			if (difference != null)
			{
				count++;
				if (failures.length < 4) failures.push(testCase.label + ": " + difference);
			}
		}

		Assert.isTrue(count == 0, name + ": " + count + " of " + CASES + " cases differ, such as\n  " + failures.join("\n  "));
	}
	#else
	public function testThereIsNoNativeLibraryToCompare():Void
	{
		Assert.pass();
	}
	#end

	private static function compareBuffers(native:Image, haxe:Image, tolerance:Int):String
	{
		if (native.width != haxe.width || native.height != haxe.height || native.offsetX != haxe.offsetX || native.offsetY != haxe.offsetY)
		{
			return "native is " + native.offsetX + "," + native.offsetY + " " + native.width + "x" + native.height + ", Haxe " + haxe.offsetX + ","
				+ haxe.offsetY + " " + haxe.width + "x" + haxe.height;
		}

		if (native.buffer.format != haxe.buffer.format || native.buffer.premultiplied != haxe.buffer.premultiplied)
		{
			return "native buffer is " + ImageFixture.formatName(native.buffer.format) + (native.buffer.premultiplied ? " premultiplied" : "")
				+ ", Haxe " + ImageFixture.formatName(haxe.buffer.format) + (haxe.buffer.premultiplied ? " premultiplied" : "");
		}

		var a = native.buffer.data;
		var b = haxe.buffer.data;

		if (a.length != b.length) return "native buffer has " + a.length + " bytes, Haxe " + b.length;

		var differing = 0;
		var first = -1;

		for (i in 0...a.length)
		{
			// As Ints, as UInt8Array gives UInts, whose difference is never below 0
			var step:Int = (a[i] : Int) - (b[i] : Int);
			if (step > tolerance || step < -tolerance)
			{
				if (first == -1) first = i;
				differing++;
			}
		}

		if (differing == 0) return null;

		var pixel = Std.int(first / 4);
		var x = pixel % native.buffer.width;
		var y = Std.int(pixel / native.buffer.width);
		var start = pixel * 4;
		return differing + " bytes differ" + (tolerance > 0 ? " by more than " + tolerance : "") + ", the first in the buffer's pixel " + x + "," + y + ": native [" + [for (k in 0...4) a[start + k]].join(" ")
			+ "], Haxe [" + [for (k in 0...4) b[start + k]].join(" ") + "]";
	}

	private static function copyImages(images:Array<Image>):Array<Image>
	{
		var copies:Array<Image> = [];

		for (i in 0...images.length)
		{
			var image = images[i];
			var earlier = images.indexOf(image);

			if (image == null)
			{
				copies.push(null);
			}
			else if (earlier < i)
			{
				// The same image twice stays one image
				copies.push(copies[earlier]);
			}
			else
			{
				var buffer = new ImageBuffer(new UInt8Array(image.buffer.data), image.buffer.width, image.buffer.height, 32, image.buffer.format);
				buffer.premultiplied = image.buffer.premultiplied;
				buffer.transparent = image.buffer.transparent;
				copies.push(new Image(buffer, image.offsetX, image.offsetY, image.width, image.height, null, DATA));
			}
		}

		return copies;
	}

	private static function copyArgs(args:Array<Dynamic>):Array<Dynamic>
	{
		return [
			for (arg in args)
				Std.isOfType(arg, Rectangle) ? (arg : Rectangle).clone() : (Std.isOfType(arg, Vector2) ? (arg : Vector2).clone() : arg)
		];
	}

	/**
		A random image of up to 9x9 pixels, often a part of a larger buffer. With `regions`, or at random,
		its pixels take a few colors, so that a flood fill or threshold finds areas of them.
	**/
	private function randomImage(regions:Bool = false):Image
	{
		var width = 1 + next(9);
		var height = 1 + next(9);
		var offsetX = 0;
		var offsetY = 0;
		var bufferWidth = width;
		var bufferHeight = height;

		if (next(2) == 0)
		{
			offsetX = next(3);
			offsetY = next(3);
			bufferWidth = width + offsetX + next(3);
			bufferHeight = height + offsetY + next(3);
		}

		var format = FORMATS[next(3)];
		var premultiplied = next(2) == 0;
		var transparent = next(4) != 0;
		var palette = regions || next(2) == 0 ? [for (i in 0...3) randomPixel(premultiplied, transparent)] : null;

		var data = new UInt8Array(bufferWidth * bufferHeight * 4);

		for (i in 0...bufferWidth * bufferHeight)
		{
			var pixel = palette != null ? palette[next(palette.length)] : randomPixel(premultiplied, transparent);
			var r = pixel[0], g = pixel[1], b = pixel[2], a = pixel[3];
			var p = i * 4;

			switch (format)
			{
				case ARGB32:
					data[p] = a;
					data[p + 1] = r;
					data[p + 2] = g;
					data[p + 3] = b;
				case BGRA32:
					data[p] = b;
					data[p + 1] = g;
					data[p + 2] = r;
					data[p + 3] = a;
				default:
					data[p] = r;
					data[p + 1] = g;
					data[p + 2] = b;
					data[p + 3] = a;
			}
		}

		var buffer = new ImageBuffer(data, bufferWidth, bufferHeight, 32, format);
		buffer.premultiplied = premultiplied;
		buffer.transparent = transparent;
		return new Image(buffer, offsetX, offsetY, width, height, null, DATA);
	}

	/**
		A pixel as stored: opaque in an opaque image, often clear or opaque otherwise, and in a
		premultiplied image never with a channel above its alpha.
	**/
	private function randomPixel(premultiplied:Bool, transparent:Bool):Array<Int>
	{
		var a = transparent ? [0, 0xFF, 1 + next(254), 1 + next(254)][next(4)] : 0xFF;
		var top = premultiplied ? a + 1 : 256;
		return [next(top), next(top), next(top), a];
	}

	private function randomColor():Int
	{
		return (next(256) << 24) | (next(256) << 16) | (next(256) << 8) | next(256);
	}

	private function randomRect(image:Image):Rectangle
	{
		var x = next(image.width + 4) - 2;
		var y = next(image.height + 4) - 2;
		var width = next(image.width + 4) - 1;
		var height = next(image.height + 4) - 1;
		return new Rectangle(x, y, width, height);
	}

	private function randomPoint(image:Image):Vector2
	{
		return new Vector2(next(image.width + 4) - 2, next(image.height + 4) - 2);
	}

	private function randomMultiplier():Float
	{
		return [0, 0.5, 1, 1, 2, next(300) / 100][next(6)];
	}

	private function randomOffset():Float
	{
		return [0, 0, 16, -16, next(511) - 255][next(5)];
	}

	private function randomMergeMultiplier():Int
	{
		return [0, 128, 256, next(257)][next(4)];
	}

	private static function rectString(rect:Rectangle):String
	{
		return rect.x + "," + rect.y + " " + rect.width + "x" + rect.height;
	}

	private static function describe(image:Image):String
	{
		return image.width + "x" + image.height + (image.offsetX != 0 || image.offsetY != 0 || image.width != image.buffer.width
			|| image.height != image.buffer.height ? " at " + image.offsetX + "," + image.offsetY + " of " + image.buffer.width + "x"
				+ image.buffer.height : "")
			+ " " + ImageFixture.formatName(image.buffer.format) + (image.buffer.premultiplied ? " premultiplied" : "")
			+ (image.buffer.transparent ? "" : " opaque");
	}

	// A xorshift generator, so each run makes the same cases
	private function next(bound:Int):Int
	{
		seed ^= seed << 13;
		seed ^= seed >>> 17;
		seed ^= seed << 5;
		var value = (seed >>> 1) % bound;
		return value < 0 ? -value : value;
	}
}
