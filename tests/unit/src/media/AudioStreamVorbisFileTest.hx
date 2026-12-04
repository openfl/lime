package media;

#if (lime_cffi && !macro && lime_vorbis && lime_audio_test_hooks && sys)
import haxe.Timer;
import haxe.io.Bytes;
import lime.media.AudioBuffer;
import lime.media.AudioSource;
import lime.media.openal.ALC;
import lime.media.vorbis.VorbisFile;
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Sources playing one buffer made with `AudioBuffer.fromVorbisFile`, as OpenFL's music is. Each source
	plays the sound from a time of its own, so each must decode it from there, whatever the others do and
	on whichever thread their streams are fed.

	Two sources play the buffer at once while one of them is sought again and again on the main thread. What
	each queues, read through the hook `lime_audio_test_hooks` adds, must be the sound decoded on its own
	from where that source is: the one never sought plays on from its start, and the other from each time it
	was sought to.
**/
class AudioStreamVorbisFileTest extends Test
{
	#if (lime_cffi && !macro && lime_vorbis && lime_audio_test_hooks && sys)
	// tone.ogg's page repeated, about ten seconds
	private static inline var PAGES = 100;

	private var mutex:Mutex;
	private var queued:Array<QueuedBuffer>;
	private var watched:Array<AudioSource>;
	// The time the source last played or sought was asked to play from, set on the main thread, where that
	// empties its queue and fills it again
	private var askedTime:Int;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && lime_vorbis && lime_audio_test_hooks && sys)
	public function setup():Void
	{
		mutex = new Mutex();
		queued = [];
		watched = [];

		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestQueue = function(source:AudioSource, bytes:Bytes, time:Float, emptied:Bool)
		{
			mutex.acquire();
			var index = watched.indexOf(source);
			if (index >= 0) queued.push(new QueuedBuffer(index, askedTime, emptied, bytes));
			mutex.release();
		};
	}

	public function teardown():Void
	{
		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestQueue = null;
	}

	// A refill reads a Vorbis stream's position from pcmTell(), in frames, and compares it with the length in
	// bytes, so a pass whose last read fills its buffer exactly never reaches the end: the next refill reads
	// nothing, skips a buffer and resets the stream without counting the loop, which uses up one of the
	// loops for good, and queues a buffer it didn't fill (#2533). This stream's 48000 frames are 96000 bytes,
	// two stream buffers, so each pass ends on a full read. It must queue every pass and complete once
	@:timeout(30000)
	public function testALoopingStreamWholeBuffersLongQueuesEveryPassAndCompletesOnce(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		var loops = 3;
		var bufferSize:Int = @:privateAccess lime._internal.backend.native.NativeAudioSource.STREAM_BUFFER_SIZE;
		// tone.ogg is 22050 Hz mono. Its pages are given the positions where their audio ends, as the stream is
		// refilled from its position, which would otherwise be off from what was read
		var vorbisFile = VorbisFile.fromBytes(@:privateAccess AudioBufferDecodeTest.exactVorbis(48000));
		Assert.notNull(vorbisFile, "the stream doesn't open");
		if (vorbisFile == null)
		{
			async.done();
			return;
		}

		var length = haxe.Int64.toInt(vorbisFile.pcmTotal()) * 2;
		Assert.equals(2 * bufferSize, length, "the stream isn't two stream buffers long");

		var source = new AudioSource(AudioBuffer.fromVorbisFile(vorbisFile), 0, null, loops);
		var completed = 0;
		var queuedBytes = 0;
		source.onComplete.add(function() completed++);

		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestQueue = function(from:AudioSource, data:Bytes, time:Float, emptied:Bool)
		{
			mutex.acquire();
			if (from == source) queuedBytes += data.length;
			mutex.release();
		};

		source.play();

		// Four passes of about 2.18 s
		var deadline = Timer.stamp() + 20;
		var timer = new Timer(100);
		timer.run = function()
		{
			if (completed == 0 && Timer.stamp() < deadline) return;
			timer.stop();

			mutex.acquire();
			var bytes = queuedBytes;
			mutex.release();

			Assert.equals(1, completed, "the stream completed " + completed + " times");
			Assert.equals((loops + 1) * length, bytes, "the stream queued " + bytes + " bytes over " + (loops + 1) + " passes of " + length);
			source.dispose();
			async.done();
		};
	}

	public function testSourcesOfAVorbisFileFromBytesEachDecodeFromTheirOwnTime():Void
	{
		var bytes = @:privateAccess AudioBufferDecodeTest.longVorbis(PAGES);
		playTwoAndSeekOne(VorbisFile.fromBytes(bytes), bytes, null);
	}

	public function testSourcesOfAVorbisFileFromAFileEachDecodeFromTheirOwnTime():Void
	{
		var bytes = @:privateAccess AudioBufferDecodeTest.longVorbis(PAGES);
		var path = "AudioStreamVorbisFileTest.ogg";
		File.saveBytes(path, bytes);
		playTwoAndSeekOne(VorbisFile.fromFile(path), bytes, path);
		FileSystem.deleteFile(path);
	}

	private function playTwoAndSeekOne(vorbisFile:VorbisFile, bytes:Bytes, path:String):Void
	{
		if (!hasOutput()) return;

		Assert.notNull(vorbisFile, "the VorbisFile did not open");
		if (vorbisFile == null) return;

		var buffer = AudioBuffer.fromVorbisFile(vorbisFile);
		var playing = new AudioSource(buffer);
		var sought = new AudioSource(buffer);

		mutex.acquire();
		watched = [playing, sought];
		mutex.release();

		askedTime = 0;
		playing.play();
		sought.play();

		// Times that are not a whole number of tone.ogg's pages apart, so a source decoding from another's time
		// decodes different samples
		var times = [1013, 6371, 2459, 7817, 3907, 5213, 1801, 4643];
		var end = Timer.stamp() + 2.5;
		var i = 0;
		// The time each seek reads back, which is 0 where it could not seek
		var readBack = [];

		while (Timer.stamp() < end)
		{
			askedTime = times[i % times.length];
			sought.currentTime = askedTime;
			readBack.push(askedTime + " ms read back as " + sought.currentTime);
			i++;
			Sys.sleep(0.1);
		}

		playing.dispose();
		sought.dispose();
		buffer.dispose();
		vorbisFile.clear();

		mutex.acquire();
		watched = [];
		var buffers = queued;
		queued = [];
		mutex.release();

		var failures = [];
		var count = [0, 0];
		// Each source's sound decoded on its own from the time it was last played or sought from
		var references:Array<VorbisFile> = [null, null];
		var from = [0, 0];

		for (buffer in buffers)
		{
			var name = buffer.source == 0 ? "the source playing on" : "the source sought";
			count[buffer.source]++;

			if (buffer.emptied)
			{
				if (buffer.source == 0 && references[0] != null)
				{
					failures.push(name + " emptied its queue again");
				}

				if (references[buffer.source] != null) references[buffer.source].clear();
				references[buffer.source] = VorbisFile.fromBytes(bytes);
				references[buffer.source].timeSeek(buffer.time / 1000);
				from[buffer.source] = buffer.time;
			}

			var reference = references[buffer.source];
			var expected = Bytes.alloc(buffer.bytes.length);
			var read = 0;

			while (reference != null && read < expected.length)
			{
				var result = reference.read(expected, read, expected.length - read);
				if (result <= 0) break;
				read += result;
			}

			if (read < expected.length || buffer.bytes.compare(expected) != 0)
			{
				failures.push(name + "'s buffer " + count[buffer.source] + " is not its sound played from " + from[buffer.source] + " ms"
					+ (buffer.emptied ? describe(buffer.bytes, bytes, path, buffer.time) : ""));
			}
		}

		for (reference in references)
		{
			if (reference != null) reference.clear();
		}

		// The source playing on must have played through its first buffers and been fed more
		Assert.isTrue(count[0] > 3, "the source playing on queued " + count[0] + " buffers, so it was never fed after it started");
		Assert.isTrue(count[1] > 3, "the source sought queued " + count[1] + " buffers");
		Assert.equals(0, failures.length, failures.length + " buffers were not decoded from their source's time: " + failures.slice(0, 6).join("; ")
			+ "; seeks: " + readBack.join(", "));
	}

	// What the first buffer queued after a seek is, where it isn't the sound from the time sought: the
	// sound from the start, as where a seek fails, or the sound the file's own VorbisFile seeks to
	private static function describe(queued:Bytes, bytes:Bytes, path:String, time:Int):String
	{
		if (matches(queued, VorbisFile.fromBytes(bytes), -1)) return " (it is the sound from 0 ms)";
		if (path != null && matches(queued, VorbisFile.fromFile(path), time)) return " (it is the sound a VorbisFile of the file seeks to)";
		return " (nor is it the sound from 0 ms" + (path != null ? ", or the sound a VorbisFile of the file seeks to" : "") + ")";
	}

	private static function matches(queued:Bytes, reference:VorbisFile, time:Int):Bool
	{
		if (reference == null) return false;
		if (time >= 0) reference.timeSeek(time / 1000);

		var expected = Bytes.alloc(queued.length);
		var read = 0;

		while (read < expected.length)
		{
			var result = reference.read(expected, read, expected.length - read);
			if (result <= 0) break;
			read += result;
		}

		reference.clear();
		return read == expected.length && queued.compare(expected) == 0;
	}

	// A stream that loops in place has no completion timer, so the stream timer completes it, and that set its
	// length from the position SDL_sound's reader keeps, which libvorbis's never moves: a Vorbis stream read 0 ms
	// long once it had played (#2526). On Neko the buffer's SDL_sound duration is null rather than 0, which
	// happens to skip that, so it fails on C++ and HashLink
	@:timeout(15000)
	public function testAVorbisStreamKeepsItsLengthOnceItHasLoopedThrough(async:utest.Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		var source = shortVorbisSource(1);
		var before = source.length;

		playToTheEnd(source, function(completed)
		{
			Assert.isTrue(completed, "the stream did not complete");
			Assert.isTrue(before > 900, "the stream's length before it played was " + before + " ms");
			Assert.equals(before, source.length, "the stream's length once it had looped through");
			source.dispose();
			async.done();
		});
	}

	// A loop started from the stream timer made a new stream timer and left the one running, which went on firing
	// on the source until the application exited, one more each loop (#2526). Once a stream has played its loops
	// and completed, no timer of its own is left running
	@:timeout(25000)
	public function testAStreamLeavesNoTimerRunningOnceItHasPlayedItsLoops(async:utest.Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		var source = shortVorbisSource(1);

		playToTheEnd(source, function(_)
		{
			// A stream with a length loops through the stream timer rather than inline, and that is where each loop
			// left a timer running. The length is set, the clip's own, so the test runs that path whether or not the
			// first play set the length to 0, the other half of #2526
			source.length = 1000;
			source.loops = 2;
			var before = runningTimers();

			playToTheEnd(source, function(completed)
			{
				Assert.isTrue(completed, "the stream did not complete when played again");
				var after = runningTimers();
				Assert.isTrue(after <= before, (after - before) + " more timers were running once the stream had played its loops and completed");
				source.dispose();
				async.done();
			});
		});
	}

	/** About a second of Vorbis, streamed by libvorbis, looping `loops` times **/
	private static function shortVorbisSource(loops:Int):AudioSource
	{
		return new AudioSource(AudioBuffer.fromVorbisFile(VorbisFile.fromBytes(@:privateAccess AudioBufferDecodeTest.longVorbis(10))), 0, null, loops);
	}

	/** Plays `source` until it completes, and a moment more, or ten seconds pass, from the application's loop **/
	private static function playToTheEnd(source:AudioSource, done:Bool->Void):Void
	{
		var completed = false;
		var listener = function() completed = true;
		source.onComplete.add(listener);
		source.play();

		var end = Timer.stamp() + 10;
		var check:Void->Void = null;
		check = function()
		{
			if (!completed && Timer.stamp() < end)
			{
				Timer.delay(check, 50);
				return;
			}

			// The stream timer fires every 100 ms, so a leaked one would still be running after this
			Timer.delay(function()
			{
				source.onComplete.remove(listener);
				done(completed);
			}, 300);
		};
		check();
	}

	/** The application's timers still running, which this test's own waits have stopped before they call back **/
	private static function runningTimers():Int
	{
		// With the timers made since the last update, which the main thread moves to the running ones then
		lime._internal.backend.native.NativeTimers.take();
		var count = 0;
		for (timer in @:privateAccess Timer.sRunningTimers)
		{
			if (@:privateAccess timer.mRunning) count++;
		}
		return count;
	}

	private static function hasOutput():Bool
	{
		if (ALC.getCurrentContext() == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("There is no audio output here, so streams were not played");
			Assert.pass();
			return false;
		}

		return true;
	}
	#end
}

#if (lime_cffi && !macro && lime_vorbis && lime_audio_test_hooks && sys)
private class QueuedBuffer
{
	public var source:Int;
	public var time:Int;
	public var emptied:Bool;
	public var bytes:Bytes;

	public function new(source:Int, time:Int, emptied:Bool, bytes:Bytes)
	{
		this.source = source;
		this.time = time;
		this.emptied = emptied;
		this.bytes = bytes;
	}
}
#end
