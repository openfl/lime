package media;

import haxe.io.Bytes;
import lime.media.AudioBuffer;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;
#if (lime_cffi && !macro && lime_vorbis)
import lime.media.vorbis.VorbisFile;
#end

/**
	`AudioBuffer.readSamples()` copies frames from a decoded buffer, and on
	native targets decodes streamed buffers again from any position, which
	must give the same samples as the decoded buffer.
**/
class AudioBufferReadSamplesTest extends Test
{
	private static inline var COUNT = 512;

	public function new()
	{
		super();
	}

	public function testADecodedBufferCopiesFramesWithinItsBounds():Void
	{
		// Ten stereo 16-bit frames, each byte its index
		var buffer = new AudioBuffer();
		buffer.channels = 2;
		buffer.bitsPerSample = 16;
		buffer.sampleRate = 44100;
		buffer.data = new UInt8Array(40);
		for (i in 0...40)
		{
			buffer.data[i] = i;
		}

		var output = Bytes.alloc(40);
		Assert.equals(3, buffer.readSamples(2, 3, output));
		Assert.equals("8,9,10,11,12,13,14,15,16,17,18,19", bytes(output, 0, 12));

		// At an offset, and fewer near the end
		output.fill(0, output.length, 0xFF);
		Assert.equals(2, buffer.readSamples(8, 5, output, 4));
		Assert.equals("255,255,255,255,32,33,34,35,36,37,38,39,255", bytes(output, 0, 13));

		// No more than the output holds from its offset
		var small = Bytes.alloc(10);
		Assert.equals(2, buffer.readSamples(0, 10, small, 1));
		Assert.equals("0,1,2,3,4,5,6,7", bytes(small, 1, 8));

		// Nothing to read
		Assert.equals(0, buffer.readSamples(10, 1, output));
		Assert.equals(0, buffer.readSamples(100, 1, output));
		Assert.equals(0, buffer.readSamples(-1, 1, output));
		Assert.equals(0, buffer.readSamples(0, 0, output));
		Assert.equals(0, buffer.readSamples(0, 1, null));
		Assert.equals(0, buffer.readSamples(0, 1, output, -1));
		Assert.equals(0, buffer.readSamples(0, 1, output, 40));

		// HTML5's dispose() unloads a Howl, which a buffer made here has not
		#if !(js && html5)
		buffer.dispose();
		Assert.equals(0, buffer.readSamples(0, 1, output));
		#end
	}

	public function testAnEmptyBufferHasNothingToRead():Void
	{
		Assert.equals(0, new AudioBuffer().readSamples(0, 1, Bytes.alloc(16)));
	}

	#if (lime_cffi && !macro && sys)
	public function testAStreamedWAVReadsTheSamplesOfItsDecodedBuffer():Void
	{
		assertStreamMatchesDecoded("assets/tone.wav");
	}

	public function testAStreamedVorbisFileReadsTheSamplesOfItsDecodedBuffer():Void
	{
		assertStreamMatchesDecoded("assets/tone.ogg");
	}

	public function testReadingAStreamInPiecesIsOneRead():Void
	{
		for (path in ["assets/tone.wav", "assets/tone.ogg"])
		{
			var stream = AudioBuffer.fromFileStream(path);

			if (stream == null)
			{
				cannotStream(path);
				continue;
			}

			var frameSize = Std.int(stream.channels * stream.bitsPerSample / 8);
			var whole = Bytes.alloc(3000 * frameSize);
			var read = stream.readSamples(100, 3000, whole);

			// Read again from the start, then on in pieces, each going on from the last
			var pieces = Bytes.alloc(whole.length);
			var total = 0;
			stream.readSamples(0, 10, Bytes.alloc(10 * frameSize));

			while (total < read)
			{
				var got = stream.readSamples(100 + total, 700, pieces, total * frameSize);
				if (got == 0) break;
				total += got;
			}

			Assert.isTrue(read > 0, path + " read nothing");
			Assert.equals(read, total, path);
			Assert.equals(0, whole.sub(0, read * frameSize).compare(pieces.sub(0, total * frameSize)), path + " read differently in pieces");
			stream.dispose();
		}
	}

