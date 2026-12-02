#include <text/SystemFonts.h>

#if defined (HX_WINDOWS) && !defined (HX_WINRT)
#include <windows.h>
#include <dwrite.h>
#include <dwrite_2.h>
#include <mutex>
#elif defined (HX_LINUX) && !defined (ANDROID) && !defined (EMSCRIPTEN)
#include <SDL.h>
#include <mutex>
#include <string.h>
#include <strings.h>
#endif


namespace lime {


	#if defined (HX_WINDOWS) && !defined (HX_WINRT)


	static std::wstring ToWide (const char* text) {

		std::wstring result;
		if (text == NULL || text[0] == 0) return result;

		int length = MultiByteToWideChar (CP_UTF8, 0, text, -1, NULL, 0);

		if (length > 1) {

			result.resize (length - 1);
			MultiByteToWideChar (CP_UTF8, 0, text, -1, &result[0], length);

		}

		return result;

	}


	static std::string ToUTF8 (const WCHAR* text, int length) {

		std::string result;
		if (text == NULL || length <= 0) return result;

		int size = WideCharToMultiByte (CP_UTF8, 0, text, length, NULL, 0, NULL, NULL);

		if (size > 0) {

			result.resize (size);
			WideCharToMultiByte (CP_UTF8, 0, text, length, &result[0], size, NULL, NULL);

		}

		return result;

	}


	// DirectWrite is loaded as the application asks for a font, so it isn't linked
	static IDWriteFactory* GetFactory () {

		static std::mutex mutex;
		static IDWriteFactory* factory = NULL;
		static bool loaded = false;

		std::lock_guard<std::mutex> lock (mutex);

		if (!loaded) {

			loaded = true;
			HMODULE module = LoadLibraryW (L"dwrite.dll");

			if (module) {

				typedef HRESULT (WINAPI *DWriteCreateFactoryFunction) (DWRITE_FACTORY_TYPE, REFIID, IUnknown**);
				DWriteCreateFactoryFunction createFactory = (DWriteCreateFactoryFunction)GetProcAddress (module, "DWriteCreateFactory");

				if (createFactory == NULL || FAILED (createFactory (DWRITE_FACTORY_TYPE_SHARED, __uuidof (IDWriteFactory), (IUnknown**)&factory))) {

					factory = NULL;

				}

			}

		}

		return factory;

	}


	static bool GetFontFile (IDWriteFont* font, SystemFontMatch* match) {

		IDWriteFontFace* face = NULL;
		if (FAILED (font->CreateFontFace (&face))) return false;

		bool found = false;
		UINT32 count = 0;

		if (SUCCEEDED (face->GetFiles (&count, NULL)) && count > 0) {

			IDWriteFontFile** files = new IDWriteFontFile*[count];
			for (UINT32 i = 0; i < count; i++) files[i] = NULL;

			if (SUCCEEDED (face->GetFiles (&count, files))) {

				// Only a font in a file has a path, not one that an application registered from memory
				const void* key = NULL;
				UINT32 keySize = 0;
				IDWriteFontFileLoader* loader = NULL;
				IDWriteLocalFontFileLoader* localLoader = NULL;

				if (SUCCEEDED (files[0]->GetReferenceKey (&key, &keySize)) && SUCCEEDED (files[0]->GetLoader (&loader))
					&& SUCCEEDED (loader->QueryInterface (__uuidof (IDWriteLocalFontFileLoader), (void**)&localLoader))) {

					UINT32 length = 0;

					if (SUCCEEDED (localLoader->GetFilePathLengthFromKey (key, keySize, &length))) {

						WCHAR* path = new WCHAR[length + 1];

						if (SUCCEEDED (localLoader->GetFilePathFromKey (key, keySize, path, length + 1))) {

							match->path = ToUTF8 (path, (int)length);
							match->index = (int)face->GetIndex ();
							found = match->path.size () > 0;

						}

						delete[] path;

					}

				}

				if (localLoader) localLoader->Release ();
				if (loader) loader->Release ();

			}

			for (UINT32 i = 0; i < count; i++) if (files[i]) files[i]->Release ();
			delete[] files;

		}

		face->Release ();
		return found;

	}


	// The user's language, as Windows names it
	static std::wstring GetUserLocale () {

		WCHAR locale[LOCALE_NAME_MAX_LENGTH] = L"";
		if (GetUserDefaultLocaleName (locale, LOCALE_NAME_MAX_LENGTH) > 0) return std::wstring (locale);
		return std::wstring (L"en-us");

	}


	// What DirectWrite's fallback reads the text and its language from
	class SystemFontsTextSource : public IDWriteTextAnalysisSource {

