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

	/**
		An image that isn't there fails its load with a message that names it and the server's status, as the
		preloader reports it, where the message was null (#2052). An image element, which browsers have `onprogress`
		on, and XMLHttpRequest, which is used where they don't, are each checked
	**/
	@:timeout(10000)
	public function testAMissingImageFailsWithItsStatus(async:Async):Void
	{
		missingImageFails(async, false);
	}

	@:timeout(10000)
	public function testAMissingImageFailsWithItsStatusThroughXMLHttpRequest(async:Async):Void
	{
		missingImageFails(async, true);
	}

	/** Data that is no image fails its load as data that won't decode, where through XMLHttpRequest it never ended (#2052) **/
	@:timeout(10000)
	public function testDataThatIsNoImageFailsTheLoad(async:Async):Void
	{
		noImageFails(async, false);
	}

	@:timeout(10000)
	public function testDataThatIsNoImageFailsTheLoadThroughXMLHttpRequest(async:Async):Void
	{
		noImageFails(async, true);
	}

	/**
		Image loads that fail on the network give back their place among the page's loads under way, where through
		XMLHttpRequest each kept it, so once as many had failed as the page runs at once, no load started again, and
		say why (#2052)
	**/
	@:timeout(25000)
	public function testFailedImageLoadsLeaveNoLoadUnderWay(async:Async):Void
	{
		failedLoadsLeaveNone(async, false);
	}

	@:timeout(25000)
	public function testFailedImageLoadsLeaveNoLoadUnderWayThroughXMLHttpRequest(async:Async):Void
	{
		failedLoadsLeaveNone(async, true);
	}

	/**
		A Content-Type header names the data whatever its case, as header names have none (RFC 9110 section 5.1). The
		browser joins the values of a header that is set twice, so the server was sent two types. It is used over the
		type a request starts with too
	**/
	@:timeout(10000)
	public function testAContentTypeHeaderNamesTheDataInAnyCase(async:Async):Void
	{
		var prototype:Dynamic = js.Syntax.code("XMLHttpRequest.prototype");
		var original:Dynamic = prototype.setRequestHeader;
		var types:Array<String> = [];
		prototype.setRequestHeader = function(name:String, value:String)
		{
			if (name.toLowerCase() == "content-type") types.push(value);
		};
		cleanups.push(function() prototype.setRequestHeader = original);

		for (name in ["Content-Type", "content-type"]) for (keepsType in [false, true])
		{
			types = [];
			var request = new HTTPRequest<String>();
			request.method = POST;
			if (!keepsType) request.contentType = null;
			request.headers.push(new lime.net.HTTPRequestHeader(name, "application/json"));
			request.data = Bytes.ofString("{}");
			// The headers are set as the load starts
			request.load(TEXT + "?typed");
			request.cancel();
			Assert.same(["application/json"], types, "with a " + name + " header, the types set were " + types);
		}

		async.done();
	}

	/**
		A field whose name has `[]` and whose value is an array is sent once for each item, with an `&` between them. It
		was `&amp;`, so a server read every item but the first as a field named `amp;` and the name
	**/
	@:timeout(10000)
	public function testAnArrayIsSentAsAFieldForEachItem(async:Async):Void
	{
		var prototype:Dynamic = js.Syntax.code("XMLHttpRequest.prototype");
		var open:Dynamic = prototype.open;
		var send:Dynamic = prototype.send;
		var urls:Array<String> = [];
		var bodies:Array<Dynamic> = [];
		prototype.open = function(method:String, url:String) urls.push(url);
		prototype.send = function(data:Dynamic) bodies.push(data);
		var setRequestHeader:Dynamic = prototype.setRequestHeader;
		prototype.setRequestHeader = function(name:String, value:String) {};
		cleanups.push(function()
		{
			prototype.open = open;
			prototype.send = send;
			prototype.setRequestHeader = setRequestHeader;
		});

		var expected = "a%5B%5D=1&a%5B%5D=x%20%26%20y&a%5B%5D=3";
		for (method in ([GET, POST] : Array<lime.net.HTTPRequestMethod>))
		{
			var request = new HTTPRequest<String>();
			request.method = method;
			request.formData.set("a[]", ["1", "x & y", "3"]);
			request.load(TEXT);
			request.cancel();
		}

		Assert.same([TEXT + "?" + expected, TEXT], urls);
		Assert.equals(2, bodies.length);
		Assert.equals(expected, bodies[1]);
		async.done();
	}

	private function missingImageFails(async:Async, xmlHttpRequest:Bool):Void
	{
		var through = useImagePath(xmlHttpRequest);
		var path = "assets/there-is-no-such-image.png";
		lime.graphics.Image.loadFromFile(path).onComplete(function(_)
		{
			Assert.fail("an image that is not there loaded" + through);
			async.done();
		}).onError(function(error:Dynamic)
		{
			var message = Std.string(Reflect.field(error, "error"));
			Assert.isTrue(message.indexOf(path) > -1 && message.indexOf("404") > -1, "the error was " + message + through);
			async.done();
		});
	}

	private function noImageFails(async:Async, xmlHttpRequest:Bool):Void
	{
		var through = useImagePath(xmlHttpRequest);
		var settled = false;
		lime.graphics.Image.loadFromFile(TEXT + "?as-image").onComplete(function(image)
		{
			settled = true;
			Assert.fail("text loaded as an image of " + image.width + " by " + image.height + through);
			async.done();
		}).onError(function(error:Dynamic)
		{
			settled = true;
			// The file is there, so it failed as data, not as a missing file
			var message = Std.string(Reflect.field(error, "error"));
			Assert.isTrue(message.indexOf(TEXT) > -1 && message.indexOf("404") == -1
				&& (message.indexOf("decode") > -1 || message.indexOf("no PNG") > -1), "the error was " + message + through);
			async.done();
		});
		Timer.delay(function() if (!settled)
		{
			settled = true;
			Assert.fail("the load of data that is no image never ended" + through);
			async.done();
		}, 8000);
	}

	private function failedLoadsLeaveNone(async:Async, xmlHttpRequest:Bool):Void
	{
		var through = useImagePath(xmlHttpRequest);
		whenNoLoadsAreUnderWay(function(active)
		{
			var limit:Int = @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.requestLimit;
			var pending = 0;
			var messages = [];

			for (i in 0...limit + 2)
			{
				pending++;
				lime.graphics.Image.loadFromFile("http://lime-test.invalid/image-" + i + ".png").onComplete(function(_) pending--)
					.onError(function(error:Dynamic)
					{
						messages.push(Std.string(Reflect.field(error, "error")));
						pending--;
					});
			}

			waitUntil(function() return pending == 0, function(ended)
			{
				Assert.isTrue(ended, "of " + (limit + 2) + " image loads that fail, " + pending + " never ended" + through);
				Assert.equals(active, @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.activeRequests,
					"failed loads still counted as under way" + through);
				if (messages.length > 0) Assert.isTrue(messages[0].indexOf("lime-test.invalid") > -1, "the error was " + messages[0] + through);
				async.done();
			}, 12);
		});
	}

	/**
		Images load through an element where the browser has its `onprogress`, as every current one does, and through
		XMLHttpRequest where it doesn't: the latter is chosen here for the test, and the browser's own choice comes back
		after it. Gives what to add to a message to say which
	**/
	private function useImagePath(xmlHttpRequest:Bool):String
	{
		var saved:Null<Bool> = @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.supportsImageProgress;
		cleanups.push(function() @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.supportsImageProgress = saved);
		if (xmlHttpRequest) @:privateAccess lime._internal.backend.html5.HTML5HTTPRequest.supportsImageProgress = false;
		return xmlHttpRequest ? ", through XMLHttpRequest" : "";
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
