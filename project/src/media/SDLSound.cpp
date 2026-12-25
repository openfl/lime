#include "media/SDLSound.h"
#include <limits.h>
#include <math.h>
#include <string.h>
#include <system/Mutex.h>
#include <system/System.h>


namespace lime {


	// What SDL_sound reads a sound from, and its format, by either SDL's names
	#ifdef LIME_SDL3

	typedef SDL_IOStream SoundSource;
	typedef SDL_AudioSpec SoundFormat;

	static SoundSource* OpenSource (const char* path) { return SDL_IOFromFile (path, "rb"); }
	static SoundSource* OpenSource (const void* bytes, Uint32 length) { return SDL_IOFromConstMem (bytes, length); }
	static Uint32 ReadSource (SoundSource* source, void* buffer, Uint32 length) { return (Uint32)SDL_ReadIO (source, buffer, length); }
	static void RewindSource (SoundSource* source) { SDL_SeekIO (source, 0, SDL_IO_SEEK_SET); }
	static Sint64 GetSourceSize (SoundSource* source) { return SDL_GetIOSize (source); }
	static void CloseSource (SoundSource* source) { SDL_CloseIO (source); }
	static int GetRate (const SoundFormat& format) { return format.freq; }

	#else

	typedef SDL_RWops SoundSource;
	typedef Sound_AudioInfo SoundFormat;

	static SoundSource* OpenSource (const char* path) { return SDL_RWFromFile (path, "rb"); }
	static SoundSource* OpenSource (const void* bytes, Uint32 length) { return SDL_RWFromConstMem (bytes, length); }
	static Uint32 ReadSource (SoundSource* source, void* buffer, Uint32 length) { return (Uint32)SDL_RWread (source, buffer, 1, length); }
	static void RewindSource (SoundSource* source) { SDL_RWseek (source, 0, RW_SEEK_SET); }
	static Sint64 GetSourceSize (SoundSource* source) { return SDL_RWsize (source); }
	static void CloseSource (SoundSource* source) { SDL_RWclose (source); }
	static int GetRate (const SoundFormat& format) { return format.rate; }

	#define SDL_AUDIO_U8 AUDIO_U8
	#define SDL_AUDIO_S8 AUDIO_S8
	#define SDL_AUDIO_S16LE AUDIO_S16LSB
	#define SDL_AUDIO_S16BE AUDIO_S16MSB
	#define SDL_AUDIO_S32LE AUDIO_S32LSB
	#define SDL_AUDIO_S32BE AUDIO_S32MSB
	#define SDL_AUDIO_F32LE AUDIO_F32LSB
	#define SDL_AUDIO_F32BE AUDIO_F32MSB

	#endif


	// Calls into SDL_sound register here, so Quit can wait for the ones under
	// way and refuse later ones before Sound_Quit frees every sample: the
	// stream thread may be decoding when the application exits.
	static Mutex sdlSoundMutex;
	static bool sdlSoundQuit = false;
	// Before Init, Sound_NewSample fails without closing the source it is given, which kept a file open (#2546)
	static bool sdlSoundInitialized = false;
	static int sdlSoundCalls = 0;
	// Counts each Quit, so a stream opened before one is refused after Init
	static int sdlSoundGeneration = 0;


	struct SDLSoundCall {

		bool entered;
		int generation;

		SDLSoundCall () {

			sdlSoundMutex.Lock ();
			entered = sdlSoundInitialized && !sdlSoundQuit;
			generation = sdlSoundGeneration;
			if (entered) sdlSoundCalls++;
			sdlSoundMutex.Unlock ();

		}

		~SDLSoundCall () {

			if (!entered) return;
			sdlSoundMutex.Lock ();
			sdlSoundCalls--;
			sdlSoundMutex.Unlock ();

		}

	};


	bool SDLSound::Init () {

		// After a Quit no call is under way, as it waited for them and refused the rest. Held, so no call
		// enters before SDL_sound is ready.
		sdlSoundMutex.Lock ();
		bool initialized = (Sound_Init () != 0);
		if (initialized) sdlSoundQuit = false;
		if (initialized) sdlSoundInitialized = true;
		sdlSoundMutex.Unlock ();

		return initialized;

	}


	void SDLSound::Quit () {

		sdlSoundMutex.Lock ();
		bool quit = sdlSoundQuit;
		sdlSoundQuit = true;
		if (!quit) sdlSoundGeneration++;
		sdlSoundMutex.Unlock ();

		if (quit) return;

		// A refill takes milliseconds; the thread waiting lets the collector run
		System::GCEnterBlocking ();

		for (;;) {

			sdlSoundMutex.Lock ();
			int calls = sdlSoundCalls;
			sdlSoundMutex.Unlock ();

			if (calls == 0) break;
			SDL_Delay (1);

		}

		System::GCExitBlocking ();

		Sound_Quit ();

	}



	static const Uint32 SDL_SOUND_BUFFER_SIZE = 64 * 1024;


