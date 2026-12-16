#include <graphics/utils/ImageDataUtil.h>
#include <math/color/RGBA.h>
#include <utils/QuickVec.h>
#include <math.h>


namespace lime {


	ImagePixels::ImagePixels (Image* image) {

		ImageBuffer* buffer = image->buffer;
		ArrayBufferView* view = buffer ? buffer->data : 0;

		// From the view's start in its buffer, not the buffer's (#2642)
		data = (view && view->buffer) ? (uint8_t*)view->buffer->b + view->byteOffset : 0;
		length = view ? view->length : 0;
		byteLength = view ? view->byteLength : 0;
		bufferWidth = buffer ? buffer->width : 0;
		bufferHeight = buffer ? buffer->height : 0;
		bitsPerPixel = buffer ? buffer->bitsPerPixel : 32;
		format = buffer ? buffer->format : RGBA32;
		premultiplied = buffer ? buffer->premultiplied : false;
		transparent = buffer ? buffer->transparent : false;
		width = image->width;
		height = image->height;
		offsetX = image->offsetX;
		offsetY = image->offsetY;

	}


	ImagePixels::ImagePixels (const int* fields, uint8_t* data) {

		this->data = data;
		length = fields[IMAGE_PIXELS_LENGTH];
		byteLength = fields[IMAGE_PIXELS_BYTE_LENGTH];
		bufferWidth = fields[IMAGE_PIXELS_BUFFER_WIDTH];
		bufferHeight = fields[IMAGE_PIXELS_BUFFER_HEIGHT];
		bitsPerPixel = fields[IMAGE_PIXELS_BITS_PER_PIXEL];
		format = (PixelFormat)fields[IMAGE_PIXELS_FORMAT];
		premultiplied = fields[IMAGE_PIXELS_PREMULTIPLIED] != 0;
		transparent = fields[IMAGE_PIXELS_TRANSPARENT] != 0;
		width = fields[IMAGE_PIXELS_WIDTH];
		height = fields[IMAGE_PIXELS_HEIGHT];
		offsetX = fields[IMAGE_PIXELS_OFFSET_X];
		offsetY = fields[IMAGE_PIXELS_OFFSET_Y];

	}


	int ImagePixels::Stride () {

		// As ImageBuffer::Stride ()
		return bufferWidth * (((bitsPerPixel + 3) & ~0x3) >> 3);

	}


	void ImageDataUtil::ColorTransform (Image* image, Rectangle* rect, ColorMatrix* colorMatrix) {

		ImagePixels _image (image);
		ColorTransform (&_image, rect, colorMatrix);

	}


	void ImageDataUtil::ColorTransform (ImagePixels* image, Rectangle* rect, ColorMatrix* colorMatrix) {

		PixelFormat format = image->format;
		bool premultiplied = image->premultiplied;
		uint8_t* data = image->data;

		ImageDataView dataView = ImageDataView (image, rect);

		// Locals, not globals: two threads transforming images at once must not share the tables
		unsigned char alphaTable[256];
		unsigned char redTable[256];
		unsigned char greenTable[256];
		unsigned char blueTable[256];

		colorMatrix->GetAlphaTable (alphaTable);
		colorMatrix->GetRedTable (redTable);
		colorMatrix->GetGreenTable (greenTable);
		colorMatrix->GetBlueTable (blueTable);

		int row, offset;
		RGBA pixel;

		for (int y = 0; y < dataView.height; y++) {

			row = dataView.Row (y);

			for (int x = 0; x < dataView.width; x++) {

				offset = row + (x * 4);

				pixel.ReadUInt8 (data, offset, format, premultiplied, LIME_BIG_ENDIAN);
				pixel.Set (redTable[pixel.r], greenTable[pixel.g], blueTable[pixel.b], alphaTable[pixel.a]);
				pixel.WriteUInt8 (data, offset, format, premultiplied);

			}

		}

	}


	void ImageDataUtil::CopyChannel (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int srcChannel, int destChannel) {

		ImagePixels _image (image);
		ImagePixels _sourceImage (sourceImage);
		CopyChannel (&_image, &_sourceImage, sourceRect, destPoint, srcChannel, destChannel);

	}


	void ImageDataUtil::CopyChannel (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int srcChannel, int destChannel) {

		uint8_t* srcData = sourceImage->data;
		uint8_t* destData = image->data;

		ImageDataView srcView = ImageDataView (sourceImage, sourceRect);
		Rectangle destRect = Rectangle (destPoint->x, destPoint->y, srcView.width, srcView.height);
		ImageDataView destView = ImageDataView (image, &destRect);

		PixelFormat srcFormat = sourceImage->format;
		PixelFormat destFormat = image->format;
		bool srcPremultiplied = sourceImage->premultiplied;
		bool destPremultiplied = image->premultiplied;

		int srcPosition, destPosition;
		RGBA srcPixel, destPixel;
		unsigned char value = 0;

		for (int y = 0; y < destView.height; y++) {

			srcPosition = srcView.Row (y);
			destPosition = destView.Row (y);

			for (int x = 0; x < destView.width; x++) {

				srcPixel.ReadUInt8 (srcData, srcPosition, srcFormat, srcPremultiplied, LIME_BIG_ENDIAN);
				destPixel.ReadUInt8 (destData, destPosition, destFormat, destPremultiplied, LIME_BIG_ENDIAN);

				switch (srcChannel) {

					case 0: value = srcPixel.r; break;
					case 1: value = srcPixel.g; break;
					case 2: value = srcPixel.b; break;
					case 3: value = srcPixel.a; break;

				}

				switch (destChannel) {

					case 0: destPixel.r = value; break;
					case 1: destPixel.g = value; break;
					case 2: destPixel.b = value; break;
					case 3: destPixel.a = value; break;

				}

				destPixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

				srcPosition += 4;
				destPosition += 4;

			}

		}

	}


	void ImageDataUtil::CopyPixels (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, Image* alphaImage, Vector2* alphaPoint, bool mergeAlpha) {

		ImagePixels _image (image);
		ImagePixels _sourceImage (sourceImage);

		if (alphaImage) {

			ImagePixels _alphaImage (alphaImage);
			CopyPixels (&_image, &_sourceImage, sourceRect, destPoint, &_alphaImage, alphaPoint, mergeAlpha);

		} else {

			CopyPixels (&_image, &_sourceImage, sourceRect, destPoint, 0, alphaPoint, mergeAlpha);

		}

	}


