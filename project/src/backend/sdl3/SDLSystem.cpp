#include <graphics/PixelFormat.h>
#include <math/Rectangle.h>
#include <system/Clipboard.h>
#include <system/Display.h>
#include <system/DisplayMode.h>
#include <system/JNI.h>
#include <system/Locale.h>
#include <system/System.h>

#ifdef HX_MACOS
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CGEventSource.h>
#endif

#ifdef __APPLE__
#include <mach/mach.h>
#endif

#if !defined (HX_WINDOWS)
#include <errno.h>
#include <sys/stat.h>
#endif

#ifdef HX_WINDOWS
#include <shlobj.h>
#include <stdio.h>
//#include <io.h>
//#include <fcntl.h>
#ifdef __MINGW32__
#ifndef CSIDL_MYDOCUMENTS
#define CSIDL_MYDOCUMENTS CSIDL_PERSONAL
#endif
#ifndef SHGFP_TYPE_CURRENT
#define SHGFP_TYPE_CURRENT 0
#endif
#endif
#if UNICODE
#define WIN_StringToUTF8(S) SDL_iconv_string("UTF-8", "UTF-16LE", (char *)(S), (SDL_wcslen(S)+1)*sizeof(WCHAR))
#define WIN_UTF8ToString(S) (WCHAR *)SDL_iconv_string("UTF-16LE", "UTF-8", (char *)(S), SDL_strlen(S)+1)
#else
#define WIN_StringToUTF8(S) SDL_iconv_string("UTF-8", "ASCII", (char *)(S), (SDL_strlen(S)+1))
#define WIN_UTF8ToString(S) SDL_iconv_string("ASCII", "UTF-8", (char *)(S), SDL_strlen(S)+1)
#endif
#endif

#ifdef ANDROID
#include <android/asset_manager_jni.h>
#endif

#include "SDLDisplay.h"
#include <string>
#include <cstddef>
#include <cstdlib>
#include <cstring>
#include <fstream>

#include <locale>
#include <codecvt>

using wstring_convert = std::wstring_convert<std::codecvt_utf8<wchar_t>>;


namespace lime {


	// A path as a wide string, or null where it isn't UTF-8, as a folder name in user-dirs.dirs may not be:
	// from_bytes throws then, and nothing caught it, which ended the process (#2624)
	static std::wstring* ToWide (const std::string& path) {

		try {

			wstring_convert converter;
			return new std::wstring (converter.from_bytes (path));

		} catch (...) {

			return 0;

		}

	}


	static int id_bounds;
	static int id_currentMode;
	static int id_dpi;
	static int id_height;
	static int id_name;
	static int id_orientation;
	static int id_pixelFormat;
	static int id_refreshRate;
	static int id_supportedModes;
	static int id_width;
	static int id_safeArea;
	static bool init = false;

	// The dots per inch the system draws at. SDL 3 no longer measures the display itself, and gives the scale of its
	// content, or on macOS the pixels in each point
	static float GetDisplayDPI (SDL_DisplayID displayID) {

		#if defined (HX_MACOS)
		const SDL_DisplayMode* mode = SDL_GetDesktopDisplayMode (displayID);
		return 72.0f * (mode && mode->pixel_density > 0 ? mode->pixel_density : 1.0f);
		#else
		float scale = SDL_GetDisplayContentScale (displayID);
		return 96.0f * (scale > 0 ? scale : 1.0f);
		#endif

	}


	static void SetDisplayMode (DisplayMode* mode, const SDL_DisplayMode* displayMode) {

		if (displayMode) SDLDisplay::GetMode (displayMode, mode);

	}


	const char* Clipboard::GetText () {

		if (HasDesktopText ()) {

			// Freed with free, as SDL's text is
			std::string text;
			if (!GetFormatText (0, &text)) return NULL;
			char* copy = (char*)malloc (text.size () + 1);
			if (copy) memcpy (copy, text.c_str (), text.size () + 1);
			return copy;

		}

		return SDL_GetClipboardText ();

	}


	bool Clipboard::HasText () {

		if (HasDesktopText ()) return HasFormat (0);
		return SDL_HasClipboardText ();

	}


	bool Clipboard::SetText (const char* text) {

		if (HasDesktopText () && SetDesktopText (text)) return true;
		return SDL_SetClipboardText (text);

	}


	void *JNI::GetEnv () {

		#ifdef ANDROID
		return SDL_GetAndroidJNIEnv ();
		#else
		return 0;
		#endif

	}


	std::string* Locale::GetPreferredLocales () {

		// The languages the user prefers, most preferred first, as "en-US,fr,ja"
		int count = 0;
		SDL_Locale** locales = SDL_GetPreferredLocales (&count);
		std::string* result = new std::string ();

		for (int i = 0; locales && i < count; i++) {

			if (!result->empty ()) result->append (",");
			result->append (locales[i]->language);

			if (locales[i]->country) {

				result->append ("-");
				result->append (locales[i]->country);

			}

		}

		SDL_free (locales);

		return result;

	}


