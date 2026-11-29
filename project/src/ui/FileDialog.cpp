#include <system/Mutex.h>
#include <system/System.h>
#include <ui/FileDialog.h>
#include <stdio.h>
#include <cstdlib>
#include <cstring>
#include <sstream>

#include <tinyfiledialogs.h>

#ifdef HX_WINDOWS
#define tinyfd_selectFolderDialog tinyfd_selectFolderDialogW
#define tinyfd_openFileDialog tinyfd_openFileDialogW
#define tinyfd_saveFileDialog tinyfd_saveFileDialogW

#define FD_STR(str) L##str
#else
#define FD_STR(str) str
#endif

using char_t = lime::FileDialog::char_t;
using string_t = std::basic_string<char_t>;

namespace lime {

	// tinyfiledialogs keeps what a dialog returns, and its other buffers, in static memory that the
	// next dialog frees or writes, so dialogs on two threads would corrupt each other. One opens at a
	// time, and what it returns is copied before the next can open.
	static Mutex dialogMutex;

	static bool is_null_or_empty (const char_t* str) {
		return str == nullptr || str[0] == 0;
	}

	static string_t copy_path (const char_t* path) {
		return is_null_or_empty (path) ? string_t () : string_t (path);
	}

	static string_t normalize_filter (const string_t& filter) {

		if (filter.empty () || filter.find (FD_STR('*')) != string_t::npos || filter.find (FD_STR('?')) != string_t::npos) {

			return filter;

		}

		if (filter[0] == FD_STR('.')) {

			return string_t (FD_STR("*")) + filter;

		}

		return string_t (FD_STR("*.")) + filter;

	}

	// A copy of a string a dialog reads, which can be in the garbage collector's
	// memory: the dialog runs while the collector is told this thread is blocked
	class DialogString {

		public:

			DialogString (const char_t* str) : value (str ? str : FD_STR("")), null (!str) {}

			const char_t* c_str () const { return null ? nullptr : value.c_str (); }

		private:

			string_t value;
			bool null;

	};


	static std::vector<string_t> normalize_filters (const char_t* filter) {

		std::vector<string_t> filters;

		if (filter) {

			string_t line;
			std::basic_stringstream<char_t> ss (filter);

			while (std::getline (ss, line, FD_STR(','))) {

				filters.push_back (normalize_filter (line));

			}

		}

		return filters;

	}

	string_t FileDialog::OpenDirectory (const char_t* title, const char_t* filter, const char_t* defaultPath) {

		// TODO: Filter?

		DialogString _title (title), _defaultPath (defaultPath);

		// The dialog stays open as long as the user keeps it open, so a collection
		// another thread starts meanwhile must not wait for this one
		System::GCEnterBlocking ();
		dialogMutex.Lock ();
		string_t path = copy_path (tinyfd_selectFolderDialog(_title.c_str (), _defaultPath.c_str ()));
		dialogMutex.Unlock ();
		System::GCExitBlocking ();

		return path;

	}


	string_t FileDialog::OpenFile (const char_t* title, const char_t* filter, const char_t* defaultPath) {

		std::vector<string_t> filters_vec = normalize_filters (filter);

		const int numFilters = filters_vec.size ();
		const char_t **filters = numFilters > 0 ? new const char_t*[numFilters] : NULL;
		if (numFilters > 0) {
			for (int index = 0; index < numFilters; index++) {
				filters[index] = filters_vec[index].c_str();
			}
		}

		DialogString _title (title), _defaultPath (defaultPath);

		System::GCEnterBlocking ();
		dialogMutex.Lock ();
		string_t path = copy_path (tinyfd_openFileDialog (_title.c_str (), _defaultPath.c_str (), numFilters, filters, NULL, 0));
		dialogMutex.Unlock ();
		System::GCExitBlocking ();

		delete[] filters;

		return path;

	}


	std::vector<string_t> FileDialog::OpenFiles (const char_t* title, const char_t* filter, const char_t* defaultPath) {
		std::vector<string_t> files;

		std::vector<string_t> filters_vec = normalize_filters (filter);

		const int numFilters = filters_vec.size ();
		const char_t **filters = numFilters > 0 ? new const char_t*[numFilters] : NULL;
		if (numFilters > 0) {
			for (int index = 0; index < numFilters; index++) {
				filters[index] = filters_vec[index].c_str();
			}
		}

		DialogString _title (title), _defaultPath (defaultPath);

		System::GCEnterBlocking ();
		dialogMutex.Lock ();
		string_t pathsCopy = copy_path (tinyfd_openFileDialog (_title.c_str (), _defaultPath.c_str (), numFilters, filters, NULL, 1));
		dialogMutex.Unlock ();
		System::GCExitBlocking ();

		delete[] filters;

		const char_t* paths = pathsCopy.c_str ();

		if (!is_null_or_empty(paths)) {

			char_t sep = FD_STR('|');

			const char_t* start = paths,
						* cur = paths;

			while (*cur) {
				if (*cur == sep) {
					files.emplace_back(start, cur - start);
					start = cur + 1;
				}

				cur++;
			}

			files.emplace_back(start, cur - start);

		}

		return files;

	}


	string_t FileDialog::SaveFile (const char_t* title, const char_t* filter, const char_t* defaultPath) {

		std::vector<string_t> filters_vec = normalize_filters (filter);
		const int numFilters = filters_vec.size () > 0 ? 1 : 0;
		const char_t* filters[] = { numFilters > 0 ? filters_vec[0].c_str () : NULL };

		DialogString _title (title), _defaultPath (defaultPath);

		System::GCEnterBlocking ();
		dialogMutex.Lock ();
		string_t path = copy_path (tinyfd_saveFileDialog (_title.c_str (), _defaultPath.c_str (), numFilters, numFilters > 0 ? filters : NULL, NULL));
		dialogMutex.Unlock ();
		System::GCExitBlocking ();

		return path;

	}


}
