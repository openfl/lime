package media;

#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks && target.threaded)
import haxe.Timer;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.BytesOutput;
import lime._internal.backend.native.NativeAudioDownload;
import lime._internal.backend.native.NativeAudioSource;
import lime._internal.backend.native.NativeCFFI;
import lime.media.AudioBuffer;
import lime.media.AudioSource;
import lime.media.openal.ALC;
import net.ScriptedServer;
import net.ScriptedServer.ScriptedResponse;
import sys.thread.Mutex;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	On native targets, `AudioBuffer.loadFromFileStream()` gives a URL's sound once enough of it has arrived, and
	sources play it while the rest downloads, as HTML5 plays a streamed sound through an audio element. A source
	never decodes up to the end of what has arrived, which a decoder would take as the end of the sound: it waits
	for more, and starts again once there is. Once all of it has arrived, the buffer knows its length and streams
	its whole bytes.

	Decoders measure a sound when they open, and some read no further than what they measured: dr_mp3 reads up to
	the end it finds, and stb_vorbis gives no more samples than the last page it finds says. A download's end can't
	be sought until all of it has arrived, and a stream whose decoder ends where the download had reached when it
	opened is opened again over what has arrived since, going on from the same frame. What plays is compared with
	what the whole sound decodes to.

	The WAVs are mono 16-bit at 22050 Hz, 44100 bytes a second, the MP3s silent frames made here, and the Ogg
	Vorbis streams tone.ogg's audio page repeated. They're sent in pieces with pauses, and the sizes a download
	opens at and keeps ahead of its decoder are set lower, so a few seconds of sound stream.
**/
@:access(lime._internal.backend.native.NativeAudioDownload)
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.media.AudioBuffer)
@:access(media.AudioBufferDecodeTest)
class AudioStreamDownloadTest extends Test
{
	#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks && target.threaded)
	private static inline var BYTES_PER_SECOND = 44100;

