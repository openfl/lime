#include <graphics/format/GIF.h>
#include <system/System.h>
#include <utils/Bytes.h>
#include <string.h>


namespace lime {


	namespace {


		// Reads the encoded bytes, and gives 0 past their end, which the checks below treat as the end
		struct Reader {

			const unsigned char* data;
			int length;
			int position;

			bool Has (int count) { return position + count <= length; }
			int Byte () { return position < length ? data[position++] : 0; }
			int Short () { int low = Byte (); return low | (Byte () << 8); }
			void Skip (int count) { position += count; }

			// Skips data sub-blocks, each a length then its bytes, up to an empty one
			void SkipBlocks () {

				while (Has (1)) {

					int size = Byte ();
					if (size == 0) break;
					Skip (size);

				}

			}

		};


		// The LZW codes of the image's data sub-blocks, decoded to colour indices
		bool DecodeLZW (Reader* reader, int minimumCodeSize, unsigned char* indices, int count) {

			if (minimumCodeSize < 1 || minimumCodeSize > 11) return false;

			static const int MAX_CODES = 4096;
			unsigned short prefix[MAX_CODES];
			unsigned char suffix[MAX_CODES];
			unsigned char stack[MAX_CODES + 1];

			const int clearCode = 1 << minimumCodeSize;
			const int endCode = clearCode + 1;
			int codeSize = minimumCodeSize + 1;
			int nextCode = endCode + 1;
			int previous = -1;
			int first = 0;

			for (int i = 0; i < clearCode && i < MAX_CODES; i++) {

				prefix[i] = 0;
				suffix[i] = (unsigned char)i;

			}

			int written = 0;
			unsigned int bits = 0;
			int bitCount = 0;
			int blockLeft = 0;
			bool ended = false;

			while (written < count && !ended) {

				// The next code, least significant bit first, across sub-blocks
				while (bitCount < codeSize) {

					if (blockLeft == 0) {

						if (!reader->Has (1)) { ended = true; break; }
						blockLeft = reader->Byte ();
						if (blockLeft == 0) { ended = true; break; }

					}

					if (!reader->Has (1)) { ended = true; break; }
					bits |= (unsigned int)reader->Byte () << bitCount;
					bitCount += 8;
					blockLeft--;

				}

				if (ended) break;

				int code = bits & ((1 << codeSize) - 1);
				bits >>= codeSize;
				bitCount -= codeSize;

				if (code == clearCode) {

					codeSize = minimumCodeSize + 1;
					nextCode = endCode + 1;
					previous = -1;
					continue;

				}

				if (code == endCode) break;

				if (previous == -1) {

					if (code >= clearCode) return false;
					indices[written++] = suffix[code];
					first = code;
					previous = code;
					continue;

				}

				if (code > nextCode) return false;

				int current = code;
				int depth = 0;

				if (code == nextCode) {

					// The code being made: the previous string and its own first byte
					stack[depth++] = (unsigned char)first;
					code = previous;

				}

				while (code >= clearCode) {

					if (depth >= MAX_CODES) return false;
					stack[depth++] = suffix[code];
					code = prefix[code];

				}

				first = suffix[code];
				stack[depth++] = (unsigned char)first;

				while (depth > 0 && written < count) {

					indices[written++] = stack[--depth];

				}

				if (nextCode < MAX_CODES) {

					prefix[nextCode] = (unsigned short)previous;
					suffix[nextCode] = (unsigned char)first;
					nextCode++;

					if (nextCode == (1 << codeSize) && codeSize < 12) codeSize++;

				}

				previous = current;

			}

			// A frame whose data ends early keeps what was decoded, as browsers draw it
			return written > 0;

		}


	}


