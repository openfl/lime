#ifndef LIME_TEXT_FONT_H
#define LIME_TEXT_FONT_H


#include <graphics/ImageBuffer.h>
#include <system/CFFI.h>
#include <system/System.h>
#include <utils/Resource.h>
#include <atomic>
#include <string>

#ifdef HX_WINDOWS
#undef GetGlyphIndices
#endif


namespace lime {


	typedef struct {

		unsigned long codepoint;
		size_t size;
		int index;
		int height;

	} GlyphInfo;


	typedef struct {

		uint32_t index;
		uint32_t width;
		uint32_t height;
		uint32_t x;
		uint32_t y;
		unsigned char data;

	} GlyphImage;


	class Font {


		public:

			Font (Resource *resource, int faceIndex = 0);
			~Font ();

			void* Decompose (bool useCFFIValue, int em, bool forceAutoHint = true);
			int GetAscender ();
			int GetDescender ();
			wchar_t *GetFamilyName ();
			int GetGlyphIndex (const char* character);
			void* GetGlyphIndices (bool useCFFIValue, const char* characters);
			void* GetGlyphMetrics (bool useCFFIValue, int index);
			int GetHeight ();
			int GetNumGlyphs ();
			int GetUnderlinePosition ();
			int GetUnderlineThickness ();
			int GetStrikethroughPosition ();
			int GetStrikethroughThickness ();
			int GetUnitsPerEM ();
			bool IsBold ();
			bool IsItalic ();
			int RenderGlyph (int index, Bytes *bytes, int offset = 0, int subpixelX = 0);
			int RenderGlyphWithFlags (int index, int loadFlags, Bytes *bytes, int offset = 0, int subpixelX = 0);
			int RenderGlyphs (value indices, Bytes *bytes);
			int RenderGlyphs (hl_varray* indices, Bytes *bytes);
			int RenderGlyphs (const int* indices, int count, Bytes *bytes);
			void SetSize (size_t size, size_t dpi);
			bool SetVariation (int tag, double coordinate);
			// The face's design coordinates as Cairo's font option variations,
			// "wght=700,wdth=100", or empty for a font with no variation axes
			std::string GetVariations ();
			void SetStemDarkening (bool enable);
			void SetStemDarkeningParameters (int params[]);

			// The handle holds one reference, and anything else that reads
			// the face, such as a HarfBuzz face made from it, holds another
			void Retain ();
			void Release ();

			void* library;
			void* face;
			void* faceMemory;

		private:

			std::atomic<int> mReferences;
			size_t mSize;

	};


}


#endif
