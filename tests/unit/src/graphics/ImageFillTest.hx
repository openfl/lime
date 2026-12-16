package graphics;

import graphics.ImageFixture.*;
import lime.graphics.Image;
import lime.graphics.ImageFileFormat;
import lime.graphics.PixelFormat;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import utest.Test;

/**
	Operations that paint over part of an image: `fillRect`, `floodFill` and
	`colorTransform`, which mirror the `BitmapData` methods of the same name
	in Flash.
**/
class ImageFillTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	private static inline var BLACK = 0xFF000000;
	private static inline var RED = 0xFFFF0000;
	private static inline var WHITE = 0xFFFFFFFF;

	public function new()
	{
		super();
	}

	public function testFillRectFillsOnlyTheRect():Void
	{
		var image = create(4, 4);

		image.fillRect(new Rectangle(1, 1, 2, 2), 0xFF0000FF);

		assertPixels([0, 0, 0, 0, 0, RED, RED, 0, 0, RED, RED, 0, 0, 0, 0, 0], image);
	}

	public function testFillRectTakesTheColorInTheFormatGiven():Void
	{
		for (format in FORMATS)
		{
			var image = create(2, 1);

			image.fillRect(new Rectangle(0, 0, 1, 1), toFormat(0x80FF8040, format), format);

			assertPixels([0x80FF8040, 0], image, 0, formatName(format));
		}
	}

	public function testFillRectStoresTheBufferFormat():Void
	{
		for (format in FORMATS)
		{
			var whole = create(2, 2, 0, format);
			whole.fillRect(new Rectangle(0, 0, 2, 2), 0x11223344, ARGB32);
			assertPixels([for (i in 0...4) 0x11223344], whole, 0, formatName(format) + " whole image");

			var part = create(2, 2, 0, format);
			part.fillRect(new Rectangle(1, 0, 1, 2), 0x11223344, ARGB32);
			assertPixels([0, 0x11223344, 0, 0x11223344], part, 0, formatName(format) + " part");
		}
	}

	public function testFillRectClipsAtEveryEdge():Void
	{
		var rects = [
			new Rectangle(-1, -1, 2, 2),
			new Rectangle(2, 2, 5, 5),
			new Rectangle(-5, 1, 100, 1),
			new Rectangle(1, -5, 1, 100),
			new Rectangle(2, -1, 5, 2),
			new Rectangle(-1, 2, 2, 5)
		];

		for (rect in rects)
		{
			var image = create(3, 3, BLACK);

			image.fillRect(rect, RED, ARGB32);

			var expected = [for (y in 0...3) for (x in 0...3) inside(rect, x, y) ? RED : BLACK];
			assertPixels(expected, image, 0, rect.x + "," + rect.y + " " + rect.width + "x" + rect.height);
		}
	}

	public function testFillRectWithAnEmptyRectChangesNothing():Void
	{
		var rects = [
			new Rectangle(1, 1, 0, 2),
			new Rectangle(1, 1, 2, 0),
			new Rectangle(2, 2, -1, -1),
			new Rectangle(2, 2, -2, 1),
			new Rectangle(3, 0, 1, 1),
			new Rectangle(0, 3, 1, 1),
			new Rectangle(-1, 0, 1, 1),
			new Rectangle(-2, -2, 1, 1)
		];

		for (rect in rects)
		{
			var image = create(3, 3, BLACK);

			image.fillRect(rect, RED, ARGB32);

			assertPixels([for (i in 0...9) BLACK], image, 0, rect.x + "," + rect.y + " " + rect.width + "x" + rect.height);
		}
	}

	public function testFillRectWithTransparentBlackClearsThePixels():Void
	{
		var image = create(2, 1, 0xFF112233);

		image.fillRect(new Rectangle(0, 0, 2, 1), 0, ARGB32);

		assertPixels([0, 0], image);
	}

	public function testFillRectOnAPremultipliedImage():Void
	{
		var image = create(2, 1, 0, null, true);

		image.fillRect(new Rectangle(0, 0, 2, 1), 0x80FF8040, ARGB32);

		assertColor(0x80804020, peek(image, 0, 0), 1, "stored");
		assertPixels([0x80FF8040, 0x80FF8040], image, 1);
	}

	public function testFillRectOfAWholePremultipliedImageWithAGrey():Void
	{
		// Every channel the same, so the bytes to store could be mistaken for the color itself
		var image = create(2, 2, 0, null, true);

		image.fillRect(new Rectangle(0, 0, 2, 2), 0x80808080, ARGB32);

		assertColor(0x80404040, peek(image, 0, 0), 1, "stored");
		assertPixels([for (i in 0...4) 0x80808080], image, 1);
	}

	public function testFillRectOfAWholeImageWithAnOffsetFillsOnlyItsOwnPart():Void
	{
		var whole = create(4, 4);
		var part = new Image(whole.buffer, 1, 1, 2, 2, null, DATA);

		part.fillRect(new Rectangle(0, 0, 2, 2), WHITE, ARGB32);

		assertPixels([0, 0, 0, 0, 0, WHITE, WHITE, 0, 0, WHITE, WHITE, 0, 0, 0, 0, 0], whole);
	}

	public function testFloodFillFillsTheConnectedRegion():Void
	{
		var image = fromRows([
			[WHITE, WHITE, BLACK, WHITE, WHITE],
			[WHITE, WHITE, BLACK, WHITE, WHITE],
			[WHITE, WHITE, BLACK, WHITE, WHITE]
		]);

		image.floodFill(0, 0, RED, ARGB32);

		assertPixels([RED, RED, BLACK, WHITE, WHITE, RED, RED, BLACK, WHITE, WHITE, RED, RED, BLACK, WHITE, WHITE], image);
	}

	public function testFloodFillDoesNotCrossCorners():Void
	{
		// Flash fills neighbours that share an edge, not those that only touch at a corner
		var image = fromRows([[WHITE, WHITE, BLACK], [BLACK, BLACK, WHITE], [BLACK, BLACK, WHITE]]);

		image.floodFill(0, 0, RED, ARGB32);

		assertPixels([RED, RED, BLACK, BLACK, BLACK, WHITE, BLACK, BLACK, WHITE], image);
	}

	public function testFloodFillFollowsAWindingRegion():Void
	{
		var image = fromRows([
			[WHITE, WHITE, WHITE, WHITE, WHITE],
			[BLACK, BLACK, BLACK, BLACK, WHITE],
			[WHITE, WHITE, WHITE, BLACK, WHITE],
			[WHITE, BLACK, BLACK, BLACK, WHITE],
			[WHITE, WHITE, WHITE, WHITE, WHITE]
		]);

		image.floodFill(2, 2, RED, ARGB32);

		assertPixels([
			RED,   RED,   RED,   RED,   RED,
			BLACK, BLACK, BLACK, BLACK, RED,
			RED,   RED,   RED,   BLACK, RED,
			RED,   BLACK, BLACK, BLACK, RED,
			RED,   RED,   RED,   RED,   RED
		], image);
	}

	public function testFloodFillStopsAtADifferentAlpha():Void
	{
		var image = fromRows([[WHITE, WHITE, 0x80FFFFFF, WHITE]]);

		image.floodFill(0, 0, RED, ARGB32);

		assertPixels([RED, RED, 0x80FFFFFF, WHITE], image);
	}

	public function testFloodFillWithTheColorAlreadyThereChangesNothing():Void
	{
		var image = create(3, 3, WHITE);

		image.floodFill(1, 1, WHITE, ARGB32);

		assertPixels([for (i in 0...9) WHITE], image);
	}

	public function testFloodFillOutsideTheImageChangesNothing():Void
	{
		for (point in [[-1, 0], [0, -1], [3, 0], [0, 2], [3, 2]])
		{
			var image = create(3, 2, WHITE);

			image.floodFill(point[0], point[1], RED, ARGB32);

			assertPixels([for (i in 0...6) WHITE], image, 0, point[0] + "," + point[1]);
		}
	}

	public function testFloodFillTakesTheColorInTheFormatGiven():Void
	{
		for (format in FORMATS)
		{
			var image = fromRows([[WHITE, WHITE, BLACK]]);

			image.floodFill(0, 0, toFormat(0x80FF8040, format), format);

			assertPixels([0x80FF8040, 0x80FF8040, BLACK], image, 0, formatName(format));
		}
	}

	public function testFloodFillFillsALonePixel():Void
	{
		var single = create(1, 1, WHITE);
		single.floodFill(0, 0, RED, ARGB32);
		assertPixels([RED], single, 0, "image of one pixel");

		var walled = fromRows([[WHITE, BLACK, WHITE]]);
		walled.floodFill(0, 0, RED, ARGB32);
		assertPixels([RED, BLACK, WHITE], walled, 0, "pixel by a wall");
	}

	public function testFloodFillInAnImageWithAnOffsetFillsOnlyItsOwnPart():Void
	{
		var whole = create(4, 4, WHITE);
		var part = new Image(whole.buffer, 1, 1, 2, 2, null, DATA);

		part.floodFill(0, 0, RED, ARGB32);

		assertPixels([
			WHITE, WHITE, WHITE, WHITE,
			WHITE,   RED,   RED, WHITE,
			WHITE,   RED,   RED, WHITE,
			WHITE, WHITE, WHITE, WHITE
		], whole);
	}

	public function testFloodFillInEachBufferFormat():Void
	{
		for (format in FORMATS)
		{
			var image = fromRows([[WHITE, WHITE, BLACK, WHITE], [BLACK, WHITE, BLACK, WHITE]], format);

			image.floodFill(1, 1, 0x11223344, ARGB32);

			assertPixels([0x11223344, 0x11223344, BLACK, WHITE, BLACK, 0x11223344, BLACK, WHITE], image, 0, formatName(format));
		}
	}

	public function testFloodFillOnAPremultipliedImage():Void
	{
		var image = fromRows([[0x80FF0000, 0x80FF0000, BLACK, 0x80FF0000]], null, true);

		image.floodFill(0, 0, 0x40FFFFFF, ARGB32);

		assertPixels([0x40FFFFFF, 0x40FFFFFF, BLACK, 0x80FF0000], image, 1);
	}

	public function testColorTransformScalesAndOffsetsEachChannel():Void
	{
		var image = create(1, 1, 0xFE804020);
		var matrix = new ColorMatrix();
		matrix.redMultiplier = 0.5;
		matrix.greenOffset = 16;
		matrix.blueMultiplier = 2;
		matrix.alphaMultiplier = 0.5;

		image.colorTransform(new Rectangle(0, 0, 1, 1), matrix);

		assertPixels([0x7F405040], image);
	}

	public function testColorTransformClampsToTheChannelRange():Void
	{
		var image = create(1, 1, 0x80804020);
		var matrix = new ColorMatrix();
		matrix.redOffset = 255;
		matrix.greenMultiplier = 4;
		matrix.blueOffset = -300;
		matrix.alphaOffset = 200;

		image.colorTransform(new Rectangle(0, 0, 1, 1), matrix);

		assertPixels([0xFFFFFF00], image);
	}

	public function testColorTransformOnlyChangesTheRect():Void
	{
		var rects = [new Rectangle(1, 1, 1, 1), new Rectangle(1, 1, 5, 5), new Rectangle(-1, -1, 2, 2), new Rectangle(0, 2, 3, 3)];

		for (rect in rects)
		{
			var image = create(3, 3, 0xFF808080);
			var matrix = new ColorMatrix();
			matrix.redMultiplier = 0.5;

			image.colorTransform(rect, matrix);

			var expected = [for (y in 0...3) for (x in 0...3) inside(rect, x, y) ? 0xFF408080 : 0xFF808080];
			assertPixels(expected, image, 0, rect.x + "," + rect.y + " " + rect.width + "x" + rect.height);
		}
	}

	public function testColorTransformInEachBufferFormat():Void
	{
		for (format in FORMATS)
		{
			var image = create(1, 1, 0xFF804020, format);
			var matrix = new ColorMatrix();
			matrix.redMultiplier = 0.5;
			matrix.blueOffset = 16;

			image.colorTransform(new Rectangle(0, 0, 1, 1), matrix);

			assertPixels([0xFF404030], image, 0, formatName(format));
		}
	}

	public function testColorTransformOffsetsUnmultipliedColors():Void
	{
		// An offset added to a premultiplied channel would come out doubled at half alpha
		var image = create(1, 1, 0x80FF0000, null, true);
		var matrix = new ColorMatrix();
		matrix.greenOffset = 0x40;

		image.colorTransform(new Rectangle(0, 0, 1, 1), matrix);

		assertPixels([0x80FF4000], image, 1);
	}

	public function testColorTransformOfAlphaKeepsThePremultipliedColor():Void
	{
		var image = create(1, 1, 0xFF804020, null, true);
		var matrix = new ColorMatrix();
		matrix.alphaMultiplier = 0.4;

		image.colorTransform(new Rectangle(0, 0, 1, 1), matrix);

		assertPixels([0x66804020], image, 1);
	}

	public function testFillRectOnPartOfAnOpaqueImageStoresItOpaque():Void
	{
		for (format in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				var image = create(3, 2, BLACK, format, premultiplied, false);

				image.fillRect(new Rectangle(1, 0, 2, 1), 0x40336699, ARGB32);

				assertPixels([BLACK, 0xFF336699, 0xFF336699, BLACK, BLACK, BLACK], image, 0, formatName(format) + (premultiplied ? " premultiplied" : ""));
			}
		}
	}

	public function testFillRectOfAWholePartOfABufferInEachFormatFillsOnlyThatPart():Void
	{
		// A grey over all of an image, which is set byte by byte over a whole buffer,
		// and so mustn't be here, where the image is the 2x2 part at 1, 1 of a 4x3 buffer
		for (format in FORMATS)
		{
			for (color in [0xFF808080, 0x00000000, 0xFF336699])
			{
				var whole = create(4, 3, RED, format);
				var part = new Image(whole.buffer, 1, 1, 2, 2, null, DATA);

				part.fillRect(new Rectangle(0, 0, 2, 2), color, ARGB32);

				var expected = [for (i in 0...12) RED];
				for (i in [5, 6, 9, 10]) expected[i] = color;
				assertPixels(expected, whole, 0, formatName(format) + ", " + hex(color));
			}
		}
	}

	public function testFloodFillInAPartOfABufferInEachFormatStopsAtItsEdges():Void
	{
		// The whole buffer is one color, so only the edges of the 3x2 part at 1, 1 stop the fill
		for (format in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				var whole = create(5, 4, 0x80FF0000, format, premultiplied);
				var part = new Image(whole.buffer, 1, 1, 3, 2, null, DATA);

				part.floodFill(1, 0, 0xFF00FF00, ARGB32);

				var expected = [for (i in 0...20) 0x80FF0000];
				for (i in [6, 7, 8, 11, 12, 13]) expected[i] = 0xFF00FF00;
				assertPixels(expected, whole, 0, formatName(format) + (premultiplied ? " premultiplied" : ""));
			}
		}
	}

	public function testColorTransformChangesOnlyItsPartOfTheBuffer():Void
	{
		// The 2x2 part at 1, 1 of a 4x3 buffer, with a rect past its edges that is cut to it
		for (format in FORMATS)
		{
			var whole = create(4, 3, 0xFF204060, format);
			var part = new Image(whole.buffer, 1, 1, 2, 2, null, DATA);
			var matrix = new ColorMatrix();
			matrix.redMultiplier = 2;
			matrix.blueMultiplier = 0.5;
			matrix.greenOffset = 16;

			part.colorTransform(new Rectangle(0, 0, 3, 3), matrix);

			var expected = [for (i in 0...12) 0xFF204060];
			for (i in [5, 6, 9, 10]) expected[i] = 0xFF405030;
			assertPixels(expected, whole, 0, formatName(format));
		}
	}

	// A buffer's data can be a view that starts partway into its ArrayBuffer, and the native operations read and
	// wrote from the start of the ArrayBuffer instead (#2642). The bytes ahead of the view stay as they were
	public function testOperationsOnAViewIntoALargerBufferStayInTheView():Void
	{
		var whole = new lime.utils.UInt8Array(16 + 2 * 2 * 4);
		var view = new lime.utils.UInt8Array(whole.buffer, 16, 2 * 2 * 4);
		var image = new Image(new lime.graphics.ImageBuffer(view, 2, 2, 32, RGBA32), 0, 0, 2, 2, null, DATA);

		image.fillRect(new Rectangle(0, 0, 2, 2), 0xFF336699, ARGB32);
		var matrix = new ColorMatrix();
		matrix.redOffset = 16;
		image.colorTransform(new Rectangle(0, 0, 2, 2), matrix);

		utest.Assert.same([for (i in 0...16) 0], [for (i in 0...16) whole[i]], "bytes ahead of the view were written");
		utest.Assert.equals(hex(0xFF436699), hex(image.getPixel32(1, 1, ARGB32)), "the view doesn't hold the filled and transformed color");
	}

	// The operations that read the view from #2642 on take it through ImagePixels, but the native resize reads the
	// buffer itself, from its start, and Image.resize() only gives an image its own buffer where it is a window by its
	// offsets or size, not by its view. So the image was scaled from the bytes ahead of its view
	public function testResizingAnImageOnAViewIntoALargerBufferScalesItsOwnPixels():Void
	{
		var whole = new lime.utils.UInt8Array(16 + 2 * 2 * 4);
		var view = new lime.utils.UInt8Array(whole.buffer, 16, 2 * 2 * 4);
		var image = new Image(new lime.graphics.ImageBuffer(view, 2, 2, 32, RGBA32), 0, 0, 2, 2, null, DATA);

		image.fillRect(new Rectangle(0, 0, 2, 2), 0xFF336699, ARGB32);
		image.resize(4, 4);

		assertPixels([for (i in 0...16) 0xFF336699], image, 0, "resized from a view into a larger buffer");
	}

	// So do the PNG and JPEG encoders, which Image.encode() hands the whole buffer where the image isn't a window by
	// its offsets or size, so the file held the bytes ahead of the view. The encoders without Lime's native library,
	// as on AIR, read the view's buffer from its start. What it encodes to is what the same pixels on a buffer of
	// their own encode to: HTML5 and Flash have no decoder that gives the pixels back at once
	public function testEncodingAnImageOnAViewIntoALargerBufferEncodesItsOwnPixels():Void
	{
		var whole = new lime.utils.UInt8Array(16 + 2 * 2 * 4);
		var view = new lime.utils.UInt8Array(whole.buffer, 16, 2 * 2 * 4);
		var image = new Image(new lime.graphics.ImageBuffer(view, 2, 2, 32, RGBA32), 0, 0, 2, 2, null, DATA);
		image.fillRect(new Rectangle(0, 0, 2, 2), 0xFF336699, ARGB32);

		var own = new Image(new lime.graphics.ImageBuffer(new lime.utils.UInt8Array(2 * 2 * 4), 2, 2, 32, RGBA32), 0, 0, 2, 2, null, DATA);
		own.fillRect(new Rectangle(0, 0, 2, 2), 0xFF336699, ARGB32);

		for (format in [PNG, JPEG])
		{
			var name = format == PNG ? "PNG" : "JPEG";
			var bytes = image.encode(format);
			var expected = own.encode(format);
			utest.Assert.notNull(bytes, "the image didn't encode to " + name);
			utest.Assert.notNull(expected, "the same pixels on a buffer of their own didn't encode to " + name);
			if (bytes == null || expected == null) continue;

			utest.Assert.equals(expected.toHex(), bytes.toHex(), "the " + name + " of the image on a view isn't the " + name + " of its pixels");
		}
	}

	// colorTransform builds its tables in Haxe with ColorMatrix's get*Table() and natively with GetDataTable, which
	// truncated a single-precision product where Haxe floors a double with an allowance, so 0.53 maps 100 to 52
	// natively and 53 in Haxe (#2661). What colorTransform gives is what ColorMatrix's tables give, with no offset and
	// with one of 16, as the issue's figures have
	public function testColorTransformGivesWhatColorMatrixTablesGive():Void
	{
		var mismatches = [];

		for (offset in [0, 16]) for (multiplier in [0.42, 0.52, 0.53, 0.59, 0.65, 0.78, 1.04, 1.05, 1.3])
		{
			var image = create(256, 1, 0);
			for (x in 0...256) poke(image, x, 0, 0xFF000000 | (x << 16) | (x << 8) | x);

			var matrix = new ColorMatrix();
			matrix.redMultiplier = multiplier;
			matrix.redOffset = offset;
			image.colorTransform(image.rect, matrix);

			var table = matrix.getRedTable();
			for (x in 0...256)
			{
				var red = (image.getPixel32(x, 0, ARGB32) >> 16) & 0xFF;
				if (red != table[x])
				{
					mismatches.push(multiplier + " offset " + offset + ": " + x + " gave " + red + " where the table has " + table[x]);
					break;
				}
			}
		}

		utest.Assert.same([], mismatches);
	}

	#if (sys && target.threaded && lime_cffi && !macro)
	/**
		Two threads transforming images of their own at once, each with a matrix of its own, have to
		give the colors each gives alone, as `BitmapData.colorTransform` on two workers does.
	**/
	public function testColorTransformsOnTwoThreadsAtOnceGiveTheirOwnColors():Void
	{
		assertTransformsOnTwoThreads("");
	}

	private static function assertTransformsOnTwoThreads(where:String):Void
	{
		var matrices = [new ColorMatrix(), new ColorMatrix()];
		matrices[0].redMultiplier = 0.5;
		matrices[0].greenOffset = 40;
		matrices[0].alphaMultiplier = 0.75;
		matrices[1].redOffset = 100;
		matrices[1].blueMultiplier = 0.25;
		matrices[1].alphaOffset = -60;

		var transform = function(matrix:ColorMatrix):String
		{
			var image = create(48, 48, 0xC0806040);
			image.colorTransform(new Rectangle(0, 0, 48, 48), matrix);
			return pixels(image).join(",");
		};

		var expected = [for (matrix in matrices) transform(matrix)];
		var rounds = 150;
		var results = new sys.thread.Deque<Int>();
		var start = new sys.thread.Lock();

		for (thread in 0...2)
		{
			sys.thread.Thread.create(function()
			{
				var wrong = 0;
				start.wait();

				for (round in 0...rounds)
				{
					try
					{
						if (transform(matrices[thread]) != expected[thread]) wrong++;
					}
					catch (e:Dynamic)
					{
						wrong++;
					}
				}

				results.add(thread * 100000 + wrong);
			});
		}

		start.release();
		start.release();

		var wrong = [0, 0];

		for (i in 0...2)
		{
			var result = results.pop(true);
			wrong[Std.int(result / 100000)] = result % 100000;
		}

		utest.Assert.equals(0, wrong[0], wrong[0] + " of " + rounds + " transforms" + where + " on the first thread gave other colors than alone");
		utest.Assert.equals(0, wrong[1], wrong[1] + " of " + rounds + " transforms" + where + " on the second thread gave other colors than alone");
	}
	#end

	private static function inside(rect:Rectangle, x:Int, y:Int):Bool
	{
		return x >= rect.x && x < rect.x + rect.width && y >= rect.y && y < rect.y + rect.height;
	}
}
