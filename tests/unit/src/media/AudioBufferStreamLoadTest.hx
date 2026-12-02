package media;

#if (lime_cffi && !macro && sys)
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import lime.app.Future;
import lime.media.AudioBuffer;
import lime.utils.Assets;
import sys.FileSystem;
import sys.io.File;
#end
#if (lime_cffi && !macro && sys && target.threaded)
import net.ScriptedServer;
import net.ScriptedServer.ScriptedResponse;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	The streamed loaders CHANGELOG 8.4.0 adds beside `fromFileStream()` and `fromBytesStream()`:
	`fromFilesStream()`, `loadFromFileStream()` and `loadFromFilesStream()`.

	Their doc comments: `fromFilesStream()` "Creates a streamed `AudioBuffer` from an array of file
	paths", searching them as `fromFiles()` does for "the first valid file found";
	`loadFromFileStream()` "Asynchronously loads a streamed `AudioBuffer` from a file or URL", and
	`loadFromFilesStream()` "from multiple files or URLs". A streamed buffer holds no decoded
	samples (sources decode it as they play), and `readSamples()` reads it on native targets, so
	each loader must give the sound `fromFileStream()` gives for the same file, and a path that
	isn't there or isn't a sound is passed over, or fails the load.
**/
class AudioBufferStreamLoadTest extends Test
{
	#if (lime_cffi && !macro && sys)
	private var notASound:String;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	public function setup():Void
	{
		notASound = Sys.getCwd() + "/AudioBufferStreamLoadTest.txt";
		File.saveContent(notASound, "Not a sound, though long enough to be read as one: " + [for (i in 0...256) i].join(","));
	}

	public function teardown():Void
	{
		if (FileSystem.exists(notASound)) FileSystem.deleteFile(notASound);
	}

	public function testFromFilesStreamGivesTheFirstFileThatOpens():Void
	{
		for (first in ["assets/tone.wav", "assets/tone.ogg"])
		{
			var buffer = AudioBuffer.fromFilesStream(["assets/missing.ogg", first, "assets/tone.mp3"]);
			assertStreams(first, buffer);
		}
	}

	public function testFromFilesStreamPassesOverAFileThatIsNotASound():Void
	{
		var buffer = AudioBuffer.fromFilesStream([notASound, "assets/tone.wav"]);
		assertStreams("assets/tone.wav", buffer);
	}

	public function testFromFilesStreamOfNoFileThatOpensIsNull():Void
	{
		Assert.isNull(AudioBuffer.fromFilesStream(["assets/missing.ogg", notASound]), "a missing file or one that isn't a sound gave a buffer");
		Assert.isNull(AudioBuffer.fromFilesStream([]), "no path gave a buffer");
	}

	@:timeout(10000)
	public function testLoadFromFileStreamGivesWhatFromFileStreamGives(async:Async):Void
	{
		each(["assets/tone.wav", "assets/tone.ogg"], function(path, next)
		{
			outcome(AudioBuffer.loadFromFileStream(path), function(buffer, error)
			{
				if (buffer == null) Assert.fail(path + " did not load: " + error);
				else assertStreams(path, buffer);
				next();
			});
		}, function() async.done());
	}

	@:timeout(10000)
	public function testLoadFromFileStreamOfAFileThatIsNotThereOrNotASoundFails(async:Async):Void
	{
		each(["assets/missing.ogg", notASound], function(path, next)
		{
			outcome(AudioBuffer.loadFromFileStream(path), function(buffer, error)
			{
				Assert.isNull(buffer, path + " loaded as " + describe(buffer));
				next();
			});
		}, function() async.done());
	}

	@:timeout(10000)
	public function testLoadFromFilesStreamGivesTheFirstThatLoads(async:Async):Void
	{
		outcome(AudioBuffer.loadFromFilesStream(["assets/missing.ogg", notASound, "assets/tone.ogg", "assets/tone.wav"]), function(buffer, error)
		{
			if (buffer == null) Assert.fail("nothing loaded: " + error);
			else assertStreams("assets/tone.ogg", buffer);
			async.done();
		});
	}

