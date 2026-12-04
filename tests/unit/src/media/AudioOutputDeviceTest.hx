package media;

import lime.media.AudioManager;
import lime.media.AudioOutputDevice;
import lime.media.AudioPlaybackMode;
import utest.Assert;
import utest.Test;

/**
	`AudioManager` lists the audio output devices, names the one sound plays through, and moves the sound to another
	with `setOutputDevice()`, or back to following the default with `null`. Native targets choose devices; HTML5 and
	Flash list none.
**/
class AudioOutputDeviceTest extends Test
{
	public function new()
	{
		super();
	}

	public function teardown():Void
	{
		#if (lime_cffi && !macro && lime_openal)
		// Back to following the system's default, as the application started
		if (AudioManager.context != null) AudioManager.setOutputDevice(null);
		#end
	}

	public function testThePlaybackModeIsKeptAndNullIsTheDefault():Void
	{
		var previous = AudioManager.playbackMode;
		Assert.equals(AudioPlaybackMode.SOLO_AMBIENT, previous);

		AudioManager.playbackMode = AudioPlaybackMode.AMBIENT;
		Assert.equals(AudioPlaybackMode.AMBIENT, AudioManager.playbackMode);

		AudioManager.playbackMode = null;
		Assert.equals(AudioPlaybackMode.SOLO_AMBIENT, AudioManager.playbackMode);

		AudioManager.playbackMode = previous;
	}

	#if (lime_cffi && !macro && lime_openal)
	public function testTheDeviceInUseIsListedWithOneDefault():Void
	{
		var current = AudioManager.currentOutputDevice;

		if (current == null)
		{
			trace("There is no audio output here, so the output devices were not tested");
			Assert.pass();
			return;
		}

		var devices = AudioManager.outputDevices;
		var names = [for (device in devices) device.name];
		var defaults = [for (device in devices) if (device.isDefault) device.name];

		Assert.isTrue(names.indexOf(current.name) > -1, "\"" + current.name + "\" is not in " + names.join(", "));
		Assert.equals(1, defaults.length, "the defaults are " + defaults.join(", "));
		Assert.equals(current.id, current.name);
	}

	public function testChoosingTheDeviceInUseKeepsTheSound():Void
	{
		var current = AudioManager.currentOutputDevice;

		if (current == null)
		{
			trace("There is no audio output here, so choosing one was not tested");
			Assert.pass();
			return;
		}

		var changes = 0;
		var listener = function() changes++;
		AudioManager.onOutputDeviceChange.add(listener);

		var chosen = AudioManager.setOutputDevice(current);
		var after = AudioManager.currentOutputDevice;
		AudioManager.onOutputDeviceChange.remove(listener);

		Assert.isTrue(chosen, "the device in use could not be chosen");
		Assert.equals(current.name, after != null ? after.name : null);
		Assert.equals(0, changes, "choosing the device in use reported a change");
	}

	public function testADeviceThatIsNotThereLeavesTheSoundOnTheDefault():Void
	{
		var current = AudioManager.currentOutputDevice;

		if (current == null)
		{
			trace("There is no audio output here, so choosing a missing device was not tested");
			Assert.pass();
			return;
		}

		var chosen = AudioManager.setOutputDevice(new AudioOutputDevice("Lime test device that is not there"));
		var after = AudioManager.currentOutputDevice;

		Assert.isFalse(chosen, "a device that is not there was chosen");
		Assert.notNull(after, "sound has no output after a missing device was chosen");
		Assert.isTrue(after != null && after.isDefault, "sound is not on the default output");

		// Following the default again is a device that is there
		Assert.isTrue(AudioManager.setOutputDevice(null));
	}
	#else
	public function testThereAreNoOutputDevicesToChoose():Void
	{
		Assert.equals(0, AudioManager.outputDevices.length);
		Assert.isNull(AudioManager.currentOutputDevice);
		Assert.isFalse(AudioManager.setOutputDevice(null));
	}
	#end
}