	bool System::GetAllowScreenTimeout () {

		return SDL_ScreenSaverEnabled ();

	}


	#if !defined (HX_WINDOWS) && !defined (__APPLE__) && !defined (ANDROID)
	// Linux and other XDG desktops list the user's folders, named in the user's language, in
	// $XDG_CONFIG_HOME/user-dirs.dirs or ~/.config/user-dirs.dirs, with lines such as
	// XDG_DESKTOP_DIR="$HOME/Bureau". path keeps its English default when there is no such line.
	static void GetXDGUserDirectory (const char* name, const char* home, std::string* path) {

		const char* configHome = getenv ("XDG_CONFIG_HOME");
		std::string file;

		if (configHome != NULL && configHome[0] == '/') {

			file = std::string (configHome) + std::string ("/user-dirs.dirs");

		} else {

			file = std::string (home) + std::string ("/.config/user-dirs.dirs");

		}

		std::ifstream stream (file.c_str ());
		std::string key = std::string ("XDG_") + name + std::string ("_DIR");
		std::string line;

		while (std::getline (stream, line)) {

			// Lines starting with # are comments, and a value is "$HOME/..." or "/..." in quotes, with \ escaping a character
			size_t i = line.find_first_not_of (" \t");
			if (i == std::string::npos || line.compare (i, key.size (), key) != 0) continue;
			i = line.find_first_not_of (" \t", i + key.size ());
			if (i == std::string::npos || line[i] != '=') continue;
			i = line.find_first_not_of (" \t", i + 1);
			if (i == std::string::npos || line[i] != '"') continue;
			i++;

			std::string value;

			if (line.compare (i, 6, "$HOME/") == 0 || line.compare (i, 6, "$HOME\"") == 0) {

				value = home;
				i += 5;

			} else if (line.compare (i, 1, "/") != 0) {

				continue;

			}

			while (i < line.size () && line[i] != '"') {

				if (line[i] == '\\' && i + 1 < line.size ()) i++;
				value += line[i++];

			}

			if (i == line.size ()) continue;
			while (value.size () > 1 && value[value.size () - 1] == '/') value.erase (value.size () - 1);

			// The last line wins, as it does when the shell reads the file
			*path = value;

		}

	}
	#endif


	#if defined (HX_WINDOWS) && !defined (HX_WINRT)
	static std::wstring WideFromUTF8 (const char* text) {

		std::wstring result;
		if (text == NULL || text[0] == 0) return result;

		int length = MultiByteToWideChar (CP_UTF8, 0, text, -1, NULL, 0);

		if (length > 1) {

			result.resize (length - 1);
			MultiByteToWideChar (CP_UTF8, 0, text, -1, &result[0], length);

		}

		return result;

	}
	#elif !defined (HX_WINRT)
	// Makes each folder of an absolute path that is missing, as SDL_GetPrefPath does for
	// the storage directory
	static bool MakeDirectories (const std::string& path) {

		for (size_t i = 1; i <= path.size (); i++) {

			if (i == path.size () || path[i] == '/') {

				std::string part = path.substr (0, i);

				if (mkdir (part.c_str (), 0700) != 0 && errno != EEXIST) {

					return false;

				}

			}

		}

		return true;

	}
	#endif


	// The base of the cache directory, where the platform keeps the caches of every application
	static bool GetCacheBase (std::string* path) {

		#if defined (ANDROID)

		// Context.getCacheDir (), which belongs to this application already
		JNIEnv* env = (JNIEnv*)SDL_GetAndroidJNIEnv ();
		jobject activity = (jobject)SDL_GetAndroidActivity ();
		bool found = false;

		if (env && activity) {

			jclass activityClass = env->GetObjectClass (activity);
			jmethodID getCacheDir = env->GetMethodID (activityClass, "getCacheDir", "()Ljava/io/File;");
			jobject file = getCacheDir ? env->CallObjectMethod (activity, getCacheDir) : NULL;

			if (file && !env->ExceptionCheck ()) {

				jclass fileClass = env->GetObjectClass (file);
				jmethodID getAbsolutePath = env->GetMethodID (fileClass, "getAbsolutePath", "()Ljava/lang/String;");
				jstring absolutePath = getAbsolutePath ? (jstring)env->CallObjectMethod (file, getAbsolutePath) : NULL;

				if (absolutePath && !env->ExceptionCheck ()) {

					const char* chars = env->GetStringUTFChars (absolutePath, NULL);

					if (chars) {

						*path = chars;
						env->ReleaseStringUTFChars (absolutePath, chars);
						found = true;

					}

				}

				if (absolutePath) env->DeleteLocalRef (absolutePath);
				env->DeleteLocalRef (fileClass);

			}

			if (env->ExceptionCheck ()) env->ExceptionClear ();
			if (file) env->DeleteLocalRef (file);
			env->DeleteLocalRef (activityClass);

		}

		if (env && activity) env->DeleteLocalRef (activity);
		return found;

		#elif defined (IPHONE)

		std::wstring* caches = System::GetIOSDirectory (CACHE);
		if (!caches) return false;
		*path = wstring_convert ().to_bytes (*caches);
		delete caches;
		return true;

		#elif defined (HX_MACOS)

		const char* home = getenv ("HOME");
		if (home == NULL || home[0] != '/') return false;
		*path = std::string (home) + "/Library/Caches";
		return true;

		#elif !defined (HX_WINDOWS)

		const char* cacheHome = getenv ("XDG_CACHE_HOME");

		if (cacheHome != NULL && cacheHome[0] == '/') {

			*path = cacheHome;
			return true;

		}

		const char* home = getenv ("HOME");
		if (home == NULL || home[0] != '/') return false;
		*path = std::string (home) + "/.cache";
		return true;

		#else

		return false;

		#endif

	}


