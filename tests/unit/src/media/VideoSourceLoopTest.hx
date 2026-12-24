package media;

#if (sys && lime_cffi && !macro)
import haxe.Timer;
import lime._internal.backend.native.NativeVideoSource;
import lime.media.VideoFrame;
import lime.media.VideoSource;
import utest.Assert;
import utest.Async;
#end
import utest.Test;

/**
	A video that loops, stops, fails or is let go of part way, and what it reports of itself after. The next loop's
	decoder opens ahead of the end and its sound is queued before this loop's picture has ended, so each of these can
	come between two loops. The tests run the application's loop, and pass with an audio output or without one.
**/
@:access(lime._internal.backend.native.NativeVideoSource)
@:access(lime.media.VideoDecoder)
@:access(lime.media.VideoSource)
class VideoSourceLoopTest extends Test
{
	#if (sys && lime_cffi && !macro)
	private static inline var PATH = "assets/video.mp4";
	private static inline var SILENT_PATH = "assets/video-noaudio.mp4";
	private static inline var TIMEOUT = 15.0;

	private var frame:VideoFrame;
	private var videos:Array<VideoSource> = [];
	#end

	public function new()
	{
		super();
	}

	#if (sys && lime_cffi && !macro)
	public function setup():Void
	{
		frame = new VideoFrame();
	}

	public function teardown():Void
	{
		for (video in videos) video.dispose();
		videos = [];
	}

	@:timeout(40000)
	public function testAVideoPlaysOnceMoreForEachLoopAndCompletesOnce(async:Async):Void
	{
		var video = open(SILENT_PATH, async);
		if (video == null) return;

		var completions = 0;
		var passes = 1;
		var last = 0;
		video.onComplete.add(function() completions++);
		video.loops = 2;
		video.play();

		play(video, function()
		{
			var time = video.currentTime;
			if (time < last - video.length / 2) passes++;
			last = time;
			return completions > 0;
		}, TIMEOUT * 2, function(done)
		{
			Assert.isTrue(done, "the video never completed, at " + video.currentTime + " ms of pass " + passes);
			Assert.equals(3, passes, "a video with 2 loops played " + passes + " times");
			Assert.equals(0, video.loops);
			Assert.isFalse(video.playing);
			Assert.isTrue(Math.abs(video.currentTime - video.length) < 50, "completed at " + video.currentTime + " ms of " + video.length);

			Timer.delay(function()
			{
				Assert.equals(1, completions, "onComplete was dispatched " + completions + " times");
				async.done();
			}, 200);
		});
	}

	// The next loop's sound is queued before this one's picture ends, and a video told not to loop then completed only
	// once all of the next loop's sound had played, over a still picture
	@:timeout(40000)
	public function testAVideoToldNotToLoopNearItsEndCompletesAtItsEnd(async:Async):Void
	{
		var video = open(PATH, async);
		if (video == null) return;

		var completions = 0;
		video.onComplete.add(function() completions++);
		video.gain = 0;
		video.loops = 1;
		video.currentTime = 1000;
		video.play();

		var backend = video.__backend;
		play(video, function()
		{
			return backend.loopDecoder != null && (backend.handle == null || backend.audioDecoder == backend.loopDecoder);
		}, TIMEOUT, function(opened)
		{
			Assert.isTrue(opened, "the next loop was not opened before the end, at " + video.currentTime + " ms");

			var left = video.length - video.currentTime;
			var started = Timer.stamp();
			video.loops = 0;

			play(video, function() return completions > 0, TIMEOUT, function(completed)
			{
				var took = Math.round((Timer.stamp() - started) * 1000);
				Assert.isTrue(completed, "the video never completed");
				Assert.isTrue(took < left + StrictTiming.atMost(300, 1000), "the video completed after " + took + " ms, with " + left + " ms left to play");
				Assert.isFalse(video.playing);

				// And plays again from its start
				video.play();
				play(video, function() return video.currentTime > 0, TIMEOUT, function(_)
				{
					Assert.isTrue(video.playing && video.currentTime < 1000, "played again from " + video.currentTime + " ms");
					async.done();
				});
			});
		});
	}

