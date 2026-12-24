import lime.tools.Architecture;
import lime.tools.AssetType;
import utest.Assert;
import utest.Test;

/**
	`<icon />`, `<architecture />`, `<dependency />`, `<ndll />`, `<module />` and `<template />`,
	from Lime's XML format documentation and the 8.4.0 changelog ("Fixed Android architecture
	parsing for x86_64 and x86_32"), and `HXProject.clone()` of what they set.
**/
class ProjectElementsTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// <icon path="icon.png" size="64" />
	public function testIconWithASizeIsSquare():Void
	{
		var project = fixture.parse('<project>
			<icon path="icon.png" size="64" />
		</project>');

		Assert.equals(1, project.icons.length);
		Assert.equals("icon.png", project.icons[0].path);
		Assert.equals(64, project.icons[0].size);
		Assert.equals(64, project.icons[0].width);
		Assert.equals(64, project.icons[0].height);
	}

	// <icon path="icon.png" width="96" height="96" />
	public function testIconWithAWidthAndHeight():Void
	{
		var project = fixture.parse('<project>
			<icon path="icon.png" width="96" height="96" />
		</project>');

		Assert.equals(96, project.icons[0].width);
		Assert.equals(96, project.icons[0].height);
	}

	// <icon path="icon.svg" />, which is resized to every size
	public function testIconWithoutASizeHasNone():Void
	{
		var project = fixture.parse('<project>
			<icon path="icon.svg" />
		</project>');

		Assert.equals("icon.svg", project.icons[0].path);
		Assert.equals(0, project.icons[0].size);
		Assert.equals(0, project.icons[0].width);
		Assert.equals(0, project.icons[0].height);
	}

	public function testEveryIconIsKept():Void
	{
		var project = fixture.parse('<project>
			<icon path="icon-16.png" size="16" />
			<icon path="icon-32.png" size="32" />
			<icon path="icon.svg" />
			<icon path="icon-ios.png" size="180" if="ios" />
		</project>');

		Fixture.assertSame(["icon-16.png", "icon-32.png", "icon.svg"], [for (icon in project.icons) icon.path]);
	}

	// <architecture name="armv6" exclude="armv7" if="android" />
	public function testArchitectureSetsAndExcludes():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<architecture name="armv6" exclude="armv7" if="android" />
		</project>');

		Fixture.assertSame([Architecture.ARMV6], project.architectures);
		Fixture.assertSame([Architecture.ARMV7], project.excludeArchitectures);
	}

	// "such as arm64, armv7, x86, or x64"
	public function testArchitectureNames():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<architecture name="armv7" />
			<architecture name="arm64" />
			<architecture name="x86" />
			<architecture name="x64" />
		</project>');

		Fixture.assertSame([Architecture.ARMV7, Architecture.ARM64, Architecture.X86, Architecture.X64], project.architectures);
	}

	// CHANGELOG 8.4.0: "Fixed Android architecture parsing for x86_64 and x86_32"
	public function testX86_64AndX86_32AreAndroidArchitectures():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<architecture name="x86_64" />
			<architecture name="x86_32" />
		</project>');

		Fixture.assertSame([Architecture.X64, Architecture.X86], project.architectures);
	}

	public function testX86_64CanBeExcluded():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<architecture exclude="x86_64" />
			<architecture exclude="x86_32" />
		</project>');

		Fixture.assertSame([Architecture.X64, Architecture.X86], project.excludeArchitectures);
		Fixture.assertSame([], project.architectures);
	}

	public function testAnArchitectureIsAddedOnce():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<architecture name="x64" />
			<architecture name="x86_64" />
			<architecture name="arm64" />
			<architecture name="ARM64" />
		</project>');

		Fixture.assertSame([Architecture.X64, Architecture.ARM64], project.architectures);
	}

	// <dependency name="GameKit.framework" if="ios" />
	public function testDependencyNamesAFramework():Void
	{
		fixture.target = IOS;

		var project = fixture.parse('<project>
			<dependency name="GameKit.framework" if="ios" />
		</project>');

		Assert.equals(1, project.dependencies.length);
		Assert.equals("GameKit.framework", project.dependencies[0].name);
	}

	// <dependency name="example-sdk" path="dependencies/android/example-sdk" if="android" />
	public function testDependencyWithAPath():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<dependency name="example-sdk" path="dependencies/android/example-sdk" if="android" />
			<dependency name="GameKit.framework" if="ios" />
		</project>');

		Assert.equals(1, project.dependencies.length);
		Assert.equals("example-sdk", project.dependencies[0].name);
		Assert.equals("dependencies/android/example-sdk", project.dependencies[0].path);
	}

	// "If you define the same value more than once, the last definition will be used."
	public function testRepeatedDependencyUsesTheLastDefinition():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<dependency name="example-sdk" path="old/example-sdk" />
			<dependency name="example-sdk" path="new/example-sdk" />
		</project>');

		Assert.equals(1, project.dependencies.length);
		Assert.equals("new/example-sdk", project.dependencies[0].path);
	}

	// <ndll name="std" haxelib="hxcpp" />
	public function testNdllNamesItsHaxelib():Void
	{
		var project = fixture.parse('<project>
			<ndll name="std" haxelib="hxcpp" />
		</project>');

		Assert.equals(1, project.ndlls.length);
		Assert.equals("std", project.ndlls[0].name);
		Assert.equals("hxcpp", project.ndlls[0].haxelib.name);
	}

	// <module /> is undocumented ("More to come."); these follow the fields of ModuleData
	public function testModuleCollectsItsClassesAndFlags():Void
	{
		fixture.write("modsrc/pkg/Foo.hx", "package pkg; class Foo {}");

		var project = fixture.parse('<project>
			<module name="extras" source="modsrc">
				<class name="extra.Manual" />
				<haxedef name="EXTRA" value="1" />
				<haxeflag name="-dce" value="full" />
				<include type="extra.Kept" />
				<exclude type="extra.Dropped" />
				<class name="extra.Skipped" if="never-set" />
			</module>
		</project>');

		var module = project.modules.get("extras");

		Assert.notNull(module);
		if (module != null)
		{
			Fixture.assertSame(["pkg.Foo", "extra.Manual"], module.classNames);
			Fixture.assertSame(["-cp modsrc", "-D EXTRA=1", "-dce full"], module.haxeflags);
			Fixture.assertSame(["extra.Kept"], module.includeTypes);
			Fixture.assertSame(["extra.Dropped"], module.excludeTypes);
		}
	}

	public function testModulesWithTheSameNameAreMerged():Void
	{
		var project = fixture.parse('<project>
			<module name="extras">
				<class name="extra.A" />
			</module>
			<module name="extras">
				<class name="extra.B" />
			</module>
		</project>');

		Fixture.assertSame(["extra.A", "extra.B"], project.modules.get("extras").classNames);
	}

	// <template path="templates" />
	public function testTemplateFolderIsATemplatePath():Void
	{
		fixture.write("templates/haxe/ApplicationMain.hx", "");

		var project = fixture.parse('<project>
			<template path="templates" />
		</project>');

		Assert.contains("templates", project.templatePaths);
	}

	// <template path="Assets/index.html" rename="index.php" />
	public function testTemplateFileCanBeRenamed():Void
	{
		fixture.write("Assets/index.html", "<html></html>");

		var project = fixture.parse('<project>
			<template path="Assets/index.html" rename="index.php" />
		</project>');

		Assert.equals(1, project.assets.length);
		Assert.equals(AssetType.TEMPLATE, project.assets[0].type);
		Assert.equals("Assets/index.html", project.assets[0].sourcePath);
		Assert.equals("index.php", project.assets[0].targetPath);
	}

	public function testCloneKeepsIconPriority():Void
	{
		var project = fixture.parse('<project>
			<icon path="icon.png" size="64" priority="2" />
		</project>');

		Assert.equals(2, project.icons[0].priority);
		Assert.equals(2, project.clone().icons[0].priority);
	}

	public function testCloneKeepsDependencyOptions():Void
	{
		fixture.target = HTML5;

		var project = fixture.parse('<project>
			<dependency path="lib/worker.js" embed="true" allow-web-workers="true" />
		</project>');

		var clone = project.clone().dependencies[0];

		Assert.equals(true, clone.embed);
		Assert.equals(true, clone.allowWebWorkers);
	}

	public function testCloneKeepsTheProjectFile():Void
	{
		var project = fixture.parse('<project />');

		Assert.equals("project.xml", project.projectFilePath);
		Assert.equals("project.xml", project.clone().projectFilePath);
	}

	// A size that isn't a number is left out with a warning, and the icon kept
	public function testAnIconWithAnInvalidSizeIsKeptWithoutIt():Void
	{
		var project = fixture.parse('<project>
			<icon path="one.png" size="big" priority="high" />
			<icon path="two.png" size="64" width="wide" height="tall" />
		</project>');

		Assert.equals(2, project.icons.length);
		Assert.equals(0, project.icons[0].size);
		Assert.equals(0, project.icons[0].width);
		Assert.equals(0, project.icons[0].height);
		Assert.equals(0, project.icons[0].priority);
		Assert.equals(64, project.icons[1].width);
		Assert.equals(64, project.icons[1].height);
	}

	// Older project files name a path with "name"
	public function testPathsCanBeGivenAsNames():Void
	{
		var project = fixture.parse('<project>
			<icon name="icon.png" />
			<source name="src" />
			<classpath name="more" />
			<templatePath name="templates" />
		</project>');

		Assert.equals("icon.png", project.icons[0].path);
		Fixture.assertSame(["src", "more"], project.sources);
		Assert.contains("templates", project.templatePaths);
	}

	public function testAnUnknownArchitectureIsIgnored():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<architecture name="toolstest" />
			<architecture exclude="toolstest" />
		</project>');

		Fixture.assertSame([], project.architectures);
		Fixture.assertSame([], project.excludeArchitectures);
	}

	// <dependency path="..." embed="true" force-load="true" allow-web-workers="true" />
	public function testDependencyOptions():Void
	{
		var project = fixture.parse('<project>
			<dependency path="lib/one.a" force-load="true" embed="true" />
			<dependency path="lib/two.js" allow-web-workers="true" />
			<dependency path="lib/three.a" force-load="false" />
		</project>');

		Assert.equals(3, project.dependencies.length);
		Assert.equals(true, project.dependencies[0].forceLoad);
		Assert.equals(true, project.dependencies[0].embed);
		Assert.isTrue(project.dependencies[0].allowWebWorkers != true);
		Assert.equals(true, project.dependencies[1].allowWebWorkers);
		Assert.isTrue(project.dependencies[1].forceLoad != true);
		Assert.isTrue(project.dependencies[2].forceLoad != true);
	}

	// A static library or DLL given by name is a file, found from the folder of the file that names it
	public function testADependencyNamedAsALibraryFileIsAPath():Void
	{
		fixture.write("native/extra.xml", '<project>
			<dependency name="libone.a" />
			<dependency name="two.dll" />
			<dependency name="three.framework" />
		</project>');

		var project = fixture.parse('<project>
			<include path="native/extra.xml" />
		</project>');

		Fixture.assertSame(["native/libone.a", "native/two.dll", ""], [for (dependency in project.dependencies) dependency.path]);
		Fixture.assertSame(["", "", "three.framework"], [for (dependency in project.dependencies) dependency.name]);
	}

	// "If you define the same value more than once, the last definition will be used", and others are all used
	public function testADependencyIsReplacedByItsPathAlone():Void
	{
		var project = fixture.parse('<project>
			<dependency path="lib/one.a" />
			<dependency path="lib/two.a" />
			<dependency name="GameKit.framework" />
			<dependency name="StoreKit.framework" />
			<dependency path="lib/one.a" force-load="true" />
		</project>');

		Fixture.assertSame(["lib/two.a", "GameKit.framework", "StoreKit.framework", "lib/one.a"], [
			for (dependency in project.dependencies) dependency.name != "" ? dependency.name : dependency.path
		]);
		Assert.equals(true, project.dependencies[3].forceLoad);
	}

	// type links it statically or not, which is otherwise the target's choice, register="false" leaves out its
	// registration, and dir is where in the haxelib its binaries are
	public function testNdllOptions():Void
	{
		var project = fixture.parse('<project>
			<ndll name="plain" />
			<ndll name="static" type="static" register="false" dir="native" />
			<ndll name="dynamic" type="Dynamic" register="true" />
		</project>');

		Assert.isNull(project.ndlls[0].staticLink);
		Assert.isTrue(project.ndlls[0].registerStatics);
		Assert.isNull(project.ndlls[0].subdirectory);
		Assert.isNull(project.ndlls[0].haxelib);

		Assert.equals(true, project.ndlls[1].staticLink);
		Assert.isFalse(project.ndlls[1].registerStatics);
		Assert.equals("native", project.ndlls[1].subdirectory);

		Assert.equals(false, project.ndlls[2].staticLink);
		Assert.isTrue(project.ndlls[2].registerStatics);
	}

	// std, regexp and zlib are hxcpp's own, or those of the library <config:cpp buildLibrary="" /> names
	public function testTheStandardNdllsAreTheBuildLibrarys():Void
	{
		var project = fixture.parse('<project>
			<ndll name="std" />
			<ndll name="regexp" />
			<ndll name="zlib" />
			<ndll name="other" />
			<ndll name="std" haxelib="toolstest-owner" />
			<config:cpp buildLibrary="toolstest-hxcpp" />
			<ndll name="zlib" />
		</project>');

		Fixture.assertSame(["hxcpp", "hxcpp", "hxcpp", null, "toolstest-owner", "toolstest-hxcpp"], [
			for (ndll in project.ndlls) ndll.haxelib != null ? ndll.haxelib.name : null
		]);
	}

	public function testHaxedefCanBeRemoved():Void
	{
		var project = fixture.parse('<project>
			<haxedef name="kept" value="1" />
			<haxedef name="removed" />
			<haxedef remove="removed" />
		</project>');

		Assert.equals("1", project.haxedefs.get("kept"));
		Assert.isFalse(project.haxedefs.exists("removed"));
	}

	// <library name="..." />, and what it is without each attribute
	public function testLibraryAttributes():Void
	{
		var project = fixture.parse('<project>
			<library name="plain" />
			<library path="libs/shapes.swf" />
			<library path="libs/shapes.swf" name="named" id="identified" type="swf" embed="false" preload="true" generate="true" prefix="Shapes" />
		</project>');

		Assert.equals(3, project.libraries.length);

		var plain = project.libraries[0];
		Assert.equals("plain", plain.name);
		Assert.isNull(plain.sourcePath);
		Assert.isNull(plain.type);
		Assert.isNull(plain.embed);
		// "These are not preloaded by default"
		Assert.equals(false, plain.preload);
		Assert.equals(false, plain.generate);
		Assert.equals("", plain.prefix);

		// Without a name, a library has that of its file
		Assert.equals("shapes", project.libraries[1].name);
		Assert.equals("libs/shapes.swf", project.libraries[1].sourcePath);

		var full = project.libraries[2];
		Assert.equals("identified", full.name);
		Assert.equals("swf", full.type);
		Assert.equals(false, full.embed);
		Assert.equals(true, full.preload);
		Assert.equals(true, full.generate);
		Assert.equals("Shapes", full.prefix);
	}

	// <library handler="..." type="..." /> says which haxelib reads a type of library, and adds no library
	public function testLibraryHandlers():Void
	{
		var project = fixture.parse('<project>
			<library handler="toolstest-swf" type="swf" />
			<library handler="toolstest-nothing" />
		</project>');

		Assert.equals("toolstest-swf", project.libraryHandlers.get("swf"));
		Assert.equals(0, project.libraries.length);
	}

	// <target name="customTarget" handler="yourHandler" />
	public function testTargetHandlers():Void
	{
		fixture.write("custom/extra.xml", '<project>
			<target name="by-path" path="platform" />
			<target name="by-handler" handler="toolstest-handler" />
			<target handler="toolstest-nothing" />
			<target path="nothing" />
		</project>');

		var project = fixture.parse('<project>
			<include path="custom/extra.xml" />
		</project>');

		Assert.equals("toolstest-handler", project.targetHandlers.get("by-handler"));
		Assert.equals("custom/platform", project.targetHandlers.get("by-path"));
		Assert.equals(2, [for (name in project.targetHandlers.keys()) name].length);
	}

	// <template path="..." haxelib="..." /> is a folder of that haxelib
	public function testTemplateFolderCanBeAHaxelibs():Void
	{
		var path = fixture.addHaxelib("toolstest-templates", "<project />", ["templates/readme.txt" => "readme"]);

		var project = fixture.parse('<project>
			<template path="templates" haxelib="toolstest-templates" />
		</project>');

		Assert.contains(hxp.Path.combine(path, "templates"), project.templatePaths);
	}

	// <module name="..." source="..." include="..." exclude="..." package="..." />
	public function testModuleSourcesAreFiltered():Void
	{
		for (name in ["Foo", "Bar", "Baz", "pkg/Deep"])
		{
			fixture.write("modsrc/" + name + ".hx", "");
		}

		var project = fixture.parse('<project>
			<module name="included" source="modsrc" include="Foo|Bar" />
			<module name="excluded" source="modsrc" exclude="Foo|pkg" />
			<module name="package" source="modsrc" package="pkg" />
			<module name="child">
				<source path="modsrc" include="Baz" />
			</module>
		</project>');

		var classes = function(module:String):Array<String>
		{
			var names = project.modules.get(module).classNames.copy();
			names.sort(Reflect.compare);
			return names;
		};

		Fixture.assertSame(["Bar", "Foo"], classes("included"));
		Fixture.assertSame(["Bar", "Baz"], classes("excluded"));
		Fixture.assertSame(["pkg.Deep"], classes("package"));
		Fixture.assertSame(["Baz"], classes("child"));
		Fixture.assertSame(["-cp modsrc"], project.modules.get("child").haxeflags);
	}

	public function testModuleClassesCanBeRemovedAndFlagsNeedNoValue():Void
	{
		var project = fixture.parse('<project>
			<module name="extras">
				<class name="extra.A" />
				<class name="extra.B" />
				<class remove="extra.A" />
				<haxedef name="EXTRA" />
				<haxeflag name="--no-traces" />
			</module>
		</project>');

		var module = project.modules.get("extras");
		Fixture.assertSame(["extra.B"], module.classNames);
		Fixture.assertSame(["-D EXTRA", "--no-traces"], module.haxeflags);
	}

	// <certificate path="to/certificate.crt" password="1234" alias="my-alias" alias-password="4321" />
	public function testCertificateIsTheKeystore():Void
	{
		var project = fixture.parse('<project>
			<certificate path="to/certificate.crt" type="jks" password="1234" alias="my-alias" alias-password="4321" />
		</project>');

		Assert.equals("to/certificate.crt", project.keystore.path);
		Assert.equals("jks", project.keystore.type);
		Assert.equals("1234", project.keystore.password);
		Assert.equals("my-alias", project.keystore.alias);
		Assert.equals("4321", project.keystore.aliasPassword);

		// "the alias_password attribute will default to the same value"
		project = fixture.parse('<project>
			<certificate path="to/certificate.crt" alias_password="4321" />
			<certificate password="1234" />
		</project>');

		Assert.equals("to/certificate.crt", project.keystore.path);
		Assert.equals("1234", project.keystore.password);
		Assert.equals("4321", project.keystore.aliasPassword);
	}

	// AIR signs with the certificate's type, wherever the project it is in was read from
	public function testACertificateKeepsItsType():Void
	{
		fixture.write("signing.xml", '<project>
			<certificate path="release.jks" type="jks" />
		</project>');

		var project = fixture.parse('<project>
			<certificate path="debug.p12" type="pkcs12" password="1234" />
			<include path="signing.xml" />
		</project>');

		Assert.equals("release.jks", project.keystore.path);
		Assert.equals("jks", project.keystore.type, "an included certificate's type was lost");
		Assert.equals("jks", project.clone().keystore.type, "a cloned project's certificate has no type");
	}

	// "iOS does not use a certificate path and password, but instead uses a team-id attribute", so there is no keystore
	public function testCertificateGivesTheAppleTeamAndIdentity():Void
	{
		var project = fixture.parse('<project>
			<set name="team" value="SK12FH34" />
			<certificate team-id="$${team}" identity="$${team} Developer" />
		</project>');

		Assert.isNull(project.keystore);

		for (target in ["ios", "tvos"])
		{
			Assert.equals("SK12FH34", project.config.getString(target + ".team-id"));
			Assert.equals("SK12FH34 Developer", project.config.getString(target + ".identity"));
		}

		project = fixture.parse('<project>
			<certificate path="to/certificate.crt" />
		</project>');
		Assert.isFalse(project.config.exists("ios.team-id"));
		Assert.isFalse(project.config.exists("ios.identity"));
	}

	// "every node in the project file format supports if and unless attributes"
	public function testCommandArgumentsHonourIfAndUnless():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<prebuild command="tool one">
				<arg>two</arg>
				<arg if="red">three</arg>
				<arg unless="red">four</arg>
			</prebuild>
			<postbuild cmd="tool" if="never-set" />
		</project>');

		Assert.equals(1, project.preBuildCallbacks.length);
		Assert.equals("tool", project.preBuildCallbacks[0].command);
		Fixture.assertSame(["one", "two", "three"], project.preBuildCallbacks[0].args);
		Assert.equals(0, project.postBuildCallbacks.length);
	}

	// A size that isn't a number is left out with a warning, as an icon's is
	public function testAStoryboardImagesetWithAnInvalidSizeIsKeptWithoutIt():Void
	{
		fixture.target = IOS;

		var project = fixture.parse('<project>
			<launchStoryboard template="splash.storyboard" assetsPath="Images/splash">
				<imageset name="splash.png" width="wide" height="tall" />
				<imageset name="sized.png" width="320" height="480" />
			</launchStoryboard>
		</project>');

		var images:Array<Dynamic> = cast project.launchStoryboard.assets;
		Assert.equals(2, images.length);
		Assert.equals("splash.png", images[0].name);
		Assert.equals(0, images[0].width);
		Assert.equals(0, images[0].height);
		Assert.equals(320, images[1].width);
		Assert.equals(480, images[1].height);
	}

	// A tag Lime doesn't know, such as another tool's, is no <config />
	public function testUnknownTagsAreIgnored():Void
	{
		var project = fixture.parse('<project>
			<toolstest value="1" deployment="2"><child /></toolstest>
		</project>');

		Assert.isFalse(project.config.exists("value"));
		Assert.isFalse(project.config.exists("deployment"));
		Assert.isFalse(project.config.exists("child"));
	}
}
