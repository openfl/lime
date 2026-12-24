package media;

import utest.Assert;
import utest.Test;
#if (neko && lime_cffi && !macro && lime_openalsoft)
import lime.media.AudioBuffer;
import lime.media.AudioManager;
import lime.media.AudioOutputDevice;
import lime.media.AudioSource;
import lime.media.openal.AL;
import lime.media.openal.ALC;
#end

/**
	Output devices that come, go and stop being the default while the application runs, which `AudioManager` follows.
	A test can't plug them in, so `FakeOutputs` answers for them in place of OpenAL Soft's device calls, which only Neko
	lets a test replace. The device opened under it is a real one, so sources and buffers work as usual.
**/
class AudioOutputChangeTest extends Test
{
	#if (neko && lime_cffi && !macro && lime_openalsoft)
	private var changes:Int;
	private var listChanges:Int;
	private var outputs:FakeOutputs;
	private var skip:Bool;

	public function setup():Void
	{
		skip = AudioManager.currentOutputDevice == null;
		changes = 0;
		listChanges = 0;
		AudioManager.shutdown();
		outputs = new FakeOutputs(["Speakers", "Headset", "Monitor"], "Speakers");
		if (!skip) AudioManager.init();
		AudioManager.onOutputDeviceChange.add(onChange);
		AudioManager.onOutputDevicesChange.add(onListChange);
	}

	public function teardown():Void
	{
		AudioManager.onOutputDeviceChange.remove(onChange);
		AudioManager.onOutputDevicesChange.remove(onListChange);
		AudioManager.resume();
		AudioManager.shutdown();
		outputs.restore();
		AudioManager.init();
	}

	private function onChange():Void changes++;

	private function onListChange():Void listChanges++;

	private function noOutput():Bool
	{
		// utest takes a warning as a failure, so the test passes, saying why
		if (skip)
		{
			trace("There is no audio output here, so following its changes was not tested");
			Assert.pass();
		}
		return skip;
	}

	// What the timer does each time
	private function update():Void
	{
		@:privateAccess AudioManager.updateOutputDeviceRecovery();
	}

	// Lets a lost output be tried again, which is held to about once a second
	private function wait():Void
	{
		@:privateAccess AudioManager.outputDeviceRetryStamp = 0;
	}

	private function check(name:String, changes:Int, ?pos:haxe.PosInfos):Void
	{
		var current = AudioManager.currentOutputDevice;
		Assert.equals(name, current != null ? current.name : null, null, pos);
		Assert.equals(changes, this.changes, "onOutputDeviceChange was dispatched " + this.changes + " times, not " + changes, pos);
	}

	public function testSoundFollowsTheDefaultOutput():Void
	{
		if (noOutput()) return;
		check("Speakers", 0);

		outputs.setDefault("Headset");
		update();
		check("Headset", 1);
		Assert.isTrue(AudioManager.currentOutputDevice.isDefault);
		Assert.equals(1, listChanges);

		update();
		check("Headset", 1);
		Assert.equals(1, listChanges);
	}

	public function testAnOutputPluggedInIsReportedAndLeavesTheSoundWhereItIs():Void
	{
		if (noOutput()) return;
		outputs.add("Television");
		update();
		check("Speakers", 0);
		Assert.equals(1, listChanges);
		Assert.equals(0, outputs.opened.length, "the output was opened again: " + outputs.opened.join(", "));
		Assert.isTrue([for (device in AudioManager.outputDevices) device.name].indexOf("Television") > -1);
	}

	// Where OpenAL names a default output it doesn't list, it is still one to choose
	public function testADefaultOutputLeftOutOfTheListIsListedFirst():Void
	{
		if (noOutput()) return;
		outputs.listed = ["", "Headset", "Monitor"];
		var devices = AudioManager.outputDevices;
		Assert.equals("Speakers, Headset, Monitor", [for (device in devices) device.name].join(", "));
		Assert.equals("Speakers", [for (device in devices) if (device.isDefault) device.name].join(", "));
	}

