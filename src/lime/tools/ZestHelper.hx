package lime.tools;

import haxe.Json;
import hxp.Haxelib;
import hxp.Log;
import hxp.MapTools;
import hxp.Path;
import hxp.System;
import sys.FileSystem;
import sys.io.File;

/**
	The `zest` target: a project's script, built against a Zest SDK and run on
	a prebuilt Zest host, which holds hxcpp's cppia interpreter, Lime and, for
	an OpenFL project, OpenFL.

	The host, its SDK and the `zest` command come from the `zest` library, or
	for an OpenFL project from `zest-openfl`, since a host holds one version of
	OpenFL and is released with it. Each library has a `zest` command of its
	own, so a command and a host are always of one release. Both are laid out
	as `bin/<Platform>/zest`, `zest.exe` on Windows, and, for each profile and
	platform, `hosts/<profile>/<Platform>/sdk` with the hosts in `bin` beside
	it. A platform's folder is named as Lime names its native
	folders: `Windows64`, `Linux64`, `LinuxArm64`, `Mac64` and `MacArm64`. The
	library says which platforms there are hosts for, not the tools, so one
	it gains later needs no change here.
**/
class ZestHelper
{
	/**
		The defines the `zest` command sets for a script compile itself, which a
		project cannot give.
	**/
	private static var COMMAND_DEFINES = ["debug", "dll_import"];

	/**
		The window's attributes the descriptor takes from the project, in its
		order.
	**/
	private static var WINDOW_FIELDS = ["width", "height", "fps", "background", "resizable", "borderless", "fullscreen", "vsync", "title"];

	/**
		Builds the project's script against the SDK of its profile, writes its
		descriptor and packs both, with the project's assets, into a `.zest` file
		in `targetDirectory/bin`, for the machine's own platform alone, as
		`lime test zest` asks.

		With `everyPlatform`, as `lime build zest` asks, it does so for every
		platform the `zest` library has an SDK for in the profile: one file,
		`<file>.zest`, when every platform's script is the same bytes and the
		project gives each the same assets and window, and otherwise one file
		for each platform, `<file>.zest` for the machine's own and
		`<file>-<Platform>.zest` for each other, saying which. `zest package`
		then makes a folder of the machine's own platform's file, with the
		project's icon, in `targetDirectory/bin`.
	**/
	public static function build(project:HXProject, targetDirectory:String, icons:Array<Icon>, everyPlatform:Bool):String
	{
		warnExperimental(targetDirectory);

		var zest = new ZestLayout(project);
		zest.warnOtherVersions();
		var objDirectory = Path.combine(targetDirectory, "obj");
		var binDirectory = Path.combine(targetDirectory, "bin");
		System.mkdir(objDirectory);
		System.mkdir(binDirectory);

		var script = compile(project, zest, zest.own, project.app.main, Path.combine(objDirectory, "script.cppia"));
		var descriptor = writeDescriptor(descriptorOf(project, zest, project.app.main, windowOf(project)), Path.combine(objDirectory, "app.json"));
		var file = Path.combine(binDirectory, project.app.file + ".zest");
		var others = everyPlatform ? zest.others() : [];

		for (other in others)
		{
			var stale = platformFile(project, binDirectory, other);
			if (FileSystem.exists(stale)) FileSystem.deleteFile(stale);
		}

		if (others.length == 0)
		{
			pack(project, zest, [zest.own], descriptor, script, file);
		}
		else
		{
			buildEveryPlatform(project, zest, others, objDirectory, binDirectory, script, descriptor, file);
		}

		if (everyPlatform)
		{
			packageFile(project, zest, file, binDirectory, icons);
		}

		return file;
	}