	@:timeout(30000)
	public function testAVideoLetGoOfInItsSecondLoopReportsNothing(async:Async):Void
	{
		var video = open(PATH, async);
		if (video == null) return;

		var first = video.__backend.decoder;
		video.gain = 0;
		video.loops = 1;
		video.currentTime = 1500;
		video.play();

		play(video, function() return video.__backend.decoder != first, TIMEOUT, function(looped)
		{
			Assert.isTrue(looped, "the video did not go on to its next loop, at " + video.currentTime + " ms");
			video.dispose();
			assertNothingOpen(video, "a disposed video");
			async.done();
		});
	}

	@:timeout(30000)
	public function testAVideoThatFailsToOpenReportsNothingOfTheLastOne(async:Async):Void
	{
		var video = open(PATH, async);
		if (video == null) return;

		Assert.isTrue(video.bytesTotal > 0);
		Assert.isFalse(video.open("assets/missing.mp4"));
		assertNothingOpen(video, "a video that failed to open");
		async.done();
	}

	@:timeout(30000)
	public function testAVideoFromBytesIsAsLongAsItsBytes(async:Async):Void
	{
		var bytes = sys.io.File.getBytes(lime.media.VideoDecoder.__resolvePath(PATH));
		var video = open(PATH, async);
		if (video == null) return;

		Assert.isTrue(video.openBytes(bytes));
		Assert.equals(bytes.length, Std.int(video.bytesTotal));
		Assert.equals(bytes.length, Std.int(video.bytesLoaded));
		async.done();
	}

	@:timeout(30000)
	public function testStoppingReturnsToTheFirstFrame(async:Async):Void
	{
		var video = open(PATH, async);
		if (video == null) return;

		video.gain = 0;
		video.play();

		play(video, function() return video.currentTime > 400, TIMEOUT, function(played)
		{
			Assert.isTrue(played, "the video did not play");
			video.stop();
			Assert.isFalse(video.playing);
			Assert.equals(0, video.currentTime);

			var read = false;
			waitUntil(function() return read = video.readFrame(frame), TIMEOUT, function(_)
			{
				Assert.isTrue(read, "no frame came once the video had stopped");
				Assert.isTrue(frame.time < 0.04, "the frame shown once stopped is at " + frame.time + " s");
				Assert.equals(0, video.currentTime);
				async.done();
			});
		});
	}

	// Playback stops where a stream can't be decoded, reported once, and playing again tries again from there
	@:timeout(30000)
	public function testAVideoThatCannotBeDecodedPausesAndIsReportedOnce(async:Async):Void
	{
		var video = open(PATH, async);
		if (video == null) return;

		var errors:Array<String> = [];
		var completions = 0;
		video.onError.add(function(message) errors.push(message));
		video.onComplete.add(function() completions++);
		video.gain = 0;
		video.play();

		play(video, function() return video.currentTime > 400, TIMEOUT, function(_)
		{
			// What a read that fails leaves
			video.__backend.decoder.error = true;

			var stopped = -1;
			var until = Timer.stamp() + 0.3;
			play(video, function() return Timer.stamp() > until, TIMEOUT, function(_)
			{
				stopped = video.currentTime;
				Assert.equals(1, errors.length, "the error was reported " + errors.length + " times");
				Assert.isTrue(errors.length > 0 && errors[0].indexOf(PATH) > -1, "the error doesn't name the video: " + errors);
				Assert.isFalse(video.playing);
				Assert.isTrue(stopped >= 400 && stopped < 1500, "the video stopped at " + stopped + " ms");

				video.play();
				Assert.isTrue(video.playing, "the video did not play again");
				Assert.isTrue(Math.abs(video.currentTime - stopped) < 50, "played again from " + video.currentTime + " ms, having stopped at " + stopped);

				play(video, function() return completions > 0, TIMEOUT, function(completed)
				{
					Assert.isTrue(completed, "the video did not play on to its end");
					Assert.equals(1, errors.length);
					async.done();
				});
			});
		});
	}

