package media;

import haxe.io.Bytes;
import lime.media.AudioBuffer;
import lime.media.AudioSource;
import utest.Assert;
import utest.Test;

/**
	Videos, sounds, microphones and cameras used the ways code goes wrong with them: before they are opened, after
	they are disposed of or closed, twice, with null, and with sizes that don't fit. Each call should do nothing, or
	give `false`, `0` or `null`, and throw nothing: what an application does on a button press can come before a load
	finishes or after a screen let go of what it played. Each test runs in a copy of the application, so a call that
	ends the process fails its test and not the run, and says before each call what it is about to try, so the copy's
	last words name the call that ended it. On HashLink, whose copies show a dialog when they crash, in the run itself.
**/
class MediaMisuseTest extends Test
{
	#if (lime_cffi && !macro)
	private static inline var TONE = "assets/tone.ogg";
	private static inline var VIDEO = "assets/video.mp4";

	private var failures:Array<String>;

	public function new()
	{
		super();
	}

	// A video decoder that was never opened, or that was closed, reads nothing, seeks nowhere and closes again
	public function testADecoderUnopenedOrClosedDoesNothing():Void
	{
		inChild("testADecoderUnopenedOrClosedDoesNothing", function()
		{
			var frame = new lime.media.VideoFrame();
			var audio = Bytes.alloc(4096);

			var decoder = new lime.media.VideoDecoder();
			expect("readFrame() before opening", false, function() return decoder.readFrame(frame));
			expect("readAudio() before opening", 0, function() return decoder.readAudio(audio, 0, audio.length));
			expect("seek() before opening", false, function() return decoder.seek(1));
			attempt("close() before opening", function() decoder.close());
			expect("open(null)", false, function() return decoder.open(null));
			expect("open(\"\")", false, function() return decoder.open(""));
			expect("openBytes(null)", false, function() return decoder.openBytes(null));

			var opened = decoder.open(VIDEO);
			if (opened)
			{
				attempt("readFrame(null)", function() decoder.readFrame(null));
				attempt("readAudio(null, 0, 10)", function() decoder.readAudio(null, 0, 10));
				attempt("close()", function() decoder.close());
				attempt("close() again", function() decoder.close());
				expect("readFrame() after close()", false, function() return decoder.readFrame(frame));
				expect("readAudio() after close()", 0, function() return decoder.readAudio(audio, 0, audio.length));
				expect("seek() after close()", false, function() return decoder.seek(1));
				expect("open() again after close()", true, function() return decoder.open(VIDEO));
				attempt("close() of the reopened decoder", function() decoder.close());
			}
			else
			{
				trace("Videos can't be decoded here, so an opened decoder was not misused");
			}
		});
	}

	// A length past the end of the buffer is the caller's mistake, which readAudio() reports with 0 like the other
	// misuse. Native code takes it as a decoding error, and readAudio() then marks the audio complete and the decoder
	// in error, so every later read of the video's sound gives nothing (#2731)
	public function testAReadOfAudioThatDoesNotFitItsBufferLeavesTheSoundToRead():Void
	{
		var decoder = lime.media.VideoDecoder.fromFile(VIDEO);
		if (decoder == null || !decoder.hasAudio)
		{
			trace("No video with sound can be decoded here, so a read that doesn't fit was not tried");
			Assert.pass();
			if (decoder != null) decoder.close();
			return;
		}

		var buffer = Bytes.alloc(4096);
		Assert.equals(0, decoder.readAudio(buffer, 0, buffer.length * 2), "a read past the end of the buffer was not refused");
		Assert.equals(0, decoder.readAudio(buffer, -4, 16), "a read before the start of the buffer was not refused");
		Assert.isFalse(decoder.error, "a read that didn't fit its buffer put the decoder in error");
		Assert.isFalse(decoder.audioComplete, "a read that didn't fit its buffer ended the video's sound");

		var read = 0;
		var end = haxe.Timer.stamp() + 3;
		while (read == 0 && haxe.Timer.stamp() < end)
		{
			read = decoder.readAudio(buffer, 0, buffer.length);
			if (read == 0) Sys.sleep(0.01);
		}
		Assert.isTrue(read > 0, "after a read that didn't fit its buffer, no more of the video's sound could be read");
		decoder.close();
	}