	/**
		The script of each other platform, compiled with the names and class
		paths Lime's tools read from the project for that platform, set beside
		the machine's own; then one file for every platform, or one for each.
	**/
	private static function buildEveryPlatform(project:HXProject, zest:ZestLayout, others:Array<ZestSdk>, objDirectory:String, binDirectory:String,
			script:String, descriptor:String, file:String):Void
	{
		var ownRead = readFor(project, zest.own.platform);
		var builds = [];
		var scriptsDiffer = [];
		var assetsDiffer = [];
		var windowDiffers = [];

		for (other in others)
		{
			var read = readFor(project, other.platform);
			var main = read.app.main == ownRead.app.main ? project.app.main : read.app.main;
			var folder = Path.combine(objDirectory, other.name);
			var otherScript = compile(read, zest, other, main, Path.combine(folder, "script.cppia"));
			var window = windowFor(windowOf(project), windowOf(ownRead), windowOf(read));

			if (!sameScripts(otherScript, script)) scriptsDiffer.push(other.name);
			if (assetsOf(read).join("\n") != assetsOf(ownRead).join("\n")) assetsDiffer.push(other.name);
			if (Json.stringify(window) != Json.stringify(windowOf(project))) windowDiffers.push(other.name);

			builds.push({sdk: other, script: otherScript, descriptor: Path.combine(folder, "app.json"), window: window, main: main});
		}

		var names = [zest.own.name].concat([for (other in others) other.name]);

		if (scriptsDiffer.length == 0 && assetsDiffer.length == 0 && windowDiffers.length == 0)
		{
			Log.info("The zest target makes one file for " + listed(names) + ", since their scripts are the same bytes and the project gives each the same assets and window: " + file);
			pack(project, zest, [zest.own].concat(others), descriptor, script, file);
			return;
		}

		var reasons = [];
		if (scriptsDiffer.length > 0) reasons.push("the script for " + listed(scriptsDiffer) + " differs from " + zest.own.name + "'s");
		if (assetsDiffer.length > 0) reasons.push("the project gives other assets for " + listed(assetsDiffer) + " than for " + zest.own.name);
		if (windowDiffers.length > 0) reasons.push("the project gives another window for " + listed(windowDiffers) + " than for " + zest.own.name);

		var files = [file + " for " + zest.own.name];
		for (build in builds)
		{
			files.push(platformFile(project, binDirectory, build.sdk) + " for " + build.sdk.name);
		}

		Log.info("The zest target makes one file for each platform, since " + listed(reasons) + ": " + listed(files));
		pack(project, zest, [zest.own], descriptor, script, file);

		for (build in builds)
		{
			writeDescriptor(descriptorOf(project, zest, build.main, build.window), build.descriptor);
			pack(project, zest, [build.sdk], build.descriptor, build.script, platformFile(project, binDirectory, build.sdk));
		}
	}

	/**
		Runs the `.zest` file on the release host, or on the debug host for a
		debug build. Arguments go to the application, after two `--`: the
		first is `zest run`'s, which hands what follows it to the host, and
		the second the host's, which hands what follows it to the
		application and reads none of it.
	**/
	public static function run(project:HXProject, targetDirectory:String, arguments:Array<String>):Void
	{
		var zest = new ZestLayout(project);
		var file = Path.combine(Path.combine(targetDirectory, "bin"), project.app.file + ".zest");
		var args = ["run", "--sdk", zest.own.folder];

		if (!project.debug)
		{
			args.push("--release");
		}

		args.push(file);

		if (arguments != null && arguments.length > 0)
		{
			args.push("--");
			args.push("--");
			args = args.concat(arguments);
		}

		System.runCommand("", zest.command, args);
	}

	/**
		The project read again as Lime's tools read it for `platform`, with
		the names the command line gave, so its `if` and `unless` are judged
		by that platform's names.
	**/
	private static function readFor(project:HXProject, platform:Platform):HXProject
	{
		var file = projectFile(project);
		var target = HXProject._target;
		var environment = HXProject._environment;
		var workingDirectory = Sys.getCwd();
		HXProject._target = platform;
		HXProject._environment = environmentBeforeRead(environment);

		try
		{
			Sys.setCwd(Path.directory(file));
			var read:HXProject = new ProjectXMLParser(Path.withoutDirectory(file), HXProject._userDefines);
			HXProject._target = target;
			HXProject._environment = environment;
			Sys.setCwd(workingDirectory);

			if (project.haxedefs.exists("tools")) read.haxedefs.set("tools", project.haxedefs.get("tools"));
			if (HXProject._userDefines != null) MapTools.copyKeysDynamic(HXProject._userDefines, read.haxedefs);
			return read;
		}
		catch (e:Dynamic)
		{
			HXProject._target = target;
			HXProject._environment = environment;
			Sys.setCwd(workingDirectory);
			throw e;
		}
	}