	@:timeout(10000)
	public function testLoadFromFilesStreamOfNothingThatLoadsFails(async:Async):Void
	{
		var lists:Array<Array<String>> = [["assets/missing.ogg", notASound], [], null];

		each(lists, function(paths, next)
		{
			outcome(AudioBuffer.loadFromFilesStream(paths), function(buffer, error)
			{
				Assert.isNull(buffer, Std.string(paths) + " loaded as " + describe(buffer));
				next();
			});
		}, function() async.done());
	}

	// Assets.getAudioBufferStream() of a sound embedded in the application streams its bytes, which are the
	// file's (tests/unit/project.xml embeds assets/tone.ogg as embedded/tone.ogg)
	public function testAnEmbeddedSoundStreamsAsItsFileDoes():Void
	{
		if (!Assets.exists("embedded/tone.ogg"))
		{
			Assert.fail("the test project embeds no assets/tone.ogg as embedded/tone.ogg");
			return;
		}

		var buffer = Assets.getAudioBufferStream("embedded/tone.ogg", false);
		assertStreams("assets/tone.ogg", buffer);
	}

	@:timeout(10000)
	public function testAnEmbeddedSoundLoadsAsAStreamOfItsFile(async:Async):Void
	{
		outcome(Assets.loadAudioBufferStream("embedded/tone.ogg", false), function(buffer, error)
		{
			if (buffer == null) Assert.fail("embedded/tone.ogg did not load: " + error);
			else assertStreams("assets/tone.ogg", buffer);
			async.done();
		});
	}

	#if target.threaded
	// A URL is downloaded, then streamed from its bytes, as fromBytesStream() streams them
	@:timeout(10000)
	public function testLoadFromFileStreamStreamsAURLItDownloads(async:Async):Void
	{
		var bytes = File.getBytes("assets/tone.wav");
		var server = new ScriptedServer(function(request) return ScriptedResponse.bytes(200, bytes, ["Content-Type: audio/wav"]));

		outcome(AudioBuffer.loadFromFileStream(server.url("/tone.wav")), function(buffer, error)
		{
			if (buffer == null)
			{
				Assert.fail("the URL did not load: " + error);
			}
			else
			{
				Assert.isNull(buffer.data, "the downloaded sound was decoded rather than streamed");
				Assert.equals(describe(AudioBuffer.fromBytesStream(bytes)), describe(buffer));
			}

			server.stop();
			async.done();
		});
	}

	@:timeout(10000)
	public function testLoadFromFilesStreamGoesOnPastAURLThatFails(async:Async):Void
	{
		var server = new ScriptedServer(function(request) return ScriptedResponse.text(404, "not here"));

		outcome(AudioBuffer.loadFromFilesStream([server.url("/missing.wav"), "assets/tone.wav"]), function(buffer, error)
		{
			if (buffer == null) Assert.fail("nothing loaded: " + error);
			else assertStreams("assets/tone.wav", buffer);

			server.stop();
			async.done();
		});
	}
	#end

	// Helpers

	/** `buffer` is a stream of the sound `fromFileStream(path)` gives **/
	private static function assertStreams(path:String, buffer:AudioBuffer, ?pos:haxe.PosInfos):Void
	{
		Assert.notNull(buffer, "no buffer for " + path, pos);
		if (buffer == null) return;

		Assert.isNull(buffer.data, path + " was decoded rather than streamed", pos);
		Assert.equals(describe(AudioBuffer.fromFileStream(path)), describe(buffer), path, pos);
	}

