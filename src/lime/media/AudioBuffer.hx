package lime.media;

import haxe.io.Bytes;
import haxe.io.Path;
import lime._internal.backend.native.NativeCFFI;
import lime._internal.format.Base64;
import lime.app.Future;
import lime.app.Promise;
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.media.vorbis.VorbisFile;
import lime.net.HTTPRequest;
import lime.utils.Log;
import lime.utils.UInt8Array;
#if lime_howlerjs
import lime.media.howlerjs.Howl;
#end
#if (js && html5)
import js.html.Audio;
#elseif flash
import flash.media.Sound;
import flash.net.URLRequest;
#end

/**
	The `AudioBuffer` class represents a buffer of audio data that can be played back using an `AudioSource`.
	It supports a variety of audio formats and platforms, providing a consistent API for loading and managing audio data.

	Depending on the platform, the audio backend may differ, but the class provides a unified interface for accessing
	audio data, whether it's stored in memory, loaded from a file, or streamed.

	@see lime.media.AudioSource
**/
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.utils.Assets)
#if hl
@:keep
#end
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class AudioBuffer
{
	/**
		The number of bits per sample in the audio data.
	**/
	public var bitsPerSample:Int;

	/**
		The number of audio channels (e.g., 1 for mono, 2 for stereo).
	**/
	public var channels:Int;

	/**
		The raw audio data stored as a `UInt8Array`.
	**/
	public var data:UInt8Array;

	/**
		The length of the sound in milliseconds, with its fraction where it is
		known that exactly, for decoded samples and streams alike.

		It is `0` while the length can't be known: on HTML5 and Flash until the
		sound has loaded, and for a stream whose decoder can't tell its length,
		as one that can't seek. SDL_sound gives a stream's length in whole
		milliseconds.
	**/
	public var duration(get, never):Float;

	/**
		The sample rate of the audio data, in Hz.
	**/
	public var sampleRate:Int;

	/**
		The source of the audio data. This can be an `Audio`, `Sound`, `Howl`, or other platform-specific object.
	**/
	public var src(get, set):Dynamic;

	@:noCompletion private var __srcAudio:#if (js && html5) Audio #else Dynamic #end;
	@:noCompletion private var __srcBuffer:#if lime_cffi ALBuffer #else Dynamic #end;
	@:noCompletion private var __srcBufferContext:Int;
	@:noCompletion private var __srcCustom:Dynamic;
	@:noCompletion private var __srcHowl:#if lime_howlerjs Howl #else Dynamic #end;
	@:noCompletion private var __isDisposed:Bool;
	@:noCompletion private var __srcSound:#if flash Sound #else Dynamic #end;
	@:noCompletion private var __srcSDLSoundBytes:#if lime_sdl_sound Bytes #else Dynamic #end;
	@:noCompletion private var __srcSDLSoundCanSeek:Bool;
	@:noCompletion private var __srcSDLSoundDuration:Int;
	@:noCompletion private var __srcSDLSoundPath:String;
	@:noCompletion private var __srcVorbisBytes:#if lime_vorbis Bytes #else Dynamic #end;
	@:noCompletion private var __srcVorbisPath:String;
	@:noCompletion private var __srcVorbisFile:#if lime_vorbis VorbisFile #else Dynamic #end;
	// A Vorbis stream's length in milliseconds, kept as its file is closed once the buffer is made. HashLink gives
	// native code this object as a struct, so a field is added last here, in AudioBuffer.h and in _TAUDIOBUFFER.
	@:noCompletion private var __srcVorbisDuration:Float = 0;
	// A URL streaming as it downloads, until all of it has arrived and it streams __srcSDLSoundBytes. Last for the same
	// reason as __srcVorbisDuration.
	@:noCompletion private var __srcSDLSoundDownload:Dynamic;
	// The readers of the streamed buffers readSamples read last. HashLink passes AudioBuffer's fields
	// to native code, so a reader is kept here rather than in fields of its own.
	@:noCompletion private static var __readers:Array<AudioBufferReader> = [];
	// Haxe 3 can't parse "target.threaded" inside parentheses.
	#if (lime_cffi && !macro)
	#if target.threaded
	// readSamples may run on several threads at once. A reader is taken out of the list while it
	// reads, so no other read can use it or close it.
	@:noCompletion private static var __readersMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end
	#end

	#if commonjs
	private static function __init__()
	{
		var p = untyped AudioBuffer.prototype;
		untyped Object.defineProperties(p,
			{
				"src": {get: p.get_src, set: p.set_src}
			});
	}
	#end

	/**
		Creates a new, empty `AudioBuffer` instance.
	**/
	public function new() {}

	/**
		Disposes of the resources used by this `AudioBuffer`, such as unloading any associated audio data.
	**/
	public function dispose():Void
	{
		__isDisposed = true;

		// Where HTTPRequest is native: not on Emscripten, or in the docs build
		#if (lime_cffi && !macro && lime_sdl_sound && !emscripten && !doc_gen)
		if (__srcSDLSoundDownload != null)
		{
			(__srcSDLSoundDownload : lime._internal.backend.native.NativeAudioDownload).cancel();
			__srcSDLSoundDownload = null;
		}
		#end

		#if (js && html5 && lime_howlerjs)
		if (__srcHowl != null) __srcHowl.unload();
		#end

		__closeReader();
		__srcSDLSoundBytes = null;
		__srcSDLSoundCanSeek = false;
		__srcSDLSoundDuration = 0;
		__srcSDLSoundPath = null;
		__srcVorbisBytes = null;
		__srcVorbisDuration = 0;
		__srcVorbisPath = null;

		#if (lime_cffi && !macro)
		// Free the samples: the decoded data, and the OpenAL buffer made from it on the first play (OpenAL keeps its own
		// copy). Otherwise anything still holding the buffer keeps the whole sound in memory. OpenAL refuses to delete a
		// buffer a source still plays, which leaves it to that source.
		#if lime_openal
		if (__srcBuffer != null)
		{
			if (__srcBufferContext == AudioManager.__contextGeneration)
			{
				AL.deleteBuffer(__srcBuffer);
				AL.getError();
			}
			__srcBuffer = null;
		}
		#end
		data = null;
		#end
	}

	/**
		Creates an `AudioBuffer` from a Base64-encoded string.

		@param base64String The Base64-encoded audio data.
		@return An `AudioBuffer` instance with the decoded audio data.
	**/
	public static function fromBase64(base64String:String):AudioBuffer
	{
		if (base64String == null) return null;

		#if (js && html5 && lime_howlerjs)
		// if base64String doesn't contain codec data, add it.
		if (base64String.indexOf(",") == -1)
		{
			base64String = "data:" + __getCodec(Base64.decode(base64String)) + ";base64," + base64String;
		}

		var audioBuffer = new AudioBuffer();

		#if force_html5_audio
		audioBuffer.src = new Howl({src: [base64String], html5: true, preload: true});
		#else
		audioBuffer.src = new Howl({src: [base64String], preload: true});
		#end

		return audioBuffer;
		#elseif (lime_cffi && !macro)
		#if !cs
		// if base64String contains codec data, strip it then decode it.
		var base64StringSplit = base64String.split(",");
		var base64StringNoEncoding = base64StringSplit[base64StringSplit.length - 1];
		var bytes:Bytes = Base64.decode(base64StringNoEncoding);
		var audioBuffer = new AudioBuffer();
		audioBuffer.data = new UInt8Array(Bytes.alloc(0));

		return NativeCFFI.lime_audio_load_bytes(bytes, audioBuffer);
		#else
		// if base64String contains codec data, strip it then decode it.
		var base64StringSplit = base64String.split(",");
		var base64StringNoEncoding = base64StringSplit[base64StringSplit.length - 1];
		var bytes:Bytes = Base64.decode(base64StringNoEncoding);
		var data:Dynamic = NativeCFFI.lime_audio_load_bytes(bytes, null);

		if (data != null)
		{
			var audioBuffer = new AudioBuffer();
			audioBuffer.bitsPerSample = data.bitsPerSample;
			audioBuffer.channels = data.channels;
			audioBuffer.data = new UInt8Array(@:privateAccess new Bytes(data.data.length, data.data.b));
			audioBuffer.sampleRate = data.sampleRate;
			return audioBuffer;
		}
		#end
		#end

		return null;
	}

	/**
		Creates an `AudioBuffer` from a `Bytes` object.

		@param bytes The `Bytes` object containing the audio data.
		@return An `AudioBuffer` instance with the decoded audio data.
	**/
	public static function fromBytes(bytes:Bytes):AudioBuffer
	{
		if (bytes == null) return null;

		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();

		#if force_html5_audio
		// An audio element may read its source again, as it seeks or loops, so it keeps a data URI
		audioBuffer.src = new Howl({src: ["data:" + __getCodec(bytes) + ";base64," + Base64.encode(bytes)], html5: true, preload: true});
		#else
		// Web Audio reads the bytes once from a Blob, rather than from a Base64 data URI that Howler
		// decodes a character at a time and keeps as the key of the decoded sound. Howler can't tell the
		// format from a blob: URL, so it's given.
		var codec = __getCodec(bytes);
		var url:String = null;
		if (codec != null)
		{
			try
			{
				url = js.html.URL.createObjectURL(new js.html.Blob([
					untyped #if haxe4 js.Syntax.code #else __js__ #end ("new Uint8Array({0}, 0, {1})", bytes.getData(), bytes.length)], {type: codec}));
			}
			catch (e:Dynamic) {}
		}

		if (url != null)
		{
			var howl = new Howl({src: [url], format: [codec.substr(codec.indexOf("/") + 1)], preload: true});
			// Where Web Audio is missing, Howler plays through an audio element, which may read it again
			howl.once("load", function() if (lime.media.howlerjs.Howler.usingWebAudio) js.html.URL.revokeObjectURL(url));
			howl.once("loaderror", function() js.html.URL.revokeObjectURL(url));
			audioBuffer.src = howl;
		}
		else
		{
			audioBuffer.src = new Howl({src: ["data:" + codec + ";base64," + Base64.encode(bytes)], preload: true});
		}
		#end

		return audioBuffer;
		#elseif (lime_cffi && !macro)
		#if !cs
		var audioBuffer = new AudioBuffer();
		audioBuffer.data = new UInt8Array(Bytes.alloc(0));

		return NativeCFFI.lime_audio_load_bytes(bytes, audioBuffer);
		#else
		var data:Dynamic = NativeCFFI.lime_audio_load_bytes(bytes, null);

		if (data != null)
		{
			var audioBuffer = new AudioBuffer();
			audioBuffer.bitsPerSample = data.bitsPerSample;
			audioBuffer.channels = data.channels;
			audioBuffer.data = new UInt8Array(@:privateAccess new Bytes(data.data.length, data.data.b));
			audioBuffer.sampleRate = data.sampleRate;
			return audioBuffer;
		}
		#end
		#end

		return null;
	}

	/**
		Creates a streamed `AudioBuffer` from a `Bytes` object.

		@param bytes The `Bytes` object containing the compressed audio data.
		@return An `AudioBuffer` configured for streamed playback when supported.
	**/
	public static function fromBytesStream(bytes:Bytes):AudioBuffer
	{
		if (bytes == null) return null;

		#if (lime_cffi && !macro && lime_sdl_sound)
		var streamInfo = NativeCFFI.lime_sdl_sound_get_info_from_bytes(bytes);

		if (streamInfo != null)
		{
			return __fromSDLSoundInfo(streamInfo, bytes, null);
		}
		#end

		#if lime_vorbis
		var vorbisFile = VorbisFile.fromBytes(bytes);

		if (vorbisFile != null)
		{
			return __fromVorbisSource(vorbisFile, bytes, null);
		}
		#end

		return fromBytes(bytes);
	}

	/**
		Creates an `AudioBuffer` from a file.

		@param path The file path to the audio data.
		@return An `AudioBuffer` instance with the audio data loaded from the file.
	**/
	public static function fromFile(path:String):AudioBuffer
	{
		if (path == null) return null;

		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();

		#if force_html5_audio
		audioBuffer.__srcHowl = new Howl({src: [path], html5: true, preload: false});
		#else
		audioBuffer.__srcHowl = new Howl({src: [path], preload: false});
		#end

		return audioBuffer;
		#elseif flash
		switch (Path.extension(path))
		{
			case "ogg", "wav":
				return null;
			default:
		}

		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcSound = new Sound(new URLRequest(path));
		return audioBuffer;
		#elseif (lime_cffi && !macro)
		#if !cs
		var audioBuffer = new AudioBuffer();
		audioBuffer.data = new UInt8Array(Bytes.alloc(0));

		return NativeCFFI.lime_audio_load_file(path, audioBuffer);
		#else
		var data:Dynamic = NativeCFFI.lime_audio_load_file(path, null);

		if (data != null)
		{
			var audioBuffer = new AudioBuffer();
			audioBuffer.bitsPerSample = data.bitsPerSample;
			audioBuffer.channels = data.channels;
			audioBuffer.data = new UInt8Array(@:privateAccess new Bytes(data.data.length, data.data.b));
			audioBuffer.sampleRate = data.sampleRate;
			return audioBuffer;
		}

		return null;
		#end
		#else
		return null;
		#end
	}

	/**
		Creates a streamed `AudioBuffer` from a file.

		Native targets decode a streamed sound as it plays, rather than all of it
		first. On HTML5, it plays through an audio element, which starts as soon
		as enough of the file has downloaded and holds no decoded samples, but has
		no stereo position, loops with a short gap, and starts in turn with
		`AudioSource.playTogether()` rather than on one sample.

		@param path The file path to the audio data.
		@return An `AudioBuffer` configured for streamed playback when supported.
	**/
	public static function fromFileStream(path:String):AudioBuffer
	{
		if (path == null) return null;

		#if (js && html5 && lime_howlerjs)
		return __fromStreamPaths([path]);
		#end

		#if (lime_cffi && !macro && lime_sdl_sound)
		var streamInfo = NativeCFFI.lime_sdl_sound_get_info_from_file(path);

		if (streamInfo != null)
		{
			return __fromSDLSoundInfo(streamInfo, null, path);
		}
		#end

		#if lime_vorbis
		var vorbisFile = VorbisFile.fromFile(path);

		if (vorbisFile != null)
		{
			return __fromVorbisSource(vorbisFile, null, path);
		}
		#end

		return fromFile(path);
	}

	/**
		Creates an `AudioBuffer` from an array of file paths.

		@param paths An array of file paths to search for audio data.
		@return An `AudioBuffer` instance with the audio data loaded from the first valid file found.
	**/
	public static function fromFiles(paths:Array<String>):AudioBuffer
	{
		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();

		#if force_html5_audio
		audioBuffer.__srcHowl = new Howl({src: paths, html5: true, preload: false});
		#else
		audioBuffer.__srcHowl = new Howl({src: paths, preload: false});
		#end

		return audioBuffer;
		#else
		var buffer = null;

		for (path in paths)
		{
			buffer = AudioBuffer.fromFile(path);
			if (buffer != null) break;
		}

		return buffer;
		#end
	}

	/**
		Creates a streamed `AudioBuffer` from an array of file paths. On HTML5, it
		plays through an audio element, as `fromFileStream()` says.

		@param paths An array of file paths to search for audio data.
		@return An `AudioBuffer` configured for streamed playback when supported.
	**/
	public static function fromFilesStream(paths:Array<String>):AudioBuffer
	{
		#if (js && html5 && lime_howlerjs)
		return paths != null && paths.length > 0 ? __fromStreamPaths(paths) : null;
		#end

		var buffer = null;

		for (path in paths)
		{
			buffer = AudioBuffer.fromFileStream(path);
			if (buffer != null) break;
		}

		return buffer;
	}

	/**
		Creates an `AudioBuffer` from a `VorbisFile`.

		@param vorbisFile The `VorbisFile` object containing the audio data.
		@return An `AudioBuffer` instance with the decoded audio data.
	**/
	#if lime_vorbis
	public static function fromVorbisFile(vorbisFile:VorbisFile):AudioBuffer
	{
		if (vorbisFile == null) return null;

		var info = vorbisFile.info();

		var audioBuffer = new AudioBuffer();
		audioBuffer.channels = info.channels;
		audioBuffer.sampleRate = info.rate;
		audioBuffer.bitsPerSample = 16;
		audioBuffer.__srcVorbisFile = vorbisFile;

		return audioBuffer;
	}
	#else
	public static function fromVorbisFile(vorbisFile:Dynamic):AudioBuffer
	{
		return null;
	}
	#end

	/**
		Asynchronously loads an `AudioBuffer` from a file.

		@param path The file path to the audio data.
		@return A `Future` that resolves to the loaded `AudioBuffer`.
	**/
	public static function loadFromFile(path:String):Future<AudioBuffer>
	{
		#if (flash || (js && html5))
		var promise = new Promise<AudioBuffer>();

		var audioBuffer = AudioBuffer.fromFile(path);

		if (audioBuffer != null)
		{
			#if flash
			audioBuffer.__srcSound.addEventListener(flash.events.Event.COMPLETE, function(event)
			{
				promise.complete(audioBuffer);
			});

			audioBuffer.__srcSound.addEventListener(flash.events.ProgressEvent.PROGRESS, function(event)
			{
				promise.progress(Std.int(event.bytesLoaded), Std.int(event.bytesTotal));
			});

			audioBuffer.__srcSound.addEventListener(flash.events.IOErrorEvent.IO_ERROR, promise.error);
			#elseif (js && html5 && lime_howlerjs)
			if (audioBuffer != null)
			{
				audioBuffer.__srcHowl.on("load", function()
				{
					promise.complete(audioBuffer);
				});

				audioBuffer.__srcHowl.on("loaderror", function(id, msg)
				{
					promise.error(msg);
				});

				audioBuffer.__srcHowl.load();
			}
			#else
			promise.complete(audioBuffer);
			#end
		}
		else
		{
			promise.error(null);
		}

		return promise.future;
		#else
		// TODO: Streaming

		// The bytes are decoded on a worker: a request for an AudioBuffer would decode them as it
		// completes, on the main thread
		var request = new HTTPRequest<Bytes>();
		return request.load(path).then(__decodeOnWorker);
		#end
	}

	#if (!flash && !(js && html5))
	// Decodes bytes on a worker where threads are available, as decoding a long sound takes a while
	@:noCompletion private static function __decodeOnWorker(bytes:Bytes):Future<AudioBuffer>
	{
		if (bytes == null) return cast Future.withError("");

		return Future.__decode(fromBytes.bind(bytes)).then(function(buffer)
		{
			return buffer != null ? Future.withValue(buffer) : cast Future.withError("");
		});
	}
	#end

	/**
		Asynchronously loads a streamed `AudioBuffer` from a file or URL.

		On native targets with SDL_sound, a URL's sound is given once enough of
		it has arrived to open, and sources play it while the rest downloads,
		waiting for more where they catch up with the download. Until all of it
		has arrived, its `duration` is 0 and sources seek no further than they
		have reached; once it has, both are as for a sound streamed from bytes.
		Disposing the buffer stops the download. Without SDL_sound, a URL is
		downloaded whole first. A local file starts at once. On HTML5, the sound
		plays through an audio element, which can start before the file has
		finished downloading, as `fromFileStream()` says.

		@param path The file path or URL to the audio data.
		@return A `Future` that resolves to the loaded `AudioBuffer`.
	**/
	public static function loadFromFileStream(path:String):Future<AudioBuffer>
	{
		#if (js && html5 && lime_howlerjs)
		return __loadHowl(fromFileStream(path));
		#elseif (flash || (js && html5))
		return loadFromFile(path);
		#else
		if (path == null)
		{
			return cast Future.withError("");
		}

		if (__isRemotePath(path))
		{
			#if (lime_cffi && !macro && lime_sdl_sound && !emscripten && !doc_gen)
			// Played as it downloads, from once enough has arrived
			return lime._internal.backend.native.NativeAudioDownload.load(path);
			#else
			var promise = new Promise<AudioBuffer>();
			var request = new HTTPRequest<Bytes>();

			request.load(path).onProgress(promise.progress).onComplete(function(bytes)
			{
				var buffer = fromBytesStream(bytes);

				if (buffer != null)
				{
					promise.complete(buffer);
				}
				else
				{
					promise.error("");
				}
			}).onError(promise.error);

			return promise.future;
			#end
		}

		var audioBuffer = fromFileStream(path);

		if (audioBuffer != null)
		{
			return Future.withValue(audioBuffer);
		}

		return cast Future.withError("");
		#end
	}

	/**
		Asynchronously loads an `AudioBuffer` from multiple files.

		@param paths An array of file paths to search for audio data.
		@return A `Future` that resolves to the loaded `AudioBuffer`.
	**/
	public static function loadFromFiles(paths:Array<String>):Future<AudioBuffer>
	{
		#if (js && html5 && lime_howlerjs)
		var promise = new Promise<AudioBuffer>();

		var audioBuffer = AudioBuffer.fromFiles(paths);

		if (audioBuffer != null)
		{
			audioBuffer.__srcHowl.on("load", function()
			{
				promise.complete(audioBuffer);
			});

			audioBuffer.__srcHowl.on("loaderror", function()
			{
				promise.error(null);
			});

			audioBuffer.__srcHowl.load();
		}
		else
		{
			promise.error(null);
		}

		return promise.future;
		#else
		return Future.__decode(fromFiles.bind(paths));
		#end
	}

	/**
		Asynchronously loads a streamed `AudioBuffer` from multiple files or URLs.

		@param paths An array of file paths or URLs to search for audio data.
		@return A `Future` that resolves to the loaded `AudioBuffer`.
	**/
	public static function loadFromFilesStream(paths:Array<String>):Future<AudioBuffer>
	{
		#if (js && html5 && lime_howlerjs)
		return __loadHowl(fromFilesStream(paths));
		#else
		var promise = new Promise<AudioBuffer>();
		__loadFromFilesStream(paths, promise, 0);
		return promise.future;
		#end
	}

	#if (js && html5 && lime_howlerjs)
	// An audio element plays the file as it downloads, where Web Audio would download and decode all of it first
	@:noCompletion private static function __fromStreamPaths(paths:Array<String>):AudioBuffer
	{
		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcHowl = new Howl({src: paths, html5: true, preload: false});
		return audioBuffer;
	}

	// Completes once the sound can play: for an audio element, once enough of it has downloaded
	@:noCompletion private static function __loadHowl(audioBuffer:AudioBuffer):Future<AudioBuffer>
	{
		var promise = new Promise<AudioBuffer>();

		if (audioBuffer == null)
		{
			promise.error(null);
			return promise.future;
		}

		audioBuffer.__srcHowl.once("load", function()
		{
			promise.complete(audioBuffer);
		});

		audioBuffer.__srcHowl.once("loaderror", function(id, message)
		{
			promise.error(message);
		});

		audioBuffer.__srcHowl.load();
		return promise.future;
	}
	#end

	private static function __getCodec(bytes:Bytes):String
	{
		var signature:String = null;
		try
		{
			signature = bytes.getString(0, 4);
		}
		catch (e:Dynamic)
		{
			// if the bytes don't represent a valid UTF-8 string, getString()
			// may throw an exception. in that case, we expect to end up in
			// the default switch case below where it tries to detect MP3.
		}

		switch (signature)
		{
			case "OggS":
				return "audio/ogg";
			case "fLaC":
				return "audio/flac";
			case "RIFF" if (bytes.getString(8, 4) == "WAVE"):
				return "audio/wav";
			default:
				switch ([bytes.get(0), bytes.get(1), bytes.get(2)])
				{
					case [73, 68, 51] | [255, 251, _] | [255, 250, _] | [255, 243, _]: return "audio/mp3";
					default:
				}
		}

		Log.error("Unsupported sound format");
		return null;
	}

	/**
		Copies up to `count` sample frames, starting at frame `position`, into
		`output` at `outputOffset`, laid out as `data` is: `channels`
		interleaved samples of `bitsPerSample` each, signed 16-bit little-endian
		or unsigned 8-bit.

		This reads decoded buffers, and on native targets streamed ones from
		`fromFileStream`, `fromBytesStream` and the like, which are decoded
		again from `position`, apart from any source playing them. Reading on
		from where the last read ended does not seek. A streamed buffer made
		with `fromVorbisFile` reads that `VorbisFile` and puts back its
		position, so read it on the thread that uses that `VorbisFile`, if
		any. Sources playing the buffer decode it with their own.

		@return	The number of frames copied, fewer near the end, and `0` where
		nothing can be read
	**/
	public function readSamples(position:Int, count:Int, output:Bytes, outputOffset:Int = 0):Int
	{
		// Neko leaves the format null on a buffer that was never filled
		var channels:Null<Int> = this.channels;
		var bitsPerSample:Null<Int> = this.bitsPerSample;
		if (channels == null || bitsPerSample == null) return 0;

		var frameSize = Std.int(channels * bitsPerSample / 8);

		if (__isDisposed || output == null || position < 0 || count <= 0 || frameSize <= 0 || outputOffset < 0) return 0;

		var room = Std.int((output.length - outputOffset) / frameSize);
		if (count > room) count = room;
		if (count <= 0) return 0;

		if (data != null)
		{
			var frames = Std.int(data.byteLength / frameSize);
			if (position >= frames) return 0;
			if (count > frames - position) count = frames - position;

			// On Node.js too, where the array's buffer isn't Bytes either
			#if (js && !doc_gen)
			for (i in 0...count * frameSize)
			{
				output.set(outputOffset + i, data[position * frameSize + i]);
			}
			#else
			output.blit(outputOffset, data.buffer, data.byteOffset + position * frameSize, count * frameSize);
			#end
			return count;
		}

		#if (!macro && lime_cffi)
		#if lime_sdl_sound
		if (__srcSDLSoundBytes != null || __srcSDLSoundPath != null)
		{
			var reader = __getReader();
			var read = __readSDLSoundSamples(reader, position, count, output, outputOffset, frameSize);
			__putReader(reader);
			return read;
		}
		#end

		#if lime_vorbis
		if (__srcVorbisBytes != null || __srcVorbisPath != null || __srcVorbisFile != null)
		{
			var reader = __getReader();
			var read = __readVorbisSamples(reader, position, count, output, outputOffset, frameSize);
			__putReader(reader);
			return read;
		}
		#end
		#end

		return 0;
	}

	@:noCompletion private function __closeReader():Void
	{
		// Reads on two threads at once can each have opened one, and one being read with is closed
		// as it is put back
		__lockReaders();
		var closed = [for (reader in __readers) if (reader.buffer == this) reader];

		for (reader in closed)
		{
			__readers.remove(reader);
		}

		__unlockReaders();

		for (reader in closed)
		{
			reader.close();
		}
	}

	@:noCompletion private static inline function __lockReaders():Void
	{
		#if (lime_cffi && !macro)
		#if target.threaded
		__readersMutex.acquire();
		#end
		#end
	}

	@:noCompletion private static inline function __unlockReaders():Void
	{
		#if (lime_cffi && !macro)
		#if target.threaded
		__readersMutex.release();
		#end
		#end
	}

	#if (!macro && lime_cffi)
	// Takes this buffer's reader out of the list, or makes one, to be put back by __putReader
	@:noCompletion private function __getReader():AudioBufferReader
	{
		__lockReaders();

		for (reader in __readers)
		{
			if (reader.buffer == this)
			{
				__readers.remove(reader);
				__unlockReaders();
				return reader;
			}
		}

		__unlockReaders();
		return new AudioBufferReader(this);
	}

	@:noCompletion private function __putReader(reader:AudioBufferReader):Void
	{
		var closed = null;
		__lockReaders();

		if (__isDisposed)
		{
			closed = reader;
		}
		else
		{
			// The one read last goes to the end, and the oldest is closed first
			if (__readers.length >= AudioBufferReader.MAX_OPEN) closed = __readers.shift();
			__readers.push(reader);
		}

		__unlockReaders();
		if (closed != null) closed.close();
	}

	#if lime_sdl_sound
	@:noCompletion private function __readSDLSoundSamples(reader:AudioBufferReader, position:Int, count:Int, output:Bytes, outputOffset:Int, frameSize:Int):Int
	{
		if (reader.sdlSound == null)
		{
			reader.sdlSound = (__srcSDLSoundBytes != null) ? NativeCFFI.lime_sdl_sound_stream_from_bytes(__srcSDLSoundBytes) : NativeCFFI.lime_sdl_sound_stream_from_file(__srcSDLSoundPath);
			if (reader.sdlSound == null) return 0;
			reader.position = 0;
			reader.pendingLength = 0;
		}

		// reader.position is the frame at the start of what was decoded and not taken yet
		var buffered = Std.int(reader.pendingLength / frameSize);

		if (position < reader.position || position > reader.position + buffered + 4096)
		{
			// SDL_sound seeks to a millisecond, at the frame it rounds down to, and the rest is decoded past
			// Divided first, as position * 1000 passes the largest Int at about 48 seconds (#2541)
			var ms = Math.floor(position / sampleRate * 1000);
			var frame = Math.floor(ms / 1000 * sampleRate);

			if (__srcSDLSoundCanSeek && frame <= position && NativeCFFI.lime_sdl_sound_stream_seek(reader.sdlSound, ms))
			{
				reader.position = frame;
				reader.pendingLength = 0;
			}
			else if (position < reader.position)
			{
				// A stream that cannot seek is decoded again from its start
				NativeCFFI.lime_sdl_sound_stream_clear(reader.sdlSound);
				reader.sdlSound = null;
				return __readSDLSoundSamples(reader, position, count, output, outputOffset, frameSize);
			}
		}

		var copied = 0;

		while (copied < count)
		{
			if (reader.pendingLength == 0)
			{
				// Decoded in pieces of a good size, as decoders may give nothing for a single frame
				if (!reader.decodeSDLSound(Std.int(Math.max(count - copied, 1024)) * frameSize, frameSize)) break;
			}

			var available = Std.int(reader.pendingLength / frameSize);

			if (reader.position < position)
			{
				var skip = Std.int(Math.min(position - reader.position, available));
				reader.take(skip * frameSize);
				reader.position += skip;
				continue;
			}

			var frames = Std.int(Math.min(count - copied, available));
			output.blit(outputOffset + copied * frameSize, reader.pending, reader.pendingOffset, frames * frameSize);
			reader.take(frames * frameSize);
			reader.position += frames;
			copied += frames;
		}

		return copied;
	}
	#end

	#if lime_vorbis
	@:noCompletion private function __readVorbisSamples(reader:AudioBufferReader, position:Int, count:Int, output:Bytes, outputOffset:Int, frameSize:Int):Int
	{
		if (reader.vorbisFile == null)
		{
			if (__srcVorbisBytes != null) reader.vorbisFile = VorbisFile.fromBytes(__srcVorbisBytes);
			else if (__srcVorbisPath != null) reader.vorbisFile = VorbisFile.fromFile(__srcVorbisPath);
			else reader.vorbisFile = __srcVorbisFile;

			if (reader.vorbisFile == null) return 0;
			reader.position = 0;
		}

		// A VorbisFile the application gave is played from too, so its position is put back
		var shared = reader.vorbisFile == __srcVorbisFile;
		var playing = shared ? reader.vorbisFile.pcmTell() : null;

		if (shared || position != reader.position)
		{
			if (reader.vorbisFile.pcmSeek(haxe.Int64.ofInt(position)) != 0) return 0;
		}

		var length = count * frameSize;
		var read = 0;

		while (read < length)
		{
			var result = reader.vorbisFile.read(output, outputOffset + read, length - read);
			if (result <= 0) break;
			read += result;
		}

		if (shared) reader.vorbisFile.pcmSeek(playing);

		var frames = Std.int(read / frameSize);
		reader.position = position + frames;
		return frames;
	}
	#end
	#end

	@:noCompletion private static function __fromSDLSoundInfo(streamInfo:Dynamic, bytes:Bytes, path:String):AudioBuffer
	{
		if (streamInfo == null) return null;

		var audioBuffer = new AudioBuffer();
		audioBuffer.bitsPerSample = streamInfo.bitsPerSample;
		audioBuffer.channels = streamInfo.channels;
		audioBuffer.sampleRate = streamInfo.sampleRate;
		audioBuffer.__srcSDLSoundBytes = bytes;
		audioBuffer.__srcSDLSoundCanSeek = streamInfo.canSeek;
		audioBuffer.__srcSDLSoundDuration = streamInfo.duration;
		audioBuffer.__srcSDLSoundPath = path;
		return audioBuffer;
	}

	#if lime_vorbis
	@:noCompletion private static function __fromVorbisSource(vorbisFile:VorbisFile, bytes:Bytes, path:String):AudioBuffer
	{
		if (vorbisFile == null) return null;

		var info = vorbisFile.info();

		if (info == null)
		{
			vorbisFile.clear();
			return null;
		}

		var audioBuffer = new AudioBuffer();
		audioBuffer.channels = info.channels;
		audioBuffer.sampleRate = info.rate;
		audioBuffer.bitsPerSample = 16;
		audioBuffer.__srcVorbisBytes = bytes;
		audioBuffer.__srcVorbisPath = path;
		audioBuffer.__srcVorbisDuration = __getVorbisDuration(vorbisFile, info.rate);

		vorbisFile.clear();
		return audioBuffer;
	}
	#end

	#if lime_vorbis
	// The length in milliseconds, which only a file that can seek tells
	@:noCompletion private static function __getVorbisDuration(vorbisFile:VorbisFile, sampleRate:Int):Float
	{
		if (vorbisFile == null || sampleRate <= 0 || !vorbisFile.seekable()) return 0;

		var samples = haxe.Int64.toInt(vorbisFile.pcmTotal());
		return samples > 0 ? samples / sampleRate * 1000 : 0;
	}
	#end

	@:noCompletion private static function __isRemotePath(path:String):Bool
	{
		return path != null && (path.indexOf("http://") == 0 || path.indexOf("https://") == 0);
	}

	@:noCompletion private static function __loadFromFilesStream(paths:Array<String>, promise:Promise<AudioBuffer>, index:Int):Void
	{
		if (paths == null || index >= paths.length)
		{
			promise.error("");
			return;
		}

		loadFromFileStream(paths[index]).onProgress(promise.progress).onComplete(function(buffer)
		{
			if (buffer != null)
			{
				promise.complete(buffer);
			}
			else
			{
				__loadFromFilesStream(paths, promise, index + 1);
			}
		}).onError(function(_)
		{
				__loadFromFilesStream(paths, promise, index + 1);
		});
	}

	// Get & Set Methods
	@:noCompletion private function get_duration():Float
	{
		if (data != null && channels > 0 && bitsPerSample > 0 && sampleRate > 0)
		{
			return (data.byteLength * 8.0 / (channels * bitsPerSample)) / sampleRate * 1000;
		}

		#if (js && html5)
		#if lime_howlerjs
		if (__srcHowl != null)
		{
			// In seconds, with a fraction, which the extern types as Int
			var seconds:Float = __srcHowl.duration();
			return seconds * 1000;
		}
		#end
		// NaN before the metadata loads, and infinite for a live stream
		if (__srcAudio != null && Math.isFinite(__srcAudio.duration)) return __srcAudio.duration * 1000;
		#elseif flash
		if (__srcSound != null) return __srcSound.length;
		#else
		if (__srcSDLSoundDuration > 0) return __srcSDLSoundDuration;
		if (__srcVorbisDuration > 0) return __srcVorbisDuration;
		#if lime_vorbis
		if (__srcVorbisFile != null) return __getVorbisDuration(__srcVorbisFile, sampleRate);
		#end
		#end

		return 0;
	}

	@:noCompletion private function get_src():Dynamic
	{
		#if (js && html5)
		#if lime_howlerjs
		return __srcHowl;
		#else
		return __srcAudio;
		#end
		#elseif flash
		return __srcSound;
		#elseif lime_vorbis
		return __srcVorbisFile;
		#else
		return __srcCustom;
		#end
	}

	@:noCompletion private function set_src(value:Dynamic):Dynamic
	{
		#if (js && html5)
		#if lime_howlerjs
		return __srcHowl = value;
		#else
		return __srcAudio = value;
		#end
		#elseif flash
		return __srcSound = value;
		#elseif lime_vorbis
		return __srcVorbisFile = value;
		#else
		return __srcCustom = value;
		#end
	}
}

// A decoder of a streamed buffer for AudioBuffer.readSamples, apart from the sources playing it
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.media.AudioBuffer)
private class AudioBufferReader
{
	public static inline var MAX_OPEN:Int = 8;

	public var buffer:AudioBuffer;
	public var pending:Bytes;
	public var pendingLength:Int = 0;
	public var pendingOffset:Int = 0;
	public var position:Int = -1;
	public var sdlSound:Dynamic;
	public var vorbisFile:#if lime_vorbis VorbisFile #else Dynamic #end;

	public function new(buffer:AudioBuffer)
	{
		this.buffer = buffer;
	}

	public function close():Void
	{
		#if (!macro && lime_cffi && lime_sdl_sound)
		if (sdlSound != null) NativeCFFI.lime_sdl_sound_stream_clear(sdlSound);
		#end

		#if lime_vorbis
		if (vorbisFile != null && vorbisFile != buffer.__srcVorbisFile) vorbisFile.clear();
		#end

		sdlSound = null;
		vorbisFile = null;
		pending = null;
		pendingLength = 0;
		buffer = null;
	}

	public function take(length:Int):Void
	{
		pendingOffset += length;
		pendingLength -= length;
	}

	#if (!macro && lime_cffi && lime_sdl_sound)
	// Decodes about length bytes, in whole frames, to be taken from pending
	public function decodeSDLSound(length:Int, frameSize:Int):Bool
	{
		if (pending == null || pending.length < length) pending = Bytes.alloc(length);

		var read = NativeCFFI.lime_sdl_sound_stream_read(sdlSound, pending, length);
		if (read <= 0) return false;

		pendingOffset = 0;
		pendingLength = read - read % frameSize;
		return pendingLength > 0;
	}
	#end
}
