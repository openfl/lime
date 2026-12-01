package lime.system;

import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
import lime.app.Application;
import lime.utils.Log;

/**
	Values kept by key between runs of the application, encrypted by the
	system, for secrets such as sign-in tokens. It is Adobe AIR's
	`EncryptedLocalStore`.

	The values belong to the application, by its package name
	(`meta.packageName`, from the project's `<meta package="..." />`). The
	package name is set just after the application is made, so the values
	can't be read or kept before then, as in the constructor of a Lime
	application's main class: a call there gives `null` or `false` and warns
	in the log, rather than reading as no value kept.

	Each system keeps them its own way:

	- macOS and iOS: in the Keychain, as generic passwords whose service is the
	  package name and whose account is the key.
	- Windows: each in a file of its own in a `SecureStorage` folder of
	  `System.applicationStorageDirectory`, encrypted with DPAPI for the user.
	- Linux: in the Secret Service, as GNOME Keyring and KDE Wallet keep it,
	  through libsecret, where it is installed.
	- Android 6.0 and later: in the application's own preferences, encrypted
	  with an AES key that the Android Keystore holds.

	Where there is no such store, as on HTML5, whose browsers have none, on
	Android before 6.0, and on Linux without libsecret or a running keyring,
	`isSupported` is `false`, `get()` gives `null` and the others give `false`.

	The calls are synchronous, as AIR's are, and each waits for the system,
	which may show the user a prompt first: on Linux to unlock a keyring, and
	on macOS when another build of the application than the one that kept a
	value reads it, as after an unsigned application is built again. Make them
	outside code that has to finish within a frame. The store is meant for
	small values, which are kept and read whole. Only the values are
	encrypted, not the keys.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
class SecureStorage
{
	/**
		Whether the system has a secure store the application can use.
	**/
	public static var isSupported(get, never):Bool;

	/**
		Removes every value the application keeps.

		@return	`true` where the application keeps no value afterwards
	**/
	public static function clear():Bool
	{
		#if (lime_cffi && !macro)
		if (!isSupported) return false;
		var id = __id("clear");
		if (id == null) return false;
		return NativeCFFI.lime_secure_storage_clear(id, __directory());
		#else
		return false;
		#end
	}

	/**
		The value kept for `key`.

		@param	key	The key the value was kept for
		@return	The value, or `null` where `key` has none, or where its value
		can't be read, as after the application's data was restored on another
		device, whose system can't decrypt it
	**/
	public static function get(key:String):Bytes
	{
		#if (lime_cffi && !macro)
		if (!isSupported) return null;
		var id = __id("get");
		if (id == null || !__isKey(key)) return null;

		// Null for a key with no value, and empty Bytes for an empty value
		var bytes = Bytes.alloc(0);
		if (NativeCFFI.lime_secure_storage_get(id, __directory(), key, bytes) != null) return bytes;
		#end

		return null;
	}

	/**
		Removes the value kept for `key`.

		@param	key	The key whose value is removed
		@return	`true` where `key` has no value afterwards, as for a key that
		had none
	**/
	public static function remove(key:String):Bool
	{
		#if (lime_cffi && !macro)
		if (!isSupported) return false;
		var id = __id("remove");
		if (id == null || !__isKey(key)) return false;
		return NativeCFFI.lime_secure_storage_remove(id, __directory(), key);
		#else
		return false;
		#end
	}

	/**
		Keeps `value` for `key`, in place of any value it had.

		@param	key	Any string but an empty one or one with a zero character
		@param	value	The bytes to keep, which may be empty, but not `null`
		@return	`true` where the value was kept
	**/
	public static function set(key:String, value:Bytes):Bool
	{
		#if (lime_cffi && !macro)
		if (!isSupported) return false;
		var id = __id("set");
		if (id == null || !__isKey(key) || value == null) return false;
		return NativeCFFI.lime_secure_storage_set(id, __directory(), key, value);
		#else
		return false;
		#end
	}

	// Where Windows keeps a file for each value, which the other systems don't need
	@:noCompletion private static function __directory():String
	{
		#if (windows && !winrt)
		var storage = System.applicationStorageDirectory;
		return storage != null ? storage + "SecureStorage" : null;
		#else
		return null;
		#end
	}

	// The application's package name, which is set just after the application is made. A call before then fails,
	// and says why, as a null from get() would read as no value kept
	@:noCompletion private static function __id(call:String):String
	{
		var id = Application.current != null ? Application.current.meta.get("packageName") : null;
		if (id != null && id != "") return id;

		Log.warn("SecureStorage." + call + "() was called before the application's meta.packageName was set, which the values "
			+ "are kept for, so it did nothing. The package name is set just after the application is made, so the store can be "
			+ "used from the application's first event on, rather than in its constructor");
		return null;
	}

	// A key with a zero in it would be cut short where a system takes keys as C strings
	@:noCompletion private static inline function __isKey(key:String):Bool
	{
		return key != null && key != "" && key.indexOf("\x00") == -1;
	}

	// Get & Set Methods

	private static function get_isSupported():Bool
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_secure_storage_is_supported();
		#else
		return false;
		#end
	}
}
