#ifndef LIME_TEXT_SYSTEM_FONTS_H
#define LIME_TEXT_SYSTEM_FONTS_H


#include <string>
#include <vector>


namespace lime {


	// A face of a font file the system has installed
	struct SystemFontMatch {

		std::string path;
		int index;

	};


	// Through the system's own font services: DirectWrite on Windows, Core Text on macOS and iOS,
	// and fontconfig on Linux. Android's fonts are read by Lime's Haxe code.
	class SystemFonts {

		public:

			// The face of an installed family closest to the weight and slant asked for, by any of the
			// family's names
			static bool Find (const char* family, bool bold, bool italic, SystemFontMatch* match);

			// An installed face with glyphs for the start of text, as the system chooses for text its fonts
			// don't have, after the family asked for. language is a BCP 47 tag, or null for the user's own.
			static bool FindFallback (const char* text, const char* family, bool bold, bool italic, const char* language, SystemFontMatch* match);

			// The name of every installed family, in the user's language where it has one
			static void GetFamilyNames (std::vector<std::string>* names);

	};


}


#endif
