package media;

#if (lime_cffi && lime_openal)
import haxe.Timer;
import haxe.io.Bytes;
import lime.media.openal.AL;
import lime.media.openal.ALC;
import lime.media.openal.ALDevice;
#end
import utest.Assert;
import utest.Test;

/**
	`ALC.captureSamples(device, buffer, samples)`, new in 8.4, writes `samples` frames of the capture
	device's format into `buffer`. It passed them to `alcCaptureSamples` whatever the buffer held, so a
	buffer too short for them was written past its end (#2748).

	A call whose buffer can't hold the frames asked for is refused. It takes no samples from the device
	and writes nothing, and it says so as OpenAL says it, as OpenAL Soft does for a call for more frames
	than it holds: `ALC.getError(device)` gives `ALC.INVALID_VALUE`. The function returns nothing, as
	the C call it mirrors doesn't, where Lime's other calls that take a buffer and a length say through
	what they return that it didn't fit (`VideoDecoder`'s audio read gives 0, and `LocalSocket`'s and
	`WebSocket`'s sends give false); a caller that read until the device's count fell would otherwise
	go round for ever. A buffer that holds the frames exactly is read into, and so is one for no
	samples, with no error. A frame's size is that of the format the device was opened with: one byte a
	channel for the 8-bit formats, two for the 16-bit, and four for the 32-bit integer and float ones,
	which OpenAL Soft also captures in. A device whose format Lime doesn't know, as one opened past
	`ALC.captureOpenDevice`, is refused rather than read into unchecked. A count whose size in bytes
	wraps in 32 bits is refused too.

	Each test opens the microphone, so it runs only where `LIME_TEST_MICROPHONE` is `1`, as the
	`AudioInput` tests do; CI's Linux jobs give it a virtual one. A capture is stopped before a call, so
	the frames the device has stay as they are, and how many a call took is what it had before less what
	it has after. A buffer written past its end corrupts the process's memory, whether or not it ends it,
	so the calls that would overflow run in a copy of the application. On HashLink on Windows, where a
	copy that crashes shows a dialog, they are not run.
**/
class ALCCaptureTest extends Test
{
	#if (lime_cffi && lime_openal)
	// AL_EXT_float32, OpenAL Soft's 32-bit integer formats (inprogext.h) and AL_EXT_MCFORMATS, which Lime has no
	// constants for
	private static inline var FORMAT_MONO_FLOAT32 = 0x10010;
	private static inline var FORMAT_STEREO_FLOAT32 = 0x10011;
	private static inline var FORMAT_MONO_I32 = 0x19DB;
	private static inline var FORMAT_QUAD16 = 0x1205;

	private static inline var FREQUENCY = 22050;
	private static inline var FILL = 0xA5;

	public function new()
	{
		super();
	}

	public function testABufferThatHoldsTheFramesExactlyIsReadInto():Void
	{
		if (!canCapture()) return;

		eachFormat(function(device, name, frameSize)
		{
			var frames = 256;
			var before = available(device);
			var buffer = filled(frames * frameSize);
			ALC.captureSamples(device, buffer, frames);

			var taken = before - available(device);
			Assert.equals(frames, taken, "frames taken into a buffer of exactly " + frames + " " + name + " frames: " + taken + " of " + before);
			Assert.equals(ALC.NO_ERROR, ALC.getError(device), "the error after reading into a buffer of exactly " + frames + " " + name + " frames");
		});
	}

	public function testACallForNoSamplesTakesNone():Void
	{
		if (!canCapture()) return;

		eachFormat(function(device, name, frameSize)
		{
			var before = available(device);
			var buffer = filled(16);
			ALC.captureSamples(device, buffer, 0);

			var taken = before - available(device);
			Assert.equals(0, taken, "frames taken by a call for none, " + name + ": " + taken + " of " + before);
			Assert.equals(ALC.NO_ERROR, ALC.getError(device), "the error after a call for no frames, " + name);
			Assert.isTrue(untouched(buffer, 0), "a call for no frames wrote into the buffer, " + name);
		});
	}

