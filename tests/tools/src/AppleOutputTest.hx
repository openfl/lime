import hxp.System;
import sys.FileSystem;
import utest.Assert;
import utest.Test;

/**
	What `lime update mac` and `lime update ios` write into Info.plist for the
	`<config:mac>` and `<config:ios>` usage descriptions, which macOS and iOS
	show when an application first opens the camera or microphone, and without
	which they end the application, or first reads the location, which they
	give no application without one.
**/
class AppleOutputTest extends Test
{
	private static inline var TITLE = 'Tom & Jerry <"Space"> */ C:\\Games';

	private static inline var FRAMEWORKS = "bin/MyApplication.app/Contents/Frameworks/";

	private var fixture:Fixture;
	private var linked:Bool;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("Main.hx", "class Main {}");
		linked = false;
		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		// The fixture's own removal follows links, and can't remove one to a folder
		if (linked) Sys.command("rm", ["-rf", fixture.directory]);
		fixture.dispose();
	}

	public function testMacUsageDescriptionsReachInfoPlist():Void
	{
		fixture.target = MAC;
		output.update(project("mac"));

		var plist = Plist.parse(output.read("bin/MyApplication.app/Contents/Info.plist"));
		Assert.equals("Shows you in the video call", plist.get("NSCameraUsageDescription"));
		Assert.equals("Hears you in the video call", plist.get("NSMicrophoneUsageDescription"));
	}

	public function testMacInfoPlistHasNoUsageDescriptionsUnlessGiven():Void
	{
		fixture.target = MAC;
		output.update(project(null));

		var plist = Plist.parse(output.read("bin/MyApplication.app/Contents/Info.plist"));
		Assert.isFalse(plist.exists("NSCameraUsageDescription"));
		Assert.isFalse(plist.exists("NSMicrophoneUsageDescription"));
	}

	public function testIOSUsageDescriptionsReachInfoPlist():Void
	{
		fixture.target = IOS;
		output.update(project("ios"));

		var plist = Plist.parse(output.read("MyApplication/MyApplication-Info.plist"));
		Assert.equals("Shows you in the video call", plist.get("NSCameraUsageDescription"));
		Assert.equals("Hears you in the video call", plist.get("NSMicrophoneUsageDescription"));
	}

	public function testIOSInfoPlistHasNoUsageDescriptionsUnlessGiven():Void
	{
		fixture.target = IOS;
		output.update(project(null));

		var plist = Plist.parse(output.read("MyApplication/MyApplication-Info.plist"));
		Assert.isFalse(plist.exists("NSCameraUsageDescription"));
		Assert.isFalse(plist.exists("NSMicrophoneUsageDescription"));
	}

	public function testTheCameraDescriptionIsGivenOnItsOwn():Void
	{
		// An application that only uses the camera does not have to explain the microphone
		fixture.target = MAC;
		output.update('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<config:mac camera-usage-description="Scans the code" />
		</project>');

		var plist = Plist.parse(output.read("bin/MyApplication.app/Contents/Info.plist"));
		Assert.equals("Scans the code", plist.get("NSCameraUsageDescription"));
		Assert.isFalse(plist.exists("NSMicrophoneUsageDescription"));
	}

	public function testMacUsageDescriptionsAreEscaped():Void
	{
		// A description is the user's own text, so "&" and "<" in it must not break Info.plist
		fixture.target = MAC;
		output.update(escapedProject("mac"));

		var plist = Plist.parse(output.read("bin/MyApplication.app/Contents/Info.plist"));
		Assert.equals("Scans the code & the <label>", plist.get("NSCameraUsageDescription"));
		Assert.equals("Hears \"you\" & me", plist.get("NSMicrophoneUsageDescription"));
	}

	public function testIOSUsageDescriptionsAreEscaped():Void
	{
		fixture.target = IOS;
		output.update(escapedProject("ios"));

		var plist = Plist.parse(output.read("MyApplication/MyApplication-Info.plist"));
		Assert.equals("Scans the code & the <label>", plist.get("NSCameraUsageDescription"));
		Assert.equals("Hears \"you\" & me", plist.get("NSMicrophoneUsageDescription"));
	}

	// iOS asks for the location only with NSLocationWhenInUseUsageDescription, and gives an application without it none
	public function testIOSLocationDescriptionReachesInfoPlist():Void
	{
		fixture.target = IOS;
		output.update(locationProject("ios", "Finds players near you &amp; the &lt;arena&gt;"));

		var plist = Plist.parse(output.read("MyApplication/MyApplication-Info.plist"));
		Assert.equals("Finds players near you & the <arena>", plist.get("NSLocationWhenInUseUsageDescription"));
		Assert.isFalse(plist.exists("NSCameraUsageDescription"));
	}

	// macOS 10.15 and later read NSLocationWhenInUseUsageDescription, and earlier versions NSLocationUsageDescription
	public function testMacLocationDescriptionReachesInfoPlist():Void
	{
		fixture.target = MAC;
		output.update(locationProject("mac", "Finds players near you &amp; the &lt;arena&gt;"));

		var plist = Plist.parse(output.read("bin/MyApplication.app/Contents/Info.plist"));
		Assert.equals("Finds players near you & the <arena>", plist.get("NSLocationWhenInUseUsageDescription"));
		Assert.equals("Finds players near you & the <arena>", plist.get("NSLocationUsageDescription"));
	}

	public function testIOSInfoPlistHasNoLocationDescriptionUnlessGiven():Void
	{
		fixture.target = IOS;
		output.update(project("ios"));

		var plist = Plist.parse(output.read("MyApplication/MyApplication-Info.plist"));
		Assert.isFalse(plist.exists("NSLocationWhenInUseUsageDescription"));
	}

	public function testMacInfoPlistHasNoLocationDescriptionUnlessGiven():Void
	{
		fixture.target = MAC;
		output.update(project("mac"));

		var plist = Plist.parse(output.read("bin/MyApplication.app/Contents/Info.plist"));
		Assert.isFalse(plist.exists("NSLocationWhenInUseUsageDescription"));
		Assert.isFalse(plist.exists("NSLocationUsageDescription"));
	}

	// App Store Connect asks an application that links CoreLocation's authorization calls to say why it reads the
	// location, so Lime finds CoreLocation as it runs, and an iOS application links it only when it reads the location
	public function testIOSLinksCoreLocationOnlyForTheLocation():Void
	{
		fixture.target = IOS;
		output.update(project("ios"));
		Assert.equals(-1, output.read("MyApplication.xcodeproj/project.pbxproj").indexOf("CoreLocation.framework"),
			"an application that doesn't read the location links CoreLocation");

		output.update(locationProject("ios", "Finds players near you"));
		Assert.isTrue(output.read("MyApplication.xcodeproj/project.pbxproj").indexOf("CoreLocation.framework in Frameworks") > -1,
			"an application that reads the location doesn't link CoreLocation");
	}

	// The title went into the Apple templates as it was, so "&" or "<" made Info.plist invalid XML, and
	// a quote, a backslash or "*/" broke the strings and comments of the Xcode project (#2608)
	public function testATitleWithSpecialCharactersKeepsMacInfoPlistValid():Void
	{
		fixture.target = MAC;
		output.update(titledProject());

		var plist = parsePlist("bin/MyApplication.app/Contents/Info.plist");
		if (plist != null) Assert.equals(TITLE, plist.get("CFBundleName"));
	}

	public function testATitleWithSpecialCharactersKeepsTheIOSProjectValid():Void
	{
		fixture.target = IOS;
		output.update(titledProject());

		var plist = parsePlist("MyApplication/MyApplication-Info.plist");
		if (plist != null) Assert.equals(TITLE, plist.get("CFBundleDisplayName"));

		assertXcodeProjectKeepsTheTitle(output.read("MyApplication.xcodeproj/project.pbxproj"));
	}

	public function testATitleWithSpecialCharactersKeepsTheTVOSProjectValid():Void
	{
		fixture.target = TVOS;
		output.update(titledProject());

		var plist = parsePlist("MyApplication/MyApplication-Info.plist");
		if (plist != null) Assert.equals(TITLE, plist.get("CFBundleDisplayName"));

		assertXcodeProjectKeepsTheTitle(output.read("MyApplication.xcodeproj/project.pbxproj"));
	}

	// A library that an application opens by itself, as Lime opens MoltenVK for a Vulkan window, is copied into the
	// bundle's Frameworks folder, from the folder for the build's architecture, where a .dylib dependency did nothing
	public function testMacDylibDependenciesFromTheIntelFolderGoInFrameworks():Void
	{
		Assert.equals("x86_64", frameworksDylib(lime.tools.Architecture.X64));
	}

	public function testMacDylibDependenciesFromTheAppleSiliconFolderGoInFrameworks():Void
	{
		Assert.equals("arm64", frameworksDylib(lime.tools.Architecture.ARM64));
	}

	/** What the bundle's Frameworks folder holds for a library given for each architecture, built for `architecture` **/
	private function frameworksDylib(architecture:lime.tools.Architecture):String
	{
		fixture.target = MAC;
		fixture.write("ndll/Mac64/libExample.dylib", "x86_64");
		fixture.write("ndll/MacArm64/libExample.dylib", "arm64");

		output.update('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<dependency path="ndll/Mac64/libExample.dylib" />
			<dependency path="ndll/MacArm64/libExample.dylib" />
			<dependency path="ndll/Mac64/libMissing.dylib" />
			<dependency path="ndll/MacArm64/libMissing.dylib" />
		</project>', function(project) project.architectures = [architecture]);

		// A library that isn't there is left out, as it is on Linux
		Assert.isFalse(output.exists("bin/MyApplication.app/Contents/Frameworks/libMissing.dylib"));
		return output.exists("bin/MyApplication.app/Contents/Frameworks/libExample.dylib") ? output.read("bin/MyApplication.app/Contents/Frameworks/libExample.dylib") : null;
	}

	// A framework is copied into the bundle's Frameworks folder as the folder it is, with what it holds, as a .dylib
	// dependency is copied there, where macOS builds left a .framework dependency out, so a macOS application had no
	// way to bundle one (#1693). A framework holds each architecture it is built for, so it is taken from any folder,
	// as on iOS. One that isn't there, and a system framework given by name, put nothing there
	public function testMacFrameworkDependenciesGoInFrameworksWithTheirContents():Void
	{
		fixture.target = MAC;
		fixture.write("Frameworks/Example.framework/Example", "universal");
		fixture.write("Frameworks/Example.framework/Resources/Info.plist", "<plist />");

		output.update('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<dependency path="Frameworks/Example.framework" />
			<dependency path="Frameworks/Missing.framework" />
			<dependency name="Metal.framework" />
		</project>');

		Assert.isTrue(output.exists(FRAMEWORKS + "Example.framework") && FileSystem.isDirectory(output.path(FRAMEWORKS + "Example.framework")),
			"Example.framework isn't a folder in the bundle's Frameworks folder");
		Assert.equals("universal", bundled("Example.framework/Example"));
		Assert.equals("<plist />", bundled("Example.framework/Resources/Info.plist"));
		Assert.isFalse(output.exists(FRAMEWORKS + "Missing.framework"));
		Assert.isFalse(output.exists(FRAMEWORKS + "Metal.framework"));
	}

	// A framework given for each architecture, in the Mac64 and MacArm64 folders, is taken from the folder for the
	// build's architecture, as a .dylib is, and the other's files don't join it (#1693)
	public function testMacFrameworkDependenciesFromTheIntelFolderGoInFrameworks():Void
	{
		Assert.equals("x86_64", frameworksFramework(lime.tools.Architecture.X64, "Mac64", "MacArm64"));
	}

	public function testMacFrameworkDependenciesFromTheAppleSiliconFolderGoInFrameworks():Void
	{
		Assert.equals("arm64", frameworksFramework(lime.tools.Architecture.ARM64, "MacArm64", "Mac64"));
	}

	// A macOS framework keeps its files in Versions/A, and Versions/Current and the framework's own top-level names
	// are links into it. They are copied as links, where a copy that follows them holds the framework's files more
	// than once, which codesign doesn't take as a framework (#1693). Windows makes no links without an
	// administrator, so this runs on macOS and Linux
	public function testAMacFrameworkKeepsItsLinks():Void
	{
		if (System.hostPlatform == WINDOWS)
		{
			Assert.pass("Links aren't made on Windows");
			return;
		}

		fixture.target = MAC;
		if (!writeVersionedFramework("Versioned")) return;

		var withFramework = '<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<dependency path="Frameworks/Versioned.framework" />
		</project>';

		// Every build after the first updates over the copy the one before made
		output.update(withFramework);
		output.update(withFramework);

		Assert.isFalse(output.exists(FRAMEWORKS + "Versioned.framework/Versioned.framework"), "the second update copied the framework into the first one's copy");
		Assert.equals("binary", bundled("Versioned.framework/Versions/A/Versioned"));
		Assert.isNull(readLink("Versioned.framework/Versions/A"), "Versions/A is a link");
		Assert.equals("A", readLink("Versioned.framework/Versions/Current"));
		Assert.equals("Versions/Current/Versioned", readLink("Versioned.framework/Versioned"));
		Assert.equals("Versions/Current/Resources", readLink("Versioned.framework/Resources"));
	}

	// A framework copied into the bundle is one of the files the tools keep track of, as a .dylib is, so a later
	// update leaves it, and it goes once the project no longer gives it, rather than staying in every build after
	// (#1693). The whole of it goes: removed file by file, its folders would stay, and on macOS and Linux its links,
	// to folders and, once what they lead to was gone, to nothing, a shell codesign may refuse. Where the host makes
	// links, the framework has them, as macOS lays one out
	public function testAMacFrameworkTheProjectNoLongerGivesLeavesTheBundle():Void
	{
		fixture.target = MAC;

		if (System.hostPlatform == WINDOWS)
		{
			fixture.write("Frameworks/Example.framework/Example", "binary");
			fixture.write("Frameworks/Example.framework/Resources/Info.plist", "<plist />");
		}
		else if (!writeVersionedFramework("Example"))
		{
			return;
		}

		var withFramework = '<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<dependency path="Frameworks/Example.framework" />
		</project>';

		output.update(withFramework);
		output.update(withFramework);
		Assert.equals("binary", bundled("Example.framework/Example"), "the framework isn't in the bundle after a second update");

		output.update('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
		</project>');
		Assert.isFalse(output.exists(FRAMEWORKS + "Example.framework/Example"), "the framework's binary stayed in the bundle");
		Assert.isFalse(output.exists(FRAMEWORKS + "Example.framework"), "the framework's folder stayed in the bundle");
	}

	/**
		Writes a framework in the fixture's Frameworks folder as macOS lays one out, with its files in `Versions/A`, and
		`Versions/Current` and its own top-level names links into it. False where a link couldn't be made
	**/
	private function writeVersionedFramework(name:String):Bool
	{
		fixture.write("Frameworks/" + name + ".framework/Versions/A/" + name, "binary");
		fixture.write("Frameworks/" + name + ".framework/Versions/A/Resources/Info.plist", "<plist />");
		linked = true;

		for (link in [
			["A", "Versions/Current"],
			["Versions/Current/" + name, name],
			["Versions/Current/Resources", "Resources"]
		])
		{
			var path = fixture.directory + "/Frameworks/" + name + ".framework/" + link[1];
			if (Sys.command("ln", ["-s", link[0], path]) != 0)
			{
				Assert.fail("The fixture's link " + link[1] + " wasn't made");
				return false;
			}
		}

		return true;
	}

	/**
		The binary of the framework that the bundle's Frameworks folder holds for one given in the `folder` and
		`otherFolder` folders, built for `architecture`, which is `folder`'s
	**/
	private function frameworksFramework(architecture:lime.tools.Architecture, folder:String, otherFolder:String):String
	{
		fixture.target = MAC;

		for (name in [folder, otherFolder])
		{
			fixture.write("ndll/" + name + "/Example.framework/Example", name == "Mac64" ? "x86_64" : "arm64");
			fixture.write("ndll/" + name + "/Example.framework/Resources/" + name + ".txt", name);
		}

		// The other architecture's framework is given last, so one copied after the build's own would be the one left
		output.update('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<dependency path="ndll/' + folder + '/Example.framework" />
			<dependency path="ndll/' + otherFolder + '/Example.framework" />
		</project>', function(project) project.architectures = [architecture]);

		Assert.equals(folder, bundled("Example.framework/Resources/" + folder + ".txt"));
		Assert.isFalse(output.exists(FRAMEWORKS + "Example.framework/Resources/" + otherFolder + ".txt"), "the " + otherFolder + " framework's files were copied too");
		return bundled("Example.framework/Example");
	}

	/** What a file in the bundle's Frameworks folder holds, or null where it isn't there **/
	private function bundled(file:String):String
	{
		return output.exists(FRAMEWORKS + file) ? output.read(FRAMEWORKS + file) : null;
	}

	/** Where a link in the bundle's Frameworks folder points, or null where it isn't a link **/
	private function readLink(file:String):String
	{
		var process = new sys.io.Process("readlink", [output.path(FRAMEWORKS + file)]);
		var target = StringTools.trim(process.stdout.readAll().toString());
		var code = process.exitCode();
		process.close();
		return code == 0 ? target : null;
	}

	private function parsePlist(file:String):Map<String, Dynamic>
	{
		try
		{
			return Plist.parse(output.read(file));
		}
		catch (e:Dynamic)
		{
			Assert.fail(file + " isn't valid: " + e);
			return null;
		}
	}

	// The product's name is a quoted string in the Xcode project, and its file reference is named in a
	// comment, which must not end before the reference does
	private static function assertXcodeProjectKeepsTheTitle(project:String, ?pos:haxe.PosInfos):Void
	{
		Assert.equals(TITLE, pbxString(project, "productName = "), "productName", pos);
		Assert.equals(TITLE + ".app", pbxString(project, "path = "), "the application's path", pos);

		var reference = project.indexOf("1D6058910D05DD3D006BFB54 /* ");
		Assert.isTrue(reference > -1, "the project has no file reference for the application", pos);
		if (reference == -1) return;

		var end = project.indexOf("*/", reference);
		var rest = project.substr(end + 2, " = {isa = PBXFileReference".length);
		Assert.equals(" = {isa = PBXFileReference", rest, "the comment naming the application ends early", pos);
	}

	// The value of the quoted string after `prefix`, read as Xcode reads one, or null where what follows
	// isn't one string ended by ";"
	private static function pbxString(project:String, prefix:String):String
	{
		var start = project.indexOf(prefix + "\"");
		if (start == -1) return null;

		var i = start + prefix.length + 1;
		var value = new StringBuf();

		while (i < project.length)
		{
			var char = project.charAt(i++);

			if (char == "\\")
			{
				value.add(project.charAt(i++));
			}
			else if (char == "\"")
			{
				return project.charAt(i) == ";" ? value.toString() : null;
			}
			else
			{
				value.add(char);
			}
		}

		return null;
	}

	private static function titledProject():String
	{
		return '<project>
			<meta title="Tom &amp; Jerry &lt;&quot;Space&quot;&gt; */ C:\\Games" package="com.example.app" />
			<app main="Main" file="MyApplication" />
		</project>';
	}

	private static function escapedProject(platform:String):String
	{
		return '<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<config:' + platform + ' camera-usage-description="Scans the code &amp; the &lt;label&gt;"'
			+ ' microphone-usage-description="Hears &quot;you&quot; &amp; me" />
		</project>';
	}

	private static function locationProject(platform:String, description:String):String
	{
		return '<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<config:' + platform + ' location-usage-description="' + description + '" />
		</project>';
	}

	private static function project(platform:String):String
	{
		var config = platform == null ? "" : '<config:' + platform + ' camera-usage-description="Shows you in the video call"'
			+ ' microphone-usage-description="Hears you in the video call" />';

		return '<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			' + config + '
		</project>';
	}
}
