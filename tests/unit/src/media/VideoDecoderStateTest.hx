package media;

import utest.Assert;
import utest.Test;
#if (neko && lime_cffi && !macro)
import haxe.io.Bytes;
import lime.media.VideoDecoder;
import lime.media.VideoFrame;
import lime.media.VideoFrameFormat;
#end

/**
	What `VideoDecoder` tells of a video that ends, breaks off, is sought, closed and opened again. A decoder that gives
	each answer when asked to stands in for the platform's, which only Neko lets a test replace.
**/
class VideoDecoderStateTest extends Test
{
	#if (neko && lime_cffi && !macro)
	private static inline var END = -1;
	private static inline var ERROR = -2;

	private var decoder:VideoDecoder;
	private var frame:VideoFrame;
	private var platform:FakeVideoPlatform;

	public function setup():Void
	{
		platform = new FakeVideoPlatform();
		decoder = new VideoDecoder();
		frame = new VideoFrame();
	}

	public function teardown():Void
	{
		decoder.close();
		platform.restore();
	}

	public function testAStreamThatEndsIsCompleteWithoutAnError():Void
	{
		Assert.isTrue(decoder.open("video://test"));
		platform.audio = END;
		platform.video = END;

		Assert.equals(0, decoder.readAudio(Bytes.alloc(16), 0, 16));
		Assert.isTrue(decoder.audioComplete);
		Assert.isFalse(decoder.videoComplete);
		Assert.isFalse(decoder.readFrame(frame));
		Assert.isTrue(decoder.videoComplete);
		Assert.isFalse(decoder.error);
	}

	public function testAStreamThatBreaksOffIsAnErrorUntilASeek():Void
	{
		for (audio in [true, false])
		{
			Assert.isTrue(decoder.open("video://test"));
			Assert.isFalse(decoder.error);

			if (audio)
			{
				platform.audio = ERROR;
				Assert.equals(0, decoder.readAudio(Bytes.alloc(16), 0, 16));
			}
			else
			{
				platform.video = ERROR;
				Assert.isFalse(decoder.readFrame(frame));
			}

			Assert.isTrue(decoder.error);
			Assert.equals(audio, decoder.audioComplete);
			Assert.equals(!audio, decoder.videoComplete);

			// One that can't be moved is left as it was
			platform.seeks = false;
			Assert.isFalse(decoder.seek(1));
			Assert.isTrue(decoder.error);

			platform.seeks = true;
			platform.audio = 0;
			platform.video = 0;
			Assert.isTrue(decoder.seek(1));
			Assert.isFalse(decoder.error);
			Assert.isFalse(decoder.audioComplete);
			Assert.isFalse(decoder.videoComplete);
		}
	}

	public function testClosingForgetsTheVideo():Void
	{
		platform.info.audioUnsupported = true;
		platform.info.videoUnsupported = true;
		platform.info.pixelAspectRatio = 2.0;
		platform.info.rotation = 90;
		Assert.isTrue(decoder.open("video://test"));
		Assert.isTrue(decoder.audioUnsupported);
		Assert.isTrue(decoder.videoUnsupported);
		Assert.equals("2x8", decoder.displayWidth + "x" + decoder.displayHeight);
		platform.video = ERROR;
		decoder.readFrame(frame);

		decoder.close();
		Assert.isFalse(decoder.audioUnsupported);
		Assert.isFalse(decoder.videoUnsupported);
		Assert.isFalse(decoder.error);
		Assert.isTrue(decoder.audioComplete);
		Assert.isTrue(decoder.videoComplete);
		Assert.isFalse(decoder.hasAudio);
		Assert.isFalse(decoder.hasVideo);
		Assert.isNull(decoder.source);
		Assert.equals("0x0", decoder.displayWidth + "x" + decoder.displayHeight);
		Assert.isFalse(decoder.seek(0), "a closed video was sought");
		Assert.equals(0.0, decoder.audioTime);
	}

	public function testAVideoThatDoesNotOpenLeavesNothingOfTheLast():Void
	{
		Assert.isTrue(decoder.open("video://test"));
		platform.info = null;
		Assert.isFalse(decoder.open("video://other"));
		Assert.isNull(decoder.source);
		Assert.isFalse(decoder.hasVideo);
		Assert.isTrue(decoder.videoComplete);
		Assert.equals(0, decoder.width);
	}

