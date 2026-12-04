package lime.media.openal;

#if (!lime_doc_gen || lime_openal)
import lime._internal.backend.native.NativeCFFI;
import lime.system.CFFI;
import lime.system.CFFIPointer;
import haxe.io.Bytes;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
class ALC
{
	public static inline var FALSE:Int = 0;
	public static inline var TRUE:Int = 1;
	public static inline var FREQUENCY:Int = 0x1007;
	public static inline var REFRESH:Int = 0x1008;
	public static inline var SYNC:Int = 0x1009;
	public static inline var MONO_SOURCES:Int = 0x1010;
	public static inline var STEREO_SOURCES:Int = 0x1011;
	public static inline var NO_ERROR:Int = 0;
	public static inline var INVALID_DEVICE:Int = 0xA001;
	public static inline var INVALID_CONTEXT:Int = 0xA002;
	public static inline var INVALID_ENUM:Int = 0xA003;
	public static inline var INVALID_VALUE:Int = 0xA004;
	public static inline var OUT_OF_MEMORY:Int = 0xA005;
	public static inline var ATTRIBUTES_SIZE:Int = 0x1002;
	public static inline var ALL_ATTRIBUTES:Int = 0x1003;
	public static inline var DEFAULT_DEVICE_SPECIFIER:Int = 0x1004;
	public static inline var DEVICE_SPECIFIER:Int = 0x1005;
	public static inline var EXTENSIONS:Int = 0x1006;
	public static inline var ENUMERATE_ALL_EXT:Int = 1;
	public static inline var DEFAULT_ALL_DEVICES_SPECIFIER:Int = 0x1012;
	public static inline var ALL_DEVICES_SPECIFIER:Int = 0x1013;
	/**
		The name to read with `getStringList` for the names of the capture
		devices, when `device` is `null`, or with `getString` for an open capture
		device's name.
	**/
	public static inline var CAPTURE_DEVICE_SPECIFIER:Int = 0x310;
	/**
		The name to read with `getString` for the name of the default capture
		device, when `device` is `null`.
	**/
	public static inline var CAPTURE_DEFAULT_DEVICE_SPECIFIER:Int = 0x311;
	/**
		The name to read with `getIntegerv` for the number of sample frames a
		capture device holds, which is how many `captureSamples` can take.
	**/
	public static inline var CAPTURE_SAMPLES:Int = 0x312;
	/**
		The name to read with `getIntegerv` for whether a device is still
		connected: `TRUE`, or `FALSE` once it has been unplugged or lost. It needs
		the `ALC_EXT_disconnect` extension, which `isExtensionPresent` checks for.
	**/
	public static inline var CONNECTED:Int = 0x313;
	/**
		The device type of playback devices, for `eventIsSupported`, from the
		`ALC_SOFT_system_events` extension of OpenAL Soft.
	**/
	public static inline var PLAYBACK_DEVICE_SOFT:Int = 0x19D4;
	/**
		The device type of capture devices, for `eventIsSupported`, from the
		`ALC_SOFT_system_events` extension of OpenAL Soft.
	**/
	public static inline var CAPTURE_DEVICE_SOFT:Int = 0x19D5;
	/**
		The event type of the system's default device changing, for
		`eventIsSupported`.
	**/
	public static inline var EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT:Int = 0x19D6;
	/**
		The event type of a device being added to the system, for
		`eventIsSupported`.
	**/
	public static inline var EVENT_TYPE_DEVICE_ADDED_SOFT:Int = 0x19D7;
	/**
		The event type of a device being removed from the system, for
		`eventIsSupported`.
	**/
	public static inline var EVENT_TYPE_DEVICE_REMOVED_SOFT:Int = 0x19D8;
	/**
		What `eventIsSupported` returns when OpenAL can report the event.
	**/
	public static inline var EVENT_SUPPORTED_SOFT:Int = 0x19D9;
	/**
		What `eventIsSupported` returns when OpenAL can't report the event, or
		doesn't have the `ALC_SOFT_system_events` extension.
	**/
	public static inline var EVENT_NOT_SUPPORTED_SOFT:Int = 0x19DA;

	public static function closeDevice(device:ALDevice):Bool
	{
		#if (lime_cffi && lime_openal && !macro)
		return NativeCFFI.lime_alc_close_device(device);
		#else
		return false;
		#end
	}

	public static function createContext(device:ALDevice, attrlist:Array<Int> = null):ALContext
	{
		#if (lime_cffi && lime_openal && !macro)
		#if hl
		var _attrlist = null;
		if (attrlist != null)
		{
			_attrlist = new hl.NativeArray<Int>(attrlist.length);
			for (i in 0...attrlist.length)
				_attrlist[i] = attrlist[i];
		}
		var attrlist = _attrlist;
		#end
		var handle = NativeCFFI.lime_alc_create_context(device, attrlist);

		if (handle != null)
		{
			return new ALContext(handle);
		}
		#end

		return null;
	}