	public function testAMicrophonePluggedInIsNotAnOutputChange():Void
	{
		if (noOutput()) return;
		outputs.events = [ALC.EVENT_TYPE_DEVICE_ADDED_SOFT, ALC.CAPTURE_DEVICE_SOFT, ALC.EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT, ALC.CAPTURE_DEVICE_SOFT];
		update();
		check("Speakers", 0);
		Assert.equals(0, listChanges);
		Assert.equals(0, outputs.opened.length);
	}

	public function testAChosenOutputIsKeptAsTheDefaultChanges():Void
	{
		if (noOutput()) return;
		Assert.isTrue(AudioManager.setOutputDevice(new AudioOutputDevice("Headset")));
		check("Headset", 1);

		outputs.setDefault("Monitor");
		update();
		check("Headset", 1);
		Assert.isFalse(AudioManager.currentOutputDevice.isDefault);

		Assert.isTrue(AudioManager.setOutputDevice(null));
		check("Monitor", 2);
	}

	public function testAChosenOutputIsTakenBackWhenItReturns():Void
	{
		if (noOutput()) return;
		AudioManager.setOutputDevice(new AudioOutputDevice("Headset"));
		outputs.remove("Headset");
		update();
		check("Speakers", 2);

		outputs.add("Headset");
		update();
		check("Headset", 3);
	}

	// Sound is on the default output while the chosen one is gone, and moves with it
	public function testSoundFollowsTheDefaultWhileTheChosenOutputIsGone():Void
	{
		if (noOutput()) return;
		AudioManager.setOutputDevice(new AudioOutputDevice("Headset"));
		outputs.remove("Headset");
		update();
		check("Speakers", 2);

		outputs.setDefault("Monitor");
		update();
		check("Monitor", 3);

		outputs.add("Headset");
		update();
		check("Headset", 4);
	}

	public function testALostOutputIsTriedAgainAboutOnceASecond():Void
	{
		if (noOutput()) return;
		for (name in outputs.names.copy()) outputs.remove(name);
		outputs.events = [];
		wait();
		update();
		Assert.equals(1, outputs.opened.length);
		update();
		update();
		Assert.equals(1, outputs.opened.length, "a lost output was tried " + outputs.opened.length + " times at once");

		wait();
		update();
		Assert.equals(2, outputs.opened.length);
		Assert.equals(0, changes);

		// One that is plugged in is tried at once
		outputs.add("Monitor");
		outputs.setDefault("Monitor");
		update();
		check("Monitor", 1);
	}

	// With no output as the application starts, the first one that comes is opened as init() opens one
	public function testTheFirstOutputToComeIsOpenedAsAtTheStart():Void
	{
		if (noOutput()) return;
		var attributes = @:privateAccess AudioManager.contextAttributes;
		var before = outputs.names.copy();
		startWithoutOutput();
		Assert.isNull(AudioManager.currentOutputDevice);

		outputs.names = before;
		wait();
		update();
		check("Speakers", 1);
		Assert.equals(Std.string(attributes), Std.string(@:privateAccess AudioManager.contextAttributes));

		outputs.setDefault("Monitor");
		update();
		check("Monitor", 2);
	}

	// An output can open and then give no context, as one another application holds, and is tried again as a missing one is
	public function testAnOutputThatGivesNoContextIsClosedAndTriedAgain():Void
	{
		if (noOutput()) return;
		AudioManager.shutdown();
		var generation = AudioManager.__contextGeneration;
		outputs.devicesOpen = 0;
		outputs.givesContexts = false;
		AudioManager.init();
		Assert.isNull(AudioManager.currentOutputDevice);
		Assert.equals(generation, AudioManager.__contextGeneration);
		Assert.equals(0, outputs.devicesOpen, "the output was left open");

		wait();
		update();
		Assert.isNull(AudioManager.currentOutputDevice);
		Assert.equals(0, outputs.devicesOpen, "the output was left open once it was tried again");

		outputs.givesContexts = true;
		wait();
		update();
		check("Speakers", 1);
		Assert.equals(1, outputs.devicesOpen);
	}

