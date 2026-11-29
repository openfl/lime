package graphics;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;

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

/**
	PNG and JPEG files and the RGBA pixels Lime decodes them to, for `ImageDecodeBufferTest`. Nothing here
	uses Lime, so the files and their pixels can be made apart from it too.

	PNG pixels come from the PNG specification (W3C, Third Edition), as Lime decodes every colour type and
	depth to 8-bit RGBA: samples scaled to 8 bits (§13.12), palettes and transparency chunks expanded
	(§11.2.3, §11.3.2.1), and alpha 255 where there is none. JPEG pixels come from files `JPEGFile` writes
	with one sample a block, taken to RGBA as libjpeg-turbo converts YCbCr (jdcolor.c) and as Lime converts
	CMYK (JPEG.cpp).
**/
class DecodeCases
{
	/**
		Every colour type at every depth it allows (PNG §11.2.2), with a transparency chunk where it can have
		one, and some of them interlaced, where libpng writes each pass's pixels into rows it wrote before
	**/
	public static function pngVariants():Array<{colourType:Int, bitDepth:Int, interlaced:Bool, transparency:Bool}>
	{
		var variants = [];

		// Depths with a transparency chunk are negative here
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
	public static function png(width:Int, height:Int, colourType:Int, bitDepth:Int, interlaced:Bool, transparency:Bool):DecodeCase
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
	public static function to8(sample:Int, bitDepth:Int):Int
	{
		return switch (bitDepth)
		{
			case 16: Std.int((sample * 510 + 65535) / 131070);
			case 8: sample;
			default: sample * Std.int(255 / ((1 << bitDepth) - 1));
		}
	}

	/** An 8-bit truecolour PNG with alpha that changes from pixel to pixel, in one IDAT chunk **/
	public static function largePNG(width:Int, height:Int, seed:Int):DecodeCase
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
	public static function rgbaPNG(width:Int, height:Int, pixels:Bytes):Bytes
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

	/**
		A JPEG of one sample a block in each component, and the RGBA Lime decodes it to: greyscale as grey,
		RGB as it is, YCbCr as libjpeg-turbo converts it, and CMYK as Lime does, from samples it takes as
		inverted where there is an Adobe marker. `kind` is "greyscale", "YCbCr", "RGB", "CMYK" or "Adobe CMYK".
	**/
	public static function jpeg(width:Int, height:Int, kind:String):DecodeCase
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
	public static function ycbcrToRGB(y:Int, cb:Int, cr:Int):Array<Int>
	{
		var half = 1 << 15;
		var red = y + ((fix(1.40200) * (cr - 128) + half) >> 16);
		var green = y + ((-fix(0.34414) * (cb - 128) + half + -fix(0.71414) * (cr - 128)) >> 16);
		var blue = y + ((fix(1.77200) * (cb - 128) + half) >> 16);
		return [clamp(red), clamp(green), clamp(blue)];
	}

	/** Lime's CMYK to RGB (JPEG.cpp), each channel its own and black's complements, multiplied **/
	public static function cmykToRGB(c:Int, m:Int, y:Int, k:Int):Array<Int>
	{
		return [Std.int((255 - c) * (255 - k) / 255), Std.int((255 - m) * (255 - k) / 255), Std.int((255 - y) * (255 - k) / 255)];
	}

	/**
		300x217 RGBA pixels of smooth colour with noise in it, for Lime's encoder, from arithmetic that stays
		in 31 bits so that Neko makes the same pixels
	**/
	public static function encoderSource():{width:Int, height:Int, pixels:Bytes}
	{
		var width = 300;
		var height = 217;
		var random = new Random(0x2545);
		var pixels = Bytes.alloc(width * height * 4);

		for (y in 0...height)
		{
			for (x in 0...width)
			{
				var p = (y * width + x) * 4;
				var n = random.next() & 0x1F;
				pixels.set(p, (x * 255 / width + n) > 255 ? 255 : Std.int(x * 255 / width + n));
				pixels.set(p + 1, (y * 255 / height + n) > 255 ? 255 : Std.int(y * 255 / height + n));
				pixels.set(p + 2, (x ^ y) & 0xFF);
				pixels.set(p + 3, 255);
			}
		}

		return {width: width, height: height, pixels: pixels};
	}

	/** ImageWorkerTest's opaque noise: a 32-bit xorshift, seven bits a channel. Not for Neko's 31-bit integers. **/
	public static function noise(size:Int):Bytes
	{
		var bytes = Bytes.alloc(size * size * 4);
		var state = 0x2545F491;

		for (i in 0...size * size)
		{
			state ^= state << 13;
			state ^= state >>> 17;
			state ^= state << 5;
			bytes.setInt32(i * 4, (state & 0x7F7F7F) | 0xFF000000);
		}

		return bytes;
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

	private static inline function fix(value:Float):Int
	{
		return Std.int(value * 65536 + 0.5);
	}

	private static inline function clamp(value:Int):Int
	{
		return value < 0 ? 0 : (value > 255 ? 255 : value);
	}
}

/** The ZX81's generator, which stays well inside Neko's 31-bit integers: 0 to 65535 **/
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
