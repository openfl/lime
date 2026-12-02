#include <system/System.h>

#if defined (HX_WINDOWS)
#include <windows.h>
#include <string>
#else
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <string>
#endif


namespace lime {


	#if defined (HX_WINDOWS)
	static std::wstring ToWide (const char* text) {

		int length = MultiByteToWideChar (CP_UTF8, 0, text, -1, NULL, 0);
		if (length <= 0) return std::wstring ();

		std::wstring result (length, L'\0');
		MultiByteToWideChar (CP_UTF8, 0, text, -1, &result[0], length);
		result.resize (length - 1);
		return result;

	}
	#endif


	double System::GetAvailableSpace (const char* path) {

		if (!path || !path[0]) return -1;

		#if defined (HX_WINDOWS)
		// GetDiskFreeSpaceEx takes a folder, so a file's folder, or the nearest one that exists, is asked
		std::wstring folder = ToWide (path);

		while (!folder.empty ()) {

			ULARGE_INTEGER available;

			if (GetDiskFreeSpaceExW (folder.c_str (), &available, NULL, NULL)) {

				return (double)available.QuadPart;

			}

			// Up to the folder holding it, keeping the separator of a drive or root folder
			size_t separator = folder.find_last_of (L"\\/");
			if (separator == std::wstring::npos) break;

			std::wstring parent = folder.substr (0, (separator == 0 || folder[separator - 1] == L':') ? separator + 1 : separator);
			if (parent == folder) break;
			folder = parent;

		}

		return -1;
		#else
		// The space this user can use, which leaves out what is kept for the system
		struct statvfs info;
		if (statvfs (path, &info) != 0) return -1;
		return (double)info.f_bavail * (double)info.f_frsize;
		#endif

	}


	bool System::IsHidden (const char* path) {

		if (!path || !path[0]) return false;

		#if defined (HX_WINDOWS)
		// What Explorer hides. A name that starts with a dot is shown there
		std::wstring wide = ToWide (path);

		// A volume's root has the hidden attribute on NTFS, but Explorer shows
		// every drive, so a root, or a folder a volume is mounted at, is not
		// hidden (#2614)
		wchar_t full[MAX_PATH + 1];
		wchar_t root[MAX_PATH + 1];
		DWORD length = GetFullPathNameW (wide.c_str (), MAX_PATH, full, NULL);

		if (length > 0 && length < MAX_PATH && GetVolumePathNameW (full, root, MAX_PATH)) {

			if (full[length - 1] != L'\\') {

				full[length] = L'\\';
				full[length + 1] = 0;

			}

			if (_wcsicmp (full, root) == 0) return false;

		}

		DWORD attributes = GetFileAttributesW (wide.c_str ());
		return attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_HIDDEN) != 0;
		#else
		struct stat info;
		if (lstat (path, &info) != 0) return false;

		#if defined (__APPLE__)
		// The Finder also hides what has the hidden flag
		if (info.st_flags & UF_HIDDEN) return true;
		#endif

		// A name that starts with a dot, other than . and .., as ls and file managers leave out
		std::string name (path);
		while (name.size () > 1 && name[name.size () - 1] == '/') name.erase (name.size () - 1);
		size_t separator = name.find_last_of ('/');
		std::string base = separator == std::string::npos ? name : name.substr (separator + 1);
		return base.size () > 0 && base[0] == '.' && base != "." && base != "..";
		#endif

	}


	bool System::IsSymbolicLink (const char* path) {

		if (!path || !path[0]) return false;

		#if defined (HX_WINDOWS)
		// Junctions and other reparse points are links to Windows, as they are to AIR
		DWORD attributes = GetFileAttributesW (ToWide (path).c_str ());
		return attributes != INVALID_FILE_ATTRIBUTES && (attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
		#else
		struct stat info;
		return lstat (path, &info) == 0 && S_ISLNK (info.st_mode);
		#endif

	}


}