		public:

			SystemFontsTextSource (const std::wstring& text, const std::wstring& locale) : text (text), locale (locale), references (1) {}

			HRESULT STDMETHODCALLTYPE QueryInterface (REFIID id, void** object) {

				if (id == __uuidof (IUnknown) || id == __uuidof (IDWriteTextAnalysisSource)) {

					*object = this;
					AddRef ();
					return S_OK;

				}

				*object = NULL;
				return E_NOINTERFACE;

			}

			ULONG STDMETHODCALLTYPE AddRef () {

				return ++references;

			}

			ULONG STDMETHODCALLTYPE Release () {

				ULONG count = --references;
				if (count == 0) delete this;
				return count;

			}

			HRESULT STDMETHODCALLTYPE GetTextAtPosition (UINT32 position, const WCHAR** textString, UINT32* textLength) {

				if (position >= text.size ()) {

					*textString = NULL;
					*textLength = 0;

				} else {

					*textString = text.c_str () + position;
					*textLength = (UINT32)(text.size () - position);

				}

				return S_OK;

			}

			HRESULT STDMETHODCALLTYPE GetTextBeforePosition (UINT32 position, const WCHAR** textString, UINT32* textLength) {

				if (position == 0 || position > text.size ()) {

					*textString = NULL;
					*textLength = 0;

				} else {

					*textString = text.c_str ();
					*textLength = position;

				}

				return S_OK;

			}

			DWRITE_READING_DIRECTION STDMETHODCALLTYPE GetParagraphReadingDirection () {

				return DWRITE_READING_DIRECTION_LEFT_TO_RIGHT;

			}

			HRESULT STDMETHODCALLTYPE GetLocaleName (UINT32 position, UINT32* textLength, const WCHAR** localeName) {

				*textLength = position < text.size () ? (UINT32)(text.size () - position) : 0;
				*localeName = locale.c_str ();
				return S_OK;

			}

			HRESULT STDMETHODCALLTYPE GetNumberSubstitution (UINT32 position, UINT32* textLength, IDWriteNumberSubstitution** numberSubstitution) {

				*textLength = position < text.size () ? (UINT32)(text.size () - position) : 0;
				*numberSubstitution = NULL;
				return S_OK;

			}

		private:

			std::wstring text;
			std::wstring locale;
			ULONG references;

	};


	bool SystemFonts::Find (const char* family, bool bold, bool italic, SystemFontMatch* match) {

		IDWriteFactory* factory = GetFactory ();
		if (factory == NULL || family == NULL || family[0] == 0) return false;

		IDWriteFontCollection* collection = NULL;
		if (FAILED (factory->GetSystemFontCollection (&collection, FALSE))) return false;

		bool found = false;
		std::wstring name = ToWide (family);
		UINT32 index = 0;
		BOOL exists = FALSE;

		// Any of the family's names finds it, in any language
		if (SUCCEEDED (collection->FindFamilyName (name.c_str (), &index, &exists)) && exists) {

			IDWriteFontFamily* fontFamily = NULL;

			if (SUCCEEDED (collection->GetFontFamily (index, &fontFamily))) {

				IDWriteFont* font = NULL;

				if (SUCCEEDED (fontFamily->GetFirstMatchingFont (bold ? DWRITE_FONT_WEIGHT_BOLD : DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STRETCH_NORMAL, italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL, &font))) {

					found = GetFontFile (font, match);
					font->Release ();

				}

				fontFamily->Release ();

			}

		}

		collection->Release ();
		return found;

	}


	// The first character of UTF-16 text, which may be a surrogate pair
	static UINT32 FirstCharacter (const std::wstring& text) {

		if (text.size () == 0) return 0;
		UINT32 c = text[0];

		if (c >= 0xD800 && c <= 0xDBFF && text.size () > 1 && text[1] >= 0xDC00 && text[1] <= 0xDFFF) {

			return 0x10000 + ((c - 0xD800) << 10) + (text[1] - 0xDC00);

		}

		return c;

	}