	void ImageDataUtil::CopyPixels (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, ImagePixels* alphaImage, Vector2* alphaPoint, bool mergeAlpha) {

		uint8_t* sourceData = sourceImage->data;
		uint8_t* destData = image->data;

		if (!sourceData || !destData) return;

		ImageDataView sourceView = ImageDataView (sourceImage, sourceRect);
		Rectangle destRect = Rectangle (destPoint->x, destPoint->y, sourceView.width, sourceView.height);
		ImageDataView destView = ImageDataView (image, &destRect);

		PixelFormat sourceFormat = sourceImage->format;
		PixelFormat destFormat = image->format;

		int sourcePosition, destPosition;
		float sourceAlpha, destAlpha, oneMinusSourceAlpha, blendAlpha;
		RGBA sourcePixel, destPixel;

		bool sourcePremultiplied = sourceImage->premultiplied;
		bool destPremultiplied = image->premultiplied;
		int sourceBytesPerPixel = sourceImage->bitsPerPixel / 8;
		int destBytesPerPixel = image->bitsPerPixel / 8;

		bool useAlphaImage = (alphaImage && alphaImage->transparent);
		bool blend = (mergeAlpha || (useAlphaImage && !image->transparent) || (!mergeAlpha && !image->transparent && sourceImage->transparent));

		if (!useAlphaImage) {

			if (blend) {

				for (int y = 0; y < destView.height; y++) {

					sourcePosition = sourceView.Row (y);
					destPosition = destView.Row (y);

					for (int x = 0; x < destView.width; x++) {

						sourcePixel.ReadUInt8 (sourceData, sourcePosition, sourceFormat, sourcePremultiplied, LIME_BIG_ENDIAN);

						// An opaque pixel blends to itself, and a transparent one leaves
						// the destination as it is, so only the others are blended
						if (sourcePixel.a == 0xFF) {

							sourcePixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

						} else if (sourcePixel.a != 0) {

							destPixel.ReadUInt8 (destData, destPosition, destFormat, destPremultiplied, LIME_BIG_ENDIAN);

							sourceAlpha = sourcePixel.a / 255.0;
							destAlpha = destPixel.a / 255.0;
							oneMinusSourceAlpha = 1 - sourceAlpha;
							blendAlpha = sourceAlpha + (destAlpha * oneMinusSourceAlpha);

							destPixel.r = __clamp[int (0.5 + (sourcePixel.r * sourceAlpha + destPixel.r * destAlpha * oneMinusSourceAlpha) / blendAlpha)];
							destPixel.g = __clamp[int (0.5 + (sourcePixel.g * sourceAlpha + destPixel.g * destAlpha * oneMinusSourceAlpha) / blendAlpha)];
							destPixel.b = __clamp[int (0.5 + (sourcePixel.b * sourceAlpha + destPixel.b * destAlpha * oneMinusSourceAlpha) / blendAlpha)];
							destPixel.a = __clamp[int (0.5 + blendAlpha * 255.0)];

							destPixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

						}

						sourcePosition += 4;
						destPosition += 4;

					}

				}

			} else if (sourceFormat == destFormat && sourcePremultiplied == destPremultiplied && sourceBytesPerPixel == destBytesPerPixel) {

				for (int y = 0; y < destView.height; y++) {

					sourcePosition = sourceView.Row (y);
					destPosition = destView.Row (y);

					memcpy (&destData[destPosition], &sourceData[sourcePosition], destView.width * destBytesPerPixel);

				}

			} else {

				for (int y = 0; y < destView.height; y++) {

					sourcePosition = sourceView.Row (y);
					destPosition = destView.Row (y);

					for (int x = 0; x < destView.width; x++) {

						sourcePixel.ReadUInt8 (sourceData, sourcePosition, sourceFormat, sourcePremultiplied, LIME_BIG_ENDIAN);
						sourcePixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

						sourcePosition += 4;
						destPosition += 4;

					}

				}

			}

		} else {

			uint8_t* alphaData = alphaImage->data;
			PixelFormat alphaFormat = alphaImage->format;
			bool alphaPremultiplied = alphaImage->premultiplied;
			int alphaPosition;
			RGBA alphaPixel;

			// alphaPoint is the point in the alpha image at the corner of sourceRect
			Rectangle alphaRect = alphaPoint ? Rectangle (alphaPoint->x, alphaPoint->y, sourceView.width, sourceView.height) : Rectangle (0, 0, sourceView.width, sourceView.height);
			ImageDataView alphaView = ImageDataView (alphaImage, &alphaRect);

			destView.Clip (destPoint->x, destPoint->y, alphaView.width, alphaView.height);

			if (blend) {

				for (int y = 0; y < destView.height; y++) {

					sourcePosition = sourceView.Row (y);
					destPosition = destView.Row (y);
					alphaPosition = alphaView.Row (y);

					for (int x = 0; x < destView.width; x++) {

						sourcePixel.ReadUInt8 (sourceData, sourcePosition, sourceFormat, sourcePremultiplied, LIME_BIG_ENDIAN);
						destPixel.ReadUInt8 (destData, destPosition, destFormat, destPremultiplied, LIME_BIG_ENDIAN);
						alphaPixel.ReadUInt8 (alphaData, alphaPosition, alphaFormat, false, LIME_BIG_ENDIAN);

						sourceAlpha = (alphaPixel.a / 255.0) * (sourcePixel.a / 255.0);

						if (sourceAlpha > 0) {

							destAlpha = destPixel.a / 255.0;
							oneMinusSourceAlpha = 1 - sourceAlpha;
							blendAlpha = sourceAlpha + (destAlpha * oneMinusSourceAlpha);

							destPixel.r = __clamp[int (0.5 + (sourcePixel.r * sourceAlpha + destPixel.r * destAlpha * oneMinusSourceAlpha) / blendAlpha)];
							destPixel.g = __clamp[int (0.5 + (sourcePixel.g * sourceAlpha + destPixel.g * destAlpha * oneMinusSourceAlpha) / blendAlpha)];
							destPixel.b = __clamp[int (0.5 + (sourcePixel.b * sourceAlpha + destPixel.b * destAlpha * oneMinusSourceAlpha) / blendAlpha)];
							destPixel.a = __clamp[int (0.5 + blendAlpha * 255.0)];

							destPixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

						}

						sourcePosition += 4;
						destPosition += 4;
						alphaPosition += 4;

					}

				}

			} else {

				for (int y = 0; y < destView.height; y++) {

					sourcePosition = sourceView.Row (y);
					destPosition = destView.Row (y);
					alphaPosition = alphaView.Row (y);

					for (int x = 0; x < destView.width; x++) {

						sourcePixel.ReadUInt8 (sourceData, sourcePosition, sourceFormat, sourcePremultiplied, LIME_BIG_ENDIAN);
						alphaPixel.ReadUInt8 (alphaData, alphaPosition, alphaFormat, false, LIME_BIG_ENDIAN);

						sourcePixel.a = int (0.5 + (sourcePixel.a * (alphaPixel.a / 255.0)));
						sourcePixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

						sourcePosition += 4;
						destPosition += 4;
						alphaPosition += 4;

					}

				}

			}

		}

	}


