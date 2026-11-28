package graphics;

#if (lime_cffi && !macro)
import haxe.Timer;
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Path;
import lime._internal.format.JPEG as JPEGFormat;
import lime._internal.format.PNG as PNGFormat;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.ImageFileFormat;
import lime.graphics.PixelFormat;
import lime.system.System;
import lime.utils.UInt8Array;
import sys.FileSystem;
import sys.io.File;
#if lime_threads
import sys.thread.Lock;
import sys.thread.Mutex;
import sys.thread.Thread;
#end
#end
import utest.Assert;
import utest.Test;

#if (lime_cffi && !macro)
typedef DecodeCase =
{
	var name:String;
	var width:Int;
	var height:Int;
	var bytes:Bytes;
	/** The RGBA bytes it decodes to, row by row **/
	var expected:Bytes;
	var transparent:Bool;
}
#end

/**
	The pixels native PNG and JPEG decoding gives, byte for byte, on either side of the size at which hxcpp
	and Neko decode an image straight into the Haxe buffer it is returned in (64 KB) rather than into memory of
	their own that is then copied. HashLink decodes into its collector's memory at any size. Images decode from
	bytes and from files, with and without their pixels, and on a worker thread while this one collects.

	PNG expectations come from the PNG specification (W3C, Third Edition) through `PNGFile`, as Lime decodes
	every colour type and depth to 8-bit RGBA: samples scaled to 8 bits (§13.12), palettes and transparency
	chunks expanded (§11.2.3, §11.3.2.1), and alpha 255 where there is none. JPEG expectations come from files
	`JPEGFile` writes with one sample a block, taken to RGBA as libjpeg-turbo converts YCbCr (jdcolor.c) and
	as Lime converts CMYK, and from a JPEG of Lime's own encoder whose decoded pixels are pinned here from the
	decoder as it was before it decoded into the Haxe buffer.
**/
class ImageDecodeBufferTest extends Test
{
	#if (lime_cffi && !macro)
	// The size from which hxcpp and Neko decode into the Haxe buffer, in bytes of pixels
	private static inline var IN_PLACE_SIZE = 65536;

	// Sizes around that, and around hxcpp's own 4000 bytes, from which it allocates memory of their own
	private static var SIZES:Array<Array<Int>> = [
		[999, 1], [1000, 1], [1001, 1], [129, 127], [128, 128], [113, 145], [640, 480]
	];

	// A JPEG from Lime's encoder, and its pixels decoded before decoding went into the Haxe buffer
	private static inline var ENCODED_JPEG = "unpinned";
	private static inline var ENCODED_JPEG_PIXELS = "unpinned";

	private static var directory:String;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testEveryPNGColourTypeAndDepthDecodesExactly():Void
	{
		// 113x145 pixels are 65,540 bytes decoded, just over the size decoded into the Haxe buffer. Smaller
		// images of each kind are decoded as before, which ImageCodecTest checks.
		var failures = [];

		for (variant in pngVariants())
		{
			var png = pngOf(113, 145, variant.colourType, variant.bitDepth, variant.interlaced, variant.transparency);
			check(failures, png, "Image.fromBytes", Image.fromBytes(png.bytes));
			check(failures, png, "PNG.decodeBytes", PNGFormat.decodeBytes(png.bytes));
		}

		Assert.equals("", failures.join("; "));
	}

	public function testPNGsOnEitherSideOfTheSizeKeepTheirPixelsFromBytesAndFiles():Void
	{
		var failures = [];

		for (size in SIZES)
		{
			var png = largePNG(size[0], size[1], 0x51ED + size[0]);
			var path = writeFile("rgba-" + size[0] + "x" + size[1] + ".png", png.bytes);

			check(failures, png, "Image.fromBytes", Image.fromBytes(png.bytes));
			check(failures, png, "PNG.decodeBytes", PNGFormat.decodeBytes(png.bytes));
			check(failures, png, "Image.fromFile", Image.fromFile(path));
			check(failures, png, "PNG.decodeFile", PNGFormat.decodeFile(path));
			checkHeader(failures, png, "PNG.decodeBytes without its pixels", PNGFormat.decodeBytes(png.bytes, false));
			checkHeader(failures, png, "PNG.decodeFile without its pixels", PNGFormat.decodeFile(path, false));
		}

		Assert.equals("", failures.join("; "));
	}

