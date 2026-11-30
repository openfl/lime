#include <curl/curl.h>
#include <system/CFFI.h>
#include <system/CFFIPointer.h>
#include <system/Mutex.h>
#include <system/System.h>
#include <system/ValuePointer.h>
#include <utils/Bytes.h>
#include <limits.h>
#include <string.h>
#include <algorithm>
#include <map>
#include <string>
#include <vector>

#if defined (LIME_MBEDTLS) && defined (_WIN32)
extern "C" void lime_threading_init ();
#endif


namespace lime {


	struct CURL_Progress {

		double dltotal;
		double dlnow;
		double ultotal;
		double ulnow;

	};

	struct CURL_XferInfo {

		curl_off_t dltotal;
		curl_off_t dlnow;
		curl_off_t ultotal;
		curl_off_t ulnow;

	};

	std::map<void*, std::vector<void*>* > curlMultiHandles;
	std::map<void*, ValuePointer*> curlMultiObjects;
	std::map<void*, void*> curlMultiReferences;
	std::map<void*, int> curlMultiRunningHandles;
	std::map<void*, bool> curlMultiValid;
	std::map<CURL*, void*> curlObjects;
	std::map<void*, bool> curlValid;
	std::map<void*, char*> errorBuffers;
	std::map<void*, ValuePointer*> headerCallbacks;
	std::map<void*, curl_slist*> headerSLists;
	std::map<void*, std::vector<char*>* > headerValues;
	std::map<void*, char*> postFields;
	std::map<void*, ValuePointer*> progressCallbacks;
	std::map<void*, CURL_Progress*> progressValues;
	std::map<void*, Bytes*> readBytes;
	std::map<void*, int> readBytesPosition;
	std::map<void*, ValuePointer*> readBytesRoot;
	// TODO: Switch to structs
	std::map<void*, char*> writeBuffers;
	std::map<void*, size_t> writeBufferPosition;
	std::map<void*, size_t> writeBufferSize;
	std::map<void*, Bytes*> writeBytes;
	// The multi handle that each easy handle's perform() runs its transfers on
	std::map<void*, CURLM*> performMultis;
	std::map<void*, ValuePointer*> writeBytesRoot;
	std::map<void*, ValuePointer*> writeCallbacks;
	std::map<void*, ValuePointer*> xferInfoCallbacks;
	std::map<void*, CURL_XferInfo*> xferInfoValues;
	Mutex curl_gc_mutex;
	std::vector<std::pair<void*, CURL*> > curlFinalized;
	std::vector<std::pair<void*, CURLM*> > curlMultiFinalized;
	Mutex curl_finalized_mutex;

	const std::string& CURL_GetCertificates ();
	void CURL_SetCertificates (CURL* curl);
	void CURL_UseOwnCertificates (CURL* curl, int option);

	#if defined (LIME_MBEDTLS) && defined (_WIN32)
	static struct CURL_ThreadingInit {

		CURL_ThreadingInit () {

			lime_threading_init ();

		}

	} curl_threading_init;
	#endif

	void free_header_values (const std::vector<char*>* values) {

		if (values) {

			for (auto it = values->begin (); it != values->end (); ++it) {

				free (*it);

			}

		}

	}


	// What a flush does after a header function returns, with the lock held:
	// stops, if it cleaned the handle up, leaves the rest of the lines, if it
	// took itself away or set another, or goes on (#2592)
	enum CURL_FlushNext { CURL_FLUSH_STOP, CURL_FLUSH_SKIP_HEADERS, CURL_FLUSH_CONTINUE };

	CURL_FlushNext curl_flush_next (void* handle, ValuePointer* headerCallback) {

		if (curlValid.find (handle) == curlValid.end ()) return CURL_FLUSH_STOP;
		if (headerCallbacks.find (handle) == headerCallbacks.end () || headerCallbacks[handle] != headerCallback) return CURL_FLUSH_SKIP_HEADERS;
		return CURL_FLUSH_CONTINUE;

	}

	void lock_curl_gc () {

		// The thread that holds the lock may allocate, and so wait for a
		// collection, which can't start until the threads waiting here are
		// known to be blocked

		if (!curl_gc_mutex.TryLock ()) {

			System::GCEnterBlocking ();
			curl_gc_mutex.Lock ();
			System::GCExitBlocking ();

		}

	}


	// For libcurl's callbacks, which read the handle maps. They run inside
	// curl_easy_perform or curl_multi_perform, where the thread is already
	// blocking for the collector, and the mutex is recursive, so the lock
	// curl_multi_perform holds around them is taken again.
	struct CURL_MapLock {

		CURL_MapLock () { curl_gc_mutex.Lock (); }
		~CURL_MapLock () { curl_gc_mutex.Unlock (); }

	};


	// libcurl only points at POSTFIELDS, which have to last until the
	// transfer, so the handle keeps a copy. COPYPOSTFIELDS would be dropped
	// by a POSTFIELDSIZE set afterwards.
	CURLcode set_post_fields (void* handle, CURL* curl, const char* fields) {

		char* copy = NULL;

		if (fields) {

			size_t size = strlen (fields) + 1;
			copy = (char*)malloc (size);
			memcpy (copy, fields, size);

		}

		lock_curl_gc ();

		CURLcode code = curl_easy_setopt (curl, CURLOPT_POSTFIELDS, copy);

		if (postFields.find (handle) != postFields.end ()) {

			free (postFields[handle]);
			postFields.erase (handle);

		}

		if (copy) postFields[handle] = copy;

		curl_gc_mutex.Unlock ();

		return code;

	}


	void release_post_fields (void* handle) {

		if (postFields.find (handle) != postFields.end ()) {

			free (postFields[handle]);
			postFields.erase (handle);

		}

	}


	void release_error_buffer (void* handle) {

		if (errorBuffers.find (handle) != errorBuffers.end ()) {

			free (errorBuffers[handle]);
			errorBuffers.erase (handle);

		}

	}


	// libcurl writes up to CURL_ERROR_SIZE bytes to ERRORBUFFER whenever a
	// transfer fails, which may be later and on the transfer thread, so the
	// handle owns that buffer rather than pointing at a string's
	CURLcode set_error_buffer (void* handle, CURL* curl, bool enable) {

		CURLcode code;

		lock_curl_gc ();

		if (enable) {

			bool owned = errorBuffers.find (handle) != errorBuffers.end ();
			char* buffer = owned ? errorBuffers[handle] : (char*)calloc (CURL_ERROR_SIZE, 1);

			code = curl_easy_setopt (curl, CURLOPT_ERRORBUFFER, buffer);

			if (code == CURLE_OK) {

				errorBuffers[handle] = buffer;

			} else if (!owned) {

				free (buffer);

			}

		} else {

			code = curl_easy_setopt (curl, CURLOPT_ERRORBUFFER, (char*)NULL);
			release_error_buffer (handle);

		}

		curl_gc_mutex.Unlock ();

		return code;

	}


	// Whether a setopt parameter turns the error buffer on: anything but
	// null or false, so a string, as the option once took, still does
	bool error_buffer_enabled (value parameter) {

		if (val_is_null (parameter)) return false;
		if (val_is_bool (parameter)) return val_bool (parameter);
		return true;

	}


	bool hl_error_buffer_enabled (vdynamic* parameter) {

		if (!parameter) return false;
		if (parameter->t->kind == HBOOL) return parameter->v.b;
		return true;

	}


	// The *_LARGE options take a curl_off_t, which a double passed in its
	// place isn't, and Haxe gives an Int or a Float for them (#2609)
	curl_off_t curl_off_value (value parameter) {

		if (val_is_null (parameter)) return 0;
		return (curl_off_t)val_number (parameter);

	}


	curl_off_t hl_curl_off_value (vdynamic* parameter) {

		if (!parameter) return 0;

		switch (parameter->t->kind) {

			case HUI8: return parameter->v.ui8;
			case HUI16: return parameter->v.ui16;
			case HI32: return parameter->v.i;
			case HI64: return parameter->v.i64;
			case HF32: return (curl_off_t)parameter->v.f;
			case HF64: return (curl_off_t)parameter->v.d;
			default: return 0;

		}

	}


	void release_curl (value handle, CURL* curl) {

		if (curlMultiReferences.find (handle) != curlMultiReferences.end ()) {

			value multi_handle = (value)curlMultiReferences[handle];
			curl_multi_remove_handle ((CURLM*)val_data (multi_handle), curl);
			curlMultiReferences.erase (handle);

			std::vector<void*>* handles = curlMultiHandles[multi_handle];

			if (handles->size () > 0) {

				for (std::vector<void*>::iterator it = handles->begin (); it != handles->end (); ++it) {

					if (*it == handle) {

						handles->erase (it);
						delete curlMultiObjects[handle];
						curlMultiObjects.erase (handle);
						break;

					}

				}

			}

		}

		if (curlValid.find (handle) != curlValid.end ()) {

			curlValid.erase (handle);
			curlObjects.erase (curl);
			curl_easy_cleanup (curl);

			if (writeBuffers[handle]) {

				free (writeBuffers[handle]);

			}

			writeBuffers.erase (handle);
			writeBufferPosition.erase (handle);
			writeBufferSize.erase (handle);

			if (performMultis.find (handle) != performMultis.end ()) {

				curl_multi_cleanup (performMultis[handle]);
				performMultis.erase (handle);

			}

		}

		// After curl_easy_cleanup, which is the last that may use them
		release_post_fields (handle);
		release_error_buffer (handle);

		ValuePointer* callback;
		Bytes* bytes;
		ValuePointer* bytesRoot;

		if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

			callback = headerCallbacks[handle];
			std::vector<char*>* values = headerValues[handle];
			headerCallbacks.erase (handle);
			headerValues.erase (handle);
			free_header_values (values);
			delete callback;
			delete values;

		}

		if (headerSLists.find (handle) != headerSLists.end ()) {

			curl_slist* chunk = headerSLists[handle];
			headerSLists.erase (handle);
			curl_slist_free_all (chunk);

		}

		if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