	/**
		The environment the tools read a project with, as it was before the
		first read: the process's own, with the Haxe version the tools add to
		it. A read's `<set>` and `<define>` go into the tools' environment, so
		a second read in it would find the first's names, Lime's among them,
		and leave out what they guard.
	**/
	private static function environmentBeforeRead(environment:Map<String, String>):Map<String, String>
	{
		var before = Sys.environment();

		for (name in environment.keys())
		{
			if (name == "haxe" || name == "haxe_ver" || ~/^haxe[0-9]+$/.match(name) || (name == "HAXE_STD_PATH" && !before.exists(name)))
			{
				before.set(name, environment.get(name));
			}
		}

		return before;
	}

	/**
		`zest build` of the project's script against one SDK.
	**/
	private static function compile(project:HXProject, zest:ZestLayout, sdk:ZestSdk, main:String, script:String):String
	{
		System.mkdir(Path.directory(script));
		var args = ["build", "--sdk", sdk.folder, "--main", main, "--out", script];

		var libraries = librariesOf(project, sdk);
		warnOfWhatIsLeftOut(project, sdk, libraries);

		for (classPath in classPaths(project, libraries))
		{
			args.push("--cp");
			args.push(classPath);
		}

		for (define in defines(project, sdk, libraries))
		{
			args.push("-D");
			args.push(define);
		}

		if (project.debug)
		{
			args.push("--debug");
		}

		runZest(zest, args);
		return script;
	}

	/**
		`zest pack` of a script with the stamps of `sdks`, and the project's
		assets, which the command reads from the project file itself, for each
		SDK's platform, and packs only when every read gives the same.
	**/
	private static function pack(project:HXProject, zest:ZestLayout, sdks:Array<ZestSdk>, descriptor:String, script:String, file:String):Void
	{
		var args = ["pack"];

		for (sdk in sdks)
		{
			args.push("--sdk");
			args.push(sdk.folder);
		}

		runZest(zest, args.concat(["--descriptor", descriptor, "--script", script, "--out", file, "--project", projectFile(project)]));
	}

	/**
		The file of another platform's own, when each platform has one.
	**/
	private static function platformFile(project:HXProject, binDirectory:String, sdk:ZestSdk):String
	{
		return Path.combine(binDirectory, project.app.file + "-" + sdk.name + ".zest");
	}

	/**
		The libraries the script is compiled with: those the project names and
		those they depend on, as `haxelib path` lists them, but for the ones
		the host holds. Those are the host's, and the SDK declares them.
	**/
	private static function librariesOf(project:HXProject, sdk:ZestSdk):Array<ScriptLibrary>
	{
		var libraries = [];
		var names = [];

		for (haxelib in project.haxelibs)
		{
			if (sdk.holds(haxelib.name)) continue;

			for (library in haxelibPath(project, haxelib))
			{
				if (sdk.holds(library.name) || names.indexOf(library.name) > -1) continue;
				names.push(library.name);
				libraries.push(library);
			}
		}

		return libraries;
	}

	/**
		A library and its dependencies, from what `haxelib path` prints for
		each: the lines of its `extraParams.hxml`, its class path, and last a
		define of its version.
	**/
	private static function haxelibPath(project:HXProject, haxelib:Haxelib):Array<ScriptLibrary>
	{
		// Stops, saying so, when the library or one it depends on is not installed
		Haxelib.getPath(haxelib, true);

		var name = haxelib.version == null || haxelib.version == "" ? haxelib.name : haxelib.name + ":" + haxelib.version;
		var lines:Array<String>;

		if (Haxelib.pathOverrides.exists(name))
		{
			lines = @:privateAccess project.__overriddenHaxelibPathArgs(name, new Map());
		}
		else
		{
			var verbose = Log.verbose;
			var dryRun = System.dryRun;
			Log.verbose = Haxelib.debug;
			System.dryRun = false;
			var output = Haxelib.runProcess("", ["path", name], true, true, true);
			System.dryRun = dryRun;
			Log.verbose = verbose;
			lines = output == null ? [] : output.split("\n");
		}

		var libraries = [];
		var arguments = [];
		var classPath:String = null;

		for (line in lines)
		{
			line = StringTools.trim(line);
			if (line == "" || StringTools.startsWith(line, "#")) continue;

			if (classPath != null && StringTools.startsWith(line, "-D "))
			{
				var version = line.substr(3);
				var library = version.indexOf("=") < 0 ? version : version.substr(0, version.indexOf("="));
				libraries.push({name: library, classPath: classPath, arguments: arguments.concat([line])});
				arguments = [];
				classPath = null;
			}
			else if (StringTools.startsWith(line, "-"))
			{
				arguments.push(line);
			}
			else
			{
				classPath = Path.tryFullPath(line);
			}
		}

		return libraries;
	}

