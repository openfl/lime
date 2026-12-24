package lime._internal.backend.native;

import haxe.io.Bytes;
import haxe.Int64;
import haxe.Timer;
import lime.math.Vector4;
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.media.openal.ALC;
import lime.media.openal.ALSource;
import lime.media.vorbis.VorbisFile;
import lime.media.AudioManager;
import lime.media.AudioSource;
import lime.system.CFFIPointer;
import lime.utils.UInt8Array;
#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
#if target.threaded
import sys.thread.Lock;
import sys.thread.Mutex;
import sys.thread.Thread;
#elseif cpp
import cpp.vm.Lock;
import cpp.vm.Mutex;
import cpp.vm.Thread;
#else
import neko.vm.Lock;
import neko.vm.Mutex;
import neko.vm.Thread;
#end
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.media.AudioBuffer)
@:access(lime.media.vorbis.VorbisFile)
class NativeAudioSource
{
	private static var STREAM_BUFFER_SIZE = 48000;
	#if (native_audio_buffers && !macro)
	private static var STREAM_NUM_BUFFERS = Std.parseInt(haxe.macro.Compiler.getDefine("native_audio_buffers"));
	#else
	private static var STREAM_NUM_BUFFERS = 3;
	#end
	private static var STREAM_TIMER_FREQUENCY = 100;

	#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
	/**
		Streams are fed from a thread of their own, so a stall on the main thread (a load, a window drag, a long frame)
		doesn't drain their few buffers and drop the sound. The main thread's stream timer still completes them.

		Each source has two locks, always taken in this order. `decodeMutex` covers the decoder and everything a seek
		resets; `stateMutex` covers the queue and the stream times `getCurrentTime` reads, and is only held for a few
		OpenAL calls, so the main thread never waits for a buffer to decode to read a source's time.
	**/
	private static inline var STREAM_FEED_INTERVAL = 0.02;

	private static var feedMutex:Mutex;
	private static var feedSources:Array<NativeAudioSource> = [];
	private static var feedWake:Lock;
	private static var feedThread:Thread;

	private var decodeMutex = new Mutex();
	private var stateMutex = new Mutex();
	// Set if feeding this source threw: the main thread's timer then refills it, where the error shows
	private var feedFailed:Bool;
	#end

	#if lime_openalsoft
	private static var hasDirectChannelsExt:Null<Bool>;
	#end
	// The sources from play() until stop() or dispose(), which a lost output's recovery carries on. A source only
	// in the application's hands can be collected with its OpenAL source, so it isn't held here (#2537)
	private static var activeSources:Array<NativeAudioSource> = [];
	// Counts the OpenAL contexts made again after a lost output or closed by AudioManager.shutdown(), so a source
	// that wasn't playing then makes its own OpenAL source again when it is next used
	private static var contextGeneration:Int = 0;

	private var handleGeneration:Int = 0;
	// Made with no OpenAL context, as before the first output comes, so it makes its OpenAL source once there is one
	private var waitingForContext:Bool = false;
	// As set, for a source whose OpenAL source is made again
	private var gain:Float = 1;
	private var pitch:Float = 1;

	private var buffers:Array<ALBuffer>;
	private var bufferTimeBlocks:Array<Float>;
	private var completed:Bool;
	private var dataLength:Int;
	private var format:Int;
	private var handle:ALSource;
	private var length:Null<Int>;
	private var loops:Int;
	private var parent:AudioSource;
	private var ownsVorbisStream:Bool;
	private var playing:Bool;
	// A time set while the source isn't playing: OpenAL reports a rewound source's offset as 0 until it plays,
	// so play() would otherwise start from the beginning. While it plays, a time past its end, where it stands until it
	// completes on the next update
	private var pendingTime:Int = -1;
	// A stream paused by pause() and not sought since, which play() resumes as it is
	private var resumable:Bool = false;

	// Set while AudioSource.playTogether plays this source, which then starts with the rest in one alSourcePlayv
	private var playTogetherHandles:Array<ALSource>;
	private var position:Vector4;
	private var queuedBufferCount:Int;
	private var queuedBufferLoopCounts:Array<Int>;
	private var queuedStreamLoopCount:Int;
	private var readArray:UInt8Array;
	private var readBuffer:Bytes;
	private var recoveryCompleted:Bool;
	private var recoveryGain:Float;
	private var recoveryLength:Null<Int>;
	private var recoveryLoops:Int;
	private var recoveryPending:Bool;
	private var recoveryPitch:Float;
	private var recoveryPlaying:Bool;
	private var recoveryPosition:Vector4;
	private var recoveryTime:Int;
	private var sdlSoundStream:CFFIPointer;
	// The native stream reads from these bytes, which the buffer drops when disposed
	private var sdlSoundStreamBytes:Bytes;
	private var samples:Int;
	private var stream:Bool;
	// Whether the stream decodes with SDL_sound, chosen when it opens: the buffer can be disposed of while it plays
	private var streamSDLSound:Bool;

	#if lime_audio_test_hooks
	/**
		Tests only: each stream buffer queued, with its bytes, the stream time (seconds) of its first frame, and whether it
		is the first since the queue was emptied (a seek, a stop or a new source).
	**/
	public static var onTestQueue:AudioSource->Bytes->Float->Bool->Void;

	private var testQueueEmptied = true;

	/** Tests only: each time a source is started, and how ("play", "together" or "starved"). **/
	public static var onTestStart:AudioSource->String->Void;
	#end
	private var streamByteRate:Float;
	private var streamCanSeek:Bool;
	private var streamExhausted:Bool;
	private var streamPosition:Float;
	private var streamTimer:Timer;
	// Whether the stream opened on a download whose rest was still to come, so it is opened again to seek, and the
	// furthest time it has decoded, which a seek can go to while the rest is still to come, as that much has certainly
	// arrived
	private var sdlSoundDownloading:Bool = false;
	private var sdlSoundDownloadReached:Float = 0;
	// Buffers taken off the queue while a download was too short ahead of its decoder to fill them, which the next
	// refill fills first. Left off the queue, they would never be processed again and the stream would lose them.
	private var waitingBuffers:Array<ALBuffer> = [];
	private var timer:Timer;
	private var vorbisStream:VorbisFile;
	// The stream time of the first frame of the last buffer read
	private var lastReadStartTime:Float;
	// Per refill, kept to spare the feeding thread allocations (and so collections)
	private var refillStartTimes:Array<Float> = [];
	private var refillLoopCounts:Array<Int> = [];

	public function new(parent:AudioSource)
	{
		this.parent = parent;

		position = new Vector4();
	}

	private inline function lockDecode():Void
	{
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		decodeMutex.acquire();
		#end
	}

	private inline function unlockDecode():Void
	{
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		decodeMutex.release();
		#end
	}

	private inline function lockState():Void
	{
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		stateMutex.acquire();
		#end
	}

	private inline function unlockState():Void
	{
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		stateMutex.release();
		#end
	}