	static Uint32 AlignBufferSize (Uint32 bufferSize, int bytesPerFrame) {

		if (bytesPerFrame <= 0) {

			return bufferSize;

		}

		Uint32 frameSize = (Uint32)bytesPerFrame;
		Uint32 alignedSize = bufferSize - (bufferSize % frameSize);

		if (alignedSize == 0) {

			alignedSize = frameSize;

		}

		return alignedSize;

	}


	// SDL_sound gives each decoder's own samples, which are made 16-bit here: SDL's converters, which SDL_sound used,
	// round on x86 and cut on ARM, so a 16-bit FLAC, which dr_flac gives as 32-bit samples, came back a step off on
	// ARM, and a sound decoded to different samples on different machines. Integers keep their top 16 bits, and
	// floats are clamped to -1 and 1, scaled by 32767 and rounded, as SDL's converter for x86 does
	static const int OUTPUT_BITS_PER_SAMPLE = 16;


	static bool IsSourceFormat (SDL_AudioFormat format) {

		switch (format) {

			case SDL_AUDIO_U8: case SDL_AUDIO_S8:
			case SDL_AUDIO_S16LE: case SDL_AUDIO_S16BE: case SDL_AUDIO_S32LE:
			case SDL_AUDIO_S32BE: case SDL_AUDIO_F32LE: case SDL_AUDIO_F32BE:
				return true;

			#ifndef LIME_SDL3
			case AUDIO_U16LSB: case AUDIO_U16MSB:
				return true;
			#endif

			default:
				return false;

		}

	}


	static int SourceSampleSize (const Sound_Sample* sample) {

		return SDL_AUDIO_BITSIZE (sample->actual.format) / 8;

	}


	static Sint16 FloatToS16 (Uint32 bits) {

		float value;
		memcpy (&value, &bits, sizeof (value));

		if (!(value == value)) return 0;
		if (value > 1.0f) value = 1.0f;
		if (value < -1.0f) value = -1.0f;
		return (Sint16)lrintf (value * 32767.0f);

	}


	// Writes count samples of format, from source, to output as 16-bit samples in the machine's order
	static void ConvertToS16 (const Uint8* source, Uint32 count, SDL_AudioFormat format, Uint8* output) {

		const Uint32 size = SDL_AUDIO_BITSIZE (format) / 8;

		for (Uint32 i = 0; i < count; i++) {

			const Uint8* in = source + i * size;
			Sint16 value = 0;

			switch (format) {

				case SDL_AUDIO_U8: value = (Sint16)(((int)in[0] - 128) * 256); break;
				case SDL_AUDIO_S8: value = (Sint16)((Sint8)in[0] * 256); break;
				case SDL_AUDIO_S16LE: value = (Sint16)(in[0] | (in[1] << 8)); break;
				case SDL_AUDIO_S16BE: value = (Sint16)((in[0] << 8) | in[1]); break;
				#ifndef LIME_SDL3
				case AUDIO_U16LSB: value = (Sint16)((in[0] | (in[1] << 8)) ^ 0x8000); break;
				case AUDIO_U16MSB: value = (Sint16)(((in[0] << 8) | in[1]) ^ 0x8000); break;
				#endif
				case SDL_AUDIO_S32LE: value = (Sint16)(in[2] | (in[3] << 8)); break;
				case SDL_AUDIO_S32BE: value = (Sint16)((in[0] << 8) | in[1]); break;
				case SDL_AUDIO_F32LE: value = FloatToS16 ((Uint32)in[0] | ((Uint32)in[1] << 8) | ((Uint32)in[2] << 16) | ((Uint32)in[3] << 24)); break;
				case SDL_AUDIO_F32BE: value = FloatToS16 (((Uint32)in[0] << 24) | ((Uint32)in[1] << 16) | ((Uint32)in[2] << 8) | (Uint32)in[3]); break;
				default: break;

			}

			memcpy (output + i * 2, &value, sizeof (value));

		}

	}


