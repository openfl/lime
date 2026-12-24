package lime.media;

import haxe.Timer;
import lime.app.Event;
#if (lime_cffi && !macro && lime_openal)
import lime._internal.backend.native.NativeCFFI;
import lime._internal.backend.native.NativeAudioSource;
import lime._internal.backend.native.NativeVideoSource;
#end
#if (!lime_doc_gen || lime_openal)
import lime.media.openal.AL;
import lime.media.openal.ALC;
import lime.media.openal.ALContext;
import lime.media.openal.ALDevice;
#end
#if (js && html5)
import js.Browser;
#end
#if (lime_cffi && !macro && lime_openalsoft && sys)
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
class AudioManager
{
	public static var context:AudioContext;

	/**
		The audio output device that sound plays through, or `null` when no
		output is open or the platform does not name it. Native targets report
		it; HTML5 and Flash do not.
	**/
	public static var currentOutputDevice(get, never):AudioOutputDevice;

	/**
		Dispatched when the device that sound plays through changes: when the
		system's default output changes and Lime follows it, when the device in
		use is lost and sound moves to another, when a lost device that was
		chosen returns, and after `setOutputDevice()` moves the sound.
	**/
	public static var onOutputDeviceChange(default, null) = new Event<Void->Void>();

	/**
		Dispatched when audio output devices are added or removed, or another
		becomes the system's default. Native targets with OpenAL Soft report
		this where its backend tells it of these changes, as WASAPI, Core Audio,
		PulseAudio and PipeWire do.
	**/
	public static var onOutputDevicesChange(default, null) = new Event<Void->Void>();

	/**
		The audio output devices of the system. Native targets list them, and
		HTML5 and Flash give an empty array.
	**/
	public static var outputDevices(get, never):Array<AudioOutputDevice>;

	/**
		How the application's sound plays beside other applications' audio, and
		whether the Ring/Silent switch silences it, on iOS. It changes nothing on
		other platforms.

		In the default mode, `SOLO_AMBIENT`, opening the audio output stops
		other applications' audio, and the output opens as the application
		starts. To keep the user's music playing from the start, set the mode
		with the `lime-audio-playback-mode` define, which applies it before the
		output opens: `<haxedef name="lime-audio-playback-mode" value="ambient" />`
		(or `media`). An `AudioInput` with echo cancellation, noise suppression or
		automatic gain uses the voice chat category while it records, and puts
		this mode back when it stops.
	**/
	public static var playbackMode(get, set):AudioPlaybackMode;
	@:noCompletion public static var __contextGeneration(default, null):Int = 0;
	@:noCompletion public static var __suspended(default, null):Bool = false;
	private static inline var AL_STOP_SOURCES_ON_DISCONNECT_SOFT:Int = 0x19AB;
	private static inline var ALC_HRTF_SOFT:Int = 0x1992;
	private static inline var OUTPUT_DEVICE_POLL_TIME:Int = 1000;
	private static inline var OUTPUT_DEVICE_EVENT_POLL_TIME:Int = 250;
	// A little under the poll time, so polling without events still retries on every tick
	private static inline var OUTPUT_DEVICE_RETRY_TIME:Float = 0.9;
	// What Lime made its own context with, and opens its output again with, or null for an
	// application's own context
	private static var contextAttributes:Array<Int>;
	#if (!lime_doc_gen || lime_openal)
	private static var outputDevice:ALDevice;
	#else
	private static var outputDevice:Dynamic;
	#end
	private static var outputDeviceCanReopen:Bool;
	private static var outputDeviceEvents:Array<Int>;
	private static var outputDeviceFollowsDefault:Bool;
	private static var outputDeviceHasDisconnectExt:Bool;
	private static var outputDeviceName:String;
	private static var outputDevicePreferredName:String;
	private static var outputDeviceRecovering:Bool;
	private static var outputDeviceRetryStamp:Float = 0;
	// The device setOutputDevice() chose, which sound goes back to when it returns, or null
	private static var outputDeviceSelectedName:String;
	private static var outputDeviceTimer:Timer;
	private static var __playbackMode:AudioPlaybackMode = #if (lime_audio_playback_mode == "ambient") AudioPlaybackMode.AMBIENT #elseif (lime_audio_playback_mode == "media") AudioPlaybackMode.MEDIA #else AudioPlaybackMode.SOLO_AMBIENT #end;
	// Releases collected OpenAL objects, from init() until shutdown() (#2548)
	private static var cleanupTimer:Timer;