	/**
		A streamed buffer is decoded again from any position, back as well as forward, as often as it is
		read, here at positions where a read before it decoded on to the stream's end.
	**/
	public function testAStreamedVorbisFileReadsBackAfterReadingToItsEnd():Void
	{
		var path = "assets/tone.ogg";
		var decoded = AudioBuffer.fromFile(path);
		var stream = AudioBuffer.fromFileStream(path);

		Assert.notNull(decoded, "cannot decode " + path);

		if (decoded == null || stream == null)
		{
			if (decoded != null) cannotStream(path);
			return;
		}

		var frameSize = Std.int(decoded.channels * decoded.bitsPerSample / 8);
		var wrong = [];

		// 1429 and 1335 read on to the end of the 2205 frames, and 733 and 639 go back
		for (position in [131, 1128, 432, 1429, 733, 37, 1034, 338, 1335, 639, 1636, 940])
		{
			var expected = Bytes.alloc(COUNT * frameSize);
			var actual = Bytes.alloc(COUNT * frameSize);
			var wanted = decoded.readSamples(position, COUNT, expected);
			var read = stream.readSamples(position, COUNT, actual);

			if (read != wanted || expected.compare(actual) != 0) wrong.push(position + " read " + read + " of " + wanted + " frames" + (read == wanted ? " that differ" : ""));
		}

		Assert.equals(0, wrong.length, "reading " + path + " as it streams: " + wrong.join(", "));

		decoded.dispose();
		stream.dispose();
	}

	#if target.threaded
	/**
		`readSamples` decodes a streamed buffer with a reader of the buffer's own, and only a buffer made
		with `fromVorbisFile` is to be read on the thread that uses its `VorbisFile`. Two threads each
		reading five streamed buffers of their own at once, more between them than are kept open, have to
		read what each buffer's decoded copy holds. The streams are WAV, whose reads are right on one thread.
	**/
	public function testStreamsReadOnTwoThreadsAtOnceGiveTheirOwnSamples():Void
	{
		var path = "assets/tone.wav";
		var decoded = AudioBuffer.fromFile(path);
		var perThread = 5;
		var rounds = 400;
		var streams:Array<Array<AudioBuffer>> = [for (thread in 0...2) [for (i in 0...perThread) AudioBuffer.fromFileStream(path)]];

		if (decoded == null || streams[0].indexOf(null) > -1 || streams[1].indexOf(null) > -1)
		{
			cannotStream(path);
			return;
		}

		var frameSize = Std.int(decoded.channels * decoded.bitsPerSample / 8);
		var frames = Std.int(decoded.data.byteLength / frameSize);
		var results = new sys.thread.Deque<Array<String>>();
		var ready = 0;
		var mutex = new sys.thread.Mutex();

		for (thread in 0...2)
		{
			sys.thread.Thread.create(function()
			{
				var errors = [];

				// Each waits for the other, so that their reads overlap
				mutex.acquire();
				ready++;
				mutex.release();

				while (true)
				{
					mutex.acquire();
					var both = ready >= 2;
					mutex.release();
					if (both) break;
					Sys.sleep(0.0001);
				}

				try
				{
					for (round in 0...rounds)
					{
						for (i in 0...perThread)
						{
							var position = (round * 997 + i * 131 + thread * 61) % (frames - COUNT);
							var expected = Bytes.alloc(COUNT * frameSize);
							var actual = Bytes.alloc(COUNT * frameSize);
							decoded.readSamples(position, COUNT, expected);
							var read = streams[thread][i].readSamples(position, COUNT, actual);

							if (read != COUNT || expected.compare(actual) != 0)
							{
								errors.push("thread " + thread + ", round " + round + ", stream " + i + " at " + position + " read " + read + " frames"
									+ (read == COUNT ? " that differ" : ""));
							}
						}
					}
				}
				catch (e:Dynamic)
				{
					errors.push("thread " + thread + " threw " + e);
				}

				results.add(errors);
			});
		}

		// The reads take a second or so; a thread that hasn't finished in thirty never will
		var errors = [];
		var finished = 0;
		var end = Sys.time() + 30;

		while (finished < 2 && Sys.time() < end)
		{
			var result = results.pop(false);

			if (result == null)
			{
				Sys.sleep(0.01);
				continue;
			}

			finished++;
			errors = errors.concat(result);
		}

		if (finished < 2)
		{
			errors.push((2 - finished) + " of the two threads never finished");
		}

		Assert.equals(0, errors.length, errors.length + " reads went wrong: " + errors.slice(0, 5).join("; "));

		// Reads that went wrong can leave the list of open readers holding nulls, which every later read
		// and dispose() would trip on, so it is put right for the tests after
		var readers:Array<Dynamic> = @:privateAccess AudioBuffer.__readers;
		var broken = [for (reader in readers) if (reader == null || reader.buffer == null) reader].length;
		Assert.equals(0, broken, broken + " of the " + readers.length + " open readers were left null or closed");

		if (broken > 0)
		{
			for (reader in readers)
			{
				if (reader != null && reader.buffer != null)
				{
					try
					{
						reader.close();
					}
					catch (e:Dynamic) {}
				}
			}

			@:privateAccess AudioBuffer.__readers = [];
		}

		for (own in streams)
		{
			for (stream in own)
			{
				stream.dispose();
			}
		}

		decoded.dispose();
	}
	#end