	bool GIF::Decode (Resource *resource, ImageBuffer *imageBuffer, bool decodeData) {

		Bytes* file = NULL;
		Reader reader;

		if (resource->path) {

			file = new Bytes ();
			file->ReadFile (resource->path);
			reader.data = file->b;
			reader.length = file->length;

		} else {

			reader.data = resource->data->b;
			reader.length = resource->data->length;

		}

		reader.position = 0;

		if (!reader.Has (13) || memcmp (reader.data, "GIF8", 4) != 0 || (reader.data[4] != '7' && reader.data[4] != '9') || reader.data[5] != 'a') {

			if (file) delete file;
			return false;

		}

		// Only the encoded bytes and the image's own buffer are read and written from here
		System::GCEnterBlocking ();

		reader.Skip (6);
		int width = reader.Short ();
		int height = reader.Short ();
		int flags = reader.Byte ();
		reader.Skip (2);

		const unsigned char* globalPalette = NULL;
		int globalColors = 0;

		if (flags & 0x80) {

			globalColors = 2 << (flags & 0x07);
			globalPalette = reader.data + reader.position;
			reader.Skip (globalColors * 3);

		}

		int transparentIndex = -1;
		bool decoded = false;
		bool failed = false;

		while (reader.Has (1) && !decoded && !failed) {

			int block = reader.Byte ();

			if (block == 0x21) {

				int label = reader.Byte ();

				if (label == 0xF9 && reader.Has (6)) {

					// Graphic control: whether a colour index is transparent
					int size = reader.Byte ();
					int packed = reader.Byte ();
					reader.Skip (2);
					int index = reader.Byte ();
					if (packed & 0x01) transparentIndex = index;
					reader.Skip (size - 4);

				}

				reader.SkipBlocks ();

			} else if (block == 0x2C) {

				if (!reader.Has (9)) { failed = true; break; }

				int left = reader.Short ();
				int top = reader.Short ();
				int frameWidth = reader.Short ();
				int frameHeight = reader.Short ();
				int frameFlags = reader.Byte ();

				const unsigned char* palette = globalPalette;
				int colors = globalColors;

				if (frameFlags & 0x80) {

					colors = 2 << (frameFlags & 0x07);
					palette = reader.data + reader.position;
					reader.Skip (colors * 3);

				}

				// A screen with no size is the first frame's
				if (width == 0 || height == 0) {

					width = left + frameWidth;
					height = top + frameHeight;

				}

				// A palette that runs past the end of the data leaves the position past it
				if (reader.position > reader.length || palette == NULL || frameWidth == 0 || frameHeight == 0 || width <= 0 || height <= 0) {

					failed = true;
					break;

				}

				imageBuffer->transparent = transparentIndex >= 0 || left > 0 || top > 0 || left + frameWidth < width || top + frameHeight < height;

				if (!decodeData) {

					imageBuffer->width = width;
					imageBuffer->height = height;
					decoded = true;
					break;

				}

				int minimumCodeSize = reader.Byte ();
				long long frameSize = (long long)frameWidth * frameHeight;

				if (frameSize > 0x7FFFFFFF || !imageBuffer->ResizeForDecode (width, height, 32)) {

					// Too large for its size to be held, so nothing is decoded (#2564)
					failed = true;
					break;

				}

				unsigned char* indices = new unsigned char[(size_t)frameSize];
				memset (indices, transparentIndex >= 0 ? transparentIndex : 0, (size_t)frameSize);

				if (!DecodeLZW (&reader, minimumCodeSize, indices, (int)frameSize)) {

					delete[] indices;
					failed = true;
					break;

				}

				unsigned char* pixels = imageBuffer->data->buffer->b;
				int stride = imageBuffer->Stride ();

				// What the frame doesn't cover is transparent, as Flash shows it
				for (int y = 0; y < height; y++) {

					memset (pixels + y * stride, 0, width * 4);

				}

				bool interlaced = (frameFlags & 0x40) != 0;
				int row = 0;
				int pass = 0;
				static const int passStart[] = { 0, 4, 2, 1 };
				static const int passStep[] = { 8, 8, 4, 2 };

				for (int i = 0; i < frameHeight; i++) {

					// Interlaced rows come every 8th from 0, every 8th from 4, every 4th from 2, then every 2nd from 1
					int y = i;

					if (interlaced) {

						while (pass < 4 && row >= frameHeight) {

							pass++;
							if (pass < 4) row = passStart[pass];

						}

						y = row;
						row += passStep[pass < 4 ? pass : 3];

					}

					int targetY = top + y;
					if (targetY < 0 || targetY >= height) continue;

					const unsigned char* source = indices + (size_t)i * frameWidth;
					unsigned char* target = pixels + (size_t)targetY * stride;

					for (int x = 0; x < frameWidth; x++) {

						int targetX = left + x;
						if (targetX >= width) break;

						int index = source[x];
						if (index == transparentIndex || index >= colors) continue;

						unsigned char* pixel = target + targetX * 4;
						pixel[0] = palette[index * 3];
						pixel[1] = palette[index * 3 + 1];
						pixel[2] = palette[index * 3 + 2];
						pixel[3] = 0xFF;

					}

				}

				delete[] indices;
				decoded = true;

			} else if (block == 0x3B) {

				break;

			}

			// Other bytes between blocks, as a 0 some encoders leave after the palette, are skipped, as
			// browsers and other decoders skip them

		}

		System::GCExitBlocking ();

		if (file) delete file;
		return decoded && !failed;

	}


}
