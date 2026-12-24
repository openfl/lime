package media;

#if (lime_cffi && !macro)
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import lime.app.Future;
import lime.media.AudioBuffer;
import lime.media.AudioSource;
import lime.utils.Bytes as LimeBytes;
#end
#if (lime_cffi && !macro && sys)
import lime.system.System;
import sys.FileSystem;
import sys.io.File;
#end
import utest.Assert;
import utest.Test;

class AudioBufferTest extends Test
{
	#if (lime_cffi && !macro)
	private static inline var SAMPLE_RATE = 22050;

	// What today's native decoders give for the sound files in assets/: the format, and a CRC-32 of the
	// samples. These pin current native output for the work on releasing the collector while sound
	// decodes, so a change that is meant to change the output updates them in the same commit.
	private static var DECODED:Array<{path:String, samples:String}> = [
		{path: "assets/tone.wav", samples: "1 channels, 22050 Hz, 16-bit, 4410 bytes, crc 26551E63"},
		// Vorbis decodes in floating point, so its samples can differ in the last bit between CPU architectures:
		// only its format and length are pinned, and each way of decoding it must agree on this machine
		{path: "assets/tone.ogg", samples: "1 channels, 22050 Hz, 16-bit, 4410 bytes"}
	];
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testWAVBytesDecodeToTheirSamples():Void
	{
		var samples = tone(2205);

		assertDecodedAs(AudioBuffer.fromBytes(createWAV(samples)), samples);
	}

	public function testWAVBytesThatEndQuietlyDecodeAsWAV():Void
	{
		// Bytes carry no file extension, so unless SDL_sound is told the format, it tries its MP3 decoder
		// before its WAV decoder, and that decoder takes the quiet tail for 44.1 kHz stereo frames
		var samples = tone(2205).concat(quietTail());

		assertDecodedAs(AudioBuffer.fromBytes(createWAV(samples)), samples);
	}

	public function testWAVBytesWithAPaddedChunkDecodeAsWAV():Void
	{
		var samples = tone(2205).concat(quietTail());

		assertDecodedAs(AudioBuffer.fromBytes(createWAV(samples, true)), samples);
	}

	#if sys
	public function testWAVFileWithAPaddedChunkDecodesAsWAV():Void
	{
		var samples = tone(2205).concat(quietTail());
		var path = scratchDirectory() + "/padded.wav";
		File.saveBytes(path, createWAV(samples, true));

		assertDecodedAs(AudioBuffer.fromFile(path), samples);
		FileSystem.deleteFile(path);
	}

	public function testWAVFileWithoutAnExtensionDecodesAsWAV():Void
	{
		// With no extension to go by, the file's signature names its format
		var samples = tone(2205).concat(quietTail());
		var path = scratchDirectory() + "/quiet";
		File.saveBytes(path, createWAV(samples));

		assertDecodedAs(AudioBuffer.fromFile(path), samples);
		FileSystem.deleteFile(path);
	}
	#end

	public function testWAVFileKeepsItsDecodedSamples():Void
	{
		assertKeepsItsSamples(DECODED[0]);
	}

	public function testVorbisFileKeepsItsDecodedSamples():Void
	{
		assertKeepsItsSamples(DECODED[1]);
	}

	// Vorbis decodes were only pinned by their format and length, or checked against another decode from the same
	// build, so one that gave silence, swapped bytes or samples from elsewhere in the stream passed as long as it did
	// so each time (#2669). tone.ogg is tone.wav encoded, so each way of decoding it gives tone.wav's samples, near
	// enough for a lossy codec: each is about 34 dB from it here, where silence is 0 dB and swapped bytes or
	// misplaced samples are below that
	public function testVorbisDecodesToTheToneItWasEncodedFrom():Void
	{
		var reference = AudioBuffer.fromFile("assets/tone.wav");
		Assert.notNull(reference, "tone.wav did not decode");
		if (reference == null) return;
		var expected = reference.data.toBytes().sub(reference.data.byteOffset, reference.data.byteLength);

		var decodes = [
			"AudioBuffer.fromFile" => samplesOf(AudioBuffer.fromFile("assets/tone.ogg")),
			"AudioBuffer.fromBytes" => samplesOf(AudioBuffer.fromBytes(LimeBytes.fromFile("assets/tone.ogg")))
		];

		var stream = AudioBuffer.fromFileStream("assets/tone.ogg");
		#if (lime_sdl_sound || lime_vorbis)
		// Where a stream decoder is built, one that doesn't open is a failure, not a decode left out (#2689)
		Assert.notNull(stream, "assets/tone.ogg did not open as a stream");
		#end
		if (stream != null)
		{
			var read = Bytes.alloc(expected.length);
			var frames = stream.readSamples(0, Std.int(expected.length / 2), read);
			decodes.set("readSamples of a stream", read.sub(0, frames * 2));
			stream.dispose();
		}

		#if lime_vorbis
		var vorbisFile = lime.media.vorbis.VorbisFile.fromFile("assets/tone.ogg");
		Assert.notNull(vorbisFile, "libvorbis did not open assets/tone.ogg");
		if (vorbisFile != null)
		{
			var decoded = Bytes.alloc(expected.length);
			var total = 0;
			while (total < decoded.length)
			{
				var read = vorbisFile.read(decoded, total, decoded.length - total, false, 2, true);
				if (read <= 0) break;
				total += read;
			}
			decodes.set("libvorbis", decoded.sub(0, total));
			vorbisFile.clear();
		}
		#end

		for (name in decodes.keys())
		{
			var actual = decodes.get(name);
			var snr = signalToNoise(expected, actual);
			Assert.isTrue(snr >= 25, "tone.ogg through " + name + " was " + Math.round(snr * 10) / 10 + " dB from tone.wav, of "
				+ (actual == null ? "no" : Std.string(actual.length)) + " bytes");
		}
	}

