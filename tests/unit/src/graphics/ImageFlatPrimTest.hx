package graphics;

#if (cpp && !cppia && lime_cffi && !macro)
import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
import lime._internal.backend.native.NativeImageDataUtil;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.PixelFormat;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.utils.UInt8Array;
#end
import utest.Assert;
import utest.Test;

/**
	On hxcpp, image operations reach native code through the flat prims, which take each
	image's fields as plain values and the address of its data. The prims that take the
	images themselves stay, for Neko and for anything built against an older Lime, and the
	two must give the same bytes. Each test here runs one operation on two copies of the same
	images, one copy through each prim, and compares every byte of every buffer and anything
	the operation returns, so that a field passed in the wrong place, a view read from the
	wrong part of its buffer, or a rect or point read differently fails.

	The images are drawn at random: buffers in each format, straight or premultiplied,
	transparent or opaque, some with their data starting partway into its bytes, and images
	that are the whole of a buffer or a view into part of it, sometimes sharing one buffer or
	being one image. Rects and points are drawn to be negative, fractional, empty or past the
	edges, which `Image` clips before they reach `ImageDataUtil`, but which the prims take as
	they are.
**/
@:access(lime._internal.backend.native.NativeCFFI)
class ImageFlatPrimTest extends Test
{
	#if (cpp && !cppia && lime_cffi && !macro)
	private static inline var ROUNDS = 400;

	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];
	#end

	public function new()
	{
		super();
	}

	#if (cpp && !cppia && lime_cffi && !macro)
	public function testColorTransformGivesWhatTheObjectPrimGives():Void
	{
		check(0x11, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var rect = randomRect(random, image);
			var colorMatrix = new ColorMatrix();
			colorMatrix.redMultiplier = random.range(-4, 12) / 4;
			colorMatrix.greenMultiplier = random.range(-4, 12) / 4;
			colorMatrix.blueMultiplier = random.range(-4, 12) / 4;
			colorMatrix.alphaMultiplier = random.range(-4, 12) / 4;
			colorMatrix.redOffset = random.range(-300, 300);
			colorMatrix.greenOffset = random.range(-300, 300);
			colorMatrix.blueOffset = random.range(-300, 300);
			colorMatrix.alphaOffset = random.range(-300, 300);
			scene.note('rect ${rectString(rect)}, matrix ${[for (i in 0...20) (colorMatrix : lime.utils.Float32Array)[i]]}');

			if (flat)
			{
				NativeImageDataUtil.colorTransform(image, rect, colorMatrix);
			}
			else
			{
				NativeCFFI.lime_image_data_util_color_transform(image, rect, colorMatrix);
			}

			return "";
		});
	}

	public function testCopyChannelGivesWhatTheObjectPrimGives():Void
	{
		check(0x22, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var sourceImage = scene.images[1];
			var sourceRect = randomRect(random, sourceImage);
			var destPoint = randomPoint(random, image);
			var srcChannel = random.int(4);
			var destChannel = random.int(4);
			scene.note('sourceRect ${rectString(sourceRect)}, destPoint ${pointString(destPoint)}, channel $srcChannel to $destChannel');

			if (flat)
			{
				NativeImageDataUtil.copyChannel(image, sourceImage, sourceRect, destPoint, srcChannel, destChannel);
			}
			else
			{
				NativeCFFI.lime_image_data_util_copy_channel(image, sourceImage, sourceRect, destPoint, srcChannel, destChannel);
			}

			return "";
		});
	}

	public function testCopyPixelsGivesWhatTheObjectPrimGives():Void
	{
		check(0x33, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var sourceImage = scene.images[1];
			var sourceRect = randomRect(random, sourceImage);
			var destPoint = randomPoint(random, image);
			var alphaImage = random.chance(1, 3) ? scene.images[2] : null;
			var alphaPoint = (alphaImage != null && random.chance(3, 4)) ? randomPoint(random, alphaImage) : null;
			// Copying rows of one buffer onto rows of the same buffer is a memcpy that may overlap, whose
			// result can depend on where the buffer is, so those copies are always merged, pixel by pixel
			var mergeAlpha = (image.buffer == sourceImage.buffer) || random.chance(1, 2);
			scene.note('sourceRect ${rectString(sourceRect)}, destPoint ${pointString(destPoint)}, alphaImage ${alphaImage != null}, alphaPoint ${pointString(alphaPoint)}, mergeAlpha $mergeAlpha');

			if (flat)
			{
				NativeImageDataUtil.copyPixels(image, sourceImage, sourceRect, destPoint, alphaImage, alphaPoint, mergeAlpha);
			}
			else
			{
				NativeCFFI.lime_image_data_util_copy_pixels(image, sourceImage, sourceRect, destPoint, alphaImage, alphaPoint, mergeAlpha);
			}

			return "";
		});
	}

	public function testCopyPixelsWithoutDataGivesWhatTheObjectPrimGives():Void
	{
		// Neither copies, whether the data is missing or empty, and neither fails
		var whole = new ImageBuffer(new UInt8Array(4 * 4 * 4), 4, 4);
		var empty = new ImageBuffer(new UInt8Array(0), 0, 0);
		var missing = new ImageBuffer(null, 4, 4);

		for (pair in [[whole, empty], [empty, whole], [whole, missing], [missing, whole], [missing, missing]])
		{
			for (flat in [true, false])
			{
				var image = new Image(pair[0], 0, 0, pair[0].width, pair[0].height, null, DATA);
				var sourceImage = new Image(pair[1], 0, 0, pair[1].width, pair[1].height, null, DATA);
				var rect = new Rectangle(0, 0, 4, 4);
				var point = new Vector2(0, 0);

				if (flat)
				{
					NativeImageDataUtil.copyPixels(image, sourceImage, rect, point, null, null, false);
				}
				else
				{
					NativeCFFI.lime_image_data_util_copy_pixels(image, sourceImage, rect, point, null, null, false);
				}
			}
		}

		for (i in 0...whole.data.length)
		{
			if (whole.data[i] != 0)
			{
				Assert.fail('byte $i of the image with data is ${whole.data[i]}');
				return;
			}
		}

		Assert.pass();
	}

	public function testFillRectGivesWhatTheObjectPrimGives():Void
	{
		check(0x44, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var rect = randomRect(random, image);
			var color = switch (random.int(4))
			{
				// A grey or clear color over the whole of a whole buffer is set with memset
				case 0: [0, 0xFFFFFFFF, 0x80808080, 0x7F7F7F7F][random.int(4)];
				case 1: random.next() | 0xFF;
				default: random.next();
			}
			scene.note('rect ${rectString(rect)}, color ${StringTools.hex(color, 8)}');

			if (flat)
			{
				NativeImageDataUtil.fillRect(image, rect, color);
			}
			else
			{
				NativeCFFI.lime_image_data_util_fill_rect(image, rect, (color >> 16) & 0xFFFF, color & 0xFFFF);
			}

			return "";
		});
	}

	public function testFloodFillGivesWhatTheObjectPrimGives():Void
	{
		check(0x55, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var x = random.range(-2, image.width + 1);
			var y = random.range(-2, image.height + 1);
			var color = random.chance(1, 4) ? scene.peek(image, random.int(image.width + 1), random.int(image.height + 1)) : random.next();
			scene.note('x $x, y $y, color ${StringTools.hex(color, 8)}');

			if (flat)
			{
				NativeImageDataUtil.floodFill(image, x, y, color);
			}
			else
			{
				NativeCFFI.lime_image_data_util_flood_fill(image, x, y, (color >> 16) & 0xFFFF, color & 0xFFFF);
			}

			return "";
		});
	}

	public function testGetPixelsGivesWhatTheObjectPrimGives():Void
	{
		check(0x66, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var rect = randomRect(random, image);
			var format = FORMATS[random.int(3)];
			var endian = random.int(2);
			var length = Std.int(rect.width * rect.height) * 4;
			if (length < 0) length = 0;
			// The object prim resizes Bytes of another length, and so writes into memory of its own
			if (random.chance(1, 10)) length += 4;
			var bytes = Bytes.alloc(length);
			bytes.fill(0, length, 0xA5);
			scene.note('rect ${rectString(rect)}, format ${formatName(format)}, endian $endian, ${length} bytes');

			if (flat)
			{
				NativeImageDataUtil.getPixels(image, rect, format, bytes, endian);
			}
			else
			{
				NativeCFFI.lime_image_data_util_get_pixels_endian(image, rect, format, bytes, endian);
			}

			// Nothing, when neither wrote to them
			for (i in 0...length)
			{
				if (bytes.get(i) != 0xA5) return bytes.toHex();
			}

			return "";
		});
	}

	public function testMergeGivesWhatTheObjectPrimGives():Void
	{
		check(0x77, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var sourceImage = scene.images[1];
			var sourceRect = randomRect(random, sourceImage);
			var destPoint = randomPoint(random, image);
			var multipliers = [for (i in 0...4) random.chance(1, 8) ? random.range(-20, 300) : random.range(0, 256)];
			scene.note('sourceRect ${rectString(sourceRect)}, destPoint ${pointString(destPoint)}, multipliers $multipliers');

			if (flat)
			{
				NativeImageDataUtil.merge(image, sourceImage, sourceRect, destPoint, multipliers[0], multipliers[1], multipliers[2], multipliers[3]);
			}
			else
			{
				NativeCFFI.lime_image_data_util_merge(image, sourceImage, sourceRect, destPoint, multipliers[0], multipliers[1], multipliers[2],
					multipliers[3]);
			}

			return "";
		});
	}

	public function testMultiplyAlphaGivesWhatTheObjectPrimGives():Void
	{
		check(0x88, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];

			if (flat)
			{
				NativeImageDataUtil.multiplyAlpha(image);
			}
			else
			{
				NativeCFFI.lime_image_data_util_multiply_alpha(image);
			}

			return "";
		});
	}

	public function testSetFormatGivesWhatTheObjectPrimGives():Void
	{
		check(0x99, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var format = FORMATS[random.int(3)];
			scene.note('to ${formatName(format)}');

			if (flat)
			{
				NativeImageDataUtil.setFormat(image, format);
			}
			else
			{
				NativeCFFI.lime_image_data_util_set_format(image, format);
			}

			return "";
		});
	}

	public function testSetPixelsGivesWhatTheObjectPrimGives():Void
	{
		check(0xAA, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var rect = randomRect(random, image);
			var offset = random.int(9);
			// Enough for any part of the image the rect can cover, which is all that's read
			var bytes = Bytes.alloc(offset + image.buffer.width * image.buffer.height * 4 + 8);
			for (i in 0...bytes.length)
			{
				bytes.set(i, random.next() & 0xFF);
			}
			var format = FORMATS[random.int(3)];
			var endian = random.int(2);
			scene.note('rect ${rectString(rect)}, offset $offset, format ${formatName(format)}, endian $endian');

			if (flat)
			{
				NativeImageDataUtil.setPixels(image, rect, bytes, offset, format, endian);
			}
			else
			{
				NativeCFFI.lime_image_data_util_set_pixels(image, rect, bytes, offset, format, endian);
			}

			return "";
		});
	}

	public function testThresholdGivesWhatTheObjectPrimGives():Void
	{
		check(0xBB, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];
			var sourceImage = scene.images[1];
			var sourceRect = randomRect(random, sourceImage);
			var destPoint = randomPoint(random, image);
			// Only the six operations: with another, the native code reads a test it never set
			var operation = random.int(6);
			var threshold = random.chance(1, 2) ? scene.peek(sourceImage, random.int(sourceImage.width + 1), random.int(sourceImage.height + 1)) : random.next();
			var color = random.next();
			var mask = [0xFFFFFFFF, 0xFF000000, 0x00FF00FF, 0x0000FF00, random.next()][random.int(5)];
			var copySource = random.chance(1, 2);
			scene.note('sourceRect ${rectString(sourceRect)}, destPoint ${pointString(destPoint)}, operation $operation, threshold ${StringTools.hex(threshold, 8)}, color ${StringTools.hex(color, 8)}, mask ${StringTools.hex(mask, 8)}, copySource $copySource');

			var hits:Int;

			if (flat)
			{
				hits = NativeImageDataUtil.threshold(image, sourceImage, sourceRect, destPoint, operation, threshold, color, mask, copySource);
			}
			else
			{
				hits = NativeCFFI.lime_image_data_util_threshold(image, sourceImage, sourceRect, destPoint, operation, (threshold >> 16) & 0xFFFF,
					threshold & 0xFFFF, (color >> 16) & 0xFFFF, color & 0xFFFF, (mask >> 16) & 0xFFFF, mask & 0xFFFF, copySource);
			}

			return 'hits $hits';
		});
	}

	public function testUnmultiplyAlphaGivesWhatTheObjectPrimGives():Void
	{
		check(0xCC, function(scene:Scene, random:Random, flat:Bool):String
		{
			var image = scene.images[0];

			if (flat)
			{
				NativeImageDataUtil.unmultiplyAlpha(image);
			}
			else
			{
				NativeCFFI.lime_image_data_util_unmultiply_alpha(image);
			}

			return "";
		});
	}

	/**
		Runs `operation` on two copies of each round's images, through the flat prim and through
		the object prim, which must leave the same bytes in every buffer and return the same.
		The parameters are drawn from a generator seeded the same for both. At least a tenth of
		the rounds must change a buffer or return something, so that the comparison isn't of
		nothing: a copy changes nothing when its source, its rect, its destination or its point
		leaves nothing to copy, so only a fifth or so of those change anything.
	**/
	private static function check(salt:Int, operation:Scene->Random->Bool->String, ?pos:haxe.PosInfos):Void
	{
		var failures = [];
		var changed = 0;

		for (round in 0...ROUNDS)
		{
			var seed = 0x2545F491 ^ (salt << 16) ^ (round * 0x9E3779B1);

			var flatScene = new Scene(seed);
			var objectScene = new Scene(seed);
			var untouched = new Scene(seed);

			var flatResult = operation(flatScene, new Random(seed * 31 + 7), true);
			var objectResult = operation(objectScene, new Random(seed * 31 + 7), false);

			var difference = flatScene.difference(objectScene);

			if (difference == null && flatResult != objectResult)
			{
				difference = 'flat prim returned "$flatResult", object prim "$objectResult"';
			}

			if (difference != null)
			{
				failures.push('round $round: $difference\n    ${flatScene.description()}');
			}

			if (flatScene.difference(untouched) != null || (flatResult != "" && flatResult != "hits 0"))
			{
				changed++;
			}
		}

		Assert.equals(0, failures.length, failures.length + " of " + ROUNDS + " rounds differ:\n" + failures.slice(0, 5).join("\n"), pos);
		Assert.isTrue(changed >= ROUNDS / 10, 'only $changed of $ROUNDS rounds changed anything', pos);
	}

	private static function randomPoint(random:Random, image:Image):Vector2
	{
		if (random.chance(1, 12)) return null;
		return new Vector2(coordinate(random, image.width), coordinate(random, image.height));
	}

	private static function randomRect(random:Random, image:Image):Rectangle
	{
		if (random.chance(1, 5)) return new Rectangle(0, 0, image.width, image.height);

		var x = coordinate(random, image.width);
		var y = coordinate(random, image.height);
		var width = random.chance(1, 10) ? -random.range(0, 3) : coordinate(random, image.width + 2) + 2;
		var height = random.chance(1, 10) ? -random.range(0, 3) : coordinate(random, image.height + 2) + 2;
		return new Rectangle(x, y, width, height);
	}

	/**
		A value from 0 to `size`, or for a quarter of them from a few before 0 to a few past
		`size`, and a quarter of them fractional.
	**/
	private static function coordinate(random:Random, size:Int):Float
	{
		var value:Float = random.chance(3, 4) ? random.int(size + 1) : random.range(-3, size + 3);
		if (random.chance(1, 4)) value += [0.25, 0.5, 0.75][random.int(3)];
		return value;
	}

	private static function formatName(format:PixelFormat):String
	{
		return switch (format)
		{
			case RGBA32: "RGBA32";
			case ARGB32: "ARGB32";
			case BGRA32: "BGRA32";
			default: "format " + (format : Int);
		}
	}

	private static function pointString(point:Vector2):String
	{
		return point == null ? "null" : point.x + "," + point.y;
	}

	private static function rectString(rect:Rectangle):String
	{
		return rect.x + "," + rect.y + "," + rect.width + "," + rect.height;
	}
	#end
}

