import haxe.PosInfos;
import hxp.Haxelib;
import hxp.Path;
import hxp.System;
import lime.tools.Asset;
import lime.tools.HXProject;
import lime.tools.Platform;
import lime.tools.ProjectXMLParser;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;

/**
	A project folder in the system's temporary directory. Tests write project files and
	assets into it, then parse them the way `lime` does: from inside the folder, by name.

	Fixture XML is written in single-quoted strings, where `$$` is a literal `$`, so
	`$${meta.title}` reaches the parser as `${meta.title}`.
**/
class Fixture
{
	private static var nextID = 0;

	public var command:String;
	public var debug:Bool;

	/**
		The defines given on the command line, such as `-Dblue`.
	**/
	public var defines:Map<String, Dynamic>;

	public var directory(default, null):String;

	/**
		The environment the project sees, which is `Sys.environment()` for `lime`. It is empty unless a test adds to it.
	**/
	public var environment:Map<String, String>;

	public var includePaths:Array<String>;
	public var target:Platform;
	public var targetFlags:Map<String, String>;

	private var previousOverrides:Array<String>;

	public function new()
	{
		var temp = Sys.getEnv(Sys.systemName() == "Windows" ? "TEMP" : "TMPDIR");
		if (temp == null || temp == "") temp = "/tmp";

		directory = Path.combine(Path.standardize(temp), "lime-tools-test-" + Std.random(0x3FFFFFFF) + "-" + (nextID++));
		FileSystem.createDirectory(directory);

		command = "build";
		debug = false;
		defines = new Map();
		environment = new Map();
		includePaths = [];
		target = System.hostPlatform;
		targetFlags = new Map();

		previousOverrides = [for (name in Haxelib.pathOverrides.keys()) name];
	}

	/**
		Adds a haxelib that `<haxelib name="..." />` finds without running `haxelib`,
		with an `include.xml` and any other files it needs. Returns its folder.
	**/
	public function addHaxelib(name:String, includeXML:String, files:Map<String, String> = null):String
	{
		var path = Path.combine(directory, "haxelib/" + name);

		write("haxelib/" + name + "/haxelib.json", '{"name": "$name", "version": "1.0.0"}');
		write("haxelib/" + name + "/include.xml", includeXML);

		if (files != null)
		{
			for (file in files.keys())
			{
				write("haxelib/" + name + "/" + file, files.get(file));
			}
		}

		Haxelib.pathOverrides.set(name, path);
		return path;
	}

	public function dispose():Void
	{
		for (name in [for (key in Haxelib.pathOverrides.keys()) key])
		{
			if (previousOverrides.indexOf(name) == -1)
			{
				Haxelib.pathOverrides.remove(name);
			}
		}

		removeDirectory(directory);
	}

	/**
		Reads a project file the fixture already holds.
	**/
	public function load(file:String = "project.xml"):ProjectXMLParser
	{
		prepare();

		var cwd = Sys.getCwd();
		Sys.setCwd(directory);

		var project:ProjectXMLParser = null;

		try
		{
			project = new ProjectXMLParser(file, defines, includePaths);
		}
		catch (e:Dynamic)
		{
			Sys.setCwd(cwd);
			throw e;
		}

		Sys.setCwd(cwd);
		return project;
	}

	/**
		Writes a project file and reads it.
	**/
	public function parse(xml:String, file:String = "project.xml"):ProjectXMLParser
	{
		write(file, xml);
		return load(file);
	}