	#if lime_vorbis
	public function testAVorbisFileBufferReadsWhatLibvorbisDecodes():Void
	{
		// The two Vorbis decoders round differently, so libvorbis is compared with itself
		var expected = Bytes.alloc(0);
		var reference = VorbisFile.fromFile("assets/tone.ogg");

		if (reference == null)
		{
			Assert.fail("cannot open assets/tone.ogg");
			return;
		}

		var all = new haxe.io.BytesBuffer();
		var chunk = Bytes.alloc(4096);

		while (true)
		{
			var read = reference.read(chunk, 0, chunk.length);
			if (read <= 0) break;
			all.addBytes(chunk, 0, read);
		}

		reference.clear();
		expected = all.getBytes();

		var vorbisFile = VorbisFile.fromFile("assets/tone.ogg");
		var buffer = AudioBuffer.fromVorbisFile(vorbisFile);
		var frameSize = Std.int(buffer.channels * buffer.bitsPerSample / 8);
		var frames = Std.int(expected.length / frameSize);

		// Where a player reading the file has got to
		var playing = Bytes.alloc(1000);
		vorbisFile.read(playing, 0, playing.length);
		var playedTo = haxe.Int64.toStr(vorbisFile.pcmTell());

		for (position in positions(frames))
		{
			var output = Bytes.alloc(COUNT * frameSize);
			var read = buffer.readSamples(position, COUNT, output);
			var wanted = Std.int(Math.max(0, Math.min(COUNT, frames - position)));

			Assert.equals(wanted, read, "frames read at " + position);
			if (read > 0)
			{
				Assert.equals(0, expected.sub(position * frameSize, read * frameSize).compare(output.sub(0, read * frameSize)), "the frames at " + position + " differ");
			}
		}

		Assert.equals(playedTo, haxe.Int64.toStr(vorbisFile.pcmTell()), "reading moved the player's place in the file");

		buffer.dispose();
		vorbisFile.clear();
	}
	#end

	private static function assertStreamMatchesDecoded(path:String):Void
	{
		var decoded = AudioBuffer.fromFile(path);
		var stream = AudioBuffer.fromFileStream(path);

		Assert.notNull(decoded, "cannot decode " + path);

		if (decoded == null || stream == null)
		{
			if (decoded != null) cannotStream(path);
			return;
		}

		Assert.isNull(stream.data, path + " is not streamed");
		Assert.equals(decoded.channels, stream.channels);
		Assert.equals(decoded.bitsPerSample, stream.bitsPerSample);

		var frameSize = Std.int(decoded.channels * decoded.bitsPerSample / 8);
		var frames = Std.int(decoded.data.byteLength / frameSize);

		for (position in positions(frames))
		{
			var expected = Bytes.alloc(COUNT * frameSize);
			var actual = Bytes.alloc(COUNT * frameSize);
			var wanted = decoded.readSamples(position, COUNT, expected);
			var read = stream.readSamples(position, COUNT, actual);

			Assert.equals(Std.int(Math.max(0, Math.min(COUNT, frames - position))), wanted, path + ": frames in the decoded buffer at " + position);
			Assert.equals(wanted, read, path + ": frames read at " + position);
			if (read > 0 && read == wanted)
			{
				Assert.equals(0, expected.sub(0, read * frameSize).compare(actual.sub(0, read * frameSize)), path + ": the frames at " + position + " differ");
			}
		}

		decoded.dispose();
		stream.dispose();
	}

	private static function cannotStream(path:String, ?pos:haxe.PosInfos):Void
	{
		// A stream that failed to open was taken as a skip, so a change that broke streaming altogether passed (#2689).
		// Where its decoder is built, it fails: SDL_sound streams every format here, and libvorbis Vorbis
		var vorbis = StringTools.endsWith(path, ".ogg");
		var streamable = #if lime_sdl_sound true #elseif lime_vorbis vorbis #else false #end;

		if (streamable)
		{
			Assert.fail("Cannot stream " + path + ", though its stream decoder is built", pos);
			return;
		}

		// utest takes a warning as a failure, so the test passes, saying why
		trace("Cannot stream " + path + " here, as its stream decoder is not built, so reading it was not tested");
		Assert.pass();
	}

	private static function positions(frames:Int):Array<Int>
	{
		// Forward, back to the start, on from where a read ended, near the end and past it
		return [0, 1, 1000, 1102, 2000, 0, COUNT, frames - 10, 1102, frames, frames + 100, 3];
	}
	#end

