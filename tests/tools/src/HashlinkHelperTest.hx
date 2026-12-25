import haxe.io.Bytes;
import hxp.Log;
import hxp.Path;
import lime.tools.ConfigHelper;
import lime.tools.HashlinkHelper;
import lime.tools.HXProject;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	A Windows HashLink build's launcher is hl.exe, copied and renamed. A release build marks it a GUI
	application, so no console opens with it, while a debug build keeps it a console application, so
	traces and uncaught errors reach the terminal it runs from (#2449). `SHOW_CONSOLE` keeps the console
	in a release build too.

	The launcher here is a stand-in: an executable with a PE header and nothing else, given to the tools
	through `HL_PATH` in a Lime config of the test's own, so no HashLink runtime is needed. Its subsystem
	is the optional header's field at offset 68 (PE format, Microsoft): 2 is a GUI application and 3 a
	console one.
**/
class HashlinkHelperTest extends Test
{
	private static inline var PE_OFFSET = 0x80;
	private static inline var SUBSYSTEM_OFFSET = PE_OFFSET + 24 + 68;
	private static inline var WINDOWS_GUI = 2;
	private static inline var WINDOWS_CUI = 3;

	private var fixture:Fixture;
	private var configPath:String;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = WINDOWS;

		var hl = Path.combine(fixture.directory, "hl");
		FileSystem.createDirectory(hl);
		File.saveBytes(Path.combine(hl, "hl.exe"), consoleExecutable());
		File.saveContent(Path.combine(hl, "libhl.dll"), "");

		var config = fixture.write("config.xml", '<project><define name="HL_PATH" value="' + hl + '" /></project>');
		configPath = @:privateAccess ConfigHelper.configPath;
		@:privateAccess ConfigHelper.configPath = config;
	}

	public function teardown():Void
	{
		@:privateAccess ConfigHelper.configPath = configPath;
		fixture.dispose();
	}

	public function testAReleaseBuildsLauncherIsAGUIApplication():Void
	{
		Assert.equals(WINDOWS_GUI, launcherSubsystem(false, false));
	}

	public function testADebugBuildsLauncherKeepsItsConsole():Void
	{
		Assert.equals(WINDOWS_CUI, launcherSubsystem(true, false));
	}

	public function testShowConsoleKeepsTheConsoleInAReleaseBuild():Void
	{
		Assert.equals(WINDOWS_CUI, launcherSubsystem(false, true));
	}

	// SHOW_CONSOLE is what a release build that failed in silence is built again with
	public function testShowConsoleGivesTheConsoleBackToAnEarlierReleaseBuild():Void
	{
		// HashLink was installed some time before the application was built
		Sys.sleep(1.1);
		Assert.equals(WINDOWS_GUI, launcherSubsystem(false, false));
		Assert.equals(WINDOWS_CUI, launcherSubsystem(false, true));
	}

	// A file the tools don't know as a Windows executable is run as it is, rather than written over
	public function testALauncherThatIsNotAWindowsExecutableIsLeftAsItIs():Void
	{
		var launchers = [
			"a script" => Bytes.ofString("@echo off\r\nrem not an executable\r\n"),
			"a DOS executable, with no PE header" => corrupted(0x3C, 0),
			"a PE header past the end" => corrupted(0x3E, 1),
			"a PE header that the file ends in" => consoleExecutable().sub(0, SUBSYSTEM_OFFSET)
		];

		// Each byte of the two signatures, "MZ" and "PE\\0\\0"
		for (offset in [0, 1, PE_OFFSET, PE_OFFSET + 1, PE_OFFSET + 2, PE_OFFSET + 3])
		{
			launchers.set("another byte at " + offset, corrupted(offset, 0x21));
		}

		for (name in launchers.keys())
		{
			var bytes = launchers.get(name);
			File.saveBytes(Path.combine(fixture.directory, "hl/hl.exe"), bytes);

			copy(function(project) {});
			Assert.equals(0, bytes.compare(File.getBytes(executablePath())), name + " was changed");
			FileSystem.deleteFile(executablePath());
		}
	}

	// HL_PATH, the config value, is a HashLink of the user's own, whose files take the place of Lime's.
	// Lime draws and plays sound with its own library, so HashLink's SDL and OpenAL ones are left out
	public function testTheRuntimeOfHLPathIsCopied():Void
	{
		for (name in ["fmt.hdll", "sdl.hdll", "openal.hdll", "vcruntime140.dll", "msvcr120.dll", "libhl.lib", "notes.txt"])
		{
			fixture.write("hl/" + name, name);
		}

		copy(function(project) {});
		Fixture.assertSame(["Application.exe", "fmt.hdll", "hlboot.dat", "libhl.dll", "msvcr120.dll", "vcruntime140.dll"], applicationFiles());
	}

	public function testTheRuntimeOfHLPathIsCopiedOnLinuxAndMacOS():Void
	{
		for (name in ["hl", "libhl.so", "libhl.dylib", "fmt.hdll"])
		{
			fixture.write("hl/" + name, name);
		}

		fixture.target = LINUX;
		copy(function(project) {});
		Fixture.assertSame(["Application.exe", "fmt.hdll", "hlboot.dat", "libhl.so"], applicationFiles());
		Assert.equals("hl", File.getContent(executablePath()));

		FileSystem.deleteFile(Path.combine(applicationDirectory(), "libhl.so"));
		fixture.target = MAC;
		copy(function(project) {});
		Fixture.assertSame(["Application.exe", "fmt.hdll", "hlboot.dat", "libhl.dylib"], applicationFiles());
	}

	// Without HL_PATH, Lime's own runtime is in bin/hl of its templates, in a folder for each system and
	// architecture
	public function testLimesRuntimeIsTheOneForTheArchitecture():Void
	{
		fixture.write("config.xml", "<project />");

		for (folder in ["Linux", "Linux64", "LinuxArm", "LinuxArm64", "Windows64"])
		{
			// Only its own system's launcher, as Lime has: another would stay in the application's folder, and
			// the next build's isn't copied over one that is newer
			fixture.write("templates/bin/hl/" + folder + (folder == "Windows64" ? "/hl.exe" : "/hl"), folder);
		}

		for (build in [
			{target: lime.tools.Platform.LINUX, is64: true, isArm: false, folder: "Linux64"},
			{target: lime.tools.Platform.LINUX, is64: false, isArm: false, folder: "Linux"},
			{target: lime.tools.Platform.LINUX, is64: true, isArm: true, folder: "LinuxArm64"},
			{target: lime.tools.Platform.LINUX, is64: false, isArm: true, folder: "LinuxArm"},
			{target: lime.tools.Platform.WINDOWS, is64: true, isArm: false, folder: "Windows64"}
		])
		{
			fixture.target = build.target;
			copy(function(project) project.templatePaths = [Path.combine(fixture.directory, "templates")], build.is64, build.isArm);
			Assert.equals(build.folder, File.getContent(executablePath()));
			FileSystem.deleteFile(executablePath());
		}
	}

	// HashLink/C compiles the application to an executable of its own, from the headers of the runtime
	public function testAHashLinkCBuildTakesTheHeadersAndNoLauncher():Void
	{
		fixture.write("hl/include/hl.h", "hl.h");
		fixture.write("hl/include/hlc.h", "hlc.h");
		fixture.write("bin/hl/obj/ApplicationMain.c", "#include <hlc.h>\n#ifndef HL_MAKE\n#endif\n");

		copy(function(project) project.targetFlags.set("hlc", ""));

		Fixture.assertSame(["libhl.dll"], applicationFiles());
		Assert.isTrue(FileSystem.exists(Path.combine(fixture.directory, "bin/hl/obj/hl.h")));
		Assert.isTrue(FileSystem.exists(Path.combine(fixture.directory, "bin/hl/obj/hlc.h")));

		var source = File.getContent(Path.combine(fixture.directory, "bin/hl/obj/ApplicationMain.c"));
		Assert.isTrue(source.indexOf("#include <hlc.h>") < source.indexOf("#undef TRUE") && source.indexOf("#undef TRUE") < source.indexOf("#ifndef HL_MAKE"), source);
	}

	// A .lib is part of a Windows application's own output, as one a dependency copies may be
	public function testWhatTheCompilerLeavesIsRemovedFromTheApplication():Void
	{
		for (name in ["lime.hdll", "lime.hdll.hash", "lime.pdb", "lime.ilk", "lime.exp", "lime.lib"])
		{
			fixture.write("bin/hl/bin/" + name, "");
		}

		copy(function(project) {});
		Fixture.assertSame(["Application.exe", "hlboot.dat", "libhl.dll", "lime.hdll", "lime.lib"], applicationFiles());
	}

	/** Copies the runtime as the tools do for a build of a project that `configure` can change **/
	private function copy(configure:HXProject->Void, is64:Bool = true, isArm:Bool = false):Void
	{
		var project:HXProject = fixture.parse("<project />");
		configure(project);

		FileSystem.createDirectory(applicationDirectory());
		fixture.write("bin/hl/obj/ApplicationMain.hl", "");

		var mute = Log.mute;
		Log.mute = true;
		HashlinkHelper.copyHashlink(project, Path.combine(fixture.directory, "bin/hl"), applicationDirectory(), executablePath(), is64, isArm);
		Log.mute = mute;
	}

	private function applicationDirectory():String
	{
		return Path.combine(fixture.directory, "bin/hl/bin");
	}

	private function executablePath():String
	{
		return Path.combine(applicationDirectory(), "Application.exe");
	}

	private function applicationFiles():Array<String>
	{
		var files = FileSystem.readDirectory(applicationDirectory());
		files.sort(Reflect.compare);
		return files;
	}

	private static function corrupted(offset:Int, value:Int):Bytes
	{
		var bytes = consoleExecutable();
		bytes.set(offset, value);
		return bytes;
	}

	/** Copies the stand-in hl.exe as the tools do for a build, and reads the copy's subsystem **/
	private function launcherSubsystem(debug:Bool, showConsole:Bool):Int
	{
		var project:HXProject = fixture.parse("<project />");
		project.debug = debug;
		if (showConsole) project.environment.set("SHOW_CONSOLE", "1");

		var targetDirectory = Path.combine(fixture.directory, "bin/hl");
		var applicationDirectory = Path.combine(targetDirectory, "bin");
		var executablePath = Path.combine(applicationDirectory, "Application.exe");
		FileSystem.createDirectory(applicationDirectory);
		// The compiled application, which is copied beside the launcher as hlboot.dat
		fixture.write("bin/hl/obj/ApplicationMain.hl", "");

		var mute = Log.mute;
		Log.mute = true;
		HashlinkHelper.copyHashlink(project, targetDirectory, applicationDirectory, executablePath, true);
		Log.mute = mute;

		if (!FileSystem.exists(executablePath))
		{
			Assert.fail("the launcher was not copied");
			return -1;
		}

		var bytes = File.getBytes(executablePath);
		return bytes.get(SUBSYSTEM_OFFSET) | (bytes.get(SUBSYSTEM_OFFSET + 1) << 8);
	}

	/** The smallest executable the tools take: a DOS header pointing at a PE header for a console application **/
	private static function consoleExecutable():Bytes
	{
		var bytes = Bytes.alloc(0x200);
		bytes.fill(0, bytes.length, 0);
		bytes.set(0, "M".code);
		bytes.set(1, "Z".code);
		bytes.setInt32(0x3C, PE_OFFSET);
		bytes.set(PE_OFFSET, "P".code);
		bytes.set(PE_OFFSET + 1, "E".code);
		bytes.set(SUBSYSTEM_OFFSET, WINDOWS_CUI);
		return bytes;
	}
}
