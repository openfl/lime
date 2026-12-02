package media;

import haxe.io.Bytes;
import utest.Assert;
import utest.Test;
#if (lime_cffi && lime_vorbis)
import lime.media.vorbis.VorbisFile;
#end

/**
	`VorbisFile.readFloat()` decodes the same sound `read()` does, as floats: each
	16-bit sample `read()` gives is the float `readFloat()` gives for it, scaled to
	16 bits and rounded.
**/
class VorbisFileTest extends Test
{
	private static inline var PATH = "assets/tone.ogg";

	public function new()
	{
		super();
	}

	#if (lime_cffi && lime_vorbis)
	public function testReadFloatGivesTheSamplesReadGives():Void
	{
		assertReadFloatGivesWhatReadGives(PATH, 1);
	}

	// tone.ogg is mono, where interleaved and planar floats are the same bytes, so a readFloat() that wrote the
	// channels one after the other, or only the first, passed (#2687). tone-stereo.ogg has a 440 Hz tone on the left
	// and a 660 Hz one at half the level on the right, encoded with Lime's libvorbis at quality 0.4: a small C program
	// over project/lib/vorbis and ogg, vorbis_encode_init_vbr (&info, 2, 22050, 0.4f), writing 2205 frames of the two tones
	public function testReadFloatInterleavesTheChannelsOfAStereoFile():Void
	{
		assertReadFloatGivesWhatReadGives("assets/tone-stereo.ogg", 2);
	}

	// The binding was registered as returning nothing, so on Neko its wrapper gave null where ov_crosslap's result
	// was, and a failed crosslap couldn't be told from one that worked (#2681)
	public function testCrosslapGivesItsResult():Void
	{
		var first = VorbisFile.fromFile(PATH);
		var second = VorbisFile.fromFile(PATH);
		if (first == null || second == null)
		{
			Assert.fail("could not open " + PATH);
			return;
		}

		// Both decoding, part of the way into the sound, as a crosslap from one into the other needs
		var buffer = Bytes.alloc(1024);
		first.read(buffer, 0, buffer.length);
		second.read(buffer, 0, buffer.length);

		var result:Null<Int> = first.crosslap(second);
		Assert.equals(0, result, "crosslap() between two files that are decoding gave " + result);

		first.clear();
		second.clear();
	}

	private static function assertReadFloatGivesWhatReadGives(path:String, expectedChannels:Int, ?pos:haxe.PosInfos):Void
	{
		var shorts = VorbisFile.fromFile(path);
		var floats = VorbisFile.fromFile(path);
		if (shorts == null || floats == null)
		{
			Assert.fail("could not open " + path, pos);
			return;
		}

		var channels = floats.info().channels;
		Assert.equals(expectedChannels, channels, path + "'s channels", pos);
		var expected = readAllShorts(shorts);
		var actual = readAllFloats(floats, channels, 300);

		Assert.isTrue(expected.length > 0, path + ": read() gave no samples", pos);
		Assert.equals(expected.length, actual.length, path + ": read() and readFloat() gave different numbers of samples", pos);

		if (channels == 2)
		{
			// The fixture is only of use while its channels differ
			var differ = false;
			var i = 0;
			while (i + 1 < expected.length && !differ)
			{
				differ = Math.abs(expected[i] - expected[i + 1]) > 100;
				i += 2;
			}
			Assert.isTrue(differ, path + "'s two channels are the same", pos);
		}

		var largest = 0.0;
		for (i in 0...Std.int(Math.min(expected.length, actual.length)))
		{
			var difference = Math.abs(actual[i] * 32768 - expected[i]);
			if (difference > largest) largest = difference;
		}

		Assert.isTrue(largest <= 1, path + ": a float sample differs from read()'s by " + largest + " in 16-bit steps", pos);

		shorts.clear();
		floats.clear();
	}