	void ImageDataUtil::FillRect (Image* image, Rectangle* rect, int32_t color) {

		ImagePixels _image (image);
		FillRect (&_image, rect, color);

	}


	void ImageDataUtil::FillRect (ImagePixels* image, Rectangle* rect, int32_t color) {

		uint8_t* data = image->data;
		PixelFormat format = image->format;
		bool premultiplied = image->premultiplied;
		RGBA fillColor (color);

		// Only when the image is its whole buffer, and premultiplying would leave
		// the colour as it is, is the result the same as the loop below
		bool wholeBuffer = image->offsetX == 0 && image->offsetY == 0 && image->width == image->bufferWidth && image->height == image->bufferHeight;

		if (wholeBuffer && rect->x == 0 && rect->y == 0 && rect->width == image->width && rect->height == image->height && (!premultiplied || fillColor.a == 0xFF || fillColor.a == 0)) {

			if (fillColor.a == fillColor.r && fillColor.r == fillColor.g && fillColor.g == fillColor.b) {

				memset (data, fillColor.a, image->byteLength);
				return;

			}

		}

		ImageDataView dataView = ImageDataView (image, rect);
		int row;

		if (premultiplied) fillColor.MultiplyAlpha ();

		for (int y = 0; y < dataView.height; y++) {

			row = dataView.Row (y);

			for (int x = 0; x < dataView.width; x++) {

				fillColor.WriteUInt8 (data, row + (x * 4), format, false);

			}

		}

	}


	void ImageDataUtil::FloodFill (Image* image, int x, int y, int32_t color) {

		ImagePixels _image (image);
		FloodFill (&_image, x, y, color);

	}


	void ImageDataUtil::FloodFill (ImagePixels* image, int x, int y, int32_t color) {

		// A start point outside the image changes nothing, as with setPixel32
		if (x < 0 || y < 0 || x >= image->width || y >= image->height) return;

		uint8_t* data = image->data;
		PixelFormat format = image->format;
		bool premultiplied = image->premultiplied;
		bool transparent = image->transparent;

		// Within the image's own part of the buffer, whose rows are stride long
		int stride = image->Stride ();
		int originX = image->offsetX;
		int originY = image->offsetY;

		RGBA fillColor (color);

		if (!transparent) fillColor.a = 0xFF;
		if (premultiplied) fillColor.MultiplyAlpha ();

		// Pixels are compared as they are stored, so that a fill colour
		// premultiplied to the same bytes as the start isn't taken for it
		int position = (y + originY) * stride + (x + originX) * 4;
		RGBA hitColor;
		hitColor.ReadUInt8 (data, position, format, false, LIME_BIG_ENDIAN);
		if (!transparent) hitColor.a = 0xFF;

		if (fillColor == hitColor) return;

		// The start pixel, then each pixel joined to a filled one by an edge
		fillColor.WriteUInt8 (data, position, format, false);

		int dx[4] = { 0, -1, 1, 0 };
		int dy[4] = { -1, 0, 0, 1 };

		QuickVec<int> queue = QuickVec<int> ();
		queue.push_back (x);
		queue.push_back (y);

		int curPointX, curPointY, i, nextPointX, nextPointY, nextPointOffset;
		RGBA readColor;

		while (queue.size () > 0) {

			curPointY = queue.qpop ();
			curPointX = queue.qpop ();

			for (i = 0; i < 4; i++) {

				nextPointX = curPointX + dx[i];
				nextPointY = curPointY + dy[i];

				if (nextPointX < 0 || nextPointY < 0 || nextPointX >= image->width || nextPointY >= image->height) {

					continue;

				}

				nextPointOffset = (nextPointY + originY) * stride + (nextPointX + originX) * 4;
				readColor.ReadUInt8 (data, nextPointOffset, format, false, LIME_BIG_ENDIAN);
				if (!transparent) readColor.a = 0xFF;

				if (readColor == hitColor) {

					fillColor.WriteUInt8 (data, nextPointOffset, format, false);

					queue.push_back (nextPointX);
					queue.push_back (nextPointY);

				}

			}

		}

	}


	// The tables of StackBlur.hx: for a radius, a sum of radius * 2 + 1 values is
	// multiplied by the first and shifted right by the second, which divides it
	static const int gaussianBlurMulTable[257] = {
		1, 171, 205, 293, 57, 373, 79, 137, 241, 27, 391, 357, 41, 19, 283, 265, 497, 469, 443, 421, 25, 191, 365, 349,
		335, 161, 155, 149, 9, 278, 269, 261, 505, 245, 475, 231, 449, 437, 213, 415, 405, 395, 193, 377, 369, 361, 353, 345,
		169, 331, 325, 319, 313, 307, 301, 37, 145, 285, 281, 69, 271, 267, 263, 259, 509, 501, 493, 243, 479, 118, 465, 459,
		113, 446, 55, 435, 429, 423, 209, 413, 51, 403, 199, 393, 97, 3, 379, 375, 371, 367, 363, 359, 355, 351, 347, 43,
		85, 337, 333, 165, 327, 323, 5, 317, 157, 311, 77, 305, 303, 75, 297, 294, 73, 289, 287, 71, 141, 279, 277, 275,
		68, 135, 67, 133, 33, 262, 260, 129, 511, 507, 503, 499, 495, 491, 61, 121, 481, 477, 237, 235, 467, 232, 115, 457,
		227, 451, 7, 445, 221, 439, 218, 433, 215, 427, 425, 211, 419, 417, 207, 411, 409, 203, 202, 401, 399, 396, 197, 49,
		389, 387, 385, 383, 95, 189, 47, 187, 93, 185, 23, 183, 91, 181, 45, 179, 89, 177, 11, 175, 87, 173, 345, 343,
		341, 339, 337, 21, 167, 83, 331, 329, 327, 163, 81, 323, 321, 319, 159, 79, 315, 313, 39, 155, 309, 307, 153, 305,
		303, 151, 75, 299, 149, 37, 295, 147, 73, 291, 145, 289, 287, 143, 285, 71, 141, 281, 35, 279, 139, 69, 275, 137,
		273, 17, 271, 135, 269, 267, 133, 265, 33, 263, 131, 261, 130, 259, 129, 257, 1
	};