	// SDL_sound first tries the decoder for a file's extension. Bytes have no extension, so it would try
	// MIDI, ModPlug and MP3 first, and the MP3 decoder can find frame headers in PCM data, such as the -1
	// and 0 samples a fade out ends with. Formats that start with a signature are named from it instead.
	static const char* GuessExtension (const Uint8* bytes, Uint32 length) {

		if (length >= 12 && SDL_memcmp (bytes, "RIFF", 4) == 0 && SDL_memcmp (bytes + 8, "WAVE", 4) == 0) {

			return "WAV";

		}

		if (length >= 12 && SDL_memcmp (bytes, "FORM", 4) == 0 && (SDL_memcmp (bytes + 8, "AIFF", 4) == 0 || SDL_memcmp (bytes + 8, "AIFC", 4) == 0)) {

			return "AIFF";

		}

		if (length >= 4 && SDL_memcmp (bytes, ".snd", 4) == 0) {

			return "AU";

		}

		if (length >= 4 && SDL_memcmp (bytes, "OggS", 4) == 0) {

			return "OGG";

		}

		if (length >= 20 && SDL_memcmp (bytes, "Creative Voice File\032", 20) == 0) {

			return "VOC";

		}

		if (length >= 4 && SDL_memcmp (bytes, "fLaC", 4) == 0) {

			return "FLAC";

		}

		// SDL_sound's ModPlug decoder takes a module only by its extension, which bytes don't have (#2557)
		if (length >= 17 && SDL_memcmp (bytes, "Extended Module: ", 17) == 0) return "XM";
		if (length >= 4 && SDL_memcmp (bytes, "IMPM", 4) == 0) return "IT";
		if (length >= 48 && SDL_memcmp (bytes + 44, "SCRM", 4) == 0) return "S3M";
		if (length >= 3 && SDL_memcmp (bytes, "MTM", 3) == 0) return "MTM";
		if (length >= 8 && SDL_memcmp (bytes, "OKTASONG", 8) == 0) return "OKT";
		if (length >= 4 && SDL_memcmp (bytes, "MMD", 3) == 0 && bytes[3] >= '0' && bytes[3] <= '3') return "MED";
		if (length >= 14 && SDL_memcmp (bytes, "MAS_UTrack_V00", 14) == 0) return "ULT";
		if (length >= 4 && SDL_memcmp (bytes, "DBM0", 4) == 0) return "DBM";
		if (length >= 4 && SDL_memcmp (bytes, "MT20", 4) == 0) return "MT2";

		// A ProTracker module and its kin say how many channels they have at byte 1080
		if (length >= 1084) {

			const Uint8* tag = bytes + 1080;
			static const char* tags[] = { "M.K.", "M!K!", "M&K!", "N.T.", "FLT4", "FLT8", "CD81", "OKTA", "OCTA", NULL };

			for (const char** known = tags; *known; known++) {

				if (SDL_memcmp (tag, *known, 4) == 0) return "MOD";

			}

			bool digits1 = (tag[0] >= '1' && tag[0] <= '9');
			bool digits2 = digits1 && (tag[1] >= '0' && tag[1] <= '9');

			if ((digits1 && SDL_memcmp (tag + 1, "CHN", 3) == 0) || (digits2 && (SDL_memcmp (tag + 2, "CH", 2) == 0 || SDL_memcmp (tag + 2, "CN", 2) == 0))) {

				return "MOD";

			}

		}

		return NULL;

	}


	static bool DecoderHandles (const Sound_DecoderInfo* decoder, const char* ext) {

		for (const char** decoderExt = decoder->extensions; *decoderExt; decoderExt++) {

			if (SDL_strcasecmp (*decoderExt, ext) == 0) {

				return true;

			}

		}

		return false;

	}


	static Sound_Sample* CreateSample (Resource* resource) {

		// No conversion: the samples are made 16-bit here
		SoundFormat want = {};
		SoundSource* rw = NULL;
		const char* format = NULL;
		const char* ext = NULL;

		if (resource->path) {

			rw = OpenSource (resource->path);

			if (rw) {

				// A file can be named without its extension, or with another format's
				Uint8 header[20];
				Uint32 length = ReadSource (rw, header, sizeof (header));
				RewindSource (rw);
				format = GuessExtension (header, length);

			}

			ext = SDL_strrchr (resource->path, '.');
			if (ext) ext++;

		} else {

			const Uint8* bytes = reinterpret_cast<const Uint8*> (resource->data->b);
			const Uint32 length = static_cast<Uint32> (resource->data->length);
			rw = OpenSource (bytes, length);
			format = GuessExtension (bytes, length);

		}

		if (!rw) {

			printf ("SDL_sound: %s\n", SDL_GetError ());
			return NULL;

		}

		Sound_Sample* sample = Sound_NewSample (rw, format ? format : ext, &want, SDL_SOUND_BUFFER_SIZE);

		if (!sample) {

			printf ("SDL_sound: %s\n", Sound_GetError ());
			return NULL;

		}

		if (format && !DecoderHandles (sample->decoder, format)) {

			// The decoder for this format gave up and SDL_sound fell back to the others, so the MP3
			// decoder could take a WAV with a chunk the WAV decoder can't skip. Lime's own decoders
			// get it instead.
			Sound_FreeSample (sample);
			return NULL;

		}

		return sample;

	}


	static bool PrepareSample (Sound_Sample* sample, SDLSoundStreamInfo* streamInfo = NULL) {

		const SoundFormat& actual = sample->actual;

		if (actual.channels < 1 || actual.channels > 2 || GetRate (actual) <= 0 || !IsSourceFormat (actual.format)) {

			printf ("SDL_sound: unsupported stream format (channels=%d, rate=%d, format=0x%x)\n", actual.channels, GetRate (actual), actual.format);
			return false;

		}

		Uint32 decodeBufferSize = AlignBufferSize (SDL_SOUND_BUFFER_SIZE, actual.channels * SourceSampleSize (sample));

		if (decodeBufferSize != sample->buffer_size && !Sound_SetBufferSize (sample, decodeBufferSize)) {

			printf ("SDL_sound: %s\n", Sound_GetError ());
			return false;

		}

		if (streamInfo) {

			streamInfo->bitsPerSample = OUTPUT_BITS_PER_SAMPLE;
			streamInfo->canSeek = ((sample->flags & SOUND_SAMPLEFLAG_CANSEEK) != 0);
			streamInfo->channels = actual.channels;
			streamInfo->duration = Sound_GetDuration (sample);
			streamInfo->sampleRate = GetRate (actual);

		}

		return true;

	}