	// A video source that was never opened, or was disposed of, plays nothing and takes its settings without throwing
	public function testAVideoSourceUnopenedOrDisposedDoesNothing():Void
	{
		inChild("testAVideoSourceUnopenedOrDisposedDoesNothing", function()
		{
			var frame = new lime.media.VideoFrame();

			var video = new lime.media.VideoSource();
			misuseVideo("before opening", video, frame);
			expect("open(null)", false, function() return video.open(null));
			expect("open() of a missing file", false, function() return video.open("assets/no-such-video.mp4"));
			misuseVideo("after a failed open()", video, frame);
			attempt("dispose()", function() video.dispose());
			attempt("dispose() again", function() video.dispose());
			misuseVideo("after dispose()", video, frame);

			if (lime.media.VideoSource.isSupported)
			{
				var playing = new lime.media.VideoSource(VIDEO);
				attempt("play()", function() playing.play());
				attempt("readFrame(null) while playing", function() playing.readFrame(null));
				attempt("dispose() while playing", function() playing.dispose());
				misuseVideo("after dispose() while playing", playing, frame);
				attempt("dispose() again", function() playing.dispose());
			}
		});
	}

	// A sound source with no buffer, or a disposed one, plays nothing and takes its settings without throwing
	public function testASoundSourceWithoutABufferOrDisposedDoesNothing():Void
	{
		inChild("testASoundSourceWithoutABufferOrDisposedDoesNothing", function()
		{
			var empty = new AudioSource();
			misuseSound("with no buffer", empty);
			attempt("dispose() with no buffer", function() empty.dispose());
			attempt("dispose() again", function() empty.dispose());
			misuseSound("after dispose()", empty);

			var buffer = AudioBuffer.fromFile(TONE);
			if (buffer == null)
			{
				fail("the tone could not be decoded");
				return;
			}

			var source = new AudioSource(buffer);
			attempt("play()", function() source.play());
			attempt("dispose() while playing", function() source.dispose());
			misuseSound("after dispose() while playing", source);
			attempt("dispose() again", function() source.dispose());

			// The buffer let go of before its source plays, as a sound unloaded while a channel still holds it
			var early = new AudioSource(buffer);
			attempt("disposing of the buffer of a source", function() buffer.dispose());
			attempt("disposing of the buffer again", function() buffer.dispose());
			misuseSound("whose buffer was disposed of", early);
			attempt("dispose() of a source whose buffer was disposed of", function() early.dispose());
		});
	}

	// playTogether() with nothing, with null, with the same source twice and with a disposed source starts what it can,
	// and null throws nothing (#2732)
	public function testPlayingTogetherWhatCannotPlayStartsTheRest():Void
	{
		inChild("testPlayingTogetherWhatCannotPlayStartsTheRest", function()
		{
			var buffer = AudioBuffer.fromFile(TONE);
			if (buffer == null)
			{
				fail("the tone could not be decoded");
				return;
			}

			var first = new AudioSource(buffer);
			var second = new AudioSource(buffer);
			var disposed = new AudioSource(buffer);
			disposed.dispose();

			attempt("playTogether([])", function() AudioSource.playTogether([]));
			attempt("playTogether(null)", function() AudioSource.playTogether(null));
			attempt("playTogether([null])", function() AudioSource.playTogether([null]));
			attempt("playTogether([first, first])", function() AudioSource.playTogether([first, first]));
			first.stop();
			attempt("playTogether([disposed, second, null])", function() AudioSource.playTogether([disposed, null, second]));
			Sys.sleep(0.05);
			if (second.currentTime <= 0) fail("playTogether() with a disposed source and null in it did not start the other source");

			first.dispose();
			second.dispose();
			buffer.dispose();
		});
	}