	/**
		`zest build` takes class paths and names, so a compiler argument of any
		other kind has no way into a script, and neither has a native library,
		as a host loads its own alone. A build that needs one fails later and
		elsewhere, so each is named here.
	**/
	private static function warnOfWhatIsLeftOut(project:HXProject, sdk:ZestSdk, libraries:Array<ScriptLibrary>):Void
	{
		var left = [for (flag in project.haxeflags) if (nameOf(flag) == null && !sdk.givesFlag(flag)) flag];

		for (library in libraries)
		{
			for (argument in library.arguments)
			{
				if (nameOf(argument) == null && !StringTools.startsWith(argument, "-L ")) left.push(argument + " of " + library.name);
			}
		}

		for (ndll in project.ndlls)
		{
			if (ndll.haxelib != null && !sdk.holds(ndll.haxelib.name)) left.push("the native library " + ndll.name + " of " + ndll.haxelib.name);
		}

		if (left.length > 0)
		{
			Log.warn("The zest target compiles a script for a host that is already built, which takes class paths and defines alone, so the build leaves out "
				+ listed(left));
		}
	}

	/**
		The name a compiler argument defines, with its value when it has one,
		or `null` for an argument that is no define.
	**/
	private static function nameOf(argument:String):String
	{
		var define = ~/^(-D|--define)\s+(\S.*)$/;
		return define.match(argument) ? StringTools.trim(define.matched(2)) : null;
	}

	/**
		The class paths of the script's compile: the project's sources, and
		those of its libraries.
	**/
	private static function classPaths(project:HXProject, libraries:Array<ScriptLibrary>):Array<String>
	{
		var paths = [];

		for (source in project.sources)
		{
			var full = Path.tryFullPath(source);
			if (paths.indexOf(full) < 0) paths.push(full);
		}

		for (library in libraries)
		{
			if (paths.indexOf(library.classPath) < 0) paths.push(library.classPath);
		}

		return paths;
	}

	/**
		The defines of the project and its libraries that a script compile may
		be given: not those of the host's compile, which the SDK's
		`script.hxml` gives or withholds, and not the `zest` command's own.
	**/
	private static function defines(project:HXProject, sdk:ZestSdk, libraries:Array<ScriptLibrary>):Array<String>
	{
		var given = sdk.hostNames();
		var result = [];
		var all = new Map<String, Dynamic>();
		var arguments = project.haxeflags;

		for (library in libraries)
		{
			arguments = arguments.concat(library.arguments);
		}

		for (argument in arguments)
		{
			var define = nameOf(argument);
			if (define == null) continue;
			var equals = define.indexOf("=");
			all.set(equals < 0 ? define : define.substr(0, equals), equals < 0 ? "" : define.substr(equals + 1));
		}

		MapTools.copyKeysDynamic(project.haxedefs, all);

		for (name in all.keys())
		{
			var normal = StringTools.replace(name, "-", "_");
			if (given.indexOf(normal) > -1 || COMMAND_DEFINES.indexOf(normal) > -1) continue;
			if (!~/^[A-Za-z_][A-Za-z0-9_.-]*$/.match(name)) continue;

			var value:Dynamic = all.get(name);
			result.push(value == null || value == "" || value == 1 ? name : name + "=" + Std.string(value));
		}

		result.sort(Reflect.compare);
		return result;
	}

	/**
		The descriptor, from the project's `<meta>`, `<app>` and the window
		given.
	**/
	private static function descriptorOf(project:HXProject, zest:ZestLayout, main:String, window:Dynamic):Dynamic
	{
		var id = project.meta.packageName;

		if (!isApplicationId(id))
		{
			Log.error("The zest target takes the application's id from <meta package>, which is two or more words joined by '.', each a letter followed by letters, digits or '_', at most 255 characters, the first word not the name of a Windows device (con, prn, aux, nul, com1 to com9, lpt1 to lpt9), and \""
				+ id + "\" is not");
		}

		var descriptor:Dynamic = {
			id: id,
			name: project.meta.title,
			version: project.meta.version,
			entry: {type: zest.entryType, main: main}
		};

		if (Reflect.fields(window).length > 0)
		{
			descriptor.window = window;
		}

		return descriptor;
	}

	private static function writeDescriptor(descriptor:Dynamic, path:String):String
	{
		System.mkdir(Path.directory(path));
		File.saveContent(path, Json.stringify(descriptor, null, "\t"));
		return path;
	}

