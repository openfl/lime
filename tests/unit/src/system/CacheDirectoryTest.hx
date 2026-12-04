package system;

#if (sys && lime_cffi && !macro)
import haxe.io.Path;
import lime._internal.backend.native.NativeCFFI;
import lime.system.CFFI;
import sys.FileSystem;
import sys.io.File;
#end
import haxe.Timer;
import lime.system.System;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`System.cacheDirectory` is a folder of the application's own, made if it is missing, beside other
	applications' caches. It is in folders of the company and file names, as `applicationStorageDirectory` is,
	except on Android, which gives each application a cache directory of its own already. HTML5 has none.
**/
@:access(lime._internal.backend.native.NativeCFFI)
class CacheDirectoryTest extends Test
{
	#if (sys && lime_cffi && !macro)
	// SystemDirectory's CACHE, as System passes it
	private static inline var CACHE = 6;
	#end

	public function new()
	{
		super();
	}

	#if (sys && lime_cffi && !macro)
	// The application's names are set just after it is made, and the tests start in its constructor, so these
	// read the directory a moment later
	@:timeout(5000)
	public function testTheCacheDirectoryIsAFolderTheApplicationCanWriteTo(async:Async):Void
	{
		Timer.delay(function()
		{
			checkWritable(System.cacheDirectory);
			async.done();
		}, 1);
	}

	private static function checkWritable(path:String):Void
	{
		Assert.notNull(path, "there is no cache directory");
		if (path == null) return;

		var separator = #if windows "\\" #else "/" #end;
		Assert.isTrue(StringTools.endsWith(path, separator), path + " does not end with " + separator);
		Assert.isTrue(FileSystem.exists(path) && FileSystem.isDirectory(path), path + " is not a folder");

		var file = Path.join([path, "lime-cache-test-" + Std.random(0x3FFFFFFF)]);
		File.saveContent(file, "cached");
		Assert.equals("cached", File.getContent(file));
		FileSystem.deleteFile(file);
	}

	#if !android
	@:timeout(5000)
	public function testTheCacheDirectoryIsNamedAfterTheApplicationBesideOtherCaches(async:Async):Void
	{
		Timer.delay(function()
		{
			checkNamed(System.cacheDirectory);
			async.done();
		}, 1);
	}

	private static function checkNamed(path:String):Void
	{
		Assert.notNull(path, "there is no cache directory");
		if (path == null) return;

		// The test application's company and file names, from its project
		var parts = Path.removeTrailingSlashes(Path.normalize(path)).split("/");
		Assert.equals("TestMain", parts[parts.length - 1], path + " is not in a folder of the file name");
		Assert.equals("OpenFL", parts[parts.length - 2], path + " is not in a folder of the company name");
		Assert.notEquals(Path.normalize(System.applicationStorageDirectory), Path.normalize(path), "the cache is the storage directory");

		#if windows
		var base = Sys.getEnv("LOCALAPPDATA");
		#elseif mac
		var base = Sys.getEnv("HOME") + "/Library/Caches";
		#elseif linux
		var cacheHome = Sys.getEnv("XDG_CACHE_HOME");
		var base = cacheHome != null && StringTools.startsWith(cacheHome, "/") ? cacheHome : Sys.getEnv("HOME") + "/.cache";
		#else
		var base = null;
		#end

		if (base != null)
		{
			var expected = Path.addTrailingSlash(Path.normalize(base)) + "OpenFL/TestMain";
			Assert.equals(expected.toLowerCase(), parts.join("/").toLowerCase());
		}
	}
	#end

	#if (linux && !android)
	// Linux keeps caches in $XDG_CACHE_HOME, or ~/.cache when that is unset or not an absolute path. System keeps the
	// path it read first, so these ask the native getter it reads from.
	public function testLinuxCachesFollowXDGCacheHome():Void
	{
		var temp = Sys.getEnv("TMPDIR");
		if (temp == null || temp == "") temp = "/tmp";
		var cacheHome = Path.join([temp, "lime-test-cache-" + Std.random(0x3FFFFFFF)]);

		var path = readCacheDirectory(cacheHome, "Lime Company", "Lime App");

		Assert.equals(cacheHome + "/Lime Company/Lime App", path);
		Assert.isTrue(path != null && FileSystem.isDirectory(path), "the cache directory was not made");

		if (FileSystem.exists(cacheHome))
		{
			FileSystem.deleteDirectory(cacheHome + "/Lime Company/Lime App");
			FileSystem.deleteDirectory(cacheHome + "/Lime Company");
			FileSystem.deleteDirectory(cacheHome);
		}
	}

	public function testLinuxCachesIgnoreARelativeXDGCacheHome():Void
	{
		var path = readCacheDirectory("relative/cache", "OpenFL", "TestMain");
		Assert.equals(Sys.getEnv("HOME") + "/.cache/OpenFL/TestMain", path);
	}

	private static function readCacheDirectory(cacheHome:String, company:String, file:String):String
	{
		var previous = Sys.getEnv("XDG_CACHE_HOME");
		Sys.putEnv("XDG_CACHE_HOME", cacheHome);
		var path = CFFI.stringValue(NativeCFFI.lime_system_get_directory(CACHE, company, file));
		// Neko can't unset a variable, and an empty XDG_CACHE_HOME is taken as unset
		Sys.putEnv("XDG_CACHE_HOME", previous != null ? previous : "");
		return path;
	}
	#end
	#end

	#if (js && html5)
	public function testTheWebHasNoCacheDirectory():Void
	{
		Assert.isNull(System.cacheDirectory);
	}
	#end
}
