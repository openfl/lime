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

	// A library that an application opens by itself, as Lime opens ANGLE for an angle build, is copied into the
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