	public function testReadFloatReadsNoMoreThanFits():Void
	{
		var file = VorbisFile.fromFile(PATH);
		if (file == null)
		{
			Assert.fail("could not open " + PATH);
			return;
		}

		var channels = file.info().channels;
		// Room for 10 frames, and a few bytes that are not a whole frame, which stay as they were
		var buffer = Bytes.alloc(10 * 4 * channels + 3);
		buffer.fill(0, buffer.length, 0x7F);

		var frames = file.readFloat(buffer, 1000);
		Assert.isTrue(frames > 0 && frames <= 10, "read " + frames + " frames into room for 10");
		for (i in 10 * 4 * channels...buffer.length) Assert.equals(0x7F, buffer.get(i));

		Assert.equals(0, file.readFloat(Bytes.alloc(4 * channels - 1), 10), "read into room for less than a frame");
		Assert.equals(0, file.readFloat(null, 10));

		file.clear();
	}

	public function testReadFloatGivesZeroAtTheEnd():Void
	{
		var file = VorbisFile.fromFile(PATH);
		if (file == null)
		{
			Assert.fail("could not open " + PATH);
			return;
		}

		readAllFloats(file, file.info().channels, 4096);
		Assert.equals(0, file.readFloat(Bytes.alloc(4096), 256));
		file.clear();
	}

	private static function readAllShorts(file:VorbisFile):Array<Int>
	{
		var samples = [];
		var buffer = Bytes.alloc(4096);

		while (true)
		{
			var read = file.read(buffer, 0, buffer.length, false, 2, true);
			if (read <= 0) break;

			for (i in 0...(read >> 1))
			{
				var value = buffer.get(i * 2) | (buffer.get(i * 2 + 1) << 8);
				samples.push(value >= 0x8000 ? value - 0x10000 : value);
			}
		}

		return samples;
	}

	#if target.threaded
	/**
		Streams are decoded on a thread of their own while the main thread reads others, so
		each call gives its own result, whatever another thread reads at the same time: the
		count of bytes `read()` gives, and the position `pcmTell()` gives, are those of its file.
	**/
	public function testReadsOnTwoThreadsGiveTheirOwnResults():Void
	{
		var bytes = @:privateAccess AudioBufferDecodeTest.longVorbis(100);
		var expected = decodeAll(bytes);
		var rounds = 20;
		var mismatches = [0, 0];
		var done = new sys.thread.Lock();

		sys.thread.Thread.create(function()
		{
			for (i in 0...rounds)
			{
				if (!decodeAll(bytes).equals(expected)) mismatches[1]++;
			}

			done.release();
		});

		for (i in 0...rounds)
		{
			if (!decodeAll(bytes).equals(expected)) mismatches[0]++;
		}

		done.wait();

		Assert.equals(0, mismatches[0], mismatches[0] + " of " + rounds + " decodes on the main thread differed from a decode on its own");
		Assert.equals(0, mismatches[1], mismatches[1] + " of " + rounds + " decodes on another thread differed from a decode on its own");
	}

	private static function decodeAll(bytes:Bytes):Decoded
	{
		var file = VorbisFile.fromBytes(bytes);
		var decoded = new Decoded();
		var buffer = Bytes.alloc(4096);

		while (true)
		{
			var read = file.read(buffer, 0, buffer.length, false, 2, true);
			if (read <= 0) break;

			decoded.samples.addBytes(buffer, 0, read);
			decoded.positions.push(haxe.Int64.toStr(file.pcmTell()));
		}

		file.clear();
		return decoded;
	}
	#end

	// Reads a few frames at a time, so reads end partway through the decoder's blocks
	private static function readAllFloats(file:VorbisFile, channels:Int, frames:Int):Array<Float>
	{
		var samples = [];
		var buffer = Bytes.alloc(frames * 4 * channels);

		while (true)
		{
			var read = file.readFloat(buffer, frames);
			if (read <= 0) break;

			for (i in 0...read * channels)
			{
				samples.push(buffer.getFloat(i * 4));
			}
		}

		return samples;
	}
	#end
}

#if (lime_cffi && lime_vorbis && target.threaded)
private class Decoded
{
	public var samples = new haxe.io.BytesBuffer();
	public var positions:Array<String> = [];

	private var bytes:Bytes;

	public function new() {}

	public function equals(other:Decoded):Bool
	{
		if (bytes == null) bytes = samples.getBytes();
		if (other.bytes == null) other.bytes = other.samples.getBytes();
		return bytes.compare(other.bytes) == 0 && positions.join(",") == other.positions.join(",");
	}
}
#end