	bool SystemFonts::FindFallback (const char* text, const char* family, bool bold, bool italic, const char* language, SystemFontMatch* match) {

		IDWriteFactory* factory = GetFactory ();
		if (factory == NULL || text == NULL || text[0] == 0) return false;

		std::wstring wideText = ToWide (text);
		std::wstring familyName = ToWide (family);
		std::wstring locale = (language != NULL && language[0] != 0) ? ToWide (language) : GetUserLocale ();
		DWRITE_FONT_WEIGHT weight = bold ? DWRITE_FONT_WEIGHT_BOLD : DWRITE_FONT_WEIGHT_NORMAL;
		DWRITE_FONT_STYLE style = italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
		bool found = false;

		// The system's own fallback, from Windows 8.1, chooses as Windows' text layout does
		IDWriteFactory2* factory2 = NULL;

		if (SUCCEEDED (factory->QueryInterface (__uuidof (IDWriteFactory2), (void**)&factory2))) {

			IDWriteFontFallback* fallback = NULL;

			if (SUCCEEDED (factory2->GetSystemFontFallback (&fallback))) {

				SystemFontsTextSource* source = new SystemFontsTextSource (wideText, locale);
				UINT32 mappedLength = 0;
				IDWriteFont* mappedFont = NULL;
				FLOAT scale = 1.0f;

				if (SUCCEEDED (fallback->MapCharacters (source, 0, (UINT32)wideText.size (), NULL, familyName.size () > 0 ? familyName.c_str () : NULL, weight, style, DWRITE_FONT_STRETCH_NORMAL, &mappedLength, &mappedFont, &scale)) && mappedFont) {

					found = GetFontFile (mappedFont, match);
					mappedFont->Release ();

				}

				source->Release ();
				fallback->Release ();

			}

			factory2->Release ();
			return found;

		}

		// Before Windows 8.1, the first installed family with a glyph for the first character
		IDWriteFontCollection* collection = NULL;
		if (FAILED (factory->GetSystemFontCollection (&collection, FALSE))) return false;

		UINT32 character = FirstCharacter (wideText);
		UINT32 count = collection->GetFontFamilyCount ();

		for (UINT32 i = 0; i < count && !found; i++) {

			IDWriteFontFamily* fontFamily = NULL;
			if (FAILED (collection->GetFontFamily (i, &fontFamily))) continue;

			IDWriteFont* font = NULL;

			if (SUCCEEDED (fontFamily->GetFirstMatchingFont (weight, DWRITE_FONT_STRETCH_NORMAL, style, &font))) {

				BOOL exists = FALSE;

				if (SUCCEEDED (font->HasCharacter (character, &exists)) && exists) {

					found = GetFontFile (font, match);

				}

				font->Release ();

			}

			fontFamily->Release ();

		}

		collection->Release ();
		return found;

	}


	void SystemFonts::GetFamilyNames (std::vector<std::string>* names) {

		IDWriteFactory* factory = GetFactory ();
		if (factory == NULL) return;

		IDWriteFontCollection* collection = NULL;
		if (FAILED (factory->GetSystemFontCollection (&collection, FALSE))) return;

		std::wstring locale = GetUserLocale ();
		UINT32 count = collection->GetFontFamilyCount ();

		for (UINT32 i = 0; i < count; i++) {

			IDWriteFontFamily* fontFamily = NULL;
			if (FAILED (collection->GetFontFamily (i, &fontFamily))) continue;

			IDWriteLocalizedStrings* familyNames = NULL;

			if (SUCCEEDED (fontFamily->GetFamilyNames (&familyNames))) {

				// The name in the user's language, or else in English, or else the first
				UINT32 index = 0;
				BOOL exists = FALSE;
				familyNames->FindLocaleName (locale.c_str (), &index, &exists);
				if (!exists) familyNames->FindLocaleName (L"en-us", &index, &exists);
				if (!exists) index = 0;

				UINT32 length = 0;

				if (SUCCEEDED (familyNames->GetStringLength (index, &length))) {

					WCHAR* name = new WCHAR[length + 1];

					if (SUCCEEDED (familyNames->GetString (index, name, length + 1))) {

						names->push_back (ToUTF8 (name, (int)length));

					}

					delete[] name;

				}

				familyNames->Release ();

			}

			fontFamily->Release ();

		}

		collection->Release ();

	}



	#elif defined (HX_LINUX) && !defined (ANDROID) && !defined (EMSCRIPTEN)


	// fontconfig, loaded as the application asks for a font, as SDL loads the X11 libraries
	typedef unsigned char FcChar8;
	typedef unsigned int FcChar32;
	typedef int FcBool;
	typedef struct _FcPattern FcPattern;
	typedef struct _FcConfig FcConfig;
	typedef struct _FcCharSet FcCharSet;
	typedef struct _FcObjectSet FcObjectSet;
	typedef struct { int nfont; int sfont; FcPattern** fonts; } FcFontSet;
	typedef enum { FcResultMatch, FcResultNoMatch, FcResultTypeMismatch, FcResultNoId, FcResultOutOfMemory } FcResult;
	typedef enum { FcMatchPattern, FcMatchFont, FcMatchScan } FcMatchKind;

