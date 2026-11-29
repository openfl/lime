package net;

#if (js && html5)
import haxe.io.Bytes;
import haxe.Timer;
import lime.net.HTTPRequest;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`HTTPRequest` in a browser, through `XMLHttpRequest`, against the server the page came from.

	The HTTP tests of the other targets run their own servers, which a page cannot, so these load
	the test's own assets and ask for one that is not there. They check what the native backend and
	its tests hold for every target: an error status fails with its status and body, and a load that
	is cancelled or replaced by another is dropped.
**/
class HTML5HTTPRequestTest extends Test
{
	#if (js && html5)
	private static inline var TEXT = "assets/mono-OFL.txt";
	private static inline var OTHER_TEXT = "assets/variable-OFL.txt";
	#end

	public function new()
	{
		super();
	}

	#if (js && html5)
	private var cleanups:Array<Void->Void> = [];

	public function teardown():Void
	{
		for (cleanup in cleanups) cleanup();
		cleanups = [];
	}

	/** An error status fails the load with that status, and the body of the answer as `responseData` **/
	@:timeout(10000)
	public function testAMissingFileFailsWithItsStatusAndBody(async:Async):Void
	{
		var request = new HTTPRequest<String>();
		request.load("assets/there-is-no-such-file.txt").onComplete(function(_)
		{
			Assert.fail("a file that is not there loaded");
			async.done();
		}).onError(function(error)
		{
			Assert.equals(404, error);
			Assert.equals(404, request.responseStatus);
			Assert.isTrue(request.responseData != null && request.responseData.length > 0, "the error's body was " + request.responseData);
			async.done();
		});
	}

	/** With `enableResponseHeaders`, the answer's headers, each name with its value **/
	@:timeout(10000)
	public function testTheResponseHeadersAreReadWhenAskedFor(async:Async):Void
	{
		var request = new HTTPRequest<String>();
		request.enableResponseHeaders = true;
		request.load(TEXT).onComplete(function(text)
		{
			var encoding:String = null;
			var length:String = null;
			var type:String = null;
			if (request.responseHeaders != null)
			{
				for (header in request.responseHeaders)
				{
					switch (header.name.toLowerCase())
					{
						case "content-encoding": encoding = header.value;
						case "content-length": length = header.value;
						case "content-type": type = header.value;
						default:
					}
				}
			}

			Assert.equals(200, request.responseStatus);
			Assert.isTrue(type != null && type.indexOf("text/plain") == 0, "the headers were " + request.responseHeaders);

			// A server that compresses the file, as the test server may, gives the length of what it sent
			if (encoding == null || encoding == "identity")
			{
				Assert.equals(Std.string(Bytes.ofString(text).length), length, "the headers were " + request.responseHeaders);
			}
			else
			{
				Assert.isTrue(length == null || Std.parseInt(length) > 0, "the headers were " + request.responseHeaders);
			}
			async.done();
		}).onError(function(error)
		{
			Assert.fail(TEXT + " did not load: " + error);
			async.done();
		});
	}

	/**
		`cancel()` stops the load, as `URLLoader.close()` does, also one that waits its turn behind
		the loads the page already has under way
	**/
	@:timeout(20000)
	public function testALoadCancelledWhileItWaitsItsTurnIsNotMade(async:Async):Void
	{
		whenNoLoadsAreUnderWay(function(active) cancelsWhileWaiting(active, async));
	}

	private static function cancelsWhileWaiting(active:Int, async:Async):Void
	{
		var limit:Int = @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.requestLimit;
		var pending = 0;

		for (i in 0...limit - active)
		{
			pending++;
			new HTTPRequest<String>().load(TEXT + "?fill=" + i).onComplete(function(_) pending--).onError(function(_) pending--);
		}

		var waiting = new HTTPRequest<String>();
		var outcome:String = null;
		waiting.load(OTHER_TEXT + "?queued").onComplete(function(_) outcome = "completed").onError(function(error) outcome = "error " + error);
		waiting.cancel();

		waitUntil(function() return pending == 0, function(_)
		{
			Timer.delay(function()
			{
				Assert.isTrue(outcome != "completed", "the cancelled load " + outcome);
				Assert.equals(active, @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.activeRequests, "loads still counted as under way");
				async.done();
			}, 500);
		});
	}