	@:timeout(30000)
	public function testDropLateFramesIsKeptForTheNextLoop(async:Async):Void
	{
		var video = open(SILENT_PATH, async);
		if (video == null) return;

		var backend = video.__backend;
		video.loops = 1;
		video.dropLateFrames = false;
		video.play();

		play(video, function() return backend.loopDecoder != null, TIMEOUT, function(opened)
		{
			Assert.isTrue(opened, "the next loop was not opened");
			if (opened)
			{
				Assert.isFalse(backend.loopDecoder.dropLateFrames, "the next loop skips late frames, which was turned off");
				video.dropLateFrames = true;
				Assert.isTrue(backend.loopDecoder.dropLateFrames, "the next loop keeps late frames, though skipping them was turned on");
				Assert.isTrue(backend.decoder.dropLateFrames);
			}
			async.done();
		});
	}

	#if lime_threads
	// The thread that opens and closes loops ends once it has had nothing to do for a while, and starts again
	@:timeout(60000)
	public function testTheLoopThreadEndsOnceIdleAndStartsAgain(async:Async):Void
	{
		var video = open(SILENT_PATH, async);
		if (video == null) return;

		var first = video.__backend.decoder;
		video.loops = 1;
		video.play();

		play(video, function() return video.__backend.decoder != first, TIMEOUT, function(looped)
		{
			Assert.isTrue(looped, "the video did not go on to its next loop");
			video.dispose();

			waitUntil(function() return !NativeVideoSource.loopThreadStarted, 12, function(ended)
			{
				Assert.isTrue(ended, "the loop thread was kept running with nothing to do");
				Assert.equals(0, NativeVideoSource.retiredDecoders.length, "decoders were left to close");
				Assert.isNull(first.source, "the first loop's decoder was never closed");

				var next = open(SILENT_PATH, async);
				if (next == null) return;
				first = next.__backend.decoder;
				next.loops = 1;
				next.play();

				play(next, function() return next.__backend.decoder != first, TIMEOUT, function(loopedAgain)
				{
					Assert.isTrue(loopedAgain, "a video played after the loop thread had ended did not go on to its next loop");
					async.done();
				});
			});
		});
	}
	#end

	// Helpers

	private static function assertNothingOpen(video:VideoSource, what:String, ?pos:haxe.PosInfos):Void
	{
		Assert.isFalse(video.playing, what + " is playing", pos);
		Assert.isNull(video.source, null, pos);
		Assert.equals(0, video.currentTime, what + " is at " + video.currentTime + " ms", pos);
		Assert.equals(0, video.length, null, pos);
		Assert.equals(0, video.width, null, pos);
		Assert.equals(0, video.height, null, pos);
		Assert.equals(0.0, video.frameRate, null, pos);
		Assert.equals(0, video.droppedFrames, null, pos);
		Assert.equals(0.0, video.bytesTotal, what + " still has " + video.bytesTotal + " bytes", pos);
		Assert.equals(0.0, video.bytesLoaded, null, pos);
	}

	/** Opens a video, or ends the test, passing, where it can't be decoded **/
	private function open(path:String, async:Async):VideoSource
	{
		var video = new VideoSource(path);
		videos.push(video);
		if (video.source != null) return video;

		if (VideoSupport.decoderExpected())
		{
			Assert.fail(path + " did not open");
		}
		else
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("Cannot decode H.264 here, so " + path + " was not played");
			Assert.pass();
		}

		async.done();
		return null;
	}

	/** Reads frames of `video`, as an application does each time it renders, until `condition` holds **/
	private function play(video:VideoSource, condition:Void->Bool, seconds:Float, then:Bool->Void):Void
	{
		waitUntil(function()
		{
			video.readFrame(frame);
			return condition();
		}, seconds, then);
	}

	private static function waitUntil(condition:Void->Bool, seconds:Float, then:Bool->Void):Void
	{
		var end = Timer.stamp() + seconds;
		var timer = new Timer(10);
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
	#end
}
