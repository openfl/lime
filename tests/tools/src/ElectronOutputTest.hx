import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;
import utest.Assert;
import utest.Test;

/**
	What `lime update electron` writes for Electron's main process: ElectronSetup.hx, from
	templates/electron/haxe, which the build compiles to bin/ElectronSetup.js.

	A link the application opens in a new window, with `System.openURL()`, `window.open()` or
	`target="_blank"`, opens in a new Electron window. With the `electron-external-links` define,
	given with `-D`, `<define />` or `<haxedef />`, a web or `mailto:` link opens in the
	system's browser or mail application through Electron's `shell.openExternal()` instead.
	Electron 12 and later take a window open handler for this, and earlier versions the
	`new-window` event. Without the define, ElectronSetup.js is what it was.
**/
class ElectronOutputTest extends Test
{
	private static inline var DEFINE:String = "electron-external-links";

	private var fixture:Fixture;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = HTML5;
		fixture.targetFlags.set("electron", "");
		fixture.write("Main.hx", "class Main {}");

		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testTheMainProcessIsWrittenToTheElectronFolder():Void
	{
		output.update(project());

		Assert.equals("Export/electron", output.platform.targetDirectory);
		Assert.isTrue(output.exists("haxe/ElectronSetup.hx"));
		Assert.isTrue(output.exists("bin/package.json"));
	}

	public function testLinksOpenInElectronByDefault():Void
	{
		output.update(project());

		var setup = output.read("haxe/ElectronSetup.hx");

		Assert.isTrue(setup.indexOf("::") == -1, "a template tag was left in ElectronSetup.hx");
		Assert.isTrue(setup.indexOf("openLinksExternally") == -1, "links open in the system's browser without the define");
		Assert.isTrue(setup.indexOf("setWindowOpenHandler") == -1);
		Assert.isTrue(setup.indexOf("new-window") == -1);
	}

	// <haxedef name="electron-external-links" />
	public function testAHaxedefOpensLinksInTheSystemBrowser():Void
	{
		output.update(project('<haxedef name="$DEFINE" />'));

		assertOpensLinksExternally(output.read("haxe/ElectronSetup.hx"));
	}

	// <define name="electron-external-links" />
	public function testADefineOpensLinksInTheSystemBrowser():Void
	{
		output.update(project('<define name="$DEFINE" />'));

		assertOpensLinksExternally(output.read("haxe/ElectronSetup.hx"));
	}

	// lime update electron -Delectron-external-links, run as the tools run it, since they copy the command
	// line's defines into the project's haxedefs themselves once it is read. The test used to do that copy
	// itself, so it passed with the tools' own copy removed (#2693)
	public function testTheDefineOnTheCommandLineOpensLinksInTheSystemBrowser():Void
	{
		// Lime's own include.xml gives the templates, as an application's project does
		fixture.write("project.xml", project('<haxelib name="lime" />'));

		var printed = fixture.runTools(["update", "html5", "-electron", "-D" + DEFINE]);
		var setup = Path.combine(fixture.directory, "Export/electron/haxe/ElectronSetup.hx");

		Assert.isTrue(FileSystem.exists(setup), "lime update electron wrote no ElectronSetup.hx: " + printed);
		if (FileSystem.exists(setup)) assertOpensLinksExternally(File.getContent(setup));
	}

	// The same update without the define leaves links in Electron, so the define is what changes it
	public function testTheToolsWithoutTheDefineLeaveLinksInElectron():Void
	{
		fixture.write("project.xml", project('<haxelib name="lime" />'));

		var printed = fixture.runTools(["update", "html5", "-electron"]);
		var setup = Path.combine(fixture.directory, "Export/electron/haxe/ElectronSetup.hx");

		Assert.isTrue(FileSystem.exists(setup), "lime update electron wrote no ElectronSetup.hx: " + printed);
		if (FileSystem.exists(setup)) Assert.isTrue(File.getContent(setup).indexOf("openLinksExternally") == -1, "links open in the system's browser without the define");
	}