	/**
		Loading a request again while it loads drops the first load, which never completes, and the
		second gives its own answer, as on native targets (HTTPRequestTest.testLoadingAgainWhileALoadRuns).
		Each load ends, so the page's count of loads under way, which holds new ones back past 17,
		comes back to where it was.
	**/
	@:timeout(20000)
	public function testLoadingAgainWhileALoadRunsDropsTheFirst(async:Async):Void
	{
		var errors = catchErrors();
		whenNoLoadsAreUnderWay(function(active) loadsAgain(active, errors, async));
	}

	private static function loadsAgain(active:Int, errors:Void->Array<String>, async:Async):Void
	{
		var request = new HTTPRequest<String>();
		var first:String = null;
		var second:String = null;

		request.load(TEXT).onComplete(function(_) first = "completed").onError(function(error) first = "error " + error);
		request.load(OTHER_TEXT).onComplete(function(text) second = text).onError(function(error) second = "error " + error);

		var expected:String = null;
		new HTTPRequest<String>().load(OTHER_TEXT + "?compare").onComplete(function(text) expected = text);

		waitUntil(function() return second != null && expected != null, function(_)
		{
			Timer.delay(function()
			{
				Assert.equals(expected, second, "the second load gave " + (second == null ? null : second.substr(0, 40)));
				Assert.isTrue(first != "completed", "the first load completed after the request was loaded again");
				Assert.equals(active, @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.activeRequests, "loads still counted as under way");
				Assert.equals(0, errors().length, "the loads threw: " + errors().join("; "));
				async.done();
			}, 800);
		});
	}

	/**
		Nothing more is reported for a load that is cancelled, as with `URLLoader.close()`, which
		dispatches no `ioError`, and as `NativeHTTPRequest.cancel()` has it
	**/
	@:timeout(10000)
	public function testACancelledLoadReportsNothing(async:Async):Void
	{
		var request = new HTTPRequest<String>();
		var heard = [];
		request.load(TEXT).onComplete(function(_) heard.push("complete")).onError(function(error) heard.push("error " + error));
		request.cancel();

		Timer.delay(function()
		{
			Assert.equals("", heard.join(", "), "the cancelled load reported");
			async.done();
		}, 800);
	}

	// Helpers

	/**
		The page's own loads, of the assets it preloads as the tests start, come first, as the count of
		loads under way is what is checked. It is given, as one dropped earlier never comes off it.
	**/
	private static function whenNoLoadsAreUnderWay(done:Int->Void):Void
	{
		var deadline = Timer.stamp() + 8;
		var timer = new Timer(20);
		var ended = false;
		timer.run = function()
		{
			if (ended) return;
			var active:Int = @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.activeRequests;
			var queued:Int = @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.requestQueue.length;
			if ((active > 0 || queued > 0) && Timer.stamp() < deadline) return;
			ended = true;
			timer.stop();
			// A moment more, for a load counted as under way that will never end to be the only one left
			Timer.delay(function() done(@:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.activeRequests), 200);
		};
	}

	/** Collects what the page's listeners throw, until the test ends **/
	private function catchErrors():Void->Array<String>
	{
		var errors:Array<String> = [];
		var listener = function(event:Dynamic)
		{
			errors.push(Std.string(event.message));
			event.preventDefault();
		};
		js.Browser.window.addEventListener("error", listener);
		cleanups.push(function() js.Browser.window.removeEventListener("error", listener));
		return function() return errors;
	}

	private static function waitUntil(condition:Void->Bool, then:Bool->Void, seconds:Float = 8):Void
	{
		var deadline = Timer.stamp() + seconds;
		var timer = new Timer(10);
		var ended = false;
		timer.run = function()
		{
			if (ended) return;
			var met = condition();
			if (met || Timer.stamp() >= deadline)
			{
				ended = true;
				timer.stop();
				then(met);
			}
		};
	}
	#end
}