	/**
		The window's attributes the descriptor takes from a project, those it
		gives and no others.
	**/
	private static function windowOf(project:HXProject):Dynamic
	{
		var window = project.window;
		var attributes:Dynamic = {};

		if (window != null)
		{
			if (window.width != null && window.width > 0) attributes.width = window.width;
			if (window.height != null && window.height > 0) attributes.height = window.height;
			if (window.fps != null && window.fps > 0) attributes.fps = window.fps;
			if (window.background != null) attributes.background = "#" + StringTools.hex(window.background & 0xFFFFFF, 6);
			if (window.resizable != null) attributes.resizable = window.resizable;
			if (window.borderless != null) attributes.borderless = window.borderless;
			if (window.fullscreen != null) attributes.fullscreen = window.fullscreen;
			if (window.vsync != null) attributes.vsync = window.vsync;
			if (window.title != null && window.title != "") attributes.title = window.title;
		}

		return attributes;
	}

	/**
		Another platform's window: where the project gives that platform what
		it gives the machine's own, the machine's own build's value, and where
		it gives another, that one, or none.
	**/
	private static function windowFor(own:Dynamic, ownRead:Dynamic, read:Dynamic):Dynamic
	{
		var window:Dynamic = {};

		for (field in WINDOW_FIELDS)
		{
			var given = Reflect.field(read, field);
			var value = Json.stringify(given) == Json.stringify(Reflect.field(ownRead, field)) ? Reflect.field(own, field) : given;
			if (value != null) Reflect.setField(window, field, value);
		}

		return window;
	}

	/**
		The assets a project read gives, each as one line, in its order. A
		template is a file of a build and not an asset, and `zest pack` leaves
		it out, so this does too.
	**/
	private static function assetsOf(project:HXProject):Array<String>
	{
		return [
			for (asset in project.assets)
				if (asset.type != AssetType.TEMPLATE)
					[asset.id, Std.string(asset.type), Path.tryFullPath(asset.sourcePath), asset.library, Std.string(asset.embed)].join("\t")
		];
	}

	/**
		Whether two scripts are the same bytes. A dry run compiles neither, and
		goes on as for a project whose scripts are.
	**/
	private static function sameScripts(a:String, b:String):Bool
	{
		return System.dryRun || File.getBytes(a).compare(File.getBytes(b)) == 0;
	}

	/**
		Items as a person reads a list: `a`, `a and b`, `a, b and c`.
	**/
	private static function listed(items:Array<String>):String
	{
		if (items.length <= 1) return items.join("");
		return items.slice(0, items.length - 1).join(", ") + " and " + items[items.length - 1];
	}

	/**
		The descriptor's rule for an application's id.
	**/
	private static function isApplicationId(id:String):Bool
	{
		if (id == null || id.length > 255 || !~/^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$/.match(id))
		{
			return false;
		}

		// The id names the application's storage folder, and Windows opens a device in place of a folder so named
		return !~/^(con|prn|aux|nul|com[1-9]|lpt[1-9])$/i.match(id.substr(0, id.indexOf(".")));
	}

	private static function packageFile(project:HXProject, zest:ZestLayout, file:String, binDirectory:String, icons:Array<Icon>):Void
	{
		var folder = Path.combine(binDirectory, project.app.file);

		if (FileSystem.exists(folder))
		{
			System.removeDirectory(folder);
		}

		var args = ["package", file, "--sdk", zest.own.folder, "--out", folder, "--program", project.app.file];
		var iconPath = Path.combine(Path.combine(Path.directory(binDirectory), "obj"), zest.own.platform == Platform.MAC ? "icon.icns" : "icon.ico");

		// A program for Linux holds no icon
		var hasIcon = switch (zest.own.platform)
		{
			case WINDOWS: IconHelper.createWindowsIcon(icons, iconPath);
			case MAC: IconHelper.createMacIcon(icons, iconPath);
			default: false;
		}

		if (hasIcon)
		{
			args.push("--icon");
			args.push(iconPath);
		}

		if (project.meta.company != null && project.meta.company != "")
		{
			args.push("--company");
			args.push(project.meta.company);
		}

		runZest(zest, args);
	}