	public function testJPEGsOfKnownSamplesDecodeExactly():Void
	{
		var failures = [];

		for (size in [[129, 127], [113, 145], [300, 217]])
		{
			for (kind in ["greyscale", "YCbCr", "RGB", "CMYK", "Adobe CMYK"])
			{
				var jpeg = jpegOf(size[0], size[1], kind);
				var path = writeFile(StringTools.replace(kind, " ", "-") + "-" + size[0] + "x" + size[1] + ".jpg", jpeg.bytes);

				check(failures, jpeg, "Image.fromBytes", Image.fromBytes(jpeg.bytes));
				check(failures, jpeg, "JPEG.decodeBytes", JPEGFormat.decodeBytes(jpeg.bytes));
				check(failures, jpeg, "Image.fromFile", Image.fromFile(path));
				check(failures, jpeg, "JPEG.decodeFile", JPEGFormat.decodeFile(path));
				checkHeader(failures, jpeg, "JPEG.decodeBytes without its pixels", JPEGFormat.decodeBytes(jpeg.bytes, false));
				checkHeader(failures, jpeg, "JPEG.decodeFile without its pixels", JPEGFormat.decodeFile(path, false));
			}
		}

		Assert.equals("", failures.join("; "));
	}

	public function testAJPEGFromLimesEncoderDecodesToItsPinnedPixels():Void
	{
		// Subsampled chroma and every AC coefficient, which the files written here don't have
		var bytes = encodedJPEG();
		var encoded = bytes.length + " bytes, crc " + crc(bytes);
		Assert.equals(ENCODED_JPEG, encoded, "Lime's encoder gave " + encoded + ", pinned " + ENCODED_JPEG);

		var path = writeFile("encoded.jpg", bytes);
		var results = [
			"Image.fromBytes" => Image.fromBytes(bytes),
			"JPEG.decodeBytes" => JPEGFormat.decodeBytes(bytes),
			"Image.fromFile" => Image.fromFile(path),
			"JPEG.decodeFile" => JPEGFormat.decodeFile(path)
		];

		for (name in ["Image.fromBytes", "JPEG.decodeBytes", "Image.fromFile", "JPEG.decodeFile"])
		{
			var pixels = describe(results.get(name));
			Assert.equals(ENCODED_JPEG_PIXELS, pixels, name + " gave " + pixels + ", pinned " + ENCODED_JPEG_PIXELS);
		}
	}

	public function testDecodesOfTheSameBytesHaveBuffersOfTheirOwn():Void
	{
		var png = largePNG(256, 256, 0x0BAD);
		var first = Image.fromBytes(png.bytes);
		var second = Image.fromBytes(png.bytes);

		Assert.notNull(first);
		Assert.notNull(second);
		if (first == null || second == null) return;

		first.setPixel32(10, 20, 0x12345678, RGBA32);
		first.setPixel32(255, 255, 0x9ABCDEF0, RGBA32);

		var failures = [];
		check(failures, png, "the second decode, after the first was drawn on", second);
		Assert.equals("", failures.join("; "));
		Assert.equals(0x12345678, first.getPixel32(10, 20, RGBA32));
	}

	public function testALargePNGCutShortDoesNotDecodeAndLeavesDecodingWorking():Void
	{
		// Cut in its image data, after the decoder has made the image's buffer, and just before its end
		var png = largePNG(300, 200, 0xC0DE);
		var dataEnd = png.bytes.length - 12;

		for (length in [Std.int(dataEnd / 2), dataEnd - 4])
		{
			var cut = png.bytes.sub(0, length);
			Assert.isNull(Image.fromBytes(cut), "the first " + length + " of " + png.bytes.length + " bytes decoded through Image.fromBytes");
			Assert.isNull(PNGFormat.decodeBytes(cut), "the first " + length + " of " + png.bytes.length + " bytes decoded through PNG.decodeBytes");

			var path = writeFile("cut-" + length + ".png", cut);
			Assert.isNull(Image.fromFile(path), "the first " + length + " of " + png.bytes.length + " bytes decoded through Image.fromFile");
		}

		collect();

		var failures = [];
		check(failures, png, "Image.fromBytes after the cut files", Image.fromBytes(png.bytes));
		Assert.equals("", failures.join("; "));
	}

