#ifndef LIME_GRAPHICS_IMAGE_BUFFER_H
#define LIME_GRAPHICS_IMAGE_BUFFER_H


#include <graphics/PixelFormat.h>
#include <system/CFFI.h>
#include <utils/ArrayBufferView.h>


namespace lime {


	class ValuePointer;


	struct ImageBuffer {

		hl_type* t;
		int bitsPerPixel;
		ArrayBufferView* data;
		PixelFormat format;
		int height;
		bool premultiplied;
		bool transparent;
		int width;

		vdynamic* __srcBitmapData;
		vdynamic* __srcCanvas;
		vdynamic* __srcContext;
		vdynamic* __srcCustom;
		vdynamic* __srcImage;
		vdynamic* __srcImageData;

		#ifndef LIME_HASHLINK
		// The Haxe ImageBuffer this was made from, and the memory ResizeForDecode gave
		// its pixels from the Haxe heap, kept reachable until this is destroyed
		value handle;
		ValuePointer* pixels;
		#endif

		ImageBuffer (value imageBuffer);
		~ImageBuffer ();

		void Blit (const unsigned char* data, int x, int y, int width, int height);
		void Resize (int width, int height, int bitsPerPixel = 32);
		// As Resize, for pixels a decoder writes next, from inside a blocking region
		// or not. Pixels of 64 KB or more for a Haxe ImageBuffer on hxcpp and Neko go
		// straight into its Haxe buffer, so Value () has nothing to copy. False, with
		// nothing changed, for a size an int can't hold.
		bool ResizeForDecode (int width, int height, int bitsPerPixel = 32);
		int Stride ();
		value Value ();
		value Value (value imageBuffer);

	};


}


#endif