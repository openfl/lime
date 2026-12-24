package media;

import utest.Assert;
import utest.Test;
#if (neko && lime_cffi && !macro && lime_openal)
import haxe.io.Bytes;
import lime.media.AudioInput;
import lime.media.AudioInputDevice;
import lime.media.openal.AL;
import lime.media.openal.ALC;
#end

/**
	`AudioInput` with a microphone that records, is lost and comes back, on a machine that has none. The microphone stands
	in for OpenAL's capture calls, which only Neko lets a test replace.
**/
class AudioInputCaptureTest extends Test
{
	#if (neko && lime_cffi && !macro && lime_openal)
	private var disconnects:Int;
	private var input:AudioInput;
	private var microphone:FakeMicrophone;

	public function setup():Void
	{
		microphone = new FakeMicrophone();
		disconnects = 0;
	}

	public function teardown():Void
	{
		if (input != null) input.dispose();
		input = null;
		microphone.restore();
	}

	private function create(device:AudioInputDevice = null, sampleRate:Int = 44100, channels:Int = 1, bitsPerSample:Int = 16, bufferSize:Int = 4096):Void
	{
		input = new AudioInput(device, sampleRate, channels, bitsPerSample, bufferSize);
		input.onDisconnect.add(function() disconnects++);
	}

	public function testTheDefaultMicrophoneOpensForWhatCannotBeAskedFor():Void
	{
		create(null, 0, 1, 16, -1);
		Assert.equals("Built-in", input.device.name);
		Assert.equals(44100, input.sampleRate);
		Assert.equals(4096, input.bufferSize);
		Assert.equals("open:null:44100:" + AL.FORMAT_MONO16 + ":4096", microphone.log.join(" "));
	}

	public function testTheMicrophoneGivenOpensAsAskedFor():Void
	{
		create(new AudioInputDevice("Headset"), 16000, 2, 8, 512);
		Assert.equals("Headset", input.device.name);
		Assert.equals("open:Headset:16000:" + AL.FORMAT_STEREO8 + ":512", microphone.log.join(" "));
	}

	public function testStartingAndStoppingCaptures():Void
	{
		create();
		microphone.log = [];
		var buffer = Bytes.alloc(64);
		microphone.samples = 10;
		Assert.equals(0, input.read(buffer, 4), "samples were read before start()");

		input.start();
		input.start();
		Assert.isTrue(input.running);
		Assert.equals(10, input.samplesAvailable);
		Assert.equals(4, input.read(buffer, 4));
		Assert.equals(6, input.samplesAvailable);

		// No more than there are, or than the buffer holds
		Assert.equals(2, input.read(Bytes.alloc(5), 6));
		Assert.equals(4, input.read(buffer, 100));
		Assert.equals(0, input.read(buffer, 100));

		input.stop();
		input.stop();
		Assert.isFalse(input.running);
		Assert.equals("start read:4 read:2 read:4 stop", microphone.log.join(" "));

		microphone.log = [];
		input.start();
		Assert.isTrue(input.running);
		input.dispose();
		input.dispose();
		Assert.isFalse(input.running);
		Assert.equals("start stop close", microphone.log.join(" "));
		Assert.equals(0, input.samplesAvailable);
	}

	public function testALostMicrophoneIsReportedOnceAndOpenedAgain():Void
	{
		create();
		input.start();
		microphone.samples = 10;
		microphone.connected = false;
		Assert.equals(0, input.samplesAvailable);
		Assert.equals(0, input.read(Bytes.alloc(64), 4));
		Assert.equals(1, disconnects);
		Assert.isFalse(input.running);

		// While it can't be opened, the input stays stopped
		microphone.opens = false;
		input.start();
		Assert.isFalse(input.running);

		microphone.log = [];
		microphone.opens = true;
		microphone.connected = true;
		input.start();
		Assert.isTrue(input.running);
		Assert.equals(4, input.read(Bytes.alloc(64), 4));
		Assert.equals("open:null:44100:" + AL.FORMAT_MONO16 + ":4096 start read:4", microphone.log.join(" "));
		Assert.equals(1, disconnects);
	}
	#else
	public function testTheMicrophoneIsReplacedOnlyOnNeko():Void
	{
		Assert.pass();
	}
	#end
}

#if (neko && lime_cffi && !macro && lime_openal)
private class FakeMicrophone
{
	public var connected:Bool = true;
	public var log:Array<String> = [];
	public var opens:Bool = true;
	public var samples:Int = 0;

	private var real:Map<String, Dynamic> = new Map();

	public function new()
	{
		replace("getString", function(device:Dynamic, param:Int):String
		{
			return param == ALC.CAPTURE_DEFAULT_DEVICE_SPECIFIER ? "Built-in" : real.get("getString")(device, param);
		});
		replace("getStringList", function(device:Dynamic, param:Int):Array<String>
		{
			return param == ALC.CAPTURE_DEVICE_SPECIFIER ? ["Built-in", "Headset"] : real.get("getStringList")(device, param);
		});
		replace("isExtensionPresent", function(device:Dynamic, name:String):Bool return true);
		replace("getIntegerv", function(device:Dynamic, param:Int, size:Int):Array<Int>
		{
			return switch (param)
			{
				case ALC.CONNECTED: [connected ? ALC.TRUE : ALC.FALSE];
				case ALC.CAPTURE_SAMPLES: [samples];
				default: [];
			}
		});
		replace("captureOpenDevice", function(name:String, frequency:Int, format:Int, bufferSize:Int):Dynamic
		{
			log.push("open:" + name + ":" + frequency + ":" + format + ":" + bufferSize);
			return opens ? {} : null;
		});
		replace("captureStart", function(device:Dynamic):Void log.push("start"));
		replace("captureStop", function(device:Dynamic):Void log.push("stop"));
		replace("captureCloseDevice", function(device:Dynamic):Bool
		{
			log.push("close");
			return true;
		});
		replace("captureSamples", function(device:Dynamic, buffer:Bytes, count:Int):Void
		{
			log.push("read:" + count);
			samples -= count;
		});
	}

	public function restore():Void
	{
		for (name in real.keys()) Reflect.setField(ALC, name, real.get(name));
	}

	private function replace(name:String, method:Dynamic):Void
	{
		real.set(name, Reflect.field(ALC, name));
		Reflect.setField(ALC, name, method);
	}
}
#end