	private inline function lockAll():Void
	{
		lockDecode();
		lockState();
	}

	private inline function unlockAll():Void
	{
		unlockState();
		unlockDecode();
	}

	private function startFeeding():Void
	{
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		if (feedMutex == null)
		{
			feedMutex = new Mutex();
			feedWake = new Lock();
		}

		feedFailed = false;
		feedMutex.acquire();
		if (feedSources.indexOf(this) < 0) feedSources.push(this);
		if (feedThread == null) feedThread = Thread.create(feedLoop);
		feedMutex.release();
		feedWake.release();
		#end
	}

	private function stopFeeding():Void
	{
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		if (feedMutex == null) return;
		feedMutex.acquire();
		feedSources.remove(this);
		feedMutex.release();
		#end
	}

	#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
	private static function feedLoop():Void
	{
		var batch:Array<NativeAudioSource> = [];

		while (true)
		{
			// Copied, so the list's lock is never held with a source's
			feedMutex.acquire();
			while (batch.length > 0) batch.pop();
			for (source in feedSources) batch.push(source);
			feedMutex.release();

			if (batch.length == 0)
			{
				feedWake.wait();
				continue;
			}

			for (source in batch)
			{
				source.feed();
			}

			while (batch.length > 0) batch.pop();
			Sys.sleep(STREAM_FEED_INTERVAL);
		}
	}

	private function feed():Void
	{
		decodeMutex.acquire();

		try
		{
			if (playing && stream && handle != null && handleGeneration == contextGeneration && !feedFailed) refillBuffersLocked(null, true);
		}
		catch (e:Dynamic)
		{
			feedFailed = true;
		}

		decodeMutex.release();
	}
	#end

	@:allow(lime.media.AudioManager)
	private static function prepareAudioContextRecovery():Void
	{
		contextGeneration++;

		for (source in activeSources.copy())
		{
			source.prepareAudioContextRecoverySource();
		}
	}

	// The next context gives the ids of this one's sources to its own
	@:allow(lime.media.AudioManager)
	private static function audioContextClosed():Void
	{
		contextGeneration++;
	}

	@:allow(lime.media.AudioManager)
	private static function restoreAudioContextRecovery():Void
	{
		for (source in activeSources.copy())
		{
			source.restoreAudioContextRecoverySource();
		}
	}

	@:allow(lime.media.AudioManager)
	private static function audioOutputReopened():Void
	{
		for (source in activeSources.copy())
		{
			source.resyncCompletionTimer();
		}
	}