	std::wstring* System::GetDirectory (SystemDirectory type, const char* company, const char* title) {

		std::wstring* result = 0;
		System::GCEnterBlocking ();

		switch (type) {

			case APPLICATION: {

				// SDL keeps it
				const char* path = SDL_GetBasePath ();
				if (path != nullptr) result = ToWide (path);

				break;

			}

			case APPLICATION_STORAGE: {

				char* path = SDL_GetPrefPath (company, title);

				if (path != nullptr) {

					result = ToWide (path);
					SDL_free (path);

				}

				break;

			}

			case DESKTOP: {

				#if defined (HX_WINRT)

				Windows::Storage::StorageFolder^ folder = Windows::Storage::KnownFolders::HomeGroup;
				result = new std::wstring (folder->Path->Data ());

				#elif defined (HX_WINDOWS)

				WCHAR folderPath[MAX_PATH] = L"";
				SHGetFolderPathW (NULL, CSIDL_DESKTOPDIRECTORY, NULL, SHGFP_TYPE_CURRENT, folderPath);
				result = new std::wstring (folderPath);

				#elif defined (IPHONE)

				result = System::GetIOSDirectory (type);

				#elif !defined (ANDROID)

				char const* home = getenv ("HOME");

				if (home != NULL) {

					std::string fallback = std::string (home) + std::string ("/Desktop");
					std::string path = fallback;
					#ifndef __APPLE__
					GetXDGUserDirectory ("DESKTOP", home, &path);
					#endif
					result = ToWide (path);
					if (!result) result = ToWide (fallback);

				}

				#endif
				break;

			}

			case DOCUMENTS: {

				#if defined (HX_WINRT)

				Windows::Storage::StorageFolder^ folder = Windows::Storage::KnownFolders::DocumentsLibrary;
				result = new std::wstring (folder->Path->Data ());

				#elif defined (HX_WINDOWS)

				WCHAR folderPath[MAX_PATH] = L"";
				SHGetFolderPathW (NULL, CSIDL_MYDOCUMENTS, NULL, SHGFP_TYPE_CURRENT, folderPath);
				result = new std::wstring (folderPath);

				#elif defined (IPHONE)

				result = System::GetIOSDirectory (type);

				#elif defined (ANDROID)

				result = new std::wstring (L"/mnt/sdcard/Documents");

				#else

				char const* home = getenv ("HOME");

				if (home != NULL) {

					std::string fallback = std::string (home) + std::string ("/Documents");
					std::string path = fallback;
					#ifndef __APPLE__
					GetXDGUserDirectory ("DOCUMENTS", home, &path);
					#endif
					result = ToWide (path);
					if (!result) result = ToWide (fallback);

				}

				#endif
				break;

			}

			case FONTS: {

				#if defined (HX_WINRT)

				// TODO

				#elif defined (HX_WINDOWS)

				WCHAR folderPath[MAX_PATH] = L"";
				SHGetFolderPathW (NULL, CSIDL_FONTS, NULL, SHGFP_TYPE_CURRENT, folderPath);
				result = new std::wstring (folderPath);

				#elif defined (HX_MACOS)

				result = new std::wstring (L"/Library/Fonts");

				#elif defined (IPHONE)

				result = new std::wstring (L"/System/Library/Fonts");

				#elif defined (ANDROID)

				result = new std::wstring (L"/system/fonts");

				#else

				result = new std::wstring (L"/usr/share/fonts/truetype");

				#endif
				break;

			}

			case USER: {

				#if defined (HX_WINRT)

				Windows::Storage::StorageFolder^ folder = Windows::Storage::ApplicationData::Current->RoamingFolder;
				result = new std::wstring (folder->Path->Data ());

				#elif defined (HX_WINDOWS)

				WCHAR folderPath[MAX_PATH] = L"";
				SHGetFolderPathW (NULL, CSIDL_PROFILE, NULL, SHGFP_TYPE_CURRENT, folderPath);
				result = new std::wstring (folderPath);

				#elif defined (IPHONE)

				result = System::GetIOSDirectory (type);

				#elif defined (ANDROID)

				result = new std::wstring (L"/mnt/sdcard");

				#else

				char const* home = getenv ("HOME");

				if (home != NULL) {

					std::string path = std::string (home);
					result = ToWide (path);

				}

				#endif
				break;

			}

			case CACHE: {

				// A folder named after the company and the application, as the storage
				// directory is, beside the caches of other applications. Android gives
				// each application its own cache directory already.

				#if defined (HX_WINRT)

				Windows::Storage::StorageFolder^ folder = Windows::Storage::ApplicationData::Current->LocalCacheFolder;
				result = new std::wstring (folder->Path->Data ());

				#elif defined (HX_WINDOWS)

				WCHAR folderPath[MAX_PATH] = L"";

				if (title != NULL && title[0] != 0 && SUCCEEDED (SHGetFolderPathW (NULL, CSIDL_LOCAL_APPDATA, NULL, SHGFP_TYPE_CURRENT, folderPath))) {

					std::wstring path = std::wstring (folderPath);
					if (company != NULL && company[0] != 0) path += L"\\" + WideFromUTF8 (company);
					path += L"\\" + WideFromUTF8 (title);

					int error = SHCreateDirectoryExW (NULL, path.c_str (), NULL);

					if (error == ERROR_SUCCESS || error == ERROR_ALREADY_EXISTS || error == ERROR_FILE_EXISTS) {

						result = new std::wstring (path);

					}

				}

				#else

				std::string path;

				if (GetCacheBase (&path)) {

					#ifndef ANDROID
					if (title == NULL || title[0] == 0) break;
					if (company != NULL && company[0] != 0) path += std::string ("/") + company;
					path += std::string ("/") + title;
					#endif

					if (MakeDirectories (path)) {

						result = ToWide (path);

					}

				}

				#endif
				break;

			}

		}

		System::GCExitBlocking ();
		return result;

	}


