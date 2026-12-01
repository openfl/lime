import utest.Assert;
import utest.Test;

/**
	What `lime update mac` and `lime update ios` write into Info.plist for the
	`<config:mac>` and `<config:ios>` usage descriptions, which macOS and iOS
	show when an application first opens the camera or microphone, and without
	which they end the application.
**/
class AppleOutputTest extends Test
{
	private static inline var TITLE = 'Tom & Jerry <"Space"> */ C:\\Games';

	private var fixture:Fixture;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("Main.hx", "class Main {}");
		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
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
