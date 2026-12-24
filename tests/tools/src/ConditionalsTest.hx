import hxp.Path;
import hxp.System;
import lime.tools.Platform;
import sys.FileSystem;
import utest.Assert;
import utest.Test;

/**
	`if`, `unless`, `<section>`, `<set>`, `<unset>`, `<define>`, `<undefine>` and `${...}`, as
	described under "Conditionals", "Build info" and "Duplicates" in Lime's XML format
	documentation: https://lime.openfl.org/docs/project-files/xml-format/
**/
class ConditionalsTest extends Test
{
	private static var defaultValues = [
		"mobile", "desktop", "web", "ios", "android", "windows", "mac", "linux", "html5", "cpp", "neko", "flash", "js"
	];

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

	// "spaces imply an “and” and vertical bars imply an “or”"
	public function testIfWithSpacesNeedsEveryValue():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="red-and-green" if="red green" />
			<set name="green" />
			<set name="red-and-green-later" if="red green" />
		</project>');

		Assert.isFalse(project.defines.exists("red-and-green"));
		Assert.isTrue(project.defines.exists("red-and-green-later"));
	}

	public function testIfWithBarsNeedsAnyValue():Void
	{
		var project = fixture.parse('<project>
			<set name="green" />
			<set name="red-or-green" if="red || green" />
			<set name="red-or-blue" if="red || blue" />
		</project>');

		Assert.isTrue(project.defines.exists("red-or-green"));
		Assert.isFalse(project.defines.exists("red-or-blue"));
	}

	public function testUnlessWithBarsExcludesTheNodeWhenAnyValueIsSet():Void
	{
		var project = fixture.parse('<project>
			<set name="green" />
			<set name="neither-red-nor-green" unless="red || green" />
			<set name="neither-red-nor-blue" unless="red || blue" />
		</project>');

		Assert.isFalse(project.defines.exists("neither-red-nor-green"));
		Assert.isTrue(project.defines.exists("neither-red-nor-blue"));
	}

	public function testUnlessWithSpacesExcludesTheNodeOnlyWhenEveryValueIsSet():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="not-red-and-green" unless="red green" />
			<set name="green" />
			<set name="not-red-and-green-later" unless="red green" />
		</project>');

		Assert.isTrue(project.defines.exists("not-red-and-green"));
		Assert.isFalse(project.defines.exists("not-red-and-green-later"));
	}

	// <window width="640" height="480" if="define define2" unless="define3 || define4" />
	public function testIfAndUnlessCombineOnOneNode():Void
	{
		fixture.defines.set("define", "");
		fixture.defines.set("define2", "");
		fixture.defines.set("define4", "");

		var project = fixture.parse('<project>
			<window width="640" height="480" if="define define2" unless="define3" />
			<window fps="30" if="define define2" unless="define3 || define4" />
		</project>');

		Assert.equals(640, project.window.width);
		Assert.equals(480, project.window.height);
		Assert.isFalse(Reflect.hasField(project.window, "fps"));
	}

	// "Values not found are treated as false"
	public function testValuesThatWereNeverSetAreFalse():Void
	{
		var project = fixture.parse('<project>
			<set name="saw-it" if="never-set" />
			<set name="did-not-see-it" unless="never-set" />
		</project>');

		Assert.isFalse(project.defines.exists("saw-it"));
		Assert.isTrue(project.defines.exists("did-not-see-it"));
	}

	// "lime test flash -Dblue"
	public function testCommandLineDefinesCanBeTested():Void
	{
		fixture.defines.set("blue", "");

		var project = fixture.parse('<project>
			<set name="is-blue" if="blue" />
		</project>');

		Assert.isTrue(project.defines.exists("is-blue"));
	}

	// "value is optional and is read back with ${}"
	public function testSetValueIsReadBackWithSubstitution():Void
	{
		var project = fixture.parse('<project>
			<set name="color" value="blue" />
			<set name="copy" value="$${color}" />
			<set name="saw-color" if="color" />
		</project>');

		Assert.equals("blue", project.defines.get("copy"));
		Assert.isTrue(project.defines.exists("saw-color"));
	}

	public function testSetWithoutAValueIsStillSet():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="saw-red" if="red" />
		</project>');

		Assert.isTrue(project.defines.exists("saw-red"));
	}

	public function testDefineValueIsReadBackWithSubstitution():Void
	{
		var project = fixture.parse('<project>
			<define name="color" value="blue" />
			<set name="copy" value="$${color}" />
			<set name="saw-color" if="color" />
		</project>');

		Assert.equals("blue", project.defines.get("copy"));
		Assert.isTrue(project.defines.exists("saw-color"));
	}

	// "Unsets a previously set value."
	public function testUnsetRemovesASetValue():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<unset name="red" />
			<set name="saw-red" if="red" />
		</project>');

		Assert.isFalse(project.defines.exists("red"));
		Assert.isFalse(project.defines.exists("saw-red"));
	}

	// <define /> values "will be available in Haxe and in templates"
	public function testDefineIsAvailableToHaxe():Void
	{
		var project = fixture.parse('<project>
			<define name="color" value="blue" />
			<define name="flag" />
		</project>');

		Assert.equals("blue", project.haxedefs.get("color"));
		Assert.isTrue(project.haxedefs.exists("flag"));
	}

	// <set /> values are for conditions and templates; only <define /> also reaches Haxe
	public function testSetIsNotPassedToHaxe():Void
	{
		var project = fixture.parse('<project>
			<set name="color" value="blue" />
		</project>');

		Assert.isFalse(project.haxedefs.exists("color"));
	}

	// "Unsets a previously defined flag."
	public function testUndefineRemovesADefinedFlag():Void
	{
		var project = fixture.parse('<project>
			<define name="flag" />
			<undefine name="flag" />
			<set name="saw-flag" if="flag" />
		</project>');

		Assert.isFalse(project.defines.exists("saw-flag"));
		Assert.isFalse(project.haxedefs.exists("flag"));
	}

	// "If you define the same value more than once, the last definition will be used."
	public function testTheLastDefinitionIsUsed():Void
	{
		var project = fixture.parse('<project>
			<define name="color" value="red" />
			<define name="color" value="blue" />
			<set name="shade" value="light" />
			<set name="shade" value="dark" />
			<set name="copy" value="$${color} $${shade}" />
		</project>');

		Assert.equals("blue dark", project.defines.get("copy"));
		Assert.equals("blue", project.haxedefs.get("color"));
	}

	// "These values will be available in templates using the syntax ::SET_CUSTOM_VALUE::. (Hyphens are converted to underscores.)"
	public function testSetValuesReachTemplatesAsSetNames():Void
	{
		var project = fixture.parse('<project>
			<set name="custom-value" value="hello" />
			<set name="custom-flag" />
		</project>');

		var context = project.templateContext;

		Assert.equals("hello", Reflect.field(context, "SET_CUSTOM_VALUE"));
		Assert.equals(true, Reflect.field(context, "SET_CUSTOM_FLAG"));
	}

	// "For templates, use the syntax ::DEFINE_CUSTOM_VALUE::. Hyphens are converted to underscores in both cases."
	public function testDefineValuesReachTemplatesAsDefineNames():Void
	{
		var project = fixture.parse('<project>
			<define name="custom-value" value="hello" />
		</project>');

		var context = project.templateContext;

		Assert.equals("hello", Reflect.field(context, "DEFINE_CUSTOM_VALUE"));
		Assert.contains("-D custom-value=hello", (context.HAXE_FLAGS : String).split("\n"));
	}

	// "Here are some of the default values: mobile, desktop or web / ios, android, windows, mac, linux or html5 / cpp, neko, flash or js"
	public function testDefaultValuesForAndroid():Void
	{
		Fixture.assertSame(["mobile", "android", "cpp"], defaultValuesFor(ANDROID));
	}

	public function testDefaultValuesForIos():Void
	{
		Fixture.assertSame(["mobile", "ios", "cpp"], defaultValuesFor(IOS));
	}

	public function testDefaultValuesForHtml5():Void
	{
		Fixture.assertSame(["web", "html5", "js"], defaultValuesFor(HTML5));
	}

	public function testDefaultValuesForFlash():Void
	{
		Fixture.assertSame(["web", "flash"], defaultValuesFor(FLASH));
	}

	public function testDefaultValuesForNativeDesktop():Void
	{
		var host:Platform = System.hostPlatform;
		Fixture.assertSame(["desktop", Std.string(host), "cpp"], defaultValuesFor(host));
	}

	public function testDefaultValuesForNekoDesktop():Void
	{
		var host:Platform = System.hostPlatform;
		Fixture.assertSame(["desktop", Std.string(host), "neko"], defaultValuesFor(host, ["neko" => ""]));
	}

	// "The <section /> tag is used to group other tags together."
	public function testSectionAppliesItsChildrenWhenItsConditionHolds():Void
	{
		fixture.target = HTML5;

		var project = fixture.parse('<project>
			<section if="html5">
				<source path="extra/src/html5" />
			</section>
		</project>');

		Assert.contains("extra/src/html5", project.sources);
	}

	public function testSectionSkipsItsChildrenWhenItsConditionFails():Void
	{
		fixture.target = ANDROID;

		var project = fixture.parse('<project>
			<section if="html5">
				<source path="extra/src/html5" />
			</section>
			<section unless="android">
				<source path="extra/src/other" />
			</section>
		</project>');

		Assert.notContains("extra/src/html5", project.sources);
		Assert.notContains("extra/src/other", project.sources);
	}

	public function testSectionsCanBeNested():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<section if="red">
				<set name="only-red" />
				<section if="green">
					<set name="red-and-green" />
				</section>
				<section unless="green">
					<set name="red-not-green" />
				</section>
			</section>
		</project>');

		Assert.isTrue(project.defines.exists("only-red"));
		Assert.isFalse(project.defines.exists("red-and-green"));
		Assert.isTrue(project.defines.exists("red-not-green"));
	}

	// <set name="buildOrTest" if="${project.command == build} || ${project.command == test}" />
	public function testBuildInfoComparisonsWorkInConditions():Void
	{
		var xml = '<project>
			<set name="buildOrTest" if="$${project.command == build} || $${project.command == test}" />
		</project>';

		fixture.command = "test";
		Assert.isTrue(fixture.parse(xml).defines.exists("buildOrTest"));

		fixture.command = "update";
		Assert.isFalse(fixture.parse(xml).defines.exists("buildOrTest"));
	}

	// Conditions read as Haxe's #if reads them: && is "and", ! is "not", and parentheses group
	public function testConditionsTakeAndNotAndParentheses():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="red-and-red" if="red &amp;&amp; red" />
			<set name="red-and-green" if="red &amp;&amp; green" />
			<set name="not-green" if="!green" />
			<set name="not-red" if="!red" />
			<set name="red-or-green" if="(red || green)" />
			<set name="not-both" if="!(red green)" />
			<set name="grouped" if="(green || red) &amp;&amp; !green" />
			<set name="single-bar" if="green | red" />
			<set name="no-spaces" if="!green&amp;&amp;(red||green)" />
		</project>');

		Assert.isTrue(project.defines.exists("red-and-red"));
		Assert.isFalse(project.defines.exists("red-and-green"));
		Assert.isTrue(project.defines.exists("not-green"));
		Assert.isFalse(project.defines.exists("not-red"));
		Assert.isTrue(project.defines.exists("red-or-green"));
		Assert.isTrue(project.defines.exists("not-both"));
		Assert.isTrue(project.defines.exists("grouped"));
		Assert.isTrue(project.defines.exists("single-bar"));
		Assert.isTrue(project.defines.exists("no-spaces"));
	}

	// "And" comes before "or", as in Haxe: "red || green blue" is "red || (green blue)"
	public function testAndComesBeforeOr():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="spaces" if="red || green blue" />
			<set name="ands" if="green &amp;&amp; blue || red" />
			<set name="grouped" if="(red || green) blue" />
		</project>');

		Assert.isTrue(project.defines.exists("spaces"));
		Assert.isTrue(project.defines.exists("ands"));
		Assert.isFalse(project.defines.exists("grouped"));
	}

	public function testUnlessTakesTheSameConditions():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="unless-not-green" unless="!green" />
			<set name="unless-red-and-green" unless="red &amp;&amp; green" />
			<set name="unless-grouped" unless="!(green || blue)" />
		</project>');

		Assert.isFalse(project.defines.exists("unless-not-green"));
		Assert.isTrue(project.defines.exists("unless-red-and-green"));
		Assert.isFalse(project.defines.exists("unless-grouped"));
	}

	// A condition that can't be read is false, rather than read as names that aren't set
	public function testAConditionThatCannotBeReadIsFalse():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="unbalanced" if="(red" />
			<set name="closed-early" if="red)" />
			<set name="single-ampersand" if="red &amp; red" />
			<set name="dangling-not" if="red !" />
			<set name="empty" if="" />
		</project>');

		Assert.isFalse(project.defines.exists("unbalanced"));
		Assert.isFalse(project.defines.exists("closed-early"));
		Assert.isFalse(project.defines.exists("single-ampersand"));
		Assert.isFalse(project.defines.exists("dangling-not"));
		Assert.isTrue(project.defines.exists("empty"));
	}

	// <, <=, > and >= compare versions part by part, and numbers as numbers
	public function testComparisonsTakeVersionsAndNumbers():Void
	{
		var project = fixture.parse('<project>
			<set name="version" value="9.2.0" />
			<set name="haxe" value="4.005" />
			<set name="name" value="beta" />
			<set name="v-below-10" if="$${$${version} &lt; 10.0.0}" />
			<set name="v-below-9.10" if="$${$${version} &lt; 9.10.0}" />
			<set name="v-at-least-9.2" if="$${$${version} >= 9.2}" />
			<set name="v-above-9.1.9" if="$${$${version} > 9.1.9}" />
			<set name="ten-below-four" if="$${10.0.0 &lt; 4}" />
			<set name="haxe-below-4.1" if="$${$${haxe} &lt; 4.1}" />
			<set name="haxe-at-most-4.005" if="$${$${haxe} &lt;= 4.005}" />
			<set name="twenty-above-three" if="$${20 > 3}" />
			<set name="text-after-alpha" if="$${$${name} > alpha}" />
		</project>');

		Assert.isTrue(project.defines.exists("v-below-10"));
		Assert.isTrue(project.defines.exists("v-below-9.10"));
		Assert.isTrue(project.defines.exists("v-at-least-9.2"));
		Assert.isTrue(project.defines.exists("v-above-9.1.9"));
		Assert.isFalse(project.defines.exists("ten-below-four"));
		Assert.isTrue(project.defines.exists("haxe-below-4.1"));
		Assert.isTrue(project.defines.exists("haxe-at-most-4.005"));
		Assert.isTrue(project.defines.exists("twenty-above-three"));
		Assert.isTrue(project.defines.exists("text-after-alpha"));
	}

	// A haxelib's version define can hold a pre-release, such as 10.0.0-alpha.1, which is compared as
	// a version too: its numbers first, then, as semver orders them, a pre-release before its release.
	// What follows a + is build metadata, which doesn't order versions (#2610)
	public function testComparisonsTakePreReleaseVersions():Void
	{
		var project = fixture.parse('<project>
			<set name="alpha" value="10.0.0-alpha.1" />
			<set name="rc" value="9.5.0-rc.1" />
			<set name="alpha-after-9.5" if="$${$${alpha} > 9.5.0}" />
			<set name="alpha-below-9.5" if="$${$${alpha} &lt; 9.5.0}" />
			<set name="rc-below-release" if="$${$${rc} &lt; 9.5.0}" />
			<set name="rc-at-least-release" if="$${$${rc} >= 9.5.0}" />
			<set name="rc-after-9.4" if="$${$${rc} > 9.4.9}" />
			<set name="rc1-below-rc2" if="$${$${rc} &lt; 9.5.0-rc.2}" />
			<set name="rc2-below-rc10" if="$${9.5.0-rc.2 &lt; 9.5.0-rc.10}" />
			<set name="alpha-below-beta" if="$${9.5.0-alpha &lt; 9.5.0-beta}" />
			<set name="numbers-below-names" if="$${9.5.0-1 &lt; 9.5.0-alpha}" />
			<set name="build-is-release" if="$${9.5.0+build.7 >= 9.5.0}" />
			<set name="build-not-after-release" if="$${9.5.0+build.7 > 9.5.0}" />
		</project>');

		Assert.isTrue(project.defines.exists("alpha-after-9.5"), "10.0.0-alpha.1 comes after 9.5.0");
		Assert.isFalse(project.defines.exists("alpha-below-9.5"), "10.0.0-alpha.1 comes after 9.5.0");
		Assert.isTrue(project.defines.exists("rc-below-release"), "9.5.0-rc.1 comes before 9.5.0");
		Assert.isFalse(project.defines.exists("rc-at-least-release"), "9.5.0-rc.1 comes before 9.5.0");
		Assert.isTrue(project.defines.exists("rc-after-9.4"), "9.5.0-rc.1 comes after 9.4.9");
		Assert.isTrue(project.defines.exists("rc1-below-rc2"), "rc.1 comes before rc.2");
		Assert.isTrue(project.defines.exists("rc2-below-rc10"), "numeric identifiers are compared as numbers");
		Assert.isTrue(project.defines.exists("alpha-below-beta"), "other identifiers are compared as text");
		Assert.isTrue(project.defines.exists("numbers-below-names"), "a numeric identifier comes before a named one");
		Assert.isTrue(project.defines.exists("build-is-release"), "build metadata doesn't order versions");
		Assert.isFalse(project.defines.exists("build-not-after-release"), "build metadata doesn't order versions");
	}

	// "${project.command}, ${project.target}, ${project.host}"
	public function testBuildInfoNamesTheCommandTargetAndHost():Void
	{
		fixture.target = ANDROID;
		fixture.command = "build";

		var project = fixture.parse('<project>
			<set name="info" value="$${project.command} $${project.target} $${project.host}" />
		</project>');

		var host:Platform = System.hostPlatform;
		Assert.equals("build android " + Std.string(host), project.defines.get("info"));
	}

	// "${project.workingDirectory}"
	public function testWorkingDirectoryIsTheProjectFolder():Void
	{
		var project = fixture.parse('<project>
			<set name="folder" value="$${project.workingDirectory}" />
		</project>');

		var folder = project.defines.get("folder");
		Assert.isTrue(FileSystem.exists(Path.combine(folder, "project.xml")), "\"" + folder + "\" does not hold the project file");
	}

	/**
		Which of the documented default values hold for a target.
	**/
	private function defaultValuesFor(target:Platform, targetFlags:Map<String, String> = null):Array<String>
	{
		fixture.target = target;
		if (targetFlags != null) fixture.targetFlags = targetFlags;

		var xml = "<project>\n";

		for (value in defaultValues)
		{
			xml += '<set name="is-$value" if="$value" />\n';
		}

		var project = fixture.parse(xml + "</project>");
		return [for (value in defaultValues) if (project.defines.exists("is-" + value)) value];
	}

	// `|` and `||` mean "or", with or without spaces around them
	public function testBarsNeedNoSpaces():Void
	{
		var project = fixture.parse('<project>
			<set name="red" />
			<set name="one-bar" if="never-set|red" />
			<set name="two-bars" if="never-set||red" />
			<set name="ampersands" if="red&amp;&amp;never-set" />
		</project>');

		Assert.isTrue(project.defines.exists("one-bar"));
		Assert.isTrue(project.defines.exists("two-bars"));
		Assert.isFalse(project.defines.exists("ampersands"));
	}

	// An operator with nothing to work on can't be read, whatever is true around it
	public function testAnOperatorInThePlaceOfANameCannotBeRead():Void
	{
		for (condition in ["red || || red", "red ||", "|| red", "red &amp;&amp; &amp;&amp; red", "red &amp;&amp;", "()", "(red", "(red || (red)", "red (", "!"])
		{
			var project = fixture.parse('<project>
				<set name="red" />
				<set name="read" if="' + condition + '" />
			</project>');

			Assert.isFalse(project.defines.exists("read"), "\"" + condition + "\" was read as true");
		}
	}

	// `true` and `false` are themselves, even where something defines them
	public function testTrueAndFalseAreThemselves():Void
	{
		var project = fixture.parse('<project>
			<set name="false" />
			<set name="is-true" if="true" />
			<set name="is-false" if="false" />
			<set name="is-not-false" if="!false" />
		</project>');

		Assert.isTrue(project.defines.exists("is-true"));
		Assert.isFalse(project.defines.exists("is-false"));
		Assert.isTrue(project.defines.exists("is-not-false"));
	}

	// "A name is true when it is set or defined, is in the environment or is the command"
	public function testANameInTheEnvironmentIsTrue():Void
	{
		fixture.environment.set("TOOLSTEST_CI", "1");

		var project = fixture.parse('<project>
			<set name="on-ci" if="TOOLSTEST_CI" />
			<set name="off-ci" unless="TOOLSTEST_CI" />
			<set name="copy" value="$${TOOLSTEST_CI}" />
		</project>');

		Assert.isTrue(project.defines.exists("on-ci"));
		Assert.isFalse(project.defines.exists("off-ci"));
		Assert.equals("1", project.defines.get("copy"));
	}

	// $${name} is ${...} around the value of name, so a value can name another
	public function testADoubleDollarReadsTheValueANameHolds():Void
	{
		var project = fixture.parse('<project>
			<set name="which" value="color" />
			<set name="color" value="red" />
			<set name="copy" value="a $$$${which} b" />
		</project>');

		Assert.equals("a red b", project.defines.get("copy"));
	}

	// <setenv name="GLOBAL_DEFINE" />, which is a value for conditions, the project and the programs it runs
	public function testSetenvSetsAnEnvironmentVariable():Void
	{
		var previous = [for (name in ["TOOLSTEST_NAMED", "TOOLSTEST_VALUED"]) name => Sys.getEnv(name)];

		var project = fixture.parse('<project>
			<setenv name="TOOLSTEST_NAMED" />
			<setenv name="TOOLSTEST_VALUED" value="some value" />
			<set name="found" if="TOOLSTEST_NAMED TOOLSTEST_VALUED" />
		</project>');

		var named = Sys.getEnv("TOOLSTEST_NAMED");
		var valued = Sys.getEnv("TOOLSTEST_VALUED");
		for (name in previous.keys()) Environment.restore(name, previous.get(name));

		Assert.equals("1", named);
		Assert.equals("some value", valued);
		Assert.equals("1", project.environment.get("TOOLSTEST_NAMED"));
		Assert.equals("some value", project.defines.get("TOOLSTEST_VALUED"));
		Assert.isTrue(project.defines.exists("found"));
	}
}
