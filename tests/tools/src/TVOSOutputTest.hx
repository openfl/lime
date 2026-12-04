import utest.Assert;
import utest.Test;

/**
	What `lime update tvos` writes from templates/tvos. tvOS has templates and platform code of its
	own, apart from iOS, so three iOS fixes of 8.4 have to be made for it too (#2613): leaving
	`get-task-allow` to the provisioning profile (#2478), the privacy manifest App Store Connect asks
	for (#2371), and libraries for the arm64 simulator of Apple silicon Macs (#2398). Each test here
	checks what the iOS test of the same name checks, in tvOS's files.
**/
class TVOSOutputTest extends Test
{
	private static inline var ENTITLEMENTS = "MyApplication/MyApplication-Entitlements.plist";
	private static inline var PRIVACY_MANIFEST = "MyApplication/PrivacyInfo.xcprivacy";
	private static inline var XCODE_PROJECT = "MyApplication.xcodeproj/project.pbxproj";

	private var fixture:Fixture;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = TVOS;
		fixture.write("Main.hx", "class Main {}");

		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// The tvOS entitlements set get-task-allow to true for every build, so no tvOS build could be
	// signed with a distribution profile
	public function testTheEntitlementsLeaveGetTaskAllowToTheProvisioningProfile():Void
	{
		for (build in ["release", "debug", "final"])
		{
			fixture.debug = build == "debug";
			if (build == "final") fixture.targetFlags.set("final", "") else fixture.targetFlags.remove("final");

			output.update(project());

			Assert.isTrue(output.exists(ENTITLEMENTS), "no entitlements were written for a " + build + " build");
			if (!output.exists(ENTITLEMENTS)) continue;

			var entitlements = Plist.parse(output.read(ENTITLEMENTS));
			Assert.isFalse(entitlements.exists("get-task-allow"), "get-task-allow in the entitlements of a " + build + " build");
		}
	}

	// App Store Connect asks tvOS applications for the same declarations as iOS ones
	public function testThePrivacyManifestDeclaresTheAPIsLimeUses():Void
	{
		output.update(project());

		Assert.isTrue(output.exists(PRIVACY_MANIFEST), "no privacy manifest was written");
		if (!output.exists(PRIVACY_MANIFEST)) return;

		var manifest = Plist.parse(output.read(PRIVACY_MANIFEST));
		Assert.equals(false, manifest.get("NSPrivacyTracking"));

		var types = new Map<String, Array<String>>();
		var accessed:Array<Dynamic> = manifest.get("NSPrivacyAccessedAPITypes");
		if (accessed != null)
		{
			for (entry in accessed)
			{
				var dict:Map<String, Dynamic> = entry;
				var reasons:Array<Dynamic> = dict.get("NSPrivacyAccessedAPITypeReasons");
				types.set(dict.get("NSPrivacyAccessedAPIType"), [for (reason in reasons) (reason : String)]);
			}
		}

		Fixture.assertSame(["35F9.1"], types.get("NSPrivacyAccessedAPICategorySystemBootTime"));
		Fixture.assertSame(["C617.1"], types.get("NSPrivacyAccessedAPICategoryFileTimestamp"));

		// It is copied into the application, as the Xcode project's resources
		var xcodeProject = output.read(XCODE_PROJECT);
		var start = xcodeProject.indexOf("/* Begin PBXResourcesBuildPhase section */");
		var end = xcodeProject.indexOf("/* End PBXResourcesBuildPhase section */");
		var phase = start > -1 && end > start ? xcodeProject.substring(start, end) : "";
		Assert.isTrue(phase.indexOf("PrivacyInfo.xcprivacy in Resources") > -1, "the privacy manifest is not among the application's resources");
	}

	// The tvOS simulator was built for x86_64 alone, so on an Apple silicon Mac it ran through
	// Rosetta. As on iOS, the arm64 simulator is a platform of its own, with libraries kept apart
	// from those of arm64 devices
	public function testArm64SimulatorLibrariesAreKeptApartFromArm64Devices():Void
	{
		output.update(project());

		var xcodeProject = output.read(XCODE_PROJECT);
		Assert.isTrue(xcodeProject.indexOf('"LIBRARY_SEARCH_PATHS[sdk=appletvsimulator*][arch=arm64]"') > -1, "the simulator has no arm64 library folder");
		Assert.isTrue(xcodeProject.indexOf('"LIBRARY_SEARCH_PATHS[sdk=appletvos*][arch=arm64]"') > -1, "arm64 devices don't name their SDK");
		Assert.equals(-1, xcodeProject.indexOf('"LIBRARY_SEARCH_PATHS[arch=arm64]"'), "arm64 has one library folder for devices and the simulator");

		var makefile = output.read("MyApplication/haxe/makefile");
		Assert.isTrue(makefile.indexOf("-D simulator -D HXCPP_ARM64") > -1, "the makefile doesn't build arm64 for the simulator");
		Assert.isTrue(makefile.indexOf("arm64-simulator") > -1, "the makefile gives the arm64 simulator no library folder of its own");
	}

	private static function project():String
	{
		return '<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
		</project>';
	}
}
