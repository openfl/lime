import hxp.Haxelib;
import hxp.HostPlatform;
import hxp.Log;
import hxp.Path;
import hxp.System;
import lime.tools.HXProject;
import utest.Assert;
import utest.Test;

/**
	On Linux and macOS, the Windows target is built with Neko unless `-cpp` or `-hl` is given,
	and Neko boots the host's own executable, so the application is not one Windows can start.
	The tools warn about that, saying why and what to build with instead, and build Neko as
	before. Neko asked for with `-neko` is warned about too, as it makes the same executable.
	Nothing is warned about on Windows, for builds that don't use Neko, or for `display`, which
	an IDE reads as build arguments, `clean` and `rebuild`, which make no application.

	The host is set for each test as hxp detects it, so the tests run the same on any host. A
	warning is read from what hxp's Log keeps of each one it prints, so the log is not muted
	while they run, and each test forgets the warnings first.
**/
class WindowsCrossBuildTest extends Test
{
	private static var MESSAGES = [
		fallback("Linux"),
		fallback("macOS"),
		neko("Linux"),
		neko("macOS")
	];

	private var fixture:Fixture;
	private var host:HostPlatform;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = WINDOWS;
		fixture.write("Main.hx", "class Main {}");
		host = @:privateAccess System._hostPlatform;

		for (message in MESSAGES)
		{
			forget(message);
		}
	}

	public function teardown():Void
	{
		@:privateAccess System._hostPlatform = host;
		fixture.dispose();
	}

	public function testAWindowsBuildOnLinuxThatFallsBackToNekoSaysWhyAndWhatToDo():Void
	{
		for (command in ["update", "build", "test", "run"])
		{
			forget(fallback("Linux"));
			windows(LINUX, command, []);
			Assert.isTrue(warned(fallback("Linux")), command);
			Assert.isFalse(warned(neko("Linux")), command);
		}
	}

	public function testOnMacOSTheWarningNamesMacOS():Void
	{
		windows(MAC, "build", []);
		Assert.isTrue(warned(fallback("macOS")));
		Assert.isFalse(warned(fallback("Linux")));
	}

	public function testNekoAskedForOnLinuxOrMacOSIsWarnedAbout():Void
	{
		windows(LINUX, "build", ["neko"]);
		Assert.isTrue(warned(neko("Linux")));
		Assert.isFalse(warned(fallback("Linux")), "-neko was given, so nothing fell back to it");

		windows(MAC, "build", ["neko"]);
		Assert.isTrue(warned(neko("macOS")));
	}

	public function testTheFallbackStillBuildsNeko():Void
	{
		var platform = windows(LINUX, "build", []);
		if (platform == null) return;

		Assert.equals("neko", @:privateAccess platform.targetType);
		Assert.equals("neko", Path.withoutDirectory(platform.targetDirectory));
		Assert.isTrue(platform.project.targetFlags.exists("neko"));
	}

	public function testBuildsThatDoNotUseNekoAreNotWarnedAbout():Void
	{
		for (flag in ["cpp", "mingw", "hl"])
		{
			var platform = windows(LINUX, "build", [flag]);
			Assert.isFalse(warnedAny(), flag);
			if (platform != null) Assert.notEquals("neko", @:privateAccess platform.targetType, flag);
		}
	}

	public function testNekoOnWindowsIsNotWarnedAbout():Void
	{
		windows(WINDOWS, "build", ["neko"]);
		Assert.isFalse(warnedAny());
	}

	public function testDisplayCleanAndRebuildAreNotWarnedAbout():Void
	{
		for (command in ["display", "clean", "rebuild"])
		{
			windows(LINUX, command, []);
			Assert.isFalse(warnedAny(), command);
		}
	}

	private static function fallback(host:String):String
	{
		return "Windows builds made on " + host + " use Neko unless -cpp or -hl is given, and Neko makes a " + host
			+ " executable, which Windows can't start. Add -cpp to compile the application for Windows with MinGW-w64, or -hl to run it on HashLink.";
	}

	private static function neko(host:String):String
	{
		return "Neko makes a " + host + " executable, which Windows can't start, so a Windows build made on " + host
			+ " with -neko won't run on Windows. Use -cpp to compile the application for Windows with MinGW-w64, or -hl to run it on HashLink.";
	}

	/**
		Reads the project and makes the Windows target for `command` on `host`, as `lime` does
		with the flags given, with the log printing, as warnings are only kept while it does,
		and no command run.
	**/
	private function windows(host:HostPlatform, command:String, flags:Array<String>):WindowsPlatform
	{
		fixture.targetFlags = new Map();
		for (flag in flags)
		{
			fixture.targetFlags.set(flag, "");
		}

		var cwd = Sys.getCwd();
		var dryRun = System.dryRun;
		var mute = Log.mute;
		var platform:WindowsPlatform = null;

		@:privateAccess System._hostPlatform = host;
		Sys.setCwd(fixture.directory);
		System.dryRun = true;
		Log.mute = false;
		Haxelib.pathOverrides.set("lime", LimeRepo.path());

		try
		{
			fixture.command = command;
			var project:HXProject = fixture.parse('<project><app main="Main" file="MyApplication" /></project>');
			platform = new WindowsPlatform(command, project, fixture.targetFlags);
		}
		catch (e:Dynamic)
		{
			Assert.fail("threw " + e);
		}

		Sys.setCwd(cwd);
		System.dryRun = dryRun;
		Log.mute = mute;
		@:privateAccess System._hostPlatform = this.host;

		return platform;
	}

	private static function warnedAny():Bool
	{
		for (message in MESSAGES)
		{
			if (warned(message)) return true;
		}

		return false;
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
