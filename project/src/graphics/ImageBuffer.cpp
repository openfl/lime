#include <graphics/ImageBuffer.h>
#include <system/System.h>
#include <system/ValuePointer.h>
#include <limits.h>


namespace lime {


	static int id_bitsPerPixel;
	static int id_data;
	static int id_format;
	static int id_height;
	static int id_premultiplied;
	static int id_transparent;
	static int id_width;
	static bool init = false;

	#ifndef LIME_HASHLINK
	// hxcpp gives an allocation of 4000 bytes or more memory of its own, which no
	// collector of its moves. A smaller one comes from one of its blocks, which the
	// moving collector (HXCPP_GC_MOVING, set by the application's build) can move
	// it out of while native code writes it. A block is at most 64 KB, so pixels of
	// that size or more can't be in one, whatever size hxcpp starts at. Neko's
	// collector moves nothing.
	static const int HAXE_PIXELS_MIN_SIZE = 65536;
	#endif


	ImageBuffer::ImageBuffer (value imageBuffer) {

		if (!init) {

			id_bitsPerPixel = val_id ("bitsPerPixel");
			id_transparent = val_id ("transparent");
			id_data = val_id ("data");
			id_width = val_id ("width");
			id_height = val_id ("height");
			id_format = val_id ("format");
			id_premultiplied = val_id ("premultiplied");
			init = true;

		}

		#ifndef LIME_HASHLINK
		handle = imageBuffer;
		pixels = 0;
		#endif

		if (!val_is_null (imageBuffer)) {

			width = val_int (val_field (imageBuffer, id_width));
			height = val_int (val_field (imageBuffer, id_height));
			bitsPerPixel = val_int (val_field (imageBuffer, id_bitsPerPixel));
			format = (PixelFormat)val_int (val_field (imageBuffer, id_format));
			transparent = val_bool (val_field (imageBuffer, id_transparent));
			premultiplied = val_bool (val_field (imageBuffer, id_premultiplied));
			data = new ArrayBufferView (val_field (imageBuffer, id_data));

		} else {

			width = 0;
			height = 0;
			bitsPerPixel = 32;
			format = RGBA32;
			data = 0;
			premultiplied = false;
			transparent = false;

		}

	}


	ImageBuffer::~ImageBuffer () {

		if (data) {

			delete data;

		}

		#ifndef LIME_HASHLINK
		if (pixels) {

			delete pixels;

		}
		#endif

	}


	void ImageBuffer::Blit (const unsigned char *data, int x, int y, int width, int height) {

		if (x < 0 || x + width > this->width || y < 0 || y + height > this->height) {

			return;

		}

		int stride = Stride ();
		unsigned char *bytes = this->data->buffer->b;

		for (int i = 0; i < height; i++) {

			memcpy (&bytes[(i + y) * this->width + x], &data[i * width], stride);

		}

	}


	void ImageBuffer::Resize (int width, int height, int bitsPerPixel) {

		this->bitsPerPixel = bitsPerPixel;
		this->width = width;
		this->height = height;

		int stride = Stride ();

		if (!this->data) {

			//this->data = new ArrayBufferView (height * stride);

		} else {

			this->data->Resize (height * stride);

		}

	}


	bool ImageBuffer::ResizeForDecode (int width, int height, int bitsPerPixel) {

		// A size an int can't hold wrapped, so the decoder wrote its rows past the
		// end of a buffer made for the wrapped size (#2564)
		long long size = (long long)width * height * (((bitsPerPixel + 3) & ~0x3) >> 3);
		if (width < 0 || height < 0 || size > INT_MAX) return false;

		#ifndef LIME_HASHLINK
		if (data && width > 0 && height > 0 && size >= HAXE_PIXELS_MIN_SIZE) {

			// Haxe objects are read, and the Haxe heap allocated from, outside a
			// blocking region. The root keeps the memory while the pixels are
			// written, and until Value () has put it in the image it returns.
			int depth = System::GCLeaveBlocking ();

			value memory = data->Allocate (val_field (handle, id_data), (int)size);

			if (memory) {

				if (pixels) delete pixels;
				pixels = new ValuePointer (memory);

			}

			System::GCReturnBlocking (depth);

			if (memory) {

				this->bitsPerPixel = bitsPerPixel;
				this->width = width;
				this->height = height;
				return true;

			}

		}
		#endif

		// A HashLink image's Bytes is the collector's, and Resize gives it the
		// collector's memory too
		Resize (width, height, bitsPerPixel);
		return true;

	}


	int ImageBuffer::Stride () {

		return width * (((bitsPerPixel + 3) & ~0x3) >> 3);

	}


	value ImageBuffer::Value () {

		return Value (alloc_empty_object ());

	}


	value ImageBuffer::Value (value imageBuffer) {

		if (!init) {

			id_bitsPerPixel = val_id ("bitsPerPixel");
			id_transparent = val_id ("transparent");
			id_data = val_id ("data");
			id_width = val_id ("width");
			id_height = val_id ("height");
			id_format = val_id ("format");
			id_premultiplied = val_id ("premultiplied");
			init = true;

		}

		alloc_field (imageBuffer, id_width, alloc_int (width));
		alloc_field (imageBuffer, id_height, alloc_int (height));
		alloc_field (imageBuffer, id_bitsPerPixel, alloc_int (bitsPerPixel));
		alloc_field (imageBuffer, id_data, data ? data->Value (val_field (imageBuffer, id_data)) : alloc_null ());
		alloc_field (imageBuffer, id_transparent, alloc_bool (transparent));
		alloc_field (imageBuffer, id_format, alloc_int (format));
		alloc_field (imageBuffer, id_premultiplied, alloc_bool (premultiplied));
		return imageBuffer;

	}


}