	public function dispose():Void
	{
		lockAll();

		try
		{
			__dispose();
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function __dispose():Void
	{
		stopFeeding();
		activeSources.remove(this);
		waitingForContext = false;

		// An OpenAL source and buffers of a context made again since are gone with it, and their ids are the new
		// context's, so nothing is asked of them
		if (handle != null && handleGeneration != contextGeneration)
		{
			handle = null;
			buffers = null;
		}

		if (handle != null)
		{
			stop();
			AL.sourcei(handle, AL.BUFFER, null);
			AL.deleteSource(handle);
			if (buffers != null)
			{
				for (buffer in buffers)
				{
					AL.deleteBuffer(buffer);
				}
				buffers = null;
			}
			handle = null;
		}

		clearSDLSoundStream();
		clearVorbisStream();
		readArray = null;
		readBuffer = null;
	}

	public function init():Void
	{
		lockAll();

		try
		{
			__init();
			waitingForContext = handle == null && ALC.getCurrentContext() == null;
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function __init():Void
	{
		dataLength = 0;
		format = 0;
		stream = false;
		streamSDLSound = false;
		streamByteRate = 0;
		streamCanSeek = false;
		streamExhausted = false;
		streamPosition = 0;
		queuedBufferCount = 0;
		queuedBufferLoopCounts = [];
		queuedStreamLoopCount = 0;
		ownsVorbisStream = false;
		sdlSoundDownloading = false;
		sdlSoundDownloadReached = 0;
		waitingBuffers = [];
		clearVorbisStream();
		clearSDLSoundStream();

		if (parent.buffer.channels == 1)
		{
			if (parent.buffer.bitsPerSample == 8)
			{
				format = AL.FORMAT_MONO8;
			}
			else if (parent.buffer.bitsPerSample == 16)
			{
				format = AL.FORMAT_MONO16;
			}
		}
		else if (parent.buffer.channels == 2)
		{
			if (parent.buffer.bitsPerSample == 8)
			{
				format = AL.FORMAT_STEREO8;
			}
			else if (parent.buffer.bitsPerSample == 16)
			{
				format = AL.FORMAT_STEREO16;
			}
		}

		streamByteRate = parent.buffer.sampleRate * parent.buffer.channels * (parent.buffer.bitsPerSample / 8);

		if (hasSDLSoundStreamSource())
		{
			if (openSDLSoundStream())
			{
				stream = true;
				streamSDLSound = true;
				if (parent.buffer.__srcSDLSoundDuration > 0)
				{
					dataLength = Std.int(Math.ceil(parent.buffer.__srcSDLSoundDuration * streamByteRate / 1000));
					dataLength = alignStreamRequestLength(dataLength);
				}
				else
				{
					dataLength = -1;
				}

				buffers = new Array();
				bufferTimeBlocks = new Array();

				for (i in 0...STREAM_NUM_BUFFERS)
				{
					buffers.push(AL.createBuffer());
					bufferTimeBlocks.push(0);
				}

				handle = AL.createSource();
				handleGeneration = contextGeneration;
			}
			else if (parent.buffer.__srcVorbisFile == null && parent.buffer.data == null)
			{
				handle = null;
				return;
			}
		}

		if (!stream && hasVorbisStreamSource())
		{
			if (openVorbisStream())
			{
				stream = true;
				dataLength = Std.int(Int64.toInt(vorbisStream.pcmTotal()) * parent.buffer.channels * (parent.buffer.bitsPerSample / 8));

				buffers = new Array();
				bufferTimeBlocks = new Array();

				for (i in 0...STREAM_NUM_BUFFERS)
				{
					buffers.push(AL.createBuffer());
					bufferTimeBlocks.push(0);
				}

				handle = AL.createSource();
				handleGeneration = contextGeneration;
			}
			else if (parent.buffer.data == null)
			{
				handle = null;
				return;
			}
		}
		else if (!stream)
		{
			if (parent.buffer.__srcBuffer == null)
			{
				parent.buffer.__srcBuffer = AL.createBuffer();

				if (parent.buffer.__srcBuffer != null)
				{
					AL.bufferData(parent.buffer.__srcBuffer, format, parent.buffer.data, parent.buffer.data.length, parent.buffer.sampleRate);
					parent.buffer.__srcBufferContext = AudioManager.__contextGeneration;
				}
			}
			else if (parent.buffer.__srcBufferContext != AudioManager.__contextGeneration)
			{
				parent.buffer.__srcBuffer = null;
				__init();
				return;
			}

			dataLength = parent.buffer.data.length;

			handle = AL.createSource();
			handleGeneration = contextGeneration;

			if (handle != null)
			{
				AL.sourcei(handle, AL.BUFFER, parent.buffer.__srcBuffer);
			}
		}

		#if lime_openalsoft
		// Without a context, OpenAL has no extension
		if (hasDirectChannelsExt == null && handle != null)
		{
			hasDirectChannelsExt = AL.isExtensionPresent("AL_SOFT_direct_channels")
				&& AL.isExtensionPresent("AL_SOFT_direct_channels_remix");
		}

		// With every OpenAL source in use there is no handle, which Neko's binding read through (#2537)
		if (hasDirectChannelsExt && handle != null)
		{
			AL.sourcei(handle, AL.DIRECT_CHANNELS_SOFT, AL.REMIX_UNMATCHED_SOFT);
		}
		#end

		if (dataLength > 0)
		{
			samples = Std.int((dataLength * 8.0) / (parent.buffer.channels * parent.buffer.bitsPerSample));
		}
		else
		{
			samples = 0;
		}
	}

	public function play():Void
	{
		lockAll();

		try
		{
			__play();
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function __play():Void
	{
		/*var pitch:Float = AL.getSourcef (handle, AL.PITCH);
			trace(pitch);
			AL.sourcef (handle, AL.PITCH, pitch*0.9);
			pitch = AL.getSourcef (handle, AL.PITCH);
			trace(pitch); */
		/*var pos = getPosition();
			trace(AL.DISTANCE_MODEL);
			AL.distanceModel(AL.INVERSE_DISTANCE);
			trace(AL.DISTANCE_MODEL);
			AL.sourcef(handle, AL.ROLLOFF_FACTOR, 5);
			setPosition(new Vector4(10, 10, -100));
			pos = getPosition();
			trace(pos); */
		/*var filter = AL.createFilter();
			trace(AL.getErrorString());

			AL.filteri(filter, AL.FILTER_TYPE, AL.FILTER_LOWPASS);
			trace(AL.getErrorString());

			AL.filterf(filter, AL.LOWPASS_GAIN, 0.5);
			trace(AL.getErrorString());

			AL.filterf(filter, AL.LOWPASS_GAINHF, 0.5);
			trace(AL.getErrorString());

			AL.sourcei(handle, AL.DIRECT_FILTER, filter);
			trace(AL.getErrorString()); */

		recoverStaleHandle();

		if (playing || handle == null)
		{
			return;
		}

		playing = true;
		if (activeSources.indexOf(this) == -1) activeSources.push(this);

		if (stream)
		{
			if (resumable && !completed && AL.__getSourceInt(handle, AL.SOURCE_STATE) == AL.PAUSED)
			{
				// The paused source carries on with the buffers it has queued, so the
				// decoder isn't sought and refilled
				resumable = false;
				startSource();
				scheduleCompletion(__getCurrentTime());
			}
			else
			{
				resumable = false;
				var time = completed ? 0 : (pendingTime >= 0 ? pendingTime : getCurrentTime());
				setCurrentTime(time);
			}

			// A loop is played from the stream timer, whose timer is replaced, not left running (#2526)
			if (streamTimer != null) streamTimer.stop();
			streamTimer = new Timer(STREAM_TIMER_FREQUENCY);
			streamTimer.run = streamTimer_onRun;
			// A source waiting for AudioSource.playTogether is stopped, and OpenAL counts a stopped source's buffers as
			// played: it's fed once playTogether has started it
			if (playTogetherHandles == null) startFeeding();
		}
		else
		{
			var time = completed ? 0 : (pendingTime >= 0 ? pendingTime : getCurrentTime());

			setCurrentTime(time);
		}
	}

	public static function playTogether(sources:Array<AudioSource>):Void
	{
		var handles:Array<ALSource> = [];
		var started:Array<NativeAudioSource> = [];

		for (source in sources)
		{
			if (source == null) continue;
			var backend = @:privateAccess source.__backend;
			if (backend.playTogetherHandles != null) continue;
			backend.playTogetherHandles = handles;
			started.push(backend);
		}

		var error:Dynamic = null;
		var failed = false;

		try
		{
			for (backend in started)
			{
				backend.play();
			}
		}
		catch (e:Dynamic)
		{
			error = e;
			failed = true;
		}

		for (backend in started)
		{
			backend.playTogetherHandles = null;
		}

		// Sources already played are started even when a later one fails, so none is left waiting
		if (handles.length > 0) AL.sourcePlayv(handles);

		for (backend in started)
		{
			if (backend.playing && backend.stream && backend.handle != null) backend.startFeeding();
		}

		if (failed) throw error;
	}

	/** Starts the source now, or with the rest of AudioSource.playTogether so they all begin in the same mixer update. **/
	private function startSource():Void
	{
		if (playTogetherHandles != null)
		{
			if (playTogetherHandles.indexOf(handle) < 0) playTogetherHandles.push(handle);
			#if lime_audio_test_hooks if (onTestStart != null) onTestStart(parent, "together"); #end
		}
		else
		{
			AL.sourcePlay(handle);
			#if lime_audio_test_hooks if (onTestStart != null) onTestStart(parent, "play"); #end
		}
	}

	public function pause():Void
	{
		recoverStaleHandle();
		lockState();
		var wasPlaying = playing;
		playing = false;
		stopFeeding();

		if (handle != null)
		{
			AL.sourcePause(handle);
			resumable = stream && wasPlaying;

			if (streamTimer != null)
			{
				streamTimer.stop();
				streamTimer = null;
			}

			if (timer != null)
			{
				timer.stop();
				timer = null;
			}
		}

		unlockState();
	}

	private function clearSDLSoundStream():Void
	{
		#if (!macro && lime_cffi && lime_sdl_sound)
		if (sdlSoundStream != null)
		{
			NativeCFFI.lime_sdl_sound_stream_clear(sdlSoundStream);
			sdlSoundStream = null;
		}

		sdlSoundStreamBytes = null;
		#end
	}

	private function clearVorbisStream():Void
	{
		#if lime_vorbis
		if (ownsVorbisStream && vorbisStream != null)
		{
			vorbisStream.clear();
		}
		#end

		vorbisStream = null;
		ownsVorbisStream = false;
	}

	private function hasSDLSoundStreamSource():Bool
	{
		return parent.buffer != null
			&& (parent.buffer.__srcSDLSoundBytes != null
				|| parent.buffer.__srcSDLSoundPath != null
				|| parent.buffer.__srcSDLSoundDownload != null);
	}

	private function hasVorbisStreamSource():Bool
	{
		return parent.buffer != null
			&& (parent.buffer.__srcVorbisBytes != null || parent.buffer.__srcVorbisPath != null || parent.buffer.__srcVorbisFile != null);
	}

	private function openSDLSoundStream():Bool
	{
		#if (!macro && lime_cffi && lime_sdl_sound)
		clearSDLSoundStream();
		sdlSoundDownloading = false;

		if (parent.buffer.__srcSDLSoundBytes != null)
		{
			sdlSoundStreamBytes = parent.buffer.__srcSDLSoundBytes;
			sdlSoundStream = NativeCFFI.lime_sdl_sound_stream_from_bytes(sdlSoundStreamBytes);
		}
		else if (parent.buffer.__srcSDLSoundPath != null)
		{
			sdlSoundStream = NativeCFFI.lime_sdl_sound_stream_from_file(parent.buffer.__srcSDLSoundPath);
		}
		#if (!emscripten && !doc_gen)
		else if (parent.buffer.__srcSDLSoundDownload != null)
		{
			var download:NativeAudioDownload = parent.buffer.__srcSDLSoundDownload;
			sdlSoundStream = NativeCFFI.lime_sdl_sound_stream_from_download(download.handle, download.ext);
			// A download that has all arrived is read as bytes are
			sdlSoundDownloading = (sdlSoundStream != null && NativeCFFI.lime_sdl_sound_stream_bytes_ahead(sdlSoundStream) >= 0);
		}
		#end

		if (sdlSoundStream != null)
		{
			// A download with nothing more to come seeks in what arrived, also where it failed before its end
			streamCanSeek = parent.buffer.__srcSDLSoundCanSeek || (parent.buffer.__srcSDLSoundDownload != null && !sdlSoundDownloading);
			streamExhausted = false;
			streamPosition = 0;
			return true;
		}
		#end

		return false;
	}

	private function openVorbisStream():Bool
	{
		#if lime_vorbis
		clearVorbisStream();

		if (parent.buffer.__srcVorbisBytes != null)
		{
			vorbisStream = VorbisFile.fromBytes(parent.buffer.__srcVorbisBytes);
			ownsVorbisStream = (vorbisStream != null);
		}
		else if (parent.buffer.__srcVorbisPath != null)
		{
			vorbisStream = VorbisFile.fromFile(parent.buffer.__srcVorbisPath);
			ownsVorbisStream = (vorbisStream != null);
		}
		else if (parent.buffer.__srcVorbisFile != null)
		{
			// Opened again from the same bytes or file: other sources may play the buffer on other threads, each
			// from a time of its own
			var vorbisFile = parent.buffer.__srcVorbisFile;
			if (vorbisFile.bytes != null) vorbisStream = VorbisFile.fromBytes(vorbisFile.bytes);
			else if (vorbisFile.path != null) vorbisStream = VorbisFile.fromFile(vorbisFile.path);
			ownsVorbisStream = (vorbisStream != null);
		}

		if (vorbisStream != null)
		{
			streamCanSeek = vorbisStream.seekable();
			streamExhausted = false;
			return true;
		}
		#end

		return false;
	}

	private function resetSDLSoundStream(time:Int):Bool
	{
		#if (!macro && lime_cffi && lime_sdl_sound)
		if (time < 0)
		{
			time = 0;
		}

		if (sdlSoundDownloading)
		{
			// Opened again over all that has arrived, which the decoder measured when it opened, and sought no further
			// than this source has decoded
			var reached = Std.int(sdlSoundDownloadReached * 1000);
			if (!openSDLSoundStream()) return false;

			if (sdlSoundDownloading)
			{
				if (time > reached) time = reached;
				if (time <= 0) return true;

				if (NativeCFFI.lime_sdl_sound_stream_seek(sdlSoundStream, time))
				{
					streamExhausted = false;
					streamPosition = time / 1000;
					return true;
				}

				return false;
			}

			// All of it arrived as it opened, so it seeks as bytes do
		}

		if (sdlSoundStream == null && !openSDLSoundStream())
		{
			return false;
		}

		if (time == 0)
		{
			if (streamCanSeek && NativeCFFI.lime_sdl_sound_stream_rewind(sdlSoundStream))
			{
				streamExhausted = false;
				streamPosition = 0;
				return true;
			}

			return openSDLSoundStream();
		}

		if (streamCanSeek && NativeCFFI.lime_sdl_sound_stream_seek(sdlSoundStream, time))
		{
			streamExhausted = false;
			streamPosition = time / 1000;
			return true;
		}
		#end

		return false;
	}

	private function resetVorbisStream(time:Int):Bool
	{
		#if lime_vorbis
		if (time < 0)
		{
			time = 0;
		}

		if (vorbisStream == null && !openVorbisStream())
		{
			return false;
		}

		if (!streamCanSeek)
		{
			return (time == 0 && openVorbisStream());
		}

		if (vorbisStream.timeSeek(time / 1000) == 0)
		{
			streamExhausted = false;
			return true;
		}

		if (time == 0)
		{
			return openVorbisStream();
		}
		#end

		return false;
	}

	private function shiftBufferTimeBlocks(time:Float):Void
	{
		for (i in 0...STREAM_NUM_BUFFERS - 1)
		{
			bufferTimeBlocks[i] = bufferTimeBlocks[i + 1];
		}

		bufferTimeBlocks[STREAM_NUM_BUFFERS - 1] = time;
	}

	private function alignStreamRequestLength(length:Int):Int
	{
		var frameSize = Std.int(parent.buffer.channels * (parent.buffer.bitsPerSample / 8));

		if (frameSize <= 0)
		{
			return length;
		}

		// Whole sample frames only: a stream's position comes from its time, so near the end what's left can be less
		// than a frame, and asking for that part of one made SDL_sound end the sample with an error
		return length - (length % frameSize);
	}

	private function getStreamBytePosition(useSDLSound:Bool, vorbisFile:VorbisFile):Int
	{
		if (useSDLSound)
		{
			return Std.int(streamPosition * streamByteRate);
		}

		#if lime_vorbis
		// libvorbis counts frames, and the stream's length is in bytes (#2533)
		return (vorbisFile != null) ? Std.int(Int64.toInt(vorbisFile.pcmTell()) * parent.buffer.channels * (parent.buffer.bitsPerSample / 8)) : 0;
		#else
		return 0;
		#end
	}

	private function shouldLoopStreamInline():Bool
	{
		return stream && loops > 0 && length == null;
	}

	private function resetStreamForLoop(useSDLSound:Bool):Bool
	{
		if (!shouldLoopStreamInline() || loops <= queuedStreamLoopCount)
		{
			return false;
		}

		var streamTime = parent.offset;
		var reset = useSDLSound ? resetSDLSoundStream(streamTime) : resetVorbisStream(streamTime);

		if (!reset)
		{
			return false;
		}

		queuedStreamLoopCount++;
		streamExhausted = false;
		return true;
	}

	private function consumeProcessedStreamLoopCounts(processed:Int):Void
	{
		if (queuedBufferLoopCounts == null || processed <= 0)
		{
			return;
		}

		var completedLoops = 0;
		for (i in 0...processed)
		{
			if (queuedBufferLoopCounts.length == 0)
			{
				break;
			}

			completedLoops += queuedBufferLoopCounts.shift();
		}

		if (completedLoops > 0)
		{
			loops -= completedLoops;
			if (loops < 0)
			{
				loops = 0;
			}

			queuedStreamLoopCount -= completedLoops;
			if (queuedStreamLoopCount < 0)
			{
				queuedStreamLoopCount = 0;
			}
		}
	}

	private function clearQueuedBuffers():Void
	{
		if (handle == null)
		{
			queuedBufferCount = 0;
			return;
		}

		// Detached rather than unqueued: a source that hasn't started yet (a seek before play()) has no processed buffers,
		// so unqueuing them fails, the refill queues the same buffers again, and as they're still queued OpenAL keeps their
		// old audio and replays it. Detaching works on any source that isn't playing, as the seek has stopped it.
		AL.sourcei(handle, AL.BUFFER, null);

		queuedBufferCount = 0;
		waitingBuffers = [];
		queuedBufferLoopCounts = [];
		queuedStreamLoopCount = 0;
		#if lime_audio_test_hooks testQueueEmptied = true; #end
	}

	private function prepareAudioContextRecoverySource():Void
	{
		lockAll();

		try
		{
			__prepareAudioContextRecoverySource();
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function __prepareAudioContextRecoverySource():Void
	{
		stopFeeding();

		if (parent.buffer == null)
		{
			recoveryPending = false;
			return;
		}

		recoveryPending = true;
		recoveryCompleted = completed;
		recoveryGain = getGain();
		recoveryLength = length;
		recoveryLoops = loops;
		recoveryPitch = getPitch();
		recoveryPlaying = playing;
		recoveryPosition = getPosition().clone();
		recoveryTime = getCurrentTime();

		if (streamTimer != null)
		{
			streamTimer.stop();
			streamTimer = null;
		}

		if (timer != null)
		{
			timer.stop();
			timer = null;
		}

		playing = false;
		handle = null;
		buffers = null;
		bufferTimeBlocks = null;
		waitingBuffers = [];
		queuedBufferCount = 0;
		queuedBufferLoopCounts = [];
		queuedStreamLoopCount = 0;

		if (parent.buffer != null)
		{
			parent.buffer.__srcBuffer = null;
			parent.buffer.__srcBufferContext = 0;
		}

		clearSDLSoundStream();
		clearVorbisStream();
	}

	// The completion timer runs on the clock, but a source held through a lost
	// output stood still until the device was reopened, so the timer is set again
	// from where the sound really is
	private function resyncCompletionTimer():Void
	{
		if (!playing || handle == null || timer == null)
		{
			return;
		}

		timer.stop();
		var timeRemaining = Std.int((getLength() - getCurrentTime()) / getPitch());
		timer = new Timer(timeRemaining > 0 ? timeRemaining : 1);
		timer.run = timer_onRun;
	}

	private function restoreAudioContextRecoverySource():Void
	{
		lockAll();

		try
		{
			__restoreAudioContextRecoverySource();
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function __restoreAudioContextRecoverySource():Void
	{
		if (!recoveryPending || parent.buffer == null)
		{
			return;
		}

		recoveryPending = false;
		completed = recoveryCompleted;
		length = recoveryLength;
		loops = recoveryLoops;
		playing = false;

		init();

		if (handle == null)
		{
			return;
		}

		setGain(recoveryGain);
		setPitch(recoveryPitch);
		setPosition(recoveryPosition);
		setCurrentTime(recoveryTime);
		completed = recoveryCompleted;

		if (recoveryPlaying)
		{
			play();
		}
	}

	// A source that wasn't playing when the OpenAL context was made again after a lost output still has an
	// OpenAL source of the old context, so it makes one in the new, set as it was. Each method that passes the handle
	// to OpenAL calls this first, before it locks, as the new context gives the old id to a source of its own
	private function recoverStaleHandle():Void
	{
		if (parent.buffer == null) return;

		if (handle == null)
		{
			if (!waitingForContext || ALC.getCurrentContext() == null) return;
		}
		else if (handleGeneration == contextGeneration) return;

		waitingForContext = false;
		lockAll();

		try
		{
			var wasCompleted = completed;
			var wasLength = length;
			var wasLoops = loops;

			handle = null;
			buffers = null;
			bufferTimeBlocks = null;
			queuedBufferCount = 0;
			queuedBufferLoopCounts = [];
			queuedStreamLoopCount = 0;
			clearSDLSoundStream();
			clearVorbisStream();

			__init();
			waitingForContext = handle == null && ALC.getCurrentContext() == null;

			completed = wasCompleted;
			length = wasLength;
			loops = wasLoops;

			if (handle != null)
			{
				AL.sourcef(handle, AL.GAIN, gain);
				AL.sourcef(handle, AL.PITCH, pitch);
				AL.source3f(handle, AL.POSITION, position.x, position.y, position.z);
			}
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function ensureReadBuffer(length:Int):Bool
	{
		if (length <= 0)
		{
			return false;
		}

		if (readBuffer == null || readBuffer.length < length)
		{
			readBuffer = Bytes.alloc(length);
			readArray = UInt8Array.fromBytes(readBuffer);
		}

		return true;
	}

	private function readSDLSoundBuffer(length:Int):Int
	{
		#if (!macro && lime_cffi && lime_sdl_sound)
		if (sdlSoundStream == null || length <= 0 || streamByteRate <= 0)
		{
			return 0;
		}

		if (!ensureReadBuffer(length))
		{
			return 0;
		}

		var read = NativeCFFI.lime_sdl_sound_stream_read(sdlSoundStream, readBuffer, length);

		if (read <= 0)
		{
			return read;
		}

		lastReadStartTime = streamPosition;
		streamPosition += read / streamByteRate;
		if (streamPosition > sdlSoundDownloadReached) sdlSoundDownloadReached = streamPosition;
		return read;
		#else
		return 0;
		#end
	}

	// Whether a download has arrived far enough past where its decoder reads for another buffer to be decoded. A
	// decoder that reads up to the end of what has arrived takes it as the end of the sound.
	private function hasDownloadAhead():Bool
	{
		#if (!macro && lime_cffi && lime_sdl_sound && !emscripten && !doc_gen)
		var ahead = NativeCFFI.lime_sdl_sound_stream_bytes_ahead(sdlSoundStream);

		if (ahead < 0)
		{
			// All of it has arrived, so the stream reads to its end
			return true;
		}

		return ahead >= NativeAudioDownload.DECODE_MARGIN;
		#else
		return true;
		#end
	}

	private function readVorbisFileBuffer(vorbisFile:VorbisFile, length:Int):Int
	{
		#if lime_vorbis
		if (vorbisFile == null || !ensureReadBuffer(length))
		{
			return 0;
		}

		var read = 0, total = 0, readMax;
		var startTime = vorbisFile.timeTell();

		while (total < length)
		{
			readMax = 4096;

			if (readMax > length - total)
			{
				readMax = length - total;
			}

			read = vorbisFile.read(readBuffer, total, readMax);

			if (read > 0)
			{
				total += read;
			}
			else
			{
				break;
			}
		}

		// Record the buffer's start time only for a buffer that will be queued, as the SDL_sound reader does
		if (total > 0) lastReadStartTime = startTime;
		return total;
		#else
		return 0;
		#end
	}

	/**
		Refills the stream's processed buffers (or `buffers`) and queues them, with the decoder held. With `restartStarved`, a
		source OpenAL stopped for want of data while playing is started again; a seek passes false, as it starts the source
		itself (or with the rest of `AudioSource.playTogether`), and a source started here would play before them and restart
		when they start.

		The queue changes in two short steps under `stateMutex`, with the decoding between them outside it: processed buffers
		are taken off the queue first (the oldest stream time still queued moves up with them), and the refilled ones go back
		on with their start times at the end. A source's time reads the same before, between and after.
	**/
	private function refillBuffersLocked(buffers:Array<ALBuffer>, restartStarved:Bool):Void
	{
		if (!stream || handle == null)
		{
			return;
		}

		if (buffers == null)
		{
			lockState();
			var buffersProcessed:Int = AL.__getSourceInt(handle, AL.BUFFERS_PROCESSED);

			if (buffersProcessed > 0)
			{
				buffers = AL.sourceUnqueueBuffers(handle, buffersProcessed);
				var unqueued = (buffers != null) ? buffers.length : buffersProcessed;
				queuedBufferCount -= unqueued;
				consumeProcessedStreamLoopCounts(unqueued);

				if (queuedBufferCount < 0)
				{
					queuedBufferCount = 0;
				}
			}

			unlockState();

			if (waitingBuffers.length > 0)
			{
				buffers = (buffers != null) ? waitingBuffers.concat(buffers) : waitingBuffers;
				waitingBuffers = [];
			}
		}

		if (buffers == null || buffers.length == 0)
		{
			return;
		}

		var useSDLSound = streamSDLSound;
		var hasKnownStreamLength = (dataLength > 0);
		var vorbisFile = null;
		var position = 0;

		if (!useSDLSound)
		{
			#if lime_vorbis
			vorbisFile = vorbisStream;
			#end
		}

		position = getStreamBytePosition(useSDLSound, vorbisFile);

		var numBuffers = 0;
		var bytesRead = 0;
		var exhausted = false;
		// A loop started before the buffer it goes in was read: counted on the buffer that ended the pass, or, when
		// that was queued by an earlier refill, on the next one (#2533)
		var pendingLoopCount = 0;
		var waiting = false;

		// The buffers are filled in order, so those queued are the ones filled
		while (numBuffers < buffers.length)
		{
			var buffer = buffers[numBuffers];
			var bufferLoopCount = 0;

			// What hasn't arrived yet is waited for, and the source that runs out meanwhile is started again once
			// buffers are queued (restartStarved), rather than read up to its end, which would end the sound
			if (useSDLSound && sdlSoundDownloading && !hasDownloadAhead())
			{
				waiting = true;
				break;
			}

			if (hasKnownStreamLength && position >= dataLength)
			{
				if (resetStreamForLoop(useSDLSound))
				{
					if (numBuffers > 0) refillLoopCounts[numBuffers - 1]++;
					else pendingLoopCount++;

					if (!useSDLSound)
					{
						#if lime_vorbis
						vorbisFile = vorbisStream;
						#end
					}

					position = getStreamBytePosition(useSDLSound, vorbisFile);
				}
				else
				{
					exhausted = true;
					break;
				}
			}

			var requestLength = hasKnownStreamLength ? (dataLength - position) : STREAM_BUFFER_SIZE;

			if (requestLength > STREAM_BUFFER_SIZE)
			{
				requestLength = STREAM_BUFFER_SIZE;
			}

			requestLength = alignStreamRequestLength(requestLength);

			if (useSDLSound)
			{
				bytesRead = readSDLSoundBuffer(requestLength);
			}
			else
			{
				#if lime_vorbis
				bytesRead = readVorbisFileBuffer(vorbisFile, requestLength);
				#else
				bytesRead = 0;
				#end
			}

			if (bytesRead <= 0 || readArray == null)
			{
				if (resetStreamForLoop(useSDLSound))
				{
					// The pass ended on the last buffer read, which is where this loop is counted
					if (numBuffers > 0) refillLoopCounts[numBuffers - 1]++;
					else pendingLoopCount++;

					if (!useSDLSound)
					{
						#if lime_vorbis
						vorbisFile = vorbisStream;
						#end
					}

					position = getStreamBytePosition(useSDLSound, vorbisFile);
					continue;
				}
				else
				{
					exhausted = true;
					break;
				}
			}

			// Not queued yet, so OpenAL takes new data for it on any thread
			AL.bufferData(buffer, format, readArray, bytesRead, parent.buffer.sampleRate);
			#if lime_audio_test_hooks
			if (onTestQueue != null) onTestQueue(parent, readArray.buffer.sub(readArray.byteOffset, bytesRead), lastReadStartTime, testQueueEmptied);
			testQueueEmptied = false;
			#end
			position += bytesRead;
			refillStartTimes[numBuffers] = lastReadStartTime;
			numBuffers++;

			var stopAfterBuffer = false;
			bufferLoopCount += pendingLoopCount;
			pendingLoopCount = 0;

			if (bytesRead < requestLength || (hasKnownStreamLength && position >= dataLength))
			{
				if (resetStreamForLoop(useSDLSound))
				{
					bufferLoopCount++;

					if (!useSDLSound)
					{
						#if lime_vorbis
						vorbisFile = vorbisStream;
						#end
					}

					position = getStreamBytePosition(useSDLSound, vorbisFile);
				}
				else
				{
					exhausted = true;
					stopAfterBuffer = true;
				}
			}

			refillLoopCounts[numBuffers - 1] = bufferLoopCount;

			if (stopAfterBuffer)
			{
				break;
			}
		}

		if (waiting && numBuffers < buffers.length)
		{
			waitingBuffers = buffers.slice(numBuffers);
		}

		lockState();

		if (numBuffers > 0)
		{
			var buffersToQueue = (numBuffers == buffers.length) ? buffers : buffers.slice(0, numBuffers);
			AL.sourceQueueBuffers(handle, numBuffers, buffersToQueue);
			queuedBufferCount += numBuffers;

			for (i in 0...numBuffers)
			{
				queuedBufferLoopCounts.push(refillLoopCounts[i]);
				shiftBufferTimeBlocks(refillStartTimes[i]);
			}
		}

		if (exhausted)
		{
			streamExhausted = true;
		}

		// OpenAL can unexpectedly stop playback if the buffers run out
		// of data, which happens if the feeding falls behind (or, without
		// a feeding thread, the main thread freezes).
		// If AL is supposed to be playing but isn't, restart it here. A
		// stream that had nothing to queue when it played wasn't started,
		// and starts here once it has (#2750).
		if (restartStarved && playing && handle != null && queuedBufferCount > 0)
		{
			var state = AL.__getSourceInt(handle, AL.SOURCE_STATE);

			if (state == AL.STOPPED || state == AL.INITIAL)
			{
				AL.sourcePlay(handle);
				#if lime_audio_test_hooks if (onTestStart != null) onTestStart(parent, "starved"); #end
			}
		}

		unlockState();
	}

	public function stop():Void
	{
		lockAll();

		try
		{
			__stop();
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
	}

	private function __stop():Void
	{
		stopFeeding();

		if (playing && handle != null && handleGeneration == contextGeneration && AL.__getSourceInt(handle, AL.SOURCE_STATE) == AL.PLAYING)
		{
			AL.sourceStop(handle);
		}

		playing = false;
		activeSources.remove(this);

		if (streamTimer != null)
		{
			streamTimer.stop();
			streamTimer = null;
		}

		if (timer != null)
		{
			timer.stop();
			timer = null;
		}

		setCurrentTime(0);
	}

	// Event Handlers
	private function streamTimer_onRun():Void
	{
		lockAll();
		var finished = false;

		try
		{
			finished = streamTimer_check();
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();

		// Outside the locks, as completing runs the application's handlers
		if (finished) timer_onRun();
	}

	private function streamTimer_check():Bool
	{
		if (!playing || handle == null)
		{
			return false;
		}

		// The feeding thread refills the stream; this timer only completes it, unless feeding it failed
		#if (lime_threads && !html5 && !lime_audio_no_stream_thread)
		if (feedFailed) refillBuffersLocked(null, true);
		#else
		refillBuffersLocked(null, true);
		#end

		if (playing
			&& timer == null
			&& streamExhausted
			&& queuedBufferCount == 0
			&& handle != null
			&& AL.__getSourceInt(handle, AL.SOURCE_STATE) != AL.PLAYING)
		{
			if (length == null && parent.buffer.__srcSDLSoundDuration <= 0)
			{
				// Only the SDL_sound reader moves streamPosition: libvorbis says where it is itself (#2526)
				var end = streamPosition;
				#if lime_vorbis
				if (!streamSDLSound && vorbisStream != null) end = vorbisStream.timeTell();
				#end
				length = Std.int(end * 1000) - parent.offset;
				if (length < 0)
				{
					length = 0;
				}
			}

			return true;
		}

		return false;
	}

	private function timer_onRun():Void
	{
		completeOnceStopped(Timer.stamp());
	}

	// The completion timer keeps to the clock, which is ahead of what the output has played by its latency, so a
	// sound that OpenAL still plays to the end of its data is waited for, where stopping it cut off its last
	// milliseconds and completed it early (#838). A stream waits too, on this timer, which keeps the stream timer from
	// completing it meanwhile; a stream that loops has no completion timer. A source whose length ends before its data
	// does, as an audio sprite's, plays on past that length in OpenAL, so it is stopped on the clock as before, as is a
	// loop, and one that doesn't stop within a second, as one held on a lost output.
	private function completeOnceStopped(waitStart:Float):Void
	{
		if (loops <= 0
			&& handle != null
			&& playsToTheEndOfItsData()
			&& Timer.stamp() - waitStart < 1
			&& AL.__getSourceInt(handle, AL.SOURCE_STATE) == AL.PLAYING)
		{
			var remaining = Std.int((getLength() - getCurrentTime()) / getPitch());

			if (timer != null) timer.stop();
			timer = new Timer(remaining > 5 ? remaining : 5);
			timer.run = completeOnceStopped.bind(waitStart);
			return;
		}

		if (loops > 0)
		{
			playing = false;
			loops--;
			setCurrentTime(0);
			play();
			return;
		}
		else
		{
			stop();
		}

		completed = true;
		parent.onComplete.dispatch();
	}

	// Get & Set Methods
	public function getCurrentTime():Int
	{
		recoverStaleHandle();
		lockState();
		var time = __getCurrentTime();
		unlockState();
		return time;
	}

	private function __getCurrentTime():Int
	{
		if (completed)
		{
			return getLength();
		}
		else if (pendingTime >= 0)
		{
			return playing ? Std.int(Math.max(0, Math.min(pendingTime, getLength()))) : pendingTime;
		}
		else if (handle != null)
		{
			if (stream)
			{
				// A stream whose last buffer OpenAL has played stops with its offset back at 0, a moment before the refill
				// timer marks it completed; it has played to the end. So has one played where nothing was left to queue,
				// which isn't started, and which MojoAL leaves in AL.INITIAL, as it doesn't stop a source never played
				if (playing && streamExhausted)
				{
					var state = AL.__getSourceInt(handle, AL.SOURCE_STATE);
					if (state == AL.STOPPED || (state == AL.INITIAL && queuedBufferCount == 0)) return getLength();
				}

				// The blocks hold the start times of the last buffers read, the newest last; the source plays the oldest
				// one still queued, which is no longer the first block once the stream has run out and the queue shrinks
				var head = STREAM_NUM_BUFFERS - queuedBufferCount;
				if (head < 0) head = 0;
				if (head >= STREAM_NUM_BUFFERS) head = STREAM_NUM_BUFFERS - 1;
				var time = (Std.int(bufferTimeBlocks[head] * 1000) + Std.int(AL.getSourcef(handle, AL.SEC_OFFSET) * 1000)) - parent.offset;
				if (time < 0) return 0;
				return time;
			}
			else
			{
				// A source OpenAL has stopped by reaching its end rewinds its offset to 0, a moment before the timer
				// marks it completed; it has played to the end
				if (playing && AL.__getSourceInt(handle, AL.SOURCE_STATE) == AL.STOPPED) return getLength();

				// In frames, which every OpenAL counts alike, where MojoAL counts byte offsets in the 32-bit floats it
				// mixes in rather than the sound's own format, so a 16-bit sound read as twice as far as it was (#2756).
				// Not AL.SEC_OFFSET, which MojoAL gives in whole seconds
				var frames = AL.__getSourceInt(handle, AL.SAMPLE_OFFSET);
				var time = Std.int(frames * 1000.0 / parent.buffer.sampleRate) - parent.offset;

				if (time < 0) return 0;
				return time;
			}
		}

		return 0;
	}

	public function setCurrentTime(value:Int):Int
	{
		recoverStaleHandle();
		lockAll();

		try
		{
			value = __setCurrentTime(value);
		}
		catch (e:Dynamic)
		{
			unlockAll();
			throw e;
		}

		unlockAll();
		return value;
	}

	private function __setCurrentTime(value:Int):Int
	{
		// `setCurrentTime()` has side effects and is never safe to skip.
		/* if (value == getCurrentTime())
			{
				return value;
		}*/

		resumable = false;
		completed = false;

		if (handle != null)
		{
			if (playing && isAtEnd(value))
			{
				// OpenAL takes no offset at the end of its data, and would play the sound from its beginning, so the source
				// is left stopped until it completes, or plays its next loop
				AL.sourceStop(handle);
				if (stream) clearQueuedBuffers();
				pendingTime = value < 0 ? 0 : value;
				startCompletionTimer(0);
				return value;
			}
			else if (stream && !playing)
			{
				// A stream that isn't playing is sought and filled when it plays, so
				// stopping or disposing one doesn't decode buffers that are thrown away
				AL.sourceStop(handle);
				clearQueuedBuffers();
				pendingTime = value < 0 ? 0 : value;
			}
			else if (stream)
			{
				pendingTime = -1;
				AL.sourceStop(handle);
				var streamTime = value + parent.offset;

				if (streamSDLSound)
				{
					if (!resetSDLSoundStream(streamTime))
					{
						value = 0;
						streamTime = parent.offset;
						resetSDLSoundStream(streamTime);
					}
				}
				else
				{
					if (!resetVorbisStream(streamTime))
					{
						value = 0;
						streamTime = parent.offset;
						resetVorbisStream(streamTime);
					}
				}

				clearQueuedBuffers();

				for (i in 0...STREAM_NUM_BUFFERS)
				{
					bufferTimeBlocks[i] = 0;
				}

				refillBuffersLocked(buffers, false);

				// A stream with nothing it can decode yet, as a download whose data hasn't arrived, is started by the
				// refill that queues some, and can't join AudioSource.playTogether's start: MojoAL keeps a source
				// started with nothing queued playing nothing, where OpenAL Soft stops it (#2750)
				if (playing && queuedBufferCount > 0)
				{
					startSource();
				}
			}
			else if (parent.buffer != null)
			{
				AL.sourceRewind(handle);

				var secondOffset = (value + parent.offset) / 1000;
				var totalSeconds = samples / parent.buffer.sampleRate;

				if (secondOffset < 0) secondOffset = 0;
				if (secondOffset > totalSeconds) secondOffset = totalSeconds;

				// In frames, as the time is read (#2756)
				AL.sourcei(handle, AL.SAMPLE_OFFSET, Std.int(secondOffset * parent.buffer.sampleRate));
				pendingTime = playing ? -1 : Std.int(secondOffset * 1000) - parent.offset;
				if (playing) startSource();
			}
		}

		if (playing)
		{
			scheduleCompletion(value);
		}

		return value;
	}

	// Times the end of a playing source from value, its current time
	private function scheduleCompletion(value:Int):Void
	{
		completed = false;
		startCompletionTimer(Std.int((getLength() - value) / getPitch()));
	}

	// Whether a time is at or past the end of the source: the length set, or the end of the sound's data, where a
	// stream's is known
	private function isAtEnd(time:Int):Bool
	{
		if (length != null && time >= length)
		{
			return true;
		}

		return (!stream || samples > 0) && parent.buffer != null && time >= getDataLength();
	}

	public function getGain():Float
	{
		recoverStaleHandle();

		if (handle != null)
		{
			return AL.getSourcef(handle, AL.GAIN);
		}
		else
		{
			return 1;
		}
	}

	public function setGain(value:Float):Float
	{
		recoverStaleHandle();
		gain = value;

		if (handle != null)
		{
			AL.sourcef(handle, AL.GAIN, value);
		}

		return value;
	}

	public function getLength():Int
	{
		if (length != null)
		{
			return length;
		}

		return getDataLength();
	}

	// The time from the offset to the end of the sound's data, or 0 or less where a stream's isn't known
	private function getDataLength():Int
	{
		if (stream && streamSDLSound && parent.buffer.__srcSDLSoundDuration > 0)
		{
			return parent.buffer.__srcSDLSoundDuration - parent.offset;
		}

		return Std.int(samples / parent.buffer.sampleRate * 1000) - parent.offset;
	}

	// Whether the source ends where its data does, so OpenAL stops it, rather than at a length set shorter, where it
	// plays on in OpenAL. A length on a stream whose end isn't known is taken as shorter
	private function playsToTheEndOfItsData():Bool
	{
		if (length == null)
		{
			return true;
		}

		var end = getDataLength();
		return end > 0 && length >= end;
	}

	public function setLength(value:Int):Int
	{
		lockAll();

		if (playing && length != value)
		{
			length = value;

			if (pendingTime >= 0)
			{
				// Sought past the length it had, it may not be past this one
				__setCurrentTime(pendingTime);
			}
			else
			{
				startCompletionTimer(Std.int((value - __getCurrentTime()) / getPitch()));
			}
		}

		length = value;
		unlockAll();
		return value;
	}

	// Times the end of a playing source from now. One with no time left, as one given a length it has already played
	// past, completes on the next update: without a timer, OpenAL played it on to the end of its data, and a sound
	// that isn't streamed never completed (#2762)
	private function startCompletionTimer(timeRemaining:Int):Void
	{
		if (timer != null)
		{
			timer.stop();
		}

		// A stream that loops inline counts its loops as it queues them, and completes when it runs out, as does one
		// whose end isn't known. One sought past its end has nothing queued to run out
		if (pendingTime < 0 && (shouldLoopStreamInline() || (stream && getLength() <= 0)))
		{
			timer = null;
		}
		else
		{
			timer = new Timer(timeRemaining > 0 ? timeRemaining : 0);
			timer.run = timer_onRun;
		}
	}

	public function getLoops():Int
	{
		return loops;
	}

	public function setLoops(value:Int):Int
	{
		lockAll();
		loops = value;

		if (playing && timer != null && pendingTime < 0 && shouldLoopStreamInline())
		{
			timer.stop();
			timer = null;
		}

		unlockAll();
		return value;
	}

	public function getPitch():Float
	{
		recoverStaleHandle();

		if (handle != null)
		{
			return AL.getSourcef(handle, AL.PITCH);
		}
		else
		{
			return 1;
		}
	}

	public function setPitch(value:Float):Float
	{
		lockAll();
		recoverStaleHandle();
		pitch = value;

		if (playing && value != getPitch())
		{
			startCompletionTimer(Std.int((getLength() - __getCurrentTime()) / value));
		}

		if (handle != null)
		{
			AL.sourcef(handle, AL.PITCH, value);
		}

		unlockAll();
		return value;
	}

	public function getPosition():Vector4
	{
		// Only setPosition places the source, so its position is the one kept here
		return position;
	}

	public function setPosition(value:Vector4):Vector4
	{
		recoverStaleHandle();
		position.x = value.x;
		position.y = value.y;
		position.z = value.z;
		position.w = value.w;

		if (handle != null)
		{
			AL.source3f(handle, AL.POSITION, position.x, position.y, position.z);
		}

		return position;
	}
}