	/**
		A buffer one byte short of the frames, one far too short, none at all, and a count of frames whose size
		wraps in 32 bits are refused: nothing is taken from the device, the buffer isn't written to, and each
		leaves INVALID_VALUE, read after each so that one's error isn't taken for the next's
	**/
	public function testABufferTooShortForTheFramesIsRefused():Void
	{
		if (!canCapture() || !inChild("testABufferTooShortForTheFramesIsRefused")) return;

		eachFormat(function(device, name, frameSize)
		{
			var frames = 1024;
			var before = available(device);

			var oneShort = filled(frames * frameSize - 1);
			ALC.captureSamples(device, oneShort, frames);
			assertRefused(device, before, "a buffer one byte short of " + frames + " " + name + " frames");
			Assert.isTrue(untouched(oneShort, 0), "a buffer one byte short of " + frames + " " + name + " frames was written to");

			var farShort = filled(16);
			ALC.captureSamples(device, farShort, frames);
			assertRefused(device, before, "a 16 byte buffer for " + frames + " " + name + " frames");
			Assert.isTrue(untouched(farShort, 0), "a 16 byte buffer for " + frames + " " + name + " frames was written to");

			ALC.captureSamples(device, null, frames);
			assertRefused(device, before, "no buffer for " + frames + " " + name + " frames");

			// Frames of eight bytes, whose count times their size is the frame size again once 32 bits wrap, with a
			// count that fits Neko's 31-bit integers
			if (frameSize >= 8)
			{
				var wrapping = Std.int(4294967296.0 / frameSize) + 1;
				var small = filled(16);
				ALC.captureSamples(device, small, wrapping);
				assertRefused(device, before, "a 16 byte buffer for " + wrapping + " " + name + " frames, whose size wraps in 32 bits");
				Assert.isTrue(untouched(small, 0), "a 16 byte buffer for " + wrapping + " " + name + " frames was written to");
			}
		});
	}

	/**
		A device opened past `ALC.captureOpenDevice`, whose format Lime never learned, is refused a buffer too
		short for its frames, rather than read into unchecked
	**/
	public function testADeviceWhoseFormatLimeDoesNotKnowIsRefused():Void
	{
		if (!canCapture() || !inChild("testADeviceWhoseFormatLimeDoesNotKnowIsRefused")) return;

		var handle = @:privateAccess lime._internal.backend.native.NativeCFFI.lime_alc_capture_open_device(null, FREQUENCY, AL.FORMAT_STEREO16, FREQUENCY);
		if (handle == null)
		{
			Assert.fail("the capture device could not be opened for stereo 16-bit");
			return;
		}

		var device:ALDevice = handle;
		if (!captureSome(device, "stereo 16-bit"))
		{
			ALC.captureCloseDevice(device);
			return;
		}

		var before = available(device);
		var short = filled(1024 * 4 - 1);
		ALC.captureSamples(device, short, 1024);
		assertRefused(device, before, "a buffer one byte short of 1024 stereo 16-bit frames, for a device opened past ALC.captureOpenDevice");
		Assert.isTrue(untouched(short, 0), "a buffer one byte short of 1024 stereo 16-bit frames was written to, for a device opened past ALC.captureOpenDevice");

		ALC.captureCloseDevice(device);
	}

	/**
		Whether the test goes on here: in a copy of the application, which it starts and waits for where this is
		the run itself, as a call that overflows a buffer corrupts the process. On HashLink on Windows, where a
		copy that crashes shows a dialog, it isn't run
	**/
	private static function inChild(test:String):Bool
	{
		#if (hl && windows)
		trace("A buffer too short for the frames would be written past its end, and a copy of the application can't be run on HashLink on Windows, so it wasn't tested");
		Assert.pass();
		return false;
		#elseif (sys && target.threaded && !mobile)
		if (!TestChild.isChild())
		{
			var result = TestChild.run(test);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return false;
		}
		return true;
		#else
		return true;
		#end
	}

	/** That a call took nothing from `device`, which had `before` frames, and left INVALID_VALUE **/
	private static function assertRefused(device:ALDevice, before:Int, what:String, ?pos:haxe.PosInfos):Void
	{
		var taken = before - available(device);
		Assert.equals(0, taken, "frames taken into " + what + ": " + taken + " of " + before, pos);
		Assert.equals(ALC.INVALID_VALUE, ALC.getError(device), "the error after a call refused " + what, pos);
	}

