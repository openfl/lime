package media;

#if (lime_cffi && lime_openal && !macro)
import haxe.PosInfos;
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.media.openal.ALC;
import lime.media.openal.ALContext;
import lime.media.openal.ALDevice;
import lime.utils.UInt8Array;
import utest.Assert;
#end

/**
	A device and a context of a test's own. OpenAL keeps its listener, its
	global state and its sources in the context, so a test that starts in a new
	one starts from the defaults the specification gives, whatever the suites
	before it left behind, and leaves the application's context as it was.
**/
class OpenALSandbox
{
	#if (lime_cffi && lime_openal && !macro)
	public static inline var SAMPLE_RATE = 22050;

	public var context(default, null):ALContext;
	public var device(default, null):ALDevice;

	private var ownsDevice:Bool;
	private var previous:ALContext;

	private function new() {}

	/**
		Opens the default device again and makes a new context on it current.
		Where the device can't be opened a second time, the new context is made
		on the application's own device: SDL plays through only one output at a
		time with its dummy and disk drivers, and MojoAL opens its output when
		the first context is made. Returns null where there is no audio output.

		A test deletes the sources it makes: on the application's device,
		MojoAL lets go of a source's `AL_BUFFER` only as the source is deleted,
		not as its context is, so a buffer a source kept would stay on the
		device for the rest of the run.
	**/
	public static function open(attributes:Array<Int> = null):OpenALSandbox
	{
		var previous = ALC.getCurrentContext();
		if (previous == null) return null;

		var ownsDevice = true;
		var device = ALC.openDevice();
		var context = device != null ? ALC.createContext(device, attributes) : null;

		if (context == null)
		{
			if (device != null) ALC.closeDevice(device);

			ownsDevice = false;
			device = ALC.getContextsDevice(previous);
			context = device != null ? ALC.createContext(device, attributes) : null;
			if (context == null) return null;
		}

		var sandbox = new OpenALSandbox();
		sandbox.ownsDevice = ownsDevice;
		sandbox.previous = previous;
		sandbox.device = device;
		sandbox.context = context;

		ALC.makeContextCurrent(context);
		AL.getError();
		return sandbox;
	}

	public function close():Void
	{
		ALC.makeContextCurrent(previous);
		ALC.destroyContext(context);
		if (ownsDevice) ALC.closeDevice(device);
	}

	/**
		Whether OpenAL here is OpenAL Soft, which Lime builds for Windows, macOS,
		Linux and Android. Static desktop builds, Switch and WinRT take MojoAL in
		its place, and iOS and tvOS Apple's OpenAL, which differ from it where
		OpenAL 1.1 leaves a choice to the implementation, or check less than it
		asks. A test of what OpenAL Soft does, `what`, that finds another OpenAL
		says so and passes, as utest takes a warning as a failure.
	**/
	public static function isOpenALSoft(what:String, ?pos:PosInfos):Bool
	{
		#if lime_openalsoft
		return true;
		#else
		haxe.Log.trace("This checks OpenAL Soft's " + what + ", and " + IMPLEMENTATION + " is used here, so it was not tested", pos);
		Assert.pass(null, pos);
		return false;
		#end
	}

	/**
		Whether OpenAL here has `feature`, a part of OpenAL 1.1 that MojoAL
		lacks. A test of it that finds MojoAL says so and passes.
	**/
	public static function supports(feature:String, ?pos:PosInfos):Bool
	{
		#if lime_mojoal
		haxe.Log.trace("MojoAL has no " + feature + ", so it was not tested", pos);
		Assert.pass(null, pos);
		return false;
		#else
		return true;
		#end
	}

