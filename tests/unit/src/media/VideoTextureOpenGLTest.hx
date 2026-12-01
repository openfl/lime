package media;

#if (lime_cffi && !macro)
import haxe.Timer;
import lime.app.Application;
import lime.graphics.opengl.GLTexture;
import lime.media.VideoDecoder;
import lime.media.VideoFrame;
import lime.media.VideoFrameFormat;
import lime.ui.Window;
#end
import utest.Assert;
import utest.Test;

/**
	Texture frames of assets/video.mp4, read with one window's context current
	and then another's. Lime's windows share their textures with the main
	window's, so a decoder can keep its textures whichever window reads it.

	The name matches the OpenGLTest pattern, which CI runs with an OpenGL
	context.
**/
class VideoTextureOpenGLTest extends Test
{
	private static inline var PATH = "assets/video.mp4";
	private static inline var FRAMES = 24;
	private static inline var TIMEOUT = 15;

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && (lime_opengl || lime_opengles))
	public function testReadingUnderAnotherWindowKeepsTheDecodersTextures():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var other = createWindow();
		if (other == null || other.context == null || other.context.gl == null) return;

		// The textures a decoder uses when one context reads every frame
		makeCurrent(main);
		var alone = readTextures([main]);
		if (alone == null) return;

		// Every frame read under the other window's context than the last
		var alternating = readTextures([main, other]);
		if (alternating == null) return;

		makeCurrent(main);
		Assert.isTrue(alternating.length <= alone.length,
			"read under two windows, the decoder used " + alternating.length + " textures, against " + alone.length + " under one");

		// The textures it gave are deleted when it closes, wherever they were read
		var gl = main.context.gl;
		for (texture in alternating) Assert.isFalse(gl.isTexture(texture), "texture " + @:privateAccess texture.id + " is still alive");
	}

	public function testTextureFramesShowWhatColorFramesDo():Void
	{
		// The GPU converts texture frames, so they are compared with the frames Lime converts, near enough,
		// rather than byte for byte. The texture frames are read back and their decoder closed before the
		// color frames are read, so only one decoder is open at a time.
		var main = getMainWindow();
		if (main == null) return;

		// Without a GPU, Media Foundation's textures, whose pixels these are about, aren't made. The context says
		// so, whether software OpenGL was forced with LIME_SOFTWARE_GL or fallen back to. The frames' times are
		// still compared there, where a frame Direct3D couldn't convert was once lost and every frame after came one late
		var software = #if windows !main.context.attributes.hardware #else false #end;

		makeCurrent(main);
		var gl = main.context.gl;
		var decoder = VideoDecoder.isSupported ? VideoDecoder.fromFile(PATH, VideoFrameFormat.TEXTURE) : null;

		if (decoder == null)
		{
			trace("Cannot decode H.264 here, so texture frames were not tested");
			Assert.pass();
			return;
		}

		decoder.dropLateFrames = false;
		var frame = new VideoFrame();
		var textures:Array<{time:Float, pixels:lime.utils.UInt8Array}> = [];
		var readable = true;

		for (i in 0...6)
		{
			if (!nextFrame(decoder, frame) || frame.texture == null) break;

			if (software)
			{
				textures.push({time: frame.time, pixels: null});
				continue;
			}

			var pixels = new lime.utils.UInt8Array(frame.width * frame.height * 4);
			var framebuffer = gl.createFramebuffer();
			gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
			gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, frame.texture, 0);
			readable = gl.checkFramebufferStatus(gl.FRAMEBUFFER) == gl.FRAMEBUFFER_COMPLETE;
			if (readable) gl.readPixels(0, 0, frame.width, frame.height, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
			gl.bindFramebuffer(gl.FRAMEBUFFER, null);
			gl.deleteFramebuffer(framebuffer);

			if (!readable) break;
			textures.push({time: frame.time, pixels: pixels});
		}

		makeCurrent(main);
		decoder.close();

		if (textures.length == 0)
		{
			trace("The decoder gives no texture frames here" + (readable ? "" : " that a framebuffer can read") + ", so they were not tested");
			Assert.pass();
			return;
		}

		var color = VideoDecoder.fromFile(PATH, VideoFrameFormat.RGBA);
		if (color == null)
		{
			Assert.fail("the video decoded as texture frames but not as RGBA");
			return;
		}

		color.dropLateFrames = false;
		var reference = new VideoFrame();

		for (i in 0...textures.length)
		{
			if (!nextFrame(color, reference)) break;
			Assert.equals(textures[i].time, reference.time, "the texture and color frames are not the same frame");
			if (software) continue;

			// Row 0 of a texture read back is whichever row the texture holds first
			var flipped = difference(textures[i].pixels, reference, true) < difference(textures[i].pixels, reference, false);
			var mean = difference(textures[i].pixels, reference, flipped);
			Assert.isTrue(mean < 3, "frame " + i + " differs from the color frame by " + mean + " a channel on average" + (flipped ? ", upside down" : ""));
		}

		color.close();
		if (software) trace("OpenGL is in software here, so only the times of texture frames were tested");
	}

	/** The mean difference a channel between the texture's pixels and the color frame's, over every fourth pixel **/
	private static function difference(pixels:lime.utils.UInt8Array, frame:VideoFrame, flipped:Bool):Float
	{
		var total = 0.0;
		var count = 0;

		for (y in 0...frame.height)
		{
			if (y % 2 == 1) continue;
			var row = flipped ? frame.height - 1 - y : y;

			for (x in 0...frame.width)
			{
				if (x % 2 == 1) continue;
				for (channel in 0...3)
				{
					var a:Int = pixels[(row * frame.width + x) * 4 + channel];
					var b:Int = frame.data[(y * frame.width + x) * 4 + channel];
					total += a > b ? a - b : b - a;
					count++;
				}
			}
		}

		return Math.round(total / count * 100) / 100;
	}

	// Reads FRAMES texture frames, making each window's context current in turn,
	// and returns the textures that the frames used
	private static function readTextures(windows:Array<Window>):Array<GLTexture>
	{
		makeCurrent(windows[0]);
		var decoder = VideoDecoder.isSupported ? VideoDecoder.fromFile(PATH, VideoFrameFormat.TEXTURE) : null;

		if (decoder == null)
		{
			trace("Cannot decode H.264 here, so texture frames were not tested");
			Assert.pass();
			return null;
		}

		var frame = new VideoFrame();
		var textures:Array<GLTexture> = [];

		for (i in 0...FRAMES)
		{
			makeCurrent(windows[i % windows.length]);
			if (!nextFrame(decoder, frame)) break;

			if (frame.texture == null)
			{
				makeCurrent(windows[0]);
				decoder.close();

				if (i > 0)
				{
					Assert.fail("frame " + i + " has no texture");
					return null;
				}

				trace("The decoder gives no texture frames here, so they were not tested");
				Assert.pass();
				return null;
			}

			if (textures.indexOf(frame.texture) < 0) textures.push(frame.texture);
		}

		makeCurrent(windows[0]);
		decoder.close();
		return textures;
	}

	private static function nextFrame(decoder:VideoDecoder, frame:VideoFrame):Bool
	{
		var start = Timer.stamp();

		while (!decoder.readFrame(frame))
		{
			if (decoder.videoComplete || Timer.stamp() - start > TIMEOUT) return false;
			Sys.sleep(0.001);
		}

		return true;
	}

	#if (sys && target.threaded)
	// When a texture frame couldn't be used in the current context, the decoder fell back to frames in memory by seeking
	// back to it, ignoring whether the seek worked, so a source that can't seek, such as a live stream, ended in an
	// error. In ANGLE builds, and with an OpenGL that can't take Media Foundation's textures, every video decoded on the
	// GPU falls back at its first frame (#2593). Where the textures are used, the test passes as it is
	public function testATextureVideoThatCannotSeekKeepsPlaying():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		makeCurrent(main);

		if (!VideoDecoder.isSupported)
		{
			trace("Cannot decode H.264 here, so texture frames were not tested");
			Assert.pass();
			return;
		}

		var server = new media.VideoNetworkTest.StallingServer(@:privateAccess VideoNetworkTest.streamable(@:privateAccess VideoNetworkTest.readAsset(PATH)));
		server.stalls = false;
		server.ranges = false;
		var decoder = new VideoDecoder();

		if (!decoder.open(server.url, VideoFrameFormat.TEXTURE))
		{
			Assert.fail("Cannot open " + server.url + " for texture frames");
			server.stop();
			return;
		}

		var frame = new VideoFrame();
		var read = 0;
		var end = Timer.stamp() + TIMEOUT;

		while (read < FRAMES && !decoder.error && !decoder.videoComplete && Timer.stamp() < end)
		{
			if (decoder.readFrame(frame))
			{
				read++;
			}
			else
			{
				Sys.sleep(0.001);
			}
		}

		var failed = decoder.error;
		decoder.close();
		server.stop();

		Assert.isFalse(failed, "a texture video from a stream that can't seek ended in an error after " + read + " frames");
		Assert.equals(FRAMES, read, "frames read from a texture video from a stream that can't seek");
	}
	#end

	#if sys
	// Reading texture frames with no OpenGL context current crashed the application on Windows, where it should give
	// no frame (#2715). It runs in a copy of the application, before it makes a window or a context, so not on Android
	// or iOS, where an application can't start a process of itself
	#if !mobile
	public function testReadingTextureFramesWithoutAContextDoesNotCrash():Void
	{
		if (!VideoDecoder.isSupported)
		{
			Assert.pass();
			return;
		}

		var result = @:privateAccess AudioBufferDecodeTest.runChildProcess(CHILD_WITHOUT_CONTEXT, "1", "texture ");
		Assert.isFalse(StringTools.startsWith(result, "no answer"), "reading texture frames with no OpenGL context ended the application: " + result);
	}
	#end

	private static inline var CHILD_WITHOUT_CONTEXT = "LIME_TEST_TEXTURE_WITHOUT_CONTEXT";

	/** Whether this is a copy of the application started to read texture frames before it has a context **/
	public static function isChildWithoutContext():Bool
	{
		var mode = Sys.getEnv(CHILD_WITHOUT_CONTEXT);
		return mode != null && mode != "";
	}

	/** In the copy, before the application exists: reads texture frames, and writes "texture " and how many it read **/
	public static function runChildWithoutContext():Void
	{
		var decoder = VideoDecoder.fromFile(@:privateAccess VideoDecoder.__resolvePath(PATH), VideoFrameFormat.TEXTURE);
		var result = "not opened";

		if (decoder != null)
		{
			var frame = new VideoFrame();
			var read = 0;
			var end = Timer.stamp() + 5;

			while (read < FRAMES && !decoder.error && !decoder.videoComplete && Timer.stamp() < end)
			{
				if (decoder.readFrame(frame)) read++ else Sys.sleep(0.001);
			}

			result = read + " frames, error " + decoder.error;
			decoder.close();
		}

		var stdout = Sys.stdout();
		stdout.writeString("texture " + result + "
");
		stdout.flush();
	}
	#end

	private static function getMainWindow():Window
	{
		// The first window created becomes the application's own
		if (Application.current.window == null) createWindow();

		var window = Application.current.window;

		if (window == null || window.context == null || window.context.gl == null)
		{
			trace("There is no OpenGL context here, so texture frames were not tested");
			Assert.pass();
			return null;
		}

		return window;
	}

	private static function createWindow():Window
	{
		// Left open, hidden, as closing the last window of the application ends it
		return Application.current.createWindow({width: 64, height: 64, hidden: true, title: "VideoTextureOpenGLTest", context: {type: OPENGL}});
	}

	private static function makeCurrent(window:Window):Void
	{
		@:privateAccess lime._internal.backend.native.NativeCFFI.lime_window_context_make_current(window.__backend.handle);
	}
	#end
}
