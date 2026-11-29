import utest.Assert;
import utest.Test;

/**
	What `lime update windows` writes for the C++ target that other targets don't: the
	resource file that gives the executable its version information.
**/
class WindowsOutputTest extends Test
{
	// The start of Lime 8.3.2's templates/windows/resource/ApplicationMain.rc, which has no ICON line
	private static inline var RESOURCE_FILE_8_3 = '#include "winres.h"

LANGUAGE LANG_ENGLISH, SUBLANG_ENGLISH_UK

VS_VERSION_INFO VERSIONINFO
	FILEVERSION ::VERSION_NUMBER::
	PRODUCTVERSION ::VERSION_NUMBER::
BEGIN
END
';

	private var fixture:Fixture;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = WINDOWS;
		// C++ on every host, as on any other host than Windows the tools make the
		// Windows target Neko unless -cpp is given, and Neko has no resource file
		fixture.targetFlags.set("cpp", "");
		fixture.write("Main.hx", "class Main {}");

		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// A string in a resource file doubles its quotes, and a backslash in it starts an escape
	public function testMetaValuesWithQuotesAreValidResourceStrings():Void
	{
		output.update('<project>
			<meta title="My Application" company="Back\\Slash &quot;Co&quot;" package="com.example.app" />
			<app main="Main" file="MyApplication" />
		</project>');

		var resource = output.read("obj/ApplicationMain.rc");

		Assert.equals('Back\\Slash "Co"', value(resource, "CompanyName"));
		Assert.equals('Copyright (C) ' + Date.now().getFullYear() + ' Back\\Slash "Co"', value(resource, "LegalCopyright"));
		Assert.equals("MyApplication", value(resource, "InternalName"));
		Assert.equals("com.example.app", value(resource, "ProductName"));
	}

	// <window display="1" /> is the display the window opens on, which used to be parsed and then left out
	public function testTheWindowOpensOnTheDisplayTheProjectNames():Void
	{
		output.update('<project>
			<app main="Main" file="MyApplication" />
			<window display="1" />
			<window id="1" display="2" />
		</project>');

		var windows = PlatformFixture.windowAttributes(output.read("haxe/ApplicationMain.hx"));

		Assert.equals(2, windows.length);
		if (windows.length != 2) return;

		Assert.equals("1", windows[0].get("display"), "the first window");
		Assert.equals("2", windows[1].get("display"), "the second window");
	}

	public function testWithoutADisplayTheWindowOpensOnThePrimaryOne():Void
	{
		output.update('<project>
			<app main="Main" file="MyApplication" />
		</project>');

		var windows = PlatformFixture.windowAttributes(output.read("haxe/ApplicationMain.hx"));

		Assert.equals(1, windows.length);
		if (windows.length == 1) Assert.equals("0", windows[0].get("display"));
	}

	// <window background-fps="0" /> reaches the application as FrameOptions.backgroundFrameRate
	public function testTheBackgroundFrameRateTheProjectGivesReachesTheApplication():Void
	{
		output.update('<project>
			<app main="Main" file="MyApplication" />
			<window background-fps="0" />
		</project>');

		var windows = PlatformFixture.windowAttributes(output.read("haxe/ApplicationMain.hx"));

		Assert.equals(1, windows.length);
		if (windows.length == 1) Assert.equals("{backgroundFrameRate: 0}", windows[0].get("frameOptions"));
	}

	public function testWithoutABackgroundFrameRateTheApplicationKeepsItsOwn():Void
	{
		output.update('<project>
			<app main="Main" file="MyApplication" />
		</project>');

		var windows = PlatformFixture.windowAttributes(output.read("haxe/ApplicationMain.hx"));

		Assert.equals(1, windows.length);
		if (windows.length == 1) Assert.isFalse(windows[0].exists("frameOptions"));
	}

	// Up to 8.3.2 a C++ build wrote the icon to bin/icon.ico and set it on the executable with
	// ReplaceVistaIcon. Since 8.4 the icon is compiled in through the resource file, and installers
	// and packaging scripts that take bin/icon.ico find it missing (#2604). The build writes it again,
	// or the changelog says it no longer does, as the issue takes either.
	//
	// The build is a dry run, so the test writes the executable the skipped haxe and hxcpp commands
	// would have linked, and the MinGW runtime libraries a build copies beside it on any other host than
	// Windows, where it is a MinGW cross build; a copy of a file that isn't there ends the tools, and
	// every test after this one with them. The icon is drawn, which takes Lime's native library: test-native.hxml. It is
	// drawn from a PNG, as Lime's default SVG icon takes svg.n, which a checkout doesn't have until it
	// is built, or Java for Batik
	public function testACppBuildLeavesTheIconBesideTheExecutableOrTheChangelogSaysItNoLongerDoes():Void
	{
		if (Fixture.changelogSays(["bin/icon.ico"]))
		{
			Assert.pass();
			return;
		}

		if (Fixture.skipWithoutIcons()) return;

		fixture.writePNG("icon.png", 256);

		var xml = '<project>
			<app main="Main" file="MyApplication" />
			<icon path="icon.png" />
		</project>';

		output.update(xml);

		for (file in ["ApplicationMain.exe", "libwinpthread-1.dll", "libstdc++-6.dll", "libgcc_s_seh-1.dll", "libgcc_s_dw2-1.dll"])
		{
			sys.io.File.saveContent(output.path("obj/" + file), "");
		}
		output.build(xml, null, true);

		Assert.isTrue(output.exists("bin/MyApplication.exe"), "the build didn't get as far as copying the executable");
		Assert.isTrue(output.exists("bin/icon.ico"), "bin/icon.ico wasn't written, and the changelog doesn't say so");
		if (!output.exists("bin/icon.ico")) return;

		// An .ico file starts with a reserved 0 and the type 1, each two bytes
		var icon = sys.io.File.getBytes(output.path("bin/icon.ico"));
		Assert.isTrue(icon.length > 6 && icon.getUInt16(0) == 0 && icon.getUInt16(2) == 1, "bin/icon.ico isn't an icon");
	}

	// A project that overrides windows/resource/ApplicationMain.rc with one made from 8.3's has no ICON
	// line, and ReplaceVistaIcon no longer runs, so its executable gets no icon, and nothing says so (#2604).
	// The update warns, or the changelog says what such a file must add, as the issue takes either.
	// Which template is used is known without drawing the icon, so this holds without the native library.
	public function testAResourceFileFromLime83WithoutAnIconIsWarnedAboutOrTheChangelogSaysWhatToAdd():Void
	{
		if (Fixture.changelogSays(["ApplicationMain.rc", "ICON"]))
		{
			Assert.pass();
			return;
		}

		fixture.write("templates/windows/resource/ApplicationMain.rc", RESOURCE_FILE_8_3);
		PlatformFixture.forgetWarnings("ApplicationMain.rc");
		output.mute = false;

		output.update('<project>
			<app main="Main" file="MyApplication" />
			<template path="templates" />
		</project>');

		var resource = output.read("obj/ApplicationMain.rc");
		Assert.isTrue(resource.indexOf("VS_VERSION_INFO") > -1, "no resource file was written");
		Assert.isTrue(resource.indexOf("StringFileInfo") == -1, "the project's own resource file wasn't used");
		Assert.isTrue(PlatformFixture.warned("ApplicationMain.rc"), "a resource file with no icon wasn't warned about, and the changelog doesn't say what it must add");
	}

	// Lime's own template has the ICON line, whether or not the icon could be drawn
	public function testTheResourceFileLimeGivesIsNotWarnedAbout():Void
	{
		PlatformFixture.forgetWarnings("ApplicationMain.rc");
		output.mute = false;

		output.update('<project>
			<app main="Main" file="MyApplication" />
		</project>');

		Assert.isTrue(output.exists("obj/ApplicationMain.rc"), "no resource file was written");
		Assert.isFalse(PlatformFixture.warned("ApplicationMain.rc"), "Lime's own resource file was warned about");
	}

	/**
		The string a resource file's VALUE line gives a name, read as the resource compiler
		reads it, or null where what follows the name isn't one string.
	**/
	private static function value(resource:String, name:String):String
	{
		var start = resource.indexOf('VALUE "' + name + '", "');
		if (start < 0) return null;

		var i = start + name.length + 11;
		var result = new StringBuf();

		while (i < resource.length)
		{
			var c = resource.charAt(i);

			if (c == '"')
			{
				if (resource.charAt(i + 1) != '"')
				{
					var rest = StringTools.trim(resource.substring(i + 1, resource.indexOf("\n", i)));
					return rest == "" ? result.toString() : null;
				}

				result.add('"');
				i += 2;
			}
			else if (c == "\\")
			{
				result.add(resource.charAt(i + 1));
				i += 2;
			}
			else
			{
				result.add(c);
				i++;
			}
		}

		return null;
	}
}