	static const int FC_WEIGHT_REGULAR = 80;
	static const int FC_WEIGHT_BOLD = 200;
	static const int FC_SLANT_ROMAN = 0;
	static const int FC_SLANT_ITALIC = 100;

	static struct {

		FcBool (*Init) ();
		FcPattern* (*PatternCreate) ();
		void (*PatternDestroy) (FcPattern*);
		FcBool (*PatternAddString) (FcPattern*, const char*, const FcChar8*);
		FcBool (*PatternAddInteger) (FcPattern*, const char*, int);
		FcResult (*PatternGetString) (const FcPattern*, const char*, int, FcChar8**);
		FcResult (*PatternGetInteger) (const FcPattern*, const char*, int, int*);
		FcResult (*PatternGetCharSet) (const FcPattern*, const char*, int, FcCharSet**);
		FcBool (*ConfigSubstitute) (FcConfig*, FcPattern*, FcMatchKind);
		void (*DefaultSubstitute) (FcPattern*);
		FcPattern* (*FontMatch) (FcConfig*, FcPattern*, FcResult*);
		FcFontSet* (*FontSort) (FcConfig*, FcPattern*, FcBool, FcCharSet**, FcResult*);
		FcFontSet* (*FontList) (FcConfig*, FcPattern*, FcObjectSet*);
		void (*FontSetDestroy) (FcFontSet*);
		FcBool (*CharSetHasChar) (const FcCharSet*, FcChar32);
		FcObjectSet* (*ObjectSetCreate) ();
		FcBool (*ObjectSetAdd) (FcObjectSet*, const char*);
		void (*ObjectSetDestroy) (FcObjectSet*);

	} fc;


	static bool LoadFontconfig () {

		static std::mutex mutex;
		static bool loaded = false;
		static bool available = false;

		std::lock_guard<std::mutex> lock (mutex);
		if (loaded) return available;
		loaded = true;

		void* library = SDL_LoadObject ("libfontconfig.so.1");
		if (!library) return false;

		#define LIME_FC_LOAD(name) *(void**)(&fc.name) = SDL_LoadFunction (library, "Fc" #name); if (!fc.name) return false;
		LIME_FC_LOAD (Init)
		LIME_FC_LOAD (PatternCreate)
		LIME_FC_LOAD (PatternDestroy)
		LIME_FC_LOAD (PatternAddString)
		LIME_FC_LOAD (PatternAddInteger)
		LIME_FC_LOAD (PatternGetString)
		LIME_FC_LOAD (PatternGetInteger)
		LIME_FC_LOAD (PatternGetCharSet)
		LIME_FC_LOAD (ConfigSubstitute)
		LIME_FC_LOAD (DefaultSubstitute)
		LIME_FC_LOAD (FontMatch)
		LIME_FC_LOAD (FontSort)
		LIME_FC_LOAD (FontList)
		LIME_FC_LOAD (FontSetDestroy)
		LIME_FC_LOAD (CharSetHasChar)
		LIME_FC_LOAD (ObjectSetCreate)
		LIME_FC_LOAD (ObjectSetAdd)
		LIME_FC_LOAD (ObjectSetDestroy)
		#undef LIME_FC_LOAD

		available = fc.Init ();
		return available;

	}


	static FcPattern* CreatePattern (const char* family, bool bold, bool italic) {

		FcPattern* pattern = fc.PatternCreate ();
		if (family != NULL && family[0] != 0) fc.PatternAddString (pattern, "family", (const FcChar8*)family);
		fc.PatternAddInteger (pattern, "weight", bold ? FC_WEIGHT_BOLD : FC_WEIGHT_REGULAR);
		fc.PatternAddInteger (pattern, "slant", italic ? FC_SLANT_ITALIC : FC_SLANT_ROMAN);
		return pattern;

	}


	static bool GetMatch (FcPattern* font, SystemFontMatch* match) {

		FcChar8* file = NULL;
		int index = 0;

		if (fc.PatternGetString (font, "file", 0, &file) != FcResultMatch || file == NULL) return false;
		if (fc.PatternGetInteger (font, "index", 0, &index) != FcResultMatch) index = 0;

		match->path = (const char*)file;
		// The upper bits of a variable font's index name one of its named instances
		match->index = index & 0xFFFF;
		return true;

	}