	#if lime_threads
	public function testDecodesOnAWorkerWhileThisThreadCollectsKeepTheirPixels():Void
	{
		var cases = [
			largePNG(512, 256, 0xFACE),
			pngOf(181, 97, PNGFile.TRUECOLOUR_ALPHA, 16, true, false),
			pngOf(160, 120, PNGFile.INDEXED_COLOUR, 4, true, true),
			jpegOf(512, 256, "YCbCr"),
			jpegOf(301, 199, "Adobe CMYK"),
			jpegOf(257, 255, "greyscale")
		];

		var reference = Image.fromBytes(encodedJPEG());
		Assert.notNull(reference);
		if (reference == null) return;
		cases.push({
			name: "a JPEG from Lime's encoder",
			width: reference.width,
			height: reference.height,
			bytes: encodedJPEG(),
			expected: pixelsOf(reference),
			transparent: false
		});

		// Buffers the sizes of the decoded images, which take memory the collector frees while the worker
		// decodes. A decode still writing memory that was freed under it writes over one of these.
		var filled = new Map<Int, Bytes>();
		for (decode in cases)
		{
			var size = decode.expected.length;
			if (!filled.exists(size))
			{
				var bytes = Bytes.alloc(size);
				bytes.fill(0, size, 0xA5);
				filled.set(size, bytes);
			}
		}

		var rounds = 6;
		var results:Array<{decode:DecodeCase, image:Image, round:Int}> = [];
		var mutex = new Mutex();
		var finished = new Lock();

		Thread.create(function()
		{
			for (round in 0...rounds)
			{
				for (decode in cases)
				{
					var image = (round % 2 == 0 ? Image.fromBytes(decode.bytes) : decodeBytesOf(decode));
					mutex.acquire();
					results.push({decode: decode, image: image, round: round});
					mutex.release();
				}
			}

			finished.release();
		});

		var failures = [];
		var kept:Array<Bytes> = [];
		var collections = 0;
		var deadline = Timer.stamp() + 120;
		var done = false;

		while (!done && Timer.stamp() < deadline)
		{
			for (decode in cases)
			{
				var bytes = Bytes.alloc(decode.expected.length);
				bytes.fill(0, bytes.length, 0xA5);
				kept.push(bytes);
			}

			while (kept.length > 3 * cases.length)
			{
				checkFilled(failures, kept.shift(), filled);
			}

			collect();
			collections++;
			done = finished.wait(0.001);
		}

		Assert.isTrue(done, "the worker did not finish its decodes");
		if (!done) return;

		for (bytes in kept)
		{
			checkFilled(failures, bytes, filled);
		}

		Assert.equals(rounds * cases.length, results.length);
		for (result in results)
		{
			check(failures, result.decode, "round " + result.round + " on the worker", result.image);
		}

		Assert.isTrue(collections > 1, "only " + collections + " collection ran while the worker decoded");
		Assert.equals("", failures.join("; "));
	}
	#end

