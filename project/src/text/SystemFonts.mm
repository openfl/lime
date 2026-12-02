#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <text/SystemFonts.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include <limits.h>
#include <set>
#include <string.h>


namespace lime {


	static std::string ToUTF8 (CFStringRef string) {

		std::string result;
		if (string == NULL) return result;

		CFIndex size = CFStringGetMaximumSizeForEncoding (CFStringGetLength (string), kCFStringEncodingUTF8) + 1;
		char* buffer = new char[size];
		if (CFStringGetCString (string, buffer, size, kCFStringEncodingUTF8)) result = buffer;
		delete[] buffer;
		return result;

	}


	// Core Text names the file of a font, but not which face of a collection it is, so that is the
	// face FreeType finds with the same PostScript name
	static int GetFaceIndex (const char* path, const std::string& postScriptName) {

		FT_Library library;
		if (FT_Init_FreeType (&library) != 0) return 0;

		int result = 0;
		FT_Face face;

		if (FT_New_Face (library, path, -1, &face) == 0) {

			long count = face->num_faces;
			FT_Done_Face (face);

			for (long i = 0; i < count && count > 1; i++) {

				if (FT_New_Face (library, path, i, &face) == 0) {

					const char* name = FT_Get_Postscript_Name (face);
					bool same = (name != NULL && postScriptName == name);
					FT_Done_Face (face);

					if (same) {

						result = (int)i;
						break;

					}

				}

			}

		}

		FT_Done_FreeType (library);
		return result;

	}


	static bool GetMatch (CTFontDescriptorRef descriptor, SystemFontMatch* match) {

		CFURLRef url = (CFURLRef)CTFontDescriptorCopyAttribute (descriptor, kCTFontURLAttribute);
		CFStringRef postScriptName = (CFStringRef)CTFontDescriptorCopyAttribute (descriptor, kCTFontNameAttribute);
		std::string name = ToUTF8 (postScriptName);
		bool found = false;

		// The font Core Text draws for characters no font has, whose glyphs are boxes
		if (url && name != "LastResort") {

			char path[PATH_MAX];

			if (CFURLGetFileSystemRepresentation (url, true, (UInt8*)path, PATH_MAX)) {

				match->path = path;
				match->index = name.size () > 0 ? GetFaceIndex (path, name) : 0;
				found = true;

			}

		}

		if (url) CFRelease (url);
		if (postScriptName) CFRelease (postScriptName);
		return found;

	}


	static CFDictionaryRef CreateTraits (bool bold, bool italic) {

		CTFontSymbolicTraits symbolicTraits = (bold ? kCTFontBoldTrait : 0) | (italic ? kCTFontItalicTrait : 0);
		CFNumberRef number = CFNumberCreate (NULL, kCFNumberSInt32Type, &symbolicTraits);
		const void* keys[] = { kCTFontSymbolicTrait };
		const void* values[] = { number };
		CFDictionaryRef traits = CFDictionaryCreate (NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFRelease (number);
		return traits;

	}


	bool SystemFonts::Find (const char* family, bool bold, bool italic, SystemFontMatch* match) {

		if (family == NULL || family[0] == 0) return false;

		bool found = false;

		@autoreleasepool {

			CFStringRef name = CFStringCreateWithCString (NULL, family, kCFStringEncodingUTF8);
			if (name == NULL) return false;

			CFDictionaryRef traits = CreateTraits (bold, italic);
			const void* keys[] = { kCTFontFamilyNameAttribute, kCTFontTraitsAttribute };
			const void* values[] = { name, traits };
			CFDictionaryRef attributes = CFDictionaryCreate (NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
			CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes (attributes);

			// Only the family is required: the face closest to the traits is chosen in it, and a name
			// no family has gives nothing, where Core Text would otherwise give another font
			const void* mandatory[] = { kCTFontFamilyNameAttribute };
			CFSetRef mandatoryAttributes = CFSetCreate (NULL, mandatory, 1, &kCFTypeSetCallBacks);
			CTFontDescriptorRef matched = CTFontDescriptorCreateMatchingFontDescriptor (descriptor, mandatoryAttributes);

			if (matched) {

				found = GetMatch (matched, match);
				CFRelease (matched);

			}

			CFRelease (mandatoryAttributes);
			CFRelease (descriptor);
			CFRelease (attributes);
			CFRelease (traits);
			CFRelease (name);

		}

		return found;

	}


	bool SystemFonts::FindFallback (const char* text, const char* family, bool bold, bool italic, const char* language, SystemFontMatch* match) {

		if (text == NULL || text[0] == 0) return false;

		bool found = false;

		@autoreleasepool {

			CFStringRef string = CFStringCreateWithCString (NULL, text, kCFStringEncodingUTF8);
			if (string == NULL) return false;

			// The family asked for, or the system's font, as text falls back from it
			CFStringRef name = (family != NULL && family[0] != 0) ? CFStringCreateWithCString (NULL, family, kCFStringEncodingUTF8) : NULL;
			CTFontRef base = name ? CTFontCreateWithName (name, 12.0, NULL) : CTFontCreateUIFontForLanguage (kCTFontUIFontSystem, 12.0, NULL);

			if (base && (bold || italic)) {

				CTFontSymbolicTraits traits = (bold ? kCTFontBoldTrait : 0) | (italic ? kCTFontItalicTrait : 0);
				CTFontRef styled = CTFontCreateCopyWithSymbolicTraits (base, 0.0, NULL, traits, traits);

				if (styled) {

					CFRelease (base);
					base = styled;

				}

			}

			if (base) {

				CFRange range = CFRangeMake (0, CFStringGetLength (string));
				CTFontRef font = NULL;

				if (@available (macOS 10.15, iOS 13.0, tvOS 13.0, *)) {

					// The language chooses among the fonts for Han characters, as Japanese, Chinese
					// and Korean draw them differently
					CFStringRef languageName = (language != NULL && language[0] != 0) ? CFStringCreateWithCString (NULL, language, kCFStringEncodingUTF8) : NULL;
					font = CTFontCreateForStringWithLanguage (base, string, range, languageName);
					if (languageName) CFRelease (languageName);

				} else {

					font = CTFontCreateForString (base, string, range);

				}

				if (font) {

					CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor (font);

					if (descriptor) {

						found = GetMatch (descriptor, match);
						CFRelease (descriptor);

					}

					CFRelease (font);

				}

				CFRelease (base);

			}

			if (name) CFRelease (name);
			CFRelease (string);

		}

		return found;

	}


	void SystemFonts::GetFamilyNames (std::vector<std::string>* names) {

		@autoreleasepool {

			CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts (NULL);
			CFArrayRef descriptors = collection ? CTFontCollectionCreateMatchingFontDescriptors (collection) : NULL;
			std::set<std::string> seen;

			if (descriptors) {

				for (CFIndex i = 0; i < CFArrayGetCount (descriptors); i++) {

					CTFontDescriptorRef descriptor = (CTFontDescriptorRef)CFArrayGetValueAtIndex (descriptors, i);
					CFStringRef family = (CFStringRef)CTFontDescriptorCopyAttribute (descriptor, kCTFontFamilyNameAttribute);
					std::string name = ToUTF8 (family);
					if (family) CFRelease (family);

					// The system's own fonts for its interface have names that start with a dot
					if (name.size () > 0 && name[0] != '.' && seen.insert (name).second) {

						names->push_back (name);

					}

				}

				CFRelease (descriptors);

			}

			if (collection) CFRelease (collection);

		}

	}


}
