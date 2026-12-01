package media;

#if (lime_cffi && !macro && sys)
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.BytesOutput;
import lime.media.AudioBuffer;
import sys.io.File;
#end
#if ((cpp || hl) && lime_cffi && !macro)
import system.CollectorWait;
#end
import utest.Assert;
import utest.Test;

/**
	Whole sounds decoded through SDL_sound, which Lime tries first.

	The decoder sizes its output from the sound's duration, which SDL_sound gives in whole milliseconds,
	so a sound that isn't a whole number of milliseconds long makes it grow and trim the output. The
	samples have to come out exactly as they went in, whatever the length, rate, channels and sample
	size.

	A long decode on a worker thread shouldn't hold up collections on the main thread either. Lime
	has no Vorbis encoder, so the long sound is made from `assets/tone.ogg`, its audio page repeated
	with its page number and granule position moved on each time.
**/
class AudioBufferDecodeTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	public function testWAVsOfEveryLengthDecodeToExactlyTheirSamples():Void
	{
		// Lengths of a whole millisecond, a frame either side of one, and of less than a millisecond. SDL_sound
		// is asked for 16-bit samples, so 8-bit ones come out as 16-bit, through SDL's float conversion: the
		// unsigned byte less 128, times 256, with SDL's x86 converters, and times 32767 / 128, cut toward zero,
		// with its NEON ones on ARM. Either is the same sound; each must be exactly one of them.
		var failures = [];

		for (format in [[22050, 1, 16], [44100, 2, 16], [48000, 2, 16], [44100, 1, 8], [11025, 2, 8], [8000, 1, 16]])
		{
			var rate = format[0];
			var frames = [1, 3, Std.int(rate / 10), Std.int(rate / 10) + 1, Std.int(rate / 10) - 1, rate * 3 + 17, rate + rate - 1];

			for (count in frames)
			{
				var pcm = samples(count, format[1], format[2]);
				var buffer = AudioBuffer.fromBytes(wav(pcm, rate, format[1], format[2]));
				var name = rate + " Hz, " + format[1] + " channels, " + format[2] + "-bit, " + count + " frames";

				if (buffer == null || buffer.data == null)
				{
					failures.push(name + " did not decode");
					continue;
				}

				var data = buffer.data.toBytes().sub(buffer.data.byteOffset, buffer.data.byteLength);
				var neon = format[2] == 8 ? widen(pcm, true) : null;
				if (format[2] == 8) pcm = widen(pcm, false);

				if (buffer.sampleRate != rate || buffer.channels != format[1] || buffer.bitsPerSample != 16)
				{
					failures.push(name + " decoded as " + buffer.sampleRate + " Hz, " + buffer.channels + " channels, " + buffer.bitsPerSample + "-bit");
				}
				else if (data.length != pcm.length)
				{
					failures.push(name + " decoded to " + data.length + " bytes of " + pcm.length);
				}
				else if (data.compare(pcm) != 0 && (neon == null || data.compare(neon) != 0))
				{
					failures.push(name + " decoded to other samples");
				}
			}
		}

		Assert.equals(0, failures.length, failures.join("; "));
	}

	#if (cpp || hl)
	public function testALongVorbisStreamDecodesToItsWholeLength():Void
	{
		var buffer = AudioBuffer.fromBytes(longVorbis(600));

		Assert.notNull(buffer);
		if (buffer == null) return;

		// tone.ogg is 2205 frames a page. Vorbis decodes in floating point, so only the format and length are pinned
		Assert.equals("1 channels, 22050 Hz, 16-bit, 2646000 bytes",
			buffer.channels + " channels, " + buffer.sampleRate + " Hz, " + buffer.bitsPerSample + "-bit, " + buffer.data.byteLength + " bytes");
	}

	public function testALongVorbisStreamDecodesTheSameEachTime():Void
	{
		var bytes = longVorbis(100);
		Assert.equals(describe(AudioBuffer.fromBytes(bytes)), describe(AudioBuffer.fromBytes(bytes)));
	}

	public function testTheCollectorRunsWhileAWorkerDecodesASound():Void
	{
		var bytes = longVorbis(4800);
		var buffer:AudioBuffer = null;
		var result = CollectorWait.collectDuring(function()
		{
			buffer = AudioBuffer.fromBytes(bytes);
		});

		Assert.isFalse(result.waited, "Decoding Vorbis on a worker: " + result);
		Assert.notNull(buffer);
	}

	#if lime_sdl_sound
	public function testTheCollectorRunsWhileAStreamReadsAhead():Void
	{
		// A stream's refill reads what it asks for in one decode. The feeding thread asks for about a second
		// at a time; this asks for the whole sound, so that the decode outlasts a collection by far.
		var source = new lime.media.AudioSource(AudioBuffer.fromBytesStream(longVorbis(4800)));
		var backend = @:privateAccess source.__backend;
		var read = 0;
		// Its buffer made beforehand, so the worker is in the decode when the collection starts
		@:privateAccess backend.ensureReadBuffer(4800 * 2205 * 2);
		var result = CollectorWait.collectDuring(function()
		{
			read = @:privateAccess backend.readSDLSoundBuffer(4800 * 2205 * 2);
		});

		Assert.isFalse(result.waited, "Reading a stream ahead on a worker: " + result);
		Assert.isTrue(read > 0, "the stream read " + read + " bytes");
		source.dispose();
	}

	public function testAStreamReadsTheSameSamplesAsTheWholeSound():Void
	{
		// However each refill is decoded, a stream read in pieces gives what decoding the sound whole does
		var bytes = longVorbis(50);
		var whole = AudioBuffer.fromBytes(bytes);
		var source = new lime.media.AudioSource(AudioBuffer.fromBytesStream(bytes));
		var backend = @:privateAccess source.__backend;
		var out = new BytesOutput();

		while (true)
		{
			var read = @:privateAccess backend.readSDLSoundBuffer(48000);
			if (read <= 0) break;
			var data:Bytes = @:privateAccess backend.readBuffer;
			out.writeFullBytes(data, 0, read);
		}

		source.dispose();
		var streamed = out.getBytes();
		Assert.equals(describe(whole), streamed.length + " bytes, crc " + StringTools.hex(Crc32.make(streamed), 8));
	}
	#end
	#end

	// Helpers

	private static function describe(buffer:AudioBuffer):String
	{
		if (buffer == null || buffer.data == null) return "null";

		var data = buffer.data.toBytes().sub(buffer.data.byteOffset, buffer.data.byteLength);
		return data.length + " bytes, crc " + StringTools.hex(Crc32.make(data), 8);
	}

	/** 8-bit samples as SDL gives them as 16-bit, by its x86 converters or by its NEON ones **/
	private static function widen(pcm:Bytes, neon:Bool):Bytes
	{
		var wide = Bytes.alloc(pcm.length * 2);
		for (i in 0...pcm.length)
		{
			var centered = pcm.get(i) - 128;
			// Exact in a 32-bit float, and Std.int cuts toward zero as NEON's conversion does
			var sample = neon ? Std.int(centered / 128 * 32767) : centered * 256;
			wide.set(i * 2, sample & 0xFF);
			wide.set(i * 2 + 1, (sample >> 8) & 0xFF);
		}
		return wide;
	}

	// SDL_sound limits each 24-bit read to a count of samples, not frames, so near the end of a stereo file a read
	// could stop half way through a frame, which SDL refused, failing the decode, and the fallback decoder then
	// gave the 24-bit data as it was, which no OpenAL format plays (#2532). Whatever the length, a 24-bit WAV
	// comes out as 16-bit samples, every frame of it
	public function test24BitWAVsOfEveryLengthDecodeTo16Bit():Void
	{
		var failures = [];

		for (channels in [1, 2])
		{
			for (count in 1000...1100)
			{
				var pcm = Bytes.alloc(count * channels * 3);
				for (i in 0...count * channels)
				{
					var sample = Std.int(Math.sin(i * 2 * Math.PI * 440 / 44100) * 0x3FFFFF);
					pcm.set(i * 3, sample & 0xFF);
					pcm.set(i * 3 + 1, (sample >> 8) & 0xFF);
					pcm.set(i * 3 + 2, (sample >> 16) & 0xFF);
				}

				var buffer = AudioBuffer.fromBytes(wav(pcm, 44100, channels, 24));
				var name = channels + " channels, " + count + " frames";

				if (buffer == null || buffer.data == null)
				{
					failures.push(name + " did not decode");
				}
				else if (buffer.bitsPerSample != 16)
				{
					failures.push(name + " decoded as " + buffer.bitsPerSample + "-bit");
				}
				else if (buffer.data.byteLength != count * channels * 2)
				{
					failures.push(name + " decoded to " + buffer.data.byteLength + " bytes of " + (count * channels * 2));
				}
				else
				{
					// Each sample is the top 16 bits of its 24-bit one, give or take one for SDL's conversion, so a
					// fallback that takes the low bits or gives zeros fails too
					var data = buffer.data;
					for (i in 0...count * channels)
					{
						var expected = Std.int(Math.sin(i * 2 * Math.PI * 440 / 44100) * 0x3FFFFF) >> 8;
						// An Int, as UInt8Array gives UInts, and a UInt one below the expected sample, as arm64's
						// conversion gives, wrapped round to some four billion
						var value:Int = data[i * 2] | (data[i * 2 + 1] << 8);
						if (value >= 0x8000) value -= 0x10000;

						if (Math.abs(value - expected) > 1)
						{
							failures.push(name + ": sample " + i + " is " + value + ", not " + expected);
							break;
						}
					}
				}
			}
		}

		Assert.equals(0, failures.length, failures.length + " failed: " + failures.slice(0, 8).join("; "));
	}

	// The fallback decoder, which sees whatever SDL_sound can't decode, copied the RIFF header before looking at the
	// length, read a whole fmt chunk where only 8 bytes were left, and sized the data chunk from its header before
	// comparing it with what was left (#2535). Damaged WAVs fail to decode, and nothing is read or kept past them.
	// Each is decoded in a copy of the application, so one that crashes or hangs fails its test alone.
	//
	// Not on HashLink on Windows: a copy started from the tests has no console window there, and HashLink then
	// reports a fatal error in a modal dialog, which waits on the desktop for someone to close it. Not on Android or
	// iOS, where an application can't start a process of itself.
	#if !((hl && windows) || mobile)
	public function testAnEmptySoundFailsToDecode():Void
	{
		// Empty bytes reach the copy as a null pointer where hxcpp gives one, which is the case that fails today.
		// The 4 bytes RIFF are read past their end, which a test can't see without a memory checker, so that case
		// is coverage for when the decoder is changed
		assertFails("empty", "empty bytes");
		assertFails("riff", "the 4 bytes RIFF");
	}

	public function testAWAVThatEndsInItsFormatChunkFailsToDecode():Void
	{
		// The fmt chunk is read past the end of a file cut off at 24 bytes, and 12 and 20 fail before it is, so
		// these can only see a crash, not the over-read itself: coverage for when the decoder is changed
		for (length in [12, 20, 24])
		{
			assertFails("cut" + length, "a WAV cut off after " + length + " bytes, before its fmt chunk ends");
		}
	}

	public function testAWAVWhoseDataChunkIsLongerThanTheFileIsNotReadPastItsEnd():Void
	{
		// 400 bytes of samples, the chunk said to be 2 GB. Its byte rate is 0, which SDL_sound refuses, so it reaches
		// the fallback decoder, which made the buffer as big as the chunk said before comparing it with the file
		var result = decodeInChild("long");
		var parts = result.split(" peak ");
		var decoded = parts[0];
		Assert.isTrue(decoded == "null" || decoded == "400" || (Std.parseInt(decoded) != null && Std.parseInt(decoded) < 400),
			"a data chunk said to be 2 GB, in a file with 400 bytes of samples, gave " + result);

		// Where the copy can say how much memory it took, a 2 GB buffer shows, whatever the result
		if (parts.length > 1)
		{
			var peak = Std.parseFloat(parts[1]);
			Assert.isTrue(peak < 512 * 1024 * 1024, "decoding a data chunk said to be 2 GB took " + Math.round(peak / 1048576) + " MB");
		}
	}

	// SDL_sound decodes a WAV whose header claims a 2 GB data chunk, reading what is there, but Lime made its buffer
	// for the duration the header gives, close to 2 GB, before decoding: on HashLink that ends the program (#2716)
	public function testAWAVWhoseHeaderClaimsHoursIsNotGivenABufferForThem():Void
	{
		var result = decodeInChild("long-sdl");
		var parts = result.split(" peak ");
		Assert.isTrue(parts[0] == "null" || Std.parseInt(parts[0]) != null, "a WAV whose header claims a 2 GB data chunk gave " + result);

		if (parts.length > 1)
		{
			var peak = Std.parseFloat(parts[1]);
			Assert.isTrue(peak < 512 * 1024 * 1024, "decoding a WAV whose header claims a 2 GB data chunk took " + Math.round(peak / 1048576) + " MB");
		}
		else
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("The copy can't say how much memory it took here, so only that it answered was checked");
		}
	}

	// From a file, each chunk was skipped with a 32-bit fseek offset where long is 32 bits, so a chunk size of
	// 0xFFFFFFF8 brought it back to the same chunk, and fromFile() never returned (#2535)
	public function testAWAVWhoseChunkSizeWrapsTheOffsetFailsToDecode():Void
	{
		assertFails("wrap", "fromFile() of a WAV whose chunk size wraps the file offset");

		// A copy that hangs, as this one did, is ended before it can delete its file
		if (sys.FileSystem.exists(WRAP_PATH)) sys.FileSystem.deleteFile(WRAP_PATH);
	}
	#end

	#if lime_sdl_sound
	// SDL_sound's ModPlug decoder refuses a sample it isn't given a module extension for, and from bytes Lime only
	// had the formats that start with a signature, which no module is, so a module decoded by path and not from the
	// same bytes, and loadFromFile(), which reads the bytes first, failed (#2557)
	public function testATrackerModuleDecodesFromBytesAsFromAPath():Void
	{
		var bytes = module();
		var path = "AudioBufferDecodeTest.mod";
		File.saveBytes(path, bytes);
		var fromPath = AudioBuffer.fromFile(path);
		sys.FileSystem.deleteFile(path);

		Assert.notNull(fromPath, "the module did not decode by path");
		if (fromPath == null || fromPath.data == null) return;

		var fromBytes = AudioBuffer.fromBytes(bytes);
		Assert.notNull(fromBytes, "the module decoded by path did not decode from its bytes");
		if (fromBytes != null && fromBytes.data != null)
		{
			Assert.equals(fromPath.data.byteLength, fromBytes.data.byteLength, "the module's samples from bytes and by path");
		}

		var stream = AudioBuffer.fromBytesStream(bytes);
		Assert.notNull(stream, "the module decoded by path did not open as a stream from its bytes");
		if (stream != null) stream.dispose();
	}

	/** The tracker test's file, left behind where the test timed out before it was deleted **/
	public function teardown():Void
	{
		if (sys.FileSystem.exists("AudioBufferDecodeTest-load.mod")) sys.FileSystem.deleteFile("AudioBufferDecodeTest-load.mod");
	}

	// loadFromFile() reads the file as bytes and decodes those, so a module failed to load with an empty error where
	// fromFile() of the same path decoded it (#2557)
	@:timeout(10000)
	public function testATrackerModuleLoadsFromItsFile(async:utest.Async):Void
	{
		var path = "AudioBufferDecodeTest-load.mod";
		File.saveBytes(path, module());

		AudioBuffer.loadFromFile(path).onComplete(function(buffer)
		{
			Assert.isTrue(buffer != null && buffer.data != null && buffer.data.byteLength > 0, "the module loaded as " + buffer);
			sys.FileSystem.deleteFile(path);
			async.done();
		}).onError(function(error)
		{
			Assert.fail("the module failed to load from " + path + ": \"" + error + "\"");
			sys.FileSystem.deleteFile(path);
			async.done();
		});
	}

	/**
		A 4-channel ProTracker module ("M.K." at 1080): one pattern of 64 rows, whose first plays its one sample, a
		square wave, at C-2 on the first channel
	**/
	private static function module():Bytes
	{
		var sampleLength = 1024;
		var bytes = Bytes.alloc(1084 + 1024 + sampleLength);
		bytes.blit(0, Bytes.ofString("lime test module"), 0, 16);

		// The first sample's header, after its 22-byte name: length in words, finetune, volume, repeat start and length
		var header = 20;
		bytes.set(header + 22, (sampleLength >> 1) >> 8);
		bytes.set(header + 23, (sampleLength >> 1) & 0xFF);
		bytes.set(header + 25, 64);
		bytes.set(header + 29, 1);

		// One pattern in the order, and the restart position ProTracker writes
		bytes.set(950, 1);
		bytes.set(951, 127);
		bytes.blit(1080, Bytes.ofString("M.K."), 0, 4);

		// Row 0, channel 0: sample 1 at period 428
		bytes.set(1084, 0x01);
		bytes.set(1085, 0xAC);
		bytes.set(1086, 0x10);

		for (i in 0...sampleLength)
		{
			bytes.set(1084 + 1024 + i, (i >> 4) & 1 == 0 ? 0x60 : 0xA0);
		}

		return bytes;
	}
	#end

	// Sound_NewSample() returns before it owns the stream when SDL_sound isn't started, and CreateSample() didn't
	// close it, so before an application is made (or where Sound_Init failed) every decode by path left its file
	// open, which on Windows also stops it being deleted, while the fallback decoder hid it by succeeding (#2546)
	public function testDecodingAFileBeforeSDLSoundStartsLeavesItClosed():Void
	{
		// Where a copy of the application can be started, to decode before it starts SDL_sound
		#if !mobile
		var result = runChildProcess(CHILD_BEFORE_APPLICATION, "file");
		Assert.equals("400, deleted", result, "a WAV decoded by path before the application started SDL_sound gave " + result);
		#end

		// The same here, where SDL_sound is started, which leaves the file to be deleted
		var path = "AudioBufferDecodeTest-after.wav";
		File.saveBytes(path, wav(samples(100, 2, 16), 22050, 2, 16));
		var buffer = AudioBuffer.fromFile(path);
		Assert.notNull(buffer, "the WAV did not decode by path in the application");
		try
		{
			sys.FileSystem.deleteFile(path);
			Assert.pass();
		}
		catch (e:Dynamic)
		{
			Assert.fail("a WAV decoded by path in the application was kept open too: " + e);
		}

		if (sys.FileSystem.exists("AudioBufferDecodeTest-before.wav")) sys.FileSystem.deleteFile("AudioBufferDecodeTest-before.wav");
	}

	private static inline var CHILD_BEFORE_APPLICATION = "LIME_TEST_DECODE_BEFORE_APPLICATION";

	/** Whether this is a copy of the application started to decode before the application is made **/
	public static function isChildBeforeApplication():Bool
	{
		var mode = Sys.getEnv(CHILD_BEFORE_APPLICATION);
		return mode != null && mode != "";
	}

	/** In the copy, before the application exists: decodes a WAV by path, then deletes the file **/
	public static function runChildBeforeApplication():Void
	{
		var path = "AudioBufferDecodeTest-before.wav";
		File.saveBytes(path, wav(samples(100, 2, 16), 22050, 2, 16));
		var before = openFiles();
		var buffer = AudioBuffer.fromFile(path);
		var after = openFiles();

		var deleted = "deleted";
		try
		{
			sys.FileSystem.deleteFile(path);
		}
		catch (e:Dynamic)
		{
			deleted = "kept open: " + e;
		}

		var stdout = Sys.stdout();
		stdout.writeString("decoded " + (buffer == null || buffer.data == null ? "null" : Std.string(buffer.data.byteLength)) + ", " + deleted + (after > before ? ", " + (after - before) + " more open" : "") + "\n");
		stdout.flush();
	}

	/**
		How many files this process has open, where the system lists them (/proc/self/fd on Linux), or 0. On Linux and
		macOS an open file can be deleted, so the count is what shows a file left open there
	**/
	private static function openFiles():Int
	{
		return sys.FileSystem.exists("/proc/self/fd") ? sys.FileSystem.readDirectory("/proc/self/fd").length : 0;
	}

	private static function assertFails(mode:String, what:String, ?pos:haxe.PosInfos):Void
	{
		var result = decodeInChild(mode);
		Assert.equals("null", result, what + " gave " + result + ", where it should fail to decode", pos);
	}

	private static inline var CHILD = "LIME_TEST_DECODE";

	/** Whether this is a copy of the application started to decode one damaged sound **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode != null && mode != "";
	}

	/** In the copy: decodes the sound named by the environment and writes "decoded " and the data's length, or null **/
	public static function runChild():Void
	{
		var mode = Sys.getEnv(CHILD);
		var buffer:AudioBuffer = null;

		if (mode == "wrap")
		{
			var output = new BytesOutput();
			output.writeString("RIFF");
			output.writeInt32(36);
			output.writeString("WAVE");
			output.writeString("JUNK");
			output.writeInt32(0xFFFFFFF8);
			// Zeros, not a fmt chunk: SDL_sound walks them as empty chunks to the end and fails, and the fallback
			// reads its 24 bytes of format at 12, as it must to reach the seek past the chunk
			for (i in 0...16) output.writeByte(0);
			File.saveBytes(WRAP_PATH, output.getBytes());
			buffer = AudioBuffer.fromFile(WRAP_PATH);
			sys.FileSystem.deleteFile(WRAP_PATH);
		}
		else
		{
			var bytes:Bytes = switch (mode)
			{
				case "empty": Bytes.alloc(0);
				case "riff": Bytes.ofString("RIFF");
				case "long":
					var whole = wav(samples(100, 2, 16), 22050, 2, 16);
					// The byte rate, at 28, which SDL_sound refuses at 0, and the data chunk's size, at 40
					whole.setInt32(28, 0);
					whole.setInt32(40, 0x7FFFFFF0);
					whole;
				case "long-sdl":
					// The same with its byte rate, so SDL_sound decodes it
					var whole = wav(samples(100, 2, 16), 22050, 2, 16);
					whole.setInt32(40, 0x7FFFFFF0);
					whole;
				default:
					wav(samples(100, 2, 16), 22050, 2, 16).sub(0, Std.parseInt(mode.substr(3)));
			};
			buffer = AudioBuffer.fromBytes(bytes);
		}

		var stdout = Sys.stdout();
		var peak = StringTools.startsWith(Sys.getEnv(CHILD), "long") ? peakMemory() : "";
		stdout.writeString("decoded " + (buffer == null || buffer.data == null ? "null" : Std.string(buffer.data.byteLength)) + peak + "\n");
		stdout.flush();
	}

	private static inline var WRAP_PATH = "AudioBufferDecodeTest-wrap.wav";

	/** " peak " and the most memory this process has committed, on Windows, read through PowerShell; elsewhere nothing **/
	private static function peakMemory():String
	{
		if (Sys.systemName() != "Windows") return "";

		var process = new sys.io.Process("powershell", [
			"-NoProfile",
			"-NonInteractive",
			"-Command",
			"(Get-Process -Id (Get-CimInstance Win32_Process -Filter \"ProcessId=$PID\").ParentProcessId).PeakPagedMemorySize64"
		]);
		var output = StringTools.trim(process.stdout.readAll().toString());
		process.exitCode();
		process.close();
		return Std.parseFloat(output) > 0 ? " peak " + output : "";
	}

	/** What a copy of the application decoded for `mode`, or how it ended if it never said **/
	private static function decodeInChild(mode:String):String
	{
		return runChildProcess(CHILD, mode);
	}

	/**
		What a copy of the application started with `variable` set to `mode` said on the line starting with `prefix`,
		or how it ended if it never said, given ten seconds
	**/
	@:allow(media.AudioManagerTest)
	@:allow(media.VideoTextureOpenGLTest)
	private static function runChildProcess(variable:String, mode:String, prefix:String = "decoded "):String
	{
		Sys.putEnv(variable, mode);
		// Not programPath(), the replacement Haxe suggests: on HashLink that is the bytecode, hlboot.dat, not the program
		var process = new sys.io.Process(Sys.executablePath(), []);
		Sys.putEnv(variable, "");

		// Read on a thread, as only some targets can ask whether a process has ended without waiting
		var finished = new sys.thread.Deque<String>();
		sys.thread.Thread.create(function()
		{
			var output = "";
			try
			{
				output = process.stdout.readAll().toString();
			}
			catch (_:Dynamic) {}
			finished.add(output);
		});

		var output:String = null;
		// Room to start a whole copy of the application, OpenAL included, on a loaded runner
		var end = haxe.Timer.stamp() + 20;
		while ((output = finished.pop(false)) == null && haxe.Timer.stamp() < end)
		{
			Sys.sleep(0.05);
		}

		if (output == null)
		{
			process.kill();
			finished.pop(true);
			process.close();
			return "no answer in 20 s";
		}

		var code = process.exitCode();
		process.close();

		for (line in output.split("\n"))
		{
			line = StringTools.trim(line);
			if (StringTools.startsWith(line, prefix)) return line.substr(prefix.length);
		}

		return "no answer, exit code " + code;
	}

	/** Interleaved samples from a pair of tones, a different one on each channel **/
	private static function samples(frames:Int, channels:Int, bits:Int):Bytes
	{
		var bytes = Bytes.alloc(frames * channels * (bits >> 3));
		var position = 0;

		for (i in 0...frames)
		{
			for (channel in 0...channels)
			{
				var value = Math.sin(i * 2 * Math.PI * (440 + channel * 110) / 22050) * 0.6 + ((i * 7 + channel) % 13 - 6) / 100;

				if (bits == 8)
				{
					bytes.set(position++, Std.int(128 + value * 127));
				}
				else
				{
					var sample = Std.int(value * 32767);
					bytes.set(position++, sample & 0xFF);
					bytes.set(position++, (sample >> 8) & 0xFF);
				}
			}
		}

		return bytes;
	}

	private static function wav(pcm:Bytes, rate:Int, channels:Int, bits:Int):Bytes
	{
		var output = new BytesOutput();
		output.writeString("RIFF");
		output.writeInt32(36 + pcm.length + (pcm.length & 1));
		output.writeString("WAVE");
		output.writeString("fmt ");
		output.writeInt32(16);
		output.writeUInt16(1);
		output.writeUInt16(channels);
		output.writeInt32(rate);
		output.writeInt32(rate * channels * (bits >> 3));
		output.writeUInt16(channels * (bits >> 3));
		output.writeUInt16(bits);
		output.writeString("data");
		output.writeInt32(pcm.length);
		output.write(pcm);
		if (pcm.length & 1 == 1) output.writeByte(0);
		return output.getBytes();
	}

	/**
		tone.ogg as one logical stream of `repeats` audio pages. Its first page holds the identification
		header, its second the comment and setup headers, and its third all of its audio, 2205 frames.
	**/
	/**
		tone.ogg's audio page repeated `repeats` times, 2205 frames each. A last page given `frames` ends the
		stream there, as its granule position trims what decodes, so a stream can be any length up to that.
	**/
	private static function longVorbis(repeats:Int, frames:Int = -1, ?ends:Array<Int>):Bytes
	{
		var source = File.getBytes("assets/tone.ogg");
		var pages = [];
		var position = 0;

		while (position < source.length)
		{
			var segments = source.get(position + 26);
			var length = 27 + segments;
			for (i in 0...segments)
			{
				length += source.get(position + 27 + i);
			}
			pages.push(source.sub(position, length));
			position += length;
		}

		var out = new BytesBuffer();
		out.add(pages[0]);
		out.add(pages[1]);

		for (i in 0...repeats)
		{
			var page = pages[2].sub(0, pages[2].length);
			// Continued from nothing, and the last of the stream only at the end
			page.set(5, i == repeats - 1 ? 4 : 0);
			var end = (ends != null && i < ends.length) ? ends[i] : 2205 * (i + 1);
			var granule = haxe.Int64.ofInt(i == repeats - 1 && frames > 0 ? frames : end);
			page.setInt32(6, granule.low);
			page.setInt32(10, granule.high);
			page.setInt32(18, 2 + i);
			page.setInt32(22, 0);
			page.setInt32(22, oggCRC(page));
			out.add(page);
		}

		return out.getBytes();
	}

	#if lime_vorbis
	/**
		tone.ogg's audio page repeated until the stream is `frames` long, each page given the position where its
		audio really ends, as libvorbis decodes it. Each decodes to more than tone.ogg's 2205, which its own granule
		position trims, so in `longVorbis` the positions libvorbis reports don't match what it decodes, and a
		stream read by its position, as a looping one is, goes wrong where a real file doesn't.
	**/
	private static function exactVorbis(frames:Int):Bytes
	{
		var ends:Array<Int> = [];
		var buffer = Bytes.alloc(4096);

		while (ends.length == 0 || ends[ends.length - 1] < frames)
		{
			// A last page ending far past its audio isn't trimmed, so all of it decodes
			var pages = ends.length + 1;
			var probe = lime.media.vorbis.VorbisFile.fromBytes(longVorbis(pages, 1 << 30, ends));
			var bytes = 0, read = 0;
			while ((read = probe.read(buffer, 0, buffer.length)) > 0) bytes += read;
			probe.clear();

			// tone.ogg is mono, 16-bit
			ends.push(Std.int(bytes / 2));
		}

		return longVorbis(ends.length, frames, ends);
	}
	#end

	private static var crcTable:Array<Int>;

	/** Ogg's CRC-32: polynomial 0x04C11DB7, not reflected, starting from zero **/
	private static function oggCRC(bytes:Bytes):Int
	{
		if (crcTable == null)
		{
			crcTable = [];
			for (i in 0...256)
			{
				var r = i << 24;
				for (j in 0...8)
				{
					r = (r & 0x80000000) != 0 ? ((r << 1) ^ 0x04C11DB7) : (r << 1);
				}
				crcTable.push(r);
			}
		}

		var crc = 0;
		for (i in 0...bytes.length)
		{
			crc = (crc << 8) ^ crcTable[((crc >>> 24) ^ bytes.get(i)) & 0xFF];
		}
		return crc;
	}
	#end
}
