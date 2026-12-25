#ifndef LIME_MEDIA_DECODERS_SDL_SOUND_H
#define LIME_MEDIA_DECODERS_SDL_SOUND_H


#ifdef LIME_SDL3
#include <SDL3_sound/SDL_sound.h>
#else
#include "SDL_sound.h"
#endif
#include <media/AudioBuffer.h>
#include <utils/Resource.h>
#include <memory>
#include <mutex>
#include <string>
#include <vector>


namespace lime {


	struct SDLSoundStreamInfo {

		int bitsPerSample;
		bool canSeek;
		int channels;
		int duration;
		int sampleRate;

		SDLSoundStreamInfo () : bitsPerSample (0), canSeek (false), channels (0), duration (0), sampleRate (0) {}

	};


	// The bytes of a sound that is downloading, which streams read as they arrive. The download appends them on its
	// own thread while streams read them on theirs.
	struct SDLSoundDownload {

		std::mutex mutex;
		std::vector<unsigned char> data;
		// No more bytes will come, whether the download finished or failed
		bool complete;

		SDLSoundDownload () : complete (false) {}

	};


	// Where a stream of a download reads it, which SDL's stream of it owns
	struct SDLSoundDownloadReader {

		std::shared_ptr<SDLSoundDownload> download;
		Sint64 position;

		SDLSoundDownloadReader () : position (0) {}

	};


	struct SDLSoundStream {

		Sound_Sample* sample;
		// The SDL_sound it was opened in, as each Quit frees every sample
		int generation;
		// 16-bit samples decoded past the last whole frame a read gave, which the next read starts with
		std::vector<unsigned char> pending;
		// Where a stream of a download reads it, or NULL for a file or bytes
		SDLSoundDownloadReader* reader;
		// For a download: the format it was opened as, and how much had arrived when its sample opened. Its decoder
		// may take that for the length of the sound, as stb_vorbis does, so it is opened again where it ends there.
		std::string ext;
		Sint64 openedLength;
		// The samples the decoder has given since it opened or sought, which a stream opened again goes on from
		Uint64 decodedSamples;

		SDLSoundStream () : sample (NULL), generation (0), reader (NULL), openedLength (0), decodedSamples (0) {}

	};


	class SDLSound {


		public:

			static bool Decode (Resource *resource, AudioBuffer *audioBuffer);
			static bool GetStreamInfo (Resource *resource, SDLSoundStreamInfo *streamInfo);
			static SDLSoundStream* OpenStream (Resource *resource);
			static int ReadStream (SDLSoundStream *stream, unsigned char *buffer, int length);
			static bool RewindStream (SDLSoundStream *stream);
			static bool SeekStream (SDLSoundStream *stream, int ms);
			static void CloseStream (SDLSoundStream *stream);

			// A download's bytes: those that have arrived are decoded, and a decoder that measures the sound
			// measures only them, so a stream's length is not known until the download is complete. ext names
			// the format when its bytes don't, as an MP3's don't, or is NULL.
			static void AppendDownload (const std::shared_ptr<SDLSoundDownload>& download, const unsigned char* data, int length);
			static void CompleteDownload (const std::shared_ptr<SDLSoundDownload>& download);
			static int GetDownloadLength (const std::shared_ptr<SDLSoundDownload>& download);
			static bool GetDownloadStreamInfo (const std::shared_ptr<SDLSoundDownload>& download, const char* ext, SDLSoundStreamInfo* streamInfo);
			static SDLSoundStream* OpenDownloadStream (const std::shared_ptr<SDLSoundDownload>& download, const char* ext);
			// The bytes of a stream's download that have arrived past where its decoder reads, or -1 for a stream of a
			// file, bytes or a complete download, which has no more to wait for
			static int GetStreamBytesAhead (SDLSoundStream* stream);

			// Initializes SDL_sound, again after Quit for a later application
			static bool Init ();
			// Waits for calls under way, refuses later ones, then quits SDL_sound
			static void Quit ();


	};


}


#endif
