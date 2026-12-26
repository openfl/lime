import hxp.Haxelib;
import hxp.Log;
import hxp.Path;
import hxp.System;
import lime.tools.HXProject;
import lime.tools.PlatformTarget;
import lime.utils.AssetManifest;
import sys.FileSystem;
import sys.io.File;

/**
	Runs a target's update step on a `Fixture` project, as `lime update <target>` does once it
	has read the project file, and reads the files that it wrote. Commands the tools would
	run are skipped, as `-dryrun` skips them, so no SDK is needed.
**/
class PlatformFixture
{
	/**
		The version the Android target reads from the fixture's NDK.
	**/
	public static inline var ANDROID_NDK_VERSION = "27.2.12479018";

	public var fixture(default, null):Fixture;

	/**
		Whether hxp's Log is muted while a step runs. hxp only keeps the warnings it prints, so a
		test that reads them with `warned()` sets this to false.
	**/
	public var mute:Bool = true;

	public var platform(default, null):PlatformTarget;

	/**
		The project the platform works on: the parsed one over the target's defaults.
	**/
	public var project(get, never):HXProject;

	public function new(fixture:Fixture)
	{
		this.fixture = fixture;
		fixture.command = "update";
	}

	/**
		Lime's own templates, which a project gets from Lime's include.xml.
	**/
	public static function templates():String
	{
		return Path.combine(LimeRepo.path(), "templates");
	}

	public function exists(file:String):Bool
	{
		return FileSystem.exists(path(file));
	}

	/**
		The full path of a file in the target's output folder, such as "bin/index.html".
	**/
	public function path(file:String):String
	{
		return Path.combine(fixture.directory, Path.combine(platform.targetDirectory, file));
	}

	public function read(file:String):String
	{
		return File.getContent(path(file));
	}

	/**
		Parses a project file, then runs the update step of the fixture's target on it.
		`configure` can change the parsed project first, as the command line does, and
		`prepare` is given the platform before its update runs.
	**/
	public function update(xml:String, configure:HXProject->Void = null, prepare:PlatformTarget->Void = null):Void
	{
		execute(xml, "update", true, configure, prepare);
	}

	/**
		Parses a project file, then runs the build step of the fixture's target on what an earlier
		`update()` wrote, as `lime build -noupdate` does. The commands the build runs, such as
		`haxe`, are run, as `-dryrun` would skip them, unless `dryRun` skips them too. Files the
		skipped commands would have made, such as the executable a build copies, are the test's to write.
	**/
	public function build(xml:String, configure:HXProject->Void = null, dryRun:Bool = false):Void
	{
		var noupdate = fixture.targetFlags.exists("noupdate");
		fixture.targetFlags.set("noupdate", "");

		try
		{
			execute(xml, "build", dryRun, configure, null);
		}
		catch (e:Dynamic)
		{
			if (!noupdate) fixture.targetFlags.remove("noupdate");
			throw e;
		}

		if (!noupdate) fixture.targetFlags.remove("noupdate");
	}

	private function execute(xml:String, command:String, dryRun:Bool, configure:HXProject->Void, prepare:PlatformTarget->Void,
			arguments:Array<String> = null):Void
	{
		var previousCommand = fixture.command;
		fixture.command = command;
		var parsed:HXProject = fixture.parse(xml);
		fixture.command = previousCommand;
		parsed.templatePaths.unshift(templates());

		// Without a build number the tools count builds in a ".build" file, starting at 1
		if (parsed.meta.buildNumber == null) parsed.meta.buildNumber = "1";

		if (fixture.target == ANDROID)
		{
			// The Android target only checks that these folders exist, and reads the NDK's version from
			// its source.properties, which gives the Gradle files their ndkVersion lines
			FileSystem.createDirectory(Path.combine(fixture.directory, "android-sdk/build-tools/35.0.0"));
			FileSystem.createDirectory(Path.combine(fixture.directory, "android-ndk"));
			File.saveContent(Path.combine(fixture.directory, "android-ndk/source.properties"), "Pkg.Desc = Android NDK\nPkg.Revision = " + ANDROID_NDK_VERSION + "\n");

			parsed.environment.set("ANDROID_SETUP", "true");
			parsed.environment.set("ANDROID_SDK", Path.combine(fixture.directory, "android-sdk"));
			parsed.environment.set("ANDROID_NDK_ROOT", Path.combine(fixture.directory, "android-ndk"));
		}

		if (fixture.target == IOS || fixture.target == TVOS)
		{
			// Otherwise the iOS and tvOS targets ask Xcode for their SDK versions
			parsed.environment.set("IPHONE_VER", "17.0");
			parsed.environment.set("TVOS_VER", "17.0");
		}

		if (configure != null) configure(parsed);

		if (fixture.target == IOS)
		{
			// The iOS target reads the TLS build file of the hxcpp an application is built with.
			// Unless a test gives that hxcpp, one without the file stands in, so the haxelib
			// command doesn't run and the output doesn't depend on the hxcpp installed.
			var buildLibrary = parsed.config.getString("cpp.buildLibrary", "hxcpp");
			if (!Haxelib.pathOverrides.exists(buildLibrary)) fixture.addHaxelib(buildLibrary, "<project />");
		}

		var cwd = Sys.getCwd();
		var previousDryRun = System.dryRun;
		var mute = Log.mute;

		Sys.setCwd(fixture.directory);
		System.dryRun = dryRun;
		Log.mute = mute;
		Haxelib.pathOverrides.set("lime", LimeRepo.path());

		try
		{
			platform = create(parsed, command);
			if (prepare != null) prepare(platform);
			platform.execute(arguments == null ? [] : arguments);
		}
		catch (e:Dynamic)
		{
			Sys.setCwd(cwd);
			System.dryRun = previousDryRun;
			Log.mute = mute;
			throw e;
		}

		Sys.setCwd(cwd);
		System.dryRun = previousDryRun;
		Log.mute = mute;
	}

