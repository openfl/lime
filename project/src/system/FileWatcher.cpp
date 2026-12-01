// include order is important
#include <efsw/efsw.hpp>
#include <system/FileWatcher.h>
#include <app/Application.h>


namespace lime {


	class UpdateListener : public efsw::FileWatchListener {

		public:

			UpdateListener (FileWatcher* _watcher) {

				watcher = _watcher;

			}

			void handleFileAction (efsw::WatchID watchid, const std::string& dir, const std::string& filename, efsw::Action action, std::string oldFilename = "") {

				FileWatcherEvent event = { watchid, std::string (dir.begin (), dir.end ()), std::string (filename.begin (), filename.end ()), action, oldFilename };
				watcher->QueueEvent (event);

			}

			FileWatcher* watcher;

	};


	// It holds nothing of Haxe's: the callback is given to each update, so a FileWatcher
	// that watches nothing can be collected, and this deleted with it (#2729)
	FileWatcher::FileWatcher () {

		fileWatcher = 0;
		mutex = new Mutex ();

	}


	FileWatcher::~FileWatcher () {

		// Ends its thread, which may be queueing an event, before the queue goes
		if (fileWatcher) {

			delete (efsw::FileWatcher*)fileWatcher;

		}

		delete mutex;

		std::map<long, void*>::iterator it;

		for (it = listeners.begin (); it != listeners.end (); it++) {

			delete (UpdateListener*)listeners[it->first];

		}

	}


	long FileWatcher::AddDirectory (std::string directory, bool recursive) {

		bool started = (fileWatcher != 0);

		if (!started) {

			fileWatcher = new efsw::FileWatcher ();

		}

		UpdateListener* listener = new UpdateListener (this);
		efsw::WatchID watchID = ((efsw::FileWatcher*)fileWatcher)->addWatch (directory, listener, true);

		if (watchID >= 0) {

			listeners[watchID] = listener;

			if (!started) {

				((efsw::FileWatcher*)fileWatcher)->watch ();

			}

		} else {

			delete listener;

			if (!started) {

				delete (efsw::FileWatcher*)fileWatcher;
				fileWatcher = 0;

			}

		}

		return watchID;

	}


	void FileWatcher::QueueEvent (FileWatcherEvent event) {

		mutex->Lock ();
		queue.push_back (event);
		mutex->Unlock ();

		// Heard of in the application's next update, which an idle frame rate may have put a
		// long way off, so it is asked to be heard between frames. This is one of the watcher's
		// threads.
		Application::RequestDeliveryOfCurrent ();

	}


	void FileWatcher::RemoveDirectory (long watchID) {

		if (!fileWatcher || listeners.find (watchID) == listeners.end ()) return;

		((efsw::FileWatcher*)fileWatcher)->removeWatch (watchID);
		delete (UpdateListener*)listeners[watchID];
		listeners.erase (watchID);

		if (listeners.empty ()) {

			// Watching nothing, it ends its thread and closes what it held open now,
			// and what it heard and wasn't heard of is dropped
			delete (efsw::FileWatcher*)fileWatcher;
			fileWatcher = 0;

			mutex->Lock ();
			queue.clear ();
			mutex->Unlock ();

		}

	}


	// Takes what was heard since the last call, so the callback can run without the lock,
	// and can add or remove a directory
	void FileWatcher::TakeEvents (std::vector<FileWatcherEvent>* events) {

		mutex->Lock ();
		events->swap (queue);
		mutex->Unlock ();

	}


}