	// setOutputDevice() may be what opens it, which is then followed as one init() opened
	public function testAnOutputOpenedBySetOutputDeviceIsFollowed():Void
	{
		if (noOutput()) return;
		var before = outputs.names.copy();
		startWithoutOutput();
		Assert.isFalse(AudioManager.setOutputDevice(null));

		outputs.names = before;
		Assert.isTrue(AudioManager.setOutputDevice(null));
		check("Speakers", 1);

		outputs.setDefault("Monitor");
		update();
		check("Monitor", 2);
		Assert.equals(1, listChanges);
	}

	public function testAudioStartedAgainAfterSuspendIsNotSuspended():Void
	{
		if (noOutput()) return;
		AudioManager.suspend();
		Assert.isTrue(AudioManager.__suspended);
		AudioManager.shutdown();
		AudioManager.init();
		Assert.isFalse(AudioManager.__suspended, "the output plays, but audio is taken as suspended");
	}

	// Its clock runs on a timer, which holds while audio is suspended
	public function testAVideoWithoutSoundPlaysAfterAudioIsStartedAgain():Void
	{
		if (noOutput()) return;
		AudioManager.suspend();
		AudioManager.shutdown();
		AudioManager.init();

		var video = new lime.media.VideoSource();
		if (!video.open("assets/video-noaudio.mp4"))
		{
			trace("Videos can't be decoded here, so playing one after audio started again was not tested");
			Assert.pass();
			return;
		}

		var frame = new lime.media.VideoFrame();
		video.play();
		var start = haxe.Timer.stamp();
		while (video.currentTime == 0 && haxe.Timer.stamp() - start < 5)
		{
			video.readFrame(frame);
			Sys.sleep(0.01);
		}
		Assert.isTrue(video.currentTime > 0, "the video stayed at its start for five seconds");
		video.dispose();
	}

	public function testAnOutputThatComesWhileSuspendedIsPaused():Void
	{
		if (noOutput()) return;
		var before = outputs.names.copy();
		startWithoutOutput();
		AudioManager.suspend();
		outputs.names = before;
		wait();
		update();
		check("Speakers", 1);
		Assert.equals(1, outputs.pauses, "the output that came was not paused");
	}

	// A sound loaded with no output has no OpenAL source, and is given one once it can have it
	public function testASoundLoadedWithoutAnOutputPlaysOnceOneComes():Void
	{
		if (noOutput()) return;
		var before = outputs.names.copy();
		startWithoutOutput();
		var sources = [for (load in [AudioBuffer.fromFile, AudioBuffer.fromFileStream]) new AudioSource(load("assets/tone.wav"))];
		var disposed = new AudioSource(AudioBuffer.fromFile("assets/tone.wav"));
		disposed.dispose();

		for (source in sources)
		{
			source.gain = 0.5;
			source.loops = 2;
			source.play();
			Assert.isFalse(isPlaying(source));
		}

		outputs.names = before;
		wait();
		update();

		for (source in sources)
		{
			source.play();
			Assert.isTrue(isPlaying(source), "a sound loaded before the output came doesn't play");
			Assert.floatEquals(0.5, source.gain);
			Assert.equals(2, source.loops);
			source.dispose();
		}

		disposed.play();
		Assert.isFalse(isPlaying(disposed), "a disposed sound plays");
	}

	private function isPlaying(source:AudioSource):Bool
	{
		var handle = @:privateAccess source.__backend.handle;
		return handle != null && AL.getSourcei(handle, AL.SOURCE_STATE) == AL.PLAYING;
	}

