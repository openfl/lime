#ifndef LIME_SYSTEM_FILE_WATCHER_H
#define LIME_SYSTEM_FILE_WATCHER_H

#include <system/CFFI.h>
#include <system/Mutex.h>
#include <map>
#include <string>
#include <vector>

#ifdef RemoveDirectory
#undef RemoveDirectory
#endif

namespace lime {


	struct FileWatcherEvent {

		long watchID;
		std::string dir;
		std::string file;
		int action;
		std::string oldFile;

	};


	class FileWatcher {


		public:

			FileWatcher ();
			~FileWatcher ();

			long AddDirectory (const std::string directory, bool recursive);
			void QueueEvent (FileWatcherEvent event);
			void RemoveDirectory (long watchID);
			void TakeEvents (std::vector<FileWatcherEvent>* events);


		private:

			void* fileWatcher;
			Mutex* mutex;
			std::vector<FileWatcherEvent> queue;
			std::map<long, void*> listeners;


	};


}


#endif