	// A native library from before a detail was added leaves it out, and one that is no shape at all is taken as square
	public function testDetailsThatAreMissingOrWrongHaveTheirDefaults():Void
	{
		for (ratio in ([null, 0.0, -1.0] : Array<Null<Float>>))
		{
			if (ratio != null) platform.info.pixelAspectRatio = ratio;
			Assert.isTrue(decoder.open("video://test"));
			Assert.equals(1.0, decoder.pixelAspectRatio);
			Assert.equals(0, decoder.rotation);
			Assert.isFalse(decoder.audioUnsupported);
			Assert.isFalse(decoder.videoUnsupported);
			Assert.equals("4x2", decoder.displayWidth + "x" + decoder.displayHeight);
		}
	}

	public function testDropLateFramesIsKeptFromOneVideoToTheNext():Void
	{
		decoder.dropLateFrames = false;
		decoder.open("video://test");
		Assert.equals("false", platform.drops.join(" "));

		decoder.dropLateFrames = false;
		decoder.open("video://other");
		Assert.equals("false", platform.drops.join(" "));

		decoder.dropLateFrames = true;
		Assert.equals("false true", platform.drops.join(" "));
	}

	public function testFramesDroppedAreCountedFromOpening():Void
	{
		decoder.open("video://test", RGBA);
		platform.video = 32;
		platform.frame[1] = 7;
		platform.frame[5] = 32;
		Assert.isTrue(decoder.readFrame(frame));
		Assert.equals(7, decoder.droppedFrames);
		Assert.equals(32, frame.data.length);
		Assert.equals(32, frame.length);
		Assert.equals(VideoFrameFormat.RGBA, frame.format);
		#if (lime_opengl || lime_opengles)
		Assert.isNull(frame.texture);
		#end

		decoder.open("video://test");
		Assert.equals(0, decoder.droppedFrames);
	}
	#else
	public function testTheDecoderIsReplacedOnlyOnNeko():Void
	{
		Assert.pass();
	}
	#end
}

#if (neko && lime_cffi && !macro)
private class FakeVideoPlatform
{
	/** What the next read of the sound gives **/
	public var audio:Int = 0;
	public var drops:Array<Bool> = [];
	/** The details of the frame, in the order the native decoder writes them **/
	public var frame:Array<Float> = [for (i in 0...9) 0.0];
	public var info:Dynamic = {audioChannels: 2, audioSampleRate: 48000, duration: 2.0, frameRate: 30.0, hasAudio: true, hasVideo: true, height: 2, width: 4};
	public var seeks:Bool = true;
	/** What the next read of a frame gives **/
	public var video:Int = 0;

	private var cffi:Class<Dynamic> = Type.resolveClass("lime._internal.backend.native.NativeCFFI");
	private var real:Map<String, Dynamic> = new Map();

	public function new()
	{
		replace("create", function():Dynamic return {});
		replace("close", function(handle:Dynamic):Void {});
		replace("open", function(handle:Dynamic, path:String, hardware:Bool, format:Int):Dynamic return info);
		replace("get_audio_time", function(handle:Dynamic):Float return 1.5);
		replace("read_audio", function(handle:Dynamic, buffer:Dynamic, position:Int, length:Int):Int return audio);
		replace("read_frame", function(handle:Dynamic, buffer:Dynamic, position:Int, length:Int, time:Float):Int
		{
			return video > length ? -3 : video;
		});
		replace("read_frame_info", function(handle:Dynamic, buffer:Bytes):Bool
		{
			for (i in 0...frame.length) buffer.setDouble(i * 8, frame[i]);
			return true;
		});
		replace("seek", function(handle:Dynamic, time:Float, accurate:Bool):Bool return seeks);
		replace("set_drop_late_frames", function(handle:Dynamic, value:Bool):Void drops.push(value));
	}

	public function restore():Void
	{
		for (name in real.keys()) Reflect.setField(cffi, name, real.get(name));
	}

	private function replace(name:String, method:Dynamic):Void
	{
		name = "lime_video_decoder_" + name;
		real.set(name, Reflect.field(cffi, name));
		Reflect.setField(cffi, name, method);
	}
}
#end