	static const int gaussianBlurShgTable[257] = {
		0, 9, 10, 11, 9, 12, 10, 11, 12, 9, 13, 13, 10, 9, 13, 13, 14, 14, 14, 14, 10, 13, 14, 14,
		14, 13, 13, 13, 9, 14, 14, 14, 15, 14, 15, 14, 15, 15, 14, 15, 15, 15, 14, 15, 15, 15, 15, 15,
		14, 15, 15, 15, 15, 15, 15, 12, 14, 15, 15, 13, 15, 15, 15, 15, 16, 16, 16, 15, 16, 14, 16, 16,
		14, 16, 13, 16, 16, 16, 15, 16, 13, 16, 15, 16, 14, 9, 16, 16, 16, 16, 16, 16, 16, 16, 16, 13,
		14, 16, 16, 15, 16, 16, 10, 16, 15, 16, 14, 16, 16, 14, 16, 16, 14, 16, 16, 14, 15, 16, 16, 16,
		14, 15, 14, 15, 13, 16, 16, 15, 17, 17, 17, 17, 17, 17, 14, 15, 17, 17, 16, 16, 17, 16, 15, 17,
		16, 17, 11, 17, 16, 17, 16, 17, 16, 17, 17, 16, 17, 17, 16, 17, 17, 16, 16, 17, 17, 17, 16, 14,
		17, 17, 17, 17, 15, 16, 14, 16, 15, 16, 13, 16, 15, 16, 14, 16, 15, 16, 12, 16, 15, 16, 17, 17,
		17, 17, 17, 13, 16, 15, 17, 17, 17, 16, 15, 17, 17, 17, 16, 15, 17, 17, 14, 16, 17, 17, 16, 17,
		17, 16, 15, 17, 16, 14, 17, 16, 15, 17, 16, 17, 17, 16, 17, 15, 16, 17, 14, 17, 16, 15, 17, 16,
		17, 13, 17, 16, 17, 17, 16, 17, 14, 17, 16, 17, 16, 17, 16, 17, 9
	};

	static const int gaussianBlurMaxRadius = 256;


	struct GaussianBlurStack {

		int r;
		int g;
		int b;
		int a;

	};


	// StackBlur.__stackBlurCanvasRGBA, step for step, so that it writes the same bytes.
	// Its BlurStack rings are arrays here, walked by an index that wraps.
	static void GaussianBlurRGBA (uint8_t* px, int width, int height, int radiusX, int radiusY, int iterations, int ai, int ci) {

		int x, y, i, p, yp, yi, yw, sx, sy, si;
		int r, g, b, a, pr, pg, pb, pa;
		int ms, ss;
		double f;

		int divx = (radiusX + radiusX + 1);
		int divy = (radiusY + radiusY + 1);
		int w = width;
		int h = height;

		int w1 = w - 1;
		int h1 = h - 1;
		int rxp1 = radiusX + 1;
		int ryp1 = radiusY + 1;

		GaussianBlurStack ssx[gaussianBlurMaxRadius * 2 + 1];
		GaussianBlurStack ssy[gaussianBlurMaxRadius * 2 + 1];

		int mtx = gaussianBlurMulTable[radiusX];
		int stx = gaussianBlurShgTable[radiusX];
		int mty = gaussianBlurMulTable[radiusY];
		int sty = gaussianBlurShgTable[radiusY];

		while (iterations > 0) {

			iterations--;
			yw = yi = 0;
			ms = mtx;
			ss = stx;
			y = h;

			do {

				r = rxp1 * (pr = px[yi + ci]);
				g = rxp1 * (pg = px[yi + ci + 1]);
				b = rxp1 * (pb = px[yi + ci + 2]);
				a = rxp1 * (pa = px[yi + ai]);
				sx = 0;
				i = rxp1;

				do {

					ssx[sx].r = pr;
					ssx[sx].g = pg;
					ssx[sx].b = pb;
					ssx[sx].a = pa;
					if (++sx == divx) sx = 0;

				} while (--i > -1);

				for (i = 1; i < rxp1; i++) {

					p = yi + ((w1 < i ? w1 : i) << 2);
					r += (ssx[sx].r = px[p + ci]);
					g += (ssx[sx].g = px[p + ci + 1]);
					b += (ssx[sx].b = px[p + ci + 2]);
					a += (ssx[sx].a = px[p + ai]);
					if (++sx == divx) sx = 0;

				}

				si = 0;

				for (x = 0; x < w; x++) {

					px[yi + ci] = ((unsigned int)(r * ms)) >> ss;
					px[yi + ci + 1] = ((unsigned int)(g * ms)) >> ss;
					px[yi + ci + 2] = ((unsigned int)(b * ms)) >> ss;
					px[yi + ai] = ((unsigned int)(a * ms)) >> ss;
					yi += 4;
					p = x + radiusX + 1;
					p = (yw + (p < w1 ? p : w1)) << 2;
					r -= ssx[si].r - px[p + ci];
					ssx[si].r = px[p + ci];
					g -= ssx[si].g - px[p + ci + 1];
					ssx[si].g = px[p + ci + 1];
					b -= ssx[si].b - px[p + ci + 2];
					ssx[si].b = px[p + ci + 2];
					a -= ssx[si].a - px[p + ai];
					ssx[si].a = px[p + ai];
					if (++si == divx) si = 0;

				}

				yw += w;

			} while (--y > 0);

			ms = mty;
			ss = sty;

			for (x = 0; x < w; x++) {

				yi = x << 2;
				r = ryp1 * (pr = px[yi + ci]);
				g = ryp1 * (pg = px[yi + ci + 1]);
				b = ryp1 * (pb = px[yi + ci + 2]);
				a = ryp1 * (pa = px[yi + ai]);
				sy = 0;

				for (i = 0; i < ryp1; i++) {

					ssy[sy].r = pr;
					ssy[sy].g = pg;
					ssy[sy].b = pb;
					ssy[sy].a = pa;
					if (++sy == divy) sy = 0;

				}

				// The row after the first, or the first again where there is no other
				yp = h1 > 0 ? w : 0;

				for (i = 1; i < radiusY + 1; i++) {

					yi = (yp + x) << 2;
					r += (ssy[sy].r = px[yi + ci]);
					g += (ssy[sy].g = px[yi + ci + 1]);
					b += (ssy[sy].b = px[yi + ci + 2]);
					a += (ssy[sy].a = px[yi + ai]);
					if (++sy == divy) sy = 0;

					if (i < h1) {

						yp += w;

					}

				}

				yi = x;
				si = 0;

				for (y = 0; y < h; y++) {

					p = yi << 2;
					px[p + ai] = pa = ((unsigned int)(a * ms)) >> ss;

					if (pa > 0) {

						if (iterations > 0) {

							px[p + ci] = ((unsigned int)(r * ms)) >> ss;
							px[p + ci + 1] = ((unsigned int)(g * ms)) >> ss;
							px[p + ci + 2] = ((unsigned int)(b * ms)) >> ss;

						} else {

							// The last pass unmultiplies, as StackBlur's does
							f = 255 / (double)pa;
							pr = (int)((((unsigned int)(r * ms)) >> ss) * f);
							pg = (int)((((unsigned int)(g * ms)) >> ss) * f);
							pb = (int)((((unsigned int)(b * ms)) >> ss) * f);
							px[p + ci] = pr > 255 ? 255 : pr;
							px[p + ci + 1] = pg > 255 ? 255 : pg;
							px[p + ci + 2] = pb > 255 ? 255 : pb;

						}

					} else {

						px[p + ci] = px[p + ci + 1] = px[p + ci + 2] = 0;

					}

					p = y + ryp1;
					p = (x + ((p < h1 ? p : h1) * w)) << 2;
					r -= ssy[si].r - px[p + ci];
					ssy[si].r = px[p + ci];
					g -= ssy[si].g - px[p + ci + 1];
					ssy[si].g = px[p + ci + 1];
					b -= ssy[si].b - px[p + ci + 2];
					ssy[si].b = px[p + ci + 2];
					a -= ssy[si].a - px[p + ai];
					ssy[si].a = px[p + ai];
					if (++si == divy) si = 0;
					yi += w;

				}

			}

		}

	}