			callback = progressCallbacks[handle];
			CURL_Progress* progress = progressValues[handle];
			progressCallbacks.erase (handle);
			progressValues.erase (handle);
			delete callback;
			delete progress;

		}

		if (readBytes.find (handle) != readBytes.end ()) {

			bytes = readBytes[handle];
			bytesRoot = readBytesRoot[handle];
			readBytes.erase (handle);
			readBytesPosition.erase (handle);
			readBytesRoot.erase (handle);
			delete bytes;
			delete bytesRoot;

		}

		if (writeCallbacks.find (handle) != writeCallbacks.end ()) {

			callback = writeCallbacks[handle];
			bytes = writeBytes[handle];
			bytesRoot = writeBytesRoot[handle];
			writeCallbacks.erase (handle);
			writeBytes.erase (handle);
			writeBytesRoot.erase (handle);
			delete callback;
			delete bytes;
			delete bytesRoot;

		}

		if (xferInfoCallbacks.find (handle) != xferInfoCallbacks.end ()) {

			callback = xferInfoCallbacks[handle];
			CURL_XferInfo* info = xferInfoValues[handle];
			xferInfoCallbacks.erase (handle);
			xferInfoValues.erase (handle);
			delete callback;
			delete info;

		}

	}


	void hl_release_curl (HL_CFFIPointer* handle, CURL* curl) {

		if (curlMultiReferences.find (handle) != curlMultiReferences.end ()) {

			HL_CFFIPointer* multi_handle = (HL_CFFIPointer*)curlMultiReferences[handle];
			curl_multi_remove_handle ((CURLM*)multi_handle->ptr, curl);
			curlMultiReferences.erase (handle);

			std::vector<void*>* handles = curlMultiHandles[multi_handle];

			if (handles->size () > 0) {

				for (std::vector<void*>::iterator it = handles->begin (); it != handles->end (); ++it) {

					if (*it == handle) {

						handles->erase (it);
						delete curlMultiObjects[handle];
						curlMultiObjects.erase (handle);
						break;

					}

				}

			}

		}

		if (curlValid.find (handle) != curlValid.end ()) {

			curlValid.erase (handle);
			curlObjects.erase (curl);
			curl_easy_cleanup (curl);

			if (writeBuffers[handle]) {

				free (writeBuffers[handle]);

			}

			writeBuffers.erase (handle);
			writeBufferPosition.erase (handle);
			writeBufferSize.erase (handle);

			if (performMultis.find (handle) != performMultis.end ()) {

				curl_multi_cleanup (performMultis[handle]);
				performMultis.erase (handle);

			}

		}

		// After curl_easy_cleanup, which is the last that may use them
		release_post_fields (handle);
		release_error_buffer (handle);

		ValuePointer* callback;
		Bytes* bytes;
		ValuePointer* bytesRoot;

		if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

			callback = headerCallbacks[handle];
			std::vector<char*>* values = headerValues[handle];
			headerCallbacks.erase (handle);
			headerValues.erase (handle);
			free_header_values (values);
			delete callback;
			delete values;

		}

		if (headerSLists.find (handle) != headerSLists.end ()) {

			curl_slist* chunk = headerSLists[handle];
			headerSLists.erase (handle);
			curl_slist_free_all (chunk);

		}

		if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

			callback = progressCallbacks[handle];
			CURL_Progress* progress = progressValues[handle];
			progressCallbacks.erase (handle);
			progressValues.erase (handle);
			delete callback;
			delete progress;

		}

		if (readBytes.find (handle) != readBytes.end ()) {

			bytes = readBytes[handle];
			bytesRoot = readBytesRoot[handle];
			readBytes.erase (handle);
			readBytesPosition.erase (handle);
			readBytesRoot.erase (handle);
			delete bytesRoot;

		}

		if (writeCallbacks.find (handle) != writeCallbacks.end ()) {

			callback = writeCallbacks[handle];
			bytes = writeBytes[handle];
			bytesRoot = writeBytesRoot[handle];
			writeCallbacks.erase (handle);
			writeBytes.erase (handle);
			writeBytesRoot.erase (handle);
			delete callback;
			delete bytesRoot;

		}

		if (xferInfoCallbacks.find (handle) != xferInfoCallbacks.end ()) {

			callback = xferInfoCallbacks[handle];
			CURL_XferInfo* info = xferInfoValues[handle];
			xferInfoCallbacks.erase (handle);
			xferInfoValues.erase (handle);
			delete callback;
			delete info;

		}

	}


	void release_curl_multi (value handle, CURLM* multi) {

		if (curlMultiHandles.find (handle) != curlMultiHandles.end ()) {

			std::vector<void*>* handles = curlMultiHandles[handle];

			for (std::vector<void*>::iterator it = handles->begin (); it != handles->end (); ++it) {

				value curl_handle = (value)*it;
				CURL* curl = (CURL*)val_data (curl_handle);

				curlMultiReferences.erase (curl_handle);
				curl_multi_remove_handle (multi, curl);
				release_curl (curl_handle, curl);
				val_gc (curl_handle, 0);

				delete curlMultiObjects[curl_handle];
				curlMultiObjects.erase (curl_handle);

			}

			delete handles;
			curlMultiHandles.erase (handle);

		}

		if (curlMultiValid.find (handle) != curlMultiValid.end ()) {

			curlMultiValid.erase (handle);
			curlMultiRunningHandles.erase (handle);
			curl_multi_cleanup (multi);

		}

	}


	void hl_release_curl_multi (HL_CFFIPointer* handle, CURLM* multi) {

		if (curlMultiHandles.find (handle) != curlMultiHandles.end ()) {

			std::vector<void*>* handles = curlMultiHandles[handle];

			for (std::vector<void*>::iterator it = handles->begin (); it != handles->end (); ++it) {

				HL_CFFIPointer* curl_handle = (HL_CFFIPointer*)*it;
				CURL* curl = (CURL*)curl_handle->ptr;

				curlMultiReferences.erase (curl_handle);
				curl_multi_remove_handle (multi, curl);
				hl_release_curl (curl_handle, curl);
				curl_handle->finalizer = NULL;

				delete curlMultiObjects[curl_handle];
				curlMultiObjects.erase (curl_handle);

			}

			delete handles;
			curlMultiHandles.erase (handle);

		}

		if (curlMultiValid.find (handle) != curlMultiValid.end ()) {

			curlMultiValid.erase (handle);
			curlMultiRunningHandles.erase (handle);
			curl_multi_cleanup (multi);

		}

	}


	void release_finalized_curl () {

		std::vector<std::pair<void*, CURL*> > finalized;
		std::vector<std::pair<void*, CURLM*> > finalizedMulti;

		curl_finalized_mutex.Lock ();
		finalized.swap (curlFinalized);
		finalizedMulti.swap (curlMultiFinalized);
		curl_finalized_mutex.Unlock ();

		for (auto it = finalizedMulti.begin (); it != finalizedMulti.end (); ++it) {

			release_curl_multi ((value)it->first, it->second);

		}

		for (auto it = finalized.begin (); it != finalized.end (); ++it) {

			release_curl ((value)it->first, it->second);

		}

	}


	void hl_release_finalized_curl () {

		std::vector<std::pair<void*, CURL*> > finalized;
		std::vector<std::pair<void*, CURLM*> > finalizedMulti;

		curl_finalized_mutex.Lock ();
		finalized.swap (curlFinalized);
		finalizedMulti.swap (curlMultiFinalized);
		curl_finalized_mutex.Unlock ();

		for (auto it = finalizedMulti.begin (); it != finalizedMulti.end (); ++it) {

			hl_release_curl_multi ((HL_CFFIPointer*)it->first, it->second);

		}

		for (auto it = finalized.begin (); it != finalized.end (); ++it) {

			hl_release_curl ((HL_CFFIPointer*)it->first, it->second);

		}

	}


	// Finalizers run while the collector has the other threads stopped, and
	// one of them may hold curl_gc_mutex, so they only queue the handle for
	// the next thread that takes the lock to release

	void gc_curl (value handle) {

		if (!val_is_null (handle)) {

			curl_finalized_mutex.Lock ();
			curlFinalized.push_back (std::make_pair ((void*)handle, (CURL*)val_data (handle)));
			curl_finalized_mutex.Unlock ();

		}

	}


	void hl_gc_curl (HL_CFFIPointer* handle) {

		if (handle) {

			curl_finalized_mutex.Lock ();
			curlFinalized.push_back (std::make_pair ((void*)handle, (CURL*)handle->ptr));
			curl_finalized_mutex.Unlock ();

		}

	}


	void gc_curl_multi (value handle) {

		if (!val_is_null (handle)) {

			curl_finalized_mutex.Lock ();
			curlMultiFinalized.push_back (std::make_pair ((void*)handle, (CURLM*)val_data (handle)));
			curl_finalized_mutex.Unlock ();

		}

	}


	void hl_gc_curl_multi (HL_CFFIPointer* handle) {

		if (handle) {

			curl_finalized_mutex.Lock ();
			curlMultiFinalized.push_back (std::make_pair ((void*)handle, (CURLM*)handle->ptr));
			curl_finalized_mutex.Unlock ();

		}

	}


	void lime_curl_easy_cleanup (value handle) {

		if (!val_is_null (handle)) {

			lock_curl_gc ();
			release_finalized_curl ();
			release_curl (handle, (CURL*)val_data (handle));
			val_gc (handle, 0);
			curl_gc_mutex.Unlock ();

		}

	}


	HL_PRIM void HL_NAME(hl_curl_easy_cleanup) (HL_CFFIPointer* handle) {

		if (handle) {

			lock_curl_gc ();
			hl_release_finalized_curl ();
			hl_release_curl (handle, (CURL*)handle->ptr);
			handle->finalizer = NULL;
			curl_gc_mutex.Unlock ();

		}

	}


	// curl_easy_duphandle copies the options, so the clone's still point at
	// the original's header list and callback data. Give it its own.
	void curl_own_duplicated_state (void* handle, void* duphandle, CURL* dup) {

		if (headerSLists.find (handle) != headerSLists.end ()) {

			struct curl_slist* chunk = NULL;

			for (struct curl_slist* item = headerSLists[handle]; item; item = item->next) {

				chunk = curl_slist_append (chunk, item->data);

			}

			headerSLists[duphandle] = chunk;
			curl_easy_setopt (dup, CURLOPT_HTTPHEADER, chunk);

		}

		if (postFields.find (handle) != postFields.end ()) {

			// curl_easy_duphandle copies the pointer, not the data
			size_t size = strlen (postFields[handle]) + 1;
			char* copy = (char*)malloc (size);
			memcpy (copy, postFields[handle], size);
			postFields[duphandle] = copy;
			curl_easy_setopt (dup, CURLOPT_POSTFIELDS, copy);

		}

		if (errorBuffers.find (handle) != errorBuffers.end ()) {

			// Or the clone writes its errors to the original's buffer
			char* buffer = (char*)calloc (CURL_ERROR_SIZE, 1);
			errorBuffers[duphandle] = buffer;
			curl_easy_setopt (dup, CURLOPT_ERRORBUFFER, buffer);

		}

		if (headerCallbacks.find (duphandle) != headerCallbacks.end ()) curl_easy_setopt (dup, CURLOPT_HEADERDATA, duphandle);
		if (progressCallbacks.find (duphandle) != progressCallbacks.end ()) curl_easy_setopt (dup, CURLOPT_PROGRESSDATA, duphandle);
		if (writeCallbacks.find (duphandle) != writeCallbacks.end ()) curl_easy_setopt (dup, CURLOPT_WRITEDATA, duphandle);
		if (xferInfoCallbacks.find (duphandle) != xferInfoCallbacks.end ()) curl_easy_setopt (dup, CURLOPT_XFERINFODATA, duphandle);

		if (readBytes.find (duphandle) != readBytes.end ()) {

			curl_easy_setopt (dup, CURLOPT_READDATA, duphandle);
			curl_easy_setopt (dup, CURLOPT_SEEKDATA, duphandle);

		}

	}


	value lime_curl_easy_duphandle (value handle) {

		lock_curl_gc ();

		CURL* dup = curl_easy_duphandle ((CURL*)val_data(handle));
		value duphandle = CFFIPointer (dup, gc_curl);

		// The new handle may have the address of one that was collected
		release_finalized_curl ();

		curlValid[duphandle] = true;
		curlObjects[dup] = duphandle;

		value callbackValue;
		Bytes* bytes;
		value bytesValue;

		if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

			callbackValue = (value)headerCallbacks[handle]->Get ();
			headerCallbacks[duphandle] = new ValuePointer (callbackValue);
			headerValues[duphandle] = new std::vector<char*> ();

		}

		if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

			callbackValue = (value)progressCallbacks[handle]->Get ();
			progressCallbacks[duphandle] = new ValuePointer (callbackValue);
			progressValues[duphandle] = new CURL_Progress ();

		}

		if (readBytes.find (handle) != readBytes.end ()) {

			bytesValue = (value)readBytesRoot[handle]->Get ();
			bytes = new Bytes (bytesValue);
			readBytes[duphandle] = bytes;
			readBytesPosition[duphandle] = 0;
			readBytesRoot[duphandle] = new ValuePointer (bytesValue);

		}

		if (writeCallbacks.find (handle) != writeCallbacks.end ()) {

			callbackValue = (value)writeCallbacks[handle]->Get ();
			bytesValue = (value)writeBytesRoot[handle]->Get ();
			bytes = new Bytes (bytesValue);
			writeCallbacks[duphandle] = new ValuePointer (callbackValue);
			writeBuffers[duphandle] = NULL;
			writeBufferPosition[duphandle] = 0;
			writeBufferSize[duphandle] = 0;
			writeBytes[duphandle] = bytes;
			writeBytesRoot[duphandle] = new ValuePointer (bytesValue);

		}

		if (xferInfoCallbacks.find (handle) != xferInfoCallbacks.end ()) {

			callbackValue = (value)xferInfoCallbacks[handle]->Get ();
			xferInfoCallbacks[duphandle] = new ValuePointer (callbackValue);
			xferInfoValues[duphandle] = new CURL_XferInfo ();

		}

		curl_own_duplicated_state (handle, duphandle, dup);

		curl_gc_mutex.Unlock ();

		return duphandle;

	}


	HL_PRIM HL_CFFIPointer* HL_NAME(hl_curl_easy_duphandle) (HL_CFFIPointer* handle) {

		lock_curl_gc ();

		CURL* dup = curl_easy_duphandle ((CURL*)handle->ptr);
		HL_CFFIPointer* duphandle = HLCFFIPointer (dup, (hl_finalizer)hl_gc_curl);

		// The new handle may have the address of one that was collected
		hl_release_finalized_curl ();

		curlValid[duphandle] = true;
		curlObjects[dup] = duphandle;

		vclosure* callbackValue;
		Bytes* bytes;

		if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

			callbackValue = (vclosure*)headerCallbacks[handle]->Get ();
			headerCallbacks[duphandle] = new ValuePointer (callbackValue);
			headerValues[duphandle] = new std::vector<char*> ();

		}

		if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

			callbackValue = (vclosure*)progressCallbacks[handle]->Get ();
			progressCallbacks[duphandle] = new ValuePointer (callbackValue);
			progressValues[duphandle] = new CURL_Progress ();

		}

		if (readBytes.find (handle) != readBytes.end ()) {

			readBytes[duphandle] = readBytes[handle];
			readBytesPosition[duphandle] = 0;
			readBytesRoot[duphandle] = new ValuePointer ((vobj*)readBytes[handle]);

		}

		if (writeCallbacks.find (handle) != writeCallbacks.end ()) {

			callbackValue = (vclosure*)writeCallbacks[handle]->Get ();
			writeCallbacks[duphandle] = new ValuePointer (callbackValue);
			writeBuffers[duphandle] = NULL;
			writeBufferPosition[duphandle] = 0;
			writeBufferSize[duphandle] = 0;
			writeBytes[duphandle] = writeBytes[handle];
			writeBytesRoot[duphandle] = new ValuePointer ((vobj*)writeBytes[handle]);

		}

		if (xferInfoCallbacks.find (handle) != xferInfoCallbacks.end ()) {

			callbackValue = (vclosure*)xferInfoCallbacks[handle]->Get ();
			xferInfoCallbacks[duphandle] = new ValuePointer (callbackValue);
			xferInfoValues[duphandle] = new CURL_XferInfo ();

		}

		curl_own_duplicated_state (handle, duphandle, dup);

		curl_gc_mutex.Unlock ();

		return duphandle;

	}


	value lime_curl_easy_escape (value curl, HxString url, int length) {

		// The string's UTF-8 bytes, as hxcpp may hold it as UTF-16
		const char* text = url.__s ? hxs_utf8 (url, nullptr) : NULL;
		if (!text) return alloc_null ();

		char* result = curl_easy_escape ((CURL*)val_data(curl), text, length);
		if (!result) return alloc_null ();

		value _result = alloc_string (result);
		curl_free (result);
		return _result;

	}


	HL_PRIM vbyte* HL_NAME(hl_curl_easy_escape) (HL_CFFIPointer* curl, hl_vstring* url, int length) {

		char* result = curl_easy_escape ((CURL*)curl->ptr, url ? hl_to_utf8 (url->bytes) : NULL, length);
		if (!result) return NULL;

		vbyte* _result = hl_copy_bytes ((const vbyte*)result, (int)strlen (result) + 1);
		curl_free (result);
		return _result;

	}


	void lime_curl_easy_flush (value easy_handle) {

		lock_curl_gc ();
		int code;

		if (headerCallbacks.find (easy_handle) != headerCallbacks.end ()) {

			// The lines are taken from the handle first, as a callback that
			// calls cleanup() frees its list, and with it the callback (#2592)
			std::vector<char*> lines;
			lines.swap (*headerValues[easy_handle]);
			ValuePointer* headerCallback = headerCallbacks[easy_handle];

			for (size_t i = 0; i < lines.size (); i++) {

				curl_gc_mutex.Unlock ();
				headerCallback->Call (alloc_string (lines[i]));
				lock_curl_gc ();

				CURL_FlushNext next = curl_flush_next (easy_handle, headerCallback);

				if (next == CURL_FLUSH_STOP) {

					free_header_values (&lines);
					curl_gc_mutex.Unlock ();
					return;

				}

				if (next == CURL_FLUSH_SKIP_HEADERS) break;

			}

			free_header_values (&lines);

		}

		if (writeBuffers.find (easy_handle) != writeBuffers.end ()) {

			char* buffer = writeBuffers[easy_handle];
			int position = (int)writeBufferPosition[easy_handle];
			int length = (int)writeBufferSize[easy_handle];

			if (buffer && position > 0) {

				if (writeCallbacks.find (easy_handle) != writeCallbacks.end ()) {

					ValuePointer* writeCallback = writeCallbacks[easy_handle];
					ValuePointer* bytesRoot = writeBytesRoot[easy_handle];

					Bytes* bytes = writeBytes[easy_handle];
					if (bytes->length < position) bytes->Resize (position);
					memcpy ((char*)bytes->b, buffer, position);
					// free (buffer);
					// writeBuffers[easy_handle] = NULL;
					// writeBufferSize[easy_handle] = 0;
					writeBufferPosition[easy_handle] = 0;

					value _bytes = bytes->Value ((value)bytesRoot->Get ());

					curl_gc_mutex.Unlock ();
					length = val_int ((value)writeCallback->Call (_bytes, alloc_int (position)));
					lock_curl_gc ();

					if (length == CURL_WRITEFUNC_PAUSE) {

						// TODO: Handle pause

					}

				}

			}

		}

		if (progressCallbacks.find (easy_handle) != progressCallbacks.end ()) {

			CURL_Progress* progress = progressValues[easy_handle];
			ValuePointer* progressCallback = progressCallbacks[easy_handle];

			curl_gc_mutex.Unlock ();
			code = val_int ((value)progressCallback->Call (alloc_float (progress->dltotal), alloc_float (progress->dlnow), alloc_float (progress->ultotal), alloc_float (progress->ulnow)));
			lock_curl_gc ();

			if (code != 0) { // CURLE_OK

				// TODO: Abort

			}

		}

		if (xferInfoCallbacks.find (easy_handle) != xferInfoCallbacks.end ()) {

			CURL_XferInfo* xferInfo = xferInfoValues[easy_handle];
			ValuePointer* xferInfoCallback = xferInfoCallbacks[easy_handle];

			curl_gc_mutex.Unlock ();
			code = val_int ((value)xferInfoCallback->Call (alloc_int (xferInfo->dltotal), alloc_int (xferInfo->dlnow), alloc_int (xferInfo->ultotal), alloc_int (xferInfo->ulnow)));
			lock_curl_gc ();

			if (code != 0) {

				// TODO: Abort

			}

		}

		curl_gc_mutex.Unlock ();

	}


	HL_PRIM void HL_NAME(hl_curl_easy_flush) (HL_CFFIPointer* easy_handle) {

		lock_curl_gc ();
		int code;

		if (headerCallbacks.find (easy_handle) != headerCallbacks.end ()) {

			// The lines are taken from the handle first, as a callback that
			// calls cleanup() frees its list, and with it the callback (#2592)
			std::vector<char*> lines;
			lines.swap (*headerValues[easy_handle]);
			ValuePointer* headerCallback = headerCallbacks[easy_handle];

			for (size_t i = 0; i < lines.size (); i++) {

				vdynamic* bytes = hl_alloc_dynamic (&hlt_bytes);
				bytes->v.bytes = (vbyte*)lines[i];

				curl_gc_mutex.Unlock ();
				headerCallback->Call (bytes);
				lock_curl_gc ();

				CURL_FlushNext next = curl_flush_next (easy_handle, headerCallback);

				if (next == CURL_FLUSH_STOP) {

					free_header_values (&lines);
					curl_gc_mutex.Unlock ();
					return;

				}

				if (next == CURL_FLUSH_SKIP_HEADERS) break;

			}

			free_header_values (&lines);

		}

		if (writeBuffers.find (easy_handle) != writeBuffers.end ()) {

			char* buffer = writeBuffers[easy_handle];
			int position = (int)writeBufferPosition[easy_handle];
			int length = (int)writeBufferSize[easy_handle];

			if (buffer && position > 0) {

				if (writeCallbacks.find (easy_handle) != writeCallbacks.end ()) {

					ValuePointer* writeCallback = writeCallbacks[easy_handle];

					Bytes* bytes = writeBytes[easy_handle];
					if (bytes->length < position) bytes->Resize (position);
					memcpy ((char*)bytes->b, buffer, position);
					// free (buffer);
					// writeBuffers[easy_handle] = NULL;
					// writeBufferSize[easy_handle] = 0;
					writeBufferPosition[easy_handle] = 0;

					vdynamic* pos = hl_alloc_dynamic (&hlt_i32);
					pos->v.i = position;

					curl_gc_mutex.Unlock ();
					vdynamic* _length = (vdynamic*)writeCallback->Call (bytes, pos);
					length = (_length != NULL ? _length->v.i : 0);
					lock_curl_gc ();

					if (length == CURL_WRITEFUNC_PAUSE) {

						// TODO: Handle pause

					}

				}

			}

		}

		if (progressCallbacks.find (easy_handle) != progressCallbacks.end ()) {

			CURL_Progress* progress = progressValues[easy_handle];
			ValuePointer* progressCallback = progressCallbacks[easy_handle];

			vdynamic* dltotal = hl_alloc_dynamic (&hlt_f64);
			vdynamic* dlnow = hl_alloc_dynamic (&hlt_f64);
			vdynamic* ultotal = hl_alloc_dynamic (&hlt_f64);
			vdynamic* ulnow = hl_alloc_dynamic (&hlt_f64);

			dltotal->v.d = progress->dltotal;
			dlnow->v.d = progress->dlnow;
			ultotal->v.d = progress->ultotal;
			ulnow->v.d = progress->ulnow;

			curl_gc_mutex.Unlock ();
			vdynamic* _code = (vdynamic*)progressCallback->Call (dltotal, dlnow, ultotal, ulnow);
			code = (_code != NULL ? _code->v.i : 0);
			lock_curl_gc ();

			if (code != 0) { // CURLE_OK

				// TODO: Abort

			}

		}

		if (xferInfoCallbacks.find (easy_handle) != xferInfoCallbacks.end ()) {

			CURL_XferInfo* xferInfo = xferInfoValues[easy_handle];
			ValuePointer* xferInfoCallback = xferInfoCallbacks[easy_handle];

			vdynamic* dltotal = hl_alloc_dynamic (&hlt_i32);
			vdynamic* dlnow = hl_alloc_dynamic (&hlt_i32);
			vdynamic* ultotal = hl_alloc_dynamic (&hlt_i32);
			vdynamic* ulnow = hl_alloc_dynamic (&hlt_i32);

			dltotal->v.i = xferInfo->dltotal;
			dlnow->v.i = xferInfo->dlnow;
			ultotal->v.i = xferInfo->ultotal;
			ulnow->v.i = xferInfo->ulnow;

			curl_gc_mutex.Unlock ();
			vdynamic* _code = (vdynamic*)xferInfoCallback->Call (dltotal, dlnow, ultotal, ulnow);
			code = (_code != NULL ? _code->v.i : 0);
			lock_curl_gc ();

			if (code != 0) {

				// TODO: Abort

			}

		}

		curl_gc_mutex.Unlock ();

	}


	value lime_curl_easy_getinfo (value curl, int info) {

		CURLcode code = CURLE_OK;
		CURL* handle = (CURL*)val_data(curl);
		CURLINFO type = (CURLINFO)info;

		switch (type) {

			case CURLINFO_EFFECTIVE_URL:
			case CURLINFO_REDIRECT_URL:
			case CURLINFO_CONTENT_TYPE:
			case CURLINFO_PRIVATE:
			case CURLINFO_PRIMARY_IP:
			case CURLINFO_LOCAL_IP:
			case CURLINFO_FTP_ENTRY_PATH:
			case CURLINFO_RTSP_SESSION_ID:
			case CURLINFO_SCHEME:

			{
				char* stringValue = NULL;
				code = curl_easy_getinfo (handle, type, &stringValue);
				return (code == CURLE_OK && stringValue) ? alloc_string (stringValue) : alloc_null ();
			}

			case CURLINFO_SIZE_UPLOAD_T:
			case CURLINFO_SIZE_DOWNLOAD_T:
			case CURLINFO_SPEED_DOWNLOAD_T:
			case CURLINFO_SPEED_UPLOAD_T:
			case CURLINFO_CONTENT_LENGTH_DOWNLOAD_T:
			case CURLINFO_CONTENT_LENGTH_UPLOAD_T:
			{
				// 64 bits, where a long is 32 on Windows
				curl_off_t offValue = 0;
				code = curl_easy_getinfo (handle, type, &offValue);
				if (offValue >= INT_MIN && offValue <= INT_MAX) return alloc_int ((int)offValue);
				return alloc_float ((double)offValue);
			}

			case CURLINFO_RESPONSE_CODE:
			case CURLINFO_HTTP_CONNECTCODE:
			case CURLINFO_FILETIME:
			case CURLINFO_REDIRECT_COUNT:
			case CURLINFO_HEADER_SIZE:
			case CURLINFO_REQUEST_SIZE:
			case CURLINFO_SSL_VERIFYRESULT:
			case CURLINFO_HTTPAUTH_AVAIL:
			case CURLINFO_PROXYAUTH_AVAIL:
			case CURLINFO_OS_ERRNO:
			case CURLINFO_NUM_CONNECTS:
			case CURLINFO_PRIMARY_PORT:
			case CURLINFO_LOCAL_PORT:
			case CURLINFO_LASTSOCKET:
			case CURLINFO_CONDITION_UNMET:
			case CURLINFO_RTSP_CLIENT_CSEQ:
			case CURLINFO_RTSP_SERVER_CSEQ:
			case CURLINFO_RTSP_CSEQ_RECV:
			case CURLINFO_HTTP_VERSION:
			case CURLINFO_PROXY_SSL_VERIFYRESULT:
			case CURLINFO_PROTOCOL:
			{
				long intValue = 0;
				code = curl_easy_getinfo (handle, type, &intValue);
				return alloc_int (intValue);
			}

			case CURLINFO_TOTAL_TIME:
			case CURLINFO_NAMELOOKUP_TIME:
			case CURLINFO_CONNECT_TIME:
			case CURLINFO_APPCONNECT_TIME:
			case CURLINFO_PRETRANSFER_TIME:
			case CURLINFO_STARTTRANSFER_TIME:
			case CURLINFO_REDIRECT_TIME:
			case CURLINFO_SIZE_UPLOAD:
			case CURLINFO_SIZE_DOWNLOAD:
			case CURLINFO_SPEED_DOWNLOAD:
			case CURLINFO_SPEED_UPLOAD:
			case CURLINFO_CONTENT_LENGTH_DOWNLOAD:
			case CURLINFO_CONTENT_LENGTH_UPLOAD:

				double floatValue;
				code = curl_easy_getinfo (handle, type, &floatValue);
				return alloc_float (floatValue);
				break;

			case CURLINFO_COOKIELIST:
			{
				struct curl_slist *cookies;
				code = curl_easy_getinfo(handle, CURLINFO_COOKIELIST, &cookies);
				struct curl_slist *each = cookies;
				value result = alloc_array(0);
				while (each) {
					val_array_push(result, alloc_string(each->data));
					each = each->next;
				}
				curl_slist_free_all(cookies);
				return result;
				break;
			}

			case CURLINFO_SSL_ENGINES:
			case CURLINFO_CERTINFO:
			case CURLINFO_TLS_SESSION:
			case CURLINFO_TLS_SSL_PTR:
			case CURLINFO_ACTIVESOCKET:

				// TODO

				break;

			case CURLINFO_NONE:
			case CURLINFO_LASTONE:

				// ignore

				break;


		}

		return alloc_null ();

	}


	HL_PRIM vdynamic* HL_NAME(hl_curl_easy_getinfo) (HL_CFFIPointer* curl, int info) {

		CURLcode code = CURLE_OK;
		CURL* handle = (CURL*)curl->ptr;
		CURLINFO type = (CURLINFO)info;

		int size;
		vdynamic* result = NULL;

		switch (type) {

			case CURLINFO_EFFECTIVE_URL:
			case CURLINFO_REDIRECT_URL:
			case CURLINFO_CONTENT_TYPE:
			case CURLINFO_PRIVATE:
			case CURLINFO_PRIMARY_IP:
			case CURLINFO_LOCAL_IP:
			case CURLINFO_FTP_ENTRY_PATH:
			case CURLINFO_RTSP_SESSION_ID:
			case CURLINFO_SCHEME:
			{
				char* stringValue = NULL;
				code = curl_easy_getinfo (handle, type, &stringValue);
				if (code != CURLE_OK || !stringValue) return NULL;

				// CURL.getInfo makes the bytes a String
				result = hl_alloc_dynamic (&hlt_bytes);
				result->v.bytes = hl_copy_bytes ((const vbyte*)stringValue, (int)strlen (stringValue) + 1);
				return result;
			}

			case CURLINFO_SIZE_UPLOAD_T:
			case CURLINFO_SIZE_DOWNLOAD_T:
			case CURLINFO_SPEED_DOWNLOAD_T:
			case CURLINFO_SPEED_UPLOAD_T:
			case CURLINFO_CONTENT_LENGTH_DOWNLOAD_T:
			case CURLINFO_CONTENT_LENGTH_UPLOAD_T:
			{
				// 64 bits, where a long is 32 on Windows
				curl_off_t offValue = 0;
				code = curl_easy_getinfo (handle, type, &offValue);

				if (offValue >= INT_MIN && offValue <= INT_MAX) {

					result = hl_alloc_dynamic (&hlt_i32);
					result->v.i = (int)offValue;

				} else {

					result = hl_alloc_dynamic (&hlt_f64);
					result->v.d = (double)offValue;

				}

				return result;
			}

			case CURLINFO_RESPONSE_CODE:
			case CURLINFO_HTTP_CONNECTCODE:
			case CURLINFO_FILETIME:
			case CURLINFO_REDIRECT_COUNT:
			case CURLINFO_HEADER_SIZE:
			case CURLINFO_REQUEST_SIZE:
			case CURLINFO_SSL_VERIFYRESULT:
			case CURLINFO_HTTPAUTH_AVAIL:
			case CURLINFO_PROXYAUTH_AVAIL:
			case CURLINFO_OS_ERRNO:
			case CURLINFO_NUM_CONNECTS:
			case CURLINFO_PRIMARY_PORT:
			case CURLINFO_LOCAL_PORT:
			case CURLINFO_LASTSOCKET:
			case CURLINFO_CONDITION_UNMET:
			case CURLINFO_RTSP_CLIENT_CSEQ:
			case CURLINFO_RTSP_SERVER_CSEQ:
			case CURLINFO_RTSP_CSEQ_RECV:
			case CURLINFO_HTTP_VERSION:
			case CURLINFO_PROXY_SSL_VERIFYRESULT:
			case CURLINFO_PROTOCOL:
			{
				long intValue = 0;
				code = curl_easy_getinfo (handle, type, &intValue);

				result = hl_alloc_dynamic (&hlt_i32);
				result->v.i = intValue;
				return result;
				break;
			}

			case CURLINFO_TOTAL_TIME:
			case CURLINFO_NAMELOOKUP_TIME:
			case CURLINFO_CONNECT_TIME:
			case CURLINFO_APPCONNECT_TIME:
			case CURLINFO_PRETRANSFER_TIME:
			case CURLINFO_STARTTRANSFER_TIME:
			case CURLINFO_REDIRECT_TIME:
			case CURLINFO_SIZE_UPLOAD:
			case CURLINFO_SIZE_DOWNLOAD:
			case CURLINFO_SPEED_DOWNLOAD:
			case CURLINFO_SPEED_UPLOAD:
			case CURLINFO_CONTENT_LENGTH_DOWNLOAD:
			case CURLINFO_CONTENT_LENGTH_UPLOAD:
			{
				double floatValue;
				code = curl_easy_getinfo (handle, type, &floatValue);

				result = hl_alloc_dynamic (&hlt_f64);
				result->v.d = floatValue;
				return result;
				break;
			}

			case CURLINFO_COOKIELIST:
			{
				struct curl_slist* cookies = NULL;
				code = curl_easy_getinfo (handle, CURLINFO_COOKIELIST, &cookies);
				if (code != CURLE_OK) return NULL;

				// One line for each cookie, which CURL.getInfo makes an array, as the
				// other targets give. A cookie line holds no line breaks.
				int length = 0;

				for (struct curl_slist* each = cookies; each; each = each->next) {

					length += (int)strlen (each->data) + 1;

				}

				vbyte* bytes = hl_alloc_bytes (length + 1);
				int position = 0;

				for (struct curl_slist* each = cookies; each; each = each->next) {

					int size = (int)strlen (each->data);
					memcpy (bytes + position, each->data, size);
					position += size;
					if (each->next) bytes[position++] = '\n';

				}

				bytes[position] = 0;
				curl_slist_free_all (cookies);

				result = hl_alloc_dynamic (&hlt_bytes);
				result->v.bytes = bytes;
				return result;
			}

			case CURLINFO_SSL_ENGINES:
			case CURLINFO_CERTINFO:
			case CURLINFO_TLS_SESSION:
			case CURLINFO_TLS_SSL_PTR:
			case CURLINFO_ACTIVESOCKET:

				// TODO

				break;

			case CURLINFO_NONE:
			case CURLINFO_LASTONE:

				// ignore

				break;


		}

		return NULL;

	}


	value lime_curl_easy_init () {

		lock_curl_gc ();

		CURL* curl = curl_easy_init ();
		CURL_SetCertificates (curl);
		value handle = CFFIPointer (curl, gc_curl);

		// The new handle may have the address of one that was collected
		release_finalized_curl ();

		if (curlValid.find (handle) != curlValid.end ()) {

			printf ("Error: Duplicate cURL handle\n");

		}

		if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

			printf ("Error: cURL handle already has a header callback\n");

		}

		if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

			printf ("Error: cURL handle already has a progress callback\n");

		}

		if (readBytes.find (handle) != readBytes.end ()) {

			printf ("Error: cURL handle already has a read data value\n");

		}

		if (writeCallbacks.find (handle) != writeCallbacks.end ()) {

			printf ("Error: cURL handle already has a write callback\n");

		}

		curlValid[handle] = true;
		curlObjects[curl] = handle;

		writeBuffers[handle] = NULL;
		writeBufferPosition[handle] = 0;
		writeBufferSize[handle] = 0;

		CURLcode setopt_result = curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, "");
		if(setopt_result != CURLE_OK) {
			printf("Failed to set CURLOPT_ACCEPT_ENCODING: %s\n", curl_easy_strerror(setopt_result));
		}

		curl_gc_mutex.Unlock ();

		return handle;

	}


	HL_PRIM HL_CFFIPointer* HL_NAME(hl_curl_easy_init) () {

		lock_curl_gc ();

		CURL* curl = curl_easy_init ();
		CURL_SetCertificates (curl);
		HL_CFFIPointer* handle = HLCFFIPointer (curl, (hl_finalizer)hl_gc_curl);

		// The new handle may have the address of one that was collected
		hl_release_finalized_curl ();

		if (curlValid.find (handle) != curlValid.end ()) {

			printf ("Error: Duplicate cURL handle\n");

		}

		if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

			printf ("Error: cURL handle already has a header callback\n");

		}

		if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

			printf ("Error: cURL handle already has a progress callback\n");

		}

		if (readBytes.find (handle) != readBytes.end ()) {

			printf ("Error: cURL handle already has a read data value\n");

		}

		if (writeCallbacks.find (handle) != writeCallbacks.end ()) {

			printf ("Error: cURL handle already has a write callback\n");

		}

		curlValid[handle] = true;
		curlObjects[curl] = handle;

		writeBuffers[handle] = NULL;
		writeBufferPosition[handle] = 0;
		writeBufferSize[handle] = 0;

		CURLcode setopt_result = curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, "");
		if(setopt_result != CURLE_OK) {
			printf("Failed to set CURLOPT_ACCEPT_ENCODING: %s\n", curl_easy_strerror(setopt_result));
		}

		curl_gc_mutex.Unlock ();

		return handle;

	}


	int lime_curl_easy_pause (value handle, int bitmask) {

		return curl_easy_pause ((CURL*)val_data(handle), bitmask);

	}


	HL_PRIM int HL_NAME(hl_curl_easy_pause) (HL_CFFIPointer* handle, int bitmask) {

		return curl_easy_pause ((CURL*)handle->ptr, bitmask);

	}


	// perform() runs the transfer on a multi handle of the easy handle's own,
	// kept so its connections are used again, and flushes between rounds, so
	// the data reaches the write function as it arrives, where
	// curl_easy_perform held all of it until the transfer ended. A callback
	// that cleans the handle up ends the transfer (#2605)
	template<typename T> int curl_easy_perform_flushing (T easy_handle, CURL* curl, void (*flush) (T)) {

		lock_curl_gc ();
		CURLM* multi = NULL;

		if (performMultis.find (easy_handle) != performMultis.end ()) {

			multi = performMultis[easy_handle];

		} else {

			multi = curl_multi_init ();
			if (multi) performMultis[easy_handle] = multi;

		}

		curl_gc_mutex.Unlock ();

		// As curl_easy_perform, for a handle that is in a multi handle already
		if (!multi || curl_multi_add_handle (multi, curl) != CURLM_OK) return CURLE_FAILED_INIT;

		CURLcode result = CURLE_OK;

		while (true) {

			int running = 0;
			bool done = false;

			System::GCEnterBlocking ();
			CURLMcode multiCode = curl_multi_perform (multi, &running);
			System::GCExitBlocking ();

			int queued = 0;
			CURLMsg* message;

			while ((message = curl_multi_info_read (multi, &queued))) {

				if (message->msg == CURLMSG_DONE) {

					result = message->data.result;
					done = true;

				}

			}

			if (multiCode != CURLM_OK) {

				result = multiCode == CURLM_OUT_OF_MEMORY ? CURLE_OUT_OF_MEMORY : CURLE_FAILED_INIT;
				done = true;

			}

			flush (easy_handle);

			// Cleaning up took the handle from the multi handle and closed both
			lock_curl_gc ();
			bool live = curlValid.find (easy_handle) != curlValid.end ();
			curl_gc_mutex.Unlock ();

			if (!live) return CURLE_ABORTED_BY_CALLBACK;
			if (done || running == 0) break;

			System::GCEnterBlocking ();
			curl_multi_poll (multi, NULL, 0, 1000, NULL);
			System::GCExitBlocking ();

		}

		curl_multi_remove_handle (multi, curl);
		return result;

	}


	int lime_curl_easy_perform (value easy_handle) {

		return curl_easy_perform_flushing<value> (easy_handle, (CURL*)val_data (easy_handle), lime_curl_easy_flush);

	}


	HL_PRIM int HL_NAME(hl_curl_easy_perform) (HL_CFFIPointer* easy_handle) {

		return curl_easy_perform_flushing<HL_CFFIPointer*> (easy_handle, (CURL*)easy_handle->ptr, lime_hl_curl_easy_flush);

	}


	int lime_curl_easy_recv (value curl, value buffer, int buflen, int n) {

		// TODO

		return 0;

	}


	HL_PRIM int HL_NAME(hl_curl_easy_recv) (HL_CFFIPointer* curl, double buffer, int buflen, int n) {

		// TODO

		return 0;

	}


	void lime_curl_easy_reset (value curl) {

		curl_easy_reset ((CURL*)val_data(curl));
		CURL_SetCertificates ((CURL*)val_data(curl));

		// The reset handle no longer has an error buffer
		lock_curl_gc ();
		release_error_buffer (curl);
		curl_gc_mutex.Unlock ();

	}


	HL_PRIM void HL_NAME(hl_curl_easy_reset) (HL_CFFIPointer* curl) {

		curl_easy_reset ((CURL*)curl->ptr);
		CURL_SetCertificates ((CURL*)curl->ptr);

		lock_curl_gc ();
		release_error_buffer (curl);
		curl_gc_mutex.Unlock ();

	}


	int lime_curl_easy_send (value curl, value buffer, int buflen, int n) {

		// TODO

		return 0;

	}


	HL_PRIM int HL_NAME(hl_curl_easy_send) (HL_CFFIPointer* curl, double buffer, int buflen, int n) {

		// TODO

		return 0;

	}


	static size_t header_callback (void *ptr, size_t size, size_t nmemb, void *userp) {

		CURL_MapLock lock;
		std::vector<char*>* values = headerValues[userp];

		if (size * nmemb > 0) {

			char* data = (char*)malloc (size * nmemb + 1);
			memcpy (data, ptr, size * nmemb);
			data[size * nmemb] = '\0';
			values->push_back (data);

		}

		return size * nmemb;

	}


	static size_t write_callback (void *ptr, size_t size, size_t nmemb, void *userp) {

		if (size * nmemb < 1) {

			return 0;

		}

		// The data is held until the next flush hands it to the write function.
		// A write can be larger than CURL_MAX_WRITE_SIZE, with a larger
		// BUFFERSIZE or a decoded body, and the sizes are size_t, so the first
		// block fits it, and an allocation that fails fails the transfer, with
		// nothing written past a block (#2605)
		CURL_MapLock lock;
		char* buffer = writeBuffers[userp];
		size_t writeSize = size * nmemb;
		size_t position = buffer ? writeBufferPosition[userp] : 0;
		size_t currentSize = buffer ? writeBufferSize[userp] : 0;

		if (writeSize > (size_t)INT_MAX - position) return 0;

		if (position + writeSize > currentSize) {

			size_t newSize = currentSize > 0 ? currentSize : CURL_MAX_WRITE_SIZE;
			while (newSize < position + writeSize) newSize += CURL_MAX_WRITE_SIZE;

			char* grown = (char*)realloc (buffer, newSize);
			if (!grown) return 0;

			buffer = grown;
			writeBuffers[userp] = buffer;
			writeBufferSize[userp] = newSize;

		}

		memcpy (buffer + position, ptr, writeSize);
		writeBufferPosition[userp] = position + writeSize;

		return writeSize;

	}

	static int seek_callback (void *userp, curl_off_t offset, int origin) {
		CURL_MapLock lock;
		if (origin == SEEK_SET)  {
			readBytesPosition[userp] = offset;
			return CURL_SEEKFUNC_OK;
		}
		return CURL_SEEKFUNC_CANTSEEK;
	}

	static size_t read_callback (void *buffer, size_t size, size_t nmemb, void *userp) {

		CURL_MapLock lock;
		Bytes* bytes = readBytes[userp];
		int position = readBytesPosition[userp];
		int length = size * nmemb;

		if (bytes->length < position + length) {

			length = bytes->length - position;

		}

		if (length <= 0) return 0;

		memcpy (buffer, bytes->b + position, length);
		readBytesPosition[userp] = position + length;

		return length;

	}


	static int progress_callback (void *userp, double dltotal, double dlnow, double ultotal, double ulnow) {

		CURL_MapLock lock;
		CURL_Progress* progress = progressValues[userp];

		progress->dltotal = dltotal;
		progress->dlnow = dlnow;
		progress->ultotal = ultotal;
		progress->ulnow = ulnow;

		return 0;

	}


	static int xferinfo_callback (void *userp, curl_off_t dltotal, curl_off_t dlnow, curl_off_t ultotal, curl_off_t ulnow) {

		CURL_MapLock lock;
		CURL_XferInfo* xferInfo = xferInfoValues[userp];

		xferInfo->dltotal = dltotal;
		xferInfo->dlnow = dlnow;
		xferInfo->ultotal = ultotal;
		xferInfo->ulnow = ulnow;

		return 0;

	}


	int lime_curl_easy_setopt (value handle, int option, value parameter, value bytes) {

		CURLcode code = CURLE_OK;
		CURL* easy_handle = (CURL*)val_data(handle);
		CURLoption type = (CURLoption)option;

		switch (type) {

			case CURLOPT_VERBOSE:
			case CURLOPT_HEADER:
			case CURLOPT_NOPROGRESS:
			case CURLOPT_NOSIGNAL:
			case CURLOPT_WILDCARDMATCH:
			case CURLOPT_FAILONERROR:
			case CURLOPT_DNS_USE_GLOBAL_CACHE:
			case CURLOPT_TCP_NODELAY:
			case CURLOPT_TCP_KEEPALIVE:
			case CURLOPT_SASL_IR:
			case CURLOPT_AUTOREFERER:
			case CURLOPT_TRANSFER_ENCODING:
			case CURLOPT_FOLLOWLOCATION:
			case CURLOPT_UNRESTRICTED_AUTH:
			case CURLOPT_PUT:
			case CURLOPT_POST:
			case CURLOPT_COOKIESESSION:
			case CURLOPT_HTTPGET:
			case CURLOPT_IGNORE_CONTENT_LENGTH:
			case CURLOPT_HTTP_CONTENT_DECODING:
			case CURLOPT_HTTP_TRANSFER_DECODING:
			case CURLOPT_DIRLISTONLY:
			case CURLOPT_APPEND:
			case CURLOPT_FTP_USE_EPRT:
			case CURLOPT_FTP_USE_EPSV:
			case CURLOPT_FTP_USE_PRET:
			case CURLOPT_FTP_CREATE_MISSING_DIRS:
			case CURLOPT_FTP_SKIP_PASV_IP:
			case CURLOPT_TRANSFERTEXT:
			case CURLOPT_CRLF:
			case CURLOPT_NOBODY:
			case CURLOPT_UPLOAD:
			case CURLOPT_FRESH_CONNECT:
			case CURLOPT_FORBID_REUSE:
			case CURLOPT_CONNECT_ONLY:
			case CURLOPT_USE_SSL:
			//case CURLOPT_SSL_ENABLE_ALPN:
			//case CURLOPT_SSL_ENABLE_NPN:
			case CURLOPT_SSL_VERIFYPEER:
			case CURLOPT_SSL_SESSIONID_CACHE:
			case CURLOPT_TCP_FASTOPEN:
			case CURLOPT_KEEP_SENDING_ON_ERROR:
			case CURLOPT_PATH_AS_IS:
			case CURLOPT_SSL_VERIFYSTATUS:
			case CURLOPT_SSL_FALSESTART:
			case CURLOPT_PIPEWAIT:
			case CURLOPT_TFTP_NO_OPTIONS:
			case CURLOPT_SUPPRESS_CONNECT_HEADERS:
			case CURLOPT_SSH_COMPRESSION:

				code = curl_easy_setopt (easy_handle, type, val_bool (parameter));
				break;

			case CURLOPT_SSL_VERIFYHOST:
			case CURLOPT_PROTOCOLS:
			case CURLOPT_REDIR_PROTOCOLS:
			case CURLOPT_PROXYPORT:
			case CURLOPT_PROXYTYPE:
			case CURLOPT_HTTPPROXYTUNNEL:
			case CURLOPT_SOCKS5_GSSAPI_NEC:
			case CURLOPT_LOCALPORT:
			case CURLOPT_LOCALPORTRANGE:
			case CURLOPT_DNS_CACHE_TIMEOUT:
			case CURLOPT_BUFFERSIZE:
			case CURLOPT_PORT:
			case CURLOPT_ADDRESS_SCOPE:
			case CURLOPT_TCP_KEEPIDLE:
			case CURLOPT_TCP_KEEPINTVL:
			case CURLOPT_NETRC:
			case CURLOPT_HTTPAUTH:
			case CURLOPT_PROXYAUTH:
			case CURLOPT_MAXREDIRS:
			case CURLOPT_POSTREDIR:
			case CURLOPT_POSTFIELDSIZE:
			//case CURLOPT_HEADEROPT:
			case CURLOPT_HTTP_VERSION:
			//case CURLOPT_EXPECT_100_TIMEOUT_MS:
			case CURLOPT_TFTP_BLKSIZE:
			case CURLOPT_FTP_RESPONSE_TIMEOUT:
			case CURLOPT_FTPSSLAUTH:
			case CURLOPT_FTP_SSL_CCC:
			case CURLOPT_FTP_FILEMETHOD:
			case CURLOPT_RTSP_REQUEST:
			case CURLOPT_RTSP_CLIENT_CSEQ:
			case CURLOPT_RTSP_SERVER_CSEQ:
			case CURLOPT_PROXY_TRANSFER_MODE:
			case CURLOPT_RESUME_FROM:
			case CURLOPT_FILETIME:
			case CURLOPT_INFILESIZE:
			case CURLOPT_MAXFILESIZE:
			case CURLOPT_TIMECONDITION:
			case CURLOPT_TIMEVALUE:
			case CURLOPT_TIMEOUT:
			case CURLOPT_TIMEOUT_MS:
			case CURLOPT_LOW_SPEED_LIMIT:
			case CURLOPT_LOW_SPEED_TIME:
			case CURLOPT_MAXCONNECTS:
			case CURLOPT_CONNECTTIMEOUT:
			case CURLOPT_CONNECTTIMEOUT_MS:
			case CURLOPT_IPRESOLVE:
			case CURLOPT_ACCEPTTIMEOUT_MS:
			case CURLOPT_SSLENGINE_DEFAULT:
			case CURLOPT_SSLVERSION:
			case CURLOPT_CERTINFO:
			case CURLOPT_SSL_OPTIONS:
			case CURLOPT_GSSAPI_DELEGATION:
			case CURLOPT_SSH_AUTH_TYPES:
			case CURLOPT_NEW_FILE_PERMS:
			case CURLOPT_NEW_DIRECTORY_PERMS:
			case CURLOPT_STREAM_WEIGHT:
			case CURLOPT_PROXY_SSL_VERIFYPEER:
			case CURLOPT_PROXY_SSL_VERIFYHOST:
			case CURLOPT_PROXY_SSLVERSION:
			case CURLOPT_PROXY_SSL_OPTIONS:
			case CURLOPT_SOCKS5_AUTH:

				code = curl_easy_setopt (easy_handle, type, val_int (parameter));
				break;

			case CURLOPT_POSTFIELDSIZE_LARGE:
			case CURLOPT_RESUME_FROM_LARGE:
			case CURLOPT_INFILESIZE_LARGE:
			case CURLOPT_MAXFILESIZE_LARGE:
			case CURLOPT_MAX_SEND_SPEED_LARGE:
			case CURLOPT_MAX_RECV_SPEED_LARGE:

				code = curl_easy_setopt (easy_handle, type, curl_off_value (parameter));
				break;

			case CURLOPT_ERRORBUFFER:

				code = set_error_buffer (handle, easy_handle, error_buffer_enabled (parameter));
				break;

			case CURLOPT_URL:
			case CURLOPT_PROXY:
			case CURLOPT_NOPROXY:
			case CURLOPT_SOCKS5_GSSAPI_SERVICE:
			case CURLOPT_INTERFACE:
			case CURLOPT_NETRC_FILE:
			case CURLOPT_USERPWD:
			case CURLOPT_PROXYUSERPWD:
			case CURLOPT_USERNAME:
			case CURLOPT_PASSWORD:
			case CURLOPT_LOGIN_OPTIONS:
			case CURLOPT_PROXYUSERNAME:
			case CURLOPT_PROXYPASSWORD:
			case CURLOPT_TLSAUTH_USERNAME:
			case CURLOPT_TLSAUTH_PASSWORD:
			case CURLOPT_XOAUTH2_BEARER:
			case CURLOPT_ACCEPT_ENCODING:
			case CURLOPT_POSTFIELDS:
			case CURLOPT_COPYPOSTFIELDS:
			case CURLOPT_REFERER:
			case CURLOPT_USERAGENT:
			case CURLOPT_COOKIE:
			case CURLOPT_COOKIEFILE:
			case CURLOPT_COOKIEJAR:
			case CURLOPT_COOKIELIST:
			case CURLOPT_MAIL_FROM:
			case CURLOPT_MAIL_AUTH:
			case CURLOPT_FTPPORT:
			case CURLOPT_FTP_ALTERNATIVE_TO_USER:
			case CURLOPT_FTP_ACCOUNT:
			case CURLOPT_RTSP_SESSION_ID:
			case CURLOPT_RTSP_STREAM_URI:
			case CURLOPT_RTSP_TRANSPORT:
			case CURLOPT_RANGE:
			case CURLOPT_CUSTOMREQUEST:
			case CURLOPT_DNS_INTERFACE:
			case CURLOPT_DNS_LOCAL_IP4:
			case CURLOPT_DNS_LOCAL_IP6:
			case CURLOPT_SSLCERT:
			case CURLOPT_SSLCERTTYPE:
			case CURLOPT_SSLKEY:
			case CURLOPT_SSLKEYTYPE:
			case CURLOPT_KEYPASSWD:
			case CURLOPT_SSLENGINE:
			case CURLOPT_CAINFO:
			case CURLOPT_ISSUERCERT:
			case CURLOPT_CAPATH:
			case CURLOPT_CRLFILE:
			case CURLOPT_RANDOM_FILE:
			case CURLOPT_EGDSOCKET:
			case CURLOPT_SSL_CIPHER_LIST:
			case CURLOPT_KRBLEVEL:
			case CURLOPT_SSH_HOST_PUBLIC_KEY_MD5:
			case CURLOPT_SSH_PUBLIC_KEYFILE:
			case CURLOPT_SSH_PRIVATE_KEYFILE:
			case CURLOPT_SSH_KNOWNHOSTS:
			case CURLOPT_PINNEDPUBLICKEY:
			case CURLOPT_UNIX_SOCKET_PATH:
			case CURLOPT_PROXY_SERVICE_NAME:
			case CURLOPT_SERVICE_NAME:
			case CURLOPT_DEFAULT_PROTOCOL:
			case CURLOPT_PROXY_CAINFO:
			case CURLOPT_PROXY_CAPATH:
			case CURLOPT_PROXY_TLSAUTH_USERNAME:
			case CURLOPT_PROXY_TLSAUTH_PASSWORD:
			case CURLOPT_PROXY_TLSAUTH_TYPE:
			case CURLOPT_PROXY_SSLCERT:
			case CURLOPT_PROXY_SSLCERTTYPE:
			case CURLOPT_PROXY_SSLKEY:
			case CURLOPT_PROXY_SSLKEYTYPE:
			case CURLOPT_PROXY_KEYPASSWD:
			case CURLOPT_PROXY_SSL_CIPHER_LIST:
			case CURLOPT_PROXY_CRLFILE:
			case CURLOPT_PRE_PROXY:
			case CURLOPT_PROXY_PINNEDPUBLICKEY:
			case CURLOPT_ABSTRACT_UNIX_SOCKET:
			case CURLOPT_REQUEST_TARGET:

				if (type == CURLOPT_CAINFO || type == CURLOPT_CAPATH || type == CURLOPT_PROXY_CAINFO || type == CURLOPT_PROXY_CAPATH) CURL_UseOwnCertificates (easy_handle, type);
				if (type == CURLOPT_POSTFIELDS) {

					// The string can be collected before the transfer
					code = set_post_fields (handle, easy_handle, val_string (parameter));
					break;

				}

				code = curl_easy_setopt (easy_handle, type, val_string (parameter));
				break;

			case CURLOPT_IOCTLFUNCTION:
			case CURLOPT_IOCTLDATA:
			case CURLOPT_SEEKFUNCTION:
			case CURLOPT_SEEKDATA:
			case CURLOPT_SOCKOPTFUNCTION:
			case CURLOPT_SOCKOPTDATA:
			case CURLOPT_OPENSOCKETFUNCTION:
			case CURLOPT_OPENSOCKETDATA:
			case CURLOPT_CLOSESOCKETFUNCTION:
			case CURLOPT_CLOSESOCKETDATA:
			case CURLOPT_DEBUGFUNCTION:
			case CURLOPT_DEBUGDATA:
			case CURLOPT_SSL_CTX_FUNCTION:
			case CURLOPT_SSL_CTX_DATA:
			case CURLOPT_CONV_TO_NETWORK_FUNCTION:
			case CURLOPT_CONV_FROM_NETWORK_FUNCTION:
			case CURLOPT_CONV_FROM_UTF8_FUNCTION:
			case CURLOPT_INTERLEAVEFUNCTION:
			case CURLOPT_INTERLEAVEDATA:
			case CURLOPT_CHUNK_BGN_FUNCTION:
			case CURLOPT_CHUNK_END_FUNCTION:
			case CURLOPT_CHUNK_DATA:
			case CURLOPT_FNMATCH_FUNCTION:
			case CURLOPT_FNMATCH_DATA:
			case CURLOPT_STDERR:
			case CURLOPT_HTTPPOST:
			//case CURLOPT_PROXYHEADER:
			case CURLOPT_HTTP200ALIASES:
			case CURLOPT_MAIL_RCPT:
			case CURLOPT_QUOTE:
			case CURLOPT_POSTQUOTE:
			case CURLOPT_PREQUOTE:
			case CURLOPT_RESOLVE:
			case CURLOPT_SSH_KEYFUNCTION:
			case CURLOPT_SSH_KEYDATA:
			case CURLOPT_PRIVATE:
			case CURLOPT_SHARE:
			case CURLOPT_TELNETOPTIONS:
			case CURLOPT_STREAM_DEPENDS:
			case CURLOPT_STREAM_DEPENDS_E:
			case CURLOPT_CONNECT_TO:
			case CURLOPT_MIMEPOST:

				//todo
				break;

			//case CURLOPT_READDATA:
			//case CURLOPT_WRITEDATA:
			//case CURLOPT_HEADERDATA:
			//case CURLOPT_PROGRESSDATA:

			case CURLOPT_READFUNCTION:
			{
				// curl_gc_mutex.Lock ();
				// ValuePointer* callback = new ValuePointer (parameter);
				// readCallbacks[handle] = callback;
				// code = curl_easy_setopt (easy_handle, type, read_callback);
				// curl_easy_setopt (easy_handle, CURLOPT_READDATA, handle);
				// curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_READDATA:
			{
				lock_curl_gc ();

				if (readBytes.find (handle) == readBytes.end ()) {

					delete readBytes[handle];
					delete readBytesRoot[handle];

				}

				Bytes* _readBytes = new Bytes (bytes);
				readBytes[handle] = _readBytes;
				readBytesPosition[handle] = 0;
				readBytesRoot[handle] = new ValuePointer (bytes);

				// seek function is needed to support redirects
				curl_easy_setopt (easy_handle, CURLOPT_SEEKFUNCTION, seek_callback);
				curl_easy_setopt (easy_handle, CURLOPT_SEEKDATA, handle);
				code = curl_easy_setopt (easy_handle, CURLOPT_READFUNCTION, read_callback);
				curl_easy_setopt (easy_handle, CURLOPT_READDATA, handle);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_WRITEFUNCTION:
			{
				lock_curl_gc ();

				if (writeCallbacks.find (handle) == writeCallbacks.end ()) {

					delete writeCallbacks[handle];
					delete writeBytes[handle];
					delete writeBytesRoot[handle];

				}

				ValuePointer* callback = new ValuePointer (parameter);
				writeCallbacks[handle] = callback;
				Bytes* _writeBytes = new Bytes (bytes);
				writeBytes[handle] = _writeBytes;
				writeBytesRoot[handle] = new ValuePointer (bytes);

				code = curl_easy_setopt (easy_handle, type, write_callback);
				curl_easy_setopt (easy_handle, CURLOPT_WRITEDATA, handle);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_HEADERFUNCTION:
			{
				lock_curl_gc ();

				if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

					free_header_values (headerValues[handle]);
					delete headerCallbacks[handle];
					delete headerValues[handle];

				}

				ValuePointer* callback = new ValuePointer (parameter);
				headerCallbacks[handle] = callback;
				headerValues[handle] = new std::vector<char*> ();

				code = curl_easy_setopt (easy_handle, type, header_callback);
				curl_easy_setopt (easy_handle, CURLOPT_HEADERDATA, handle);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_PROGRESSFUNCTION:
			{
				lock_curl_gc ();

				if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

					delete progressCallbacks[handle];
					delete progressValues[handle];

				}

				progressCallbacks[handle] = new ValuePointer (parameter);
				progressValues[handle] = new CURL_Progress ();

				code = curl_easy_setopt (easy_handle, type, progress_callback);
				curl_easy_setopt (easy_handle, CURLOPT_PROGRESSDATA, handle);
				curl_easy_setopt (easy_handle, CURLOPT_NOPROGRESS, false);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_XFERINFOFUNCTION:
			{
				lock_curl_gc ();

				if (xferInfoCallbacks.find (handle) != xferInfoCallbacks.end ()) {

					delete xferInfoCallbacks[handle];
					delete xferInfoValues[handle];

				}

				xferInfoCallbacks[handle] = new ValuePointer (parameter);
				xferInfoValues[handle] = new CURL_XferInfo ();

				code = curl_easy_setopt (easy_handle, type, xferinfo_callback);
				curl_easy_setopt (easy_handle, CURLOPT_XFERINFODATA, handle);
				curl_easy_setopt (easy_handle, CURLOPT_NOPROGRESS, false);

				curl_gc_mutex.Unlock ();
				break;
			}

			case CURLOPT_HTTPHEADER:
			{
				lock_curl_gc ();

				if (headerSLists.find (handle) != headerSLists.end ()) {

					curl_slist_free_all (headerSLists[handle]);

				}

				struct curl_slist *chunk = NULL;
				int size = val_array_size (parameter);

				for (int i = 0; i < size; i++) {

					chunk = curl_slist_append (chunk, val_string (val_array_i (parameter, i)));

				}

				headerSLists[handle] = chunk;

				code = curl_easy_setopt (easy_handle, type, chunk);
				curl_gc_mutex.Unlock ();
				break;
			}

			default:

				// As libcurl answers for an option it doesn't know
				code = CURLE_UNKNOWN_OPTION;
				break;

		}

		return code;

	}


	HL_PRIM int HL_NAME(hl_curl_easy_setopt) (HL_CFFIPointer* handle, int option, vdynamic* parameter, Bytes* bytes) {

		CURLcode code = CURLE_OK;
		CURL* easy_handle = (CURL*)handle->ptr;
		CURLoption type = (CURLoption)option;

		switch (type) {

			case CURLOPT_VERBOSE:
			case CURLOPT_HEADER:
			case CURLOPT_NOPROGRESS:
			case CURLOPT_NOSIGNAL:
			case CURLOPT_WILDCARDMATCH:
			case CURLOPT_FAILONERROR:
			case CURLOPT_DNS_USE_GLOBAL_CACHE:
			case CURLOPT_TCP_NODELAY:
			case CURLOPT_TCP_KEEPALIVE:
			case CURLOPT_SASL_IR:
			case CURLOPT_AUTOREFERER:
			case CURLOPT_TRANSFER_ENCODING:
			case CURLOPT_FOLLOWLOCATION:
			case CURLOPT_UNRESTRICTED_AUTH:
			case CURLOPT_PUT:
			case CURLOPT_POST:
			case CURLOPT_COOKIESESSION:
			case CURLOPT_HTTPGET:
			case CURLOPT_IGNORE_CONTENT_LENGTH:
			case CURLOPT_HTTP_CONTENT_DECODING:
			case CURLOPT_HTTP_TRANSFER_DECODING:
			case CURLOPT_DIRLISTONLY:
			case CURLOPT_APPEND:
			case CURLOPT_FTP_USE_EPRT:
			case CURLOPT_FTP_USE_EPSV:
			case CURLOPT_FTP_USE_PRET:
			case CURLOPT_FTP_CREATE_MISSING_DIRS:
			case CURLOPT_FTP_SKIP_PASV_IP:
			case CURLOPT_TRANSFERTEXT:
			case CURLOPT_CRLF:
			case CURLOPT_NOBODY:
			case CURLOPT_UPLOAD:
			case CURLOPT_FRESH_CONNECT:
			case CURLOPT_FORBID_REUSE:
			case CURLOPT_CONNECT_ONLY:
			case CURLOPT_USE_SSL:
			//case CURLOPT_SSL_ENABLE_ALPN:
			//case CURLOPT_SSL_ENABLE_NPN:
			case CURLOPT_SSL_VERIFYPEER:
			case CURLOPT_SSL_SESSIONID_CACHE:
			case CURLOPT_TCP_FASTOPEN:
			case CURLOPT_KEEP_SENDING_ON_ERROR:
			case CURLOPT_PATH_AS_IS:
			case CURLOPT_SSL_VERIFYSTATUS:
			case CURLOPT_SSL_FALSESTART:
			case CURLOPT_PIPEWAIT:
			case CURLOPT_TFTP_NO_OPTIONS:
			case CURLOPT_SUPPRESS_CONNECT_HEADERS:
			case CURLOPT_SSH_COMPRESSION:

				code = curl_easy_setopt (easy_handle, type, parameter->v.b);
				break;

			case CURLOPT_SSL_VERIFYHOST:
			case CURLOPT_PROTOCOLS:
			case CURLOPT_REDIR_PROTOCOLS:
			case CURLOPT_PROXYPORT:
			case CURLOPT_PROXYTYPE:
			case CURLOPT_HTTPPROXYTUNNEL:
			case CURLOPT_SOCKS5_GSSAPI_NEC:
			case CURLOPT_LOCALPORT:
			case CURLOPT_LOCALPORTRANGE:
			case CURLOPT_DNS_CACHE_TIMEOUT:
			case CURLOPT_BUFFERSIZE:
			case CURLOPT_PORT:
			case CURLOPT_ADDRESS_SCOPE:
			case CURLOPT_TCP_KEEPIDLE:
			case CURLOPT_TCP_KEEPINTVL:
			case CURLOPT_NETRC:
			case CURLOPT_HTTPAUTH:
			case CURLOPT_PROXYAUTH:
			case CURLOPT_MAXREDIRS:
			case CURLOPT_POSTREDIR:
			case CURLOPT_POSTFIELDSIZE:
			//case CURLOPT_HEADEROPT:
			case CURLOPT_HTTP_VERSION:
			//case CURLOPT_EXPECT_100_TIMEOUT_MS:
			case CURLOPT_TFTP_BLKSIZE:
			case CURLOPT_FTP_RESPONSE_TIMEOUT:
			case CURLOPT_FTPSSLAUTH:
			case CURLOPT_FTP_SSL_CCC:
			case CURLOPT_FTP_FILEMETHOD:
			case CURLOPT_RTSP_REQUEST:
			case CURLOPT_RTSP_CLIENT_CSEQ:
			case CURLOPT_RTSP_SERVER_CSEQ:
			case CURLOPT_PROXY_TRANSFER_MODE:
			case CURLOPT_RESUME_FROM:
			case CURLOPT_FILETIME:
			case CURLOPT_INFILESIZE:
			case CURLOPT_MAXFILESIZE:
			case CURLOPT_TIMECONDITION:
			case CURLOPT_TIMEVALUE:
			case CURLOPT_TIMEOUT:
			case CURLOPT_TIMEOUT_MS:
			case CURLOPT_LOW_SPEED_LIMIT:
			case CURLOPT_LOW_SPEED_TIME:
			case CURLOPT_MAXCONNECTS:
			case CURLOPT_CONNECTTIMEOUT:
			case CURLOPT_CONNECTTIMEOUT_MS:
			case CURLOPT_IPRESOLVE:
			case CURLOPT_ACCEPTTIMEOUT_MS:
			case CURLOPT_SSLENGINE_DEFAULT:
			case CURLOPT_SSLVERSION:
			case CURLOPT_CERTINFO:
			case CURLOPT_SSL_OPTIONS:
			case CURLOPT_GSSAPI_DELEGATION:
			case CURLOPT_SSH_AUTH_TYPES:
			case CURLOPT_NEW_FILE_PERMS:
			case CURLOPT_NEW_DIRECTORY_PERMS:
			case CURLOPT_STREAM_WEIGHT:
			case CURLOPT_PROXY_SSL_VERIFYPEER:
			case CURLOPT_PROXY_SSL_VERIFYHOST:
			case CURLOPT_PROXY_SSLVERSION:
			case CURLOPT_PROXY_SSL_OPTIONS:
			case CURLOPT_SOCKS5_AUTH:

				code = curl_easy_setopt (easy_handle, type, parameter->v.i);
				break;

			case CURLOPT_POSTFIELDSIZE_LARGE:
			case CURLOPT_RESUME_FROM_LARGE:
			case CURLOPT_INFILESIZE_LARGE:
			case CURLOPT_MAXFILESIZE_LARGE:
			case CURLOPT_MAX_SEND_SPEED_LARGE:
			case CURLOPT_MAX_RECV_SPEED_LARGE:

				code = curl_easy_setopt (easy_handle, type, hl_curl_off_value (parameter));
				break;

			case CURLOPT_ERRORBUFFER:

				code = set_error_buffer (handle, easy_handle, hl_error_buffer_enabled (parameter));
				break;

			case CURLOPT_URL:
			case CURLOPT_PROXY:
			case CURLOPT_NOPROXY:
			case CURLOPT_SOCKS5_GSSAPI_SERVICE:
			case CURLOPT_INTERFACE:
			case CURLOPT_NETRC_FILE:
			case CURLOPT_USERPWD:
			case CURLOPT_PROXYUSERPWD:
			case CURLOPT_USERNAME:
			case CURLOPT_PASSWORD:
			case CURLOPT_LOGIN_OPTIONS:
			case CURLOPT_PROXYUSERNAME:
			case CURLOPT_PROXYPASSWORD:
			case CURLOPT_TLSAUTH_USERNAME:
			case CURLOPT_TLSAUTH_PASSWORD:
			case CURLOPT_XOAUTH2_BEARER:
			case CURLOPT_ACCEPT_ENCODING:
			case CURLOPT_POSTFIELDS:
			case CURLOPT_COPYPOSTFIELDS:
			case CURLOPT_REFERER:
			case CURLOPT_USERAGENT:
			case CURLOPT_COOKIE:
			case CURLOPT_COOKIEFILE:
			case CURLOPT_COOKIEJAR:
			case CURLOPT_COOKIELIST:
			case CURLOPT_MAIL_FROM:
			case CURLOPT_MAIL_AUTH:
			case CURLOPT_FTPPORT:
			case CURLOPT_FTP_ALTERNATIVE_TO_USER:
			case CURLOPT_FTP_ACCOUNT:
			case CURLOPT_RTSP_SESSION_ID:
			case CURLOPT_RTSP_STREAM_URI:
			case CURLOPT_RTSP_TRANSPORT:
			case CURLOPT_RANGE:
			case CURLOPT_CUSTOMREQUEST:
			case CURLOPT_DNS_INTERFACE:
			case CURLOPT_DNS_LOCAL_IP4:
			case CURLOPT_DNS_LOCAL_IP6:
			case CURLOPT_SSLCERT:
			case CURLOPT_SSLCERTTYPE:
			case CURLOPT_SSLKEY:
			case CURLOPT_SSLKEYTYPE:
			case CURLOPT_KEYPASSWD:
			case CURLOPT_SSLENGINE:
			case CURLOPT_CAINFO:
			case CURLOPT_ISSUERCERT:
			case CURLOPT_CAPATH:
			case CURLOPT_CRLFILE:
			case CURLOPT_RANDOM_FILE:
			case CURLOPT_EGDSOCKET:
			case CURLOPT_SSL_CIPHER_LIST:
			case CURLOPT_KRBLEVEL:
			case CURLOPT_SSH_HOST_PUBLIC_KEY_MD5:
			case CURLOPT_SSH_PUBLIC_KEYFILE:
			case CURLOPT_SSH_PRIVATE_KEYFILE:
			case CURLOPT_SSH_KNOWNHOSTS:
			case CURLOPT_PINNEDPUBLICKEY:
			case CURLOPT_UNIX_SOCKET_PATH:
			case CURLOPT_PROXY_SERVICE_NAME:
			case CURLOPT_SERVICE_NAME:
			case CURLOPT_DEFAULT_PROTOCOL:
			case CURLOPT_PROXY_CAINFO:
			case CURLOPT_PROXY_CAPATH:
			case CURLOPT_PROXY_TLSAUTH_USERNAME:
			case CURLOPT_PROXY_TLSAUTH_PASSWORD:
			case CURLOPT_PROXY_TLSAUTH_TYPE:
			case CURLOPT_PROXY_SSLCERT:
			case CURLOPT_PROXY_SSLCERTTYPE:
			case CURLOPT_PROXY_SSLKEY:
			case CURLOPT_PROXY_SSLKEYTYPE:
			case CURLOPT_PROXY_KEYPASSWD:
			case CURLOPT_PROXY_SSL_CIPHER_LIST:
			case CURLOPT_PROXY_CRLFILE:
			case CURLOPT_PRE_PROXY:
			case CURLOPT_PROXY_PINNEDPUBLICKEY:
			case CURLOPT_ABSTRACT_UNIX_SOCKET:
			case CURLOPT_REQUEST_TARGET:
			{
				hl_vstring* str = (hl_vstring*)parameter;
				if (type == CURLOPT_CAINFO || type == CURLOPT_CAPATH || type == CURLOPT_PROXY_CAINFO || type == CURLOPT_PROXY_CAPATH) CURL_UseOwnCertificates (easy_handle, type);
				if (type == CURLOPT_POSTFIELDS) {

					// hl_to_utf8's buffer can be collected before the transfer
					code = set_post_fields (handle, easy_handle, str ? hl_to_utf8 (str->bytes) : NULL);
					break;

				}

				code = curl_easy_setopt (easy_handle, type, str ? hl_to_utf8 (str->bytes) : NULL);
				break;
			}

			case CURLOPT_IOCTLFUNCTION:
			case CURLOPT_IOCTLDATA:
			case CURLOPT_SEEKFUNCTION:
			case CURLOPT_SEEKDATA:
			case CURLOPT_SOCKOPTFUNCTION:
			case CURLOPT_SOCKOPTDATA:
			case CURLOPT_OPENSOCKETFUNCTION:
			case CURLOPT_OPENSOCKETDATA:
			case CURLOPT_CLOSESOCKETFUNCTION:
			case CURLOPT_CLOSESOCKETDATA:
			case CURLOPT_DEBUGFUNCTION:
			case CURLOPT_DEBUGDATA:
			case CURLOPT_SSL_CTX_FUNCTION:
			case CURLOPT_SSL_CTX_DATA:
			case CURLOPT_CONV_TO_NETWORK_FUNCTION:
			case CURLOPT_CONV_FROM_NETWORK_FUNCTION:
			case CURLOPT_CONV_FROM_UTF8_FUNCTION:
			case CURLOPT_INTERLEAVEFUNCTION:
			case CURLOPT_INTERLEAVEDATA:
			case CURLOPT_CHUNK_BGN_FUNCTION:
			case CURLOPT_CHUNK_END_FUNCTION:
			case CURLOPT_CHUNK_DATA:
			case CURLOPT_FNMATCH_FUNCTION:
			case CURLOPT_FNMATCH_DATA:
			case CURLOPT_STDERR:
			case CURLOPT_HTTPPOST:
			//case CURLOPT_PROXYHEADER:
			case CURLOPT_HTTP200ALIASES:
			case CURLOPT_MAIL_RCPT:
			case CURLOPT_QUOTE:
			case CURLOPT_POSTQUOTE:
			case CURLOPT_PREQUOTE:
			case CURLOPT_RESOLVE:
			case CURLOPT_SSH_KEYFUNCTION:
			case CURLOPT_SSH_KEYDATA:
			case CURLOPT_PRIVATE:
			case CURLOPT_SHARE:
			case CURLOPT_TELNETOPTIONS:
			case CURLOPT_STREAM_DEPENDS:
			case CURLOPT_STREAM_DEPENDS_E:
			case CURLOPT_CONNECT_TO:
			case CURLOPT_MIMEPOST:

				//todo
				break;

			//case CURLOPT_READDATA:
			//case CURLOPT_WRITEDATA:
			//case CURLOPT_HEADERDATA:
			//case CURLOPT_PROGRESSDATA:

			case CURLOPT_READFUNCTION:
			{
				// curl_gc_mutex.Lock ();
				// ValuePointer* callback = new ValuePointer (parameter);
				// readCallbacks[handle] = callback;
				// code = curl_easy_setopt (easy_handle, type, read_callback);
				// curl_easy_setopt (easy_handle, CURLOPT_READDATA, handle);
				// curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_READDATA:
			{
				lock_curl_gc ();

				if (readBytes.find (handle) == readBytes.end ()) {

					delete readBytesRoot[handle];

				}

				readBytes[handle] = bytes;
				readBytesPosition[handle] = 0;
				readBytesRoot[handle] = new ValuePointer ((vobj*)bytes);

				curl_easy_setopt (easy_handle, CURLOPT_SEEKFUNCTION, seek_callback);
				curl_easy_setopt (easy_handle, CURLOPT_SEEKDATA, handle);
				code = curl_easy_setopt (easy_handle, CURLOPT_READFUNCTION, read_callback);
				curl_easy_setopt (easy_handle, CURLOPT_READDATA, handle);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_WRITEFUNCTION:
			{
				lock_curl_gc ();

				if (writeCallbacks.find (handle) == writeCallbacks.end ()) {

					delete writeCallbacks[handle];
					delete writeBytesRoot[handle];

				}

				ValuePointer* callback = new ValuePointer (parameter);
				writeCallbacks[handle] = callback;
				writeBytes[handle] = bytes;
				writeBytesRoot[handle] = new ValuePointer ((vobj*)bytes);

				code = curl_easy_setopt (easy_handle, type, write_callback);
				curl_easy_setopt (easy_handle, CURLOPT_WRITEDATA, handle);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_HEADERFUNCTION:
			{
				lock_curl_gc ();

				if (headerCallbacks.find (handle) != headerCallbacks.end ()) {

					free_header_values (headerValues[handle]);
					delete headerCallbacks[handle];
					delete headerValues[handle];

				}

				ValuePointer* callback = new ValuePointer (parameter);
				headerCallbacks[handle] = callback;
				headerValues[handle] = new std::vector<char*> ();

				code = curl_easy_setopt (easy_handle, type, header_callback);
				curl_easy_setopt (easy_handle, CURLOPT_HEADERDATA, handle);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_PROGRESSFUNCTION:
			{
				lock_curl_gc ();

				if (progressCallbacks.find (handle) != progressCallbacks.end ()) {

					delete progressCallbacks[handle];
					delete progressValues[handle];

				}

				progressCallbacks[handle] = new ValuePointer (parameter);
				progressValues[handle] = new CURL_Progress ();

				code = curl_easy_setopt (easy_handle, type, progress_callback);
				curl_easy_setopt (easy_handle, CURLOPT_PROGRESSDATA, handle);
				curl_easy_setopt (easy_handle, CURLOPT_NOPROGRESS, false);

				curl_gc_mutex.Unlock ();
				break;
			}
			case CURLOPT_XFERINFOFUNCTION:
			{
				lock_curl_gc ();

				if (xferInfoCallbacks.find (handle) != xferInfoCallbacks.end ()) {

					delete xferInfoCallbacks[handle];
					delete xferInfoValues[handle];

				}

				xferInfoCallbacks[handle] = new ValuePointer (parameter);
				xferInfoValues[handle] = new CURL_XferInfo ();

				code = curl_easy_setopt (easy_handle, type, xferinfo_callback);
				curl_easy_setopt (easy_handle, CURLOPT_XFERINFODATA, handle);
				curl_easy_setopt (easy_handle, CURLOPT_NOPROGRESS, false);

				curl_gc_mutex.Unlock ();
				break;
			}

			case CURLOPT_HTTPHEADER:
			{
				lock_curl_gc ();

				if (headerSLists.find (handle) != headerSLists.end ()) {

					curl_slist_free_all (headerSLists[handle]);

				}

				struct curl_slist *chunk = NULL;
				varray* stringList = (varray*)parameter;
				hl_vstring** stringListData = hl_aptr (stringList, hl_vstring*);
				int size = stringList->size;
				hl_vstring* data;

				for (int i = 0; i < size; i++) {

					data = *stringListData++;
					chunk = curl_slist_append (chunk, data ? hl_to_utf8 (data->bytes) : NULL);

				}

				headerSLists[handle] = chunk;

				code = curl_easy_setopt (easy_handle, type, chunk);
				curl_gc_mutex.Unlock ();
				break;
			}

			default:

				// As libcurl answers for an option it doesn't know
				code = CURLE_UNKNOWN_OPTION;
				break;

		}

		return code;

	}


	// A copy of the handle's error buffer, so it can be read while the
	// transfer thread may write to it. False if it has none.
	bool copy_error_buffer (void* handle, char* copy) {

		bool found = false;

		lock_curl_gc ();

		if (errorBuffers.find (handle) != errorBuffers.end ()) {

			memcpy (copy, errorBuffers[handle], CURL_ERROR_SIZE);
			copy[CURL_ERROR_SIZE - 1] = '\0';
			found = true;

		}

		curl_gc_mutex.Unlock ();

		return found;

	}


	value lime_curl_easy_errorbuffer (value handle) {

		char copy[CURL_ERROR_SIZE];
		return copy_error_buffer (handle, copy) ? alloc_string (copy) : alloc_null ();

	}


	HL_PRIM vbyte* HL_NAME(hl_curl_easy_errorbuffer) (HL_CFFIPointer* handle) {

		char copy[CURL_ERROR_SIZE];
		if (!copy_error_buffer (handle, copy)) return NULL;
		return hl_copy_bytes ((const vbyte*)copy, (int)strlen (copy) + 1);

	}


	value lime_curl_easy_strerror (int errornum) {

		const char* result = curl_easy_strerror ((CURLcode)errornum);
		return result ? alloc_string (result) : alloc_null ();

	}


	HL_PRIM vbyte* HL_NAME(hl_curl_easy_strerror) (int errornum) {

		const char* result = curl_easy_strerror ((CURLcode)errornum);
		int length = strlen (result);
		char* _result = (char*)malloc (length + 1);
		strcpy (_result, result);
		return (vbyte*)_result;

	}


	value lime_curl_easy_unescape (value curl, HxString url, int inlength, int outlength) {

		const char* text = url.__s ? hxs_utf8 (url, nullptr) : NULL;
		if (!text) return alloc_null ();

		// Every byte curl decoded, a %00 included
		char* result = curl_easy_unescape ((CURL*)val_data(curl), text, inlength, &outlength);
		if (!result) return alloc_null ();

		value _result = alloc_string_len (result, outlength);
		curl_free (result);
		return _result;

	}


	HL_PRIM vbyte* HL_NAME(hl_curl_easy_unescape) (HL_CFFIPointer* curl, hl_vstring* url, int inlength, int outlength) {

		char* result = curl_easy_unescape ((CURL*)curl->ptr, url ? hl_to_utf8 (url->bytes) : NULL, inlength, &outlength);
		if (!result) return NULL;

		// The decoded length, then the bytes, as a %00 decodes to a zero that would end
		// the string. CURL.unescape() reads them back.
		vbyte* _result = hl_alloc_bytes (outlength + 5);
		memcpy (_result, &outlength, 4);
		memcpy (_result + 4, result, outlength);
		_result[outlength + 4] = 0;
		curl_free (result);
		return _result;

	}


	//lime_curl_formadd;
	//lime_curl_formfree;
	//lime_curl_formget;


	double lime_curl_getdate (HxString datestring, double now) {

		time_t time = (time_t)now;
		return curl_getdate (datestring.__s, &time);

	}


	HL_PRIM double HL_NAME(hl_curl_getdate) (hl_vstring* datestring, double now) {

		time_t time = (time_t)now;
		return curl_getdate (datestring ? hl_to_utf8 (datestring->bytes) : NULL, &time);

	}


	void lime_curl_global_cleanup () {

		curl_global_cleanup ();

	}


	HL_PRIM void HL_NAME(hl_curl_global_cleanup) () {

		curl_global_cleanup ();

	}


	int lime_curl_global_init (int flags) {

		return curl_global_init (flags);

	}


	HL_PRIM int HL_NAME(hl_curl_global_init) (int flags) {

		return curl_global_init (flags);

	}


	int lime_curl_multi_cleanup (value multi_handle) {

		if (!val_is_null (multi_handle)) {

			lock_curl_gc ();
			release_finalized_curl ();
			release_curl_multi (multi_handle, (CURLM*)val_data (multi_handle));
			val_gc (multi_handle, 0);
			curl_gc_mutex.Unlock ();

		}

		return CURLM_OK;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_cleanup) (HL_CFFIPointer* multi_handle) {

		if (multi_handle) {

			lock_curl_gc ();
			hl_release_finalized_curl ();
			hl_release_curl_multi (multi_handle, (CURLM*)multi_handle->ptr);
			multi_handle->finalizer = NULL;
			curl_gc_mutex.Unlock ();

		}

		return CURLM_OK;

	}


	value lime_curl_multi_init () {

		lock_curl_gc ();

		value handle = CFFIPointer (curl_multi_init (), gc_curl_multi);

		// The new handle may have the address of one that was collected
		release_finalized_curl ();

		if (curlMultiValid.find (handle) != curlMultiValid.end ()) {

			printf ("Error: Duplicate cURL Multi handle\n");

		}

		curlMultiValid[handle] = true;
		curlMultiRunningHandles[handle] = 0;
		curlMultiHandles[handle] = new std::vector<void*> ();

		curl_gc_mutex.Unlock ();

		return handle;

	}


	HL_PRIM HL_CFFIPointer* HL_NAME(hl_curl_multi_init) () {

		lock_curl_gc ();

		HL_CFFIPointer* handle = HLCFFIPointer (curl_multi_init (), (hl_finalizer)hl_gc_curl_multi);

		// The new handle may have the address of one that was collected
		hl_release_finalized_curl ();

		if (curlMultiValid.find (handle) != curlMultiValid.end ()) {

			printf ("Error: Duplicate cURL Multi handle\n");

		}

		curlMultiValid[handle] = true;
		curlMultiRunningHandles[handle] = 0;
		curlMultiHandles[handle] = new std::vector<void*> ();

		curl_gc_mutex.Unlock ();

		return handle;

	}


	int lime_curl_multi_add_handle (value multi_handle, value curl_object, value curl_handle) {

		lock_curl_gc ();

		CURLMcode result = curl_multi_add_handle ((CURLM*)val_data (multi_handle), (CURL*)val_data (curl_handle));

		if (result == CURLM_OK) {

			curlMultiReferences[curl_handle] = multi_handle;
			curlMultiHandles[multi_handle]->push_back (curl_handle);
			curlMultiObjects[curl_handle] = new ValuePointer (curl_object);

		}

		curl_gc_mutex.Unlock ();

		return result;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_add_handle) (HL_CFFIPointer* multi_handle, vdynamic* curl_object, HL_CFFIPointer* curl_handle) {

		lock_curl_gc ();

		CURLMcode result = curl_multi_add_handle ((CURLM*)multi_handle->ptr, (CURL*)curl_handle->ptr);

		if (result == CURLM_OK) {

			curlMultiReferences[curl_handle] = multi_handle;
			curlMultiHandles[multi_handle]->push_back (curl_handle);
			curlMultiObjects[curl_handle] = new ValuePointer (curl_object);

		}

		curl_gc_mutex.Unlock ();

		return result;

	}


	static int curl_multi_running_handles (void* multi_handle) {

		lock_curl_gc ();
		std::map<void*, int>::iterator it = curlMultiRunningHandles.find (multi_handle);
		int running = it != curlMultiRunningHandles.end () ? it->second : 0;
		curl_gc_mutex.Unlock ();
		return running;

	}


	// The multi handle's easy handles, looked up under the lock, which its
	// callers then let go to flush each one
	static std::vector<void*> curl_multi_handles_copy (void* multi_handle) {

		std::vector<void*> handles;
		std::map<void*, std::vector<void*>* >::iterator it = curlMultiHandles.find (multi_handle);
		if (it != curlMultiHandles.end ()) handles = *it->second;
		return handles;

	}


	// Whether an easy handle is still in the multi handle, as a callback run
	// while flushing may have removed it. Called with the lock held.
	static bool curl_multi_has_handle (void* multi_handle, void* curl_handle) {

		std::map<void*, std::vector<void*>* >::iterator it = curlMultiHandles.find (multi_handle);
		if (it == curlMultiHandles.end ()) return false;
		return std::find (it->second->begin (), it->second->end (), curl_handle) != it->second->end ();

	}


	// The CURL object of the easy handle a message is for, or NULL
	static void* curl_multi_message_object (CURL* curl) {

		lock_curl_gc ();

		void* object = NULL;
		std::map<CURL*, void*>::iterator handle = curlObjects.find (curl);

		if (handle != curlObjects.end ()) {

			std::map<void*, ValuePointer*>::iterator found = curlMultiObjects.find (handle->second);
			if (found != curlMultiObjects.end ()) object = (void*)found->second->Get ();

		}

		curl_gc_mutex.Unlock ();
		return object;

	}


	int lime_curl_multi_get_running_handles (value multi_handle) {

		return curl_multi_running_handles (multi_handle);

	}


	HL_PRIM int HL_NAME(hl_curl_multi_get_running_handles) (HL_CFFIPointer* multi_handle) {

		return curl_multi_running_handles (multi_handle);

	}


	value lime_curl_multi_info_read (value multi_handle) {

		int msgs_in_queue;
		CURLMsg* msg = curl_multi_info_read ((CURLM*)val_data (multi_handle), &msgs_in_queue);

		if (msg) {

			//const field val_id ("msg");
			const field id_curl = val_id ("curl");
			const field id_result = val_id ("result");

			// The handle maps change under the lock on other threads
			value object = (value)curl_multi_message_object (msg->easy_handle);
			value result = alloc_empty_object ();
			alloc_field (result, id_curl, object ? object : alloc_null ());

			alloc_field (result, id_result, alloc_int (msg->data.result));
			return result;

		} else {

			return alloc_null ();

		}

	}


	HL_PRIM vdynamic* HL_NAME(hl_curl_multi_info_read) (HL_CFFIPointer* multi_handle, vdynamic* result) {

		int msgs_in_queue;
		CURLMsg* msg = curl_multi_info_read ((CURLM*)multi_handle->ptr, &msgs_in_queue);

		if (msg) {

			//const field val_id ("msg");
			const int id_curl = hl_hash_utf8 ("curl");
			const int id_result = hl_hash_utf8 ("result");

			// The handle maps change under the lock on other threads
			hl_dyn_setp (result, id_curl, &hlt_dyn, (vdynamic*)curl_multi_message_object (msg->easy_handle));

			hl_dyn_seti (result, id_result, &hlt_i32, msg->data.result);
			return result;

		} else {

			return NULL;

		}

	}


	int lime_curl_multi_perform (value multi_handle) {

		CURLM* multi = (CURLM*)val_data (multi_handle);
		int runningHandles = 0;

		// Transfers, and name lookups where they can't run on a thread of
		// their own, may take a while, so the collector is let run meanwhile.
		// The lock is let go before leaving, as finalizers take it too.
		System::GCEnterBlocking ();
		curl_gc_mutex.Lock ();
		CURLMcode result = curl_multi_perform (multi, &runningHandles);
		curl_gc_mutex.Unlock ();
		System::GCExitBlocking ();

		lock_curl_gc ();

		// The lock is let go for each flush, whose callbacks may add or remove
		// handles, so the handles are walked from a copy
		std::vector<void*> handles = curl_multi_handles_copy (multi_handle);

		for (std::vector<void*>::iterator it = handles.begin (); it != handles.end (); ++it) {

			if (!curl_multi_has_handle (multi_handle, *it)) continue;

			curl_gc_mutex.Unlock ();
			lime_curl_easy_flush ((value)*it);
			lock_curl_gc ();

		}

		if (curlMultiValid.find (multi_handle) != curlMultiValid.end ()) {

			curlMultiRunningHandles[multi_handle] = runningHandles;

		}

		curl_gc_mutex.Unlock ();

		return result;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_perform) (HL_CFFIPointer* multi_handle) {

		CURLM* multi = (CURLM*)multi_handle->ptr;
		int runningHandles = 0;

		// See lime_curl_multi_perform
		System::GCEnterBlocking ();
		curl_gc_mutex.Lock ();
		CURLMcode result = curl_multi_perform (multi, &runningHandles);
		curl_gc_mutex.Unlock ();
		System::GCExitBlocking ();

		lock_curl_gc ();

		// See lime_curl_multi_perform
		std::vector<void*> handles = curl_multi_handles_copy (multi_handle);

		for (std::vector<void*>::iterator it = handles.begin (); it != handles.end (); ++it) {

			if (!curl_multi_has_handle (multi_handle, *it)) continue;

			curl_gc_mutex.Unlock ();
			lime_hl_curl_easy_flush ((HL_CFFIPointer*)*it);
			lock_curl_gc ();

		}

		if (curlMultiValid.find (multi_handle) != curlMultiValid.end ()) {

			curlMultiRunningHandles[multi_handle] = runningHandles;

		}

		curl_gc_mutex.Unlock ();

		return result;

	}


	int lime_curl_multi_remove_handle (value multi_handle, value curl_handle) {

		lock_curl_gc ();

		CURLMcode result = curl_multi_remove_handle ((CURLM*)val_data (multi_handle), (CURL*)val_data (curl_handle));

		if (/*result == CURLM_OK &&*/ curlMultiReferences.find (curl_handle) != curlMultiReferences.end ()) {

			curlMultiReferences.erase (curl_handle);

		}

		std::vector<void*>* handles = curlMultiHandles[multi_handle];

		if (handles->size () > 0) {

			for (std::vector<void*>::iterator it = handles->begin (); it != handles->end (); ++it) {

				if (*it == curl_handle) {

					handles->erase (it);
					delete curlMultiObjects[curl_handle];
					curlMultiObjects.erase (curl_handle);
					break;

				}

			}

		}

		curl_gc_mutex.Unlock ();

		return result;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_remove_handle) (HL_CFFIPointer* multi_handle, HL_CFFIPointer* curl_handle) {

		lock_curl_gc ();

		CURLMcode result = curl_multi_remove_handle ((CURLM*)multi_handle->ptr, (CURL*)curl_handle->ptr);

		if (/*result == CURLM_OK &&*/ curlMultiReferences.find (curl_handle) != curlMultiReferences.end ()) {

			curlMultiReferences.erase (curl_handle);

		}

		std::vector<void*>* handles = curlMultiHandles[multi_handle];

		if (handles->size () > 0) {

			for (std::vector<void*>::iterator it = handles->begin (); it != handles->end (); ++it) {

				if (*it == curl_handle) {

					handles->erase (it);
					delete curlMultiObjects[curl_handle];
					curlMultiObjects.erase (curl_handle);
					break;

				}

			}

		}

		curl_gc_mutex.Unlock ();

		return result;

	}


	int lime_curl_multi_setopt (value multi_handle, int option, value parameter) {

		CURLMcode code = CURLM_OK;
		CURLM* multi = (CURLM*)val_data (multi_handle);
		CURLMoption type = (CURLMoption)option;

		switch (type) {

			case CURLMOPT_PIPELINING:

				code = curl_multi_setopt (multi, type, val_bool (parameter));
				break;

			case CURLMOPT_MAXCONNECTS:
			case CURLMOPT_MAX_HOST_CONNECTIONS:
			case CURLMOPT_MAX_PIPELINE_LENGTH:
			case CURLMOPT_MAX_TOTAL_CONNECTIONS:
			case CURLMOPT_CONTENT_LENGTH_PENALTY_SIZE:
			case CURLMOPT_CHUNK_LENGTH_PENALTY_SIZE:

				code = curl_multi_setopt (multi, type, val_int (parameter));
				break;

			case CURLMOPT_SOCKETFUNCTION:
			case CURLMOPT_SOCKETDATA:
			case CURLMOPT_TIMERFUNCTION:
			case CURLMOPT_TIMERDATA:
			case CURLMOPT_PUSHFUNCTION:
			case CURLMOPT_PUSHDATA:

				// TODO?
				break;

			case CURLMOPT_PIPELINING_SITE_BL:
			case CURLMOPT_PIPELINING_SERVER_BL:

				// TODO, array to slist
				break;

			default:

				break;

		}

		return code;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_setopt) (HL_CFFIPointer* multi_handle, int option, vdynamic* parameter) {

		CURLMcode code = CURLM_OK;
		CURLM* multi = (CURLM*)multi_handle->ptr;
		CURLMoption type = (CURLMoption)option;

		switch (type) {

			case CURLMOPT_PIPELINING:

				code = curl_multi_setopt (multi, type, parameter->v.b);
				break;

			case CURLMOPT_MAXCONNECTS:
			case CURLMOPT_MAX_HOST_CONNECTIONS:
			case CURLMOPT_MAX_PIPELINE_LENGTH:
			case CURLMOPT_MAX_TOTAL_CONNECTIONS:
			case CURLMOPT_CONTENT_LENGTH_PENALTY_SIZE:
			case CURLMOPT_CHUNK_LENGTH_PENALTY_SIZE:

				code = curl_multi_setopt (multi, type, parameter->v.i);
				break;

			case CURLMOPT_SOCKETFUNCTION:
			case CURLMOPT_SOCKETDATA:
			case CURLMOPT_TIMERFUNCTION:
			case CURLMOPT_TIMERDATA:
			case CURLMOPT_PUSHFUNCTION:
			case CURLMOPT_PUSHDATA:

				// TODO?
				break;

			case CURLMOPT_PIPELINING_SITE_BL:
			case CURLMOPT_PIPELINING_SERVER_BL:

				// TODO, array to slist
				break;

			default:

				break;

		}

		return code;

	}


	int lime_curl_multi_poll (value multi_handle, int timeout_ms) {

		System::GCEnterBlocking ();

		int retcode;
		CURLMcode result = curl_multi_poll ((CURLM*)val_data (multi_handle), 0, 0, timeout_ms, &retcode);

		System::GCExitBlocking ();
		return result;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_poll) (HL_CFFIPointer* multi_handle, int timeout_ms) {

		System::GCEnterBlocking ();

		int retcode;
		CURLMcode result = curl_multi_poll ((CURLM*)multi_handle->ptr, 0, 0, timeout_ms, &retcode);

		System::GCExitBlocking ();
		return result;

	}


	// Called from any thread: it takes no lock, so a thread in curl_multi_poll wakes at once
	int lime_curl_multi_wakeup (value multi_handle) {

		return curl_multi_wakeup ((CURLM*)val_data (multi_handle));

	}


	HL_PRIM int HL_NAME(hl_curl_multi_wakeup) (HL_CFFIPointer* multi_handle) {

		return curl_multi_wakeup ((CURLM*)multi_handle->ptr);

	}


	int lime_curl_multi_wait (value multi_handle, int timeout_ms) {

		System::GCEnterBlocking ();

		int retcode;
		CURLMcode result = curl_multi_wait ((CURLM*)val_data (multi_handle), 0, 0, timeout_ms, &retcode);

		System::GCExitBlocking ();
		return result;

	}


	HL_PRIM int HL_NAME(hl_curl_multi_wait) (HL_CFFIPointer* multi_handle, int timeout_ms) {

		System::GCEnterBlocking ();

		int retcode;
		CURLMcode result = curl_multi_wait ((CURLM*)multi_handle->ptr, 0, 0, timeout_ms, &retcode);

		System::GCExitBlocking ();
		return result;

	}


	//lime_curl_multi_add_handle
	//lime_curl_multi_assign
	//lime_curl_multi_cleanup
	//lime_curl_multi_fdset
	//lime_curl_multi_info_read
	//lime_curl_multi_init
	//lime_curl_multi_perform
	//lime_curl_multi_remove_handle
	//lime_curl_multi_setopt
	//lime_curl_multi_socket
	//lime_curl_multi_socket_action
	//lime_curl_multi_strerror
	//lime_curl_multi_timeout

	//lime_curl_share_cleanup
	//lime_curl_share_init
	//lime_curl_share_setopt
	//lime_curl_share_strerror

	//lime_curl_slist_append
	//lime_curl_slist_free_all


	value lime_curl_version () {

		char* result = curl_version ();
		return result ? alloc_string (result) : alloc_null ();

	}


	HL_PRIM vbyte* HL_NAME(hl_curl_version) () {

		char* result = curl_version ();
		int length = strlen (result);
		char* _result = (char*)malloc (length + 1);
		strcpy (_result, result);
		return (vbyte*)_result;

	}


	value lime_curl_version_info (int type) {

		curl_version_info_data* data = curl_version_info ((CURLversion)type);

		if (!data) {

			return alloc_null ();

		}

		value info = alloc_empty_object ();
		alloc_field (info, val_id ("age"), alloc_int (data->age));
		alloc_field (info, val_id ("features"), alloc_int (data->features));
		alloc_field (info, val_id ("versionNum"), alloc_int (data->version_num));
		return info;

	}


	HL_PRIM vdynamic* HL_NAME(hl_curl_version_info) (int type) {

		curl_version_info_data* data = curl_version_info ((CURLversion)type);

		if (!data) {

			return NULL;

		}

		vdynamic* info = (vdynamic*)hl_alloc_dynobj ();
		hl_dyn_seti (info, hl_hash_utf8 ("age"), &hlt_i32, data->age);
		hl_dyn_seti (info, hl_hash_utf8 ("features"), &hlt_i32, data->features);
		hl_dyn_seti (info, hl_hash_utf8 ("versionNum"), &hlt_i32, data->version_num);
		return info;

	}


	// The certificates every handle trusts, as PEM, for TLS that is not curl's
	value lime_curl_get_certificates () {

		const std::string& pem = CURL_GetCertificates ();
		return pem.empty () ? alloc_null () : alloc_string_len (pem.c_str (), (int)pem.size ());

	}


	HL_PRIM vbyte* HL_NAME(hl_curl_get_certificates) () {

		const std::string& pem = CURL_GetCertificates ();
		if (pem.empty ()) return NULL;
		return hl_copy_bytes ((const vbyte*)pem.c_str (), (int)pem.size () + 1);

	}


	DEFINE_PRIME1v (lime_curl_easy_cleanup);
	DEFINE_PRIME1 (lime_curl_easy_duphandle);
	DEFINE_PRIME1 (lime_curl_easy_errorbuffer);
	DEFINE_PRIME3 (lime_curl_easy_escape);
	DEFINE_PRIME2 (lime_curl_easy_getinfo);
	DEFINE_PRIME0 (lime_curl_easy_init);
	DEFINE_PRIME1v (lime_curl_easy_flush);
	DEFINE_PRIME2 (lime_curl_easy_pause);
	DEFINE_PRIME1 (lime_curl_easy_perform);
	DEFINE_PRIME4 (lime_curl_easy_recv);
	DEFINE_PRIME1v (lime_curl_easy_reset);
	DEFINE_PRIME4 (lime_curl_easy_send);
	DEFINE_PRIME4 (lime_curl_easy_setopt);
	DEFINE_PRIME1 (lime_curl_easy_strerror);
	DEFINE_PRIME4 (lime_curl_easy_unescape);
	DEFINE_PRIME2 (lime_curl_getdate);
	DEFINE_PRIME0v (lime_curl_global_cleanup);
	DEFINE_PRIME1 (lime_curl_global_init);
	DEFINE_PRIME1 (lime_curl_multi_cleanup);
	DEFINE_PRIME0 (lime_curl_multi_init);
	DEFINE_PRIME3 (lime_curl_multi_add_handle);
	DEFINE_PRIME1 (lime_curl_multi_get_running_handles);
	DEFINE_PRIME1 (lime_curl_multi_info_read);
	DEFINE_PRIME1 (lime_curl_multi_perform);
	DEFINE_PRIME2 (lime_curl_multi_remove_handle);
	DEFINE_PRIME3 (lime_curl_multi_setopt);
	DEFINE_PRIME2 (lime_curl_multi_poll);
	DEFINE_PRIME2 (lime_curl_multi_wait);
	DEFINE_PRIME1 (lime_curl_multi_wakeup);
	DEFINE_PRIME0 (lime_curl_version);
	DEFINE_PRIME1 (lime_curl_version_info);
	DEFINE_PRIME0 (lime_curl_get_certificates);


	#define _TBYTES _OBJ (_I32 _BYTES)
	#define _TCFFIPOINTER _DYN

	DEFINE_HL_PRIM (_VOID, hl_curl_easy_cleanup, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_TCFFIPOINTER, hl_curl_easy_duphandle, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_BYTES, hl_curl_easy_errorbuffer, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_BYTES, hl_curl_easy_escape, _TCFFIPOINTER _STRING _I32);
	DEFINE_HL_PRIM (_DYN, hl_curl_easy_getinfo, _TCFFIPOINTER _I32);
	DEFINE_HL_PRIM (_TCFFIPOINTER, hl_curl_easy_init, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_curl_easy_flush, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_I32, hl_curl_easy_pause, _TCFFIPOINTER _I32);
	DEFINE_HL_PRIM (_I32, hl_curl_easy_perform, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_I32, hl_curl_easy_recv, _TCFFIPOINTER _F64 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_curl_easy_reset, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_I32, hl_curl_easy_send, _TCFFIPOINTER _F64 _I32 _I32);
	DEFINE_HL_PRIM (_I32, hl_curl_easy_setopt, _TCFFIPOINTER _I32 _DYN _TBYTES);
	DEFINE_HL_PRIM (_BYTES, hl_curl_easy_strerror, _I32);
	DEFINE_HL_PRIM (_BYTES, hl_curl_easy_unescape, _TCFFIPOINTER _STRING _I32 _I32);
	DEFINE_HL_PRIM (_F64, hl_curl_getdate, _STRING _F64);
	DEFINE_HL_PRIM (_VOID, hl_curl_global_cleanup, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_curl_global_init, _I32);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_cleanup, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_TCFFIPOINTER, hl_curl_multi_init, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_add_handle, _TCFFIPOINTER _DYN _TCFFIPOINTER);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_get_running_handles, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_DYN, hl_curl_multi_info_read, _TCFFIPOINTER _DYN);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_perform, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_remove_handle, _TCFFIPOINTER _TCFFIPOINTER);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_setopt, _TCFFIPOINTER _I32 _DYN);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_poll, _TCFFIPOINTER _I32);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_wait, _TCFFIPOINTER _I32);
	DEFINE_HL_PRIM (_I32, hl_curl_multi_wakeup, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_BYTES, hl_curl_version, _NO_ARG);
	DEFINE_HL_PRIM (_DYN, hl_curl_version_info, _I32);
	DEFINE_HL_PRIM (_BYTES, hl_curl_get_certificates, _NO_ARG);


}


extern "C" int lime_curl_register_prims () {

	return 0;

}
