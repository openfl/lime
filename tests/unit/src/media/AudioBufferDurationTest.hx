package media;

import lime.media.AudioBuffer;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`AudioBuffer.duration` is the length of a sound in milliseconds, decoded or streamed, where OpenFL worked it out
	from the buffer's data, read SDL_sound's and Vorbis's own fields, or asked Howler. The test tones are 100 ms long.
**/
class AudioBufferDurationTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	public function testADecodedSoundsDurationIsItsSamples():Void
	{
		var buffer = AudioBuffer.fromFile(sys.FileSystem.fullPath("assets/tone.wav"));
		Assert.notNull(buffer, "assets/tone.wav did not decode");
		if (buffer == null) return;

		Assert.floatEquals(100, buffer.duration, 1, "a 100 ms tone lasts " + buffer.duration + " ms");
		buffer.dispose();
	}

	public function testAStreamsDurationIsKnownBeforeItPlays():Void
	{
		for (name in ["tone.ogg", "tone.wav"])
		{
			var buffer = AudioBuffer.fromFileStream(sys.FileSystem.fullPath("assets/" + name));
			Assert.notNull(buffer, "assets/" + name + " did not open as a stream");
			if (buffer == null) continue;

			// SDL_sound gives whole milliseconds, rounded down
			Assert.floatEquals(100, buffer.duration, 1.5, "a 100 ms streamed " + name + " lasts " + buffer.duration + " ms");
			buffer.dispose();
		}
	}

	#if lime_vorbis
	public function testAVorbisFilesDurationIsItsSamples():Void
	{
		var vorbisFile = lime.media.vorbis.VorbisFile.fromFile(sys.FileSystem.fullPath("assets/tone.ogg"));
		var buffer = AudioBuffer.fromVorbisFile(vorbisFile);
		Assert.notNull(buffer, "assets/tone.ogg did not open with libvorbis");
		if (buffer == null) return;

		Assert.floatEquals(100, buffer.duration, 1, "a 100 ms Vorbis file lasts " + buffer.duration + " ms");
		buffer.dispose();
	}
	#end

	public function testAnEmptyBufferHasNoDuration():Void
	{
		Assert.equals(0.0, new AudioBuffer().duration);
	}
	#end

	#if (js && html5)
	@:timeout(10000)
	public function testALoadedSoundsDurationIsKnown(async:Async):Void
	{
		var buffer = new AudioBuffer();
		Assert.equals(0.0, buffer.duration);

		AudioBuffer.loadFromFile("assets/tone.ogg").onComplete(function(buffer)
		{
			// Browsers trim and pad an Ogg as they decode it: Chromium's Web Audio gives the 100 ms tone 88 ms, and its
			// audio element 200 ms
			Assert.isTrue(buffer.duration >= 50 && buffer.duration < 500, "a loaded 100 ms tone lasts " + buffer.duration + " ms");
			buffer.dispose();
			async.done();
		}).onError(function(error)
		{
			Assert.fail("assets/tone.ogg did not load: " + error);
			async.done();
		});
	}
	#end
}