	// A decoded or streamed buffer read with positions and sizes outside it, or after it is disposed of, gives 0
	public function testReadingSamplesOutsideABufferGivesNothing():Void
	{
		inChild("testReadingSamplesOutsideABufferGivesNothing", function()
		{
			for (buffer in [AudioBuffer.fromFile(TONE), AudioBuffer.fromFileStream(TONE)])
			{
				if (buffer == null)
				{
					fail("the tone could not be opened");
					continue;
				}

				var output = Bytes.alloc(64);
				expect("readSamples(-1, 4, ...)", 0, function() return buffer.readSamples(-1, 4, output));
				expect("readSamples(0, -4, ...)", 0, function() return buffer.readSamples(0, -4, output));
				expect("readSamples(0, 4, null)", 0, function() return buffer.readSamples(0, 4, null));
				expect("readSamples(0, 4, ..., -8)", 0, function() return buffer.readSamples(0, 4, output, -8));
				expect("readSamples(0, 4, ..., past the end of the output)", 0, function() return buffer.readSamples(0, 4, output, 64));
				expect("readSamples(a frame past the end)", 0, function() return buffer.readSamples(100000000, 4, output));
				attempt("readSamples(0, a billion, ...)", function() buffer.readSamples(0, 1000000000, output));
				attempt("dispose()", function() buffer.dispose());
				attempt("dispose() again", function() buffer.dispose());
				expect("readSamples() after dispose()", 0, function() return buffer.readSamples(0, 4, output));
			}

			expect("fromFile(null)", null, function() return AudioBuffer.fromFile(null));
			expect("fromBytes(null)", null, function() return AudioBuffer.fromBytes(null));
			expect("fromBytes(no bytes)", null, function() return AudioBuffer.fromBytes(Bytes.alloc(0)));
			expect("fromFileStream(null)", null, function() return AudioBuffer.fromFileStream(null));
			expect("fromFileStream() of a missing file", null, function() return AudioBuffer.fromFileStream("assets/no-such-sound.ogg"));
			expect("fromBytesStream(null)", null, function() return AudioBuffer.fromBytesStream(null));
		});
	}

	// A microphone input used out of order, with a device or without one, reads nothing and throws nothing
	public function testAnAudioInputUsedOutOfOrderDoesNothing():Void
	{
		inChild("testAnAudioInputUsedOutOfOrderDoesNothing", function()
		{
			var input = new lime.media.AudioInput();
			var buffer = Bytes.alloc(1024);
			attempt("stop() before start()", function() input.stop());
			expect("read() before start()", 0, function() return input.read(buffer, 16));
			attempt("echoCancellation = true before start()", function() input.echoCancellation = true);
			// Without a microphone, as on this machine and CI, start() fails and running stays false
			attempt("start()", function() input.start());
			attempt("start() again", function() input.start());
			expect("read(null, 16)", 0, function() return input.read(null, 16));
			expect("read(buffer, -1)", 0, function() return input.read(buffer, -1));
			attempt("read() of more than the buffer holds", function() input.read(Bytes.alloc(2), 1000000));
			attempt("stop()", function() input.stop());
			attempt("stop() again", function() input.stop());
			attempt("dispose()", function() input.dispose());
			attempt("dispose() again", function() input.dispose());
			attempt("start() after dispose()", function() input.start());
			expect("read() after dispose()", 0, function() return input.read(buffer, 16));
			expect("running after dispose()", false, function() return input.running);
		});
	}