	/**
		Runs the command-line tools on the fixture's folder, as `lime <arguments>` would from inside it,
		and returns what they printed. The tools are this test program started again, as
		`LaunchArgumentsTest` starts it, since they read their own command line and exit on errors.
	**/
	public function runTools(arguments:Array<String>):String
	{
		var program = Path.combine(LimeRepo.path(), "tests/tools/bin/tools-tests.n");
		var previousConfig = Sys.getEnv("LIME_CONFIG");
		var cwd = Sys.getCwd();

		Sys.putEnv(LaunchArgumentsTest.RUN_TOOLS, "1");
		// A config of the fixture's own, which isn't there, rather than the user's
		Sys.putEnv("LIME_CONFIG", Path.combine(directory, "config.xml"));
		Sys.setCwd(LimeRepo.path());

		var output = "";

		try
		{
			var process = new sys.io.Process("neko", [program, "--haxelib-lime=" + LimeRepo.path(), "-nocolor"].concat(arguments).concat([directory]));
			output = process.stdout.readAll().toString() + process.stderr.readAll().toString();
			process.exitCode();
			process.close();
		}
		catch (e:Dynamic)
		{
			output = "the tools could not be started: " + e;
		}

		Sys.setCwd(cwd);
		Environment.restore("LIME_CONFIG", previousConfig);
		Environment.restore(LaunchArgumentsTest.RUN_TOOLS, null);

		return output;
	}

	/**
		Sets what `lime` sets before it reads a project, so a new `HXProject` matches it.
	**/
	public function prepare():Void
	{
		HXProject._command = command;
		HXProject._debug = debug;
		HXProject._environment = [for (name in environment.keys()) name => environment.get(name)];
		HXProject._projectFilePath = null;
		HXProject._target = target;
		HXProject._targetFlags = targetFlags;
		HXProject._templatePaths = [];
		HXProject._userDefines = null;
	}

	/**
		Writes a file under the fixture's folder, and returns its full path.
	**/
	public function write(path:String, content:String):String
	{
		var fullPath = Path.combine(directory, path);
		FileSystem.createDirectory(Path.directory(fullPath));
		File.saveContent(fullPath, content);
		return fullPath;
	}

	/**
		Whether the tools draw icons here, which takes Lime's native library: the tests are built with
		it, as test-native.hxml builds them. Whether it also loads is `nativeLibraryLoads()`.
	**/
	public static function drawsIcons():Bool
	{
		#if (lime_cffi && !macro)
		return true;
		#else
		return false;
		#end
	}

	private static var nativeLibraryLoaded:Null<Bool>;

	/**
		Whether lime.ndll loads, from NEKOPATH or the ndll folder of `haxelib path lime`. `CFFI.enabled`
		is true in any build with the native library, and with optional-cffi each call only fails once it
		is made, so one is made, as the tools make theirs when they draw.
	**/
	public static function nativeLibraryLoads():Bool
	{
		#if (lime_cffi && !macro)
		if (nativeLibraryLoaded == null)
		{
			try
			{
				// It gives 0 here, before SDL starts, and throws where lime.ndll isn't found
				@:privateAccess lime._internal.backend.native.NativeCFFI.lime_system_get_timer();
				nativeLibraryLoaded = true;
			}
			catch (e:Dynamic)
			{
				nativeLibraryLoaded = false;
			}
		}

		return nativeLibraryLoaded;
		#else
		return false;
		#end
	}

	/**
		Passes a test that draws icons, saying why, where they can't be drawn. Returns whether it was skipped.
		In a build with the native library, which is made to run these tests, a library that doesn't load
		fails the test instead, saying so, rather than leaving every icon missing for no clear reason.
	**/
	public static function skipWithoutIcons(?pos:PosInfos):Bool
	{
		if (drawsIcons())
		{
			if (nativeLibraryLoads()) return false;

			Assert.fail("The tests were built with Lime's native library, but lime.ndll didn't load: NEKOPATH must name its folder, and Neko's own, as test-native.hxml says", pos);
			return true;
		}

		// utest takes a warning as a failure, so the test passes, saying why
		haxe.Log.trace("Lime's native library isn't loaded, so no icon is drawn and this isn't tested here. test-native.hxml tests it", pos);
		Assert.pass();
		return true;
	}

	/**
		Whether a line of `changelogLines()` holds each of `words`. Some issues let a change be either
		undone or said in the changelog, and their tests take either.
	**/
	public static function changelogSays(words:Array<String>):Bool
	{
		for (line in changelogLines())
		{
			var all = true;
			for (word in words)
			{
				if (line.indexOf(word) == -1) all = false;
			}
			if (all) return true;
		}

		return false;
	}