	#if (cpp || hl)
	public function testDecodeTimeAndMemoryOfALargeImage():Void
	{
		// 2048x2048 pixels of noise, as ImageWorkerTest has, so the JPEG's pixels are pinned there too
		var size = 2048;
		var noise = Bytes.alloc(size * size * 4);
		var state = 0x2545F491;

		for (i in 0...size * size)
		{
			state ^= state << 13;
			state ^= state >>> 17;
			state ^= state << 5;
			noise.setInt32(i * 4, (state & 0x7F7F7F) | 0xFF000000);
		}

		var png:DecodeCase = {name: "2048x2048 PNG", width: size, height: size, bytes: rgbaPNG(size, size, noise), expected: noise, transparent: true};
		var buffer = new ImageBuffer(UInt8Array.fromBytes(noise), size, size, 32, RGBA32);
		buffer.transparent = false;
		var jpegBytes = new Image(buffer, 0, 0, size, size, null, DATA).encode(JPEG, 90);

		var failures = [];
		var report = [];

		for (decode in [{name: "PNG", bytes: png.bytes}, {name: "JPEG", bytes: jpegBytes}])
		{
			var best = Math.POSITIVE_INFINITY;
			var image:Image = null;
			var peak = memoryDuring(function()
			{
				image = Image.fromBytes(decode.bytes);
			});

			for (i in 0...3)
			{
				image = null;
				collect();
				var start = Timer.stamp();
				image = Image.fromBytes(decode.bytes);
				var time = Timer.stamp() - start;
				if (time < best) best = time;
			}

			if (decode.name == "PNG") check(failures, png, "the PNG", image);
			else Assert.equals("2048x2048, crc 69A49371", image == null ? "null" : image.width + "x" + image.height + ", crc " + crc(pixelsOf(image)));

			report.push(decode.name + " " + Math.round(best * 10000) / 10 + " ms" + (peak >= 0 ? ", " + Math.round(peak / 1024) + " MB more held at most" : ""));
		}

		trace("Decoding 2048x2048 (16 MB of pixels), best of 3: " + report.join("; "));
		Assert.equals("", failures.join("; "));
	}
	#end

	// PNG cases

	private static function pngVariants():Array<{colourType:Int, bitDepth:Int, interlaced:Bool, transparency:Bool}>
	{
		var variants = [];

		// Every colour type at every depth it allows (PNG §11.2.2), with a transparency chunk where it can have
		// one, and some of them interlaced, where libpng writes each pass's pixels into rows it wrote before.
		// Depths with a transparency chunk are negative here.
		for (depths in [
			{colourType: PNGFile.GREYSCALE, bitDepths: [1, 2, 4, 8, 16, -4, -8, -16], interlaced: [1, -8, 16]},
			{colourType: PNGFile.TRUECOLOUR, bitDepths: [8, 16, -8, -16], interlaced: [-8, 16]},
			{colourType: PNGFile.INDEXED_COLOUR, bitDepths: [1, 2, 4, 8, -2, -8], interlaced: [1, -8]},
			{colourType: PNGFile.GREYSCALE_ALPHA, bitDepths: [8, 16], interlaced: [8, 16]},
			{colourType: PNGFile.TRUECOLOUR_ALPHA, bitDepths: [8, 16], interlaced: [8, 16]}
		])
		{
			for (bitDepth in depths.bitDepths)
			{
				variants.push({colourType: depths.colourType, bitDepth: bitDepth < 0 ? -bitDepth : bitDepth, interlaced: false, transparency: bitDepth < 0});
			}

			for (bitDepth in depths.interlaced)
			{
				variants.push({colourType: depths.colourType, bitDepth: bitDepth < 0 ? -bitDepth : bitDepth, interlaced: true, transparency: bitDepth < 0});
			}
		}

		return variants;
	}