#if (cpp && !cppia && lime_cffi && !macro)
private class Random
{
	private var state:Int;

	public function new(seed:Int)
	{
		state = (seed == 0 ? 0x6A09E667 : seed);
	}

	public function chance(count:Int, outOf:Int):Bool
	{
		return int(outOf) < count;
	}

	/**
		From 0 to `count` - 1.
	**/
	public function int(count:Int):Int
	{
		return (next() >>> 1) % count;
	}

	public function next():Int
	{
		state ^= state << 13;
		state ^= state >>> 17;
		state ^= state << 5;
		return state;
	}

	/**
		From `min` to `max`, both included.
	**/
	public function range(min:Int, max:Int):Int
	{
		return min + int(max - min + 1);
	}
}

/**
	One to three buffers of random bytes, and the images an operation is given: a destination,
	a source and an alpha image. The source is the destination, another view of its buffer or a
	view of another buffer, and each image is its whole buffer or a part of it. The same seed
	gives the same buffers, bytes and images.
**/
private class Scene
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	public var buffers:Array<ImageBuffer> = [];
	public var images:Array<Image> = [];

	private var notes:Array<String> = [];

	public function new(seed:Int)
	{
		var random = new Random(seed);
		var count = random.range(1, 3);

		for (i in 0...count)
		{
			buffers.push(makeBuffer(random));
		}

		images.push(view(random, buffers[0]));

		images.push(switch (random.int(4))
		{
			case 0: images[0];
			case 1: view(random, buffers[0]);
			default: view(random, buffers[random.int(count)]);
		});

		images.push(view(random, buffers[random.int(count)]));
	}

	public function description():String
	{
		var parts = [];

		for (i in 0...buffers.length)
		{
			var buffer = buffers[i];
			parts.push('buffer $i ${buffer.width}x${buffer.height} ${formatName(buffer.format)}' + (buffer.premultiplied ? " premultiplied" : "")
				+ (buffer.transparent ? "" : " opaque") + (buffer.data.byteOffset > 0 ? ' at byte ${buffer.data.byteOffset}' : ""));
		}

		var names = ["dest", "source", "alpha"];

		for (i in 0...images.length)
		{
			var image = images[i];
			var same = images.indexOf(image);
			parts.push(same < i ? '${names[i]} is ${names[same]}' : '${names[i]} ${image.width}x${image.height} at ${image.offsetX},${image.offsetY} in buffer ${buffers.indexOf(image.buffer)}');
		}

		return parts.join("; ") + "; " + notes.join("; ");
	}

	/**
		Where this scene's buffers first differ from another's, every byte of each buffer's
		bytes included, or null.
	**/
	public function difference(other:Scene):String
	{
		for (i in 0...buffers.length)
		{
			var a = buffers[i].data.buffer;
			var b = other.buffers[i].data.buffer;

			if (a.length != b.length) return 'buffer $i has ${a.length} bytes and ${b.length}';

			for (j in 0...a.length)
			{
				if (a.get(j) != b.get(j))
				{
					return 'byte $j of buffer $i is ${StringTools.hex(a.get(j), 2)} through the flat prim and ${StringTools.hex(b.get(j), 2)} through the object prim';
				}
			}
		}

		return null;
	}

	public function note(text:String):Void
	{
		notes.push(text);
	}

	/**
		The 32 bits stored at a pixel of an image, as RGBA, or 0 outside it.
	**/
	public function peek(image:Image, x:Int, y:Int):Int
	{
		if (x >= image.width || y >= image.height) return 0;
		var data = image.buffer.data;
		var offset = (y + image.offsetY) * image.buffer.width * 4 + (x + image.offsetX) * 4;
		return (data[offset] << 24) | (data[offset + 1] << 16) | (data[offset + 2] << 8) | data[offset + 3];
	}

	private static function formatName(format:PixelFormat):String
	{
		return switch (format)
		{
			case RGBA32: "RGBA32";
			case ARGB32: "ARGB32";
			case BGRA32: "BGRA32";
			default: "format " + (format : Int);
		}
	}

	private static function makeBuffer(random:Random):ImageBuffer
	{
		var width = random.range(1, 20);
		var height = random.range(1, 14);
		var length = width * height * 4;
		// Some data starts partway into its bytes, which native code reads from their first byte
		var before = random.chance(1, 4) ? random.range(1, 3) * 4 : 0;
		var after = random.int(3) * 4;
		var bytes = Bytes.alloc(before + length + after);

		// A third have only three colors, so that a flood fill or a threshold finds more than one pixel
		var palette = random.chance(1, 3) ? [random.next(), random.next(), random.next()] : null;

		for (i in 0...Std.int(bytes.length / 4))
		{
			var color = palette != null ? palette[random.int(3)] : random.next();
			bytes.set(i * 4, (color >>> 24) & 0xFF);
			bytes.set(i * 4 + 1, (color >>> 16) & 0xFF);
			bytes.set(i * 4 + 2, (color >>> 8) & 0xFF);
			bytes.set(i * 4 + 3, color & 0xFF);
		}

		var buffer = new ImageBuffer(UInt8Array.fromBytes(bytes, before, length), width, height, 32, FORMATS[random.int(3)]);
		buffer.premultiplied = random.chance(2, 5);
		buffer.transparent = !random.chance(1, 5);
		return buffer;
	}

	private static function view(random:Random, buffer:ImageBuffer):Image
	{
		if (random.chance(2, 5)) return new Image(buffer, 0, 0, buffer.width, buffer.height, null, DATA);

		var x = random.int(buffer.width);
		var y = random.int(buffer.height);
		var width = random.range(random.chance(1, 10) ? 0 : 1, buffer.width - x);
		var height = random.range(random.chance(1, 10) ? 0 : 1, buffer.height - y);
		return new Image(buffer, x, y, width, height, null, DATA);
	}
}
#end
