#ifndef LIME_SYSTEM_SECURE_STORAGE_H
#define LIME_SYSTEM_SECURE_STORAGE_H


#include <vector>


namespace lime {


	// Values kept by key for an application's id, encrypted by the system: in the
	// Keychain on macOS and iOS, with DPAPI on Windows, through the Secret Service
	// on Linux and with a key in the Android Keystore on Android. Windows keeps each
	// value in a file in the directory given, which the others don't use.
	class SecureStorage {


		public:

			static bool Clear (const char* id, const char* directory);
			// False for a key with no value, as for a store that can't be read
			static bool Get (const char* id, const char* directory, const char* key, std::vector<unsigned char>* value);
			static bool IsSupported ();
			// True where the key has no value afterwards, as for a key that had none
			static bool Remove (const char* id, const char* directory, const char* key);
			static bool Set (const char* id, const char* directory, const char* key, const unsigned char* data, int length);


	};


}


#endif