	/** A PNG of rough samples, every scanline filter in turn, and the RGBA Lime decodes it to **/
	private static function pngOf(width:Int, height:Int, colourType:Int, bitDepth:Int, interlaced:Bool, transparency:Bool):DecodeCase
	{
		var channels = PNGFile.channels(colourType);
		var maximum = (1 << bitDepth) - 1;
		var random = new Random(colourType * 131 + bitDepth * 17 + (interlaced ? 7 : 0) + (transparency ? 3 : 0) + width);
		var chunks = [];
		var palette:Array<Int> = null;
		var alphas:Array<Int> = null;
		var key:Array<Int> = null;

		if (colourType == PNGFile.INDEXED_COLOUR)
		{
			palette = [for (i in 0...1 << bitDepth) (random.next() << 8) ^ random.next()];
			chunks.push(PNGFile.palette(palette));

			if (transparency)
			{
				// Shorter than the palette, so the entries past its end are opaque (PNG §11.3.2.1)
				alphas = [for (i in 0...Std.int(Math.max(1, palette.length >> 1))) random.next() & 0xFF];
				alphas[0] = 0;
				chunks.push(PNGFile.transparency(alphas, false));
			}
		}
		else if (transparency)
		{
			// One sample for greyscale and three for truecolour, at the image's own depth (PNG §11.3.2.1)
			key = [for (c in 0...channels) random.next() & maximum];
			chunks.push(PNGFile.transparency(key, true));
		}

		var rows = [];

		for (y in 0...height)
		{
			var row = [];

			for (x in 0...width)
			{
				var spot = (x + y * 3) % 5;

				for (c in 0...channels)
				{
					// Some pixels are the transparent colour, and some one bit off it in their last sample,
					// which is a colour of its own even where 16 bits are scaled to the same 8
					if (key != null && spot == 0) row.push(key[c]);
					else if (key != null && spot == 1) row.push(c == channels - 1 ? key[c] ^ 1 : key[c]);
					else row.push(random.next() & maximum);
				}
			}

			rows.push(row);
		}

		var expected = Bytes.alloc(width * height * 4);

		for (y in 0...height)
		{
			var row = rows[y];

			for (x in 0...width)
			{
				var i = x * channels;
				var r, g, b, a = 255;

				switch (colourType)
				{
					case PNGFile.GREYSCALE:
						r = g = b = to8(row[i], bitDepth);
						if (key != null && row[i] == key[0]) a = 0;
					case PNGFile.TRUECOLOUR:
						r = to8(row[i], bitDepth);
						g = to8(row[i + 1], bitDepth);
						b = to8(row[i + 2], bitDepth);
						if (key != null && row[i] == key[0] && row[i + 1] == key[1] && row[i + 2] == key[2]) a = 0;
					case PNGFile.INDEXED_COLOUR:
						var colour = palette[row[i]];
						r = (colour >> 16) & 0xFF;
						g = (colour >> 8) & 0xFF;
						b = colour & 0xFF;
						if (alphas != null && row[i] < alphas.length) a = alphas[row[i]];
					case PNGFile.GREYSCALE_ALPHA:
						r = g = b = to8(row[i], bitDepth);
						a = to8(row[i + 1], bitDepth);
					default:
						r = to8(row[i], bitDepth);
						g = to8(row[i + 1], bitDepth);
						b = to8(row[i + 2], bitDepth);
						a = to8(row[i + 3], bitDepth);
				}

				var p = (y * width + x) * 4;
				expected.set(p, r);
				expected.set(p + 1, g);
				expected.set(p + 2, b);
				expected.set(p + 3, a);
			}
		}

		var name = colourName(colourType) + " " + bitDepth + "-bit" + (transparency ? " with tRNS" : "") + (interlaced ? " interlaced" : "") + " " + width
			+ "x" + height;
		var transparent = (colourType == PNGFile.GREYSCALE_ALPHA || colourType == PNGFile.TRUECOLOUR_ALPHA || transparency);

		return {
			name: name,
			width: width,
			height: height,
			bytes: PNGFile.create(width, height, colourType, bitDepth, rows, chunks, interlaced, [0, 1, 2, 3, 4]),
			expected: expected,
			transparent: transparent
		};
	}

	/** Samples of `bitDepth` bits as 8: scaled to the full range, and 16 bits rounded (PNG §13.12) **/
	private static function to8(sample:Int, bitDepth:Int):Int
	{
		return switch (bitDepth)
		{
			case 16: Std.int((sample * 510 + 65535) / 131070);
			case 8: sample;
			default: sample * Std.int(255 / ((1 << bitDepth) - 1));
		}
	}

	/** An 8-bit truecolour PNG with alpha that changes from pixel to pixel, in one IDAT chunk **/
	private static function largePNG(width:Int, height:Int, seed:Int):DecodeCase
	{
		var random = new Random(seed);
		var pixels = Bytes.alloc(width * height * 4);

		for (y in 0...height)
		{
			for (x in 0...width)
			{
				var p = (y * width + x) * 4;
				var n = random.next();
				pixels.set(p, (x * 37 + y * 11 + n) & 0xFF);
				pixels.set(p + 1, (x * 7 + y * 53) & 0xFF);
				pixels.set(p + 2, n >> 8);
				pixels.set(p + 3, (x + y) % 7 == 0 ? 0 : (n * 3) & 0xFF);
			}
		}

		return {
			name: "RGBA " + width + "x" + height,
			width: width,
			height: height,
			bytes: rgbaPNG(width, height, pixels),
			expected: pixels,
			transparent: true
		};
	}