	/**
		Stops a build of an HXP project, whose assets `zest pack` can't read,
		since it reads them from the project file as XML. The tools ask this
		before they read the project, which would compile and run its script.
	**/
	public static function refuseHxp(file:String):Void
	{
		if (Path.extension(file).toLowerCase() == "hxp")
		{
			Log.error("The zest target takes a project.xml in this release of Lime, and " + Path.withoutDirectory(file) + " is an HXP project");
		}
	}

	private static function projectFile(project:HXProject):String
	{
		var path = project.projectFilePath;

		if (path == null || !FileSystem.exists(path))
		{
			Log.error("The zest target reads the project's assets from its project file, and this project has none on disk");
		}

		return Path.tryFullPath(path);
	}

	private static function runZest(zest:ZestLayout, args:Array<String>):Void
	{
		// Run safely and ignoring errors, a command that fails gives 0: unsafely, its failure is thrown
		var failed = try System.runCommand("", zest.command, args, false) != 0 catch (e:Dynamic) true;

		if (failed)
		{
			Log.error("zest " + args[0] + " failed, and the zest target stops");
		}
	}

	private static function warnExperimental(targetDirectory:String):Void
	{
		var mark = Path.combine(targetDirectory, ".experimental-noted");

		if (!FileSystem.exists(mark))
		{
			Log.warn("The zest target is experimental in Lime 8.4");
			System.mkdir(targetDirectory);
			File.saveContent(mark, "");
		}
	}
}

/**
	A library compiled into a script, with its version and its
	`extraParams.hxml` as compiler arguments.
**/
private typedef ScriptLibrary =
{
	var name:String;
	var classPath:String;
	var arguments:Array<String>;
}

/**
	Where the library of the profile a project runs on holds the command, and
	the profile's SDKs and hosts.
**/
private class ZestLayout
{
	public var command(default, null):String;
	public var entryType(default, null):String;
	public var profile(default, null):String;

	/**
		The SDK of the machine's own platform, whose host runs the project.
	**/
	public var own(default, null):ZestSdk;

	private var library:String;
	private var root:String;

	public function new(project:HXProject)
	{
		var name = platformName();

		profile = "lime";
		for (haxelib in project.haxelibs)
		{
			if (haxelib.name == "openfl") profile = "openfl";
		}
		entryType = profile;

		library = profile == "lime" ? "zest" : "zest-" + profile;
		root = Haxelib.getPath(new Haxelib(library));

		if (root == null || root == "" || !FileSystem.exists(root))
		{
			Log.error("The zest target needs the " + library + " library for " + (profile == "openfl" ? "an OpenFL" : "a Lime")
				+ " project: run \"haxelib install " + library + "\"");
		}

		command = Path.combine(root, "bin/" + name + "/zest" + (System.hostPlatform == WINDOWS ? ".exe" : ""));
		var sdk = Path.combine(root, "hosts/" + profile + "/" + name + "/sdk");

		if (!FileSystem.exists(command) || !FileSystem.exists(sdk))
		{
			// Lime's own name for this folder doesn't say which Linux it is for
			Log.error("The " + library + " library at " + root + " has no " + profile + " host for " + (name == "Linux" ? "32-bit Linux" : name));
		}

		if (System.hostPlatform != WINDOWS && (FileSystem.stat(command).mode & 0x49) == 0)
		{
			// haxelib writes every file of a library as one that can't be run
			System.runCommand("", "chmod", ["755", command], true, true);
		}

		own = new ZestSdk(name, platformOf(name), sdk);
	}

	/**
		A host holds its own Lime and OpenFL, so a project may run on another
		version here than on every other target, which takes the one haxelib
		has set.
	**/
	public function warnOtherVersions():Void
	{
		for (library in [{name: "lime", title: "Lime"}, {name: "openfl", title: "OpenFL"}])
		{
			var held = own.versions.get(library.name);
			if (held == null) continue;

			var installed = Haxelib.getVersion(new Haxelib(library.name));

			if (installed != null && Std.string(installed) != held)
			{
				Log.warn("The project runs on " + library.title + " " + held + " here, which the zest host holds, and not on the installed "
					+ library.title + " " + installed);
			}
		}
	}

	/**
		The name of this machine's own platform folder.
	**/
	private static function platformName():String
	{
		return switch (System.hostPlatform)
		{
			// Windows on ARM runs the x64 hosts
			case WINDOWS: "Windows64";
			case MAC: System.hostArchitecture == ARM64 ? "MacArm64" : "Mac64";
			default:
				switch (System.hostArchitecture)
				{
					case ARM64: "LinuxArm64";
					case X64: "Linux64";
					case X86: "Linux";
					default: "LinuxArm";
				}
		}
	}

