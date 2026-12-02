package lime.system;

#if (!lime_doc_gen || lime_cffi)
import lime._internal.backend.native.NativeCFFI;
import lime.app.Application;
import lime.app.Event;

/**
	Watches folders for files added, deleted, changed and moved, and reports
	them on the main thread, in the application's updates.

	While it watches a folder, the application keeps it. Once it watches none,
	after `removeDirectory()` of each or `dispose()`, it holds no thread and
	can be collected.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.app.Application)
class FileWatcher
{
	public var onAdd = new Event<String->Void>();
	public var onDelete = new Event<String->Void>();
	public var onModify = new Event<String->Void>();
	public var onMove = new Event<String->String->Void>();

	@:noCompletion private var handle:CFFIPointer;
	@:noCompletion private var __hasUpdate:Bool;
	@:noCompletion private var __ids:Map<String, Int>;
	// Given to each update, so the native watcher holds nothing that keeps this one (#2729)
	@:noCompletion private var __onChange:Dynamic;

	public function new()
	{
		#if (lime_cffi && !macro)
		handle = NativeCFFI.lime_file_watcher_create();
		__ids = new Map();

		#if hl
		__onChange = function(directory:hl.Bytes, file:hl.Bytes, action:Int, oldFile:hl.Bytes):Void
		{
			this_onChange(CFFI.stringValue(directory), CFFI.stringValue(file), action, CFFI.stringValue(oldFile));
		};
		#else
		__onChange = this_onChange;
		#end
		#end
	}

	/**
		Starts watching `path`. Returns `false` when it can't be watched, where
		there is no native watcher, or once this is disposed of.
	**/
	public function addDirectory(path:String, recursive:Bool = true):Bool
	{
		#if (lime_cffi && !macro)
		if (handle == null || path == null) return false;

		var id:Int = NativeCFFI.lime_file_watcher_add_directory(handle, path, recursive);

		if (id >= 0)
		{
			if (!__hasUpdate && Application.current != null)
			{
				Application.current.onUpdate.add(this_onUpdate);
				Application.current.__onDeliver.add(this_onDeliver);
				__hasUpdate = true;
			}

			__ids[path] = id;
			return true;
		}
		else
		{
			// throw error?
			// FileNotFound	= -1,
			// FileRepeated	= -2,
			// FileOutOfScope	= -3,
			// FileNotReadable	= -4,
			// FileRemote		= -5, /** Directory in remote file system ( create a generic FileWatcher instance to watch this directory ). */
		}
		#end

		return false;
	}

	/**
		Stops watching every folder, and lets go of the native watcher, whose
		thread has ended. Once disposed of, `addDirectory()` returns `false`.
	**/
	public function dispose():Void
	{
		#if (lime_cffi && !macro)
		if (handle == null) return;

		for (path in [for (path in __ids.keys()) path])
		{
			removeDirectory(path);
		}

		handle = null;
		#end
	}

	@:noCompletion private function combine(directory:String, file:String):String
	{
		var trailingSlash = (directory.substr(-1) == "/" || directory.substr(-1) == "\\");
		var startingSlash = (file.substr(0, 1) == "/" || file.substr(0, 1) == "\\");
		var path;

		if (trailingSlash && startingSlash)
		{
			path = directory + file.substr(1);
		}
		else if (!trailingSlash && !startingSlash)
		{
			path = directory + #if windows "\\" #else "/" #end + file;
		}
		else
		{
			path = directory + file;
		}

		return path;
	}

	/**
		Stops watching `path`. Once it watches no folder, the native watcher's
		thread ends.
	**/
	public function removeDirectory(path:String):Bool
	{
		#if (lime_cffi && !macro)
		if (handle != null && __ids.exists(path))
		{
			NativeCFFI.lime_file_watcher_remove_directory(handle, __ids[path]);
			__ids.remove(path);

			if (!__ids.keys().hasNext() && __hasUpdate)
			{
				// Nothing else keeps it from now
				Application.current.onUpdate.remove(this_onUpdate);
				Application.current.__onDeliver.remove(this_onDeliver);
				__hasUpdate = false;
			}

			return true;
		}
		#end

		return false;
	}

	@:noCompletion private function this_onChange(directory:String, file:String, action:Int, oldFile:String):Void
	{
		var path = combine(directory, file);

		switch (action)
		{
			case 1:
				onAdd.dispatch(path);

			case 2:
				onDelete.dispatch(path);

			case 3:
				onModify.dispatch(path);

			case 4:
				onMove.dispatch(combine(directory, oldFile), path);
		}
	}

	@:noCompletion private function this_onUpdate(_):Void
	{
		#if (lime_cffi && !macro)
		if (handle != null) NativeCFFI.lime_file_watcher_update(handle, __onChange);
		#end
	}

	// What the watcher saw is heard between frames as well, where they come at an idle rate
	@:noCompletion private function this_onDeliver():Void
	{
		this_onUpdate(0);
	}
}
#end