	static bool DecodeSample (Resource* resource, AudioBuffer* audioBuffer);


	bool SDLSound::Decode (Resource* resource, AudioBuffer* audioBuffer) {

		SDLSoundCall call;
		if (!call.entered) return false;

		// SDL_sound only reads the encoded sound and writes the buffer's own
		// memory, so the collector needn't wait for this thread: a decode on a
		// worker thread otherwise holds up every collection until it finishes
		System::GCEnterBlocking ();
		bool decoded = DecodeSample (resource, audioBuffer);
		System::GCExitBlocking ();

		return decoded;

	}


	// The size of the encoded sound, or 0 where it can't be read
	static Uint64 SourceSize (Resource* resource) {

		if (resource->path) {

			SoundSource* source = OpenSource (resource->path);
			if (!source) return 0;
			Sint64 size = GetSourceSize (source);
			CloseSource (source);
			return (size > 0) ? (Uint64)size : 0;

		}

		return (resource->data && resource->data->length > 0) ? (Uint64)resource->data->length : 0;

	}


	static bool DecodeSample (Resource* resource, AudioBuffer* audioBuffer) {

		Sound_Sample* sample = CreateSample (resource);

		if (!sample) {

			return false;

		}

		SDLSoundStreamInfo streamInfo;

		if (!PrepareSample (sample, &streamInfo)) {

			Sound_FreeSample (sample);
			return false;

		}

		audioBuffer->bitsPerSample = streamInfo.bitsPerSample;
		audioBuffer->channels = streamInfo.channels;
		audioBuffer->sampleRate = streamInfo.sampleRate;

		int capacity = 0;

		if (streamInfo.duration > 0) {

			// The duration is in whole milliseconds, rounded down, so a millisecond
			// more keeps the last chunk from doubling the buffer
			Uint64 estimatedSize = (((Uint64)(streamInfo.duration + 1) * (Uint64)audioBuffer->sampleRate * (Uint64)audioBuffer->channels
				* (Uint64)(audioBuffer->bitsPerSample / 8)) + 999) / 1000;

			// A header can claim far more than the file holds, so the estimate goes no further than a size the
			// source could decode to: the buffer grows past it as the decode needs (#2716)
			Uint64 sourceSize = SourceSize (resource);
			if (sourceSize > 0 && estimatedSize > sourceSize * 16) estimatedSize = sourceSize * 16;

			if (estimatedSize > 0 && estimatedSize <= INT_MAX) {

				capacity = (int)estimatedSize;

			}

		}

		if (capacity < (int)sample->buffer_size) {

			capacity = (int)sample->buffer_size;

		}

		if (!audioBuffer->data->TryResize (capacity)) {

			printf ("SDL_sound decode error: out of memory\n");
			Sound_FreeSample (sample);
			audioBuffer->data->TryResize (0);
			return false;

		}

		int total = 0;

		for (;;) {

			Uint32 decoded = Sound_Decode (sample);

			if (sample->flags & SOUND_SAMPLEFLAG_ERROR) {

				printf ("SDL_sound decode error: %s\n", Sound_GetError ());
				Sound_FreeSample (sample);
				audioBuffer->data->TryResize (0);
				return false;

			}

			if (decoded == 0) {

				if (sample->flags & SOUND_SAMPLEFLAG_EOF) {

					break;

				}

				if (sample->flags & SOUND_SAMPLEFLAG_EAGAIN) {

					printf ("SDL_sound decode error: decoder requested retry before EOF\n");

				} else {

					printf ("SDL_sound decode error: decode stopped before EOF\n");

				}

				Sound_FreeSample (sample);
				audioBuffer->data->TryResize (0);
				return false;

			}

			// Each sample becomes two bytes
			Uint32 count = decoded / (Uint32)SourceSampleSize (sample);
			Uint32 converted = count * (OUTPUT_BITS_PER_SAMPLE / 8);
			Uint64 required = (Uint64)total + converted;

			if (required > INT_MAX) {

				printf ("SDL_sound decode error: decoded sample too large\n");
				Sound_FreeSample (sample);
				audioBuffer->data->TryResize (0);
				return false;

			}

			if ((int)required > capacity) {

				int newCapacity = capacity;

				if (newCapacity <= 0) {

					newCapacity = (int)sample->buffer_size;

				}

				if (newCapacity <= 0) {

					newCapacity = (int)converted;

				}

				while (newCapacity < (int)required) {

					if (newCapacity > (INT_MAX / 2)) {

						newCapacity = (int)required;
						break;

					}

					newCapacity *= 2;

				}

				if (!audioBuffer->data->TryResize (newCapacity)) {

					printf ("SDL_sound decode error: out of memory\n");
					Sound_FreeSample (sample);
					audioBuffer->data->TryResize (0);
					return false;

				}

				capacity = newCapacity;

			}

			unsigned char* output = audioBuffer->data->buffer->b;
			ConvertToS16 ((const Uint8*)sample->buffer, count, sample->actual.format, output + total);
			total += (int)converted;

		}

		// SDL_sound's 24-bit WAV reads stop at a count of samples, which can split a frame between two reads, so only
		// a file that ends part way through one leaves a part here
		total -= total % (audioBuffer->channels * (OUTPUT_BITS_PER_SAMPLE / 8));

		if (total != capacity && !audioBuffer->data->TryResize (total)) {

			printf ("SDL_sound decode error: out of memory\n");
			Sound_FreeSample (sample);
			audioBuffer->data->TryResize (0);
			return false;

		}

		Sound_FreeSample (sample);
		return true;

	}


