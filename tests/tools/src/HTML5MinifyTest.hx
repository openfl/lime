import hxp.Log;
import lime.tools.HTML5Helper;
import lime.tools.HXProject;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What `-minify` runs and what it leaves: the script minified in its place, by Google's Closure
	Compiler, or by terser with `-terser`, each through `npx` here (`-npx` for the Closure Compiler), as
	that needs no Java. A stand-in for npx writes down what it was given, and writes a script and a source
	map where the real ones do.
**/
class HTML5MinifyTest extends Test
{
	private var fixture:Fixture;
	private var script:String;
	private var standIn:StandIn;
	private var verbose:Bool;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = HTML5;
		script = fixture.write("bin/My App.js", "original();\n//# sourceMappingURL=My%20App.js.map\n");
		standIn = new StandIn(fixture);
		standIn.installCommand("npx");
		verbose = Log.verbose;
		Log.verbose = false;
	}

	public function teardown():Void
	{
		Log.verbose = verbose;
		standIn.dispose();
		fixture.dispose();
	}

	public function testTheScriptIsReplacedByTheMinifiedOne():Void
	{
		for (minifier in ["npx", "terser"])
		{
			File.saveContent(script, "original();\n");
			Assert.isTrue(minify([minifier]), minifier);
			Assert.equals("minified();", StringTools.trim(File.getContent(script)), minifier);
			Assert.isFalse(FileSystem.exists(script + ".map"), minifier + " made a source map that nothing asked for");
		}

		Fixture.assertSame(["google-closure-compiler", "terser"], [for (run in standIn.runs()) run.args[0]]);
	}

	public function testAScriptThatIsNotThereIsNotMinified():Void
	{
		var project = project(["npx"]);
		Assert.isFalse(HTML5Helper.minify(project, script + ".missing"));
		Assert.equals(0, standIn.runs().length);
	}

	// The Closure Compiler's own default is its simple optimizations, which keep names that others use
	public function testAdvancedOptimizationsAreOnlyUsedWhenAskedFor():Void
	{
		minify(["npx"]);
		Assert.isFalse(standIn.runs()[0].has("--compilation_level"));

		minify(["npx", "advanced"]);
		Assert.equals("ADVANCED_OPTIMIZATIONS", StandIn.StandInRun.valueAfter(standIn.runs()[1].args, "--compilation_level"));
	}

	// The warnings come from the embedded libraries, which are minified already
	public function testWarningsAboutTheCodeAreOnlyShownWithVerbose():Void
	{
		minify(["npx"]);
		Assert.isTrue(standIn.runs()[0].has("--jscomp_off=uselessCode"));
		Assert.isTrue(standIn.runs()[0].has("--jscomp_off=suspiciousCode"));

		Log.verbose = true;
		minify(["npx"]);
		Assert.isFalse(standIn.runs()[1].has("--jscomp_off=uselessCode"));
		Assert.isFalse(standIn.runs()[1].has("--jscomp_off=suspiciousCode"));
	}

	// -source-map asks for a map where the script has none
	public function testASourceMapCanBeAskedFor():Void
	{
		minify(["npx", "source-map"]);

		assertMapped("-source-map");

		// Whole, where on Windows npx is a batch file, which would run what follows a "|" as a command
		Assert.equals("/|file:///", StandIn.StandInRun.valueAfter(standIn.runs()[0].args, "--source_map_location_mapping"));
	}

	// A script with a source map, as Haxe writes one in a debug build, is left with the map of what it
	// became. The map of the script before it was minified names lines that are gone
	public function testTheSourceMapFollowsTheMinifiedScript():Void
	{
		for (minifier in ["npx", "terser"])
		{
			fixture.write("bin/My App.js", "original();\n");
			fixture.write("bin/My App.js.map", "the map of the original script");
			minify([minifier]);

			assertMapped(minifier);
		}
	}

	private function assertMapped(message:String):Void
	{
		Assert.isTrue(FileSystem.exists(script + ".map"), message + ": there is no source map");
		if (FileSystem.exists(script + ".map")) Assert.equals("the map of the minified script", File.getContent(script + ".map"), message);

		// On a line of its own, as terser ends its output without a new one
		var lines = [for (line in File.getContent(script).split("\n")) if (line != "") line];
		Fixture.assertSame(["minified();", "//# sourceMappingURL=My%20App.js.map"], lines);
	}

	private function minify(flags:Array<String>):Bool
	{
		return HTML5Helper.minify(project(flags), script);
	}

	private function project(flags:Array<String>):HXProject
	{
		var project:HXProject = fixture.parse("<project />");
		project.targetFlags = [for (flag in flags) flag => ""];
		return project;
	}
}