	public static function init(context:AudioContext = null)
	{
		if (AudioManager.context == null)
		{
			#if (lime_cffi && !macro && lime_openal && lime_audio_playback_mode)
			// Before any output opens, as opening one in the default mode stops other applications' audio
			NativeCFFI.lime_system_set_audio_playback_mode(__playbackModeValue(__playbackMode));
			#end

			// Only the output Lime opens itself is the default one, which it can follow
			outputDeviceFollowsDefault = (context == null);

			if (context == null)
			{
				AudioManager.context = new AudioContext();
				context = AudioManager.context;

				#if !lime_doc_gen
				if (context.type == OPENAL)
				{
					var alc = context.openal;

					var device = alc.openDevice();
					if (device != null)
					{
						contextAttributes = getContextAttributes(device);
						var ctx = alc.createContext(device, contextAttributes);
						if (ctx != null)
						{
							alc.makeContextCurrent(ctx);
							alc.processContext(ctx);
							// Sources are placed for panning, not distance, and the model
							// belongs to the context, so it is set once here
							alc.distanceModel(alc.NONE);
							__contextGeneration++;
						}
						else
						{
							// As an output another application holds, which is tried again later
							alc.closeDevice(device);
						}
					}
				}
				#end
			}

			AudioManager.context = context;
			setupOutputDeviceRecovery();

			#if (lime_cffi && !macro && lime_openal)
			// Releases the objects that were collected if nothing else gets to them
			if (cleanupTimer == null)
			{
				cleanupTimer = new Timer(100);
				cleanupTimer.run = function()
				{
					NativeCFFI.lime_al_cleanup();
				};
			}
			#end
		}
	}

	public static function resume():Void
	{
		__suspended = false;

		#if !lime_doc_gen
		if (context != null && context.type == OPENAL)
		{
			var alc = context.openal;
			var currentContext = alc.getCurrentContext();

			if (currentContext != null)
			{
				var device = alc.getContextsDevice(currentContext);
				alc.resumeDevice(device);
				alc.processContext(currentContext);
			}
		}
		#end
	}

	public static function shutdown():Void
	{
		#if !lime_doc_gen
		stopOutputDeviceRecovery();

		if (cleanupTimer != null)
		{
			cleanupTimer.stop();
			cleanupTimer = null;
		}

		#if (lime_cffi && !macro && lime_openal)
		NativeAudioSource.audioContextClosed();
		#end

		if (context != null && context.type == OPENAL)
		{
			var alc = context.openal;
			var currentContext = alc.getCurrentContext();

			if (currentContext != null)
			{
				var device = alc.getContextsDevice(currentContext);
				alc.makeContextCurrent(null);
				alc.destroyContext(currentContext);

				if (device != null)
				{
					alc.closeDevice(device);
				}
			}
		}
		#end

		context = null;
		contextAttributes = null;
		outputDeviceFollowsDefault = false;
		outputDeviceSelectedName = null;
		// The output init() opens next plays
		__suspended = false;
	}

	/**
		Plays all sound through `device`, one of `outputDevices`, or through the
		system's default output when `device` is `null`, following the default
		as it changes. Sound that is playing carries on through the new device.

		A chosen device that is lost leaves sound on the default output until
		it returns. Returns whether sound now plays through the device asked
		for. Native targets can choose; HTML5 and Flash return `false`.
	**/
	public static function setOutputDevice(device:AudioOutputDevice):Bool
	{
		#if (lime_cffi && !macro && lime_openal)
		if (context == null || context.type != OPENAL)
		{
			return false;
		}

		var name = device != null ? device.id : null;
		outputDeviceSelectedName = name;
		outputDeviceFollowsDefault = (name == null);

		var currentName = getOutputDeviceName(getOpenALDevice());
		var wantedName = name != null ? name : getCurrentOutputDeviceName();

		if (currentName == null || currentName != wantedName)
		{
			recoverOutputDevice(name);
			currentName = getOutputDeviceName(getOpenALDevice());
		}

		return currentName != null && (name == null || currentName == name);
		#else
		return false;
		#end
	}