	/** The buffer's samples, as 16-bit little-endian **/
	private static function samplesOf(buffer:AudioBuffer):Bytes
	{
		return (buffer == null || buffer.data == null) ? null : buffer.data.toBytes().sub(buffer.data.byteOffset, buffer.data.byteLength);
	}

	/** The ratio of the expected samples' power to that of their difference from the actual ones, in decibels **/
	private static function signalToNoise(expected:Bytes, actual:Bytes):Float
	{
		if (actual == null || actual.length != expected.length) return Math.NEGATIVE_INFINITY;

		var signal = 0.0;
		var noise = 0.0;
		var i = 0;

		while (i < expected.length)
		{
			var a = expected.getUInt16(i);
			var b = actual.getUInt16(i);
			if (a >= 0x8000) a -= 0x10000;
			if (b >= 0x8000) b -= 0x10000;
			signal += a * a;
			noise += (a - b) * (a - b);
			i += 2;
		}

		return noise == 0 ? Math.POSITIVE_INFINITY : 10 * Math.log(signal / noise) / Math.log(10);
	}

	public function testLoadFromFilesGivesTheSameSamplesWhileTheMainThreadCollects():Void
	{
		// AudioBuffer.loadFromFiles decodes on a worker thread, so collections here run alongside the decodes
		var futures:Array<Future<AudioBuffer>> = [];
		var expected = [];

		for (round in 0...4)
		{
			for (sound in DECODED)
			{
				futures.push(AudioBuffer.loadFromFiles([sound.path]));
				// The same file decoded on this thread, so the comparison is exact even where the pin isn't
				expected.push({path: sound.path, samples: describeSamples(AudioBuffer.fromFile(sound.path))});
			}
		}

		var deadline = haxe.Timer.stamp() + 10;
		var waiting = firstUnfinished(futures);

		while (waiting != null && haxe.Timer.stamp() < deadline)
		{
			var garbage = [for (i in 0...32) Bytes.alloc(4096)];
			forceCollection();
			// Takes in what the worker has finished, as the application's loop would
			waiting.ready(0);
			waiting = firstUnfinished(futures);
		}

		for (i in 0...futures.length)
		{
			var future = futures[i];
			Assert.isTrue(future.isComplete, expected[i].path + " did not finish decoding");
			if (future.isComplete) assertSamples(expected[i].samples, describeSamples(future.value), expected[i].path + ", load " + i);
		}
	}

	private static function assertKeepsItsSamples(sound:{path:String, samples:String}, ?pos:haxe.PosInfos):Void
	{
		var bytes = LimeBytes.fromFile(sound.path);
		Assert.notNull(bytes, sound.path + " is missing", pos);
		if (bytes == null) return;

		var fromFile = describeSamples(AudioBuffer.fromFile(sound.path));
		assertSamples(sound.samples, fromFile, sound.path + " through AudioBuffer.fromFile", pos);
		assertSamples(fromFile, describeSamples(AudioBuffer.fromBytes(bytes)), sound.path + " through AudioBuffer.fromBytes", pos);
	}

	private static function assertSamples(expected:String, actual:String, name:String, ?pos:haxe.PosInfos):Void
	{
		// A pin without a CRC is compared on its format and length alone
		var compared = (expected.indexOf(", crc ") == -1 && actual.indexOf(", crc ") > -1) ? actual.substr(0, actual.indexOf(", crc ")) : actual;
		Assert.equals(expected, compared, name + " gave " + actual + ", pinned " + expected, pos);
	}

