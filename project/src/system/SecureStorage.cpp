#include <system/SecureStorage.h>

#if defined (HX_WINDOWS) && !defined (HX_WINRT)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <wincrypt.h>
#include <bcrypt.h>
#include <string.h>
#include <string>
#elif defined (__APPLE__)
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#elif defined (ANDROID)
#include <jni.h>
#include <SDL.h>
#include <mutex>
#elif defined (__linux__) && !defined (__EMSCRIPTEN__)
#include <dlfcn.h>
#include <string>
#endif


namespace lime {


	#if defined (HX_WINDOWS) && !defined (HX_WINRT)


	// Each value is kept in a file of its own, encrypted with DPAPI for the user,
	// as Credential Manager holds no more than 2560 bytes a value


	static std::wstring WideString (const char* utf8) {

		int size = (int)strlen (utf8);
		if (size == 0) return std::wstring ();

		int length = MultiByteToWideChar (CP_UTF8, 0, utf8, size, NULL, 0);
		if (length <= 0) return std::wstring ();

		std::wstring result (length, L'\0');
		MultiByteToWideChar (CP_UTF8, 0, utf8, size, &result[0], length);
		return result;

	}


	// What a value is bound to: Lime's store, the application's id and the key,
	// apart, so no two of them are one
	static std::string Binding (const char* id, const char* key) {

		std::string binding ("lime.SecureStorage");
		binding.push_back ('\0');
		binding.append (id);
		binding.push_back ('\0');
		binding.append (key);
		return binding;

	}


	// A key's file is named for a SHA-256 hash of what its value is bound to, so any
	// key makes a name Windows can hold, whatever its characters and length, and keys
	// that differ only in case, as Windows' file names don't, are two files
	static bool KeyFile (const char* id, const char* directory, const char* key, std::wstring* path) {

		std::string binding = Binding (id, key);
		unsigned char hash[32];
		bool hashed = false;

		BCRYPT_ALG_HANDLE algorithm = NULL;

		if (BCRYPT_SUCCESS (BCryptOpenAlgorithmProvider (&algorithm, BCRYPT_SHA256_ALGORITHM, NULL, 0))) {

			BCRYPT_HASH_HANDLE handle = NULL;

			if (BCRYPT_SUCCESS (BCryptCreateHash (algorithm, &handle, NULL, 0, NULL, 0, 0))) {

				hashed = BCRYPT_SUCCESS (BCryptHashData (handle, (PUCHAR)binding.data (), (ULONG)binding.size (), 0))
					&& BCRYPT_SUCCESS (BCryptFinishHash (handle, hash, sizeof (hash), 0));
				BCryptDestroyHash (handle);

			}

			BCryptCloseAlgorithmProvider (algorithm, 0);

		}

		if (!hashed) return false;

		static const wchar_t digits[] = L"0123456789abcdef";
		std::wstring name;

		for (int i = 0; i < 32; i++) {

			name.push_back (digits[hash[i] >> 4]);
			name.push_back (digits[hash[i] & 15]);

		}

		*path = WideString (directory) + L"\\" + name;
		return true;

	}


	// A key's file, or a file written for one before it is moved over it
	static bool IsKeyFileName (const wchar_t* name) {

		for (int i = 0; i < 64; i++) {

			wchar_t c = name[i];
			if (!((c >= L'0' && c <= L'9') || (c >= L'a' && c <= L'f'))) return false;

		}

		return name[64] == L'\0' || name[64] == L'.';

	}


