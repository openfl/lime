package lime._internal.backend.native;

#if (lime_cffi && !macro && lime_sdl_sound && !emscripten && !doc_gen)
import haxe.io.Bytes;
import haxe.io.Path;
import haxe.Timer;
import lime.app.Future;
import lime.app.Promise;
import lime.media.AudioBuffer;
import lime.net.HTTPRequest;
import lime.system.CFFIPointer;

/**
	A sound that streams as it downloads, as `AudioBuffer.loadFromFileStream()` gives one for a URL on native
	targets. Each part of the download is given to SDL_sound as it arrives, on the download's thread, and sources
	decode what has arrived while the rest is still coming. The buffer is given once the sound opens from what has
	arrived, and once the whole sound has arrived it streams those bytes as `fromBytesStream()` does, which seeks
	anywhere and knows its length.
**/
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime._internal.backend.native.NativeHTTPRequest)
@:access(lime.media.AudioBuffer)
@:access(lime.net.AbstractHTTPRequest)
@:noCompletion @:dox(hide) class NativeAudioDownload
{
	/**
		How much has to arrive before the sound is opened: about 3 s of a 320 kbps MP3, or 0.7 s of a 44.1 kHz stereo
		WAV. A sound that ends sooner is streamed from its whole bytes, as before.
	**/
	public static var START_BYTES:Int = 128 * 1024;

	/**
		How far a source keeps the download ahead of its decoder before it decodes another buffer. A decoder that
		reads up to the end of what has arrived takes it as the end of the sound, and a buffer of 16-bit samples
		takes up to twice its size of a float WAV. Tests set both lower, to stream short sounds.
	**/
	public static var DECODE_MARGIN:Int = 256 * 1024;

	private static inline var CHECK_INTERVAL = 50;

	/** The format, from the URL's extension, for one whose bytes don't say, as an MP3's don't **/
	public var ext(default, null):String;

	public var handle(default, null):CFFIPointer;

	private var request:HTTPRequest<Bytes>;
	private var timer:Timer;

	private function new(path:String)
	{
		handle = NativeCFFI.lime_sdl_sound_download_create();

		var file = path;
		var query = file.indexOf("?");
		if (query > -1) file = file.substr(0, query);
		var fragment = file.indexOf("#");
		if (fragment > -1) file = file.substr(0, fragment);
		ext = Path.extension(file);
		if (ext == "") ext = null;
	}

	public static function load(path:String):Future<AudioBuffer>
	{
		var promise = new Promise<AudioBuffer>();
		var download = new NativeAudioDownload(path);

		if (download.handle == null)
		{
			promise.error("SDL_sound could not stream " + path);
			return promise.future;
		}

		var buffer:AudioBuffer = null;
		var nextTry = START_BYTES;

		// Opened on the main thread once enough has arrived, or more where it wouldn't open yet, as with an MP3 whose
		// ID3 tag holds a picture
		var open = function()
		{
			if (buffer != null || promise.isComplete || promise.isError) return;

			var length = NativeCFFI.lime_sdl_sound_download_get_length(download.handle);
			if (length < nextTry) return;

			var info:Dynamic = NativeCFFI.lime_sdl_sound_download_get_info(download.handle, download.ext);

			if (info == null)
			{
				nextTry = length * 2;
				return;
			}

			buffer = new AudioBuffer();
			buffer.bitsPerSample = info.bitsPerSample;
			buffer.channels = info.channels;
			buffer.sampleRate = info.sampleRate;
			buffer.__srcSDLSoundCanSeek = false;
			buffer.__srcSDLSoundDuration = 0;
			buffer.__srcSDLSoundDownload = download;
			promise.complete(buffer);
		};

		download.timer = new Timer(CHECK_INTERVAL);
		download.timer.run = open;

		download.request = new HTTPRequest<Bytes>();
		// Called on the download's thread with each part, which is copied before the call returns
		download.request.__backend.__onData = download.append;

		download.request.load(path).onProgress(function(loaded, total)
		{
			if (buffer == null) promise.progress(loaded, total);
		}).onComplete(function(bytes)
		{
			download.finish();

			if (buffer == null)
			{
				// It ended before it could open, or SDL_sound only streams it whole: its bytes are streamed as a
				// downloaded sound was before
				var whole = AudioBuffer.fromBytesStream(bytes);
				if (whole != null) promise.complete(whole);
				else promise.error("");
				return;
			}

			// The whole sound has arrived: sources made from now on stream its bytes, which seek and know the length.
			// Those playing go on reading the download, which has all of it now.
			var info:Dynamic = NativeCFFI.lime_sdl_sound_get_info_from_bytes(bytes);

			if (info != null && buffer.__srcSDLSoundDownload == download)
			{
				buffer.__srcSDLSoundBytes = bytes;
				buffer.__srcSDLSoundCanSeek = info.canSeek;
				buffer.__srcSDLSoundDuration = info.duration;
				buffer.__srcSDLSoundDownload = null;
			}
		}).onError(function(error)
		{
			// Sources playing it end with what arrived
			download.finish();
			if (buffer == null) promise.error(error);
		});

		return promise.future;
	}

	/**
		Stops the download, as the buffer is disposed. Sources playing it end with what has arrived.
	**/
	public function cancel():Void
	{
		if (request != null) request.cancel();
		finish();
	}

	// On the download's thread
	private function append(bytes:Bytes):Void
	{
		if (bytes != null && bytes.length > 0) NativeCFFI.lime_sdl_sound_download_append(handle, bytes, 0, bytes.length);
	}

	private function finish():Void
	{
		if (timer != null)
		{
			timer.stop();
			timer = null;
		}

		NativeCFFI.lime_sdl_sound_download_complete(handle);
	}
}
#end
