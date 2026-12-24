package graphics;

import graphics.ImageFixture.*;
import lime.graphics.Image;
import lime.graphics.ImageChannel;
import lime.graphics.PixelFormat;
import lime.math.Rectangle;
import lime.math.Vector2;
import utest.Assert;
import utest.Test;

/**
	Operations that read one image into another: `copyPixels`, `copyChannel`,
	`merge` and `threshold`, each of which mirrors the `BitmapData` method of
	the same name in Flash.
**/
class ImageCopyTest extends Test
{
	private static var FORMATS:Array<PixelFormat> = [RGBA32, ARGB32, BGRA32];

	private static inline var BLACK = 0xFF000000;
	private static inline var BLUE = 0xFF0000FF;
	private static inline var GREEN = 0xFF00FF00;
	private static inline var RED = 0xFFFF0000;

	public function new()
	{
		super();
	}

	public function testCopyPixelsReplacesTheDestinationWithoutMergeAlpha():Void
	{
		var source = fromRows([[0x80FF0000, 0x00000000], [GREEN, 0x40112233]]);
		var dest = create(3, 3, BLUE);

		dest.copyPixels(source, new Rectangle(0, 0, 2, 2), new Vector2(1, 1));

		assertPixels([BLUE, BLUE, BLUE, BLUE, 0x80FF0000, 0x00000000, BLUE, GREEN, 0x40112233], dest);
	}

	public function testCopyPixelsMergesAlphaOnlyWhenAsked():Void
	{
		var source = fromRows([[0x80FF0000, 0x00000000], [GREEN, 0x40112233]]);
		var dest = create(2, 2, BLUE);

		dest.copyPixels(source, new Rectangle(0, 0, 2, 2), new Vector2(0, 0), null, null, true);

		// Source over destination; blending divides by 255, so a channel may round either way
		assertPixels([0xFF80007F, BLUE, GREEN, 0xFF0409CC], dest, 1);
	}

	public function testCopyPixelsMergingOntoTransparentPixelsCopiesTheSource():Void
	{
		var source = fromRows([[0x80FF0000, 0x40112233]]);
		var dest = create(2, 1);

		dest.copyPixels(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), null, null, true);