	// StackBlur.__stackBlurCanvasAlpha, step for step, so that it writes the same bytes
	static void GaussianBlurAlpha (uint8_t* px, int width, int height, int radiusX, int radiusY, int iterations, int ai, int ci) {

		int x, y, i, p, yp, yi, yw, sx, sy, si;
		int a, pa;
		int ms, ss;

		int divx = (radiusX + radiusX + 1);
		int divy = (radiusY + radiusY + 1);
		int w = width;
		int h = height;

		int w1 = w - 1;
		int h1 = h - 1;
		int rxp1 = radiusX + 1;
		int ryp1 = radiusY + 1;

		int ssx[gaussianBlurMaxRadius * 2 + 1];
		int ssy[gaussianBlurMaxRadius * 2 + 1];

		int mtx = gaussianBlurMulTable[radiusX];
		int stx = gaussianBlurShgTable[radiusX];
		int mty = gaussianBlurMulTable[radiusY];
		int sty = gaussianBlurShgTable[radiusY];

		while (iterations > 0) {

			iterations--;
			yw = yi = 0;
			ms = mtx;
			ss = stx;
			y = h;

			do {

				a = rxp1 * (pa = px[yi + ai]);
				sx = 0;
				i = rxp1;

				do {

					ssx[sx] = pa;
					if (++sx == divx) sx = 0;

				} while (--i > -1);

				for (i = 1; i < rxp1; i++) {

					p = yi + ((w1 < i ? w1 : i) << 2);
					a += (ssx[sx] = px[p + ai]);
					if (++sx == divx) sx = 0;

				}

				si = 0;

				for (x = 0; x < w; x++) {

					px[yi + ai] = ((unsigned int)(a * ms)) >> ss;
					yi += 4;
					p = x + radiusX + 1;
					p = (yw + (p < w1 ? p : w1)) << 2;
					pa = px[p + ai];
					a -= ssx[si] - pa;
					ssx[si] = pa;
					if (++si == divx) si = 0;

				}

				yw += w;

			} while (--y > 0);

			ms = mty;
			ss = sty;

			for (x = 0; x < w; x++) {

				yi = x << 2;
				a = ryp1 * (pa = px[yi + ai]);
				sy = 0;

				for (i = 0; i < ryp1; i++) {

					ssy[sy] = pa;
					if (++sy == divy) sy = 0;

				}

				// The row after the first, or the first again where there is no other
				yp = h1 > 0 ? w : 0;

				for (i = 1; i < radiusY + 1; i++) {

					yi = (yp + x) << 2;
					a += (ssy[sy] = px[yi + ai]);
					if (++sy == divy) sy = 0;

					if (i < h1) {

						yp += w;

					}

				}

				yi = x;
				si = 0;

				for (y = 0; y < h; y++) {

					p = yi << 2;
					px[p + ci] = px[p + ci + 1] = px[p + ci + 2] = 0;
					px[p + ai] = ((unsigned int)(a * ms)) >> ss;
					p = y + ryp1;
					p = (x + ((p < h1 ? p : h1) * w)) << 2;
					pa = px[p + ai];
					a -= ssy[si] - pa;
					ssy[si] = pa;
					if (++si == divy) si = 0;
					yi += w;

				}

			}

		}

	}


