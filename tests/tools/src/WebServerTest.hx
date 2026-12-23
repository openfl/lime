import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import hxp.Path;
import sys.FileSystem;
import sys.net.Host;
import sys.net.Socket;
import sys.io.Process;
import utest.Assert;
import utest.Test;

/**
	The server `lime test html5` and `lime run html5` serve the output folder with. CHANGELOG 8.4.0:
	it is CrossByte's `HTTPServer`, "chosen over snake-server because it answers range requests,
	which audio and video need to seek", and it "listens on `127.0.0.1` unless `--host=0.0.0.0`
	lets other devices reach it". `WebServer`'s doc comment adds that "Pages are never cached, any
	origin may read them, and media seeks with range requests". Ranges are read as RFC 9110
	section 14 gives them.

	The server is run by Lime's own tools, `tools/tools.n`, as `haxelib run lime` runs it, since these
	tests are built without CrossByte. Where the tools aren't built, as before `lime rebuild tools`,
	the tests pass, saying why.
**/
class WebServerTest extends Test
{
	private static inline var REFRESH_REQUESTS = 600;
	private static inline var SIZE = 1000;

	private var data:Bytes;
	private var fixture:Fixture;
	private var port:Int;
	private var server:Process;
	private var toolsBuilt:Bool;

	public function new()
	{
		super();
	}