	void* System::GetDisplay (bool useCFFIValue, int id) {

		if (useCFFIValue) {

			if (!init) {

				id_bounds = val_id ("bounds");
				id_currentMode = val_id ("currentMode");
				id_dpi = val_id ("dpi");
				id_height = val_id ("height");
				id_name = val_id ("name");
				id_orientation = val_id ("orientation");
				id_pixelFormat = val_id ("pixelFormat");
				id_refreshRate = val_id ("refreshRate");
				id_supportedModes = val_id ("supportedModes");
				id_width = val_id ("width");
				id_safeArea = val_id ("safeArea");
				init = true;

			}

			int numDisplays = GetNumDisplays ();

			if (id < 0 || id >= numDisplays) {

				return alloc_null ();

			}

			SDL_DisplayID displayID = SDLDisplay::GetID (id);

			if (!displayID) {

				return alloc_null ();

			}

			value display = alloc_empty_object ();
			const char* displayName = SDL_GetDisplayName (displayID);
			alloc_field (display, id_name, alloc_string (displayName ? displayName : ""));

			SDL_Rect bounds = { 0, 0, 0, 0 };
			SDLDisplay::GetBounds (displayID, &bounds);
			alloc_field (display, id_bounds, Rectangle (bounds.x, bounds.y, bounds.w, bounds.h).Value ());

			Rectangle safeAreaInsets;
			Display::GetSafeAreaInsets(id, &safeAreaInsets);
			alloc_field (display, id_safeArea,
				Rectangle (bounds.x + safeAreaInsets.x,
					bounds.y + safeAreaInsets.y,
					bounds.w - safeAreaInsets.x - safeAreaInsets.width,
					bounds.h - safeAreaInsets.y - safeAreaInsets.height).Value ());

			alloc_field (display, id_dpi, alloc_float (GetDisplayDPI (displayID)));

			SDL_DisplayOrientation orientation = SDL_GetCurrentDisplayOrientation (displayID);
			alloc_field (display, id_orientation, alloc_int (orientation));

			DisplayMode mode;

			SetDisplayMode (&mode, SDL_GetDesktopDisplayMode (displayID));

			alloc_field (display, id_currentMode, (value)mode.Value ());

			int numDisplayModes = 0;
			SDL_DisplayMode** displayModes = SDL_GetFullscreenDisplayModes (displayID, &numDisplayModes);
			value supportedModes = alloc_array (numDisplayModes);

			for (int i = 0; i < numDisplayModes; i++) {

				SetDisplayMode (&mode, displayModes ? displayModes[i] : NULL);

				val_array_set_i (supportedModes, i, (value)mode.Value ());

			}

			if (displayModes) {

				SDL_free (displayModes);

			}

			alloc_field (display, id_supportedModes, supportedModes);
			return display;

		} else {

			const int id_bounds = hl_hash_utf8 ("bounds");
			const int id_currentMode = hl_hash_utf8 ("currentMode");
			const int id_dpi = hl_hash_utf8 ("dpi");
			const int id_height = hl_hash_utf8 ("height");
			const int id_name = hl_hash_utf8 ("name");
			const int id_orientation = hl_hash_utf8 ("orientation");
			const int id_pixelFormat = hl_hash_utf8 ("pixelFormat");
			const int id_refreshRate = hl_hash_utf8 ("refreshRate");
			const int id_supportedModes = hl_hash_utf8 ("supportedModes");
			const int id_width = hl_hash_utf8 ("width");
			const int id_safeArea = hl_hash_utf8 ("safeArea");
			const int id_x = hl_hash_utf8 ("x");
			const int id_y = hl_hash_utf8 ("y");

			int numDisplays = GetNumDisplays ();

			if (id < 0 || id >= numDisplays) {

				return 0;

			}

			SDL_DisplayID displayID = SDLDisplay::GetID (id);

			if (!displayID) {

				return 0;

			}

			vdynamic* display = (vdynamic*)hl_alloc_dynobj ();

			const char* displayName = SDL_GetDisplayName (displayID);
			if (!displayName) displayName = "";
			char* _displayName = (char*)malloc(strlen(displayName) + 1);
			strcpy (_displayName, displayName);
			hl_dyn_setp (display, id_name, &hlt_bytes, _displayName);

			SDL_Rect bounds = { 0, 0, 0, 0 };
			SDLDisplay::GetBounds (displayID, &bounds);

			vdynamic* _bounds = (vdynamic*)hl_alloc_dynobj ();
			hl_dyn_seti (_bounds, id_x, &hlt_i32, bounds.x);
			hl_dyn_seti (_bounds, id_y, &hlt_i32, bounds.y);
			hl_dyn_seti (_bounds, id_width, &hlt_i32, bounds.w);
			hl_dyn_seti (_bounds, id_height, &hlt_i32, bounds.h);

			hl_dyn_setp (display, id_bounds, &hlt_dynobj, _bounds);

			Rectangle safeAreaInsets;
			Display::GetSafeAreaInsets(id, &safeAreaInsets);
			vdynamic* _safeArea = (vdynamic*)hl_alloc_dynobj ();
			hl_dyn_seti (_safeArea, id_x, &hlt_i32, bounds.x + safeAreaInsets.x);
			hl_dyn_seti (_safeArea, id_y, &hlt_i32, bounds.y + safeAreaInsets.y);
			hl_dyn_seti (_safeArea, id_width, &hlt_i32, bounds.w - safeAreaInsets.x - safeAreaInsets.width);
			hl_dyn_seti (_safeArea, id_height, &hlt_i32, bounds.h - safeAreaInsets.y - safeAreaInsets.height);

			hl_dyn_setp (display, id_safeArea, &hlt_dynobj, _safeArea);

			hl_dyn_setf (display, id_dpi, GetDisplayDPI (displayID));

			SDL_DisplayOrientation orientation = SDL_GetCurrentDisplayOrientation (displayID);
			hl_dyn_seti (display, id_orientation, &hlt_i32, orientation);

			DisplayMode mode;

			SetDisplayMode (&mode, SDL_GetDesktopDisplayMode (displayID));

			vdynamic* _displayMode = (vdynamic*)hl_alloc_dynobj ();
			hl_dyn_seti (_displayMode, id_height, &hlt_i32, mode.height);
			hl_dyn_seti (_displayMode, id_pixelFormat, &hlt_i32, mode.pixelFormat);
			hl_dyn_seti (_displayMode, id_refreshRate, &hlt_i32, mode.refreshRate);
			hl_dyn_seti (_displayMode, id_width, &hlt_i32, mode.width);
			hl_dyn_setp (display, id_currentMode, &hlt_dynobj, _displayMode);

			int numDisplayModes = 0;
			SDL_DisplayMode** displayModes = SDL_GetFullscreenDisplayModes (displayID, &numDisplayModes);

			hl_varray* supportedModes = (hl_varray*)hl_alloc_array (&hlt_dynobj, numDisplayModes);
			vdynamic** supportedModesData = hl_aptr (supportedModes, vdynamic*);

			for (int i = 0; i < numDisplayModes; i++) {

				SetDisplayMode (&mode, displayModes ? displayModes[i] : NULL);

				vdynamic* _displayMode = (vdynamic*)hl_alloc_dynobj ();
				hl_dyn_seti (_displayMode, id_height, &hlt_i32, mode.height);
				hl_dyn_seti (_displayMode, id_pixelFormat, &hlt_i32, mode.pixelFormat);
				hl_dyn_seti (_displayMode, id_refreshRate, &hlt_i32, mode.refreshRate);
				hl_dyn_seti (_displayMode, id_width, &hlt_i32, mode.width);

				*supportedModesData++ = _displayMode;

			}

			if (displayModes) {

				SDL_free (displayModes);

			}

			hl_dyn_setp (display, id_supportedModes, &hlt_array, supportedModes);
			return display;

		}

	}


