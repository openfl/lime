#ifndef LIME_UI_FILE_DIALOG_H
#define LIME_UI_FILE_DIALOG_H


#include <string>
#include <vector>


namespace lime {


	// Functions in this class return copies of what the dialog chose, empty where nothing was chosen.
	// Dialogs open one at a time, from any thread.
	class FileDialog {

		public:

#ifdef HX_WINDOWS
			using char_t = wchar_t;
#else
			using char_t = char;
#endif

			static std::basic_string<char_t> OpenDirectory(const char_t* title = nullptr, const char_t* filter = nullptr, const char_t* defaultPath = nullptr);
			static std::basic_string<char_t> OpenFile(const char_t* title = nullptr, const char_t* filter = nullptr, const char_t* defaultPath = nullptr);
			static std::vector<std::basic_string<char_t>> OpenFiles(const char_t* title = nullptr, const char_t* filter = nullptr, const char_t* defaultPath = nullptr);
			static std::basic_string<char_t> SaveFile(const char_t* title = nullptr, const char_t* filter = nullptr, const char_t* defaultPath = nullptr);

	};


}


#endif
