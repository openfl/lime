import haxe.Serializer;
import haxe.Unserializer;
import hxp.Path;
import lime.tools.HXProject;
import utest.Assert;
import utest.Test;

/**
	`<haxelib />` and a haxelib's include.xml, from Lime's XML format documentation:
	"Haxelib authors can place an include.xml in the top-level directory ... The build tools
	will automatically add the contents of the file to the user’s project."

	Every haxelib here is a folder in the fixture, given to `Haxelib.pathOverrides`, so
	nothing runs the `haxelib` command, except in the tools started with an empty haxelib
	repository, which find none.
**/
class HaxelibTest extends Test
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

	public function testHaxelibAddsTheLibrary():Void
	{
		fixture.addHaxelib("toolstest-plain", "<project />");

		var project = fixture.parse('<project>
			<haxelib name="toolstest-plain" />
		</project>');

		Assert.equals(1, project.haxelibs.length);
		Assert.equals("toolstest-plain", project.haxelibs[0].name);
		Assert.equals("", project.haxelibs[0].version);
	}

	// <haxelib name="actuate" version="1.0.0" />
	public function testHaxelibVersionIsKept():Void
	{
		fixture.addHaxelib("toolstest-plain", "<project />");

		var project = fixture.parse('<project>
			<haxelib name="toolstest-plain" version="1.0.0" />
		</project>');

		Assert.equals("1.0.0", project.haxelibs[0].version);
	}

	public function testHaxelibIncludeXmlIsAddedToTheProject():Void
	{
		var path = fixture.addHaxelib("toolstest-included", '<project>
			<haxedef name="toolstest-feature" />
			<source path="src" />
		</project>');

		var project = fixture.parse('<project>
			<haxelib name="toolstest-included" />
		</project>');

		Assert.isTrue(project.haxedefs.exists("toolstest-feature"));
		Assert.contains(Path.combine(path, "src"), project.sources);
	}

	public function testHaxelibIsSkippedWhenItsConditionFails():Void
	{
		fixture.addHaxelib("toolstest-included", '<project>
			<haxedef name="toolstest-feature" />
		</project>');

		var project = fixture.parse('<project>
			<haxelib name="toolstest-included" if="never-set" />
		</project>');

		Assert.equals(0, project.haxelibs.length);
		Assert.isFalse(project.haxedefs.exists("toolstest-feature"));
	}

	// <haxelib name="actuate" path="../alt-haxelibs/actuate" />
	public function testHaxelibPathUsesALocalFolder():Void
	{
		fixture.write("libs/local/haxelib.json", '{"name": "toolstest-local", "version": "1.0.0"}');
		fixture.write("libs/local/include.xml", '<project>
			<set name="toolstest-local-included" />
		</project>');

		var project = fixture.parse('<project>
			<haxelib name="toolstest-local" path="libs/local" />
		</project>');

		Assert.isTrue(project.defines.exists("toolstest-local-included"));
	}

	// Paths in a file are relative to that file, as <source /> and <assets /> are in an included file
	public function testHaxelibPathInAnIncludedFileIsRelativeToThatFile():Void
	{
		fixture.write("sub/nested/haxelib.json", '{"name": "toolstest-nested", "version": "1.0.0"}');
		fixture.write("sub/nested/include.xml", '<project>
			<set name="toolstest-nested-included" />
		</project>');
		fixture.write("sub/extra.xml", '<project>
			<haxelib name="toolstest-nested" path="nested" />
		</project>');

		var project = fixture.parse('<project>
			<include path="sub/extra.xml" />
		</project>');

		Assert.isTrue(project.defines.exists("toolstest-nested-included"));
	}

	// <sample path="${haxelib:flixel-demos}/Arcade" />
	public function testHaxelibSubstitutionGivesItsFolder():Void
	{
		var path = fixture.addHaxelib("toolstest-plain", "<project />");

		var project = fixture.parse('<project>
			<set name="folder" value="$${haxelib:toolstest-plain}/Arcade" />
		</project>');

		Assert.equals(Path.standardize(path) + "/Arcade", project.defines.get("folder"));
	}

	// "Usually an <ndll /> tag will be included as a part of an extension"
	public function testNdllsInAHaxelibIncludeBelongToThatHaxelib():Void
	{
		fixture.addHaxelib("toolstest-extension", '<project>
			<ndll name="toolstest-native" />
		</project>');

		var project = fixture.parse('<project>
			<haxelib name="toolstest-extension" />
		</project>');

		Assert.equals(1, project.ndlls.length);
		Assert.equals("toolstest-native", project.ndlls[0].name);
		Assert.equals("toolstest-extension", project.ndlls[0].haxelib.name);
	}

	// CHANGELOG 8.4.0: "Fixed HXP projects processing Haxelib include files twice"
	public function testHxpProjectAddsAHaxelibIncludeOnce():Void
	{
		fixture.addHaxelib("toolstest-assets", '<project>
			<assets path="logo.txt" embed="true" />
		</project>', ["logo.txt" => "logo"]);

		var xml = fixture.parse('<project>
			<haxelib name="toolstest-assets" />
		</project>');

		// A project.hxp that wraps project.xml merges it, then the tools take its result and process its haxelibs
		fixture.prepare();
		var wrapper = new HXProject();
		wrapper.merge(xml);

		var serializer = new Serializer();
		serializer.useCache = true;
		serializer.serialize(wrapper);
		var project:HXProject = Unserializer.run(serializer.toString());

		@:privateAccess HXProject.processHaxelibs(project, project.defines);

		Assert.equals(1, Fixture.countAssets(project, "logo.txt"));
	}

	// The include.xml of a haxelib that another haxelib also asks for is added once, as an HXP project's is
	public function testHaxelibIncludeAskedForTwiceIsAddedOnce():Void
	{
		fixture.addHaxelib("toolstest-base", '<project>
			<assets path="base.txt" embed="true" />
		</project>', ["base.txt" => "base"]);
		fixture.addHaxelib("toolstest-addon", '<project>
			<haxelib name="toolstest-base" />
		</project>');

		var project = fixture.parse('<project>
			<haxelib name="toolstest-base" />
			<haxelib name="toolstest-addon" />
		</project>');

		Assert.equals(1, Fixture.countAssets(project, "base.txt"));
	}

	// A haxelib at a path of its own gives the Haxe arguments `haxelib path` would: its
	// extraParams.hxml, its class path and its version as a define
	public function testAHaxelibAtAPathOfItsOwnGivesItsHaxeArguments():Void
	{
		var path = fixture.addHaxelib("toolstest-params", "<project />", [
			"haxelib.json" => '{"name": "toolstest-params", "version": "2.3.4", "classPath": "src"}',
			"extraParams.hxml" => "# a comment\n--macro toolstest.Setup.run()\r\n-D toolstest-extra\n\n"
		]);

		var project = fixture.parse('<project>
			<haxelib name="toolstest-params" />
		</project>');

		var flags = (project.templateContext.HAXE_FLAGS : String).split("\n");
		Assert.contains("--macro toolstest.Setup.run()", flags);
		Assert.contains("-D toolstest-extra", flags);
		Assert.contains("-cp " + Path.standardize(Path.combine(path, "src")), flags);
		Assert.contains("-D toolstest-params=2.3.4", flags);
		Assert.equals(-1, flags.indexOf("-cp # a comment"), "the comment became a class path");

		for (flag in flags)
		{
			Assert.isFalse(StringTools.startsWith(flag, "#"), "a comment was passed on: " + flag);
		}
	}

	// `haxelib path` also prints the class paths and versions of the library's dependencies, and
	// theirs. Lime 8.4 is the first Lime with dependencies (wsproto and others), and its path is the
	// one most often given, with --haxelib-lime, so a project using lime.net.WebSocket failed with
	// "Type not found : wsproto" (#2565). Each dependency here is at a path of its own too, so
	// `haxelib` is not run.
	public function testAHaxelibAtAPathOfItsOwnGivesItsDependencies():Void
	{
		fixture.addHaxelib("toolstest-transitive", "<project />", [
			"haxelib.json" => '{"name": "toolstest-transitive", "version": "3.0.0"}'
		]);
		var dependency = fixture.addHaxelib("toolstest-dependency", "<project />", [
			"haxelib.json" => '{"name": "toolstest-dependency", "version": "2.0.0", "classPath": "src", "dependencies": {"toolstest-transitive": ""}}'
		]);
		fixture.addHaxelib("toolstest-dependent", "<project />", [
			"haxelib.json" => '{"name": "toolstest-dependent", "version": "1.0.0", "dependencies": {"toolstest-dependency": "2.0.0"}}'
		]);

		var project = fixture.parse('<project>
			<haxelib name="toolstest-dependent" />
		</project>');

		var flags = (project.templateContext.HAXE_FLAGS : String).split("\n");
		Assert.contains("-D toolstest-dependent=1.0.0", flags);
		Assert.contains("-cp " + Path.standardize(Path.combine(dependency, "src")), flags, "the dependency's class path is missing: " + flags.join(", "));
		Assert.contains("-D toolstest-dependency=2.0.0", flags, "the dependency's version is missing: " + flags.join(", "));
		Assert.isTrue([for (flag in flags) if (StringTools.startsWith(flag, "-cp ") && Path.standardize(flag.substr(4)).indexOf("haxelib/toolstest-transitive") > -1) flag].length == 1,
			"the dependency's own dependency is not given once: " + flags.join(", "));
		Assert.contains("-D toolstest-transitive=3.0.0", flags);
	}

	public function testAHaxelibAtAPathOfItsOwnWithoutExtraParamsGivesItsClassPathAndVersion():Void
	{
		var path = fixture.addHaxelib("toolstest-plain", "<project />");

		var project = fixture.parse('<project>
			<haxelib name="toolstest-plain" />
		</project>');

		var flags = (project.templateContext.HAXE_FLAGS : String).split("\n");
		Assert.contains("-D toolstest-plain=1.0.0", flags);
		Assert.isTrue([for (flag in flags) if (StringTools.startsWith(flag, "-cp ") && Path.standardize(flag.substr(4)).indexOf("haxelib/toolstest-plain") > -1) flag].length == 1,
			"the class path is not given once: " + flags.join(", "));
	}

	// The angle, software-gl and vulkan defines take ANGLE, Mesa and MoltenVK from haxelibs Lime doesn't depend on.
	// Where the one a project needs isn't installed, the tools say which define takes it and how to install it,
	// where they only asked whether it needed to be installed. Lime 8.3 built angle with DLLs of its own, so such
	// a project stopped there for no reason it could see. The tools run as a process, with a haxelib repository
	// that holds nothing, as the error ends them
	public function testAHaxelibADefineTakesSaysHowToInstallItWhereItIsMissing():Void
	{
		var repository = Path.combine(fixture.directory, "empty-haxelib-repository");
		sys.FileSystem.createDirectory(repository);
		fixture.write("Main.hx", "class Main {}");

		var previous = Sys.getEnv("HAXELIB_PATH");
		Sys.putEnv("HAXELIB_PATH", repository);

		for (haxelib in [["lime-angle", "angle"], ["lime-mesa", "software-gl"], ["lime-moltenvk", "vulkan"]])
		{
			fixture.write("project.xml", '<project>
				<app main="Main" file="MyApplication" path="Export" />
				<haxelib name="${haxelib[0]}" />
			</project>');

			var printed = fixture.runTools(["update", "html5", "-dryrun"]);
			Assert.isTrue(printed.indexOf('The "${haxelib[1]}" define takes') > -1 && printed.indexOf('"haxelib install ${haxelib[0]}"') > -1,
				"a missing " + haxelib[0] + " didn't name its define and how to install it: " + printed);
		}

		// Another version installed than the one the project asks for: the message names the version
		fixture.write("empty-haxelib-repository/lime-angle/1,0,0/haxelib.json", '{"name": "lime-angle", "version": "1.0.0"}');
		fixture.write("empty-haxelib-repository/lime-angle/.current", "1.0.0");
		fixture.write("project.xml", '<project>
			<app main="Main" file="MyApplication" path="Export" />
			<haxelib name="lime-angle" version="9.9.9" />
		</project>');

		var printed = fixture.runTools(["update", "html5", "-dryrun"]);
		Assert.isTrue(printed.indexOf('lime-angle 9.9.9 haxelib, which is not installed') > -1 && printed.indexOf('"haxelib install lime-angle 9.9.9"') > -1,
			"a project asking for a version of lime-angle that isn't installed wasn't told which: " + printed);

		Environment.restore("HAXELIB_PATH", previous);
	}
}
