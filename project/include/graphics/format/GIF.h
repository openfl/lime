#ifndef LIME_GRAPHICS_FORMAT_GIF_H
#define LIME_GRAPHICS_FORMAT_GIF_H


#include <graphics/ImageBuffer.h>
#include <utils/Resource.h>


namespace lime {


	// The first frame of a GIF, as Flash's Loader shows a GIF
	class GIF {


		public:

			static bool Decode (Resource *resource, ImageBuffer *imageBuffer, bool decodeData = true);


	};


}


#endif