	/**
		Reads OpenAL's error, which clears it, and checks that a call was
		refused. OpenAL Soft answers with `expected`, where another OpenAL may
		answer with another error, which is then named but not failed.
	**/
	public static function refused(expected:Int, what:String, ?pos:PosInfos):Void
	{
		#if lime_openalsoft
		error(expected, what, pos);
		#else
		var actual = AL.getError();
		Assert.notEquals(errorName(AL.NO_ERROR), errorName(actual), what + " was not refused", pos);

		if (actual != AL.NO_ERROR && actual != expected)
		{
			haxe.Log.trace("Here, " + IMPLEMENTATION + " refused " + what + " with " + errorName(actual) + ", where OpenAL Soft gives "
				+ errorName(expected), pos);
		}
		#end
	}

	/**
		What MojoAL reports in the format it mixes in, 32-bit floats, rather
		than the one the data was given in
	**/
	public static inline var SIZES = "sizes and byte offsets in the format the data was given in";

	private static inline var IMPLEMENTATION = #if lime_mojoal "MojoAL" #elseif (ios || tvos) "Apple's OpenAL" #else "another OpenAL" #end;

	/**
		A buffer of silence, 16-bit mono at 22050 Hz, that lasts `milliseconds`.
	**/
	public static function silence(milliseconds:Int):ALBuffer
	{
		var data = new UInt8Array(Std.int(SAMPLE_RATE * milliseconds / 1000) * 2);
		var buffer = AL.createBuffer();
		AL.bufferData(buffer, AL.FORMAT_MONO16, data, data.length, SAMPLE_RATE);
		return buffer;
	}

	/**
		Reads OpenAL's error, which clears it, and checks it is `expected`.
	**/
	public static function error(expected:Int, ?message:String, ?pos:PosInfos):Void
	{
		var actual = AL.getError();
		Assert.equals(errorName(expected), errorName(actual), message != null ? message + ": " + errorName(actual) : null, pos);
	}

	public static function errorName(error:Int):String
	{
		return switch (error)
		{
			case AL.NO_ERROR: "NO_ERROR";
			case AL.INVALID_NAME: "INVALID_NAME";
			case AL.INVALID_ENUM: "INVALID_ENUM";
			case AL.INVALID_VALUE: "INVALID_VALUE";
			case AL.INVALID_OPERATION: "INVALID_OPERATION";
			case AL.OUT_OF_MEMORY: "OUT_OF_MEMORY";
			default: "0x" + StringTools.hex(error);
		}
	}

	public static function floats(expected:Array<Float>, actual:Array<Float>, ?message:String, ?pos:PosInfos):Void
	{
		var described = (message != null ? message + ": " : "") + "expected " + expected + " but it was " + actual;

		if (actual == null || actual.length != expected.length)
		{
			Assert.fail(described, pos);
			return;
		}

		for (i in 0...expected.length)
		{
			var value:Null<Float> = actual[i];

			if (value == null || Math.abs(value - expected[i]) > 0.0001)
			{
				Assert.fail(described, pos);
				return;
			}
		}

		Assert.isTrue(true, null, pos);
	}

	public static function ints(expected:Array<Int>, actual:Array<Int>, ?message:String, ?pos:PosInfos):Void
	{
		var described = (message != null ? message + ": " : "") + "expected " + expected + " but it was " + actual;

		if (actual == null || actual.length != expected.length)
		{
			Assert.fail(described, pos);
			return;
		}

		for (i in 0...expected.length)
		{
			var value:Null<Int> = actual[i];

			if (value == null || value != expected[i])
			{
				Assert.fail(described, pos);
				return;
			}
		}

		Assert.isTrue(true, null, pos);
	}

	/**
		Waits until `source` is in `state`, or for `timeout` seconds. The null
		output plays in real time, as a sound card does.
	**/
	public static function waitForState(source:lime.media.openal.ALSource, state:Int, timeout:Float = 5):Bool
	{
		var end = haxe.Timer.stamp() + timeout;

		while (haxe.Timer.stamp() < end)
		{
			var current:Int = AL.getSourcei(source, AL.SOURCE_STATE);
			if (current == state) return true;
			Sys.sleep(0.005);
		}

		return false;
	}
	#end
}
