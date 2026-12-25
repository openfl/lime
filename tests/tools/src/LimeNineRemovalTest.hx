import hxp.Haxelib;
import hxp.Log;
import hxp.Path;
import hxp.System;
import lime.tools.HTML5Helper;
import lime.tools.HXProject;
import sys.FileSystem;
import utils.RemovedTargets;
import utest.Assert;
import utest.Test;

/**
	What Lime 9 removed, a project that still asks for is told about rather than given silently: the
	armv5 and armv6 architectures on Android, whose armeabi the Android NDK dropped in r17, are left out
	of the build, and `-yui` minifies with the Closure Compiler. Neither is mentioned where it isn't
	asked for: armv7 and arm64 alone, `-minify` without `-yui`, or `display`, which an IDE reads as
	build arguments, and `clean`. The targets it removed are an error, as nothing takes their place.

	A warning is read from what hxp's Log keeps of each one it prints, so the log is not muted while
	they run, and each test forgets the warnings first.
**/
class LimeNineRemovalTest extends Test
{
	private static inline var ARMEABI = "Lime 9 no longer builds the armv5 and armv6 architectures (armeabi) on Android, which the NDK dropped in r17. They are left out of this build. Build armv7 or arm64 instead.";
	private static inline var YUI = "Lime 9 removed the YUI Compressor, so -yui does nothing and the Google Closure Compiler minifies. Use -minify alone, or -minify -terser.";

	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		forget(ARMEABI);
		forget(YUI);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testArmv5AndArmv6AreLeftOutAndSaidToBe():Void
	{
		for (architecture in ["armv5", "armv6"])
		{
			forget(ARMEABI);
			var project = android('<project><architecture name="$architecture" /><architecture name="arm64" /></project>', "update");
			Assert.isTrue(warned(ARMEABI), architecture);
			Assert.equals(-1, project.architectures.indexOf(ARMV5), architecture);
			Assert.equals(-1, project.architectures.indexOf(ARMV6), architecture);
			Assert.isTrue(project.architectures.indexOf(ARM64) > -1, architecture);
		}
	}

	// Google Play has asked for 64-bit since 2019, so armv7 is only built where a project lists it
	public function testOnlyArm64IsBuiltByDefault():Void
	{
		Assert.equals("ARM64", android("<project />", "update").architectures.join(","));

		var project = android('<project><architecture name="armv7" /></project>', "update");
		Assert.isTrue(project.architectures.indexOf(ARMV7) > -1);
		Assert.isTrue(project.architectures.indexOf(ARM64) > -1);
	}

	public function testArmv7AndArm64AreNotMentioned():Void
	{
		android('<project><architecture name="armv7" /><architecture name="arm64" /></project>', "update");
		Assert.isFalse(warned(ARMEABI));
	}

	public function testDisplayAndCleanDoNotMentionArmv5():Void
	{
		for (command in ["display", "clean"])
		{
			forget(ARMEABI);
			android('<project><architecture name="armv5" /></project>', command);
			Assert.isFalse(warned(ARMEABI), command);
		}
	}

	public function testYUIIsSaidToBeGone():Void
	{
		minify(["minify" => "", "yui" => ""]);
		Assert.isTrue(warned(YUI));
	}

	public function testMinifyingWithoutYUIDoesNotMentionIt():Void
	{
		minify(["minify" => ""]);
		Assert.isFalse(warned(YUI));
	}

	// Each was a target's name, and "lime build tizen" would say only that the target is unknown
	public function testTheRemovedTargetsAreNamed():Void
	{
		for (name in ["blackberry", "cs", "firefox", "firefoxos", "java", "nodejs", "tizen", "uwp", "webos", "winjs"])
		{
			var message = RemovedTargets.getMessage(name, new Map());
			Assert.isTrue(message != null && StringTools.startsWith(message, "Lime 9 removed the "), name + ": " + message);
		}

		Assert.equals("Lime 9 removed the BlackBerry target.", RemovedTargets.getMessage("blackberry", new Map()));
		Assert.equals("Lime 9 removed the Tizen target. Build for HTML5 instead.", RemovedTargets.getMessage("tizen", new Map()));
	}

	// "lime build windows -java" would build for C++ if the flag were left unread
	public function testTheRemovedFlagsOfTheDesktopTargetsAreNamed():Void
	{
		for (flag in ["java", "nodejs", "cs", "uwp", "winjs"])
		{
			for (target in ["windows", "mac", "linux"])
			{
				Assert.equals(RemovedTargets.getMessage(flag, new Map()), RemovedTargets.getMessage(target, [flag => ""]), target + " -" + flag);
			}
		}
	}