	bool SDLSound::GetStreamInfo (Resource* resource, SDLSoundStreamInfo* streamInfo) {

		SDLSoundCall call;
		if (!call.entered) return false;

		if (!streamInfo) {

			return false;

		}

		Sound_Sample* sample = CreateSample (resource);

		if (!sample) {

			return false;

		}

		bool result = PrepareSample (sample, streamInfo);
		Sound_FreeSample (sample);

		if (!result) {

			return false;

		}

		return (streamInfo->duration > 0 || (resource && resource->path != NULL));

	}


	SDLSoundStream* SDLSound::OpenStream (Resource* resource) {

		SDLSoundCall call;
		if (!call.entered) return NULL;

		Sound_Sample* sample = CreateSample (resource);

		if (!sample) {

			return NULL;

		}

		if (!PrepareSample (sample)) {

			Sound_FreeSample (sample);
			return NULL;

		}

		SDLSoundStream* stream = new SDLSoundStream ();
		stream->sample = sample;
		stream->generation = call.generation;
		return stream;

	}


	static bool ReopenDownloadStream (SDLSoundStream* stream);


	// The frame SDL_sound's MP3, FLAC and Ogg Vorbis decoders seek to for a time in milliseconds, worked out as they
	// work it out
	static Uint64 SeekFrame (Uint32 rate, Uint32 ms) {

		const float framesPerMs = ((float)rate) / 1000.0f;
		return (Uint64)(framesPerMs * ((float)ms));

	}


	int SDLSound::ReadStream (SDLSoundStream* stream, unsigned char* buffer, int length) {

		SDLSoundCall call;
		if (!call.entered) return -1;

		if (!stream || !stream->sample || stream->generation != call.generation || !buffer || length <= 0) {

			return -1;

		}

		Sound_Sample* sample = stream->sample;
		int channels = sample->actual.channels;
		int sampleSize = SourceSampleSize (sample);
		int frameSize = channels * (OUTPUT_BITS_PER_SAMPLE / 8);

		if (frameSize <= 0 || sampleSize <= 0) {

			return -1;

		}

		// Only whole frames are given, so a request too short for one reads nothing
		if (length < frameSize) {

			return 0;

		}

		std::vector<unsigned char>& pending = stream->pending;
		int wanted = length - (length % frameSize);

		// What the last read decoded past its last whole frame comes first, and one decode follows where that isn't a
		// frame: SDL_sound's 24-bit WAV reads stop at a count of samples, which can split a frame between two reads
		if ((int)pending.size () < frameSize) {

			bool sized = false;
			Uint32 decoded = 0;
			bool decodedAny = false;
			int decodes = 0;
			int reopens = 0;

			// A stream of a download fills all that is asked, as a short read is taken for the end of the sound. Its
			// decoder may end where the download had reached when it opened, as stb_vorbis does, short of what was
			// asked, so it is opened again over what has arrived since and goes on from where it was.
			while (true) {

				sample = stream->sample;
				Uint32 frames = (Uint32)((wanted - (int)pending.size ()) / frameSize);
				if (frames == 0) frames = 1;
				Uint32 decodeBufferSize = frames * (Uint32)(channels * sampleSize);

				// SDL_sound decodes into the sample's own buffer, and only the copy out
				// writes Haxe memory, so the collector can run while it decodes
				System::GCEnterBlocking ();
				sized = (decodeBufferSize == sample->buffer_size || Sound_SetBufferSize (sample, decodeBufferSize));
				decoded = sized ? Sound_Decode (sample) : 0;
				Uint32 count = decoded / (Uint32)sampleSize;

				if (count > 0) {

					size_t at = pending.size ();
					pending.resize (at + count * (OUTPUT_BITS_PER_SAMPLE / 8));
					ConvertToS16 ((const Uint8*)sample->buffer, count, sample->actual.format, &pending[at]);
					stream->decodedSamples += count;

				}

				System::GCExitBlocking ();
				decodes++;

				if (decoded > 0) {

					decodedAny = true;
					if (!stream->reader || (int)pending.size () >= wanted || decodes >= 64) break;

				} else if (!sized || !(sample->flags & SOUND_SAMPLEFLAG_EOF) || (sample->flags & SOUND_SAMPLEFLAG_ERROR) || reopens >= 3 || !ReopenDownloadStream (stream)) {

					break;

				} else {

					reopens++;

				}

			}

			sample = stream->sample;

			if (!sized) {

				printf ("SDL_sound stream error: %s\n", Sound_GetError ());
				return -1;

			}

			if (sample->flags & SOUND_SAMPLEFLAG_ERROR) {

				printf ("SDL_sound stream error: %s\n", Sound_GetError ());
				return -1;

			}

			if (decoded == 0 && !decodedAny && !(sample->flags & SOUND_SAMPLEFLAG_EOF)) {

				printf ("SDL_sound stream error: decode stopped before EOF\n");
				return -1;

			}

		}

		// At the end, a part of a frame is all a file that ends part way through one leaves
		int given = (int)pending.size ();
		if (given > wanted) given = wanted;
		given -= given % frameSize;

		if (given > 0) {

			memcpy (buffer, &pending[0], given);
			pending.erase (pending.begin (), pending.begin () + given);

		}

		return given;

	}