	// The first code point of UTF-8 text
	static FcChar32 FirstCharacter (const char* text) {

		const unsigned char* c = (const unsigned char*)text;
		if (c[0] < 0x80) return c[0];
		if ((c[0] & 0xE0) == 0xC0 && c[1]) return ((c[0] & 0x1F) << 6) | (c[1] & 0x3F);
		if ((c[0] & 0xF0) == 0xE0 && c[1] && c[2]) return ((c[0] & 0x0F) << 12) | ((c[1] & 0x3F) << 6) | (c[2] & 0x3F);
		if ((c[0] & 0xF8) == 0xF0 && c[1] && c[2] && c[3]) return ((c[0] & 0x07) << 18) | ((c[1] & 0x3F) << 12) | ((c[2] & 0x3F) << 6) | (c[3] & 0x3F);
		return 0xFFFD;

	}


	bool SystemFonts::Find (const char* family, bool bold, bool italic, SystemFontMatch* match) {

		if (family == NULL || family[0] == 0 || !LoadFontconfig ()) return false;

		FcPattern* pattern = CreatePattern (family, bold, italic);
		fc.ConfigSubstitute (NULL, pattern, FcMatchPattern);
		fc.DefaultSubstitute (pattern);

		FcResult result;
		FcPattern* font = fc.FontMatch (NULL, pattern, &result);
		fc.PatternDestroy (pattern);
		if (font == NULL) return false;

		// fontconfig always gives a font, so it has to be of the family asked for, by any of its
		// names, unless that was one of fontconfig's generic families, which it resolves itself
		bool generic = strcasecmp (family, "sans-serif") == 0 || strcasecmp (family, "serif") == 0 || strcasecmp (family, "monospace") == 0;
		bool found = generic;
		FcChar8* name = NULL;

		for (int i = 0; !found && fc.PatternGetString (font, "family", i, &name) == FcResultMatch; i++) {

			found = (name != NULL && strcasecmp ((const char*)name, family) == 0);

		}

		found = found && GetMatch (font, match);
		fc.PatternDestroy (font);
		return found;

	}


	bool SystemFonts::FindFallback (const char* text, const char* family, bool bold, bool italic, const char* language, SystemFontMatch* match) {

		if (text == NULL || text[0] == 0 || !LoadFontconfig ()) return false;

		FcChar32 character = FirstCharacter (text);
		FcPattern* pattern = CreatePattern (family, bold, italic);
		if (language != NULL && language[0] != 0) fc.PatternAddString (pattern, "lang", (const FcChar8*)language);
		fc.ConfigSubstitute (NULL, pattern, FcMatchPattern);
		fc.DefaultSubstitute (pattern);

		// The fonts in fontconfig's order for the family and language, of which the first with the
		// character is the one desktop text falls back on
		FcResult result;
		FcFontSet* fonts = fc.FontSort (NULL, pattern, 0, NULL, &result);
		fc.PatternDestroy (pattern);
		if (fonts == NULL) return false;

		bool found = false;

		for (int i = 0; i < fonts->nfont && !found; i++) {

			FcCharSet* charset = NULL;

			if (fc.PatternGetCharSet (fonts->fonts[i], "charset", 0, &charset) == FcResultMatch && charset && fc.CharSetHasChar (charset, character)) {

				found = GetMatch (fonts->fonts[i], match);

			}

		}

		fc.FontSetDestroy (fonts);
		return found;

	}


	void SystemFonts::GetFamilyNames (std::vector<std::string>* names) {

		if (!LoadFontconfig ()) return;

		FcPattern* pattern = fc.PatternCreate ();
		FcObjectSet* objects = fc.ObjectSetCreate ();
		fc.ObjectSetAdd (objects, "family");
		FcFontSet* fonts = fc.FontList (NULL, pattern, objects);
		fc.ObjectSetDestroy (objects);
		fc.PatternDestroy (pattern);
		if (fonts == NULL) return;

		for (int i = 0; i < fonts->nfont; i++) {

			// A font lists its family's names in each of its languages, the first being the default
			FcChar8* name = NULL;

			if (fc.PatternGetString (fonts->fonts[i], "family", 0, &name) == FcResultMatch && name != NULL) {

				names->push_back (std::string ((const char*)name));

			}

		}

		fc.FontSetDestroy (fonts);

	}


	#else


	// Lime's Haxe code reads Android's fonts, and the web and Windows Store applications have none to read
	bool SystemFonts::Find (const char* family, bool bold, bool italic, SystemFontMatch* match) {

		return false;

	}


	bool SystemFonts::FindFallback (const char* text, const char* family, bool bold, bool italic, const char* language, SystemFontMatch* match) {

		return false;

	}


	void SystemFonts::GetFamilyNames (std::vector<std::string>* names) {}


	#endif


}