	/** RGBA bytes as an 8-bit truecolour PNG with alpha, each scanline filter type 0, in stored zlib blocks **/
	private static function rgbaPNG(width:Int, height:Int, pixels:Bytes):Bytes
	{
		var stride = width * 4;
		var raw = Bytes.alloc((stride + 1) * height);

		for (y in 0...height)
		{
			raw.set(y * (stride + 1), 0);
			raw.blit(y * (stride + 1) + 1, pixels, y * stride, stride);
		}

		var out = new BytesBuffer();
		out.add(PNGFile.signature());
		out.add(PNGFile.chunk("IHDR", PNGFile.header(width, height, 8, PNGFile.TRUECOLOUR_ALPHA, false)));
		out.add(PNGFile.chunk("IDAT", PNGFile.zlibStored(raw)));
		out.add(PNGFile.chunk("IEND", Bytes.alloc(0)));
		return out.getBytes();
	}

	private static function colourName(colourType:Int):String
	{
		return switch (colourType)
		{
			case PNGFile.GREYSCALE: "greyscale";
			case PNGFile.TRUECOLOUR: "truecolour";
			case PNGFile.INDEXED_COLOUR: "indexed";
			case PNGFile.GREYSCALE_ALPHA: "greyscale with alpha";
			default: "truecolour with alpha";
		}
	}

	// JPEG cases

	/**
		A JPEG of one sample a block in each component, and the RGBA Lime decodes it to: greyscale as grey,
		RGB as it is, YCbCr as libjpeg-turbo converts it, and CMYK as Lime does, from samples it takes as
		inverted where there is an Adobe marker.
	**/
	private static function jpegOf(width:Int, height:Int, kind:String):DecodeCase
	{
		var components = switch (kind)
		{
			case "greyscale": 1;
			case "CMYK", "Adobe CMYK": 4;
			default: 3;
		}

		var across = JPEGFile.blocksAcross(width);
		var blocks = across * JPEGFile.blocksDown(height);
		var random = new Random(width * 7 + height + components * 1000 + kind.length);
		var levels = [for (c in 0...components) [for (block in 0...blocks) random.next() & 0xFF]];
		var colours = [];

		for (block in 0...blocks)
		{
			var s = [for (c in 0...components) levels[c][block]];

			colours.push(switch (kind)
			{
				case "greyscale": [s[0], s[0], s[0]];
				case "RGB": [s[0], s[1], s[2]];
				case "YCbCr": ycbcrToRGB(s[0], s[1], s[2]);
				case "CMYK": cmykToRGB(s[0], s[1], s[2], s[3]);
				default: cmykToRGB(255 - s[0], 255 - s[1], 255 - s[2], 255 - s[3]);
			});
		}

		var expected = Bytes.alloc(width * height * 4);

		for (y in 0...height)
		{
			for (x in 0...width)
			{
				var colour = colours[(y >> 3) * across + (x >> 3)];
				var p = (y * width + x) * 4;
				expected.set(p, colour[0]);
				expected.set(p + 1, colour[1]);
				expected.set(p + 2, colour[2]);
				expected.set(p + 3, 255);
			}
		}

		return {
			name: kind + " JPEG " + width + "x" + height,
			width: width,
			height: height,
			bytes: JPEGFile.create(width, height, levels, kind == "RGB", kind == "Adobe CMYK"),
			expected: expected,
			transparent: false
		};
	}

	/** libjpeg-turbo's YCbCr to RGB (jdcolor.c), each term rounded from 16-bit fixed point, then clamped **/
	private static function ycbcrToRGB(y:Int, cb:Int, cr:Int):Array<Int>
	{
		var half = 1 << 15;
		var red = y + ((fix(1.40200) * (cr - 128) + half) >> 16);
		var green = y + ((-fix(0.34414) * (cb - 128) + half + -fix(0.71414) * (cr - 128)) >> 16);
		var blue = y + ((fix(1.77200) * (cb - 128) + half) >> 16);
		return [clamp(red), clamp(green), clamp(blue)];
	}