	/**
		The platform Lime's tools read a project for, from a platform folder's
		name, or `null` for a name that says none.
	**/
	private static function platformOf(name:String):Platform
	{
		return if (StringTools.startsWith(name, "Windows")) Platform.WINDOWS
			else if (StringTools.startsWith(name, "Linux")) Platform.LINUX
			else if (StringTools.startsWith(name, "Mac")) Platform.MAC
			else null;
	}

	/**
		The SDKs of the profile for the platforms other than the machine's
		own, by their folders' names in order. A folder whose name names no
		platform Lime's tools read a project for stops the build, so no
		platform the library has an SDK for is left out.
	**/
	public function others():Array<ZestSdk>
	{
		var folder = Path.combine(root, "hosts/" + profile);
		var names = FileSystem.readDirectory(folder);
		names.sort(Reflect.compare);
		var result = [];

		for (name in names)
		{
			var sdk = Path.combine(Path.combine(folder, name), "sdk");
			if (name == own.name || !FileSystem.exists(sdk) || !FileSystem.isDirectory(sdk)) continue;

			var platform = platformOf(name);

			if (platform == null)
			{
				Log.error("The " + library + " library at " + root + " has an SDK of the " + profile + " profile for " + name + ", a platform the zest target does not know");
			}

			result.push(new ZestSdk(name, platform, sdk));
		}

		return result;
	}
}

/**
	One platform's SDK in a profile's library: its folder, the platform Lime's
	tools read a project for, and what its host holds.
**/
private class ZestSdk
{
	public var name(default, null):String;
	public var platform(default, null):Platform;
	public var folder(default, null):String;

	/** The version of each library the host holds, by the library's name. **/
	public var versions(default, null):Map<String, String>;

	private var held:Array<String>;
	private var compiledWith:Array<String>;
	private var includes:String;

	public function new(name:String, platform:Platform, folder:String)
	{
		this.name = name;
		this.platform = platform;
		this.folder = folder;

		held = ["hxcpp"];
		versions = new Map();
		compiledWith = [];
		var profileFile = Path.combine(folder, "profile.json");

		if (FileSystem.exists(profileFile))
		{
			var info:Dynamic = Json.parse(File.getContent(profileFile));
			var libraries:Array<Dynamic> = info.libraries;
			if (libraries != null)
			{
				for (library in libraries)
				{
					held.push(library.name);
					versions.set(library.name, library.version);
				}
			}

			// Every name the host's compile had, those script.hxml withholds from a script compile among them
			if (info.defines != null)
			{
				for (define in Reflect.fields(info.defines))
				{
					compiledWith.push(StringTools.replace(define, "-", "_"));
				}
			}
		}
	}

	public function holds(name:String):Bool
	{
		return held.indexOf(name) > -1;
	}

	/**
		Whether a compiler argument of the project's comes from the
		`include.xml` of a library the host holds, whose compile had it.
	**/
	public function givesFlag(flag:String):Bool
	{
		if (includes == null)
		{
			includes = "";

			for (name in held)
			{
				var path = Haxelib.getPath(new Haxelib(name));
				var include = path == null || path == "" ? "" : Path.combine(path, "include.xml");
				if (include != "" && FileSystem.exists(include)) includes += File.getContent(include);
			}
		}

		var value = flag.indexOf(" ") < 0 ? flag : flag.substr(flag.indexOf(" ") + 1);
		return includes.indexOf("\"" + value + "\"") > -1;
	}

	/**
		The names of the host's compile: those the SDK's `script.hxml` gives a
		script compile, and those `profile.json` says the compile had, which
		take in the ones a script compile is not given, such as the
		architecture's and the deployment target's.
	**/
	public function hostNames():Array<String>
	{
		var names = compiledWith.copy();
		var hxml = Path.combine(folder, "script.hxml");

		if (FileSystem.exists(hxml))
		{
			for (line in File.getContent(hxml).split("\n"))
			{
				line = StringTools.trim(line);
				if (StringTools.startsWith(line, "-D "))
				{
					var define = StringTools.trim(line.substr(3));
					var eq = define.indexOf("=");
					names.push(StringTools.replace(eq < 0 ? define : define.substr(0, eq), "-", "_"));
				}
			}
		}

		return names;
	}
}