	bool SDLSound::RewindStream (SDLSoundStream* stream) {

		SDLSoundCall call;
		if (!call.entered) return false;

		if (!stream || !stream->sample || stream->generation != call.generation) {

			return false;

		}

		System::GCEnterBlocking ();
		bool rewound = (Sound_Rewind (stream->sample) != 0);
		stream->pending.clear ();
		stream->decodedSamples = 0;
		System::GCExitBlocking ();

		return rewound;

	}


	bool SDLSound::SeekStream (SDLSoundStream* stream, int ms) {

		SDLSoundCall call;
		if (!call.entered) return false;

		if (!stream || !stream->sample || stream->generation != call.generation || ms < 0) {

			return false;

		}

		// An MP3 seek decodes from the start of the sound, so it can take a while
		System::GCEnterBlocking ();
		bool sought = (Sound_Seek (stream->sample, (Uint32)ms) != 0);
		stream->pending.clear ();
		stream->decodedSamples = SeekFrame (GetRate (stream->sample->actual), (Uint32)ms) * stream->sample->actual.channels;
		System::GCExitBlocking ();

		return sought;

	}


	void SDLSound::CloseStream (SDLSoundStream* stream) {

		if (!stream) {

			return;

		}

		// After Quit, Sound_Quit has freed every sample
		SDLSoundCall call;

		if (stream->sample && call.entered && stream->generation == call.generation) {

			Sound_FreeSample (stream->sample);
			stream->sample = NULL;

		}

		delete stream;

	}


	// A source of the bytes of a download that have arrived. It reads, seeks and measures only those, so a decoder
	// never waits: the stream holds it back until enough has arrived ahead of it instead (GetStreamBytesAhead).
	static Sint64 GetReaderSize (SDLSoundDownloadReader* reader) {

		std::lock_guard<std::mutex> lock (reader->download->mutex);
		return (Sint64)reader->download->data.size ();

	}


	static Sint64 FailSeek (const char* error) {

		SDL_SetError ("%s", error);
		return -1;

	}


	// The new position, or -1. Both SDLs number where to seek from as C does
	static Sint64 SeekReader (SDLSoundDownloadReader* reader, Sint64 offset, int whence) {

		std::lock_guard<std::mutex> lock (reader->download->mutex);
		Sint64 size = (Sint64)reader->download->data.size ();
		Sint64 position;

		switch (whence) {

			case SEEK_SET: position = offset; break;
			case SEEK_CUR: position = reader->position + offset; break;

			case SEEK_END:

				// A decoder that measures the stream from its end would take what has arrived for all of it: dr_mp3
				// reads no further than the end it finds when it opens, where it looks for tags
				if (!reader->download->complete) return FailSeek ("The end of the download has not arrived");
				position = size + offset;
				break;

			default: return FailSeek ("Unknown seek");

		}

		if (position < 0 || position > size) {

			return FailSeek ("Seek outside the downloaded bytes");

		}

		reader->position = position;
		return position;

	}


	// Reads as many whole items of a size as have arrived
	static size_t ReadReader (SDLSoundDownloadReader* reader, void* ptr, size_t size, size_t maxnum) {

		std::lock_guard<std::mutex> lock (reader->download->mutex);

		Sint64 available = (Sint64)reader->download->data.size () - reader->position;
		if (size == 0 || available <= 0) return 0;

		size_t count = (size_t)(available / (Sint64)size);
		if (count > maxnum) count = maxnum;

		if (count > 0) {

			memcpy (ptr, &reader->download->data[(size_t)reader->position], count * size);
			reader->position += (Sint64)(count * size);

		}

		return count;

	}


	#ifdef LIME_SDL3

	static Sint64 SDLCALL DownloadSize (void* reader) {

		return GetReaderSize ((SDLSoundDownloadReader*)reader);

	}


	static Sint64 SDLCALL DownloadSeek (void* reader, Sint64 offset, SDL_IOWhence whence) {

		return SeekReader ((SDLSoundDownloadReader*)reader, offset, (int)whence);

	}


	static size_t SDLCALL DownloadRead (void* reader, void* ptr, size_t size, SDL_IOStatus* status) {

		size_t count = ReadReader ((SDLSoundDownloadReader*)reader, ptr, 1, size);
		if (count < size) *status = SDL_IO_STATUS_EOF;
		return count;

	}


	static size_t SDLCALL DownloadWrite (void* reader, const void* ptr, size_t size, SDL_IOStatus* status) {

		*status = SDL_IO_STATUS_READONLY;
		return 0;

	}


