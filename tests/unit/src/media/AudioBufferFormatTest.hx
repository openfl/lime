package media;

import haxe.io.Bytes;
import lime.media.AudioBuffer;
import utest.Assert;
import utest.Test;

/**
	The lossless formats 8.4 decodes natively through SDL_sound, beside WAV and Ogg Vorbis: FLAC, AIFF and AU. Nothing
	decoded any of them. Each fixture holds the samples of tone.wav (fixtures/lossless_tones.py writes them, the FLAC
	in three frames, the last shorter), so each must decode to those samples exactly: from its file, from its bytes,
	which carry no name, as a stream, and from a file named without an extension, as downloaded files often are.
**/
class AudioBufferFormatTest extends Test
{
	#if (lime_cffi && !macro && sys && lime_sdl_sound)
	private static var FORMATS = ["flac", "aiff", "au"];

	private var expected:Bytes;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		var wav = AudioBuffer.fromFile("assets/tone.wav");
		expected = wav != null && wav.data != null ? wav.data.toBytes().sub(wav.data.byteOffset, wav.data.byteLength) : null;
	}

	public function testEachFormatDecodesFromItsFileToTheSamplesItHolds():Void
	{
		if (!haveExpected()) return;

		for (format in FORMATS)
		{
			check("assets/tone." + format, AudioBuffer.fromFile("assets/tone." + format));
		}
	}

	public function testEachFormatDecodesFromItsBytesToTheSamplesItHolds():Void
	{
		if (!haveExpected()) return;

		for (format in FORMATS)
		{
			var bytes = sys.io.File.getBytes("assets/tone." + format);
			check("the bytes of tone." + format, AudioBuffer.fromBytes(lime.utils.Bytes.fromBytes(bytes)));
		}
	}

	public function testEachFormatStreamsTheSamplesItHolds():Void
	{
		if (!haveExpected()) return;

		for (format in FORMATS)
		{
			var name = "streamed tone." + format;
			var buffer = AudioBuffer.fromFileStream("assets/tone." + format);
			if (!Assert.notNull(buffer, name + " could not be opened")) continue;

			Assert.equals(1, buffer.channels, name + " has the wrong number of channels");
			Assert.equals(22050, buffer.sampleRate, name + " has the wrong sample rate");

			var frames = Std.int(expected.length / 2);
			var output = Bytes.alloc(expected.length);
			var read = buffer.readSamples(0, frames, output);
			Assert.equals(frames, read, name + " gave " + read + " of its " + frames + " frames");
			Assert.equals(-1, firstDifference(expected, output, read * 2), name + " differs from tone.wav at byte " + firstDifference(expected, output, read * 2));
			buffer.dispose();
		}
	}

	// GuessExtension reads the first bytes of a file for its signature, as it does for bytes, so a file named without
	// its extension still goes to its decoder
	public function testEachFormatDecodesFromAFileWithoutAnExtension():Void
	{
		if (!haveExpected()) return;

		for (format in FORMATS)
		{
			var path = haxe.io.Path.join([temporaryFolder(), "lime-tone-" + format + "-" + Std.random(1000000)]);
			sys.io.File.saveBytes(path, sys.io.File.getBytes("assets/tone." + format));
			check("tone." + format + " named without its extension", AudioBuffer.fromFile(path));
			sys.FileSystem.deleteFile(path);
		}
	}

	private function check(name:String, buffer:AudioBuffer):Void
	{
		if (!Assert.notNull(buffer, name + " did not decode")) return;

		Assert.equals(1, buffer.channels, name + " has the wrong number of channels");
		Assert.equals(16, buffer.bitsPerSample, name + " has the wrong sample size");
		Assert.equals(22050, buffer.sampleRate, name + " has the wrong sample rate");

		var data = buffer.data != null ? buffer.data.toBytes().sub(buffer.data.byteOffset, buffer.data.byteLength) : null;
		if (!Assert.notNull(data, name + " has no samples")) return;

		Assert.equals(expected.length, data.length, name + " has " + data.length + " bytes of samples, where tone.wav has " + expected.length);
		var at = firstDifference(expected, data, Std.int(Math.min(expected.length, data.length)));
		Assert.equals(-1, at, name + " differs from tone.wav at byte " + at);
		buffer.dispose();
	}

	private function haveExpected():Bool
	{
		return Assert.notNull(expected, "tone.wav, which holds the samples to compare, did not decode");
	}

	private static function firstDifference(a:Bytes, b:Bytes, length:Int):Int
	{
		for (i in 0...length)
		{
			if (a.get(i) != b.get(i)) return i;
		}
		return -1;
	}

	private static function temporaryFolder():String
	{
		var folder = Sys.getEnv("TEMP");
		if (folder == null || folder == "") folder = Sys.getEnv("TMPDIR");
		if (folder == null || folder == "") folder = "/tmp";
		return folder;
	}
	#else
	public function new()
	{
		super();
	}

	public function testOtherFormatsAreDecodedOnlyThroughSDLSound():Void
	{
		Assert.pass();
	}
	#end
}