	// The written code is compiled as the build compiles it, with a stand-in for hxnodejs
	public function testTheMainProcessCompilesWithAndWithoutTheDefine():Void
	{
		output.update(project());
		var plain = compile();
		if (plain == null) return;

		output.update(project('<haxedef name="$DEFINE" />'));
		var external = compile();

		Assert.isTrue(plain.indexOf("ElectronApp.on(\"ready\"") > -1 || plain.indexOf("ElectronApp.on('ready'") > -1, "the main process did not compile as expected");
		Assert.isTrue(plain.indexOf("openExternal") == -1, "ElectronSetup.js opens links externally without the define");
		Assert.isTrue(plain.indexOf(".shell") == -1, "ElectronSetup.js requires Electron's shell without the define");

		Assert.notNull(external, "ElectronSetup.hx does not compile with the define");
		if (external == null) return;

		Assert.isTrue(external.indexOf("setWindowOpenHandler") > -1);
		Assert.isTrue(external.indexOf("\"new-window\"") > -1 || external.indexOf("'new-window'") > -1);
		Assert.isTrue(external.indexOf("require(\"electron\").shell") > -1);
		Assert.isTrue(external.indexOf(".openExternal(") > -1);
	}

	private function assertOpensLinksExternally(setup:String, ?pos:haxe.PosInfos):Void
	{
		Assert.isTrue(setup.indexOf("::") == -1, "a template tag was left in ElectronSetup.hx", pos);

		// Each window is given the handler once it is made, before its page loads
		var created = setup.indexOf("ElectronSetup.window = new ElectronBrowserWindow(config);");
		var handled = setup.indexOf("openLinksExternally(ElectronSetup.window.webContents);");
		var loaded = setup.indexOf("ElectronSetup.window.loadURL(");

		Assert.isTrue(created > -1 && handled > created && loaded > handled, "the window is not given the handler between being made and loading", pos);
		Assert.isTrue(setup.indexOf("static function openLinksExternally(") > -1, pos);
		Assert.isTrue(setup.indexOf("ElectronShell.openExternal(") > -1, pos);
	}

	/**
		Compiles the ElectronSetup.hx that `update()` wrote, as the second part of the build's
		HXML does, and gives the JavaScript, or null when it fails. Without a Haxe compiler here,
		the test passes and says so.
	**/
	private function compile():String
	{
		fixture.write("stand-in/js/Node.hx", "package js;

extern class Node
{
	public static var __dirname(get, never):String;
	public static var process(get, never):Dynamic;

	private static inline function get___dirname():String return js.Syntax.code(\"__dirname\");
	private static inline function get_process():Dynamic return js.Syntax.code(\"process\");
}");

		var script = output.path("bin/ElectronSetup.js");
		if (FileSystem.exists(script)) FileSystem.deleteFile(script);

		var arguments = [
			"-js", script,
			"-cp", output.path("haxe"),
			"-cp", Path.combine(fixture.directory, "stand-in"),
			"-main", "ElectronSetup",
			"-dce", "full",
			"-D", "electron",
			"-D", "html5",
			"-D", "html"
		];

		var code:Int;
		var errors:String;

		try
		{
			var process = new Process("haxe", arguments);
			process.stdout.readAll();
			errors = process.stderr.readAll().toString();
			code = process.exitCode();
			process.close();
		}
		catch (e:Dynamic)
		{
			trace("The Haxe compiler can't run here, so ElectronSetup.hx was not compiled");
			Assert.pass();
			return null;
		}

		if (code != 0)
		{
			Assert.fail("ElectronSetup.hx does not compile: " + errors);
			return null;
		}

		return File.getContent(script);
	}

	private static function project(extra:String = ""):String
	{
		return '<project>
			<app main="Main" file="MyApplication" path="Export" />
			$extra
		</project>';
	}
}