	void ImageDataUtil::GaussianBlur (Image* image, int width, int height, int radiusX, int radiusY, int quality, double strength, bool alphaOnly) {

		if (!image->buffer || !image->buffer->data || !image->buffer->data->buffer) return;

		uint8_t* data = (uint8_t*)image->buffer->data->buffer->b;
		int length = image->buffer->data->length;
		if (image->buffer->data->buffer->length < length) length = image->buffer->data->buffer->length;

		// StackBlur blurs the first width * height pixels of the data, as rows width
		// long
		if (!data || width <= 0 || height <= 0 || (int64_t)width * height * 4 > length) return;

		if (radiusX > gaussianBlurMaxRadius) radiusX = gaussianBlurMaxRadius;
		if (radiusY > gaussianBlurMaxRadius) radiusY = gaussianBlurMaxRadius;

		if (radiusX >= 0 && radiusY >= 0) {

			int iterations = quality;
			if (iterations < 1) iterations = 1;
			if (iterations > 3) iterations = 3;

			// The byte of each pixel that holds its alpha, and the first of the three that hold
			// its colors, as StackBlur takes them: ARGB32 keeps the alpha first
			int ai = (image->buffer->format == ARGB32 ? 0 : 3);
			int ci = (ai == 0 ? 1 : 0);

			if (alphaOnly) {

				GaussianBlurAlpha (data, width, height, radiusX, radiusY, iterations, ai, ci);

			} else {

				GaussianBlurRGBA (data, width, height, radiusX, radiusY, iterations, ai, ci);

			}

		}

		if (strength != 1) {

			// As in Flash, the blurred alpha is multiplied by the strength
			int alphaOffset = (image->buffer->format == ARGB32 ? 0 : 3);
			int end = width * height * 4;
			double alpha;

			for (int i = alphaOffset; i < end; i += 4) {

				alpha = data[i] * strength;
				data[i] = alpha >= 0xFF ? 0xFF : (alpha > 0 ? (int)alpha : 0);

			}

		}

	}


	void ImageDataUtil::GetPixels (Image* image, Rectangle* rect, PixelFormat format, Bytes* pixels, Endian endian) {

		int length = int (rect->width * rect->height);
		pixels->Resize (length * 4);

		ImagePixels _image (image);
		GetPixels (&_image, rect, format, (uint8_t*)pixels->b, endian);

	}


	void ImageDataUtil::GetPixels (ImagePixels* image, Rectangle* rect, PixelFormat format, uint8_t* pixels, Endian endian) {

		uint8_t* data = image->data;
		uint8_t* destData = pixels;

		PixelFormat sourceFormat = image->format;
		bool premultiplied = image->premultiplied;

		ImageDataView dataView = ImageDataView (image, rect);
		int position, destPosition = 0;
		RGBA pixel;

		for (int y = 0; y < dataView.height; y++) {

			position = dataView.Row (y);

			for (int x = 0; x < dataView.width; x++) {

				pixel.ReadUInt8 (data, position, sourceFormat, premultiplied, LIME_BIG_ENDIAN);
				pixel.WriteUInt8 (destData, destPosition, format, false);

				// Little endian is each pixel's bytes in reverse, as SetPixels reads them
				if (endian == LIME_LITTLE_ENDIAN) {

					uint8_t* bytes = destData + destPosition;
					uint8_t swap = bytes[0];
					bytes[0] = bytes[3];
					bytes[3] = swap;
					swap = bytes[1];
					bytes[1] = bytes[2];
					bytes[2] = swap;

				}

				position += 4;
				destPosition += 4;

			}

		}

	}


	void ImageDataUtil::Merge (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int redMultiplier, int greenMultiplier, int blueMultiplier, int alphaMultiplier) {

		ImagePixels _image (image);
		ImagePixels _sourceImage (sourceImage);
		Merge (&_image, &_sourceImage, sourceRect, destPoint, redMultiplier, greenMultiplier, blueMultiplier, alphaMultiplier);

	}


	void ImageDataUtil::Merge (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int redMultiplier, int greenMultiplier, int blueMultiplier, int alphaMultiplier) {

		ImageDataView sourceView = ImageDataView (sourceImage, sourceRect);
		Rectangle destRect = Rectangle (destPoint->x, destPoint->y, sourceView.width, sourceView.height);
		ImageDataView destView = ImageDataView (image, &destRect);

		uint8_t* sourceData = sourceImage->data;
		uint8_t* destData = image->data;
		PixelFormat sourceFormat = sourceImage->format;
		PixelFormat destFormat = image->format;
		bool sourcePremultiplied = sourceImage->premultiplied;
		bool destPremultiplied = image->premultiplied;

		int sourcePosition, destPosition;
		RGBA sourcePixel, destPixel;

		for (int y = 0; y < destView.height; y++) {

			sourcePosition = sourceView.Row (y);
			destPosition = destView.Row (y);

			for (int x = 0; x < destView.width; x++) {

				sourcePixel.ReadUInt8 (sourceData, sourcePosition, sourceFormat, sourcePremultiplied, LIME_BIG_ENDIAN);
				destPixel.ReadUInt8 (destData, destPosition, destFormat, destPremultiplied, LIME_BIG_ENDIAN);

				destPixel.r = int (((sourcePixel.r * redMultiplier) + (destPixel.r * (256 - redMultiplier))) / 256);
				destPixel.g = int (((sourcePixel.g * greenMultiplier) + (destPixel.g * (256 - greenMultiplier))) / 256);
				destPixel.b = int (((sourcePixel.b * blueMultiplier) + (destPixel.b * (256 - blueMultiplier))) / 256);
				destPixel.a = int (((sourcePixel.a * alphaMultiplier) + (destPixel.a * (256 - alphaMultiplier))) / 256);

				destPixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

				sourcePosition += 4;
				destPosition += 4;

			}

		}

	}


	void ImageDataUtil::MultiplyAlpha (Image* image) {

		ImagePixels _image (image);
		MultiplyAlpha (&_image);

	}


	void ImageDataUtil::MultiplyAlpha (ImagePixels* image) {

		PixelFormat format = image->format;
		uint8_t* data = image->data;
		int length = int (image->length / 4);

		// Alpha is the first byte of an ARGB32 pixel and the last of the others,
		// and the three colour bytes follow or come before it
		int alphaOffset = (format == ARGB32 ? 0 : 3);
		int colorOffset = (format == ARGB32 ? 1 : 0);

		for (int i = 0; i < length; i++) {

			uint8_t* pixel = data + i * 4;
			int a = pixel[alphaOffset];

			// An opaque pixel stays as it is
			if (a == 0xFF) continue;

			uint8_t* color = pixel + colorOffset;

			if (a == 0) {

				color[0] = 0;
				color[1] = 0;
				color[2] = 0;

			} else {

				// Rounded to the nearest, as RGBA::MultiplyAlpha does
				color[0] = (color[0] * a + 127) / 255;
				color[1] = (color[1] * a + 127) / 255;
				color[2] = (color[2] * a + 127) / 255;

			}

		}

	}


