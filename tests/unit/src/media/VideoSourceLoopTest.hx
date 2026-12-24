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
