#include <media/containers/WAV.h>
#include <system/System.h>
#include <limits.h>
#include <stdint.h>
#include <string.h>


namespace lime {


	// RIFF pads a chunk with an odd size to an even length
	inline uint64_t paddedChunkSize (unsigned int size) {

		return (uint64_t)size + (size & 1);

	}


	inline bool isChunk (const char* id, const char* name) {

		return id[0] == name[0] && id[1] == name[1] && id[2] == name[2] && id[3] == name[3];

	}


	// Where the WAV is read from, a file or bytes, read at an offset only within its size
	class WAVSource {

		public:

			WAVSource (Resource* resource) : bytes (NULL), file (NULL), size (0) {

				if (resource->path) {

					file = lime::fopen (resource->path, "rb");

					if (file && lime::fseek (file, 0, SEEK_END) == 0) {

						long int end = lime::ftell (file);
						size = (end > 0) ? (uint64_t)end : 0;

					}

				} else if (resource->data && resource->data->b) {

					bytes = resource->data->b;
					size = (uint64_t)resource->data->length;

				}

			}

			~WAVSource () {

				if (file) lime::fclose (file);

			}

			bool Read (uint64_t offset, void* dest, uint64_t length) {

				if (offset > size || length > size - offset) return false;

				if (bytes) {

					memcpy (dest, bytes + offset, (size_t)length);
					return true;

				}

				if (!file || offset > (uint64_t)LONG_MAX) return false;
				if (lime::fseek (file, (long int)offset, SEEK_SET) != 0) return false;
				return length == 0 || lime::fread (dest, (size_t)length, 1, file) == 1;

			}

			unsigned char* bytes;
			FILE_HANDLE* file;
			uint64_t size;

	};


	// Takes the top 16 bits of each 24-bit sample, as no OpenAL format plays 24-bit (#2532)
	static void convert24To16 (unsigned char* data, uint64_t samples) {

		for (uint64_t i = 0; i < samples; i++) {

			data[i * 2] = data[i * 3 + 1];
			data[i * 2 + 1] = data[i * 3 + 2];

		}

	}


	// Each chunk's size is checked against what is left, with offsets of 64 bits, so a damaged or cut off WAV
	// fails to decode, and nothing is read, or made room for, past its end (#2535)
	bool WAV::Decode (Resource *resource, AudioBuffer *audioBuffer) {

		WAVSource source (resource);
		RIFF_Header riff_header;
		WAVE_Format wave_format;
		WAVE_Data chunk;

		if (!source.Read (0, &riff_header, sizeof (RIFF_Header)) || !isChunk (riff_header.chunkID, "RIFF") || !isChunk (riff_header.format, "WAVE")) {

			return false;

		}

		uint64_t position = sizeof (RIFF_Header);
		bool foundFormat = false;

		while (source.Read (position, &chunk, sizeof (WAVE_Data))) {

			uint64_t body = position + sizeof (WAVE_Data);

			if (isChunk (chunk.subChunkID, "fmt ")) {

				// The format chunk can be longer than WAVE_Format, never shorter
				if (chunk.subChunkSize < sizeof (WAVE_Format) - sizeof (WAVE_Data) || !source.Read (position, &wave_format, sizeof (WAVE_Format))) {

					LOG_SOUND ("Invalid Wave Format!\n");
					return false;

				}

				foundFormat = true;

			} else if (isChunk (chunk.subChunkID, "data")) {

				if (!foundFormat) {

					LOG_SOUND ("Invalid Wav Data Header!\n");
					return false;

				}

				int channels = wave_format.numChannels;
				int bits = wave_format.bitsPerSample;

				if (channels <= 0 || bits <= 0 || bits % 8 != 0 || wave_format.sampleRate == 0) {

					return false;

				}

				// A data chunk said to be longer than the file, as a recording cut short leaves, is what is there
				uint64_t length = chunk.subChunkSize;
				if (length > source.size - body) length = source.size - body;

				// Whole frames only
				uint64_t frameSize = (uint64_t)channels * (bits / 8);
				length -= length % frameSize;

				if (length > (uint64_t)INT_MAX || !audioBuffer->data->TryResize ((int)length)) {

					return false;

				}

				if (!source.Read (body, audioBuffer->data->buffer->b, length)) {

					LOG_SOUND ("error loading WAVE data into struct!\n");
					return false;

				}

				if (bits == 24) {

					uint64_t samples = length / 3;
					convert24To16 (audioBuffer->data->buffer->b, samples);
					audioBuffer->data->Resize ((int)(samples * 2));
					bits = 16;

				}

				audioBuffer->sampleRate = (int)wave_format.sampleRate;
				audioBuffer->channels = channels;
				audioBuffer->bitsPerSample = bits;
				return true;

			}

			// Always forward, as the size is unsigned and the offset 64 bits
			position = body + paddedChunkSize (chunk.subChunkSize);

		}

		return false;

	}


}