	static bool SDLCALL DownloadClose (void* reader) {

		delete (SDLSoundDownloadReader*)reader;
		return true;

	}


	// Takes the reader, unless it gives NULL
	static SoundSource* OpenSource (SDLSoundDownloadReader* reader) {

		SDL_IOStreamInterface source;
		SDL_INIT_INTERFACE (&source);
		source.size = DownloadSize;
		source.seek = DownloadSeek;
		source.read = DownloadRead;
		source.write = DownloadWrite;
		source.close = DownloadClose;
		return SDL_OpenIO (&source, reader);

	}

	#else

	static SDLSoundDownloadReader* GetDownloadReader (SDL_RWops* rw) {

		return (SDLSoundDownloadReader*)rw->hidden.unknown.data1;

	}


	static Sint64 SDLCALL DownloadSize (SDL_RWops* rw) {

		return GetReaderSize (GetDownloadReader (rw));

	}


	static Sint64 SDLCALL DownloadSeek (SDL_RWops* rw, Sint64 offset, int whence) {

		return SeekReader (GetDownloadReader (rw), offset, whence);

	}


	static size_t SDLCALL DownloadRead (SDL_RWops* rw, void* ptr, size_t size, size_t maxnum) {

		return ReadReader (GetDownloadReader (rw), ptr, size, maxnum);

	}


	static size_t SDLCALL DownloadWrite (SDL_RWops* rw, const void* ptr, size_t size, size_t num) {

		SDL_SetError ("A download is read only");
		return 0;

	}


	static int SDLCALL DownloadClose (SDL_RWops* rw) {

		if (rw) {

			delete GetDownloadReader (rw);
			SDL_FreeRW (rw);

		}

		return 0;

	}


	// Takes the reader, unless it gives NULL
	static SoundSource* OpenSource (SDLSoundDownloadReader* reader) {

		SDL_RWops* rw = SDL_AllocRW ();
		if (!rw) return NULL;

		rw->size = DownloadSize;
		rw->seek = DownloadSeek;
		rw->read = DownloadRead;
		rw->write = DownloadWrite;
		rw->close = DownloadClose;
		rw->type = SDL_RWOPS_UNKNOWN;
		rw->hidden.unknown.data1 = reader;
		return rw;

	}

	#endif


	// A sample of the bytes of a download that have arrived, and the reader its source reads them with
	static Sound_Sample* CreateDownloadSample (const std::shared_ptr<SDLSoundDownload>& download, const char* ext, SDLSoundDownloadReader** readerOut) {

		Uint8 header[20];
		Uint32 length;

		{
			std::lock_guard<std::mutex> lock (download->mutex);
			length = (Uint32)(download->data.size () < sizeof (header) ? download->data.size () : sizeof (header));
			if (length > 0) memcpy (header, &download->data[0], length);
		}

		const char* format = GuessExtension (header, length);

		SDLSoundDownloadReader* reader = new SDLSoundDownloadReader ();
		reader->download = download;
		SoundSource* rw = OpenSource (reader);

		if (!rw) {

			printf ("SDL_sound: %s\n", SDL_GetError ());
			delete reader;
			return NULL;

		}

		// No conversion: the samples are made 16-bit here
		SoundFormat want = {};

		// Reading the header, and for an MP3 every frame that has arrived to count them, touches no Haxe memory
		System::GCEnterBlocking ();
		Sound_Sample* sample = Sound_NewSample (rw, format ? format : ext, &want, SDL_SOUND_BUFFER_SIZE);
		System::GCExitBlocking ();

		// Sound_NewSample closed the source, and its reader, where it failed
		if (!sample) {

			return NULL;

		}

		if (format && !DecoderHandles (sample->decoder, format)) {

			Sound_FreeSample (sample);
			return NULL;

		}

		if (readerOut) *readerOut = reader;
		return sample;

	}


	static Sint64 GetArrived (const std::shared_ptr<SDLSoundDownload>& download) {

		std::lock_guard<std::mutex> lock (download->mutex);
		return (Sint64)download->data.size ();

	}


	// Takes a sample opened at the start of a sound to a frame: seeks to the last whole millisecond whose frame is
	// that one or before it, then decodes the frames in between
	static bool SkipToFrame (Sound_Sample* sample, Uint64 frame) {

		Uint32 rate = GetRate (sample->actual);
		int frameBytes = sample->actual.channels * SourceSampleSize (sample);
		if (rate == 0 || frameBytes <= 0) return false;

		Uint32 ms = (Uint32)(frame * 1000 / rate);
		Uint64 landed = SeekFrame (rate, ms);

		while (ms > 0 && landed > frame) {

			ms--;
			landed = SeekFrame (rate, ms);

		}

		if (landed > frame) return false;
		if (ms > 0 && !Sound_Seek (sample, ms)) return false;

		Uint64 skip = frame - landed;

		while (skip > 0) {

			Uint64 frames = (skip < 4096) ? skip : 4096;
			if (!Sound_SetBufferSize (sample, (Uint32)(frames * frameBytes))) return false;

			Uint64 decoded = Sound_Decode (sample) / frameBytes;
			if (decoded == 0 || decoded > skip) return false;
			skip -= decoded;

		}

		return true;

	}