	public function testTheTargetsThatStayAreNotMentioned():Void
	{
		for (name in ["air", "android", "flash", "html5", "ios", "linux", "mac", "tvos", "webassembly", "windows", "a-haxelib-of-its-own"])
		{
			Assert.isNull(RemovedTargets.getMessage(name, new Map()), name);
		}

		Assert.isNull(RemovedTargets.getMessage("windows", ["hl" => "", "neko" => "", "cpp" => ""]));
		// Not a flag of these, and a haxelib's target may have one of the name
		Assert.isNull(RemovedTargets.getMessage("android", ["java" => ""]));
	}

	/** Makes the Android target for a project, as a command would, with the SDK a folder of the fixture's, and gives the project it builds **/
	private function android(xml:String, command:String):HXProject
	{
		fixture.target = ANDROID;
		fixture.command = command;
		var project:HXProject = fixture.parse(xml);

		// The Android target only checks that these folders exist
		FileSystem.createDirectory(Path.combine(fixture.directory, "android-sdk/build-tools/35.0.0"));
		FileSystem.createDirectory(Path.combine(fixture.directory, "android-ndk"));
		project.environment.set("ANDROID_SETUP", "true");
		project.environment.set("ANDROID_SDK", Path.combine(fixture.directory, "android-sdk"));
		project.environment.set("ANDROID_NDK_ROOT", Path.combine(fixture.directory, "android-ndk"));

		var platform:AndroidPlatform = null;
		unmuted(function() platform = new AndroidPlatform(command, project, fixture.targetFlags));
		return platform.project;
	}

	/** Minifies a script as an HTML5 build does with `flags`; nothing is run, so the minified file isn't there to copy back **/
	private function minify(flags:Map<String, String>):Void
	{
		fixture.target = HTML5;
		var project:HXProject = fixture.parse("<project />");
		for (flag in flags.keys())
		{
			project.targetFlags.set(flag, flags.get(flag));
		}

		var script = fixture.write("bin/Main.js", "console.log ('a script');");

		unmuted(function()
		{
			try
			{
				HTML5Helper.minify(project, script);
			}
			catch (e:Dynamic) {}
		});
	}

	/** Runs `work` with the log printing, as warnings are only kept while it does, and no command run **/
	// svg.n, which draws icons, is built ahead of time and loads each native function by name as it starts, so one
	// that is gone stops it and every icon is drawn by a slower fallback, with nothing to say why (#2462, #2729).
	// Build tools/svg.hxml again when this fails
	public function testTheIconToolOnlyLoadsFunctionsTheNativesHave():Void
	{
		var declared = new Map<String, Bool>();
		var macros = ~/DEFINE_PRIM\w*\s*\(\s*(lime_\w+)/;

		function read(folder:String):Void
		{
			for (name in FileSystem.readDirectory(folder))
			{
				var path = Path.combine(folder, name);
				if (FileSystem.isDirectory(path)) read(path);
				else if (~/\.(cpp|mm)$/.match(name))
				{
					var rest = sys.io.File.getContent(path);
					while (macros.match(rest))
					{
						declared.set(macros.matched(1), true);
						rest = macros.matchedRight();
					}
				}
			}
		}

		read(Path.combine(LimeRepo.path(), "project/src"));
		Assert.isTrue(declared.exists("lime_cairo_create"), "the native functions were not found");

		var missing = [];
		var names = ~/lime_[a-z0-9_]*[a-z0-9]/;
		// Read as bytes, as the file isn't text
		var rest = sys.io.File.getBytes(Path.combine(LimeRepo.path(), "svg.n")).toString();
		while (names.match(rest))
		{
			var name = names.matched(0);
			rest = names.matchedRight();
			// Package names have the same form, such as lime_utils_Log
			if (!~/^[A-Z_]/.match(rest) && !declared.exists(name) && missing.indexOf(name) == -1) missing.push(name);
		}

		Assert.same([], missing);
	}

	private function unmuted(work:Void->Void):Void
	{
		var cwd = Sys.getCwd();
		var dryRun = System.dryRun;
		var mute = Log.mute;

		Sys.setCwd(fixture.directory);
		System.dryRun = true;
		Log.mute = false;
		Haxelib.pathOverrides.set("lime", LimeRepo.path());

		try
		{
			work();
		}
		catch (e:Dynamic)
		{
			Assert.fail("threw " + e);
		}

		Sys.setCwd(cwd);
		System.dryRun = dryRun;
		Log.mute = mute;
	}

	private static function warned(message:String):Bool
	{
		return @:privateAccess Log.sentWarnings.exists(key(message));
	}

	private static function forget(message:String):Void
	{
		@:privateAccess Log.sentWarnings.remove(key(message));
	}

	private static function key(message:String):String
	{
		return "\x1b[33;1mWarning:\x1b[0m \x1b[1m" + message + "\x1b[0m";
	}
}