	/**
		The lines of CHANGELOG.md's newest release, the one Lime is working towards, and of the releases that share its
		major and minor version, without their headings. What 8.4.0 changed still holds for a project on 8.4.1, whose
		own section only has what changed since.
	**/
	public static function changelogLines():Array<String>
	{
		var lines = StringTools.replace(File.getContent(Path.combine(LimeRepo.path(), "CHANGELOG.md")), "\r\n", "\n").split("\n");
		var version = ~/^([0-9]+\.[0-9]+)\./;
		var newest = [];
		var series:String = null;

		for (i in 0...lines.length)
		{
			// A release is a line underlined with dashes
			if (i + 1 < lines.length && ~/^-{3,}$/.match(lines[i + 1]))
			{
				var release = version.match(lines[i]) ? version.matched(1) : lines[i];
				if (series != null && release != series) break;
				series = release;
				continue;
			}

			if (series != null && !~/^-{3,}$/.match(lines[i])) newest.push(lines[i]);
		}

		return newest;
	}

	/**
		Writes a square PNG of one colour under the fixture's folder, as an icon to draw from. The colour is
		ARGB, half transparent unless given.
	**/
	public function writePNG(path:String, size:Int, argb:Int = 0x803366CC):String
	{
		var pixels = haxe.io.Bytes.alloc(size * size * 4);

		for (i in 0...size * size)
		{
			// build32BGRA takes each pixel as blue, green, red and alpha
			pixels.set(i * 4, argb & 0xFF);
			pixels.set(i * 4 + 1, (argb >> 8) & 0xFF);
			pixels.set(i * 4 + 2, (argb >> 16) & 0xFF);
			pixels.set(i * 4 + 3, (argb >>> 24) & 0xFF);
		}

		var file = new haxe.io.BytesOutput();
		new format.png.Writer(file).write(format.png.Tools.build32BGRA(size, size, pixels));

		var fullPath = Path.combine(directory, path);
		FileSystem.createDirectory(Path.directory(fullPath));
		File.saveBytes(fullPath, file.getBytes());
		return fullPath;
	}

	/**
		`Assert.same()`, saying what was found when they differ.
	**/
	public static function assertSame(expected:Dynamic, actual:Dynamic, ?pos:PosInfos):Bool
	{
		return Assert.same(expected, actual, true, "expected " + Std.string(expected) + " but it is " + Std.string(actual), null, pos);
	}

	public static function countAssets(project:HXProject, targetPath:String):Int
	{
		var count = 0;

		for (asset in project.assets)
		{
			if (asset.targetPath == targetPath) count++;
		}

		return count;
	}

	public static function findAsset(project:HXProject, targetPath:String):Asset
	{
		for (asset in project.assets)
		{
			if (asset.targetPath == targetPath) return asset;
		}

		return null;
	}

	public static function hasKey(pairs:Array<{key:String, value:Dynamic}>, key:String):Bool
	{
		for (pair in pairs)
		{
			if (pair.key == key) return true;
		}

		return false;
	}

	/**
		The target paths of a project's assets, sorted.
	**/
	public static function targetPaths(project:HXProject):Array<String>
	{
		var paths = [for (asset in project.assets) asset.targetPath];
		paths.sort(Reflect.compare);
		return paths;
	}

	public static function valueOf(pairs:Array<{key:String, value:Dynamic}>, key:String):Dynamic
	{
		for (pair in pairs)
		{
			if (pair.key == key) return pair.value;
		}

		return null;
	}

	private static function removeDirectory(path:String):Void
	{
		if (!FileSystem.exists(path)) return;

		for (file in FileSystem.readDirectory(path))
		{
			var child = path + "/" + file;

			if (FileSystem.isDirectory(child))
			{
				removeDirectory(child);
			}
			else
			{
				FileSystem.deleteFile(child);
			}
		}

		FileSystem.deleteDirectory(path);
	}
}