		assertPixels([0x80FF0000, 0x40112233], dest, 1);
	}

	public function testCopyPixelsMergingTwoTranslucentPixels():Void
	{
		var source = fromRows([[0x80FF0000]]);
		var dest = create(1, 1, 0x800000FF);

		dest.copyPixels(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), null, null, true);

		// Alpha is 0x80 + 0x80 * (1 - 0x80 / 0xFF); dividing the colors by it again magnifies rounding to about two
		assertPixels([0xC0AA0055], dest, 2);
	}

	public function testCopyPixelsMergingIntoAPremultipliedImage():Void
	{
		var source = fromRows([[0x80FF0000]]);
		var dest = create(1, 1, BLUE, null, true);

		dest.copyPixels(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), null, null, true);

		assertPixels([0xFF80007F], dest, 1);
	}

	public function testCopyPixelsMergingOpaqueSourcePixelsStoresThemAsTheyAre():Void
	{
		// An opaque source pixel covers the destination, whatever the destination held
		forEachCopyPath(function(path)
		{
			for (format in FORMATS)
			{
				for (premultiplied in [false, true])
				{
					var name = path + " " + formatName(format) + (premultiplied ? " premultiplied" : "");
					var source = noise(16, 16, 0x6A09E667, format, premultiplied, 0xFF);
					var dest = noise(16, 16, 0x2545F491, format, premultiplied, -1);

					dest.copyPixels(source, new Rectangle(0, 0, 16, 16), new Vector2(0, 0), null, null, true);

					Assert.equals(0, differingPixels(source, dest), name + ": pixels that are not the opaque source pixel copied over them");
				}
			}
		});
	}

	public function testCopyPixelsMergingClearSourcePixelsLeavesTheDestinationAlone():Void
	{
		// A clear source pixel adds nothing, so the destination keeps its bytes, colors under clear alpha included
		forEachCopyPath(function(path)
		{
			for (format in FORMATS)
			{
				for (premultiplied in [false, true])
				{
					var name = path + " " + formatName(format) + (premultiplied ? " premultiplied" : "");
					var source = noise(16, 16, 0x6A09E667, format, premultiplied, 0);
					var dest = noise(16, 16, 0x2545F491, format, premultiplied, -1);
					var before = dest.clone();

					dest.copyPixels(source, new Rectangle(0, 0, 16, 16), new Vector2(0, 0), null, null, true);

					Assert.equals(0, differingPixels(before, dest), name + ": destination pixels changed under clear source pixels");
				}
			}
		});
	}

	public function testCopyPixelsClipsAtEveryEdge():Void
	{
		var points = [[-1, -1], [2, -1], [-1, 2], [2, 2], [-2, 1], [1, -2], [3, 3], [-2, -2], [4, 0], [0, 4], [-3, 0], [0, -3]];

		for (point in points)
		{
			var source = numbered(3, 3);
			var dest = create(4, 4, BLACK);
			var sourceRect = new Rectangle(0, 0, 3, 3);
			var destPoint = new Vector2(point[0], point[1]);
			var expected = copied(source, sourceRect, destPoint, dest);

			dest.copyPixels(source, sourceRect, destPoint);

			assertPixels(expected, dest, 0, "at " + point[0] + "," + point[1]);
		}
	}

	public function testCopyPixelsClipsASourceRectThatLeavesTheSource():Void
	{
		// Each source pixel lands at destPoint plus its place in sourceRect, if it is in the source at all
		var rects = [[-1, -1, 3, 3], [1, 1, 5, 5], [-2, 1, 4, 1], [2, -1, 3, 3]];

		for (r in rects)
		{
			for (point in [[0, 0], [1, 1]])
			{
				var source = numbered(3, 3);
				var dest = create(4, 4, BLACK);
				var expected = copied(source, new Rectangle(r[0], r[1], r[2], r[3]), new Vector2(point[0], point[1]), dest);

				dest.copyPixels(source, new Rectangle(r[0], r[1], r[2], r[3]), new Vector2(point[0], point[1]));

				assertPixels(expected, dest, 0, "from " + r.join(",") + " at " + point[0] + "," + point[1]);
			}
		}
	}

	#if flash
	#end
	public function testCopyPixelsWithinOneImageCopiesThePixelsAsTheyWere():Void
	{
		var row = fromRows([[0xFF000001, 0xFF000002, 0xFF000003, 0xFF000004]]);
		row.copyPixels(row, new Rectangle(0, 0, 3, 1), new Vector2(1, 0));
		assertPixels([0xFF000001, 0xFF000001, 0xFF000002, 0xFF000003], row, 0, "right");

		row = fromRows([[0xFF000001, 0xFF000002, 0xFF000003, 0xFF000004]]);
		row.copyPixels(row, new Rectangle(1, 0, 3, 1), new Vector2(0, 0));
		assertPixels([0xFF000002, 0xFF000003, 0xFF000004, 0xFF000004], row, 0, "left");

		var column = fromRows([[0xFF000001], [0xFF000002], [0xFF000003], [0xFF000004]]);
		column.copyPixels(column, new Rectangle(0, 0, 1, 3), new Vector2(0, 1));
		assertPixels([0xFF000001, 0xFF000001, 0xFF000002, 0xFF000003], column, 0, "down");

		column = fromRows([[0xFF000001], [0xFF000002], [0xFF000003], [0xFF000004]]);
		column.copyPixels(column, new Rectangle(0, 1, 1, 3), new Vector2(0, 0));
		assertPixels([0xFF000002, 0xFF000003, 0xFF000004, 0xFF000004], column, 0, "up");

		var square = numbered(3, 3);
		var expected = copied(numbered(3, 3), new Rectangle(0, 0, 2, 2), new Vector2(1, 1), numbered(3, 3));
		square.copyPixels(square, new Rectangle(0, 0, 2, 2), new Vector2(1, 1));
		assertPixels(expected, square, 0, "down and right");
	}

	public function testCopyPixelsIntoAnImageWithAnOffsetWritesOnlyItsOwnPart():Void
	{
		var whole = create(4, 4);
		var part = new Image(whole.buffer, 1, 1, 2, 2, null, DATA);

		part.copyPixels(create(2, 2, RED), new Rectangle(0, 0, 2, 2), new Vector2(0, 0));

		assertPixels([0, 0, 0, 0, 0, RED, RED, 0, 0, RED, RED, 0, 0, 0, 0, 0], whole);
	}

	public function testCopyPixelsBetweenImagesOfOneSizeCopiesOnlyTheirOwnParts():Void
	{
		// The buffers are the same size too, so their whole data could be copied, but the images don't fill them
		var parts = [
			{name: "narrower", x: 0, y: 0, width: 4, height: 5},
			{name: "shorter", x: 0, y: 0, width: 6, height: 3},
			{name: "the right columns", x: 2, y: 0, width: 4, height: 5},
			{name: "the bottom rows", x: 0, y: 2, width: 6, height: 3}
		];

		for (part in parts)
		{
			var source = new Image(ImageFixture.numbered(6, 5).buffer, part.x, part.y, part.width, part.height, null, DATA);
			var whole = ImageFixture.create(6, 5, 0xFF202020);
			var image = new Image(whole.buffer, part.x, part.y, part.width, part.height, null, DATA);

			image.copyPixels(source, source.rect, new Vector2());

			ImageFixture.assertPixels([
				for (y in 0...5)
					for (x in 0...6)
						(x >= part.x && y >= part.y && x < part.x + part.width && y < part.y + part.height) ? ImageFixture.number(x, y) : 0xFF202020
			], whole, 0, part.name);
		}
	}

	public function testCopyPixelsIntoAnOpaqueImageKeepsItOpaque():Void
	{
		// An opaque image has no alpha to hold, as in Flash
		var whole = create(2, 1, BLACK, null, false, false);
		whole.copyPixels(fromRows([[0x80FF0000, 0x00000000]]), new Rectangle(0, 0, 2, 1), new Vector2(0, 0));
		Assert.equals("FF,FF", [for (x in 0...2) StringTools.hex((peek(whole, x, 0) >>> 24) & 0xFF, 2)].join(","), "whole image");

		var part = create(3, 1, BLACK, null, false, false);
		part.copyPixels(fromRows([[0x80FF0000, 0x00000000]]), new Rectangle(0, 0, 2, 1), new Vector2(1, 0));
		Assert.equals("FF,FF,FF", [for (x in 0...3) StringTools.hex((peek(part, x, 0) >>> 24) & 0xFF, 2)].join(","), "part of the image");
	}

	public function testCopyPixelsBetweenFormats():Void
	{
		for (sourceFormat in FORMATS)
		{
			for (destFormat in FORMATS)
			{
				var source = fromRows([[0x80FF8040, 0xFF112233]], sourceFormat);
				var dest = create(2, 1, 0, destFormat);

				dest.copyPixels(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0));

				assertPixels([0x80FF8040, 0xFF112233], dest, 0, formatName(sourceFormat) + " to " + formatName(destFormat));
			}
		}
	}

	public function testCopyPixelsBetweenPremultipliedAndPlainImages():Void
	{
		var premultiplied = fromRows([[0x80FF8040, 0xFF112233]], null, true);
		var plain = create(2, 1);
		plain.copyPixels(premultiplied, new Rectangle(0, 0, 2, 1), new Vector2(0, 0));
		assertPixels([0x80FF8040, 0xFF112233], plain, 1, "into a plain image");

		plain = fromRows([[0x80FF8040, 0xFF112233]]);
		premultiplied = create(2, 1, 0, null, true);
		premultiplied.copyPixels(plain, new Rectangle(0, 0, 2, 1), new Vector2(0, 0));
		assertColor(0x80804020, peek(premultiplied, 0, 0), 1, "stored premultiplied");
		assertPixels([0x80FF8040, 0xFF112233], premultiplied, 1, "into a premultiplied image");
	}

	public function testCopyPixelsTakesAlphaFromTheAlphaImage():Void
	{
		// Flash: "If the source image has alpha data, both sets of alpha data are used"
		var source = fromRows([[RED, GREEN, 0x80112233]]);
		var alpha = fromRows([[0x80000000, 0x40FFFFFF, 0x80FFFFFF]]);
		var dest = create(3, 1, BLUE);

		dest.copyPixels(source, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), alpha, new Vector2(0, 0), false);

		// Alpha multiplied by alpha, then divided by 255
		assertPixels([0x80FF0000, 0x4000FF00, 0x40112233], dest, 1);
	}

	public function testCopyPixelsMergesThroughTheAlphaImage():Void
	{
		var source = fromRows([[RED]]);
		var alpha = fromRows([[0x80000000]]);
		var dest = create(1, 1, BLUE);

		dest.copyPixels(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), alpha, new Vector2(0, 0), true);

		assertPixels([0xFF80007F], dest, 1);
	}

	public function testCopyPixelsReadsTheAlphaImageFromTheAlphaPoint():Void
	{
		// Flash: alphaPoint is "the point in the alpha image that corresponds to the upper-left corner of the source rectangle"
		var source = fromRows([[RED, RED]]);
		var alpha = fromRows([[0x00000000, 0xFF000000, 0x80000000]]);
		var dest = create(2, 1, BLUE);
		dest.copyPixels(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), alpha, new Vector2(1, 0));
		assertPixels([RED, 0x80FF0000], dest, 1, "alpha point");

		source = fromRows([[RED, GREEN, BLUE]]);
		alpha = fromRows([[0xFF000000, 0x80000000]]);
		dest = create(2, 1, BLACK);
		dest.copyPixels(source, new Rectangle(1, 0, 2, 1), new Vector2(0, 0), alpha, new Vector2(0, 0));
		assertPixels([GREEN, 0x800000FF], dest, 1, "source rect");
	}

	public function testCopyPixelsLeavesPixelsTheAlphaImageDoesNotCover():Void
	{
		// Flash: "Any pixels outside the intersection of the source image and alpha image are not copied"
		var source = fromRows([[RED, GREEN]]);
		var dest = create(2, 1, BLUE);
		dest.copyPixels(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), fromRows([[0xFF000000]]), new Vector2(0, 0));
		assertPixels([RED, BLUE], dest, 0, "smaller alpha image");

		dest = create(2, 1, BLUE);
		dest.copyPixels(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), fromRows([[0xFF000000, 0xFF000000]]), new Vector2(1, 0));
		assertPixels([RED, BLUE], dest, 0, "alpha point near its edge");
	}

	public function testCopyPixelsMovesTheAlphaPointWithAClippedDestPoint():Void
	{
		var source = fromRows([[RED, GREEN, BLUE]]);
		var alpha = fromRows([[0x40000000, 0x80000000, 0xFF000000]]);
		var dest = create(3, 1, BLACK);

		dest.copyPixels(source, new Rectangle(0, 0, 3, 1), new Vector2(-1, 0), alpha, new Vector2(0, 0));

		assertPixels([0x8000FF00, BLUE, BLACK], dest, 1);
	}

	// The clipping moved alphaPoint by what it cut from the corner only when one was given, so with none the
	// clipped copy still read the alpha image from (0, 0), and wrote each pixel with its neighbour's alpha (#2555).
	// No alphaPoint is (0, 0), as in Flash, clipped or not. Two rows, so a clip at the top, of the destination or of a
	// source rectangle that starts above the source, still copies one row with its alpha moved
	public function testCopyPixelsWithoutAnAlphaPointIsTheSameAsAtTheOrigin():Void
	{
		var source = fromRows([[RED, GREEN, BLUE], [BLUE, RED, GREEN]]);
		var alpha = fromRows([[0x40000000, 0x80000000, 0xFF000000], [0xC0000000, 0x20000000, 0x60000000]]);

		for (clip in [[-1, 0, 0, 0], [0, 0, -1, 0], [0, -1, 0, 0], [0, 0, 0, -1]])
		{
			var sourceRect = new Rectangle(clip[2], clip[3], 3, 2);
			var withPoint = create(3, 2, BLACK);
			var withoutPoint = create(3, 2, BLACK);

			withPoint.copyPixels(source, sourceRect, new Vector2(clip[0], clip[1]), alpha, new Vector2(0, 0));
			withoutPoint.copyPixels(source, sourceRect, new Vector2(clip[0], clip[1]), alpha, null);

			Assert.same(pixels(withPoint).map(hex), pixels(withoutPoint).map(hex), "copied to " + clip[0] + "," + clip[1] + " from " + clip[2] + "," + clip[3]);
		}
	}

	public function testCopyChannelCopiesEachChannelIntoEachOther():Void
	{
		var channels = [ImageChannel.RED, ImageChannel.GREEN, ImageChannel.BLUE, ImageChannel.ALPHA];

		for (sourceChannel in channels)
		{
			for (destChannel in channels)
			{
				var source = fromRows([[0x80112233]]);
				var dest = create(1, 1, 0xC0445566);
				var value = (0x80112233 >>> shift(sourceChannel)) & 0xFF;
				var expected = (0xC0445566 & ~(0xFF << shift(destChannel))) | (value << shift(destChannel));

				dest.copyChannel(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), sourceChannel, destChannel);

				assertPixels([expected], dest, 0, sourceChannel + " to " + destChannel);
			}
		}
	}

	public function testCopyChannelClipsAtEveryEdge():Void
	{
		for (point in [[1, 1], [-1, -1], [2, -1], [-1, 2], [2, 2], [4, 0], [-3, 0]])
		{
			var source = numbered(3, 3);
			var dest = create(4, 4, BLACK);
			var destPoint = new Vector2(point[0], point[1]);
			var expected = copied(source, new Rectangle(0, 0, 3, 3), destPoint, dest);

			// Only red goes into blue, so take the rest from the destination again
			for (i in 0...expected.length)
			{
				expected[i] = BLACK | ((expected[i] >>> 16) & 0xFF);
			}

			dest.copyChannel(source, new Rectangle(0, 0, 3, 3), destPoint, ImageChannel.RED, ImageChannel.BLUE);

			assertPixels(expected, dest, 0, "at " + point[0] + "," + point[1]);
		}
	}

	public function testCopyChannelWithinOneImage():Void
	{
		var image = fromRows([[0xFF100000, 0xFF200000, 0xFF300000]]);
		image.copyChannel(image, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), ImageChannel.RED, ImageChannel.GREEN);
		assertPixels([0xFF101000, 0xFF202000, 0xFF303000], image, 0, "red into green");

		image = fromRows([[0xFF100000, 0xFF200000, 0xFF300000]]);
		image.copyChannel(image, new Rectangle(0, 0, 2, 1), new Vector2(1, 0), ImageChannel.RED, ImageChannel.RED);
		assertPixels([0xFF100000, 0xFF100000, 0xFF200000], image, 0, "red one pixel along");
	}

	public function testCopyChannelReadsUnmultipliedChannels():Void
	{
		var source = fromRows([[0x80FF0000]], null, true);
		var dest = create(1, 1, BLACK);

		dest.copyChannel(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), ImageChannel.RED, ImageChannel.GREEN);

		assertPixels([0xFF00FF00], dest, 1);
	}

	public function testCopyChannelIntoTheAlphaOfAPremultipliedImageKeepsItsColor():Void
	{
		var source = fromRows([[0x80000000]]);
		var dest = create(1, 1, 0xFF804020, null, true);

		dest.copyChannel(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), ImageChannel.ALPHA, ImageChannel.ALPHA);

		assertPixels([0x80804020], dest, 1);
	}

	public function testMergeBlendsEachChannelByItsMultiplier():Void
	{
		// Flash: new = (source * multiplier + dest * (256 - multiplier)) / 256, in whole numbers
		var source = fromRows([[0xFFC86432]]);
		var dest = create(1, 1, 0xFF14283C);

		dest.merge(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), 64, 128, 192, 256);

		assertPixels([0xFF414634], dest);
	}

	public function testMergeWithFullOrNoMultipliers():Void
	{
		var dest = create(1, 1, 0xFF14283C);
		dest.merge(fromRows([[0x80C86432]]), new Rectangle(0, 0, 1, 1), new Vector2(0, 0), 256, 256, 256, 256);
		assertPixels([0x80C86432], dest, 0, "256 takes the source");

		dest = create(1, 1, 0xFF14283C);
		dest.merge(fromRows([[0x80C86432]]), new Rectangle(0, 0, 1, 1), new Vector2(0, 0), 0, 0, 0, 0);
		assertPixels([0xFF14283C], dest, 0, "0 keeps the destination");
	}

	public function testMergeBlendsAlphaByTheAlphaMultiplier():Void
	{
		var dest = create(1, 1, 0xFF102030);

		dest.merge(fromRows([[0x00102030]]), new Rectangle(0, 0, 1, 1), new Vector2(0, 0), 0, 0, 0, 128);

		// 0xFF * 128 / 256
		assertPixels([0x7F102030], dest);
	}

	public function testMergeClipsAtTheEdges():Void
	{
		for (point in [[-1, -1], [2, 2], [-1, 2], [2, -1]])
		{
			var source = numbered(3, 3);
			var dest = create(4, 4, BLACK);
			var destPoint = new Vector2(point[0], point[1]);
			var expected = copied(source, new Rectangle(0, 0, 3, 3), destPoint, dest);

			dest.merge(source, new Rectangle(0, 0, 3, 3), destPoint, 256, 256, 256, 256);

			assertPixels(expected, dest, 0, "at " + point[0] + "," + point[1]);
		}
	}

	public function testMergeBlendsUnmultipliedColors():Void
	{
		var source = fromRows([[0x80FF0000]], null, true);
		var dest = create(1, 1, 0x800000FF, null, true);

		dest.merge(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), 128, 128, 128, 128);

		assertPixels([0x807F007F], dest, 1);
	}

	public function testThresholdComparesWithEachOperation():Void
	{
		var reds = [0x10, 0x20, 0x30, 0x40, 0x50];
		var tests:Array<{operation:String, passes:Int->Bool}> = [
			{operation: "<", passes: function(red) return red < 0x30},
			{operation: "<=", passes: function(red) return red <= 0x30},
			{operation: ">", passes: function(red) return red > 0x30},
			{operation: ">=", passes: function(red) return red >= 0x30},
			{operation: "==", passes: function(red) return red == 0x30},
			{operation: "!=", passes: function(red) return red != 0x30}
		];

		for (test in tests)
		{
			var source = fromRows([[for (red in reds) 0xFF000000 | (red << 16) | 0x0505]]);
			var dest = create(5, 1, BLACK);

			var count = dest.threshold(source, new Rectangle(0, 0, 5, 1), new Vector2(0, 0), test.operation, 0x00300000, GREEN, 0x00FF0000, false, ARGB32);

			var expected = [for (red in reds) test.passes(red) ? GREEN : BLACK];
			assertPixels(expected, dest, 0, test.operation);
			Assert.equals(expected.filter(function(color) return color == GREEN).length, count, test.operation + " count");
		}
	}

	public function testThresholdComparesAlphaAsUnsigned():Void
	{
		// The example from the documentation: clear every pixel whose alpha is under 0x7F
		var alphas = [0x00, 0x7E, 0x7F, 0x80, 0xFF];
		var source = fromRows([[for (alpha in alphas) (alpha << 24) | 0x112233]]);

		var dest = create(5, 1, 0xFF445566);
		var count = dest.threshold(source, new Rectangle(0, 0, 5, 1), new Vector2(0, 0), "<", 0x7F000000, 0x00000000, 0xFF000000, false, ARGB32);
		assertPixels([0, 0, 0xFF445566, 0xFF445566, 0xFF445566], dest, 0, "<");
		Assert.equals(2, count, "< count");

		dest = create(5, 1, 0xFF445566);
		count = dest.threshold(source, new Rectangle(0, 0, 5, 1), new Vector2(0, 0), ">=", 0x80000000, GREEN, 0xFF000000, false, ARGB32);
		assertPixels([0xFF445566, 0xFF445566, 0xFF445566, GREEN, GREEN], dest, 0, ">=");
		Assert.equals(2, count, ">= count");
	}

	public function testThresholdComparesWholeColorsAsNumbers():Void
	{
		// Flash compares the masked 32-bit ARGB values, in which alpha is the highest byte
		var source = fromRows([[0x7FFFFFFF, 0x80000000, 0x80000001, 0x01FF0000]]);
		var dest = create(4, 1, BLACK);

		var count = dest.threshold(source, new Rectangle(0, 0, 4, 1), new Vector2(0, 0), "<", 0x80000001, GREEN, 0xFFFFFFFF, false, ARGB32);

		assertPixels([GREEN, GREEN, BLACK, GREEN], dest);
		Assert.equals(3, count);
	}

	public function testThresholdCopiesTheSourceWhereTheTestFails():Void
	{
		var source = fromRows([[0xFF100000, 0x80300000, 0xFF500000]]);
		var dest = create(3, 1, BLUE);

		dest.threshold(source, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), "==", 0x00300000, GREEN, 0x00FF0000, true, ARGB32);

		assertPixels([0xFF100000, GREEN, 0xFF500000], dest);
	}

	public function testThresholdComparesOnlyTheMaskedBits():Void
	{
		var source = fromRows([[0xFF114400, 0x80FF44FF, 0xFF114500]]);
		var dest = create(3, 1, BLACK);

		var count = dest.threshold(source, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), "==", 0x12344456, GREEN, 0x0000FF00, false, ARGB32);

		assertPixels([GREEN, GREEN, BLACK], dest);
		Assert.equals(2, count);
	}

	public function testThresholdTakesColorsAsRGBAByDefault():Void
	{
		var source = fromRows([[0x40112233, 0x80112233, 0xFF112233]]);
		var dest = create(3, 1, BLACK);

		var count = dest.threshold(source, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), "<", 0x0000007F, 0x00FF00FF, 0x000000FF);

		assertPixels([GREEN, BLACK, BLACK], dest);
		Assert.equals(1, count);
	}

	public function testThresholdWritesAtTheDestPointAndClips():Void
	{
		var source = create(2, 2, 0xFF300000);

		var dest = create(3, 3, BLACK);
		var count = dest.threshold(source, new Rectangle(0, 0, 2, 2), new Vector2(2, 2), "==", 0x00300000, GREEN, 0x00FF0000, false, ARGB32);
		assertPixels([BLACK, BLACK, BLACK, BLACK, BLACK, BLACK, BLACK, BLACK, GREEN], dest, 0, "bottom right");
		Assert.equals(1, count, "bottom right count");

		dest = create(3, 3, BLACK);
		count = dest.threshold(source, new Rectangle(0, 0, 2, 2), new Vector2(-1, -1), "==", 0x00300000, GREEN, 0x00FF0000, false, ARGB32);
		assertPixels([GREEN, BLACK, BLACK, BLACK, BLACK, BLACK, BLACK, BLACK, BLACK], dest, 0, "top left");
		Assert.equals(1, count, "top left count");

		dest = create(3, 3, BLACK);
		count = dest.threshold(source, new Rectangle(0, 0, 2, 2), new Vector2(1, 0), "==", 0x00300000, GREEN, 0x00FF0000, false, ARGB32);
		assertPixels([BLACK, GREEN, GREEN, BLACK, GREEN, GREEN, BLACK, BLACK, BLACK], dest, 0, "inside");
		Assert.equals(4, count, "inside count");
	}

	public function testThresholdReadsTheSourceRect():Void
	{
		var source = fromRows([[0xFF100000, 0xFF300000], [0xFF300000, 0xFF100000]]);
		var dest = create(1, 2, BLACK);

		dest.threshold(source, new Rectangle(1, 0, 1, 2), new Vector2(0, 0), "==", 0x00300000, GREEN, 0x00FF0000, false, ARGB32);

		assertPixels([GREEN, BLACK], dest);
	}

	public function testThresholdWithinOneImage():Void
	{
		var image = fromRows([[0xFF100000, 0xFF300000, 0xFF500000]]);

		var count = image.threshold(image, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), ">", 0x00200000, GREEN, 0x00FF0000, false, ARGB32);

		assertPixels([0xFF100000, GREEN, GREEN], image);
		Assert.equals(2, count);
	}

	public function testThresholdComparesUnmultipliedColors():Void
	{
		var source = fromRows([[0x80FF0000, 0x80800000]], null, true);
		var dest = create(2, 1, BLACK);

		var count = dest.threshold(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), "==", 0x00FF0000, GREEN, 0x00FF0000, false, ARGB32);

		assertPixels([GREEN, BLACK], dest);
		Assert.equals(1, count);
	}

	public function testThresholdKeepsAnOpaqueImageOpaque():Void
	{
		// A color with no alpha, such as 0xFF0000, is opaque in an opaque image, as with setPixel32 and fillRect
		for (format in [RGBA32, ARGB32, BGRA32])
		{
			for (premultiplied in [false, true])
			{
				var image = ImageFixture.create(2, 1, 0xFF102030, format, premultiplied, false);
				ImageFixture.poke(image, 1, 0, 0xFFF0F0F0);

				Assert.equals(1, image.threshold(image, image.rect, new Vector2(), "<", 0xFF808080, 0x00FF8040, 0xFFFFFFFF, false, ARGB32));
				ImageFixture.assertPixels([0xFFFF8040, 0xFFF0F0F0], image, 0, ImageFixture.formatName(format) + (premultiplied ? ", premultiplied" : ""));
			}
		}
	}

	public function testThresholdSetsTheColorInAPremultipliedImage():Void
	{
		var source = fromRows([[0xFF300000]]);
		var dest = create(1, 1, BLACK, null, true);

		dest.threshold(source, new Rectangle(0, 0, 1, 1), new Vector2(0, 0), "==", 0x00300000, 0x80FF8040, 0x00FF0000, false, ARGB32);

		assertPixels([0x80FF8040], dest, 1);
	}

	public function testCopyPixelsReadsAnAlphaImageThatIsPartOfABufferFromItsOwnPart():Void
	{
		// Each pixel of a 6x4 buffer has an alpha of its own, and the alpha image is its 3x2 part at 2, 1
		var alphaBuffer = create(6, 4);

		for (y in 0...4)
		{
			for (x in 0...6)
			{
				poke(alphaBuffer, x, y, argb(alphaAt(x, y), 0x12, 0x34, 0x56));
			}
		}

		var alphaImage = new Image(alphaBuffer.buffer, 2, 1, 3, 2, null, DATA);
		var source = create(3, 2, 0xFF336699);
		var expected = [for (y in 0...2) for (x in 0...3) argb(alphaAt(x + 2, y + 1), 0x33, 0x66, 0x99)];

		forEachCopyPath(function(path)
		{
			var fromCorner = create(3, 2);
			fromCorner.copyPixels(source, new Rectangle(0, 0, 3, 2), new Vector2(0, 0), alphaImage, new Vector2(0, 0));
			assertPixels(expected, fromCorner, 0, path);

			// Without an alphaPoint, from the alpha image's corner too
			var withoutPoint = create(3, 2);
			withoutPoint.copyPixels(source, new Rectangle(0, 0, 3, 2), new Vector2(0, 0), alphaImage, null);
			assertPixels(expected, withoutPoint, 0, path + ", without an alphaPoint");

			// From 1, 1, which leaves the alpha image 2x1 pixels to give: the buffer's pixels past its
			// right and bottom edges aren't its own, and copy nothing
			var fromInside = create(3, 2);
			fromInside.copyPixels(source, new Rectangle(0, 0, 3, 2), new Vector2(0, 0), alphaImage, new Vector2(1, 1));
			assertPixels([argb(alphaAt(3, 2), 0x33, 0x66, 0x99), argb(alphaAt(4, 2), 0x33, 0x66, 0x99), 0, 0, 0, 0], fromInside, 0,
				path + ", from 1, 1");
		});
	}

	public function testCopyPixelsThroughAnAlphaImageInAnotherFormatReadsOnlyItsAlpha():Void
	{
		// Alpha is the same premultiplied or not, and the alpha image's colors are never read
		for (alphaFormat in FORMATS)
		{
			for (premultiplied in [false, true])
			{
				var alphaImage = fromRows([[0x40FFFFFF, 0x80102030, 0xC0FF0000, 0x00FFFFFF]], alphaFormat, premultiplied);
				var source = fromRows([[RED, GREEN, BLUE, 0xFF808080]], nextFormat(alphaFormat));
				var label = "alpha image " + formatName(alphaFormat) + (premultiplied ? " premultiplied" : "");

				forEachCopyPath(function(path)
				{
					var dest = create(4, 1, 0, nextFormat(nextFormat(alphaFormat)));
					dest.copyPixels(source, new Rectangle(0, 0, 4, 1), new Vector2(0, 0), alphaImage, new Vector2(0, 0));
					assertPixels([0x40FF0000, 0x8000FF00, 0xC00000FF, 0x00808080], dest, 0, label + ", " + path);
				});
			}
		}
	}

	public function testCopyPixelsFromAnOpaqueSourceReplacesThePixels():Void
	{
		// Merged or not, into an image in another format
		for (format in FORMATS)
		{
			var source = create(2, 1, BLACK, format, false, false);
			poke(source, 0, 0, 0xFF336699);
			poke(source, 1, 0, BLUE);

			forEachCopyPath(function(path)
			{
				for (mergeAlpha in [false, true])
				{
					var dest = create(3, 1, 0x80FF0000, nextFormat(format));
					dest.copyPixels(source, new Rectangle(0, 0, 2, 1), new Vector2(1, 0), null, null, mergeAlpha);
					assertPixels([0x80FF0000, 0xFF336699, BLUE], dest, 0, formatName(format) + (mergeAlpha ? ", merged, " : ", ") + path);
				}
			});
		}
	}

	public function testCopyChannelBetweenFormatsCopiesTheChannelItNames():Void
	{
		for (sourceFormat in FORMATS)
		{
			for (destFormat in FORMATS)
			{
				var source = fromRows([[0xFF102030, 0x80405060]], sourceFormat);
				var label = formatName(sourceFormat) + " into " + formatName(destFormat);

				forEachCopyPath(function(path)
				{
					var dest = fromRows([[0xFFA0B0C0, 0xFFD0E0F0]], destFormat);
					dest.copyChannel(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), ImageChannel.RED, ImageChannel.BLUE);
					assertPixels([0xFFA0B010, 0xFFD0E040], dest, 0, label + ", red into blue, " + path);

					var alpha = fromRows([[0xFFA0B0C0, 0xFFD0E0F0]], destFormat);
					alpha.copyChannel(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), ImageChannel.ALPHA, ImageChannel.GREEN);
					assertPixels([0xFFA0FFC0, 0xFFD080F0], alpha, 0, label + ", alpha into green, " + path);
				});
			}
		}
	}

	public function testMergeBetweenFormatsBlendsEachChannel():Void
	{
		var sourceColors = [0xFF204060, 0x80FF0000];
		var destColors = [0xFF6040A0, 0xFF0000FF];

		for (sourceFormat in FORMATS)
		{
			for (destFormat in FORMATS)
			{
				var source = fromRows([sourceColors], sourceFormat);
				var label = formatName(sourceFormat) + " into " + formatName(destFormat);

				forEachCopyPath(function(path)
				{
					var dest = fromRows([destColors], destFormat);
					dest.merge(source, new Rectangle(0, 0, 2, 1), new Vector2(0, 0), 0x40, 0x80, 0xC0, 0x100);
					assertPixels([for (i in 0...2) merged(sourceColors[i], destColors[i], 0x40, 0x80, 0xC0, 0x100)], dest, 0, label + ", " + path);
				});
			}
		}
	}

	public function testCopyChannelAndMergeReadAndWriteOnlyTheirParts():Void
	{
		// The source is the 2x1 part at 1, 1 of a 4x3 buffer, and the destination the 3x1 part at
		// 1, 2 of another, so a source rect wider than the source is cut to it
		var sourceBuffer = create(4, 3, 0xFFFFFFFF);
		var source = new Image(sourceBuffer.buffer, 1, 1, 2, 1, null, DATA);
		poke(source, 0, 0, 0xFF102030);
		poke(source, 1, 0, 0xFF405060);

		forEachCopyPath(function(path)
		{
			var channelBuffer = create(4, 3, BLACK);
			var channelDest = new Image(channelBuffer.buffer, 1, 2, 3, 1, null, DATA);
			channelDest.copyChannel(source, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), ImageChannel.GREEN, ImageChannel.RED);

			var expected = [for (i in 0...12) BLACK];
			expected[9] = 0xFF200000;
			expected[10] = 0xFF500000;
			assertPixels(expected, channelBuffer, 0, "copyChannel, " + path);

			var mergeBuffer = create(4, 3, BLACK);
			var mergeDest = new Image(mergeBuffer.buffer, 1, 2, 3, 1, null, DATA);
			mergeDest.merge(source, new Rectangle(0, 0, 3, 1), new Vector2(0, 0), 0x80, 0x80, 0x80, 0x80);

			expected = [for (i in 0...12) BLACK];
			expected[9] = merged(0xFF102030, BLACK, 0x80, 0x80, 0x80, 0x80);
			expected[10] = merged(0xFF405060, BLACK, 0x80, 0x80, 0x80, 0x80);
			assertPixels(expected, mergeBuffer, 0, "merge, " + path);
		});
	}

	public function testThresholdReadsAndWritesOnlyThePartsItIsGiven():Void
	{
		// The source is the 3x2 part at 1, 1 of a 5x4 buffer whose other pixels would pass the test
		// too, and the destination the 3x2 part at 2, 1 of a 6x4 one
		var sourceBuffer = create(5, 4, GREEN);
		var source = new Image(sourceBuffer.buffer, 1, 1, 3, 2, null, DATA);
		poke(source, 0, 0, RED);
		poke(source, 2, 1, RED);

		forEachCopyPath(function(path)
		{
			for (copySource in [false, true])
			{
				var destBuffer = create(6, 4, BLUE);
				var dest = new Image(destBuffer.buffer, 2, 1, 3, 2, null, DATA);

				var count = dest.threshold(source, new Rectangle(0, 0, 3, 2), new Vector2(0, 0), "==", GREEN, BLACK, 0xFFFFFFFF, copySource, ARGB32);

				var expected = [for (i in 0...24) BLUE];

				for (y in 0...2)
				{
					for (x in 0...3)
					{
						var passes = !((x == 0 && y == 0) || (x == 2 && y == 1));
						if (passes || copySource) expected[(y + 1) * 6 + x + 2] = passes ? BLACK : RED;
					}
				}

				var label = (copySource ? "copySource, " : "") + path;
				assertPixels(expected, destBuffer, 0, label);
				Assert.equals(4, count, label);
			}
		});
	}

	private static inline function alphaAt(x:Int, y:Int):Int
	{
		return 0x10 + y * 0x30 + x * 0x08;
	}

	/**
		What Flash's `merge` makes of two unmultiplied ARGB colors: each channel is
		`(source * multiplier + dest * (256 - multiplier)) / 256`, rounded down.
	**/
	private static function merged(source:Int, dest:Int, redMultiplier:Int, greenMultiplier:Int, blueMultiplier:Int, alphaMultiplier:Int):Int
	{
		inline function channel(shift:Int, multiplier:Int):Int
		{
			return Std.int((((source >>> shift) & 0xFF) * multiplier + ((dest >>> shift) & 0xFF) * (256 - multiplier)) / 256);
		}

		return argb(channel(24, alphaMultiplier), channel(16, redMultiplier), channel(8, greenMultiplier), channel(0, blueMultiplier));
	}

	private static function nextFormat(format:PixelFormat):PixelFormat
	{
		return FORMATS[(FORMATS.indexOf(format) + 1) % FORMATS.length];
	}

	/**
		What Flash leaves in `dest` after copying `sourceRect` to `destPoint`:
		each pixel of the rect that is inside the source lands at `destPoint`
		plus its place in the rect, if that is inside the destination.
	**/
	private static function copied(source:Image, sourceRect:Rectangle, destPoint:Vector2, dest:Image):Array<Int>
	{
		var result = pixels(dest);

		for (y in 0...dest.height)
		{
			for (x in 0...dest.width)
			{
				var sourceX = Std.int(x - destPoint.x + sourceRect.x);
				var sourceY = Std.int(y - destPoint.y + sourceRect.y);

				if (sourceX >= sourceRect.x && sourceX < sourceRect.x + sourceRect.width && sourceY >= sourceRect.y
					&& sourceY < sourceRect.y + sourceRect.height && sourceX >= 0 && sourceX < source.width && sourceY >= 0 && sourceY < source.height)
				{
					result[y * dest.width + x] = read(source, sourceX, sourceY);
				}
			}
		}

		return result;
	}

	/**
		Runs `test` through the native copy where there is one, and through the Haxe loop, which is what
		HTML5 runs, with the native library turned off.
	**/
	private static function forEachCopyPath(test:String->Void):Void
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

	/**
		An image of xorshift noise straight into its buffer, with every pixel's alpha set to `alpha`, or
		any value when it is -1, an eighth of them zero. A premultiplied image has any color channel up to
		its alpha, and a straight one any color under zero alpha.
	**/
	private static function noise(width:Int, height:Int, seed:Int, format:PixelFormat, premultiplied:Bool, alpha:Int):Image
	{
		var image = create(width, height, 0, format, premultiplied);
		var data = image.buffer.data;
		var state = seed;
		var alphaIndex = (format == ARGB32 ? 0 : 3);

		for (i in 0...width * height)
		{
			state ^= state << 13;
			state ^= state >>> 17;
			state ^= state << 5;
			var colors = state;

			state ^= state << 13;
			state ^= state >>> 17;
			state ^= state << 5;
			var a = (alpha != -1 ? alpha : ((state >>> 29) == 0 ? 0 : state & 0xFF));

			var color = 0;
			for (channel in 0...4)
			{
				if (channel == alphaIndex)
				{
					data[i * 4 + channel] = a;
				}
				else
				{
					var value = (colors >>> (color * 8)) & 0xFF;
					data[i * 4 + channel] = (premultiplied ? value % (a + 1) : value);
					color++;
				}
			}
		}

		return image;
	}

	private static function differingPixels(expected:Image, actual:Image):Int
	{
		var count = 0;

		for (i in 0...expected.width * expected.height)
		{
			for (channel in 0...4)
			{
				if (expected.buffer.data[i * 4 + channel] != actual.buffer.data[i * 4 + channel])
				{
					count++;
					break;
				}
			}
		}

		return count;
	}

	private static function shift(channel:ImageChannel):Int
	{
		return switch (channel)
		{
			case ImageChannel.RED: 16;
			case ImageChannel.GREEN: 8;
			case ImageChannel.BLUE: 0;
			case ImageChannel.ALPHA: 24;
		}
	}
}