	/**
		The value of the double-quoted Haxe string that follows `prefix` in generated code and
		is followed by `suffix` at the end of its line, or null if what is written there is
		not one string, as when a quote in it was not escaped.
	**/
	public static function haxeString(source:String, prefix:String, suffix:String):String
	{
		var start = source.indexOf(prefix + "\"");
		if (start == -1) return null;

		start += prefix.length + 1;

		var end = source.indexOf("\n", start);
		if (end == -1) end = source.length;

		var line = source.substring(start, end);
		if (StringTools.endsWith(line, "\r")) line = line.substr(0, line.length - 1);
		if (!StringTools.endsWith(line, "\"" + suffix)) return null;

		var body = line.substr(0, line.length - suffix.length - 1);
		var value = new StringBuf();
		var i = 0;

		while (i < body.length)
		{
			var char = body.charAt(i++);

			if (char == "\"") return null;

			if (char == "\\")
			{
				if (i >= body.length) return null;

				switch (body.charAt(i++))
				{
					case "n": value.add("\n");
					case "r": value.add("\r");
					case "t": value.add("\t");
					case "\"": value.add("\"");
					case "'": value.add("'");
					case "\\": value.add("\\");
					default: return null;
				}
			}
			else
			{
				value.add(char);
			}
		}

		return value.toString();
	}

	/**
		Whether a warning that contains `text` was printed since `forgetWarnings(text)`. The step must
		have run with `mute` set to false.
	**/
	public static function warned(text:String):Bool
	{
		for (warning in @:privateAccess Log.sentWarnings.keys())
		{
			if (warning.indexOf(text) > -1) return true;
		}

		return false;
	}

	/**
		Forgets the warnings that contain `text`, so `warned(text)` reads only what a later step prints.
	**/
	public static function forgetWarnings(text:String):Void
	{
		var sent = @:privateAccess Log.sentWarnings;

		for (warning in [for (key in sent.keys()) key])
		{
			if (warning.indexOf(text) > -1) sent.remove(warning);
		}
	}

	/**
		Parses a generated file as XML the way a strict reader does, so an unescaped "&" or
		"<" in a value is an error here as it is for the Android, Xcode and AIR tools.
	**/
	public static function xml(text:String):Xml
	{
		return haxe.xml.Parser.parse(text, true);
	}

	/**
		The asset manifest that generated code registers for a library, read from
		ManifestResources.hx with Lime's own `AssetManifest.parse()`.
	**/
	public static function embeddedManifest(manifestResources:String, library:String = "default"):AssetManifest
	{
		var register = manifestResources.indexOf("Assets.registerLibrary (\"" + library + "\"");
		if (register == -1) return null;

		var start = manifestResources.lastIndexOf("data = '", register);
		if (start == -1) return null;

		start += "data = '".length;

		var end = manifestResources.indexOf("';", start);
		if (end == -1) return null;

		return AssetManifest.parse(manifestResources.substring(start, end));
	}

	/**
		The window attributes that generated ApplicationMain.hx code creates each window
		with, as the text written for each one.
	**/
	public static function windowAttributes(applicationMain:String):Array<Map<String, String>>
	{
		var windows = [];
		var blocks = applicationMain.split("var attributes:lime.ui.WindowAttributes =");
		blocks.shift();

		for (block in blocks)
		{
			var end = block.indexOf("if (app.window == null)");
			if (end > -1) block = block.substr(0, end);

			var attributes = new Map<String, String>();
			var entry = ~/^\s*(#if !web )?([A-Za-z]+): (.*?),?( #end,?)?\s*$/;

			for (line in block.split("\n"))
			{
				if (entry.match(line))
				{
					attributes.set(entry.matched(2), entry.matched(3));
				}
			}

			windows.push(attributes);
		}

		return windows;
	}

	private function create(parsed:HXProject, command:String):PlatformTarget
	{
		return switch (fixture.target)
		{
			case ANDROID: new AndroidPlatform(command, parsed, fixture.targetFlags);
			case HTML5: new HTML5Platform(command, parsed, fixture.targetFlags);
			case IOS: new IOSPlatform(command, parsed, fixture.targetFlags);
			case LINUX: new LinuxPlatform(command, parsed, fixture.targetFlags);
			case MAC: new MacPlatform(command, parsed, fixture.targetFlags);
			case TVOS: new TVOSPlatform(command, parsed, fixture.targetFlags);
			case WINDOWS: new WindowsPlatform(command, parsed, fixture.targetFlags);
			default: throw "No platform fixture for " + Std.string(fixture.target);
		}
	}

	private function get_project():HXProject
	{
		return platform.project;
	}
}