	int System::GetNumDisplays () {

		return SDLDisplay::GetCount ();

	}


	double System::GetTimer () {

		return (double)SDL_GetTicks ();

	}


	// When the user last gave this application input, for the idle time of platforms that
	// don't report the system's own. Until then it counts from when the application started.
	static double lastUserInputTime = -1;


	void System::NoteUserInput () {

		lastUserInputTime = System::GetTimer ();

	}


	#if defined (HX_LINUX) && !defined (ANDROID)
	// XScreenSaver's idle time, through libXss as SDL loads its X11 libraries, so neither is linked
	struct LimeXScreenSaverInfo {

		unsigned long window;
		int state;
		int kind;
		unsigned long tilOrSince;
		unsigned long idle;
		unsigned long eventMask;

	};

	static double GetX11IdleTime () {

		typedef void* (*XOpenDisplayFunction) (const char*);
		typedef unsigned long (*XDefaultRootWindowFunction) (void*);
		typedef LimeXScreenSaverInfo* (*XScreenSaverAllocInfoFunction) ();
		typedef int (*XScreenSaverQueryInfoFunction) (void*, unsigned long, LimeXScreenSaverInfo*);
		typedef int (*XScreenSaverQueryExtensionFunction) (void*, int*, int*);

		static bool loaded = false;
		static void* display = NULL;
		static unsigned long root = 0;
		static LimeXScreenSaverInfo* info = NULL;
		static XScreenSaverQueryInfoFunction queryInfo = NULL;

		if (!loaded) {

			loaded = true;

			// Under Wayland, XWayland only sees input that goes to X11 clients
			const char* waylandDisplay = getenv ("WAYLAND_DISPLAY");
			if (waylandDisplay != NULL && waylandDisplay[0] != 0) return -1;

			void* x11 = SDL_LoadObject ("libX11.so.6");
			void* xss = x11 ? SDL_LoadObject ("libXss.so.1") : NULL;

			if (xss) {

				XOpenDisplayFunction openDisplay = (XOpenDisplayFunction)SDL_LoadFunction (x11, "XOpenDisplay");
				XDefaultRootWindowFunction defaultRootWindow = (XDefaultRootWindowFunction)SDL_LoadFunction (x11, "XDefaultRootWindow");
				XScreenSaverAllocInfoFunction allocInfo = (XScreenSaverAllocInfoFunction)SDL_LoadFunction (xss, "XScreenSaverAllocInfo");
				XScreenSaverQueryExtensionFunction queryExtension = (XScreenSaverQueryExtensionFunction)SDL_LoadFunction (xss, "XScreenSaverQueryExtension");
				queryInfo = (XScreenSaverQueryInfoFunction)SDL_LoadFunction (xss, "XScreenSaverQueryInfo");

				// The connection and the libraries stay open for later reads
				display = (openDisplay && defaultRootWindow && allocInfo && queryExtension && queryInfo) ? openDisplay (NULL) : NULL;
				int eventBase, errorBase;

				if (display && queryExtension (display, &eventBase, &errorBase)) {

					root = defaultRootWindow (display);
					info = allocInfo ();

				}

			}

		}

		if (info && queryInfo (display, root, info)) {

			return (double)info->idle;

		}

		return -1;

	}
	#endif


