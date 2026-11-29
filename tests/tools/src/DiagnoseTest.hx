import hxp.Haxelib;
import hxp.Path;
import hxp.System;
import sys.io.Process;
import utest.Assert;
import utest.Test;
import utils.BuildEnvironment;

/**
	`lime diagnose`. CHANGELOG 8.4.0: it "prints the Haxe, Lime, OpenFL and libhxcpp versions, with
	git commits for git checkouts, the folder `haxelib path hxcpp` gives, the C++ compiler hxcpp
	picks, the host and what Lime's native libraries were built from, to paste into a bug report".

	The report is read as `BuildEnvironment.getReport()` gives it, which `lime diagnose` prints a
	line at a time, with the haxelibs it names given to `Haxelib.pathOverrides`: a Lime that is a
	git checkout, an OpenFL release, an hxcpp that is libhxcpp, and no libhxcpp haxelib. Making
	the report runs hxcpp once to see which compiler it picks, so it is made once for every test.
**/
class DiagnoseTest extends Test
{
	private static var NAMES = ["lime", "openfl", "libhxcpp", "hxcpp"];

	private var commit:String;
	private var fixture:Fixture;
	private var hostLibrary:String;
	private var overrides:Map<String, Null<String>>;
	private var report:Array<String>;

	public function new()
	{
		super();
	}

	public function setupClass():Void
	{
		fixture = new Fixture();
		overrides = [for (name in NAMES) name => Haxelib.pathOverrides.get(name)];

		var hostFolder = switch (System.hostPlatform)
		{
			case WINDOWS: "Windows64";
			case MAC: "Mac64";
			default: "Linux64";
		}

		hostLibrary = hostFolder + "/lime.ndll";

		var lime = fixture.addHaxelib("lime", "<project />");
		fixture.write("haxelib/lime/haxelib.json", '{"name": "lime", "version": "8.4.0"}');
		fixture.write("haxelib/lime/ndll/" + hostLibrary, "not a library");
		// Another platform's library, which a report for this host leaves out unless it has a record
		fixture.write("haxelib/lime/ndll/Android/liblime-v7.so", "not a library");
		commit = gitCommit(lime);

		var openfl = fixture.addHaxelib("openfl", "<project />");
		fixture.write("haxelib/openfl/haxelib.json", '{"name": "openfl", "version": "9.5.0"}');

		var hxcpp = fixture.addHaxelib("hxcpp", "<project />");
		fixture.write("haxelib/hxcpp/haxelib.json", '{"name": "libhxcpp", "version": "6.0.0"}');

		// Not installed
		Haxelib.pathOverrides.set("libhxcpp", "");

		report = BuildEnvironment.getReport();
	}

	public function teardownClass():Void
	{
		for (name in NAMES)
		{
			if (overrides.get(name) != null) Haxelib.pathOverrides.set(name, overrides.get(name));
			else Haxelib.pathOverrides.remove(name);
		}

		// git makes its objects read-only, which Windows won't delete
		if (System.hostPlatform == WINDOWS)
		{
			// Run by the shell, as attrib doesn't read the arguments as Neko quotes them
			var git = StringTools.replace(Path.combine(fixture.directory, "haxelib/lime/.git"), "/", "\\");
			Sys.command('attrib -R "' + git + '\\*" /S /D > NUL');
		}

		fixture.dispose();
	}

	public function testEveryPartIsReported():Void
	{
		var missing = [];

		for (prefix in ["Host: ", "Haxe: ", "Lime: ", "OpenFL: ", "libhxcpp: ", "hxcpp (haxelib path hxcpp): ", "C++ compiler: ", "Lime native libraries:"])
		{
			if (line(prefix) == null) missing.push(prefix);
		}

		Assert.equals("", missing.join(", "), "the report has no line for " + missing.join(", ") + ": " + report.join(" | "));
	}

	public function testTheHaxeThatRunsIsNamed():Void
	{
		var haxe = run("haxe", ["-version"]);
		if (haxe == null) return;

		Assert.equals("Haxe: " + haxe, line("Haxe: "));
	}

