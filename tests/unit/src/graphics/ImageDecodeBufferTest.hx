package graphics;

#if (lime_cffi && !macro)
import graphics.DecodeCases;
import haxe.Timer;
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Path;
import haxe.zip.Compress;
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

/**
	The pixels native PNG and JPEG decoding gives, byte for byte, on either side of the size at which hxcpp
	and Neko decode an image straight into the Haxe buffer it is returned in (64 KB) rather than into memory of
	their own that is then copied. HashLink decodes into its collector's memory at any size. Images decode from
	bytes and from files, with and without their pixels, and on a worker thread while this one collects.

	The files and the pixels they decode to come from `DecodeCases`, from the PNG specification and from JPEGs
	of one sample a block. A JPEG of Lime's own encoder, with subsampled chroma and every AC coefficient, is
	pinned here: its bytes and pixels are what libjpeg-turbo 2.1.5.1 gives, built from Lime's sources and
	called as JPEG.cpp calls it, in a build that also gives every JPEG pin of ImageWorkerTest and
	ImageDecodeOutputTest. Every case from `DecodeCases` decodes to its pixels there too, with libpng 1.6.59,
	into memory filled with zeros and with 0xCD.
**/
class ImageDecodeBufferTest extends Test
{
	#if (lime_cffi && !macro)
	// Sizes around 64 KB of pixels, and around the 4000 bytes from which hxcpp allocates memory of their own
	private static var SIZES:Array<Array<Int>> = [
		[999, 1], [1000, 1], [1001, 1], [129, 127], [128, 128], [113, 145], [640, 480]
	];

	// DecodeCases.encoderSource() through Lime's encoder at quality 90, and that decoded
	private static inline var ENCODED_JPEG = "23799 bytes, crc 607A06F9";
	private static inline var ENCODED_JPEG_PIXELS = "300x217, crc 39C4ED48";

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
		// images of each kind decode as they did, which ImageCodecTest checks.
		var failures = [];

		for (variant in DecodeCases.pngVariants())
		{
			var png = DecodeCases.png(113, 145, variant.colourType, variant.bitDepth, variant.interlaced, variant.transparency);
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
			var png = DecodeCases.largePNG(size[0], size[1], 0x51ED + size[0]);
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
				var jpeg = DecodeCases.jpeg(size[0], size[1], kind);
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
		var png = DecodeCases.largePNG(256, 256, 0x0BAD);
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
		var png = DecodeCases.largePNG(300, 200, 0xC0DE);
		var dataEnd = png.bytes.length - 12;

		for (length in [Std.int(dataEnd / 2), dataEnd - 4])
		{
			var cut = png.bytes.sub(0, length);
			var name = "the first " + length + " of " + png.bytes.length + " bytes";
			Assert.isNull(Image.fromBytes(cut), name + " decoded through Image.fromBytes");
			Assert.isNull(PNGFormat.decodeBytes(cut), name + " decoded through PNG.decodeBytes");
			Assert.isNull(Image.fromFile(writeFile("cut-" + length + ".png", cut)), name + " decoded through Image.fromFile");
		}

		collect();

		var failures = [];
		check(failures, png, "Image.fromBytes after the cut files", Image.fromBytes(png.bytes));
		Assert.equals("", failures.join("; "));
	}

	#if target.threaded
	// The 32-bit pixels of a 65536x16385 PNG take 4,295,229,440 bytes, which an int size wraps to 262,144: the
	// decoder made a buffer of that size and wrote each row at its row times the stride, past the buffer's end
	// (#2564). The PNG's data holds 200 rows, some 50 MB past a buffer of 256 KB, which no heap survives, so it
	// is decoded in a copy of the application. Refused before anything is written, it decodes to no image
	public function testAPNGTooLargeForAnIntSizeIsRefused():Void
	{
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testAPNGTooLargeForAnIntSizeIsRefused");
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}

		var width = 65536, height = 16385, rows = 200;
		// Each row filter type 0 and transparent black
		var raw = Bytes.alloc((width * 4 + 1) * rows);
		raw.fill(0, raw.length, 0);