	public static function destroyContext(context:ALContext):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_destroy_context(context);
		#end
	}

	/**
		Returns `EVENT_SUPPORTED_SOFT` if OpenAL can report `eventType`, one of the
		`EVENT_TYPE_*_SOFT` values, for `deviceType`, which is `PLAYBACK_DEVICE_SOFT`
		or `CAPTURE_DEVICE_SOFT`, on this system. Returns `EVENT_NOT_SUPPORTED_SOFT`
		otherwise, and without the `ALC_SOFT_system_events` extension of OpenAL Soft.
	**/
	public static function eventIsSupported(eventType:Int, deviceType:Int):Int
	{
		#if (lime_cffi && lime_openal && !macro)
		return NativeCFFI.lime_alc_event_is_supported(eventType, deviceType);
		#else
		return EVENT_NOT_SUPPORTED_SOFT;
		#end
	}

	public static function getContextsDevice(context:ALContext):ALDevice
	{
		#if (lime_cffi && lime_openal && !macro)
		var handle:Dynamic = NativeCFFI.lime_alc_get_contexts_device(context);

		if (handle != null)
		{
			return new ALDevice(handle);
		}
		#end

		return null;
	}

	public static function getCurrentContext():ALContext
	{
		#if (lime_cffi && lime_openal && !macro)
		var handle:Dynamic = NativeCFFI.lime_alc_get_current_context();

		if (handle != null)
		{
			return new ALContext(handle);
		}
		#end

		return null;
	}

	public static function getError(device:ALDevice):Int
	{
		#if (lime_cffi && lime_openal && !macro)
		var error = NativeCFFI.lime_alc_get_error(device);
		// An error of Lime's own, from a call it refused before OpenAL saw it
		var held = __takeError(device);
		return held != NO_ERROR ? held : error;
		#else
		return 0;
		#end
	}

	public static function getErrorString(device:ALDevice):String
	{
		return switch (getError(device))
		{
			case INVALID_DEVICE: "INVALID_DEVICE: Invalid device (or no device?)";
			case INVALID_CONTEXT: "INVALID_CONTEXT: Invalid context (or no context?)";
			case INVALID_ENUM: "INVALID_ENUM: Invalid enum value";
			case INVALID_VALUE: "INVALID_VALUE: Invalid param value";
			case OUT_OF_MEMORY: "OUT_OF_MEMORY: OpenAL has run out of memory";
			default: "";
		}
	}

	public static function getIntegerv(device:ALDevice, param:Int, size:Int):Array<Int>
	{
		#if (lime_cffi && lime_openal && !macro)
		var result = NativeCFFI.lime_alc_get_integerv(device, param, size);
		#if hl
		if (result == null) return [];
		var _result = [];
		for (i in 0...result.length)
			_result[i] = result[i];
		return _result;
		#else
		return result;
		#end
		#else
		return null;
		#end
	}

	public static function getString(device:ALDevice, param:Int):String
	{
		#if (lime_cffi && lime_openal && !macro)
		var result = NativeCFFI.lime_alc_get_string(device, param);
		return CFFI.stringValue(result);
		#else
		return null;
		#end
	}

	/**
		Returns the strings OpenAL gives for `param`, one for each device when `device`
		is `null` and `param` is `DEVICE_SPECIFIER`, `CAPTURE_DEVICE_SPECIFIER` or
		`ALL_DEVICES_SPECIFIER`. `getString()` returns only the first of those.
	**/
	public static function getStringList(device:ALDevice, param:Int):Array<String>
	{
		#if (lime_cffi && lime_openal && !macro)
		var result = NativeCFFI.lime_alc_get_string_list(device, param);
		#if hl
		if (result == null) return [];
		var _result = [];
		for (i in 0...result.length)
			_result[i] = CFFI.stringValue(result[i]);
		return _result;
		#else
		return result;
		#end
		#else
		return null;
		#end
	}

	public static function makeContextCurrent(context:ALContext):Bool
	{
		#if (lime_cffi && lime_openal && !macro)
		return NativeCFFI.lime_alc_make_context_current(context);
		#else
		return false;
		#end
	}

	public static function openDevice(deviceName:String = null):ALDevice
	{
		#if (lime_cffi && lime_openal && !macro)
		var handle = NativeCFFI.lime_alc_open_device(deviceName);

		if (handle != null)
		{
			return new ALDevice(handle);
		}
		#end

		return null;
	}

	public static function pauseDevice(device:ALDevice):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_pause_device(device);
		#end
	}

	public static function processContext(context:ALContext):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_process_context(context);
		#end
	}

	/**
		Moves the playback `device` to the output named `deviceName`, or to the
		default output when `deviceName` is `null`, keeping its contexts, sources and
		buffers. Sources that were playing carry on from where they were.

		`attributes` are the same as for `createContext()`, ending with `0`, or
		`null` for the defaults. Needs the `ALC_SOFT_reopen_device` extension of
		OpenAL Soft. Returns `false` if the output could not be opened, and the
		device then keeps the output it had.
	**/
	public static function reopenDevice(device:ALDevice, deviceName:String = null, attributes:Array<Int> = null):Bool
	{
		#if (lime_cffi && lime_openal && !macro)
		if (device == null) return false;
		#if hl
		var _attributes = null;
		if (attributes != null)
		{
			_attributes = new hl.NativeArray<Int>(attributes.length);
			for (i in 0...attributes.length)
				_attributes[i] = attributes[i];
		}
		var attributes = _attributes;
		#end
		return NativeCFFI.lime_alc_reopen_device(device, deviceName, attributes);
		#else
		return false;
		#end
	}

	public static function resumeDevice(device:ALDevice):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_resume_device(device);
		#end
	}

	public static function suspendContext(context:ALContext):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_suspend_context(context);
		#end
	}

	/**
		Returns whether `device`, or OpenAL itself when `device` is `null`, has the
		ALC extension named `extname`, such as `ALC_EXT_disconnect`. It returns
		`false` where Lime doesn't use OpenAL Soft: on iOS, tvOS and the web, and
		with MojoAL.
	**/
	public static function isExtensionPresent(device:ALDevice, extname:String):Bool
	{
		if (extname == null)
		{
			return false;
		}

		#if (lime_cffi && lime_openal && !macro)
		return NativeCFFI.lime_alc_is_extension_present(device, extname);
		#else
		return false;
		#end
	}

	/**
		Opens a capture device, such as a microphone, to record from. `AudioInput`
		records from one without these calls.

		@param deviceName The device's name, from `getStringList` with
		`CAPTURE_DEVICE_SPECIFIER`, or `null` for the default device.
		@param frequency The sample rate to record at, in Hz.
		@param format The sample format, such as `AL.FORMAT_MONO16`.
		@param bufferSize How many sample frames the device can hold until
		`captureSamples` takes them.
		@return The device, or `null` if it can't be opened or there is no OpenAL.
	**/
	public static function captureOpenDevice(deviceName:String = null, frequency:Int, format:Int, bufferSize:Int):ALDevice
	{
		#if (lime_cffi && lime_openal && !macro)
		var handle = NativeCFFI.lime_alc_capture_open_device(deviceName, frequency, format, bufferSize);

		if (handle != null)
		{
			var device = new ALDevice(handle);
			// The size of its frames, which captureSamples checks a buffer against. A format Lime doesn't know isn't
			// recorded, so every call to read from the device is refused (#2748)
			var frameSize = __captureFrameSize(format);
			if (frameSize > 0) __captureDevices = __captureDevices.concat([{device: device, frameSize: frameSize}]);
			return device;
		}
		#end

		return null;
	}

	/**
		Closes a capture device that `captureOpenDevice` opened, and returns
		whether it was closed. It returns `false` where there is no OpenAL.
	**/
	public static function captureCloseDevice(device:ALDevice):Bool
	{
		#if (lime_cffi && lime_openal && !macro)
		var closed:Bool = NativeCFFI.lime_alc_capture_close_device(device);

		if (closed)
		{
			__captureDevices = [for (capture in __captureDevices) if (capture.device != device) capture];
			__errors = [for (held in __errors) if (held.device != device) held];
		}

		return closed;
		#end

		return false;
	}

	/**
		Starts recording into the capture device's buffer.
	**/
	public static function captureStart(device:ALDevice):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_capture_start(device);
		#end
	}

	/**
		Stops recording. The sample frames already recorded stay for
		`captureSamples` to take.
	**/
	public static function captureStop(device:ALDevice):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		NativeCFFI.lime_alc_capture_stop(device);
		#end
	}

	/**
		Moves `samples` sample frames that the capture device has recorded into
		`buffer`, the oldest first. Read `CAPTURE_SAMPLES` with `getIntegerv` to
		know how many there are: asking for more copies nothing.

		A call is refused where `buffer` can't hold `samples` frames of the
		format the device was opened with, or is `null`, or `samples` is
		negative, and so is any call for a device that `captureOpenDevice` didn't
		open, whose format Lime doesn't know. A refused call takes nothing from
		the device and writes nothing, and `getError` then gives
		`INVALID_VALUE`.
	**/
	public static function captureSamples(device:ALDevice, buffer:Bytes, samples:Int):Void
	{
		#if (lime_cffi && lime_openal && !macro)
		// The buffer's frames are counted by division, as a count of frames whose size in bytes wraps in 32 bits
		// would pass a check by multiplication, and OpenAL wrote past the end of a buffer too short (#2748)
		var frameSize = __getCaptureFrameSize(device);
		if (buffer == null || samples < 0 || frameSize == 0 || Std.int(buffer.length / frameSize) < samples)
		{
			__setError(device, INVALID_VALUE);
			return;
		}

		NativeCFFI.lime_alc_capture_samples(device, buffer, samples);
		#end
	}

	#if (lime_cffi && lime_openal && !macro)
	// The capture devices captureOpenDevice opened, with the size of a frame of each one's format, and the errors of
	// Lime's own that getError reports for a device. A device is a native handle, which a map can't be keyed on on
	// Neko, so they are lists compared with ==. Each is replaced rather than changed, so a thread reading one, as a
	// capture loop does, never sees it resized under it
	@:noCompletion private static var __captureDevices:Array<{device:ALDevice, frameSize:Int}> = [];
	@:noCompletion private static var __errors:Array<{device:ALDevice, error:Int}> = [];

	// The size of a frame of each format OpenAL Soft captures in, 0 for one it doesn't: its channels times the size of
	// a sample, a byte for the 8-bit formats, two for the 16-bit and four for the 32-bit integer and float ones
	@:noCompletion private static function __captureFrameSize(format:Int):Int
	{
		var channels = switch (format)
		{
			// MONO8, MONO16, MONO_I32, MONO_FLOAT32
			case 0x1100, 0x1101, 0x19DB, 0x10010: 1;
			// STEREO8, STEREO16, STEREO_I32, STEREO_FLOAT32
			case 0x1102, 0x1103, 0x19DC, 0x10011: 2;
			// QUAD8, QUAD16, QUAD32, QUAD_I32, QUAD_FLOAT32
			case 0x1204, 0x1205, 0x1206, 0x19DF, 0x19E0: 4;
			// 51CHN8, 51CHN16, 51CHN32, 51CHN_I32, 51CHN_FLOAT32
			case 0x120A, 0x120B, 0x120C, 0x19E1, 0x19E2: 6;
			// 61CHN8, 61CHN16, 61CHN32, 61CHN_I32, 61CHN_FLOAT32
			case 0x120D, 0x120E, 0x120F, 0x19E3, 0x19E4: 7;
			// 71CHN8, 71CHN16, 71CHN32, 71CHN_I32, 71CHN_FLOAT32
			case 0x1210, 0x1211, 0x1212, 0x19E5, 0x19E6: 8;
			default: 0;
		}

		var sampleSize = switch (format)
		{
			case 0x1100, 0x1102, 0x1204, 0x120A, 0x120D, 0x1210: 1;
			case 0x1101, 0x1103, 0x1205, 0x120B, 0x120E, 0x1211: 2;
			default: 4;
		}

		return channels * sampleSize;
	}

	@:noCompletion private static function __getCaptureFrameSize(device:ALDevice):Int
	{
		for (capture in __captureDevices)
		{
			if (capture.device == device) return capture.frameSize;
		}

		return 0;
	}

	@:noCompletion private static function __setError(device:ALDevice, error:Int):Void
	{
		__errors = [for (held in __errors) if (held.device != device) held].concat([{device: device, error: error}]);
	}

	@:noCompletion private static function __takeError(device:ALDevice):Int
	{
		var errors = __errors;

		for (held in errors)
		{
			if (held.device == device)
			{
				__errors = [for (other in errors) if (other.device != device) other];
				return held.error;
			}
		}

		return NO_ERROR;
	}
	#end

	// OpenAL Soft takes one event callback for the whole process. Lime keeps it and
	// queues the events, since they arrive on OpenAL's threads, and AudioManager
	// reads them on the main thread.
	@:allow(lime.media.AudioManager)
	private static function __eventControl(events:Array<Int>, enable:Bool):Bool
	{
		#if (lime_cffi && lime_openal && !macro)
		#if hl
		var _events = new hl.NativeArray<Int>(events.length);
		for (i in 0...events.length)
			_events[i] = events[i];
		return NativeCFFI.lime_alc_event_control(_events, enable);
		#else
		return NativeCFFI.lime_alc_event_control(events, enable);
		#end
		#else
		return false;
		#end
	}

	// Returns the queued events as pairs of event type and device type
	@:allow(lime.media.AudioManager)
	private static function __pollEvents():Array<Int>
	{
		#if (lime_cffi && lime_openal && !macro)
		var result = NativeCFFI.lime_alc_poll_events();
		#if hl
		if (result == null) return [];
		var _result = [];
		for (i in 0...result.length)
			_result[i] = result[i];
		return _result;
		#else
		return result;
		#end
		#else
		return [];
		#end
	}
}
#end
