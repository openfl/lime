import haxe.PosInfos;
import hxp.Haxelib;
import hxp.NDLL;
import hxp.Path;
import lime.tools.HXProject;
import lime.tools.ProjectHelper;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	`ProjectHelper`: the order of the values that `${...}` conditions compare, as its documentation and
	semver (https://semver.org/#spec-item-11) give it, the names `${...}` and a template's `{{...}}` stand
	for, and the native libraries it copies beside an application.
**/
class ProjectHelperTest extends Test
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

	// Each list is in order, and every pair in it is compared both ways
	public function testValuesAreInOrder():Void
	{
		// semver.org: "1.0.0-alpha < 1.0.0-alpha.1 < 1.0.0-alpha.beta < 1.0.0-beta < 1.0.0-beta.2 < 1.0.0-beta.11 < 1.0.0-rc.1 < 1.0.0"
		assertOrder(["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0"]);
		assertOrder(["8.3.2", "8.4.0-beta.1", "8.4.0", "8.4.1", "8.10.0", "9.0.0", "10.0.0"]);

		// Two numbers with at most one dot are decimal numbers, as haxe_ver's are
		assertOrder(["3.4", "4.005", "4.1", "4.307", "20", "100"]);
		// ...and a version part by part, so 1.10 comes after 1.9.0
		assertOrder(["1.9.0", "1.10", "1.10.1", "2"]);

		assertOrder(["alpha", "beta", "gamma"]);
	}

	public function testEqualValuesAreEqual():Void
	{
		for (pair in [
			["4.3", "4.30"],
			["8.4.0", "8.4.0"],
			["8.4", "8.4.0"],
			["8.4.0", "8.4.0.0"],
			["8.4.0-rc.1", "8.4.0-rc.1"],
			["8.4.0-rc.1", "8.4-rc.01"],
			["8.4.0+one", "8.4.0+two"],
			["beta", "beta"]
		])
		{
			Assert.equals(0, ProjectHelper.compareValues(pair[0], pair[1]), pair.join(" and "));
			Assert.equals(0, ProjectHelper.compareValues(pair[1], pair[0]), pair.join(" and "));
		}
	}

	public function testEachComparisonGivesTrueOrFalse():Void
	{
		var project = fixture.parse('<project><set name="version" value="9.2.0" /><set name="color" value="red" /></project>');

		for (entry in [
			["color == red", "true"], ["color == blue", "false"],
			["color != red", "false"], ["color != blue", "true"],
			["version < 10.0.0", "true"], ["version < 9.2.0", "false"], ["version < 9.1.0", "false"],
			["version <= 10.0.0", "true"], ["version <= 9.2.0", "true"], ["version <= 9.1.0", "false"],
			["version > 9.1.0", "true"], ["version > 9.2.0", "false"], ["version > 10.0.0", "false"],
			["version >= 9.1.0", "true"], ["version >= 9.2.0", "true"], ["version >= 10.0.0", "false"]
		])
		{
			Assert.equals(entry[1], ProjectHelper.replaceVariable(project, entry[0]), entry[0]);
		}
	}

	public function testANameStandsForADefineThenAVariableThenAFieldOfTheProject():Void
	{
		fixture.prepare();
		var project = new HXProject();
		project.meta.title = "My Application";
		project.environment.set("COLOR", "blue");
		project.environment.set("SIZE", "3");
		project.defines.set("COLOR", "red");

		Assert.equals("red", ProjectHelper.replaceVariable(project, "COLOR"));
		Assert.equals("3", ProjectHelper.replaceVariable(project, "SIZE"));
		Assert.equals("My Application", ProjectHelper.replaceVariable(project, "meta.title"));
		Assert.equals("My Application", ProjectHelper.replaceVariable(project, "project.meta.title"));
		Assert.equals(project.workingDirectory, ProjectHelper.replaceVariable(project, "projectDirectory"));

		// A name that stands for nothing is left as it is
		Assert.equals("unknown", ProjectHelper.replaceVariable(project, "unknown"));
		Assert.equals("meta.unknown", ProjectHelper.replaceVariable(project, "meta.unknown"));
		Assert.equals("project", ProjectHelper.replaceVariable(project, "project"));

		project.environment = null;
		Assert.equals("SIZE", ProjectHelper.replaceVariable(project, "SIZE"));
	}

	// templates/ios/template/{{app.file}}
	public function testATemplatesPathTakesTheProjectsValues():Void
	{
		fixture.write("templates/ios/{{app.file}}/{{meta.title}}.txt", "::APP_FILE::");
		fixture.prepare();
		var project = new HXProject();
		project.app.file = "MyApplication";
		project.meta.title = "Title";
		project.templatePaths = [Path.combine(fixture.directory, "templates")];

		Assert.equals("MyApplication/Title.txt", ProjectHelper.substitutePath(project, "{{app.file}}/{{meta.title}}.txt"));

		var output = Path.combine(fixture.directory, "Export");
		ProjectHelper.recursiveSmartCopyTemplate(project, "ios", output, {APP_FILE: "MyApplication"});
		Assert.equals("MyApplication", readOrNull(output + "/MyApplication/Title.txt"));

		// Without its values filled in, as for a binary file
		var plain = Path.combine(fixture.directory, "Plain");
		ProjectHelper.recursiveSmartCopyTemplate(project, "ios", plain, {APP_FILE: "MyApplication"}, false);
		Assert.equals("::APP_FILE::", readOrNull(plain + "/MyApplication/Title.txt"));
	}

	public function testALibraryIsCopiedBesideTheApplication():Void
	{
		var project = nativeProject();
		var ndll = new NDLL("native", new Haxelib("toolstest-native"));
		var output = Path.combine(fixture.directory, "Export/bin");

		ProjectHelper.copyLibrary(project, ndll, "Windows64", "", ".ndll", output);
		Assert.equals("release", readOrNull(output + "/native.ndll"));

		// The debug library takes the release one's name, which is the one the application loads
		ProjectHelper.copyLibrary(project, ndll, "Windows64", "", ".ndll", output, true);
		Assert.equals("debug", readOrNull(output + "/native.ndll"));
		Assert.isFalse(FileSystem.exists(output + "/native-debug.ndll"));

		// Android's lib prefix, and its -v7.so suffix, which an application's folder for the architecture leaves out
		ProjectHelper.copyLibrary(project, ndll, "Android", "lib", "-v7.so", output, false, ".so");
		Assert.equals("arm", readOrNull(output + "/libnative.so"));
		Assert.isFalse(FileSystem.exists(output + "/libnative-v7.so"));
	}

	// <config><tools copy-ndlls="false" /></config>
	public function testLibrariesCanBeLeftWhereTheyAre():Void
	{
		var project = nativeProject();
		project.config.set("tools.copy-ndlls", "false");
		var output = Path.combine(fixture.directory, "Export/bin");

		ProjectHelper.copyLibrary(project, new NDLL("native", new Haxelib("toolstest-native")), "Windows64", "", ".ndll", output);
		Assert.isFalse(FileSystem.exists(output + "/native.ndll"));
	}

	private function nativeProject():HXProject
	{
		fixture.addHaxelib("toolstest-native", "<project />", [
			"ndll/Windows64/native.ndll" => "release",
			"ndll/Windows64/native-debug.ndll" => "debug",
			"ndll/Android/libnative-v7.so" => "arm"
		]);
		fixture.prepare();
		return new HXProject();
	}

	private function assertOrder(values:Array<String>, ?pos:PosInfos):Void
	{
		for (i in 0...values.length)
		{
			for (j in 0...values.length)
			{
				var expected = i < j ? -1 : (i > j ? 1 : 0);
				Assert.equals(expected, ProjectHelper.compareValues(values[i], values[j]), values[i] + " and " + values[j], pos);
			}
		}
	}

	private static function readOrNull(file:String):String
	{
		return FileSystem.exists(file) ? File.getContent(file) : null;
	}
}