	private function startWithoutOutput():Void
	{
		AudioManager.shutdown();
		outputs.names = [];
		AudioManager.init();
	}
	#else
	public function testOutputsAreReplacedOnlyOnNeko():Void
	{
		Assert.pass();
	}
	#end
}

#if (neko && lime_cffi && !macro && lime_openalsoft)
private class FakeOutputs
{
	public var events:Array<Int> = [];
	public var givesContexts:Bool = true;
	/** How many devices are open **/
	public var devicesOpen:Int = 0;
	/** What OpenAL lists, where that isn't every output there is **/
	public var listed:Array<String>;
	public var names:Array<String>;
	/** The outputs asked for since audio started, where `null` is the default **/
	public var opened:Array<String> = [];
	public var pauses:Int = 0;

	private var connected:Bool = true;
	private var current:String;
	private var defaultName:String;
	private var real:Map<String, Dynamic> = new Map();

	public function new(names:Array<String>, defaultName:String)
	{
		this.names = names;
		this.defaultName = defaultName;

		replace("getString", function(device:Dynamic, param:Int):String
		{
			if (device != null) return current;
			return switch (param)
			{
				case ALC.DEFAULT_ALL_DEVICES_SPECIFIER, ALC.DEFAULT_DEVICE_SPECIFIER: getDefault();
				default: real.get("getString")(device, param);
			}
		});
		replace("getStringList", function(device:Dynamic, param:Int):Array<String> return (listed != null ? listed : this.names).copy());
		replace("getIntegerv", function(device:Dynamic, param:Int, size:Int):Array<Int>
		{
			return param == ALC.CONNECTED ? [connected ? ALC.TRUE : ALC.FALSE] : real.get("getIntegerv")(device, param, size);
		});
		replace("openDevice", function(name:String):Dynamic
		{
			if (!open(name)) return null;
			devicesOpen++;
			return real.get("openDevice")(null);
		});
		replace("closeDevice", function(device:Dynamic):Bool
		{
			devicesOpen--;
			return real.get("closeDevice")(device);
		});
		replace("createContext", function(device:Dynamic, attributes:Array<Int>):Dynamic
		{
			return givesContexts ? real.get("createContext")(device, attributes) : null;
		});
		replace("reopenDevice", function(device:Dynamic, name:String, attributes:Array<Int>):Bool
		{
			opened.push(name);
			return open(name);
		});
		replace("pauseDevice", function(device:Dynamic):Void
		{
			pauses++;
			real.get("pauseDevice")(device);
		});
		replace("eventIsSupported", function(event:Int, device:Int):Int return ALC.EVENT_SUPPORTED_SOFT);
		replace("__eventControl", function(events:Array<Int>, enable:Bool):Bool return true);
		replace("__pollEvents", function():Array<Int>
		{
			var result = events;
			events = [];
			return result;
		});
	}

	public function add(name:String):Void
	{
		names.push(name);
		event(ALC.EVENT_TYPE_DEVICE_ADDED_SOFT);
	}

	public function remove(name:String):Void
	{
		names.remove(name);
		if (name == current) connected = false;
		event(ALC.EVENT_TYPE_DEVICE_REMOVED_SOFT);
	}

	public function setDefault(name:String):Void
	{
		defaultName = name;
		event(ALC.EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT);
	}

	public function restore():Void
	{
		for (name in real.keys()) Reflect.setField(ALC, name, real.get(name));
	}

	private function event(type:Int):Void
	{
		events.push(type);
		events.push(ALC.PLAYBACK_DEVICE_SOFT);
	}

	private function getDefault():String
	{
		return names.indexOf(defaultName) > -1 ? defaultName : names[0];
	}

	private function open(name:String):Bool
	{
		if (name == null) name = getDefault();
		if (name == null || names.indexOf(name) == -1) return false;
		current = name;
		connected = true;
		return true;
	}

	private function replace(name:String, method:Dynamic):Void
	{
		real.set(name, Reflect.field(ALC, name));
		Reflect.setField(ALC, name, method);
	}
}
#end