	void ImageDataUtil::Resize (Image* image, ImageBuffer* buffer, int newWidth, int newHeight) {

		int imageWidth = image->width;
		int imageHeight = image->height;

		// From each view's start in its buffer, as ImagePixels reads it, where the
		// image was scaled from the bytes ahead of a view partway into its buffer (#2642)
		uint8_t* data = (uint8_t*)image->buffer->data->buffer->b + image->buffer->data->byteOffset;
		uint8_t* newData = (uint8_t*)buffer->data->buffer->b + buffer->data->byteOffset;

		int sourceIndex, sourceIndexX, sourceIndexY, sourceIndexXY, index;
		int sourceX, sourceY;
		float uRatio, vRatio, uOpposite, vOpposite;

		// Each sample is at ((x + 0.5) / newWidth) * imageWidth - 0.5, worked out as the whole numbers
		// (2x + 1) * imageWidth - newWidth over 2 * newWidth, as the Haxe code does. Rounded, a sample on
		// a source pixel could fall a hair before it, and take its alpha from the pixel before (#2808)
		double u, v;
		double uSpan = 2.0 * newWidth;
		double vSpan = 2.0 * newHeight;

		for (int y = 0; y < newHeight; y++) {

			for (int x = 0; x < newWidth; x++) {

				u = (2.0 * x + 1) * imageWidth - newWidth;
				v = (2.0 * y + 1) * imageHeight - newHeight;

				// Samples before the first pixel are held at the edge, as at the right and
				// bottom, rather than extrapolated past it
				if (u < 0) u = 0;
				if (v < 0) v = 0;

				sourceX = int (u / uSpan);
				sourceY = int (v / vSpan);

				sourceIndex = (sourceY * imageWidth + sourceX) * 4;
				sourceIndexX = (sourceX < imageWidth - 1) ? sourceIndex + 4 : sourceIndex;
				sourceIndexY = (sourceY < imageHeight - 1) ? sourceIndex + (imageWidth * 4) : sourceIndex;
				sourceIndexXY = (sourceIndexX != sourceIndex) ? sourceIndexY + 4 : sourceIndexY;

				index = (y * newWidth + x) * 4;

				uRatio = (u - sourceX * uSpan) / uSpan;
				vRatio = (v - sourceY * vSpan) / vSpan;
				uOpposite = 1 - uRatio;
				vOpposite = 1 - vRatio;

				// Rounded, as interpolating between equal pixels can come out a hair under their value
				newData[index] = int (0.5 + (data[sourceIndex] * uOpposite + data[sourceIndexX] * uRatio) * vOpposite + (data[sourceIndexY] * uOpposite + data[sourceIndexXY] * uRatio) * vRatio);
				newData[index + 1] = int (0.5 + (data[sourceIndex + 1] * uOpposite + data[sourceIndexX + 1] * uRatio) * vOpposite + (data[sourceIndexY + 1] * uOpposite + data[sourceIndexXY + 1] * uRatio) * vRatio);
				newData[index + 2] = int (0.5 + (data[sourceIndex + 2] * uOpposite + data[sourceIndexX + 2] * uRatio) * vOpposite + (data[sourceIndexY + 2] * uOpposite + data[sourceIndexXY + 2] * uRatio) * vRatio);

				// Maybe it would be better to not weigh colors with an alpha of zero, but the below should help prevent black fringes caused by transparent pixels made visible

				if (data[sourceIndexX + 3] == 0 || data[sourceIndexY + 3] == 0 || data[sourceIndexXY + 3] == 0) {

					newData[index + 3] = 0;

				} else {

					newData[index + 3] = data[sourceIndex + 3];

				}

			}

		}

	}


	void ImageDataUtil::SetFormat (Image* image, PixelFormat format) {

		ImagePixels _image (image);
		SetFormat (&_image, format);

	}


	void ImageDataUtil::SetFormat (ImagePixels* image, PixelFormat format) {

		int index;
		int length = image->length / 4;
		PixelFormat sourceFormat = image->format;

		if (sourceFormat == format) return;

		if ((sourceFormat == RGBA32 && format == BGRA32) || (sourceFormat == BGRA32 && format == RGBA32)) {

			// Only red and blue change places
			unsigned char* data = image->data;
			unsigned char swap;

			for (int i = 0; i < length; i++) {

				index = i * 4;
				swap = data[index];
				data[index] = data[index + 2];
				data[index + 2] = swap;

			}

			return;

		}
		int r1, g1, b1, a1, r2, g2, b2, a2;
		int r, g, b, a;

		switch (image->format) {

			case RGBA32:

				r1 = 0;
				g1 = 1;
				b1 = 2;
				a1 = 3;
				break;

			case ARGB32:

				r1 = 1;
				g1 = 2;
				b1 = 3;
				a1 = 0;
				break;

			case BGRA32:

				r1 = 2;
				g1 = 1;
				b1 = 0;
				a1 = 3;
				break;

		}

		switch (format) {

			case RGBA32:

				r2 = 0;
				g2 = 1;
				b2 = 2;
				a2 = 3;
				break;

			case ARGB32:

				r2 = 1;
				g2 = 2;
				b2 = 3;
				a2 = 0;
				break;

			case BGRA32:

				r2 = 2;
				g2 = 1;
				b2 = 0;
				a2 = 3;
				break;

		}

		unsigned char* data = image->data;

		for (int i = 0; i < length; i++) {

			index = i * 4;

			r = data[index + r1];
			g = data[index + g1];
			b = data[index + b1];
			a = data[index + a1];

			data[index + r2] = r;
			data[index + g2] = g;
			data[index + b2] = b;
			data[index + a2] = a;

		}

	}


	void ImageDataUtil::SetPixels (Image* image, Rectangle* rect, Bytes* bytes, int offset, PixelFormat format, Endian endian) {

		ImagePixels _image (image);
		SetPixels (&_image, rect, (const uint8_t*)bytes->b, offset, format, endian);

	}


	void ImageDataUtil::SetPixels (ImagePixels* image, Rectangle* rect, const uint8_t* bytes, int offset, PixelFormat format, Endian endian) {

		uint8_t* data = image->data;
		PixelFormat sourceFormat = image->format;
		bool premultiplied = image->premultiplied;
		ImageDataView dataView = ImageDataView (image, rect);
		int row;
		RGBA pixel;

		uint8_t* byteArray = (uint8_t*)bytes;
		int srcPosition = offset;

		bool transparent = image->transparent;

		for (int y = 0; y < dataView.height; y++) {

			row = dataView.Row (y);

			for (int x = 0; x < dataView.width; x++) {

				pixel.ReadUInt8 (byteArray, srcPosition, format, false, endian);
				if (!transparent) pixel.a = 0xFF;
				pixel.WriteUInt8 (data, row + (x * 4), sourceFormat, premultiplied);

				srcPosition += 4;

			}

		}

	}