	static bool ReopenDownloadStream (SDLSoundStream* stream) {

		// stb_vorbis gives no more than the last page it finds when it opens. The other decoders read on: dr_mp3 finds
		// no end while the download has none, and a WAV or FLAC says its length. An MP3 opened again would decode from
		// its start to seek.
		if (!stream->reader || !DecoderHandles (stream->sample->decoder, "OGG")) return false;

		std::shared_ptr<SDLSoundDownload> download = stream->reader->download;
		Sint64 arrived = GetArrived (download);

		// Nothing has arrived since it opened, so it ends where the sound does
		if (arrived <= stream->openedLength) return false;

		Sound_Sample* previous = stream->sample;
		int channels = previous->actual.channels;
		if (channels <= 0) return false;

		SDLSoundDownloadReader* reader = NULL;
		Sound_Sample* sample = CreateDownloadSample (download, stream->ext.empty () ? NULL : stream->ext.c_str (), &reader);
		if (!sample) return false;

		const SoundFormat& was = previous->actual;
		const SoundFormat& is = sample->actual;

		if (is.channels != was.channels || GetRate (is) != GetRate (was) || is.format != was.format || !PrepareSample (sample)) {

			Sound_FreeSample (sample);
			return false;

		}

		// The decoders that do this seek to an exact frame, as SDL_sound's MP3, FLAC and Ogg Vorbis decoders do
		System::GCEnterBlocking ();
		bool skipped = SkipToFrame (sample, stream->decodedSamples / (Uint64)channels);
		System::GCExitBlocking ();

		if (!skipped) {

			Sound_FreeSample (sample);
			return false;

		}

		// Closing the previous sample closes its reader
		Sound_FreeSample (previous);
		stream->sample = sample;
		stream->reader = reader;
		stream->openedLength = arrived;
		return true;

	}


	void SDLSound::AppendDownload (const std::shared_ptr<SDLSoundDownload>& download, const unsigned char* data, int length) {

		if (!download || !data || length <= 0) return;

		std::lock_guard<std::mutex> lock (download->mutex);
		if (download->complete) return;
		download->data.insert (download->data.end (), data, data + length);

	}


	void SDLSound::CompleteDownload (const std::shared_ptr<SDLSoundDownload>& download) {

		if (!download) return;

		std::lock_guard<std::mutex> lock (download->mutex);
		download->complete = true;

	}


	int SDLSound::GetDownloadLength (const std::shared_ptr<SDLSoundDownload>& download) {

		if (!download) return 0;

		std::lock_guard<std::mutex> lock (download->mutex);
		return download->data.size () > 0x7FFFFFFF ? 0x7FFFFFFF : (int)download->data.size ();

	}


	bool SDLSound::GetDownloadStreamInfo (const std::shared_ptr<SDLSoundDownload>& download, const char* ext, SDLSoundStreamInfo* streamInfo) {

		SDLSoundCall call;
		if (!call.entered || !download || !streamInfo) return false;

		Sound_Sample* sample = CreateDownloadSample (download, ext, NULL);
		if (!sample) return false;

		bool result = PrepareSample (sample, streamInfo);
		Sound_FreeSample (sample);

		bool complete;

		{
			std::lock_guard<std::mutex> lock (download->mutex);
			complete = download->complete;
		}

		// Measured from what had arrived, the length is the whole sound's only once nothing more will come, and a
		// stream can seek only in what has arrived
		if (!complete) {

			streamInfo->duration = 0;
			streamInfo->canSeek = false;

		}

		return result;

	}


	SDLSoundStream* SDLSound::OpenDownloadStream (const std::shared_ptr<SDLSoundDownload>& download, const char* ext) {

		SDLSoundCall call;
		if (!call.entered || !download) return NULL;

		// Measured before it opens, so no more than its decoder saw
		Sint64 arrived = GetArrived (download);

		SDLSoundDownloadReader* reader = NULL;
		Sound_Sample* sample = CreateDownloadSample (download, ext, &reader);
		if (!sample) return NULL;

		if (!PrepareSample (sample)) {

			Sound_FreeSample (sample);
			return NULL;

		}

		SDLSoundStream* stream = new SDLSoundStream ();
		stream->sample = sample;
		stream->generation = call.generation;
		stream->reader = reader;
		if (ext) stream->ext = ext;
		stream->openedLength = arrived;
		return stream;

	}


	int SDLSound::GetStreamBytesAhead (SDLSoundStream* stream) {

		// After Quit, Sound_Quit has freed the sample, and its source the reader with it
		SDLSoundCall call;
		if (!call.entered || !stream || !stream->reader || !stream->sample || stream->generation != call.generation) return -1;

		SDLSoundDownloadReader* reader = stream->reader;
		std::lock_guard<std::mutex> lock (reader->download->mutex);
		if (reader->download->complete) return -1;

		Sint64 ahead = (Sint64)reader->download->data.size () - reader->position;
		if (ahead < 0) return 0;
		return ahead > 0x7FFFFFFF ? 0x7FFFFFFF : (int)ahead;

	}


}