	public static function suspend():Void
	{
		// Paused output is not a stall, so videos wait for it instead of playing on
		__suspended = true;

		#if !lime_doc_gen
		if (context != null && context.type == OPENAL)
		{
			var alc = context.openal;
			var currentContext = alc.getCurrentContext();

			if (currentContext != null)
			{
				alc.suspendContext(currentContext);
				var device = alc.getContextsDevice(currentContext);

				if (device != null)
				{
					alc.pauseDevice(device);
				}
			}
		}
		#end
	}

	// Gives the device OpenAL refused to close, as MojoAL does one with a buffer still on it, which is still open (#2755)
	private static function closeOpenALContext():#if (!lime_doc_gen || lime_openal) ALDevice #else Dynamic #end
	{
		#if !lime_doc_gen
		if (context == null || context.type != OPENAL)
		{
			return null;
		}

		var alc = context.openal;
		var currentContext = alc.getCurrentContext();

		if (currentContext != null)
		{
			var device = alc.getContextsDevice(currentContext);
			alc.makeContextCurrent(null);
			alc.destroyContext(currentContext);

			if (device != null && !alc.closeDevice(device))
			{
				return device;
			}
		}
		#end

		return null;
	}

	#if (!lime_doc_gen || lime_openal)
	// OpenAL Soft turns HRTF on for headphones by itself, so Lime's own context asks it not to.
	// The attributes of a context override OpenAL Soft's configuration files, so where one of
	// them chooses HRTF, it is left to them.
	private static function getContextAttributes(device:ALDevice):Array<Int>
	{
		#if (lime_cffi && !macro && lime_openalsoft && sys)
		if (ALC.isExtensionPresent(device, "ALC_SOFT_HRTF") && !openALSoftConfigSetsHRTF())
		{
			return [ALC_HRTF_SOFT, ALC.FALSE, 0];
		}
		#end

		return null;
	}
	#end

	// The device of the current context
	private static function getOpenALDevice():#if (!lime_doc_gen || lime_openal) ALDevice #else Dynamic #end
	{
		#if (lime_cffi && !macro && lime_openal)
		if (context == null || context.type != OPENAL)
		{
			return null;
		}

		var alc = context.openal;
		var currentContext = alc.getCurrentContext();
		return currentContext != null ? alc.getContextsDevice(currentContext) : null;
		#else
		return null;
		#end
	}