	private static inline function fix(value:Float):Int
	{
		return Std.int(value * 65536 + 0.5);
	}

	/** Lime's CMYK to RGB (JPEG.cpp), each channel its own and black's complements, multiplied **/
	private static function cmykToRGB(c:Int, m:Int, y:Int, k:Int):Array<Int>
	{
		return [Std.int((255 - c) * (255 - k) / 255), Std.int((255 - m) * (255 - k) / 255), Std.int((255 - y) * (255 - k) / 255)];
	}

	private static inline function clamp(value:Int):Int
	{
		return value < 0 ? 0 : (value > 255 ? 255 : value);
	}

	/**
		Lime's own encoder at quality 90, over 300x217 pixels of smooth colour with noise in it, from arithmetic
		that stays in 31 bits so that Neko makes the same pixels
	**/
	private static function encodedJPEG():Bytes
	{
		var width = 300;
		var height = 217;
		var random = new Random(0x2545);
		var data = new UInt8Array(width * height * 4);

		for (y in 0...height)
		{
			for (x in 0...width)
			{
				var p = (y * width + x) * 4;
				var n = random.next() & 0x1F;
				data[p] = (x * 255 / width + n) > 255 ? 255 : Std.int(x * 255 / width + n);
				data[p + 1] = (y * 255 / height + n) > 255 ? 255 : Std.int(y * 255 / height + n);
				data[p + 2] = ((x ^ y) & 0xFF);
				data[p + 3] = 255;
			}
		}

		var buffer = new ImageBuffer(data, width, height, 32, RGBA32);
		return new Image(buffer, 0, 0, width, height, null, DATA).encode(JPEG, 90);
	}

	// Checks

	/** Adds to `failures` how `image` differs from what `decode` should decode to, if it does **/
	private static function check(failures:Array<String>, decode:DecodeCase, how:String, image:Image):Void
	{
		var difference = differenceFrom(decode, image);
		if (difference != null) failures.push(decode.name + " through " + how + " " + difference);
	}

	private static function differenceFrom(decode:DecodeCase, image:Image):String
	{
		if (image == null) return "did not decode";
		if (image.width != decode.width || image.height != decode.height) return "decoded to " + image.width + "x" + image.height;

		var buffer = image.buffer;
		if (buffer.bitsPerPixel != 32 || buffer.format != RGBA32 || buffer.premultiplied) return "decoded to another pixel format";
		if (buffer.transparent != decode.transparent) return "decoded as " + (buffer.transparent ? "transparent" : "not transparent");

		var data = buffer.data;
		if (data == null || data.buffer == null) return "has no pixels";
		if (data.byteLength != decode.expected.length) return "has " + data.byteLength + " bytes of pixels, not " + decode.expected.length;

		// The buffer is the pixels and nothing more, as the decoder sized it
		var bytes = data.toBytes();
		if (bytes.length != decode.expected.length) return "has a buffer of " + bytes.length + " bytes for " + decode.expected.length + " of pixels";

		var pixels = (data.byteOffset == 0 ? bytes : bytes.sub(data.byteOffset, data.byteLength));
		if (pixels.compare(decode.expected) == 0) return null;

		var differ = 0;
		var first = -1;

		for (i in 0...decode.expected.length)
		{
			if (pixels.get(i) != decode.expected.get(i))
			{
				if (first < 0) first = i;
				differ++;
			}
		}

		if (first < 0) return "compared unequal with no byte different";

		var pixel = first >> 2;
		return "has " + differ + " bytes different, the first in pixel (" + (pixel % decode.width) + ", " + Std.int(pixel / decode.width) + "), "
			+ hexPixel(pixels, pixel) + " where it should be " + hexPixel(decode.expected, pixel);
	}

