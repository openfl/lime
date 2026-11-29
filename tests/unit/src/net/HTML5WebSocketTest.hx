package net;

#if (js && html5)
import haxe.Timer;
import lime.net.WebSocket;
import lime.net.WebSocketError;
import lime.utils.Bytes;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	`WebSocket` in a browser, on the page's own `WebSocket`, for what needs no server: connects that
	fail, and closing one before it opens.

	`WebSocket.onError` is "dispatched when the connection could not be made, or ended because
	something went wrong", and `onClose` follows it, with 1006 for a connection that never opened.
	`close()` on "a connection not yet open closes [it] at once", and `connect` on a socket that
	has a connection lets that one go "with no events dispatched for it". wsproto, which native
	targets run on, takes its owner's own close of a connection not yet open as no failure.

	`.invalid` is a name that never resolves (RFC 6761).
**/
class HTML5WebSocketTest extends Test
{
	#if (js && html5)
	private static inline var NOWHERE = "ws://lime-test.invalid/";
	private static inline var OTHER_NOWHERE = "ws://lime-test-other.invalid/";
	#end

	public function new()
	{
		super();
	}

	#if (js && html5)
	@:timeout(15000)
	public function testAConnectThatFailsGivesAnErrorThenACloseOf1006(async:Async):Void
	{
		var socket = new WebSocket();
		var heard = listen(socket);
		socket.connect(NOWHERE);

		Assert.isFalse(socket.connected);
		Assert.isFalse(socket.send(Bytes.ofString("early")), "a message was sent before the connection opened");
		Assert.isFalse(socket.sendText("early"), "a text was sent before the connection opened");

		waitUntil(function() return heard.indexOf("close 1006") > -1, function(_)
		{
			Timer.delay(function()
			{
				Assert.equals("error " + WebSocketError.CONNECT_FAILED + ", close 1006", heard.join(", "));
				Assert.isFalse(socket.connected);
				async.done();
			}, 300);
		});
	}

	@:timeout(10000)
	public function testAURLThatIsNotAWebSocketsGivesAnErrorThenACloseOf1006(async:Async):Void
	{
		var socket = new WebSocket();
		var heard = listen(socket);
		socket.connect("this is not a URL");

		Timer.delay(function()
		{
			Assert.equals("error " + WebSocketError.CONNECT_FAILED + ", close 1006", heard.join(", "));
			async.done();
		}, 300);
	}

	/** The application's own `close()` of a connection that has not opened is no failure: it closes, and that is all **/
	@:timeout(15000)
	public function testClosingAConnectionNotYetOpenIsNoFailure(async:Async):Void
	{
		var socket = new WebSocket();
		var heard = listen(socket);
		socket.connect(NOWHERE);
		socket.close();

		Timer.delay(function()
		{
			var closes = heard.filter(function(event) return StringTools.startsWith(event, "close"));
			var errors = heard.filter(function(event) return StringTools.startsWith(event, "error"));
			Assert.equals(1, closes.length, "heard " + heard.join(", "));
			Assert.equals(0, errors.length, "closing a connection not yet open was reported as a failure: " + heard.join(", "));
			Assert.isFalse(socket.connected);
			async.done();
		}, 2000);
	}

	/** Connecting again lets the first connection go without events, so only the second is heard of **/
	@:timeout(15000)
	public function testConnectingAgainLetsTheFirstConnectionGoWithoutEvents(async:Async):Void
	{
		var socket = new WebSocket();
		var heard = listen(socket);
		socket.connect(NOWHERE);
		socket.connect(OTHER_NOWHERE);

		Assert.equals(OTHER_NOWHERE, socket.url);

		waitUntil(function() return heard.indexOf("close 1006") > -1, function(_)
		{
			Timer.delay(function()
			{
				Assert.equals("error " + WebSocketError.CONNECT_FAILED + ", close 1006", heard.join(", "));
				async.done();
			}, 1000);
		});
	}

	// Helpers

	private static function listen(socket:WebSocket):Array<String>
	{
		var heard:Array<String> = [];
		socket.onConnect.add(function() heard.push("connect"));
		socket.onError.add(function(error, _) heard.push("error " + error));
		socket.onClose.add(function(code, _) heard.push("close " + code));
		return heard;
	}

	private static function waitUntil(condition:Void->Bool, then:Bool->Void, seconds:Float = 10):Void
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