	public function setupClass():Void
	{
		fixture = new Fixture();
		fixture.write("project.xml", '<project>
			<meta title="Web Server" />
			<app main="Main" file="WebServer" path="Export" />
		</project>');
		fixture.write("Main.hx", "class Main {}");
		fixture.write("Export/html5/bin/index.html", "<!DOCTYPE html><title>Web Server</title>");
		fixture.write("Export/html5/bin/a b.txt", "a space");

		data = Bytes.alloc(SIZE);
		for (i in 0...SIZE)
		{
			data.set(i, (i * 7 + 3) & 0xFF);
		}
		sys.io.File.saveBytes(Path.combine(fixture.directory, "Export/html5/bin/sound.bin"), data);

		var tools = Path.combine(LimeRepo.path(), "tools/tools.n");
		toolsBuilt = FileSystem.exists(tools);
		if (!toolsBuilt) return;

		port = freePort();
		var cwd = Sys.getCwd();
		var previousConfig = Sys.getEnv("LIME_CONFIG");
		Sys.putEnv("LIME_CONFIG", Path.combine(fixture.directory, "config.xml"));
		Sys.setCwd(LimeRepo.path());

		try
		{
			server = new Process("neko", [tools, "run", "html5", "-nolaunch", "--port=" + port, "-nocolor", "--haxelib-lime=" + LimeRepo.path(), fixture.directory]);
		}
		catch (e:Dynamic)
		{
			server = null;
		}

		Sys.setCwd(cwd);
		Environment.restore("LIME_CONFIG", previousConfig);

		if (server != null && !waitForServer(20))
		{
			stopServer();
		}
	}

	public function teardownClass():Void
	{
		stopServer();
		fixture.dispose();
	}

	public function testAPageIsServedAndNeverCached():Void
	{
		var response = request("/index.html");
		if (response == null) return;

		Assert.equals(200, response.status);
		Assert.equals("<!DOCTYPE html><title>Web Server</title>", response.body.toString());
		Assert.equals("no-store", response.header("cache-control"));
	}

	public function testAnyOriginMayReadWhatIsServed():Void
	{
		var response = request("/index.html", ["Origin: http://example.com"]);
		if (response == null) return;

		Assert.equals(200, response.status);
		var allowed = response.header("access-control-allow-origin");
		Assert.isTrue(allowed == "*" || allowed == "http://example.com", "Access-Control-Allow-Origin is " + allowed);
	}

	public function testTheFolderGivesItsIndexPage():Void
	{
		var response = request("/");
		if (response == null) return;

		Assert.equals(200, response.status);
		Assert.equals("<!DOCTYPE html><title>Web Server</title>", response.body.toString());
	}

	public function testANameWithASpaceIsServed():Void
	{
		var response = request("/a%20b.txt");
		if (response == null) return;

		Assert.equals(200, response.status);
		Assert.equals("a space", response.body.toString());
	}

	public function testAFileThatIsNotThereIsNotFound():Void
	{
		var response = request("/missing.txt");
		if (response == null) return;

		Assert.equals(404, response.status);
	}

	public function testTheServerSaysItTakesRanges():Void
	{
		var response = request("/sound.bin");
		if (response == null) return;

		Assert.equals(200, response.status);
		Assert.equals("bytes", response.header("accept-ranges"));
		Assert.equals(SIZE, response.body.length);
	}

	public function testARangeIsServedAsPartialContent():Void
	{
		assertRange("bytes=10-19", 10, 19);
	}

	public function testARangeToTheEndIsServed():Void
	{
		assertRange("bytes=500-", 500, SIZE - 1);
		// As a media element asks first
		assertRange("bytes=0-", 0, SIZE - 1);
	}

	public function testTheLastBytesAreServedForASuffixRange():Void
	{
		assertRange("bytes=-100", SIZE - 100, SIZE - 1);
	}

	public function testARangePastTheEndIsCutToTheEnd():Void
	{
		assertRange("bytes=990-5000", 990, SIZE - 1);
	}

	// RFC 9110 15.5.17: 416, with the length the ranges were measured against
	public function testARangeThatStartsPastTheEndIsNotSatisfiable():Void
	{
		var response = request("/sound.bin", ["Range: bytes=" + SIZE + "-"]);
		if (response == null) return;

		Assert.equals(416, response.status);
		Assert.equals("bytes */" + SIZE, response.header("content-range"));
	}

	// openfl/lime#2818: the browser asks for every asset again on each refresh, as nothing is cached,
	// and CrossByte's server takes 240 requests a minute from one address unless told otherwise
	public function testRefreshingAPageWithManyAssetsIsNeverRefused():Void
	{
		if (server == null)
		{
			skipped();
			return;
		}

		for (i in 0...REFRESH_REQUESTS)
		{
			var response = request("/index.html");
			if (response == null) return;

			if (response.status != 200)
			{
				Assert.fail("request " + (i + 1) + " of " + REFRESH_REQUESTS + " was answered " + response.status);
				return;
			}
		}

		Assert.pass();
	}

	// Another device reaches the server only when --host lets it
	public function testTheServerListensOnTheLoopbackAlone():Void
	{
		if (server == null)
		{
			skipped();
			return;
		}

		var address:String = null;

		try
		{
			address = new Host(Host.localhost()).toString();
		}
		catch (e:Dynamic) {}

		if (address == null || StringTools.startsWith(address, "127.") || address == "0.0.0.0")
		{
			trace("This machine has no address but the loopback, so whether the server is reached from elsewhere was not checked");
			Assert.pass();
			return;
		}

		var socket = new Socket();
		var reached = false;

		try
		{
			socket.setTimeout(3);
			socket.connect(new Host(address), port);
			reached = true;
		}
		catch (e:Dynamic) {}

		socket.close();
		Assert.isFalse(reached, "the server was reached on " + address);
	}

	private function assertRange(range:String, first:Int, last:Int, ?pos:haxe.PosInfos):Void
	{
		var response = request("/sound.bin", ["Range: " + range]);
		if (response == null) return;

		Assert.equals(206, response.status, range, pos);
		Assert.equals("bytes " + first + "-" + last + "/" + SIZE, response.header("content-range"), range, pos);
		Assert.equals(last - first + 1, response.body.length, range, pos);

		if (response.body.length == last - first + 1)
		{
			Assert.equals(0, response.body.compare(data.sub(first, last - first + 1)), range + " gave other bytes", pos);
		}
	}

	/** Sends a GET for `path` and reads the response, or gives null, passing, where there is no server **/
	private function request(path:String, headers:Array<String> = null):Response
	{
		if (server == null)
		{
			skipped();
			return null;
		}

		var socket = new Socket();

		try
		{
			socket.setTimeout(10);
			socket.connect(new Host("127.0.0.1"), port);

			var text = "GET " + path + " HTTP/1.1\r\nHost: 127.0.0.1:" + port + "\r\nConnection: close\r\n";
			if (headers != null) for (header in headers) text += header + "\r\n";
			socket.output.writeString(text + "\r\n");
			socket.output.flush();

			var response = new Response();
			var status = socket.input.readLine();
			response.status = Std.parseInt(status.split(" ")[1]);

			while (true)
			{
				var line = socket.input.readLine();
				if (line == "") break;

				var colon = line.indexOf(":");
				if (colon > 0) response.headers.set(StringTools.trim(line.substr(0, colon)).toLowerCase(), StringTools.trim(line.substr(colon + 1)));
			}

			var length = Std.parseInt(response.header("content-length"));
			var body = new BytesBuffer();

			if (length != null && length > 0)
			{
				body.add(socket.input.read(length));
			}

			response.body = body.getBytes();
			socket.close();
			return response;
		}
		catch (e:Dynamic)
		{
			socket.close();
			Assert.fail("GET " + path + " failed: " + e);
			return null;
		}
	}

	private function skipped(?pos:haxe.PosInfos):Void
	{
		if (toolsBuilt)
		{
			Assert.fail("Lime's tools started no server on port " + port, pos);
			return;
		}

		trace("Lime's tools are not built here, so the server they run was not tested");
		Assert.pass();
	}

	private function waitForServer(seconds:Float):Bool
	{
		var end = haxe.Timer.stamp() + seconds;

		while (haxe.Timer.stamp() < end)
		{
			var socket = new Socket();

			try
			{
				socket.connect(new Host("127.0.0.1"), port);
				socket.close();
				return true;
			}
			catch (e:Dynamic)
			{
				socket.close();
			}

			Sys.sleep(0.2);
		}

		return false;
	}

	private function stopServer():Void
	{
		if (server == null) return;

		try
		{
			server.kill();
			// Windows ends a process after kill() returns, and won't remove the fixture's
			// folder while the server still has it as its working directory
			server.exitCode(true);
			server.close();
		}
		catch (e:Dynamic) {}

		server = null;
	}

	private static function freePort():Int
	{
		var socket = new Socket();
		socket.bind(new Host("127.0.0.1"), 0);
		var port = socket.host().port;
		socket.close();
		return port;
	}
}

private class Response
{
	public var body:Bytes;
	public var headers = new Map<String, String>();
	public var status:Int;

	public function new() {}

	public function header(name:String):String
	{
		return headers.get(name);
	}
}