	/** An image decoded without its pixels has its size, and no pixels **/
	private static function checkHeader(failures:Array<String>, decode:DecodeCase, how:String, image:Image):Void
	{
		var problem:String = null;

		if (image == null) problem = "did not decode";
		else if (image.width != decode.width || image.height != decode.height) problem = "decoded to " + image.width + "x" + image.height;
		else if (image.buffer.data != null && image.buffer.data.byteLength != 0) problem = "has " + image.buffer.data.byteLength + " bytes of pixels";

		if (problem != null) failures.push(decode.name + " through " + how + " " + problem);
	}

	private static function checkFilled(failures:Array<String>, bytes:Bytes, filled:Map<Int, Bytes>):Void
	{
		if (bytes.compare(filled.get(bytes.length)) == 0) return;

		for (i in 0...bytes.length)
		{
			if (bytes.get(i) != 0xA5)
			{
				failures.push("a buffer of " + bytes.length + " bytes that only this thread wrote changed at byte " + i);
				return;
			}
		}
	}

	private static function decodeBytesOf(decode:DecodeCase):Image
	{
		var png = decode.bytes.get(0) == 0x89;
		return png ? PNGFormat.decodeBytes(decode.bytes) : JPEGFormat.decodeBytes(decode.bytes);
	}

	private static function pixelsOf(image:Image):Bytes
	{
		var data = image.buffer.data;
		return data.toBytes().sub(data.byteOffset, data.byteLength);
	}

	private static function describe(image:Image):String
	{
		return image == null ? "null" : image.width + "x" + image.height + ", crc " + crc(pixelsOf(image));
	}

	private static function hexPixel(bytes:Bytes, pixel:Int):String
	{
		var p = pixel * 4;
		return StringTools.hex(bytes.get(p), 2) + StringTools.hex(bytes.get(p + 1), 2) + StringTools.hex(bytes.get(p + 2), 2)
			+ StringTools.hex(bytes.get(p + 3), 2);
	}

	private static function crc(bytes:Bytes):String
	{
		return StringTools.hex(Crc32.make(bytes), 8);
	}

	private static function writeFile(name:String, bytes:Bytes):String
	{
		if (directory == null)
		{
			directory = System.applicationStorageDirectory + "image-decode-buffer-test";
			if (!FileSystem.exists(directory)) FileSystem.createDirectory(directory);
		}

		var path = Path.join([directory, name]);
		File.saveBytes(path, bytes);
		return path;
	}

	private static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}

	/**
		How much more memory, in KB, the process held at most while `work` ran than before it, from Linux's
		/proc, whose peak is reset first. -1 where that can't be read.
	**/
	private static function memoryDuring(work:Void->Void):Float
	{
		collect();

		var before = statusKB("VmRSS");
		var reset = resetPeakMemory();

		work();

		var peak = statusKB("VmHWM");
		return (reset && before >= 0 && peak >= 0) ? peak - before : -1;
	}

	// Linux takes 5 in clear_refs to set the peak to what the process holds now
	private static function resetPeakMemory():Bool
	{
		#if linux
		try
		{
			var output = File.write("/proc/self/clear_refs", false);
			output.writeString("5");
			output.close();
			return true;
		}
		catch (e:Dynamic) {}
		#end

		return false;
	}

	// A file there says its size is 0, so it is read to its end
	private static function statusKB(field:String):Float
	{
		#if linux
		try
		{
			var input = File.read("/proc/self/status", false);
			var status = input.readAll().toString();
			input.close();

			for (line in status.split("\n"))
			{
				if (StringTools.startsWith(line, field + ":"))
				{
					var value = Std.parseFloat(StringTools.trim(line.substr(field.length + 1)));
					if (!Math.isNaN(value)) return value;
				}
			}
		}
		catch (e:Dynamic) {}
		#end

		return -1;
	}
	#end
}

#if (lime_cffi && !macro)
/** The ZX81's generator, which stays well inside Neko's 31-bit integers: 0 to 65536 **/
private class Random
{
	private var state:Int;

	public function new(seed:Int)
	{
		state = seed % 65537;
		if (state < 0) state += 65537;
	}

	public function next():Int
	{
		state = (state * 75 + 74) % 65537;
		return state & 0xFFFF;
	}
}
#end
