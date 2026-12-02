#ifndef LIME_GRAPHICS_UTILS_IMAGE_DATA_UTIL_H
#define LIME_GRAPHICS_UTILS_IMAGE_DATA_UTIL_H


#include <graphics/Image.h>
#include <graphics/PixelFormat.h>
#include <math/ColorMatrix.h>
#include <math/Rectangle.h>
#include <math/Vector2.h>
#include <system/CFFI.h>
#include <system/Endian.h>
#include <system/System.h>
#include <utils/Bytes.h>
#include <stdint.h>


namespace lime {


	// The order of an image's fields as a flat prim takes them, one int each, which
	// src/lime/_internal/backend/native/NativeImageDataUtil.hx writes
	enum ImagePixelsField {

		IMAGE_PIXELS_WIDTH,
		IMAGE_PIXELS_HEIGHT,
		IMAGE_PIXELS_OFFSET_X,
		IMAGE_PIXELS_OFFSET_Y,
		IMAGE_PIXELS_BUFFER_WIDTH,
		IMAGE_PIXELS_BUFFER_HEIGHT,
		IMAGE_PIXELS_BITS_PER_PIXEL,
		IMAGE_PIXELS_FORMAT,
		IMAGE_PIXELS_PREMULTIPLIED,
		IMAGE_PIXELS_TRANSPARENT,
		IMAGE_PIXELS_LENGTH,
		IMAGE_PIXELS_BYTE_LENGTH,
		IMAGE_PIXELS_FIELD_COUNT

	};


	// What the operations below read of an image and its buffer, made either from an
	// Image or from the fields a flat prim is given, so that each operation sees the
	// same values either way
	struct ImagePixels {

		// The first byte of the buffer's data, whatever its view's byteOffset
		uint8_t* data;
		int length;
		int byteLength;
		int bufferWidth;
		int bufferHeight;
		int bitsPerPixel;
		PixelFormat format;
		bool premultiplied;
		bool transparent;
		int width;
		int height;
		int offsetX;
		int offsetY;

		ImagePixels (Image* image);
		ImagePixels (const int* fields, uint8_t* data);

		int Stride ();

	};


	class ImageDataUtil {


		public:

			static void ColorTransform (Image* image, Rectangle* rect, ColorMatrix* ColorMatrix);
			static void CopyChannel (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int srcChannel, int destChannel);
			static void CopyPixels (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, Image* alphaImage, Vector2* alphaPoint, bool mergeAlpha);
			static void FillRect (Image* image, Rectangle* rect, int32_t color);
			static void FloodFill (Image* image, int x, int y, int32_t color);
			static void GaussianBlur (Image* image, int width, int height, int radiusX, int radiusY, int quality, double strength, bool alphaOnly);
			static void GetPixels (Image* image, Rectangle* rect, PixelFormat format, Bytes* pixels, Endian endian = LIME_BIG_ENDIAN);
			static void Merge (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int redMultiplier, int greenMultiplier, int blueMultiplier, int alphaMultiplier);
			static void MultiplyAlpha (Image* image);
			static void Resize (Image* image, ImageBuffer* buffer, int width, int height);
			static void SetFormat (Image* image, PixelFormat format);
			static void SetPixels (Image* image, Rectangle* rect, Bytes* bytes, int offset, PixelFormat format, Endian endian);
			static int Threshold (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int operation, int32_t threshold, int32_t color, int32_t mask, bool copySource);
			static void UnmultiplyAlpha (Image* image);

			// The same operations on an image's pixels. None of them allocates on the Haxe
			// heap or lets the collector run, so they may use memory that Haxe holds
			static void ColorTransform (ImagePixels* image, Rectangle* rect, ColorMatrix* ColorMatrix);
			static void CopyChannel (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int srcChannel, int destChannel);
			static void CopyPixels (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, ImagePixels* alphaImage, Vector2* alphaPoint, bool mergeAlpha);
			static void FillRect (ImagePixels* image, Rectangle* rect, int32_t color);
			static void FloodFill (ImagePixels* image, int x, int y, int32_t color);
			static void GetPixels (ImagePixels* image, Rectangle* rect, PixelFormat format, uint8_t* pixels, Endian endian);
			static void Merge (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int redMultiplier, int greenMultiplier, int blueMultiplier, int alphaMultiplier);
			static void MultiplyAlpha (ImagePixels* image);
			static void SetFormat (ImagePixels* image, PixelFormat format);
			static void SetPixels (ImagePixels* image, Rectangle* rect, const uint8_t* bytes, int offset, PixelFormat format, Endian endian);
			static int Threshold (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int operation, int32_t threshold, int32_t color, int32_t mask, bool copySource);
			static void UnmultiplyAlpha (ImagePixels* image);


	};


	class ImageDataView {


		public:

			ImageDataView (ImagePixels* image, Rectangle* rect);

			void Clip (int x, int y, int width, int height);
			bool HasRow (int y);
			void Offset (int x, int y);
			int Row (int y);

			int x;
			int y;
			int width;
			int height;

		private:

			void __Update ();

			int byteOffset;
			ImagePixels* image;
			Rectangle rect;
			int stride;


	};


}


#endif