		var out = new BytesBuffer();
		out.add(PNGFile.signature());
		out.add(PNGFile.chunk("IHDR", PNGFile.header(width, height, 8, PNGFile.TRUECOLOUR_ALPHA, false)));
		out.add(PNGFile.chunk("IDAT", Compress.run(raw, 1)));
		var png = out.getBytes();
		raw = null;

		Assert.isNull(Image.fromBytes(png), "a 65536x16385 PNG decoded through Image.fromBytes");
		Assert.isNull(PNGFormat.decodeBytes(png), "a 65536x16385 PNG decoded through PNG.decodeBytes");
	}
	#end

	#if lime_threads
	public function testDecodesOnAWorkerWhileThisThreadCollectsKeepTheirPixels():Void
	{
		var cases = [
			DecodeCases.largePNG(512, 256, 0xFACE),
			DecodeCases.png(181, 97, PNGFile.TRUECOLOUR_ALPHA, 16, true, false),
			DecodeCases.png(160, 120, PNGFile.INDEXED_COLOUR, 4, true, true),
			DecodeCases.jpeg(512, 256, "YCbCr"),
			DecodeCases.jpeg(301, 199, "Adobe CMYK"),
			DecodeCases.jpeg(257, 255, "greyscale")
		];

		var reference = Image.fromBytes(encodedJPEG());
		Assert.equals(ENCODED_JPEG_PIXELS, describe(reference), "the JPEG from Lime's encoder, decoded here");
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

		var rounds = 8;
		var results:Array<{decode:DecodeCase, image:Image, round:Int}> = [];
		var mutex = new Mutex();
		var start = new Lock();
		var finished = new Lock();

		Thread.create(function()
		{
			// Started with the first collection here, so that the two run together
			start.wait();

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

		start.release();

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

		trace(collections + " major collections ran here while the worker decoded " + results.length + " images");
		Assert.equals("", failures.join("; "));
	}
	#end

	#if (cpp || hl)
	public function testDecodeTimeAndMemoryOfALargeImage():Void
	{
		// ImageWorkerTest's 2048x2048 pixels of noise, whose JPEG's pixels it pins too
		var size = 2048;
		var noise = DecodeCases.noise(size);
		var png:DecodeCase = {
			name: "2048x2048 PNG",
			width: size,
			height: size,
			bytes: DecodeCases.rgbaPNG(size, size, noise),
			expected: noise,
			transparent: true
		};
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
				var started = Timer.stamp();
				image = Image.fromBytes(decode.bytes);
				var time = Timer.stamp() - started;
				if (time < best) best = time;
			}

			if (decode.name == "PNG") check(failures, png, "the PNG", image);
			else Assert.equals("2048x2048, crc 69A49371", describe(image), "the JPEG of the noise");

			report.push(decode.name + " " + Math.round(best * 10000) / 10 + " ms" + (peak >= 0 ? ", " + Math.round(peak / 1024) + " MB more held at most" : ""));

			// The peak was only traced, so a decode that held the pixels twice again, into a native buffer copied
			// after, passed (#2666). Decoded straight into the image's buffer, the 16 MB of pixels are held once,
			// beside the copy of the encoded bytes the decoder reads from, so that a decode on a worker thread
			// reads no Haxe memory: about 16 MB more for the PNG of noise. Holding the pixels twice takes 16 MB
			// over that. The peak is read on Linux only, and the straight decode is hxcpp's
			#if cpp
			if (peak >= 0)
			{
				var encodedKB = decode.bytes.length / 1024;
				Assert.isTrue(peak < 24 * 1024 + encodedKB, "decoding the " + decode.name + " held " + Math.round(peak / 1024) + " MB more at most, for 16 MB of pixels and "
					+ Math.round(encodedKB / 1024) + " MB encoded");
			}
			#end
		}

		trace("Decoding 2048x2048 (16 MB of pixels), best of 3: " + report.join("; "));
		Assert.equals("", failures.join("; "));
	}
	#end

	// Helpers

	/** DecodeCases.encoderSource() through Lime's encoder at quality 90 **/
	private static function encodedJPEG():Bytes
	{
		var source = DecodeCases.encoderSource();
		var buffer = new ImageBuffer(UInt8Array.fromBytes(source.pixels), source.width, source.height, 32, RGBA32);
		return new Image(buffer, 0, 0, source.width, source.height, null, DATA).encode(JPEG, 90);
	}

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