	// A camera input used out of order reads nothing and throws nothing, with a camera or without one
	public function testACameraInputUsedOutOfOrderDoesNothing():Void
	{
		inChild("testACameraInputUsedOutOfOrderDoesNothing", function()
		{
			var camera = new lime.media.CameraInput();
			var frame = new lime.media.VideoFrame();
			attempt("stop() before start()", function() camera.stop());
			expect("readFrame() before start()", false, function() return camera.readFrame(frame));
			expect("readFrame(null)", false, function() return camera.readFrame(null));
			attempt("dispose()", function() camera.dispose());
			attempt("dispose() again", function() camera.dispose());
			attempt("start() after dispose()", function() camera.start());
			expect("readFrame() after dispose()", false, function() return camera.readFrame(frame));
			expect("running after dispose()", false, function() return camera.running);
		});
	}

	// Helpers

	private function misuseVideo(when:String, video:lime.media.VideoSource, frame:lime.media.VideoFrame):Void
	{
		attempt("play() " + when, function() video.play());
		attempt("pause() " + when, function() video.pause());
		attempt("stop() " + when, function() video.stop());
		expect("readFrame() " + when, false, function() return video.readFrame(frame));
		attempt("readFrame(null) " + when, function() video.readFrame(null));
		attempt("currentTime = 1000 " + when, function() video.currentTime = 1000);
		attempt("rate = 2 " + when, function() video.rate = 2);
		attempt("gain = 0.5 " + when, function() video.gain = 0.5);
		attempt("pan = -1 " + when, function() video.pan = -1);
		attempt("loops = 3 " + when, function() video.loops = 3);
		attempt("dropLateFrames = false " + when, function() video.dropLateFrames = false);
		attempt("clockMode = MONOTONIC " + when, function() video.clockMode = lime.media.VideoClockMode.MONOTONIC);
		attempt("reading its properties " + when, function()
		{
			video.currentTime;
			video.length;
			video.playing;
			video.width;
			video.frameRate;
			video.bytesLoaded;
			video.bytesTotal;
		});
	}

	private function misuseSound(when:String, source:AudioSource):Void
	{
		attempt("play() " + when, function() source.play());
		attempt("pause() " + when, function() source.pause());
		attempt("stop() " + when, function() source.stop());
		attempt("currentTime = 500 " + when, function() source.currentTime = 500);
		attempt("gain = 0.5 " + when, function() source.gain = 0.5);
		attempt("pitch = 2 " + when, function() source.pitch = 2);
		attempt("loops = 2 " + when, function() source.loops = 2);
		attempt("length = 100 " + when, function() source.length = 100);
		attempt("position = (1, 0, 0) " + when, function() source.position = new lime.math.Vector4(1, 0, 0));
		attempt("reading its properties " + when, function()
		{
			source.currentTime;
			source.gain;
			source.length;
			source.loops;
			source.pitch;
			source.position;
		});
	}

	/** Runs `call`, which should throw nothing, saying first what it tries **/
	private function attempt(what:String, call:Void->Void):Void
	{
		Sys.println("trying " + what);
		try
		{
			call();
		}
		catch (e:Dynamic)
		{
			fail(what + " threw " + Std.string(e));
		}
	}

	/** Runs `call`, which should give `expected` and throw nothing **/
	private function expect<T>(what:String, expected:T, call:Void->T):Void
	{
		Sys.println("trying " + what);
		try
		{
			var result = call();
			if (result != expected) fail(what + " gave " + Std.string(result) + ", not " + Std.string(expected));
		}
		catch (e:Dynamic)
		{
			fail(what + " threw " + Std.string(e));
		}
	}

	private function fail(message:String):Void
	{
		failures.push(message);
	}

	/**
		Runs `body` in a copy of the application, and there asserts that it noted no failure. Where a copy can't be
		started, or would show a dialog if it crashed, as on HashLink, in the run itself
	**/
	private function inChild(test:String, body:Void->Void):Void
	{
		#if (sys && target.threaded && !hl && !mobile)
		if (!TestChild.isChild())
		{
			var result = TestChild.run(test);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}
		#end

		failures = [];
		body();
		Assert.equals(0, failures.length, failures.join("; "));
	}
	#else
	public function new()
	{
		super();
	}

	public function testMisuseIsNativeOnly():Void
	{
		Assert.pass();
	}
	#end
}