	/**
		A buffer's format and every sample `readSamples()` gives for it, from its first frame to its
		end, which is how a stream is compared, as it holds no samples itself.
	**/
	private static function describe(buffer:AudioBuffer):String
	{
		if (buffer == null) return "null";

		var frameSize = buffer.channels * (buffer.bitsPerSample >> 3);
		if (frameSize <= 0) return buffer.channels + " channels, " + buffer.bitsPerSample + "-bit";

		var all = new BytesBuffer();
		var chunk = Bytes.alloc(4096 * frameSize);
		var position = 0;

		while (true)
		{
			var read = buffer.readSamples(position, 4096, chunk);
			if (read <= 0) break;

			all.addBytes(chunk, 0, read * frameSize);
			position += read;

			// A sound of more than a minute is not what any of these files hold
			if (position > buffer.sampleRate * 60) break;
		}

		var samples = all.getBytes();
		return buffer.channels + " channels, " + buffer.sampleRate + " Hz, " + buffer.bitsPerSample + "-bit, " + position + " frames, crc "
			+ StringTools.hex(haxe.crypto.Crc32.make(samples), 8);
	}

	/** Runs `step` on each item in turn, each once the one before it calls `next`, then `done` **/
	private static function each<T>(items:Array<T>, step:T->(Void->Void)->Void, done:Void->Void):Void
	{
		var remaining = items.copy();

		function next():Void
		{
			if (remaining.length == 0) done();
			else step(remaining.shift(), next);
		}

		next();
	}

	/** Calls `then` once with the future's value, or null and its error **/
	private static function outcome(future:Future<AudioBuffer>, then:AudioBuffer->Dynamic->Void):Void
	{
		var done = false;

		future.onComplete(function(buffer)
		{
			if (done) return;
			done = true;
			then(buffer, null);
		}).onError(function(error)
		{
			if (done) return;
			done = true;
			then(null, error == null ? "no error given" : error);
		});
	}
	#end

	#if (js && html5 && lime_howlerjs)
	// On HTML5 a streamed sound plays through an audio element, which starts once enough of the file has downloaded,
	// where Web Audio downloads and decodes the whole file first. Other sounds stay on Web Audio.
	public function testAStreamedSoundPlaysThroughAnAudioElement():Void
	{
		var streamed = lime.media.AudioBuffer.fromFileStream("assets/tone.ogg");
		var streamedFromFiles = lime.media.AudioBuffer.fromFilesStream(["assets/tone.ogg"]);
		var whole = lime.media.AudioBuffer.fromFile("assets/tone.ogg");

		Assert.isTrue(html5(streamed), "fromFileStream() gave a Web Audio sound");
		Assert.isTrue(html5(streamedFromFiles), "fromFilesStream() gave a Web Audio sound");
		#if !force_html5_audio
		Assert.isFalse(html5(whole), "fromFile() gave an audio element");
		#end
		Assert.isNull(lime.media.AudioBuffer.fromFilesStream([]));

		for (buffer in [streamed, streamedFromFiles, whole])
			buffer.dispose();
	}

	@:timeout(10000)
	public function testLoadFromFileStreamCompletesOnceTheSoundCanPlay(async:Async):Void
	{
		lime.media.AudioBuffer.loadFromFileStream("assets/tone.ogg").onComplete(function(buffer)
		{
			Assert.isTrue(html5(buffer), "loadFromFileStream() gave a Web Audio sound");
			// The tone is 100 ms long, which the audio element knows once it can play, with the Ogg's padding (0.2 s in Chromium)
			var duration:Float = buffer.src.duration();
			Assert.isTrue(duration > 0.05 && duration < 0.5, "the stream's duration is " + duration + " s");
			buffer.dispose();
			async.done();
		}).onError(function(error)
		{
			Assert.fail("assets/tone.ogg did not load as a stream: " + error);
			async.done();
		});
	}

	@:timeout(10000)
	public function testLoadFromFileStreamOfAFileThatIsNotThereFails(async:Async):Void
	{
		lime.media.AudioBuffer.loadFromFileStream("assets/not-there.ogg").onComplete(function(buffer)
		{
			Assert.fail("a stream of a file that is not there loaded");
			async.done();
		}).onError(function(error)
		{
			Assert.pass();
			async.done();
		});
	}

	private static function html5(buffer:lime.media.AudioBuffer):Bool
	{
		return buffer != null && buffer.src != null && (untyped buffer.src._html5 : Bool);
	}
	#end
}