	public function testLimeFromGitIsGivenWithItsVersionAndCommit():Void
	{
		if (commit == null)
		{
			trace("git can't run here, so the commit of a checkout was not checked");
			Assert.pass();
			return;
		}

		var lime = line("Lime: ");
		Assert.notNull(lime);
		if (lime == null) return;

		Assert.isTrue(StringTools.startsWith(lime, "Lime: 8.4.0, git " + commit), "it is " + lime);
		Assert.stringContains(Path.combine(fixture.directory, "haxelib/lime"), lime);
	}

	public function testAReleaseIsGivenWithItsVersionAndFolder():Void
	{
		Assert.equals("OpenFL: 9.5.0, " + Path.combine(fixture.directory, "haxelib/openfl"), line("OpenFL: "));
	}

	public function testAHaxelibThatIsNotInstalledIsSaidToBeSo():Void
	{
		Assert.equals("libhxcpp: not installed", line("libhxcpp: "));
	}

	// The folder that `haxelib path hxcpp` gives, and which library is there: hxcpp may be libhxcpp
	public function testTheHxcppLineNamesTheLibraryAndItsFolder():Void
	{
		Assert.equals("hxcpp (haxelib path hxcpp): libhxcpp 6.0.0, " + Path.combine(fixture.directory, "haxelib/hxcpp"), line("hxcpp (haxelib path hxcpp): "));
	}

	public function testTheHostsNativeLibrariesAreListed():Void
	{
		var libraries = linesAfter("Lime native libraries:");
		var host = [for (library in libraries) if (StringTools.startsWith(StringTools.trim(library), hostLibrary + ":")) library];

		Assert.equals(1, host.length, "the libraries listed are " + libraries.join(" | "));
		if (host.length == 1) Assert.stringContains("no record of its sources", host[0]);

		for (library in libraries)
		{
			Assert.isTrue(library.indexOf("Android") == -1, "another platform's library without a record is listed: " + library);
		}
	}

	public function testTheHostIsNamed():Void
	{
		var host = line("Host: ");
		Assert.notNull(host);
		if (host == null) return;

		var name = switch (System.hostPlatform)
		{
			case WINDOWS: "Host: Windows";
			case MAC: "Host: macOS";
			default: null;
		}

		if (name != null) Assert.isTrue(StringTools.startsWith(host, name), "it is " + host);
		Assert.isTrue(StringTools.endsWith(host, ", " + Std.string(System.hostArchitecture).toLowerCase()), "it is " + host);
	}

	/** The report's line that starts with `prefix` **/
	private function line(prefix:String):String
	{
		for (line in report)
		{
			if (StringTools.startsWith(line, prefix)) return line;
		}

		return null;
	}

	/** The indented lines that follow the line `heading` **/
	private function linesAfter(heading:String):Array<String>
	{
		var index = report.indexOf(heading);
		var lines = [];
		if (index == -1) return lines;

		for (i in index + 1...report.length)
		{
			if (!StringTools.startsWith(report[i], "  ")) break;
			lines.push(report[i]);
		}

		return lines;
	}

	/** Makes `directory` a git checkout of one commit, and gives the commit, or null without git **/
	private static function gitCommit(directory:String):String
	{
		if (run("git", ["-C", directory, "init", "-q"]) == null) return null;
		if (run("git", ["-C", directory, "add", "haxelib.json"]) == null) return null;
		if (run("git", ["-C", directory, "-c", "user.name=Lime Tests", "-c", "user.email=tests@example.com", "commit", "-q", "-m", "Lime"]) == null) return null;
		return run("git", ["-C", directory, "rev-parse", "HEAD"]);
	}

	private static function run(command:String, arguments:Array<String>):String
	{
		try
		{
			var process = new Process(command, arguments);
			var output = process.stdout.readAll().toString();
			process.stderr.readAll();
			var code = process.exitCode();
			process.close();
			return code == 0 ? StringTools.trim(output) : null;
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
}