	/** The buffer's format, and a CRC-32 of its samples **/
	private static function describeSamples(buffer:AudioBuffer):String
	{
		if (buffer == null || buffer.data == null) return "null";

		var data = buffer.data;
		var samples = data.toBytes().sub(data.byteOffset, data.byteLength);
		return buffer.channels + " channels, " + buffer.sampleRate + " Hz, " + buffer.bitsPerSample + "-bit, " + samples.length + " bytes, crc "
			+ StringTools.hex(Crc32.make(samples), 8);
	}

	private static function firstUnfinished(futures:Array<Future<AudioBuffer>>):Future<AudioBuffer>
	{
		for (future in futures)
		{
			if (!future.isComplete && !future.isError) return future;
		}

		return null;
	}

	private static function forceCollection():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}

	#if lime_sdl_sound
	public function testWAVBytesThatEndQuietlyStreamAsWAV():Void
	{
		var buffer = AudioBuffer.fromBytesStream(createWAV(tone(2205).concat(quietTail())));

		Assert.notNull(buffer);
		if (buffer == null) return;

		Assert.equals(1, buffer.channels);
		Assert.equals(SAMPLE_RATE, buffer.sampleRate);
		Assert.equals(16, buffer.bitsPerSample);
	}

	public function testBase64DecodesWithOrWithoutItsDataURI():Void
	{
		var samples = tone(2205);
		var encoded = haxe.crypto.Base64.encode(createWAV(samples));

		assertDecodedAs(AudioBuffer.fromBase64(encoded), samples);
		assertDecodedAs(AudioBuffer.fromBase64("data:audio/wav;base64," + encoded), samples);
	}

	public function testBase64ThatHoldsNoSoundGivesNoBuffer():Void
	{
		Assert.isNull(AudioBuffer.fromBase64(null));
		Assert.isNull(AudioBuffer.fromBase64(""));
		Assert.isNull(AudioBuffer.fromBase64("data:audio/wav;base64,"));
		Assert.isNull(AudioBuffer.fromBase64(haxe.crypto.Base64.encode(Bytes.ofString("Not a sound, only some text"))));
	}

	#if sys
	public function testFromFilesGivesTheFirstFileThatOpens():Void
	{
		var tone = AudioBuffer.fromFile("assets/tone.wav");
		var first = AudioBuffer.fromFiles(["assets/missing.wav", "assets/mono-OFL.txt", "assets/tone.wav", "assets/tone-stereo.ogg"]);
		Assert.notNull(first);
		if (first != null) Assert.equals(0, first.data.toBytes().compare(tone.data.toBytes()));

		Assert.isNull(AudioBuffer.fromFiles(["assets/missing.wav", "assets/mono-OFL.txt"]));
		Assert.isNull(AudioBuffer.fromFiles([]));
	}
	#end

	#if (lime_openal && sys)
	// The first play gives the buffer to OpenAL, and dispose() takes it back
	public function testDisposeDeletesTheOpenALBuffer():Void
	{
		var buffer = AudioBuffer.fromFile("assets/tone.wav");
		var source = new AudioSource(buffer);
		var made = @:privateAccess buffer.__srcBuffer;

		if (made == null)
		{
			trace("There is no audio output here, so deleting a sound's OpenAL buffer was not tested");
			Assert.pass();
			return;
		}

		Assert.isTrue(lime.media.openal.AL.isBuffer(made));
		source.dispose();
		buffer.dispose();
		Assert.isFalse(lime.media.openal.AL.isBuffer(made), "the OpenAL buffer is still there");
		Assert.isNull(buffer.data);
		Assert.equals(0.0, buffer.duration);
	}

	// OpenAL numbers its buffers from 1 again after a restart, so the number of a buffer from before it is another sound's
	public function testDisposeAfterAudioIsStartedAgainLeavesTheBuffersMadeSince():Void
	{
		var buffer = AudioBuffer.fromFile("assets/tone.wav");
		var source = new AudioSource(buffer);

		if (@:privateAccess buffer.__srcBuffer == null)
		{
			trace("There is no audio output here, so disposing a sound after a restart was not tested");
			Assert.pass();
			return;
		}

		lime.media.AudioManager.shutdown();
		lime.media.AudioManager.init();

		var made = [for (i in 0...64) lime.media.openal.AL.createBuffer()];
		buffer.dispose();
		var gone = [for (other in made) if (!lime.media.openal.AL.isBuffer(other)) other];
		Assert.equals(0, gone.length, gone.length + " buffers made since were deleted");

		lime.media.openal.AL.deleteBuffers(made);
		source.dispose();
	}
	#end

	public function testAStreamReadsOnAfterItsBufferIsDisposed():Void
	{
		var samples = tone(SAMPLE_RATE);
		var buffer = AudioBuffer.fromBytesStream(createWAV(samples));
		var source = new AudioSource(buffer);
		buffer.dispose();
		buffer = null;

		// The stream reads the file's bytes where they are, so once the buffer lets go of them they are
		// collected, and the memory goes to new bytes, unless the source keeps them
		collectAndReuse(samples.length * 2 + 44);

		var backend = @:privateAccess source.__backend;
		var read = @:privateAccess backend.readSDLSoundBuffer(samples.length * 2);
		var data = @:privateAccess backend.readBuffer;

		Assert.equals(samples.length * 2, read);
		var firstDifference = -1;

		for (i in 0...Std.int(Math.min(read, samples.length * 2) / 2))
		{
			if (((data.getUInt16(i * 2) << 16) >> 16) != samples[i])
			{
				firstDifference = i;
				break;
			}
		}

		Assert.equals(-1, firstDifference);
		source.dispose();
	}

	#if sys
	public function testAStreamNeverAsksForPartOfASampleFrame():Void
	{
		// Vorbis decodes to float and the stream is read as 16-bit, so SDL_sound converts it; a request for part of a
		// frame made the conversion fail, which ended the stream with an error. tone.ogg is mono, 2 bytes a frame.
		var buffer = AudioBuffer.fromBytesStream(File.getBytes("assets/tone.ogg"));
		Assert.notNull(buffer);
		if (buffer == null) return;

		var source = new AudioSource(buffer);
		var backend = @:privateAccess source.__backend;

		// The stream's own requests are whole frames: what's left near its end can be less than one
		Assert.equals(0, @:privateAccess backend.alignStreamRequestLength(1));
		Assert.equals(2, @:privateAccess backend.alignStreamRequestLength(3));

		// Less than a frame reads nothing, and the stream reads on afterwards
		Assert.equals(0, @:privateAccess backend.readSDLSoundBuffer(1));
		Assert.isTrue(@:privateAccess backend.readSDLSoundBuffer(4096) > 0, "the stream stopped after a request for part of a frame");

		source.dispose();
	}
	#end

	private static function collectAndReuse(length:Int):Void
	{
		var garbage = [];

		for (i in 0...4)
		{
			collect();

			for (j in 0...16)
			{
				var bytes = Bytes.alloc(length);
				bytes.fill(0, length, 0x55);
				garbage.push(bytes);
			}
		}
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
	#end

	private function assertDecodedAs(buffer:AudioBuffer, samples:Array<Int>):Void
	{
		Assert.notNull(buffer);
		if (buffer == null) return;

		Assert.equals(1, buffer.channels);
		Assert.equals(SAMPLE_RATE, buffer.sampleRate);
		Assert.equals(16, buffer.bitsPerSample);
		Assert.equals(samples.length * 2, buffer.data.length);
		if (buffer.data.length != samples.length * 2) return;

		var firstDifference = -1;

		for (i in 0...samples.length)
		{
			var value:Int = buffer.data[i * 2] | (buffer.data[i * 2 + 1] << 8);

			if (((value << 16) >> 16) != samples[i])
			{
				firstDifference = i;
				break;
			}
		}

		Assert.equals(-1, firstDifference);
	}

	#if sys
	private static function scratchDirectory():String
	{
		var directory = System.applicationStorageDirectory + "audio-test";
		if (!FileSystem.exists(directory)) FileSystem.createDirectory(directory);
		return directory;
	}
	#end

	// When padded, the format chunk has an empty extension, making it 18 bytes long, and an odd-sized
	// LIST chunk before the data is padded to an even length, as RIFF requires
	public static function createWAV(samples:Array<Int>, padded:Bool = false):Bytes
	{
		var output = new BytesOutput();
		output.writeString("RIFF");
		output.writeInt32((padded ? 52 : 36) + samples.length * 2);
		output.writeString("WAVE");
		output.writeString("fmt ");
		output.writeInt32(padded ? 18 : 16);
		output.writeUInt16(1);
		output.writeUInt16(1);
		output.writeInt32(SAMPLE_RATE);
		output.writeInt32(SAMPLE_RATE * 2);
		output.writeUInt16(2);
		output.writeUInt16(16);

		if (padded)
		{
			output.writeUInt16(0);
			output.writeString("LIST");
			output.writeInt32(5);
			output.writeString("INFOx");
			output.writeByte(0);
		}

		output.writeString("data");
		output.writeInt32(samples.length * 2);

		for (sample in samples)
		{
			output.writeInt16(sample);
		}

		return output.getBytes();
	}

	// A fade out that ends in an occasional -1, as many recordings do. As bytes, -1 then 0 is FF FF 00 00,
	// which is also the header of an MPEG-1 Layer I frame, so evenly spaced they look like MP3 frames.
	private static function quietTail():Array<Int>
	{
		return [for (i in 0...4660) i % 233 == 0 ? -1 : 0];
	}

	public static function tone(length:Int):Array<Int>
	{
		return [for (i in 0...length) Std.int(Math.sin(i * 2 * Math.PI * 440 / SAMPLE_RATE) * 16384)];
	}
	#end
}