	inline int32_t __argbOrder (int32_t rgba) {

		return ((rgba & 0xFF) << 24) | ((rgba >> 8) & 0xFFFFFF);

	}


	int __pixelCompare (int32_t n1, int32_t n2) {

		int tmp1;
		int tmp2;

		tmp1 = (n1 >> 24) & 0xFF;
		tmp2 = (n2 >> 24) & 0xFF;

		if (tmp1 != tmp2) {

			return (tmp1 > tmp2 ? 1 : -1);

		} else {

			tmp1 = (n1 >> 16) & 0xFF;
			tmp2 = (n2 >> 16) & 0xFF;

			if (tmp1 != tmp2) {

				return (tmp1 > tmp2 ? 1 : -1);

			} else {

				tmp1 = (n1 >> 8) & 0xFF;
				tmp2 = (n2 >> 8) & 0xFF;

				if (tmp1 != tmp2) {

					return (tmp1 > tmp2 ? 1 : -1);

				} else {

					tmp1 = n1 & 0xFF;
					tmp2 = n2 & 0xFF;

					if (tmp1 != tmp2) {

						return (tmp1 > tmp2 ? 1 : -1);

					} else {

						return 0;

					}

				}

			}

		}

		return 0;

	}


	int ImageDataUtil::Threshold (Image* image, Image* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int operation, int32_t threshold, int32_t color, int32_t mask, bool copySource) {

		ImagePixels _image (image);
		ImagePixels _sourceImage (sourceImage);
		return Threshold (&_image, &_sourceImage, sourceRect, destPoint, operation, threshold, color, mask, copySource);

	}


	int ImageDataUtil::Threshold (ImagePixels* image, ImagePixels* sourceImage, Rectangle* sourceRect, Vector2* destPoint, int operation, int32_t threshold, int32_t color, int32_t mask, bool copySource) {

		RGBA _color (color);
		int hits = 0;

		uint8_t* srcData = sourceImage->data;
		uint8_t* destData = image->data;

		ImageDataView srcView = ImageDataView (sourceImage, sourceRect);
		Rectangle destRect = Rectangle (destPoint->x, destPoint->y, srcView.width, srcView.height);
		ImageDataView destView = ImageDataView (image, &destRect);

		PixelFormat srcFormat = sourceImage->format;
		PixelFormat destFormat = image->format;
		bool srcPremultiplied = sourceImage->premultiplied;
		bool destPremultiplied = image->premultiplied;

		int srcPosition, destPosition, value;
		RGBA srcPixel, destPixel;
		int32_t pixelMask;

		// As in Flash: (pixel & mask) compared with (threshold & mask), both as
		// ARGB numbers, in which alpha is the highest byte
		int32_t thresholdMask = __argbOrder (threshold & mask);
		bool test;

		for (int y = 0; y < destView.height; y++) {

			srcPosition = srcView.Row (y);
			destPosition = destView.Row (y);

			for (int x = 0; x < destView.width; x++) {

				srcPixel.ReadUInt8 (srcData, srcPosition, srcFormat, srcPremultiplied, LIME_BIG_ENDIAN);

				pixelMask = __argbOrder (srcPixel.Get () & mask);

				value = __pixelCompare (pixelMask, thresholdMask);

				switch (operation) {

					case 0: test = (value != 0); break;
					case 1: test = (value == 0); break;
					case 2: test = (value == -1); break;
					case 3: test = (value == 0 || value == -1); break;
					case 4: test = (value == 1); break;
					case 5: test = (value == 0 || value == 1); break;

				}

				if (test) {

					_color.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);
					hits++;

				} else if (copySource) {

					srcPixel.WriteUInt8 (destData, destPosition, destFormat, destPremultiplied);

				}

				srcPosition += 4;
				destPosition += 4;

			}

		}

		return hits;

	}


	void ImageDataUtil::UnmultiplyAlpha (Image* image) {

		ImagePixels _image (image);
		UnmultiplyAlpha (&_image);

	}


	void ImageDataUtil::UnmultiplyAlpha (ImagePixels* image) {

		PixelFormat format = image->format;
		uint8_t* data = image->data;
		int length = int (image->length / 4);
		RGBA pixel;

		for (int i = 0; i < length; i++) {

			pixel.ReadUInt8 (data, i * 4, format, true, LIME_BIG_ENDIAN);
			pixel.WriteUInt8 (data, i * 4, format, false);

		}

	}


	ImageDataView::ImageDataView (ImagePixels* image, Rectangle* rect) {

		this->image = image;
		this->rect = Rectangle(rect->x, rect->y, rect->width, rect->height);

		if (this->rect.x < 0) this->rect.x = 0;
		if (this->rect.y < 0) this->rect.y = 0;
		if (this->rect.x + this->rect.width > image->width) this->rect.width = image->width - this->rect.x;
		if (this->rect.y + this->rect.height > image->height) this->rect.height = image->height - this->rect.y;
		if (this->rect.width < 0) this->rect.width = 0;
		if (this->rect.height < 0) this->rect.height = 0;

		stride = image->Stride ();

		__Update ();


	}


	void ImageDataView::Clip (int x, int y, int width, int height) {

		rect.Contract (x, y, width, height);
		__Update ();

	}


	inline bool ImageDataView::HasRow (int y) {

		return (y >= 0 && y < height);

	}


	void ImageDataView::Offset (int x, int y) {

		if (x < 0) {

			rect.x += x;
			if (rect.x < 0) rect.x = 0;

		} else {

			rect.x += x;
			rect.width -= x;

		}

		if (y < 0) {

			rect.y += y;
			if (rect.y < 0) rect.y = 0;

		} else {

			rect.y += y;
			rect.height -= y;

		}

		__Update ();

	}


	inline int ImageDataView::Row (int y) {

		return byteOffset + stride * y;

	}


	inline void ImageDataView::__Update () {

		this->x = (int) ceil (rect.x);
		this->y = (int) ceil (rect.y);
		this->width = (int) floor (rect.width);
		this->height = (int) floor (rect.height);
		byteOffset = (stride * (this->y + image->offsetY)) + ((this->x + image->offsetX) * 4);

	}


}
