import hxp.Path;
import sys.io.Process;
import utest.Assert;
import utest.Test;

/**
	Lime's classes on Node.js: JavaScript with the `nodejs` define and without `html5`, as OpenFL's npm package builds
	its command-line tools from Lime's sources. A view is one of JavaScript's typed arrays there, as in a browser, but
	what isn't HTML5 often takes the code of native targets, where Lime has its own. No other test or sample compiles
	for Node.js.
**/
class NodeJSSourceTest extends Test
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

	// WebGL2RenderContext read the length and the element size of a native view, and AudioBuffer.readSamples() took the
	// array's buffer for Bytes, so in 8.4.0 any class that reached either stopped a build that 8.3.2 compiled. This
	// compiles every public class but the tools', with a stand-in for the one type they use of hxnodejs
	public function testEveryPublicClassCompiles():Void
	{
		fixture.write("Main.hx", "class Main { static function main() {} }");
		fixture.write("js/node/Buffer.hx", "package js.node;

extern class Buffer
{
	public function new(data:String, encoding:String);
	public function toString(encoding:String):String;
}");

		var arguments = [
			"-js", Path.combine(fixture.directory, "main.js"),
			"--no-output",
			"-cp", fixture.directory,
			"-cp", Path.combine(LimeRepo.path(), "src"),
			"-main", "Main",
			"-D", "lime",
			"-D", "nodejs",
			"-D", "nocffi",
			"-D", "disable-cffi",
			"-D", "commonjs",
			"--macro", "allowPackage('sys')",
			"--macro", "include('lime', true, ['lime._internal', 'lime.tools'])"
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
			trace("The Haxe compiler can't run here, so Lime was not compiled for Node.js");
			Assert.pass();
			return;
		}

		Assert.equals(0, code, "Lime does not compile for Node.js: " + errors);
	}
}
