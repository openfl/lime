#include "media/SDLSound.h"
#include <limits.h>
#include <system/Mutex.h>
#include <system/System.h>


namespace lime {


	// Calls into SDL_sound register here, so Quit can wait for the ones under
	// way and refuse later ones before Sound_Quit frees every sample: the
	// stream thread may be decoding when the application exits.
	static Mutex sdlSoundMutex;
	static bool sdlSoundQuit = false;
	// Before Init, Sound_NewSample fails without closing the SDL_RWops it is given, which kept a file open (#2546)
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

		Sound_AudioInfo want = {};
		want.format = AUDIO_S16SYS;
		want.channels = 0;
		want.rate = 0;

		SDL_RWops* rw = NULL;
		const char* format = NULL;
		const char* ext = NULL;

		if (resource->path) {

			rw = SDL_RWFromFile (resource->path, "rb");

			if (rw) {

				// A file can be named without its extension, or with another format's
				Uint8 header[20];
				Uint32 length = (Uint32)SDL_RWread (rw, header, 1, sizeof (header));
				SDL_RWseek (rw, 0, RW_SEEK_SET);
				format = GuessExtension (header, length);

			}

			ext = SDL_strrchr (resource->path, '.');
			if (ext) ext++;

		} else {

			const Uint8* bytes = reinterpret_cast<const Uint8*> (resource->data->b);
			const Uint32 length = static_cast<Uint32> (resource->data->length);
			rw = SDL_RWFromConstMem (bytes, length);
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

		const Sound_AudioInfo& actual = sample->actual;
		const Sound_AudioInfo& output = sample->desired.format ? sample->desired : sample->actual;
		int bitsPerSample = SDL_AUDIO_BITSIZE (output.format);

		if (bitsPerSample <= 0) {

			bitsPerSample = SDL_AUDIO_BITSIZE (AUDIO_S16SYS);

		}

		if (output.channels < 1 || output.channels > 2 || output.rate <= 0 || bitsPerSample <= 0) {

			printf ("SDL_sound: unsupported stream format (channels=%d, rate=%d, bits=%d)\n", output.channels, output.rate, bitsPerSample);
			return false;

		}

		Uint32 decodeBufferSize = AlignBufferSize (SDL_SOUND_BUFFER_SIZE, output.channels * (bitsPerSample / 8));

		if (decodeBufferSize != sample->buffer_size && !Sound_SetBufferSize (sample, decodeBufferSize)) {

			printf ("SDL_sound: %s\n", Sound_GetError ());
			return false;

		}

		if (streamInfo) {

			streamInfo->bitsPerSample = bitsPerSample;
			streamInfo->canSeek = ((sample->flags & SOUND_SAMPLEFLAG_CANSEEK) != 0);
			streamInfo->channels = output.channels;
			streamInfo->duration = Sound_GetDuration (sample);
			streamInfo->sampleRate = output.rate;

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

			SDL_RWops* rw = SDL_RWFromFile (resource->path, "rb");
			if (!rw) return 0;
			Sint64 size = SDL_RWsize (rw);
			SDL_RWclose (rw);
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

			Uint64 required = (Uint64)total + decoded;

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

					newCapacity = (int)decoded;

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
			memcpy (output + total, sample->buffer, decoded);
			total += (int)decoded;

		}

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


	int SDLSound::ReadStream (SDLSoundStream* stream, unsigned char* buffer, int length) {

		SDLSoundCall call;
		if (!call.entered) return -1;

		if (!stream || !stream->sample || stream->generation != call.generation || !buffer || length <= 0) {

			return -1;

		}

		Sound_Sample* sample = stream->sample;
		const Sound_AudioInfo& output = sample->desired.format ? sample->desired : sample->actual;
		int bitsPerSample = SDL_AUDIO_BITSIZE (output.format);

		if (bitsPerSample <= 0) {

			bitsPerSample = SDL_AUDIO_BITSIZE (AUDIO_S16SYS);

		}

		int frameSize = output.channels * (bitsPerSample / 8);

		// SDL_sound decodes whole sample frames only (a converting stream refuses a partial one, and that error
		// ends the sample), so a request too short for one frame reads nothing rather than asking for a partial one
		if (frameSize > 0 && length < frameSize) {

			return 0;

		}

		Uint32 decodeBufferSize = AlignBufferSize ((Uint32)length, frameSize);

		// SDL_sound decodes into the sample's own buffer, and only the copy out
		// writes Haxe memory, so the collector can run while it decodes
		System::GCEnterBlocking ();
		bool sized = (decodeBufferSize == sample->buffer_size || Sound_SetBufferSize (sample, decodeBufferSize));
		Uint32 decoded = sized ? Sound_Decode (sample) : 0;
		System::GCExitBlocking ();

		if (!sized) {

			printf ("SDL_sound stream error: %s\n", Sound_GetError ());
			return -1;

		}

		if (sample->flags & SOUND_SAMPLEFLAG_ERROR) {

			printf ("SDL_sound stream error: %s\n", Sound_GetError ());
			return -1;

		}

		if (decoded == 0) {

			if (sample->flags & SOUND_SAMPLEFLAG_EOF) {

				return 0;

			}

			printf ("SDL_sound stream error: decode stopped before EOF\n");
			return -1;

		}

		memcpy (buffer, sample->buffer, decoded);
		return (int)decoded;

	}


	bool SDLSound::RewindStream (SDLSoundStream* stream) {

		SDLSoundCall call;
		if (!call.entered) return false;

		if (!stream || !stream->sample || stream->generation != call.generation) {

			return false;

		}

		System::GCEnterBlocking ();
		bool rewound = (Sound_Rewind (stream->sample) != 0);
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


}
