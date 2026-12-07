package media;

#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks)
import haxe.Timer;
import haxe.io.Bytes;
import lime.media.AudioBuffer;
import lime.media.AudioSource;
import lime.media.openal.AL;
import lime.media.openal.ALC;
import lime.media.openal.ALSource;
import sys.thread.Mutex;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	What a stream decodes and queues when it is stopped, disposed, paused, resumed and sought, read
	through the hook `lime_audio_test_hooks` adds, which reports each buffer a stream queues, the stream
	time of its first frame and whether the queue was emptied before it.

	A stream decodes on the calling thread whenever its queue is emptied and filled again, and for an MP3
	that can mean decoding the file from its start. Stopping or disposing a stream, and resuming one that
	was paused, shouldn't do that: nothing it decodes then is ever played. Where a stream plays from, and
	what it plays, must stay as it is.
**/
class AudioStreamQueueTest extends Test
{
	#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks)
	private static inline var SAMPLE_RATE = 22050;

	private var mutex:Mutex;
	private var queued:Array<QueuedBuffer>;
	private var watched:AudioSource;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks)
	public function setup():Void
	{
		mutex = new Mutex();
		queued = [];
		watched = null;

		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestQueue = function(source:AudioSource, bytes:Bytes, time:Float, emptied:Bool)
		{
			mutex.acquire();
			if (source == watched) queued.push(new QueuedBuffer(time, emptied, bytes.length));
			mutex.release();
		};
	}

	public function teardown():Void
	{
		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestQueue = null;
	}

	public function testStoppingAStreamDecodesNothing():Void
	{
		var source = playingStream();
		if (source == null) return;

		var during = record(function() source.stop());
		Assert.equals(0, refills(during), "stop() emptied the queue and filled it again: " + during.join(", "));

		source.dispose();
	}

	public function testDisposingAPlayingStreamDecodesNothing():Void
	{
		var source = playingStream();
		if (source == null) return;

		var during = record(function() source.dispose());
		Assert.equals(0, refills(during), "dispose() emptied the queue and filled it again: " + during.join(", "));
	}

	public function testSeekingAStoppedStreamDecodesNothingUntilItPlays():Void
	{
		var source = playingStream();
		if (source == null) return;

		source.stop();
		var during = record(function() source.currentTime = 1500);
		Assert.equals(0, during.length, "seeking a stopped stream queued " + during.join(", "));

		source.dispose();
	}

	public function testAStoppedStreamPlaysAgainFromItsStart():Void
	{
		var source = playingStream();
		if (source == null) return;

		source.stop();
		var during = record(function() source.play());
		Assert.equals(0.0, firstRefillTime(during), "the stream played again from " + during.join(", "));

		source.dispose();
	}

	public function testAStoppedStreamIsAtItsStart():Void
	{
		var source = playingStream();
		if (source == null) return;

		Assert.isTrue(source.currentTime > 0, "the stream had not played");
		source.stop();
		Assert.equals(0, source.currentTime);
		Assert.isTrue(stateOf(source) != AL.PLAYING, "the stream is still playing");

		// And stays there until it plays again
		Sys.sleep(0.2);
		Assert.equals(0, source.currentTime);
		source.dispose();
	}

	public function testAStoppedSoundIsAtItsStart():Void
	{
		// A sound decoded whole, for comparison with a stream
		if (!hasOutput()) return;

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(SAMPLE_RATE * 3))));
		source.play();
		var end = Timer.stamp() + 5;
		while (source.currentTime < 300 && Timer.stamp() < end)
		{
			Sys.sleep(0.01);
		}

		source.stop();
		Assert.equals(0, source.currentTime);
		source.dispose();
	}

	public function testAStreamSoughtWhileStoppedPlaysFromThere():Void
	{
		var source = playingStream();
		if (source == null) return;

		source.stop();
		source.currentTime = 1500;
		Assert.equals(1500, source.currentTime);

		var during = record(function() source.play());
		assertNear(1.5, firstRefillTime(during), "the stream played from " + during.join(", "));
		assertPlaysFrom(source, 1500);

		source.dispose();
	}

	public function testResumingAPausedStreamKeepsItsQueue():Void
	{
		var source = playingStream();
		if (source == null) return;

		source.pause();
		var during = record(function() source.play());
		Assert.equals(0, refills(during), "resuming emptied the queue and filled it again: " + during.join(", "));

		source.dispose();
	}

	public function testAPausedStreamHoldsItsTimeAndResumesFromIt():Void
	{
		var source = playingStream();
		if (source == null) return;

		source.pause();
		var paused = source.currentTime;
		Assert.isTrue(paused > 0, "the stream had not played before it was paused");
		Sys.sleep(0.2);
		Assert.equals(paused, source.currentTime, "the time moved while the stream was paused");
		Assert.equals(AL.PAUSED, stateOf(source));

		source.play();
		assertPlaysFrom(source, paused);

		source.dispose();
	}

	public function testAStreamSoughtWhilePausedPlaysFromThere():Void
	{
		var source = playingStream();
		if (source == null) return;

		source.pause();
		source.currentTime = 3000;
		Assert.equals(3000, source.currentTime);

		var during = record(function() source.play());
		var all = during.concat(record(function() Sys.sleep(0.05)));
		assertNear(3.0, firstRefillTime(all), "the stream played from " + all.join(", "));
		assertPlaysFrom(source, 3000);

		source.dispose();
	}

	public function testAStreamResumedAfterAPauseQueuesTheRestOfItsSound():Void
	{
		// Paused and resumed twice, a short stream still gets to its end, each buffer queued once and in order
		if (!hasOutput()) return;

		var source = new AudioSource(AudioBuffer.fromBytesStream(AudioBufferTest.createWAV(AudioBufferTest.tone(SAMPLE_RATE * 5))));
		watched = source;
		source.play();
		Sys.sleep(0.3);
		source.pause();
		source.play();
		Sys.sleep(0.3);
		source.pause();
		source.play();

		var end = Timer.stamp() + 10;
		while (stateOf(source) == AL.PLAYING && Timer.stamp() < end)
		{
			Sys.sleep(0.05);
		}

		var all = take();
		Assert.isTrue(stateOf(source) != AL.PLAYING, "the stream did not finish");
		Assert.isTrue(all.length > 0, "nothing was queued");
		if (all.length == 0) return;

		// The last buffer queued ends where the sound does
		var last = all[all.length - 1];
		assertNear(5.0, last.time + last.length / (SAMPLE_RATE * 2), "the last buffer queued was " + last + ", of " + all.join(", "));

		source.dispose();
	}

	public function testAStreamPlaysOnAfterItsBufferIsDisposed():Void
	{
		// A source keeps the bytes its stream reads, so the stream plays on after its buffer is disposed of. Its
		// three buffers last about 3.3 seconds, so it must have been fed again to play past them.
		var source = playingStream();
		if (source == null) return;

		source.buffer.dispose();
		var before = source.currentTime;
		var during = record(function() Sys.sleep(4));
		var now = source.currentTime;

		Assert.isTrue(during.length > 0, "nothing was queued after the buffer was disposed");
		if (during.length > 0) assertNear(3.265, during[0].time, "the stream went on from " + during.join(", "));
		Assert.equals(AL.PLAYING, stateOf(source), "the stream stopped after its buffer was disposed");
		Assert.isTrue(now >= before + 2000 && now < 9000, "the stream went from " + before + " ms to " + now + " ms in 4 seconds");

		// And can still be sought
		var sought = record(function() source.currentTime = 6000);
		assertNear(6.0, firstRefillTime(sought), "the stream was sought to " + sought.join(", "));
		Assert.isTrue(sought.length > 0 && sought[0].length > 0, "the stream queued nothing after it was sought");
		assertPlaysFrom(source, 6000);

		source.dispose();
	}

	// Every pass of a looping stream is queued, and it completes once (#2533). The SDL_sound side of that
	// issue reads the refill's start position from a truncated float, which for these lengths, a whole
	// number of stream buffers each, doesn't fall short today, so this is regression coverage; the libvorbis
	// side, which misses the end, is in AudioStreamVorbisFileTest. Each stream is played once alongside, as
	// the bytes of a pass are what a stream of that length gives, its length coming from SDL_sound's whole
	// milliseconds
	@:timeout(30000)
	public function testALoopingStreamQueuesEveryPassAndCompletesOnce(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		var loops = 3;
		var bufferSize:Int = @:privateAccess lime._internal.backend.native.NativeAudioSource.STREAM_BUFFER_SIZE;
		var streams:Array<{source:AudioSource, once:AudioSource, name:String, completed:Int, completedOnce:Int}> = [];
		var bytes = new Map<AudioSource, Int>();

		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestQueue = function(source:AudioSource, data:Bytes, time:Float, emptied:Bool)
		{
			mutex.acquire();
			if (bytes.exists(source)) bytes.set(source, bytes.get(source) + data.length);
			mutex.release();
		};

		for (buffers in 1...4)
		{
			// 16-bit mono, so two bytes a sample
			var wav = AudioBufferTest.createWAV(AudioBufferTest.tone(Std.int(buffers * bufferSize / 2)));
			var source = new AudioSource(AudioBuffer.fromBytesStream(wav));
			var once = new AudioSource(AudioBuffer.fromBytesStream(wav));
			var stream = {source: source, once: once, name: "a stream of " + buffers + " buffers", completed: 0, completedOnce: 0};
			source.loops = loops;
			source.onComplete.add(function() stream.completed++);
			once.onComplete.add(function() stream.completedOnce++);

			mutex.acquire();
			bytes.set(source, 0);
			bytes.set(once, 0);
			mutex.release();

			streams.push(stream);
			source.play();
			once.play();
		}

		// The longest is three buffers of about 1.09 s, played four times
		var deadline = Timer.stamp() + 22;
		var timer = new Timer(100);
		timer.run = function()
		{
			var done = true;
			for (stream in streams) if (stream.completed == 0 || stream.completedOnce == 0) done = false;
			if (!done && Timer.stamp() < deadline) return;
			timer.stop();

			for (stream in streams)
			{
				Assert.equals(1, stream.completed, stream.name + " completed " + stream.completed + " times");

				mutex.acquire();
				var queued = bytes.get(stream.source);
				var pass = bytes.get(stream.once);
				mutex.release();

				Assert.isTrue(pass > 0, stream.name + " played once queued nothing");
				Assert.equals((loops + 1) * pass, queued, stream.name + " queued " + queued + " bytes over " + (loops + 1) + " passes of " + pass);
				stream.source.dispose();
				stream.once.dispose();
			}

			async.done();
		};
	}

	#if (lime_threads && !lime_audio_no_stream_thread)
	/**
		A stream's own thread refills it while the main thread seeks it, pauses and resumes it, and
		stops and plays it, over and over. Each seek is to play from the time sought, a paused stream
		holds its time, a stopped one is at its start, and the stream plays on after each.
	**/
	public function testAStreamHandledOnTheMainThreadWhileItsThreadFeedsItKeepsItsPlace():Void
	{
		var source = playingStream();
		if (source == null) return;

		var errors = [];

		for (round in 0...120)
		{
			var time = 500 + (round * 1237) % 8000;
			var during = record(function() source.currentTime = time);
			var first = firstRefillTime(during);

			if (Math.abs(first - time / 1000) >= 0.01) errors.push("round " + round + ": sought to " + time + " ms, " + during.join(", "));

			var now = source.currentTime;
			if (now < time - 1 || now >= time + 500) errors.push("round " + round + ": sought to " + time + " ms, at " + now + " ms");

			switch (round % 3)
			{
				case 0:
					source.pause();
					var paused = source.currentTime;
					Sys.sleep(0.03);
					if (source.currentTime != paused) errors.push("round " + round + ": paused at " + paused + " ms, then at " + source.currentTime);
					source.play();

				case 1:
					source.stop();
					if (source.currentTime != 0) errors.push("round " + round + ": stopped, at " + source.currentTime + " ms");
					source.play();

				default:
					// The feeding thread's interval is 20 ms
					Sys.sleep(0.005 * (round % 7));
			}

			if (stateOf(source) != AL.PLAYING) errors.push("round " + round + ": not playing");
			if (errors.length >= 5) break;
		}

		Assert.equals(0, errors.length, errors.join("; "));
		source.dispose();
	}

	/**
		Streams made, played and disposed of while the feeding thread refills the others. Each new
		stream plays from its start, and every one disposed of is left alone.
	**/
	public function testStreamsDisposedWhileTheirThreadFeedsOthersLeaveThemPlaying():Void
	{
		if (!hasOutput()) return;

		var bytes = AudioBufferTest.createWAV(AudioBufferTest.tone(SAMPLE_RATE * 10));
		var steady = new AudioSource(AudioBuffer.fromBytesStream(bytes));
		steady.play();

		var errors = [];

		for (round in 0...60)
		{
			var source = new AudioSource(AudioBuffer.fromBytesStream(bytes));
			source.play();
			Sys.sleep(0.002 * (round % 11));
			var now = source.currentTime;
			if (now < 0 || now > 500) errors.push("round " + round + ": a new stream was at " + now + " ms");
			source.dispose();
			if (stateOf(steady) != AL.PLAYING) errors.push("round " + round + ": the other stream stopped");
			if (errors.length >= 5) break;
		}

		Sys.sleep(0.1);
		Assert.equals(0, errors.length, errors.join("; "));
		Assert.equals(AL.PLAYING, stateOf(steady), "the stream left playing stopped");
		steady.dispose();
	}
	#end

	// Helpers

	/** A 10 second stream, playing, with a buffer or more played **/
	private function playingStream():AudioSource
	{
		if (!hasOutput()) return null;

		var source = new AudioSource(AudioBuffer.fromBytesStream(AudioBufferTest.createWAV(AudioBufferTest.tone(SAMPLE_RATE * 10))));
		watched = source;
		source.play();

		var end = Timer.stamp() + 5;
		while (source.currentTime < 300 && Timer.stamp() < end)
		{
			Sys.sleep(0.01);
		}

		take();
		return source;
	}

	private function record(action:Void->Void):Array<QueuedBuffer>
	{
		take();
		action();
		return take();
	}

	private function take():Array<QueuedBuffer>
	{
		mutex.acquire();
		var result = queued;
		queued = [];
		mutex.release();
		return result;
	}

	private static function refills(buffers:Array<QueuedBuffer>):Int
	{
		var count = 0;
		for (buffer in buffers)
		{
			if (buffer.emptied) count++;
		}
		return count;
	}

	private static function firstRefillTime(buffers:Array<QueuedBuffer>):Float
	{
		for (buffer in buffers)
		{
			if (buffer.emptied) return buffer.time;
		}
		return -1;
	}

	private static function assertNear(expected:Float, actual:Float, message:String, ?pos:haxe.PosInfos):Void
	{
		Assert.isTrue(Math.abs(expected - actual) < 0.01, message, pos);
	}

	/** The stream's time, once it is playing again, is at or a little past `time` **/
	private static function assertPlaysFrom(source:AudioSource, time:Int, ?pos:haxe.PosInfos):Void
	{
		Assert.equals(AL.PLAYING, stateOf(source), "the stream is not playing", pos);
		var now = source.currentTime;
		Assert.isTrue(now >= time - 1 && now < time + 500, "the stream is at " + now + " ms, having been asked to play from " + time, pos);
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

	private static function stateOf(source:AudioSource):Int
	{
		var handle:ALSource = @:privateAccess source.__backend.handle;
		return handle == null ? 0 : AL.getSourcei(handle, AL.SOURCE_STATE);
	}
	#end
}

#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks)
private class QueuedBuffer
{
	public var time:Float;
	public var emptied:Bool;
	public var length:Int;

	public function new(time:Float, emptied:Bool, length:Int)
	{
		this.time = time;
		this.emptied = emptied;
		this.length = length;
	}

	public function toString():String
	{
		return (emptied ? "emptied, then " : "") + length + " bytes at " + (Math.round(time * 1000) / 1000) + " s";
	}
}
#end