	double System::GetUserIdleTime () {

		double idleTime = -1;

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)

		LASTINPUTINFO info;
		info.cbSize = sizeof (LASTINPUTINFO);

		if (GetLastInputInfo (&info)) {

			// Both are 32-bit tick counts, so the difference is right across their wrap
			idleTime = (double)(DWORD)(GetTickCount () - info.dwTime);

		}

		#elif defined (HX_MACOS)

		double seconds = CGEventSourceSecondsSinceLastEventType (kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType);
		if (seconds >= 0) idleTime = seconds * 1000.0;

		#elif defined (HX_LINUX) && !defined (ANDROID)

		// While SDL keeps the screen saver off, as it does unless it is allowed, it resets X11's
		// screen saver every 30 seconds, which starts the idle time X11 reports again
		if (SDL_ScreenSaverEnabled ()) {

			idleTime = GetX11IdleTime ();

		}

		#endif

		if (idleTime < 0) {

			double now = System::GetTimer ();
			idleTime = now - (lastUserInputTime < 0 ? 0 : lastUserInputTime);

		}

		return idleTime;

	}


	double System::GetPrivateMemory () {

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)

		// PROCESS_MEMORY_COUNTERS_EX2, which older SDKs don't declare
		struct LimeProcessMemoryCounters {

			DWORD cb;
			DWORD PageFaultCount;
			SIZE_T PeakWorkingSetSize;
			SIZE_T WorkingSetSize;
			SIZE_T QuotaPeakPagedPoolUsage;
			SIZE_T QuotaPagedPoolUsage;
			SIZE_T QuotaPeakNonPagedPoolUsage;
			SIZE_T QuotaNonPagedPoolUsage;
			SIZE_T PagefileUsage;
			SIZE_T PeakPagefileUsage;
			SIZE_T PrivateUsage;
			SIZE_T PrivateWorkingSetSize;
			ULONG64 SharedCommitUsage;

		};

		typedef BOOL (WINAPI *GetProcessMemoryInfoFunction) (HANDLE, void*, DWORD);
		static GetProcessMemoryInfoFunction getProcessMemoryInfo = (GetProcessMemoryInfoFunction)GetProcAddress (GetModuleHandleW (L"kernel32.dll"), "K32GetProcessMemoryInfo");

		if (getProcessMemoryInfo) {

			LimeProcessMemoryCounters counters;
			memset (&counters, 0, sizeof (counters));
			counters.cb = sizeof (counters);

			// The private working set, as Task Manager's Memory column shows it, where Windows
			// reports it, or else the private bytes
			if (getProcessMemoryInfo (GetCurrentProcess (), &counters, sizeof (counters)) && counters.PrivateWorkingSetSize > 0) {

				return (double)counters.PrivateWorkingSetSize;

			}

			counters.cb = (DWORD)offsetof (LimeProcessMemoryCounters, PrivateWorkingSetSize);

			if (getProcessMemoryInfo (GetCurrentProcess (), &counters, counters.cb)) {

				return (double)counters.PrivateUsage;

			}

		}

		return -1;

		#elif defined (__APPLE__)

		// The physical footprint, which Activity Monitor and Xcode show as the memory of a process
		task_vm_info_data_t info;
		mach_msg_type_number_t count = TASK_VM_INFO_COUNT;

		if (task_info (mach_task_self (), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS && count >= TASK_VM_INFO_REV1_COUNT) {

			return (double)info.phys_footprint;

		}

		return -1;

		#elif defined (HX_LINUX) || defined (ANDROID)

		// The resident memory that isn't a mapped file or shared, or all resident memory on
		// kernels before 4.5, which don't separate it
		std::ifstream stream ("/proc/self/status");
		std::string line;
		double resident = -1;

		while (std::getline (stream, line)) {

			if (line.compare (0, 8, "RssAnon:") == 0) {

				return atof (line.c_str () + 8) * 1024.0;

			} else if (line.compare (0, 6, "VmRSS:") == 0) {

				resident = atof (line.c_str () + 6) * 1024.0;

			}

		}

		return resident;

		#else

		return -1;

		#endif

	}


	bool System::SetAllowScreenTimeout (bool allow) {

		if (allow) {

			SDL_EnableScreenSaver ();

		} else {

			SDL_DisableScreenSaver ();

		}

		return allow;

	}


	FILE* FILE_HANDLE::getFile () {

		// Only a file C opened is one. SDL 3 keeps what it reads a stream from to itself, and callers read the stream
		// then
		return stdioFile ? (FILE*)handle : NULL;

	}


	int FILE_HANDLE::getLength () {

		#ifndef HX_WINDOWS

		System::GCEnterBlocking ();
		int size;

		if (stdioFile) {

			FILE* file = (FILE*)handle;
			long position = file ? ::ftell (file) : -1;

			if (position >= 0 && ::fseek (file, 0, SEEK_END) == 0) {

				size = (int)::ftell (file);
				::fseek (file, position, SEEK_SET);

			} else {

				size = -1;

			}

		} else {

			size = (int)SDL_GetIOSize ((SDL_IOStream*)handle);

		}

		System::GCExitBlocking ();
		return size;

		#else

		return 0;

		#endif

	}


	bool FILE_HANDLE::isFile () {

		#ifndef HX_WINDOWS

		return stdioFile;

		#else

		return true;

		#endif

	}


	int fclose (FILE_HANDLE *stream) {

		#ifndef HX_WINDOWS

		if (stream) {

			System::GCEnterBlocking ();
			int code = stream->stdioFile ? ::fclose ((FILE*)stream->handle) : (SDL_CloseIO ((SDL_IOStream*)stream->handle) ? 0 : EOF);
			delete stream;
			System::GCExitBlocking ();
			return code;

		}

		return 0;

		#else

		if (stream) {

			System::GCEnterBlocking ();
			int code = ::fclose ((FILE*)stream->handle);
			delete stream;
			System::GCExitBlocking ();
			return code;

		}

		return 0;

		#endif

	}


	FILE_HANDLE *fdopen (int fd, const char *mode) {

		#ifndef HX_WINDOWS

		System::GCEnterBlocking ();
		FILE* result = ::fdopen (fd, mode);
		System::GCExitBlocking ();

		if (result) {

			return new FILE_HANDLE (result, true);

		}

		return NULL;

		#else

		FILE* result;

		System::GCEnterBlocking ();
		result = ::fdopen (fd, mode);
		System::GCExitBlocking ();

		if (result) {

			return new FILE_HANDLE (result, true);

		}

		return NULL;

		#endif

	}


	FILE_HANDLE *fopen (const char *filename, const char *mode) {

		#ifndef HX_WINDOWS

		SDL_IOStream *result;

		System::GCEnterBlocking ();

		#ifdef HX_MACOS

		result = SDL_IOFromFile (filename, "rb");

		if (!result) {

			CFStringRef str = CFStringCreateWithCString (NULL, filename, kCFStringEncodingUTF8);
			CFURLRef path = CFBundleCopyResourceURL (CFBundleGetMainBundle (), str, NULL, NULL);
			CFRelease (str);

			if (path) {

				str = CFURLCopyPath (path);
				CFIndex maxSize = CFStringGetMaximumSizeForEncoding (CFStringGetLength (str), kCFStringEncodingUTF8) + 1;
				char *buffer = (char *)malloc (maxSize);

				if (CFStringGetCString (str, buffer, maxSize, kCFStringEncodingUTF8)) {

					result = SDL_IOFromFile (buffer, "rb");

				}

				free (buffer);
				CFRelease (str);
				CFRelease (path);

			}

		}
		#else
		result = SDL_IOFromFile (filename, mode);
		#endif

		System::GCExitBlocking ();

		if (result) {

			return new FILE_HANDLE (result);

		}

		return NULL;

		#else

		FILE* result;
		std::wstring_convert<std::codecvt_utf8_utf16<wchar_t>> converter;
		std::wstring* wfilename = new std::wstring (converter.from_bytes (filename));
		std::wstring* wmode = new std::wstring (converter.from_bytes (mode));

		System::GCEnterBlocking ();
		result = ::_wfopen (wfilename->c_str(), wmode->c_str());
		System::GCExitBlocking ();

		delete wfilename;
		delete wmode;

		if (result) {

			return new FILE_HANDLE (result, true);

		}

		return NULL;

		#endif

	}


	size_t fread (void *ptr, size_t size, size_t count, FILE_HANDLE *stream) {

		if (size == 0) return 0;

		size_t nmem;
		System::GCEnterBlocking ();

		#ifndef HX_WINDOWS

		if (stream && stream->stdioFile) {

			nmem = ::fread (ptr, size, count, (FILE*)stream->handle);

		} else {

			nmem = SDL_ReadIO (stream ? (SDL_IOStream*)stream->handle : NULL, ptr, size * count) / size;

		}

		#else

		nmem = ::fread (ptr, size, count, (FILE*)stream->handle);

		#endif

		System::GCExitBlocking ();
		return nmem;

	}


	int fseek (FILE_HANDLE *stream, long int offset, int origin) {

		int success;
		System::GCEnterBlocking ();

		#ifndef HX_WINDOWS

		// 0 or -1, as C's fseek gives on Windows, where SDL_SeekIO gives the new offset, so a caller that
		// checked for 0, as the WAV decoder does, failed on every seek past the start
		if (stream && stream->stdioFile) {

			success = ::fseek ((FILE*)stream->handle, offset, origin);

		} else {

			success = SDL_SeekIO (stream ? (SDL_IOStream*)stream->handle : NULL, offset, (SDL_IOWhence)origin) < 0 ? -1 : 0;

		}

		#else

		success = ::fseek ((FILE*)stream->handle, offset, origin);

		#endif

		System::GCExitBlocking ();
		return success;

	}


	long int ftell (FILE_HANDLE *stream) {

		long int pos;
		System::GCEnterBlocking ();

		#ifndef HX_WINDOWS

		if (stream && stream->stdioFile) {

			pos = ::ftell ((FILE*)stream->handle);

		} else {

			pos = SDL_TellIO (stream ? (SDL_IOStream*)stream->handle : NULL);

		}

		#else

		pos = ::ftell ((FILE*)stream->handle);

		#endif

		System::GCExitBlocking ();
		return pos;

	}


	size_t fwrite (const void *ptr, size_t size, size_t count, FILE_HANDLE *stream) {

		if (size == 0) return 0;

		size_t nmem;
		System::GCEnterBlocking ();

		#ifndef HX_WINDOWS

		if (stream && stream->stdioFile) {

			nmem = ::fwrite (ptr, size, count, (FILE*)stream->handle);

		} else {

			nmem = SDL_WriteIO (stream ? (SDL_IOStream*)stream->handle : NULL, ptr, size * count) / size;

		}

		#else

		nmem = ::fwrite (ptr, size, count, (FILE*)stream->handle);

		#endif

		System::GCExitBlocking ();
		return nmem;

	}


}