	// The name of an open output device, as outputDevices lists it
	private static function getOutputDeviceName(device:#if (!lime_doc_gen || lime_openal) ALDevice #else Dynamic #end):String
	{
		#if (lime_cffi && !macro && lime_openal)
		if (device == null)
		{
			return null;
		}

		var name = ALC.getString(device, ALC.ALL_DEVICES_SPECIFIER);

		if (name == null || name.length == 0)
		{
			name = ALC.getString(device, ALC.DEVICE_SPECIFIER);
		}

		return name;
		#else
		return null;
		#end
	}

	private static function getOutputDeviceNames():Array<String>
	{
		#if (lime_cffi && !macro && lime_openal)
		var names = ALC.isExtensionPresent(null, "ALC_ENUMERATE_ALL_EXT") ? ALC.getStringList(null, ALC.ALL_DEVICES_SPECIFIER) : null;

		if (names == null || names.length == 0)
		{
			names = ALC.getStringList(null, ALC.DEVICE_SPECIFIER);
		}

		return names != null ? names : [];
		#else
		return [];
		#end
	}

	private static function getCurrentOutputDeviceName():String
	{
		#if (lime_cffi && !macro && lime_openal)
		var name = ALC.getString(null, ALC.DEFAULT_ALL_DEVICES_SPECIFIER);

		if (name == null || name.length == 0)
		{
			name = ALC.getString(null, ALC.DEFAULT_DEVICE_SPECIFIER);
		}

		return name;
		#else
		return null;
		#end
	}

	private static function isOutputDeviceConnected():Bool
	{
		#if (lime_cffi && !macro && lime_openal)
		if (outputDevice == null || !outputDeviceHasDisconnectExt)
		{
			return true;
		}

		var connected = ALC.getIntegerv(outputDevice, ALC.CONNECTED, 1);
		return connected == null || connected.length == 0 || connected[0] == ALC.TRUE;
		#else
		return true;
		#end
	}

	#if (lime_cffi && !macro && lime_openalsoft && sys)
	// Whether a configuration file OpenAL Soft reads, from where OpenAL Soft 1.25 looks for them
	// (ReadALConfig() in alc/alconfig.cpp), sets `hrtf` or `stereo-encoding`
	private static function openALSoftConfigSetsHRTF():Bool
	{
		var files = [];

		function add(directory:String, name:String):Void
		{
			if (directory != null && directory != "") files.push(Path.join([directory, name]));
		}

		var programDirectory = null;

		try
		{
			programDirectory = Path.directory(Sys.programPath());
		}
		catch (e:Dynamic) {}

		#if windows
		add(Sys.getEnv("APPDATA"), "alsoft.ini");
		add(programDirectory, "alsoft.ini");
		#else
		add("/etc/openal", "alsoft.conf");

		var configDirectories = Sys.getEnv("XDG_CONFIG_DIRS");

		for (directory in (configDirectories != null ? configDirectories : "/etc/xdg").split(":"))
		{
			add(directory, "alsoft.conf");
		}

		#if mac
		add(programDirectory, "../Resources/.alsoftrc");
		#end

		var home = Sys.getEnv("HOME");
		add(home, ".alsoftrc");

		var configHome = Sys.getEnv("XDG_CONFIG_HOME");
		if (configHome != null) add(configHome, "alsoft.conf");
		else add(home, ".config/alsoft.conf");

		add(programDirectory, "alsoft.conf");
		#end

		var path = Sys.getEnv("ALSOFT_CONF");
		if (path != null && path != "") files.push(path);

		// In any section, from the start of a line, with a value before any comment
		var option = ~/^(hrtf|stereo-encoding)[ \t]*=[ \t]*[^ \t\r\n#]/m;

		for (file in files)
		{
			try
			{
				if (FileSystem.exists(file) && !FileSystem.isDirectory(file) && option.match(File.getContent(file)))
				{
					return true;
				}
			}
			catch (e:Dynamic) {}
		}

		return false;
	}
	#end

	private static function openOpenALContext(deviceName:String = null, stillOpen:#if (!lime_doc_gen || lime_openal) ALDevice #else Dynamic #end = null):Bool
	{
		#if !lime_doc_gen
		if (context == null || context.type != OPENAL)
		{
			return false;
		}

		var alc = context.openal;
		var device = alc.openDevice(deviceName);

		if (device == null && deviceName != null)
		{
			device = alc.openDevice();
		}

		// init() found no output to ask
		if (device != null && outputDevice == null) contextAttributes = getContextAttributes(device);

		var currentContext = device != null ? alc.createContext(device, contextAttributes) : null;

		// Where OpenAL refused to close the old output, as MojoAL does while a buffer is on it, and a new one can't be used,
		// as MojoAL opens SDL's output only for a context and SDL's dummy and disk drivers open one at a time, the context
		// is made on the output still open (#2755)
		if (currentContext == null && stillOpen != null)
		{
			if (device != null) alc.closeDevice(device);
			device = stillOpen;
			currentContext = alc.createContext(device, contextAttributes);
		}

		if (currentContext == null)
		{
			if (device != null && device != stillOpen) alc.closeDevice(device);
			return false;
		}

		alc.makeContextCurrent(currentContext);
		alc.processContext(currentContext);
		alc.distanceModel(alc.NONE);
		__contextGeneration++;
		return true;
		#else
		return false;
		#end
	}

	private static function recoverOutputDevice(deviceName:String = null):Void
	{
		#if (lime_cffi && !macro && lime_openal)
		if (outputDeviceRecovering || context == null || context.type != OPENAL)
		{
			return;
		}

		outputDeviceRecovering = true;
		var isFirstOutput = outputDevice == null;
		var previousName = getOutputDeviceName(getOpenALDevice());

		#if lime_openalsoft
		if (outputDeviceCanReopen && outputDevice != null)
		{
			// The device moves to the new output with its contexts, sources and
			// buffers, so nothing has to be made again. It is asked for what Lime's
			// context was made with again, as it would otherwise take OpenAL Soft's defaults.
			if (ALC.reopenDevice(outputDevice, deviceName, contextAttributes)
				|| (deviceName != null && ALC.reopenDevice(outputDevice, null, contextAttributes)))
			{
				refreshOutputDeviceRecovery();
				NativeAudioSource.audioOutputReopened();
				NativeVideoSource.audioOutputReopened();
			}

			outputDeviceRecovering = false;
			dispatchOutputDeviceChange(previousName);
			return;
		}
		#end

		NativeAudioSource.prepareAudioContextRecovery();
		NativeVideoSource.prepareAudioContextRecovery();
		var stillOpen = closeOpenALContext();

		if (openOpenALContext(deviceName, stillOpen))
		{
			// The first output is watched as one init() opened is
			if (isFirstOutput) setupOutputDeviceRecovery();
			else refreshOutputDeviceRecovery();

			NativeAudioSource.restoreAudioContextRecovery();
			NativeVideoSource.restoreAudioContextRecovery();

			// The new device starts playing, so it is paused until resume() as the old one was
			if (__suspended)
			{
				suspend();
			}
		}

		outputDeviceRecovering = false;
		dispatchOutputDeviceChange(previousName);
		#end
	}

	private static function dispatchOutputDeviceChange(previousName:String):Void
	{
		if (getOutputDeviceName(getOpenALDevice()) != previousName)
		{
			onOutputDeviceChange.dispatch();
		}
	}

	private static function refreshOutputDeviceRecovery():Void
	{
		#if (lime_cffi && !macro && lime_openalsoft)
		if (context == null || context.type != OPENAL)
		{
			outputDevice = null;
			outputDeviceCanReopen = false;
			outputDeviceHasDisconnectExt = false;
			outputDeviceName = null;
			return;
		}

		var alc = context.openal;
		var currentContext = alc.getCurrentContext();
		outputDevice = currentContext != null ? alc.getContextsDevice(currentContext) : null;
		outputDeviceCanReopen = outputDevice != null && ALC.isExtensionPresent(outputDevice, "ALC_SOFT_reopen_device");
		outputDeviceHasDisconnectExt = outputDevice != null && ALC.isExtensionPresent(outputDevice, "ALC_EXT_disconnect");
		outputDeviceName = getCurrentOutputDeviceName();

		// OpenAL Soft stops every source when its output is lost. Held instead, they
		// carry on from where they were once the device is reopened. The extension
		// is still in progress, so its name is checked exactly. It is a setting of the
		// context, so a context made again, as where the device couldn't be reopened,
		// is given it here too, where it went back to stopping its sources
		if (outputDeviceCanReopen && outputDeviceHasDisconnectExt && AL.isExtensionPresent("AL_SOFTX_hold_on_disconnect"))
		{
			AL.disable(AL_STOP_SOURCES_ON_DISCONNECT_SOFT);
		}
		#end
	}

	// Asks OpenAL Soft to report output devices that are added, removed or made the
	// default, and returns the events it will report
	private static function startOutputDeviceEvents():Array<Int>
	{
		#if (lime_cffi && !macro && lime_openalsoft)
		// Following a new default output needs the device to be reopened in place
		if (!outputDeviceCanReopen || !ALC.isExtensionPresent(outputDevice, "ALC_SOFT_system_events"))
		{
			return null;
		}

		if (ALC.eventIsSupported(ALC.EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT, ALC.PLAYBACK_DEVICE_SOFT) != ALC.EVENT_SUPPORTED_SOFT)
		{
			return null;
		}

		var events = [];

		for (event in [
			ALC.EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT,
			ALC.EVENT_TYPE_DEVICE_ADDED_SOFT,
			ALC.EVENT_TYPE_DEVICE_REMOVED_SOFT
		])
		{
			if (ALC.eventIsSupported(event, ALC.PLAYBACK_DEVICE_SOFT) == ALC.EVENT_SUPPORTED_SOFT)
			{
				events.push(event);
			}
		}

		if (!ALC.__eventControl(events, true))
		{
			return null;
		}

		// Anything already queued is older than the device that was just opened
		ALC.__pollEvents();
		return events;
		#else
		return null;
		#end
	}

	private static function setupOutputDeviceRecovery():Void
	{
		// Only OpenAL Soft reports ALC_EXT_disconnect to Lime, so the system OpenAL on iOS and tvOS,
		// MojoAL and Emscripten have no way to notice a lost device
		#if (lime_cffi && !macro && lime_openalsoft)
		stopOutputDeviceRecovery();

		if (context == null || context.type != OPENAL)
		{
			return;
		}

		refreshOutputDeviceRecovery();

		if (outputDevice == null)
		{
			// With no output when Lime opened its own, one that comes later is opened then (#2552)
			if (outputDeviceFollowsDefault)
			{
				outputDeviceTimer = new Timer(OUTPUT_DEVICE_POLL_TIME);
				outputDeviceTimer.run = updateOutputDeviceRecovery;
			}

			return;
		}

		if (!outputDeviceHasDisconnectExt)
		{
			return;
		}

		outputDevicePreferredName = outputDeviceName;
		outputDeviceEvents = startOutputDeviceEvents();
		// With device events the timer only reads the queued events and the
		// connection state, so it runs often enough to follow a new default output
		// quickly. ALC_EXT_disconnect alone reports a lost device but not a change of
		// the default output, so without events the default is polled as before.
		outputDeviceTimer = new Timer(outputDeviceEvents != null ? OUTPUT_DEVICE_EVENT_POLL_TIME : OUTPUT_DEVICE_POLL_TIME);
		outputDeviceTimer.run = updateOutputDeviceRecovery;
		#end
	}

	private static function stopOutputDeviceRecovery():Void
	{
		if (outputDeviceTimer != null)
		{
			outputDeviceTimer.stop();
			outputDeviceTimer = null;
		}

		#if (lime_cffi && !macro && lime_openalsoft)
		if (outputDeviceEvents != null)
		{
			ALC.__eventControl(outputDeviceEvents, false);
		}
		#end

		outputDevice = null;
		outputDeviceCanReopen = false;
		outputDeviceEvents = null;
		outputDeviceHasDisconnectExt = false;
		outputDeviceName = null;
		outputDevicePreferredName = null;
		outputDeviceRecovering = false;
		outputDeviceRetryStamp = 0;
	}

	private static function updateOutputDeviceRecovery():Void
	{
		#if (lime_cffi && !macro && lime_openal)
		if (outputDeviceRecovering || context == null || context.type != OPENAL)
		{
			return;
		}

		#if lime_openalsoft
		if (outputDevice == null)
		{
			// No output has opened yet: one is tried about once a second, as opening can be slow
			var now = Timer.stamp();

			if (now >= outputDeviceRetryStamp)
			{
				outputDeviceRetryStamp = now + OUTPUT_DEVICE_RETRY_TIME;

				if (openOpenALContext(outputDeviceSelectedName))
				{
					setupOutputDeviceRecovery();

					// The new device starts playing, so it is paused until resume()
					if (__suspended) suspend();
					onOutputDeviceChange.dispatch();
				}
			}

			return;
		}
		#end

		var defaultChanged = false;
		var devicesChanged = false;

		#if lime_openalsoft
		if (outputDeviceEvents != null)
		{
			var events = ALC.__pollEvents();
			var i = 0;

			while (i + 1 < events.length)
			{
				if (events[i + 1] == ALC.PLAYBACK_DEVICE_SOFT)
				{
					if (events[i] == ALC.EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT)
					{
						defaultChanged = true;
					}
					else
					{
						devicesChanged = true;
					}
				}

				i += 2;
			}
		}
		#end

		if (defaultChanged || devicesChanged)
		{
			onOutputDevicesChange.dispatch();
		}

		if (!isOutputDeviceConnected())
		{
			// Opening an output can be slow, so a lost device is tried again about
			// once a second, or as soon as the outputs change
			var now = Timer.stamp();

			if (defaultChanged || devicesChanged || now >= outputDeviceRetryStamp)
			{
				outputDeviceRetryStamp = now + OUTPUT_DEVICE_RETRY_TIME;
				// The chosen device first, if it is still there, or else the default
				recoverOutputDevice(outputDeviceSelectedName);
			}

			return;
		}

		if (outputDeviceEvents != null)
		{
			if (outputDeviceFollowsDefault)
			{
				// Lime opened the default output, so it moves with the default
				if (defaultChanged)
				{
					recoverOutputDevice();
				}

				return;
			}

			// Listing the outputs is slow, so with events it waits for them to change
			if (!defaultChanged && !devicesChanged)
			{
				return;
			}
		}

		if (outputDeviceSelectedName != null)
		{
			// A chosen device that was lost is taken back when it returns
			if (getOutputDeviceName(outputDevice) != outputDeviceSelectedName)
			{
				if (getOutputDeviceNames().indexOf(outputDeviceSelectedName) > -1)
				{
					recoverOutputDevice(outputDeviceSelectedName);
				}
				else if (defaultChanged)
				{
					// Until then sound is on the default output, and moves with it
					recoverOutputDevice();
				}
			}

			return;
		}

		if (outputDevicePreferredName != null && outputDeviceName != outputDevicePreferredName)
		{
			var currentName = getCurrentOutputDeviceName();

			if (currentName == outputDevicePreferredName)
			{
				recoverOutputDevice(outputDevicePreferredName);
				return;
			}

			outputDeviceName = currentName;
		}
		#end
	}

	// Get & Set Methods
	private static function get_currentOutputDevice():AudioOutputDevice
	{
		var name = getOutputDeviceName(getOpenALDevice());

		if (name == null || name.length == 0)
		{
			return null;
		}

		return new AudioOutputDevice(name, name, name == getCurrentOutputDeviceName());
	}

	private static function get_outputDevices():Array<AudioOutputDevice>
	{
		var defaultName = getCurrentOutputDeviceName();
		var devices = [];
		var hasDefault = false;

		for (name in getOutputDeviceNames())
		{
			if (name == null || name.length == 0)
			{
				continue;
			}

			var isDefault = (name == defaultName);
			hasDefault = hasDefault || isDefault;
			devices.push(new AudioOutputDevice(name, name, isDefault));
		}

		if (!hasDefault && defaultName != null && defaultName.length > 0)
		{
			devices.unshift(new AudioOutputDevice(defaultName, defaultName, true));
		}

		return devices;
	}

	private static function get_playbackMode():AudioPlaybackMode
	{
		return __playbackMode;
	}

	private static function set_playbackMode(value:AudioPlaybackMode):AudioPlaybackMode
	{
		if (value == null)
		{
			value = AudioPlaybackMode.SOLO_AMBIENT;
		}

		#if (lime_cffi && !macro && lime_openal)
		if (value != __playbackMode)
		{
			NativeCFFI.lime_system_set_audio_playback_mode(__playbackModeValue(value));
		}
		#end

		return __playbackMode = value;
	}

	private static function __playbackModeValue(value:AudioPlaybackMode):Int
	{
		return switch (value)
		{
			case AMBIENT: 1;
			case MEDIA: 2;
			default: 0;
		}
	}
}