	static bool CreateDirectories (const std::wstring& path) {

		if (path.empty ()) return false;

		DWORD attributes = GetFileAttributesW (path.c_str ());
		if (attributes != INVALID_FILE_ATTRIBUTES) return (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0;

		size_t separator = path.find_last_of (L"\\/");

		if (separator != std::wstring::npos && separator > 0 && path[separator - 1] != L':' && !CreateDirectories (path.substr (0, separator))) {

			return false;

		}

		return CreateDirectoryW (path.c_str (), NULL) || GetLastError () == ERROR_ALREADY_EXISTS;

	}


	bool SecureStorage::Clear (const char* id, const char* directory) {

		if (!id || !directory) return false;

		// The directory is the application's own, so every value in it is the application's
		std::wstring folder = WideString (directory);
		WIN32_FIND_DATAW data;
		HANDLE find = FindFirstFileW ((folder + L"\\*").c_str (), &data);

		if (find == INVALID_HANDLE_VALUE) {

			DWORD error = GetLastError ();
			return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;

		}

		bool cleared = true;

		do {

			if (!(data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && IsKeyFileName (data.cFileName)) {

				if (!DeleteFileW ((folder + L"\\" + data.cFileName).c_str ()) && GetLastError () != ERROR_FILE_NOT_FOUND) {

					cleared = false;

				}

			}

		} while (FindNextFileW (find, &data));

		FindClose (find);
		return cleared;

	}


	bool SecureStorage::Get (const char* id, const char* directory, const char* key, std::vector<unsigned char>* value) {

		std::wstring path;
		if (!id || !directory || !key || !value || !KeyFile (id, directory, key, &path)) return false;

		HANDLE file = CreateFileW (path.c_str (), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
		if (file == INVALID_HANDLE_VALUE) return false;

		std::vector<unsigned char> blob;
		LARGE_INTEGER size;
		bool read = GetFileSizeEx (file, &size) && size.QuadPart > 0 && size.QuadPart < 0x7FFFFFFF;

		if (read) {

			blob.resize ((size_t)size.QuadPart);
			DWORD count = 0;
			read = ReadFile (file, &blob[0], (DWORD)blob.size (), &count, NULL) && count == blob.size ();

		}

		CloseHandle (file);
		if (!read) return false;

		std::string binding = Binding (id, key);
		DATA_BLOB input = { (DWORD)blob.size (), &blob[0] };
		DATA_BLOB entropy = { (DWORD)binding.size (), (BYTE*)binding.data () };
		DATA_BLOB output = { 0, NULL };

		// A file moved here from another key's name, or another application's, was
		// bound to that key and fails here
		if (!CryptUnprotectData (&input, NULL, &entropy, NULL, NULL, CRYPTPROTECT_UI_FORBIDDEN, &output)) return false;

		value->assign (output.pbData, output.pbData + output.cbData);

		if (output.pbData) {

			SecureZeroMemory (output.pbData, output.cbData);
			LocalFree (output.pbData);

		}

		return true;

	}


	bool SecureStorage::IsSupported () {

		return true;

	}


	bool SecureStorage::Remove (const char* id, const char* directory, const char* key) {

		std::wstring path;
		if (!id || !directory || !key || !KeyFile (id, directory, key, &path)) return false;

		if (DeleteFileW (path.c_str ())) return true;

		DWORD error = GetLastError ();
		return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;

	}


	bool SecureStorage::Set (const char* id, const char* directory, const char* key, const unsigned char* data, int length) {

		std::wstring path;
		if (!id || !directory || !key || length < 0 || (length > 0 && !data) || !KeyFile (id, directory, key, &path)) return false;
		if (!CreateDirectories (WideString (directory))) return false;

		std::string binding = Binding (id, key);
		BYTE empty = 0;
		DATA_BLOB input = { (DWORD)length, length > 0 ? (BYTE*)data : &empty };
		DATA_BLOB entropy = { (DWORD)binding.size (), (BYTE*)binding.data () };
		DATA_BLOB output = { 0, NULL };

		if (!CryptProtectData (&input, NULL, &entropy, NULL, NULL, CRYPTPROTECT_UI_FORBIDDEN, &output)) return false;

		// Written beside the key's file first, and moved over it, so a value is never
		// left half written. The name is the writer's own, for threads and processes
		// that set the same key at once
		std::wstring temporary = path + L"." + std::to_wstring (GetCurrentProcessId ()) + L"." + std::to_wstring (GetCurrentThreadId ()) + L".tmp";
		bool written = false;

		HANDLE file = CreateFileW (temporary.c_str (), GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);

		if (file != INVALID_HANDLE_VALUE) {

			DWORD count = 0;
			written = WriteFile (file, output.pbData, output.cbData, &count, NULL) && count == output.cbData && FlushFileBuffers (file);
			CloseHandle (file);

		}

		LocalFree (output.pbData);

		if (written && MoveFileExW (temporary.c_str (), path.c_str (), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {

			return true;

		}

		DeleteFileW (temporary.c_str ());
		return false;

	}


	#elif defined (__APPLE__)


	// Generic passwords in the Keychain, with the application's id as their service and
	// each key as an account


	static CFMutableDictionaryRef CreateQuery (const char* id, const char* key) {

		CFStringRef service = CFStringCreateWithCString (kCFAllocatorDefault, id, kCFStringEncodingUTF8);
		CFStringRef account = key ? CFStringCreateWithCString (kCFAllocatorDefault, key, kCFStringEncodingUTF8) : NULL;

		if (!service || (key && !account)) {

			if (service) CFRelease (service);
			if (account) CFRelease (account);
			return NULL;

		}

		CFMutableDictionaryRef query = CFDictionaryCreateMutable (kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFDictionarySetValue (query, kSecClass, kSecClassGenericPassword);
		CFDictionarySetValue (query, kSecAttrService, service);
		if (account) CFDictionarySetValue (query, kSecAttrAccount, account);

		CFRelease (service);
		if (account) CFRelease (account);
		return query;

	}


	static bool CanUseKeychain () {

		CFMutableDictionaryRef query = CreateQuery ("org.openfl.lime.SecureStorage", "");
		if (!query) return false;

		CFDictionarySetValue (query, kSecMatchLimit, kSecMatchLimitOne);
		OSStatus status = SecItemCopyMatching (query, NULL);
		CFRelease (query);

		// Where the Keychain can't be used, as by an iOS application without the
		// entitlement it needs, a search fails rather than finding nothing
		return status == errSecItemNotFound || status == errSecSuccess;

	}


	bool SecureStorage::Clear (const char* id, const char* directory) {

		CFMutableDictionaryRef query = id ? CreateQuery (id, NULL) : NULL;
		if (!query) return false;

		// macOS has deleted only one of the items a query matches in a call, so it is
		// asked again until none is left
		OSStatus status;
		int deleted = 0;

		do {

			status = SecItemDelete (query);

		} while (status == errSecSuccess && ++deleted < 100000);

		CFRelease (query);
		return status == errSecItemNotFound;

	}


	bool SecureStorage::Get (const char* id, const char* directory, const char* key, std::vector<unsigned char>* value) {

		CFMutableDictionaryRef query = id && key && value ? CreateQuery (id, key) : NULL;
		if (!query) return false;

		CFDictionarySetValue (query, kSecReturnData, kCFBooleanTrue);
		CFDictionarySetValue (query, kSecMatchLimit, kSecMatchLimitOne);

		CFTypeRef result = NULL;
		OSStatus status = SecItemCopyMatching (query, &result);
		CFRelease (query);

		if (status != errSecSuccess) {

			if (result) CFRelease (result);
			return false;

		}

		value->clear ();

		if (result && CFGetTypeID (result) == CFDataGetTypeID ()) {

			CFIndex length = CFDataGetLength ((CFDataRef)result);
			const UInt8* bytes = CFDataGetBytePtr ((CFDataRef)result);
			if (length > 0 && bytes) value->assign (bytes, bytes + length);

		}

		if (result) CFRelease (result);
		return true;

	}


	bool SecureStorage::IsSupported () {

		static bool supported = CanUseKeychain ();
		return supported;

	}


	bool SecureStorage::Remove (const char* id, const char* directory, const char* key) {

		CFMutableDictionaryRef query = id && key ? CreateQuery (id, key) : NULL;
		if (!query) return false;

		OSStatus status = SecItemDelete (query);
		CFRelease (query);
		return status == errSecSuccess || status == errSecItemNotFound;

	}


	bool SecureStorage::Set (const char* id, const char* directory, const char* key, const unsigned char* data, int length) {

		if (length < 0 || (length > 0 && !data)) return false;

		CFMutableDictionaryRef query = id && key ? CreateQuery (id, key) : NULL;
		if (!query) return false;

		CFDataRef value = CFDataCreate (kCFAllocatorDefault, length > 0 ? data : NULL, length);
		CFMutableDictionaryRef update = CFDictionaryCreateMutable (kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFDictionarySetValue (update, kSecValueData, value);

		OSStatus status = SecItemUpdate (query, update);

		if (status == errSecItemNotFound) {

			CFDictionarySetValue (query, kSecValueData, value);
			status = SecItemAdd (query, NULL);

			// Added by another thread or process since the update found none
			if (status == errSecDuplicateItem) {

				CFDictionaryRemoveValue (query, kSecValueData);
				status = SecItemUpdate (query, update);

			}

		}

		CFRelease (update);
		CFRelease (value);
		CFRelease (query);
		return status == errSecSuccess;

	}


	#elif defined (ANDROID)


	// org.haxe.lime.SecureStorage keeps the values, encrypted with a key in the Android
	// Keystore, in the application's own preferences, which are its alone, so the id
	// and directory aren't needed


	static jclass storageClass = NULL;
	static std::mutex storageClassMutex;


	// SDL's thread finds the application's classes, and another thread asks the
	// application's class loader, as its FindClass only sees the system's
	static jclass StorageClass (JNIEnv* env) {

		std::lock_guard<std::mutex> lock (storageClassMutex);
		if (storageClass) return storageClass;

		jclass found = env->FindClass ("org/haxe/lime/SecureStorage");

		if (!found) {

			env->ExceptionClear ();

			jobject activity = (jobject)SDL_AndroidGetActivity ();
			if (!activity) return NULL;

			jclass activityClass = env->GetObjectClass (activity);
			jmethodID getClassLoader = env->GetMethodID (activityClass, "getClassLoader", "()Ljava/lang/ClassLoader;");
			jobject loader = getClassLoader ? env->CallObjectMethod (activity, getClassLoader) : NULL;
			if (env->ExceptionCheck ()) env->ExceptionClear ();

			if (loader) {

				jclass loaderClass = env->GetObjectClass (loader);
				jmethodID loadClass = env->GetMethodID (loaderClass, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
				jstring name = env->NewStringUTF ("org.haxe.lime.SecureStorage");

				if (loadClass && name) found = (jclass)env->CallObjectMethod (loader, loadClass, name);

				if (env->ExceptionCheck ()) {

					env->ExceptionClear ();
					found = NULL;

				}

				if (name) env->DeleteLocalRef (name);
				env->DeleteLocalRef (loaderClass);
				env->DeleteLocalRef (loader);

			}

			env->DeleteLocalRef (activityClass);
			env->DeleteLocalRef (activity);

			if (!found) return NULL;

		}

		storageClass = (jclass)env->NewGlobalRef (found);
		env->DeleteLocalRef (found);
		return storageClass;

	}


	static jmethodID StorageMethod (JNIEnv* env, jclass storage, const char* name, const char* signature) {

		jmethodID method = env->GetStaticMethodID (storage, name, signature);
		if (!method) env->ExceptionClear ();
		return method;

	}


	// A key as Java's UTF-16, as NewStringUTF takes Java's own form of UTF-8, which
	// writes characters beyond the Basic Multilingual Plane another way
	static jstring JavaString (JNIEnv* env, const char* utf8) {

		std::vector<jchar> chars;
		const unsigned char* c = (const unsigned char*)utf8;

		while (*c) {

			unsigned int code = 0xFFFD;
			int extra = 0;

			if (*c < 0x80) {

				code = *c;

			} else if ((*c & 0xE0) == 0xC0) {

				code = *c & 0x1F;
				extra = 1;

			} else if ((*c & 0xF0) == 0xE0) {

				code = *c & 0x0F;
				extra = 2;

			} else if ((*c & 0xF8) == 0xF0) {

				code = *c & 0x07;
				extra = 3;

			}

			c++;

			for (int i = 0; i < extra; i++, c++) {

				if ((*c & 0xC0) != 0x80) {

					code = 0xFFFD;
					break;

				}

				code = (code << 6) | (*c & 0x3F);

			}

			if (code > 0x10FFFF) code = 0xFFFD;

			if (code >= 0x10000) {

				code -= 0x10000;
				chars.push_back ((jchar)(0xD800 + (code >> 10)));
				chars.push_back ((jchar)(0xDC00 + (code & 0x3FF)));

			} else {

				chars.push_back ((jchar)code);

			}

		}

		return env->NewString (chars.empty () ? NULL : &chars[0], (jsize)chars.size ());

	}


	static bool CallBoolean (const char* name, const char* signature, const char* key, const unsigned char* data, int length) {

		JNIEnv* env = (JNIEnv*)SDL_AndroidGetJNIEnv ();
		jclass storage = env ? StorageClass (env) : NULL;
		jmethodID method = storage ? StorageMethod (env, storage, name, signature) : NULL;
		if (!method) return false;

		jstring javaKey = key ? JavaString (env, key) : NULL;
		jbyteArray array = NULL;

		if (data || length > 0) {

			array = env->NewByteArray (length);
			if (array && length > 0) env->SetByteArrayRegion (array, 0, length, (const jbyte*)data);

		}

		bool result = false;

		if (!env->ExceptionCheck () && (!key || javaKey)) {

			if (data || length > 0) {

				result = array && env->CallStaticBooleanMethod (storage, method, javaKey, array);

			} else if (key) {

				result = env->CallStaticBooleanMethod (storage, method, javaKey);

			} else {

				result = env->CallStaticBooleanMethod (storage, method);

			}

		}

		if (env->ExceptionCheck ()) {

			env->ExceptionClear ();
			result = false;

		}

		if (array) env->DeleteLocalRef (array);
		if (javaKey) env->DeleteLocalRef (javaKey);
		return result;

	}


	bool SecureStorage::Clear (const char* id, const char* directory) {

		return CallBoolean ("clear", "()Z", NULL, NULL, 0);

	}


	bool SecureStorage::Get (const char* id, const char* directory, const char* key, std::vector<unsigned char>* value) {

		if (!key || !value) return false;

		JNIEnv* env = (JNIEnv*)SDL_AndroidGetJNIEnv ();
		jclass storage = env ? StorageClass (env) : NULL;
		jmethodID method = storage ? StorageMethod (env, storage, "get", "(Ljava/lang/String;)[B") : NULL;
		if (!method) return false;

		jstring javaKey = JavaString (env, key);
		jbyteArray result = javaKey ? (jbyteArray)env->CallStaticObjectMethod (storage, method, javaKey) : NULL;
		bool found = false;

		if (env->ExceptionCheck ()) {

			env->ExceptionClear ();
			result = NULL;

		} else if (result) {

			jsize length = env->GetArrayLength (result);
			value->resize (length);
			if (length > 0) env->GetByteArrayRegion (result, 0, length, (jbyte*)&(*value)[0]);
			found = true;

		}

		if (result) env->DeleteLocalRef (result);
		if (javaKey) env->DeleteLocalRef (javaKey);
		return found;

	}


	bool SecureStorage::IsSupported () {

		return CallBoolean ("isSupported", "()Z", NULL, NULL, 0);

	}


	bool SecureStorage::Remove (const char* id, const char* directory, const char* key) {

		return key && CallBoolean ("remove", "(Ljava/lang/String;)Z", key, NULL, 0);

	}


	bool SecureStorage::Set (const char* id, const char* directory, const char* key, const unsigned char* data, int length) {

		static const unsigned char empty = 0;
		if (!key || length < 0 || (length > 0 && !data)) return false;
		return CallBoolean ("set", "(Ljava/lang/String;[B)Z", key, data ? data : &empty, length);

	}


	#elif defined (__linux__) && !defined (__EMSCRIPTEN__)


	// Items in the Secret Service, as GNOME Keyring and KDE Wallet keep them, through
	// libsecret, which is opened where it is installed rather than linked. An item's
	// attributes are the application's id and the key, under Lime's own schema


	namespace {

		struct GError {

			unsigned int domain;
			int code;
			char* message;

		};

		struct SecretSchemaAttribute {

			const char* name;
			int type;

		};

		struct SecretSchema {

			const char* name;
			int flags;
			SecretSchemaAttribute attributes[32];
			int reserved;
			void* reserved1;
			void* reserved2;
			void* reserved3;
			void* reserved4;
			void* reserved5;
			void* reserved6;
			void* reserved7;

		};

		typedef unsigned int (*GHashFunc) (const void*);
		typedef int (*GEqualFunc) (const void*, const void*);

		struct LibSecret {

			void* (*g_hash_table_new) (GHashFunc, GEqualFunc);
			int (*g_hash_table_insert) (void*, void*, void*);
			void (*g_hash_table_unref) (void*);
			GHashFunc g_str_hash;
			GEqualFunc g_str_equal;
			void (*g_error_free) (GError*);
			void* (*secret_value_new) (const char*, long, const char*);
			const char* (*secret_value_get) (void*, unsigned long*);
			void (*secret_value_unref) (void*);
			int (*secret_service_store_sync) (void*, const SecretSchema*, void*, const char*, const char*, void*, void*, GError**);
			void* (*secret_service_lookup_sync) (void*, const SecretSchema*, void*, void*, GError**);
			int (*secret_service_clear_sync) (void*, const SecretSchema*, void*, void*, GError**);

		};

		// SECRET_SCHEMA_ATTRIBUTE_STRING is 0
		const SecretSchema schema = {
			"org.openfl.lime.SecureStorage", 0,
			{ { "application", 0 }, { "key", 0 }, { NULL, 0 } },
			0, NULL, NULL, NULL, NULL, NULL, NULL, NULL
		};

	}


	static LibSecret* OpenLibSecret () {

		void* handle = dlopen ("libsecret-1.so.0", RTLD_NOW | RTLD_LOCAL);
		if (!handle) return NULL;

		LibSecret* library = new LibSecret ();
		bool found = true;

		// GLib's functions are found through libsecret, which needs it
		#define LIME_SECRET_SYMBOL(name) found = found && (*(void**)(&library->name) = dlsym (handle, #name)) != NULL
		LIME_SECRET_SYMBOL (g_hash_table_new);
		LIME_SECRET_SYMBOL (g_hash_table_insert);
		LIME_SECRET_SYMBOL (g_hash_table_unref);
		LIME_SECRET_SYMBOL (g_str_hash);
		LIME_SECRET_SYMBOL (g_str_equal);
		LIME_SECRET_SYMBOL (g_error_free);
		LIME_SECRET_SYMBOL (secret_value_new);
		LIME_SECRET_SYMBOL (secret_value_get);
		LIME_SECRET_SYMBOL (secret_value_unref);
		LIME_SECRET_SYMBOL (secret_service_store_sync);
		LIME_SECRET_SYMBOL (secret_service_lookup_sync);
		LIME_SECRET_SYMBOL (secret_service_clear_sync);
		#undef LIME_SECRET_SYMBOL

		if (!found) {

			delete library;
			dlclose (handle);
			return NULL;

		}

		return library;

	}


	static LibSecret* GetLibSecret () {

		static LibSecret* library = OpenLibSecret ();
		return library;

	}


	static void* CreateAttributes (LibSecret* library, const char* id, const char* key) {

		void* attributes = library->g_hash_table_new (library->g_str_hash, library->g_str_equal);
		library->g_hash_table_insert (attributes, (void*)"application", (void*)id);
		if (key) library->g_hash_table_insert (attributes, (void*)"key", (void*)key);
		return attributes;

	}


	// Whether the call failed, rather than finding nothing
	static bool Failed (LibSecret* library, GError* error) {

		if (!error) return false;
		library->g_error_free (error);
		return true;

	}


	static bool ClearItems (const char* id, const char* key) {

		LibSecret* library = GetLibSecret ();
		if (!library || !id) return false;

		void* attributes = CreateAttributes (library, id, key);
		GError* error = NULL;
		library->secret_service_clear_sync (NULL, &schema, attributes, NULL, &error);
		library->g_hash_table_unref (attributes);

		// False without an error is no item to delete
		return !Failed (library, error);

	}


	static bool CanUseSecretService () {

		LibSecret* library = GetLibSecret ();
		if (!library) return false;

		// A search for what was never kept needs no keyring unlocked, and fails where
		// no Secret Service answers on the session bus
		void* attributes = CreateAttributes (library, "", "");
		GError* error = NULL;
		void* value = library->secret_service_lookup_sync (NULL, &schema, attributes, NULL, &error);
		library->g_hash_table_unref (attributes);
		if (value) library->secret_value_unref (value);
		return !Failed (library, error);

	}


	bool SecureStorage::Clear (const char* id, const char* directory) {

		return ClearItems (id, NULL);

	}


	bool SecureStorage::Get (const char* id, const char* directory, const char* key, std::vector<unsigned char>* value) {

		LibSecret* library = GetLibSecret ();
		if (!library || !id || !key || !value) return false;

		void* attributes = CreateAttributes (library, id, key);
		GError* error = NULL;
		void* secret = library->secret_service_lookup_sync (NULL, &schema, attributes, NULL, &error);
		library->g_hash_table_unref (attributes);

		if (Failed (library, error) || !secret) {

			if (secret) library->secret_value_unref (secret);
			return false;

		}

		unsigned long length = 0;
		const unsigned char* data = (const unsigned char*)library->secret_value_get (secret, &length);
		value->clear ();
		if (data && length > 0) value->assign (data, data + length);
		library->secret_value_unref (secret);
		return true;

	}


	bool SecureStorage::IsSupported () {

		static bool supported = CanUseSecretService ();
		return supported;

	}


	bool SecureStorage::Remove (const char* id, const char* directory, const char* key) {

		return key && ClearItems (id, key);

	}


	bool SecureStorage::Set (const char* id, const char* directory, const char* key, const unsigned char* data, int length) {

		LibSecret* library = GetLibSecret ();
		if (!library || !id || !key || length < 0 || (length > 0 && !data)) return false;

		// libsecret copies the value into memory that isn't swapped out
		void* secret = library->secret_value_new (length > 0 ? (const char*)data : "", length, "application/octet-stream");
		if (!secret) return false;

		std::string label = std::string (id) + ": " + key;
		void* attributes = CreateAttributes (library, id, key);
		GError* error = NULL;

		// An item with the same attributes is replaced, in the default collection
		int stored = library->secret_service_store_sync (NULL, &schema, attributes, NULL, label.c_str (), secret, NULL, &error);

		library->g_hash_table_unref (attributes);
		library->secret_value_unref (secret);
		return !Failed (library, error) && stored;

	}


	#else


	// No store, as in a browser


	bool SecureStorage::Clear (const char* id, const char* directory) {

		return false;

	}


	bool SecureStorage::Get (const char* id, const char* directory, const char* key, std::vector<unsigned char>* value) {

		return false;

	}


	bool SecureStorage::IsSupported () {

		return false;

	}


	bool SecureStorage::Remove (const char* id, const char* directory, const char* key) {

		return false;

	}


	bool SecureStorage::Set (const char* id, const char* directory, const char* key, const unsigned char* data, int length) {

		return false;

	}


	#endif


}
