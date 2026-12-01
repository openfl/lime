package lime.system;

import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
import lime.app.Application;
import lime.utils.Log;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
class SecureStorage
{
	public static var isSupported(get, never):Bool;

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