	private var mutex:Mutex;
	private var queued:BytesBuffer;
	private var servers:Array<ScriptedServer>;
	private var startBytes:Int;
	private var decodeMargin:Int;
	private var watched:AudioSource;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && lime_sdl_sound && lime_audio_test_hooks && target.threaded)
	public function setup():Void
	{
		mutex = new Mutex();
		queued = new BytesBuffer();
		servers = [];
		watched = null;

		startBytes = NativeAudioDownload.START_BYTES;
		decodeMargin = NativeAudioDownload.DECODE_MARGIN;
		// A WAV gives a refill's 48000 bytes from as many of the file, so the margin is more than that
		NativeAudioDownload.START_BYTES = 16 * 1024;
		NativeAudioDownload.DECODE_MARGIN = 64 * 1024;

		@:privateAccess NativeAudioSource.onTestQueue = function(source:AudioSource, bytes:Bytes, time:Float, emptied:Bool)
		{
			mutex.acquire();
			if (source == watched) queued.addBytes(bytes, 0, bytes.length);
			mutex.release();
		};
	}

	public function teardown():Void
	{
		@:privateAccess NativeAudioSource.onTestQueue = null;
		NativeAudioDownload.START_BYTES = startBytes;
		NativeAudioDownload.DECODE_MARGIN = decodeMargin;

		for (server in servers)
			server.stop();
	}

	public function testAStreamOpenedOnPartOfADownloadReadsAllOfItOnceTheRestHasArrived():Void
	{
		// Each opened where only part of the sound has arrived, and read once the rest has, though the download
		// isn't complete
		streamsWhole("WAV", tone(4), 16 * 1024, "wav");
		// dr_mp3 would read no further than the end of what had arrived
		streamsWhole("MP3", silentMP3(230), 16 * 1024, "mp3");
		#if lime_vorbis
		// The headers and a few audio pages: stb_vorbis would end at the last whole page that had arrived
		streamsWhole("Ogg Vorbis", vorbis(22050 * 10), 4096, "ogg");
		#end
	}

	@:timeout(20000)
	public function testAURLStreamIsGivenBeforeAllOfItHasArrived(async:Async):Void
	{
		// 8 s of sound, about 350 KB, sent 16 KB at a time every 0.1 s, so it takes over 2 s to arrive
		var url = serve(tone(8), 16 * 1024, 0.1);
		var started = Timer.stamp();

		AudioBuffer.loadFromFileStream(url).onComplete(function(buffer)
		{
			var given = Timer.stamp() - started;
			Assert.isTrue(given < 1.5, "the stream was given after " + round(given) + " s, where all of it takes over 2 s to arrive");
			Assert.notNull(buffer.__srcSDLSoundDownload, "the stream was given after all of it had arrived");
			Assert.isNull(buffer.data, "the sound was decoded rather than streamed");
			Assert.equals(0.0, buffer.duration, "the length was known before all of the sound had arrived");

			waitFor(function() return buffer.__srcSDLSoundBytes != null, 15, function(arrived)
			{
				Assert.isTrue(arrived, "all of the sound never arrived");
				Assert.isNull(buffer.__srcSDLSoundDownload);
				Assert.floatEquals(8000, buffer.duration, 2, "the whole sound lasts " + buffer.duration + " ms");
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("the URL did not stream: " + error);
			async.done();
		});
	}

	@:timeout(30000)
	public function testASourcePlaysAllOfASoundThatArrivesSlowerThanItPlays(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		// 4 s of sound sent at 32 KB a second, slower than its 44100 bytes a second play, so the source runs out
		// and waits for more on the way
		playsWhole(tone(4), "/sound.wav", 8 * 1024, 0.25, 1, 25, async);
	}

	@:timeout(30000)
	public function testASourcePlaysAllOfAnMP3ThatArrivesSlowerThanItPlays(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		// 6 s of a 320 kbps MP3, 40 KB a second, sent at 32 KB a second. An MP3 decoder reads ahead of what it
		// decodes, and counts the frames that have arrived when it opens.
		playsWhole(silentMP3(230), "/sound.mp3", 16 * 1024, 0.5, 1, 25, async);
	}

	#if lime_vorbis
	@:timeout(30000)
	public function testASourcePlaysAllOfAnOggVorbisSoundThatArrivesSlowerThanItPlays(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		// 10 s of Ogg Vorbis, about 18 KB, played at four times its speed, 7 KB a second, and sent at 4 KB a
		// second. It opens with a few pages, so it's opened again as the decoder reaches each end it found.
		NativeAudioDownload.START_BYTES = 4096;
		NativeAudioDownload.DECODE_MARGIN = 4096;
		playsWhole(vorbis(22050 * 10), "/sound.ogg", 1024, 0.25, 4, 25, async);
	}
	#end

	/**
		A stream played before any of it can be decoded starts, and completes once, when its data arrives. Lime started
		the source with nothing queued: OpenAL Soft stops such a source at once, and Lime starts it again once there is
		data, where MojoAL leaves it playing nothing, so the stream never played or completed (#2750). The test gives
		the download its data itself, so nothing depends on a server's pace.
	**/
	@:timeout(30000)
	public function testAStreamPlayedBeforeItHasDataStartsAndCompletesOnceItArrives(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		// What a download opens at arrives first, less than the margin a source keeps ahead of its decoder, so the
		// source has nothing it can decode when it plays. The sound, 5 s, is more than Lime's three stream buffers
		// hold, so all of it is queued only as OpenAL plays the buffers and gives them back.
		var body = tone(5);
		var opened = NativeAudioDownload.START_BYTES;
		var download = new NativeAudioDownload("/sound.wav");
		download.append(body.sub(0, opened));

		var info:Dynamic = NativeCFFI.lime_sdl_sound_download_get_info(download.handle, download.ext);

		if (info == null)
		{
			Assert.fail("the stream did not open on its first " + opened + " bytes");
			download.cancel();
			async.done();
			return;
		}

		// The buffer NativeAudioDownload.load() gives once that much has arrived
		var buffer = new AudioBuffer();
		buffer.bitsPerSample = info.bitsPerSample;
		buffer.channels = info.channels;
		buffer.sampleRate = info.sampleRate;
		buffer.__srcSDLSoundCanSeek = false;
		buffer.__srcSDLSoundDuration = 0;
		buffer.__srcSDLSoundDownload = download;

		var source = new AudioSource(buffer);
		var completions = 0;
		source.onComplete.add(function() completions++);
		watched = source;
		source.play();

		Timer.delay(function()
		{
			mutex.acquire();
			var early = queued.length;
			mutex.release();

			Assert.equals(0, completions, "the source completed before its data arrived");
			// What the test starts from, rather than what it tests
			Assert.equals(0, early, "the source queued " + early + " bytes before the rest arrived, so the test no longer starts with "
				+ "nothing it can decode: check NativeAudioDownload.DECODE_MARGIN against what arrived first");

			download.append(body.sub(opened, body.length - opened));
			download.finish();

			waitFor(function() return completions > 0, 15, function(completed)
			{
				Timer.delay(function()
				{
					mutex.acquire();
					var played = queued.getBytes();
					queued = new BytesBuffer();
					mutex.release();

					Assert.isTrue(completed, "a stream played before its data arrived never completed");
					Assert.equals(1, completions, "a stream played before its data arrived completed " + completions + " times");
					assertSame("a stream played before its data arrived", played, decode(body));
					source.dispose();
					buffer.dispose();
					async.done();
				}, 200);
			});
		}, 500);
	}

	@:timeout(20000)
	public function testASourceMadeOnceAllHasArrivedSeeksAnywhere(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		var url = serve(tone(6), 32 * 1024, 0.05);

		AudioBuffer.loadFromFileStream(url).onComplete(function(buffer)
		{
			waitFor(function() return buffer.__srcSDLSoundBytes != null, 15, function(arrived)
			{
				Assert.isTrue(arrived, "all of the sound never arrived");

				var source = new AudioSource(buffer);
				source.currentTime = 4500;
				source.play();

				Timer.delay(function()
				{
					Assert.isTrue(source.currentTime >= 4400, "a source sought to 4500 ms plays at " + source.currentTime + " ms");
					source.dispose();
					async.done();
				}, 200);
			});
		}).onError(function(error)
		{
			Assert.fail("the URL did not stream: " + error);
			async.done();
		});
	}

	@:timeout(20000)
	public function testDisposingTheBufferStopsItsDownload(async:Async):Void
	{
		// Long enough that it is still arriving when the buffer is disposed
		var server = new ScriptedServer(function(request)
		{
			var response = ScriptedResponse.bytes(200, tone(20), ["Content-Type: audio/wav"]);
			response.pieceSize = 16 * 1024;
			response.pause = 0.1;
			return response;
		});
		servers.push(server);

		AudioBuffer.loadFromFileStream(server.url("/sound.wav")).onComplete(function(buffer)
		{
			buffer.dispose();

			waitFor(function() return server.countDisconnects() > 0, 10, function(disconnected)
			{
				Assert.isTrue(disconnected, "the download went on after the buffer was disposed");
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("the URL did not stream: " + error);
			async.done();
		});
	}

	@:timeout(20000)
	public function testAURLThatIsNotASoundFails(async:Async):Void
	{
		// Longer than a stream opens at, so it is tried as more arrives, and then whole
		var page = Bytes.ofString([for (i in 0...4000) "<p>This is not a sound.</p>"].join("\n"));
		var url = serve(page, 32 * 1024, 0.02);

		AudioBuffer.loadFromFileStream(url).onComplete(function(buffer)
		{
			Assert.fail("a page that is not a sound streamed");
			async.done();
		}).onError(function(error)
		{
			Assert.pass();
			async.done();
		});
	}

	public function testTheFormatComesFromTheURLsExtension():Void
	{
		// An MP3's bytes don't say what they are, so SDL_sound is given the extension
		for (url in [
			{path: "http://localhost/sounds/theme.mp3", ext: "mp3"},
			{path: "http://localhost/theme.mp3?version=1.2", ext: "mp3"},
			{path: "http://localhost/theme.mp3#start", ext: "mp3"},
			{path: "http://localhost/theme.mp3?file=old.wav#part.ogg", ext: "mp3"},
			{path: "http://localhost/theme.mp3#part?file=old.wav", ext: "mp3"},
			{path: "http://localhost/v1.2/theme", ext: null},
			{path: "http://localhost/theme?file=old.wav", ext: null}
		])
		{
			var download = new NativeAudioDownload(url.path);
			Assert.equals(url.ext, download.ext, "the extension of " + url.path + " is " + download.ext);
			download.cancel();
		}
	}

	@:timeout(20000)
	public function testAURLStreamIsGivenOnceEnoughHasArrivedAndReportsProgressUntilThen(async:Async):Void
	{
		// Small pieces, so many arrive before the sound opens, though it could open from the first
		NativeAudioDownload.START_BYTES = 40 * 1024;
		var url = serve(tone(8), 4 * 1024, 0.05);
		var given = false;
		var furthest = 0.0;
		var late = 0;

		AudioBuffer.loadFromFileStream(url).onProgress(function(loaded, total)
		{
			if (given) late++;
			if (loaded > furthest) furthest = loaded;
		}).onComplete(function(buffer)
		{
			given = true;
			var download:NativeAudioDownload = buffer.__srcSDLSoundDownload;
			Assert.notNull(download, "the stream was given after all of it had arrived");
			if (download == null)
			{
				async.done();
				return;
			}

			var arrived = NativeCFFI.lime_sdl_sound_download_get_length(download.handle);
			Assert.isTrue(arrived >= NativeAudioDownload.START_BYTES, "the stream was given once " + arrived + " bytes had arrived");
			Assert.isTrue(furthest > 0, "no progress was reported before the stream was given");

			waitFor(function() return buffer.__srcSDLSoundBytes != null, 15, function(whole)
			{
				Assert.isTrue(whole, "all of the sound never arrived");
				Assert.equals(0, late, "progress was reported " + late + " times after the stream was given");
				Assert.isNull(download.timer, "the download still checks for more once all of it has arrived");
				buffer.dispose();
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("the URL did not stream: " + error);
			async.done();
		});
	}

	@:timeout(20000)
	public function testAnMP3WithALongTagStreamsOnceItsSoundStarts(async:Async):Void
	{
		// An ID3v2 tag of 64 KB, as one that holds a picture, before 14 s of frames: nothing can be opened from the
		// first part of it
		var frames = silentMP3(550);
		var tag = Bytes.alloc(10 + 64 * 1024);
		tag.fill(0, tag.length, 0);
		tag.blit(0, Bytes.ofString("ID3"), 0, 3);
		tag.set(3, 3);
		// The size, seven bits to a byte
		tag.set(7, (64 * 1024) >> 14);

		var body = new BytesBuffer();
		body.add(tag);
		body.add(frames);
		var url = serve(body.getBytes(), 16 * 1024, 0.05, "/sound.mp3");

		AudioBuffer.loadFromFileStream(url).onComplete(function(buffer)
		{
			Assert.notNull(buffer.__srcSDLSoundDownload, "the stream was given after all of it had arrived");
			Assert.equals(44100, buffer.sampleRate);
			Assert.equals(1, buffer.channels);
			buffer.dispose();
			async.done();
		}).onError(function(error)
		{
			Assert.fail("the URL did not stream: " + error);
			async.done();
		});
	}

	// A source that plays a sound as it downloads reads it as it was when it opened, so it is opened again to seek, also
	// once all of the sound has arrived. The first seek after that went to the start instead
	@:timeout(20000)
	public function testASourcePlayingADownloadSeeksOnceAllHasArrived(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		var url = serve(tone(8), 32 * 1024, 0.05);

		AudioBuffer.loadFromFileStream(url).onComplete(function(buffer)
		{
			Assert.notNull(buffer.__srcSDLSoundDownload, "the stream was given after all of it had arrived");
			var source = new AudioSource(buffer);
			source.play();

			// Long enough for the stream to be fed again, and find that the download has ended
			waitFor(function() return buffer.__srcSDLSoundBytes != null && source.currentTime > 1500, 15, function(arrived)
			{
				Assert.isTrue(arrived, "all of the sound never arrived");

				source.currentTime = 5000;
				var time = source.currentTime;
				Assert.isTrue(time >= 5000 && time < 5500, "a source sought to 5000 ms is at " + time + " ms");

				source.currentTime = 1000;
				time = source.currentTime;
				Assert.isTrue(time >= 1000 && time < 1500, "a source sought back to 1000 ms is at " + time + " ms");

				source.dispose();
				buffer.dispose();
				async.done();
			});
		}).onError(function(error)
		{
			Assert.fail("the URL did not stream: " + error);
			async.done();
		});
	}

	// A download that fails once its stream has been given leaves what arrived to play and to seek in, as before it
	// failed. A seek back went to the start of the sound instead
	@:timeout(20000)
	public function testADownloadThatFailsPartWayLeavesWhatArrivedToPlayAndSeek(async:Async):Void
	{
		if (!hasOutput())
		{
			async.done();
			return;
		}

		// 3 s of 8 arrive before the connection closes
		var server = new ScriptedServer(function(request)
		{
			var response = ScriptedResponse.bytes(200, tone(8), ["Content-Type: audio/wav"]);
			response.cutAfter = 3 * BYTES_PER_SECOND;
			response.pieceSize = 16 * 1024;
			response.pause = 0.05;
			return response;
		});
		servers.push(server);
		var errors = 0;

		AudioBuffer.loadFromFileStream(server.url("/sound.wav")).onComplete(function(buffer)
		{
			var download:NativeAudioDownload = buffer.__srcSDLSoundDownload;
			Assert.notNull(download, "the stream was given after the download had ended");
			if (download == null)
			{
				async.done();
				return;
			}

			var source = new AudioSource(buffer);
			var completions = 0;
			source.onComplete.add(function() completions++);
			source.play();

			waitFor(function() return download.timer == null && source.currentTime > 200, 10, function(ended)
			{
				Assert.isTrue(ended, "the download never ended");
				Assert.isNull(buffer.__srcSDLSoundBytes, "a download that failed was taken as the whole sound");
				Assert.equals(0, errors, "the stream had already been given, and then failed");

				source.currentTime = 2000;
				var time = source.currentTime;
				Assert.isTrue(time >= 2000 && time < 2500, "a source sought to 2000 ms of the 3 s that arrived is at " + time + " ms");

				waitFor(function() return completions > 0, 5, function(completed)
				{
					Assert.isTrue(completed, "the source did not complete at the end of what arrived");
					source.dispose();
					buffer.dispose();
					async.done();
				});
			});
		}).onError(function(error)
		{
			errors++;
			Assert.fail("the stream failed: " + error);
		});
	}

	// Helpers

	// Opens a stream of a download when `opened` bytes of it have arrived, adds the rest, and reads the stream to its end
	private function streamsWhole(name:String, body:Bytes, opened:Int, ext:String):Void
	{
		var download = NativeCFFI.lime_sdl_sound_download_create();
		NativeCFFI.lime_sdl_sound_download_append(download, body, 0, opened);

		var stream = NativeCFFI.lime_sdl_sound_stream_from_download(download, ext);
		Assert.notNull(stream, name + ": no stream opened");
		if (stream == null) return;

		NativeCFFI.lime_sdl_sound_download_append(download, body, opened, body.length - opened);
		assertSame(name, readAll(stream), decode(body));
		NativeCFFI.lime_sdl_sound_stream_clear(stream);
	}

	// Streams a sound sent in pieces through a source, which plays all that the whole sound decodes to
	private function playsWhole(body:Bytes, path:String, pieceSize:Int, pause:Float, pitch:Float, seconds:Float, async:Async):Void
	{
		var expected = decode(body);
		var url = serve(body, pieceSize, pause, path);

		AudioBuffer.loadFromFileStream(url).onComplete(function(buffer)
		{
			var source = new AudioSource(buffer);
			var completions = 0;
			source.onComplete.add(function() completions++);
			source.pitch = pitch;
			watched = source;
			source.play();

			waitFor(function() return completions > 0, seconds, function(completed)
			{
				Timer.delay(function()
				{
					mutex.acquire();
					var played = queued.getBytes();
					queued = new BytesBuffer();
					mutex.release();

					Assert.isTrue(completed, path + ": the source never completed");
					Assert.equals(1, completions, path + ": the source completed " + completions + " times");
					assertSame(path, played, expected);
					source.dispose();
					buffer.dispose();
					async.done();
				}, 200);
			});
		}).onError(function(error)
		{
			Assert.fail(path + ": the URL did not stream: " + error);
			async.done();
		});
	}

	private function serve(body:Bytes, pieceSize:Int, pause:Float, path:String = "/sound.wav"):String
	{
		var type = StringTools.endsWith(path, ".mp3") ? "audio/mpeg" : StringTools.endsWith(path, ".ogg") ? "audio/ogg" : "audio/wav";
		var server = new ScriptedServer(function(request)
		{
			var response = ScriptedResponse.bytes(200, body, ["Content-Type: " + type]);
			response.pieceSize = pieceSize;
			response.pause = pause;
			return response;
		});
		servers.push(server);
		return server.url(path);
	}

	private static function assertSame(name:String, actual:Bytes, expected:Bytes, ?pos:haxe.PosInfos):Void
	{
		if (actual.length != expected.length)
		{
			Assert.fail(name + ": " + actual.length + " bytes came of the sound's " + expected.length, pos);
			return;
		}

		for (i in 0...actual.length)
		{
			if (actual.get(i) != expected.get(i))
			{
				Assert.fail(name + ": byte " + i + " of " + expected.length + " differs from the whole sound's", pos);
				return;
			}
		}

		Assert.pass(null, pos);
	}

	// What SDL_sound decodes the whole sound to, as a stream of its bytes
	private static function decode(bytes:Bytes):Bytes
	{
		var stream = NativeCFFI.lime_sdl_sound_stream_from_bytes(bytes);
		if (stream == null) return Bytes.alloc(0);

		var all = readAll(stream);
		NativeCFFI.lime_sdl_sound_stream_clear(stream);
		return all;
	}

	private static function readAll(stream:lime.system.CFFIPointer):Bytes
	{
		var buffer = Bytes.alloc(64 * 1024);
		var all = new BytesBuffer();

		while (true)
		{
			var read = NativeCFFI.lime_sdl_sound_stream_read(stream, buffer, buffer.length);
			if (read <= 0) break;
			all.addBytes(buffer, 0, read);
		}

		return all.getBytes();
	}

	// Silent MPEG-1 Layer III frames, mono at 44.1 kHz and 320 kbps: a header and side information of zeros, which
	// decodes to silence, with no main data
	private static function silentMP3(frames:Int):Bytes
	{
		var frame = Bytes.alloc(1044);
		frame.fill(0, frame.length, 0);
		frame.set(0, 0xFF);
		frame.set(1, 0xFB);
		frame.set(2, 0xE0);
		frame.set(3, 0xC4);

		var output = new BytesOutput();
		for (i in 0...frames)
			output.write(frame);
		return output.getBytes();
	}

	#if lime_vorbis
	// tone.ogg's audio page repeated until the stream is `frames` long, each page given the position where its audio
	// ends as SDL_sound's stb_vorbis decodes it, which seeks by those positions. A page decodes to as much as the one
	// before it, except the first, whose first packet only starts the next.
	private static function vorbis(frames:Int):Bytes
	{
		// A last page whose position is far past its audio trims nothing
		var first = framesOf(AudioBufferDecodeTest.longVorbis(1, 1 << 30));
		var each = framesOf(AudioBufferDecodeTest.longVorbis(2, 1 << 30)) - first;
		var ends = [first];

		while (ends[ends.length - 1] < frames)
		{
			ends.push(ends[ends.length - 1] + each);
		}

		return AudioBufferDecodeTest.longVorbis(ends.length, frames, ends);
	}

	// tone.ogg is mono, 16-bit
	private static function framesOf(bytes:Bytes):Int
	{
		return Std.int(decode(bytes).length / 2);
	}
	#end

	private static function tone(seconds:Float):Bytes
	{
		return AudioBufferTest.createWAV(AudioBufferTest.tone(Std.int(seconds * BYTES_PER_SECOND / 2)));
	}

	private static function waitFor(condition:Void->Bool, seconds:Float, then:Bool->Void):Void
	{
		var end = Timer.stamp() + seconds;
		var timer = new Timer(50);
		timer.run = function()
		{
			var met = condition();

			if (met || Timer.stamp() > end)
			{
				timer.stop();
				then(met);
			}
		};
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

	private static function round(value:Float):Float
	{
		return Math.round(value * 100) / 100;
	}
	#end
}