	/**
		Opens the default capture device in each format it takes, captures until it has at least 1024 frames,
		stops it, and gives it to `test` with the format's name and frame size
	**/
	private static function eachFormat(test:ALDevice->String->Int->Void):Void
	{
		var opened = 0;

		for (format in [
			{format: AL.FORMAT_MONO8, name: "mono 8-bit", frameSize: 1},
			{format: AL.FORMAT_MONO16, name: "mono 16-bit", frameSize: 2},
			{format: AL.FORMAT_STEREO8, name: "stereo 8-bit", frameSize: 2},
			{format: AL.FORMAT_STEREO16, name: "stereo 16-bit", frameSize: 4},
			{format: FORMAT_MONO_FLOAT32, name: "mono float", frameSize: 4},
			{format: FORMAT_STEREO_FLOAT32, name: "stereo float", frameSize: 8},
			{format: FORMAT_MONO_I32, name: "mono 32-bit", frameSize: 4},
			{format: FORMAT_QUAD16, name: "quad 16-bit", frameSize: 8}
		])
		{
			var device = ALC.captureOpenDevice(null, FREQUENCY, format.format, FREQUENCY);

			if (device == null)
			{
				// The float, 32-bit and quad formats are extensions
				if (format.format > AL.FORMAT_STEREO16)
				{
					trace("The capture device can't be opened for " + format.name + " here, so it wasn't tested");
				}
				else
				{
					Assert.fail("the capture device could not be opened for " + format.name);
				}
				continue;
			}

			opened++;
			if (captureSome(device, format.name)) test(device, format.name, format.frameSize);
			ALC.captureCloseDevice(device);
		}

		Assert.isTrue(opened > 0, "the capture device could not be opened in any format");
	}

	/** Captures until `device` has at least 1024 frames, stops it and clears its error, failing where it doesn't **/
	private static function captureSome(device:ALDevice, name:String):Bool
	{
		ALC.captureStart(device);
		var end = Timer.stamp() + 5;
		while (available(device) < 1024 && Timer.stamp() < end)
		{
			Sys.sleep(0.01);
		}
		ALC.captureStop(device);

		// A sound server can hand over what it had recorded for a moment after the capture stops, in fragments of some
		// 50 ms, so the count is waited on until it holds still for five looks in a row, about half a second, or a call
		// would seem to take fewer frames than it did
		var count = available(device);
		var still = 0;
		end = Timer.stamp() + 5;
		while (still < 5 && Timer.stamp() < end)
		{
			Sys.sleep(0.1);
			var now = available(device);
			if (now == count)
			{
				still++;
			}
			else
			{
				count = now;
				still = 0;
			}
		}

		if (available(device) < 1024)
		{
			Assert.fail("the capture device gave " + available(device) + " " + name + " frames in 5 s");
			return false;
		}

		if (still < 5)
		{
			Assert.fail("the capture device's count of " + name + " frames still changed 5 s after it stopped");
			return false;
		}

		ALC.getError(device);
		return true;
	}

	private static function available(device:ALDevice):Int
	{
		return ALC.getIntegerv(device, ALC.CAPTURE_SAMPLES, 1)[0];
	}

	private static function filled(length:Int):Bytes
	{
		var bytes = Bytes.alloc(length);
		bytes.fill(0, length, FILL);
		return bytes;
	}

	private static function untouched(bytes:Bytes, from:Int):Bool
	{
		for (i in from...bytes.length)
		{
			if (bytes.get(i) != FILL) return false;
		}

		return true;
	}

	private static function canCapture():Bool
	{
		if (Sys.getEnv("LIME_TEST_MICROPHONE") != "1")
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("LIME_TEST_MICROPHONE is not 1, so the microphone was not opened");
			Assert.pass();
			return false;
		}

		return true;
	}
	#else
	public function new()
	{
		super();
	}

	public function testCaptureIsNativeOnly():Void
	{
		Assert.pass();
	}
	#end
}
