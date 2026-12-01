import hxp.Path;
import lime.tools.IOSHelper;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	The native builds `lime rebuild ios` and `lime rebuild tvos` run (#2749).

	tvOS's rebuild still ran a build for an "i386" simulator, which has never existed, and named
	no architecture for it. hxcpp then takes the host's: arm64 on an Apple silicon Mac, which
	defines HXCPP_ARM64 while the appletvsim toolchain compiles x86_64, and pixman's arm64 NEON
	assembly fails to compile. On an Intel Mac it built the x86_64 library a second time.

	Each platform gives the builds it runs from `getRebuildCommands()`, which `rebuild()` runs, so
	they are checked as they are made, whatever the code that makes them. Every build names one
	architecture, the one that goes with its platform: a device build an ARM one, an x86_64
	simulator build HXCPP_M64, and an arm64 simulator build HXCPP_ARM64 only where the hxcpp makes
	that simulator's libraries. libhxcpp makes them for iOS but not tvOS, whose appletvsim
	toolchain compiles x86_64 whatever is asked, so an arm64 tvOS simulator build past that gate
	would be this bug again on every host.

	tvOS's leftovers of the i386 simulator go with it: TVOSPlatform names "i386" nowhere, and an
	update copies each library its simulator links into the folder of its own architecture.
**/
class AppleRebuildTest extends Test
{
	private static var DEVICE_ARCHITECTURES = ["-DHXCPP_ARM64", "-DHXCPP_ARMV6", "-DHXCPP_ARMV7", "-DHXCPP_ARMV7S"];
	private static var ARCHITECTURES = ["-DHXCPP_M32", "-DHXCPP_M64", "-DHXCPP_ARM64", "-DHXCPP_ARMV6", "-DHXCPP_ARMV7", "-DHXCPP_ARMV7S"];

	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("Main.hx", "class Main {}");

		// libhxcpp's main makes arm64 simulator libraries for iOS only, hxcpp 4.3 none, and one that made them for
		// tvOS too would name .appletvsim-arm64
		fixture.addHaxelib("toolstest-oldhxcpp", "<project />", [
			"toolchain/finish-setup.xml" => '<xml><set name="LIBEXTRA" value=".iphonesim-64" if="iphonesim"/></xml>'
		]);
		fixture.addHaxelib("toolstest-newhxcpp", "<project />", [
			"toolchain/finish-setup.xml" => '<xml><set name="LIBEXTRA" value=".iphonesim-arm64" if="HXCPP_ARM64"/></xml>'
		]);
		fixture.addHaxelib("toolstest-tvhxcpp", "<project />", [
			"toolchain/finish-setup.xml" => '<xml><set name="LIBEXTRA" value=".iphonesim-arm64" if="HXCPP_ARM64"/>'
				+ '<set name="LIBEXTRA" value=".appletvsim-arm64" if="appletvsim HXCPP_ARM64"/></xml>'
		]);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// The gate the arm64 tvOS simulator build waits behind, both ways
	public function testTheArm64TVOSSimulatorIsBuiltOnlyWithAnHxcppThatMakesIt():Void
	{
		Assert.isFalse(IOSHelper.buildsArm64Simulator("toolstest-newhxcpp", true), "an hxcpp that makes arm64 simulator libraries for iOS only was taken to make tvOS's");
		Assert.isFalse(IOSHelper.buildsArm64Simulator("toolstest-oldhxcpp", true), "an hxcpp that makes no arm64 simulator libraries was taken to make tvOS's");
		Assert.isTrue(IOSHelper.buildsArm64Simulator("toolstest-tvhxcpp", true), "an hxcpp that makes arm64 tvOS simulator libraries wasn't taken to");
	}

	public function testEveryBuildOfTheTVOSRebuildNamesTheArchitectureOfItsPlatform():Void
	{
		for (hxcpp in ["toolstest-oldhxcpp", "toolstest-newhxcpp", "toolstest-tvhxcpp"])
		{
			var builds = rebuildCommands(TVOS, hxcpp);
			if (builds == null) return;

			var arm64Simulator = hxcpp == "toolstest-tvhxcpp";
			var with = " with " + hxcpp;

			for (build in builds)
			{
				var named = architecturesOf(build);
				var line = "[" + build.join(" ") + "]";
				if (named.length != 1)
				{
					Assert.fail("tvOS's rebuild runs " + line + with + ", which names "
						+ (named.length == 0 ? "no architecture, so hxcpp takes the host's" : named.join(" and ")));
				}
				else if (build.indexOf("-Dappletvos") > -1)
				{
					Assert.equals("-DHXCPP_ARM64", named[0], "the architecture of tvOS's device build " + line + with);
				}
				else if (build.indexOf("-Dappletvsim") > -1)
				{
					Assert.isTrue(named[0] == "-DHXCPP_M64" || (arm64Simulator && named[0] == "-DHXCPP_ARM64"),
						"tvOS's rebuild runs the simulator build " + line + with + ", whose appletvsim toolchain compiles x86_64");
				}
				else
				{
					Assert.fail("tvOS's rebuild runs " + line + with + ", which is for neither appletvos nor appletvsim");
				}
			}

			Assert.equals(1, count(builds, ["-Dappletvos", "-DHXCPP_ARM64"]), "tvOS device builds" + with);
			Assert.equals(1, count(builds, ["-Dappletvsim", "-DHXCPP_M64"]), "x86_64 tvOS simulator builds" + with);
			Assert.equals(arm64Simulator ? 1 : 0, count(builds, ["-Dappletvsim", "-DHXCPP_ARM64"]), "arm64 tvOS simulator builds" + with);
		}
	}

	public function testEveryBuildOfTheIOSRebuildNamesTheArchitectureOfItsPlatform():Void
	{
		for (hxcpp in ["toolstest-oldhxcpp", "toolstest-newhxcpp"])
		{
			var builds = rebuildCommands(IOS, hxcpp);
			if (builds == null) return;

			var arm64Simulator = hxcpp == "toolstest-newhxcpp";
			var with = " with " + hxcpp;

			for (build in builds)
			{
				var named = architecturesOf(build);
				var line = "[" + build.join(" ") + "]";
				if (named.length != 1)
				{
					Assert.fail("iOS's rebuild runs " + line + with + ", which names "
						+ (named.length == 0 ? "no architecture, so hxcpp takes the host's" : named.join(" and ")));
				}
				else if (build.indexOf("-Dsimulator") > -1)
				{
					Assert.isTrue(named[0] == "-DHXCPP_M64" || (arm64Simulator && named[0] == "-DHXCPP_ARM64"),
						"iOS's rebuild runs the simulator build " + line + with);
				}
				else
				{
					Assert.isTrue(DEVICE_ARCHITECTURES.indexOf(named[0]) > -1, "iOS's rebuild runs the device build " + line + with + ", for no ARM architecture");
				}
			}

			Assert.equals(1, count(builds, ["-Dsimulator", "-DHXCPP_M64"]), "x86_64 iOS simulator builds" + with);
			Assert.equals(arm64Simulator ? 1 : 0, count(builds, ["-Dsimulator", "-DHXCPP_ARM64"]), "arm64 iOS simulator builds" + with);
		}
	}

	// VALID_ARCHS named "i386", and the update copied a library for it, while no tvOS template reads the one and no
	// simulator runs the other
	public function testTVOSPlatformNamesNoI386Simulator():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "tools/platforms/TVOSPlatform.hx"));
		Assert.equals(-1, source.indexOf('"i386"'), "TVOSPlatform names \"i386\"");
	}

	// Each folder gets the library of its own architecture. The update made a lib/i386 folder for a library copied
	// from liblime.appletvsim.a, and the folders and the libraries' extensions are listed apart, so one left in either
	// list would put another architecture's library, or the device's, in lib/x86_64
	public function testATVOSUpdateCopiesEachSimulatorItsOwnLibrary():Void
	{
		fixture.target = TVOS;
		fixture.command = "update";
		fixture.addHaxelib("toolstest-extension", '<project><ndll name="toolstest-native" /></project>', [
			"ndll/AppleTV/libtoolstest-native.appletvos-64.a" => "device",
			"ndll/AppleTV/libtoolstest-native.appletvsim.a" => "i386 simulator",
			"ndll/AppleTV/libtoolstest-native.appletvsim-64.a" => "x86_64 simulator"
		]);

		var output = new PlatformFixture(fixture);
		output.update('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<haxelib name="toolstest-extension" />
		</project>');

		Assert.equals(1, output.project.ndlls.length, "the extension's ndll wasn't added");
		Assert.equals("device", library(output, "arm64"), "the library in lib/arm64");
		Assert.equals("x86_64 simulator", library(output, "x86_64"), "the library in lib/x86_64");
		Assert.isFalse(output.exists("MyApplication/lib/i386"), "the update made a folder for an i386 simulator's libraries");
	}

	/**
		The builds `lime rebuild <target>` runs, from the platform's `getRebuildCommands()`, with `hxcpp` as the
		build library. Called through reflection, so this class compiles before the method is there
	**/
	private function rebuildCommands(target:lime.tools.Platform, hxcpp:String):Array<Array<String>>
	{
		fixture.target = target;
		fixture.command = "rebuild";
		var project = fixture.parse('<project>
			<meta title="My Application" package="com.example.app" />
			<app main="Main" file="MyApplication" />
			<config:cpp buildLibrary="' + hxcpp + '" />
		</project>');

		var platform:Dynamic = target == TVOS ? new TVOSPlatform("rebuild", project, fixture.targetFlags) : new IOSPlatform("rebuild", project, fixture.targetFlags);
		var method = Reflect.field(platform, "getRebuildCommands");
		if (method == null || !Reflect.isFunction(method))
		{
			Assert.fail((target == TVOS ? "TVOSPlatform" : "IOSPlatform") + " has no getRebuildCommands():Array<Array<String>> giving the builds rebuild() runs");
			return null;
		}

		var builds:Array<Array<String>> = Reflect.callMethod(platform, method, []);
		Assert.isTrue(builds != null && builds.length > 0, (target == TVOS ? "tvOS's" : "iOS's") + " rebuild runs no build with " + hxcpp);
		return builds == null ? [] : builds;
	}

	private static function architecturesOf(build:Array<String>):Array<String>
	{
		return [for (define in build) if (ARCHITECTURES.indexOf(define) > -1 || StringTools.startsWith(define, "-DHXCPP_ARCH=")) define];
	}

	/** How many of `builds` have every one of `defines` **/
	private static function count(builds:Array<Array<String>>, defines:Array<String>):Int
	{
		return [for (build in builds) if (Lambda.foreach(defines, function(define) return build.indexOf(define) > -1)) build].length;
	}

	private static function library(output:PlatformFixture, architecture:String):String
	{
		var path = "MyApplication/lib/" + architecture + "/libtoolstest-native.a";
		return output.exists(path) ? output.read(path) : null;
	}
}