	#if (lime_cffi && !macro && lime_sdl_sound)
	// The frame was turned into milliseconds as position * 1000 in Int, which wraps past 2,147,483 frames, 48.7 s at
	// 44.1 kHz, so the seek was refused or landed early, and reading back through the later part of a sound decoded
	// it again from its start (#2541). Neko's Int is 32-bit too, so it overflows there as well as on C++ and HashLink.
	// Read back from 59 s to 50 s, the stream seeks, and the samples are right
	public function testReadingBackPast48SecondsSeeksTheStream():Void
	{
		var rate = 44100;
		var frames = rate * 60;
		var pcm = Bytes.alloc(frames * 2);
		for (i in 0...frames)
		{
			pcm.setUInt16(i * 2, (i * 7) & 0xFFFF);
		}

		var stream = AudioBuffer.fromBytesStream(@:privateAccess AudioBufferDecodeTest.wav(pcm, rate, 1, 16));
		if (stream == null)
		{
			cannotStream("a 60 second WAV");
			return;
		}

		var output = Bytes.alloc(COUNT * 2);
		Assert.equals(COUNT, stream.readSamples(rate * 59, COUNT, output), "frames read at 59 s");

		// Taken out of the list of open readers and put back, so the read after reads with it
		var reader = @:privateAccess stream.__getReader();
		@:privateAccess stream.__putReader(reader);
		var opened:Dynamic = reader.sdlSound;
		var earlier = rate * 50;
		Assert.equals(COUNT, stream.readSamples(earlier, COUNT, output), "frames read at 50 s");
		Assert.equals(0, output.compare(pcm.sub(earlier * 2, COUNT * 2)), "the frames read at 50 s differ");
		// HashLink's == on two native handles reads through them, and the first is freed once a new one is opened
		var same = opened != null && #if hl hl.Api.comparePointer(reader.sdlSound, opened) == 0 #else reader.sdlSound == opened #end;
		Assert.isTrue(same, "reading back from 59 s to 50 s opened the stream again to decode it from its start");

		stream.dispose();
	}
	#end

	#if (lime_cffi && !macro && sys)
	// Streams stay open to be read on from, so only the ones read last do
	public function testReadingManyStreamsKeepsOnlyTheLastOnesOpen():Void
	{
		if (AudioBuffer.fromFileStream("assets/tone.wav") == null)
		{
			cannotStream("assets/tone.wav");
			return;
		}

		var readers = @:privateAccess AudioBuffer.__readers;
		var expected = Bytes.alloc(COUNT * 2);
		AudioBuffer.fromFile("assets/tone.wav").readSamples(300, COUNT, expected);

		var output = Bytes.alloc(COUNT * 2);
		var streams = [for (i in 0...12) AudioBuffer.fromFileStream(i % 2 == 0 ? "assets/tone.wav" : "assets/tone.ogg")];
		for (stream in streams) stream.readSamples(0, COUNT, output);
		Assert.isTrue(readers.length <= 8, readers.length + " streams are open");

		// One that was closed opens again
		Assert.equals(COUNT, streams[0].readSamples(300, COUNT, output));
		Assert.equals(0, output.compare(expected), "a stream read again after it was closed gave other samples");

		for (stream in streams) stream.dispose();
		var open = [for (reader in readers) if (streams.indexOf(@:privateAccess reader.buffer) > -1) reader];
		Assert.equals(0, open.length, open.length + " disposed streams are open");
	}
	#end

	#if (lime_cffi && !macro && lime_sdl_sound)
	public function testAStreamThatCannotSeekIsReadBackFromItsStart():Void
	{
		var decoded = AudioBuffer.fromFile("assets/tone.wav");
		var stream = AudioBuffer.fromFileStream("assets/tone.wav");
		if (stream == null)
		{
			cannotStream("assets/tone.wav");
			return;
		}

		@:privateAccess stream.__srcSDLSoundCanSeek = false;
		var expected = Bytes.alloc(200);
		var output = Bytes.alloc(200);

		for (position in [2000, 100, 101, 0, 1900])
		{
			Assert.equals(100, decoded.readSamples(position, 100, expected));
			Assert.equals(100, stream.readSamples(position, 100, output), "frames read at " + position);
			Assert.equals(0, output.compare(expected), "the frames read at " + position + " differ");
		}

		stream.dispose();
	}
	#end

	private static function bytes(data:Bytes, offset:Int, length:Int):String
	{
		return [for (i in offset...offset + length) data.get(i)].join(",");
	}
}
