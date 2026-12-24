package net;

import haxe.Timer;
import lime.net.WebSocket;
import lime.net.WebSocketError;
import lime.net.WebSocketServer;
import lime.utils.Bytes;
import utest.Assert;
import utest.Test;

/**
	WebSockets between a server and its clients in this process, over
	loopback TCP. Their events are dispatched as the application's loop
	runs, and these tests run that part of it themselves while they wait,
	through the hook the loop calls once there is a WebSocket.
**/
@:access(lime._internal.backend.native.NativeApplication)
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime._internal.backend.native.NativeWebSocket)
@:access(lime.net.WebSocket)
@:access(net.HTTPSTest)
class WebSocketTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && sys)
	private var servers:Array<WebSocketServer>;
	private var sockets:Array<WebSocket>;

	public function setup():Void
	{
		servers = [];
		sockets = [];
	}

	public function teardown():Void
	{
		for (socket in sockets) socket.close();
		for (server in servers) server.close();
		pump(function() return false, 0.05);
	}

	public function testIsSupported():Void
	{
		Assert.isTrue(WebSocket.isSupported);
		Assert.isTrue(WebSocketServer.isSupported);
	}

	public function testMessagesGoBothWays():Void
	{
		var server = echoServer();
		var client = track(new WebSocket());
		var connected = false;
		var texts:Array<String> = [];
		var datas:Array<Bytes> = [];
		client.onConnect.add(function() connected = true);
		client.onText.add(function(text) texts.push(text));
		client.onData.add(function(data) datas.push(data));
		client.connect("ws://127.0.0.1:" + server.localPort + "/echo");

		Assert.isFalse(client.sendText("too early"));
		Assert.isTrue(pump(function() return connected), "the client did not connect");
		Assert.isTrue(client.connected);
		Assert.equals("127.0.0.1", client.remoteAddress);
		Assert.equals(server.localPort, client.remotePort);

		var sent = [pattern(10, 1), Bytes.alloc(0), pattern(70000, 2), pattern(3 * 1024 * 100, 3)];
		Assert.isTrue(client.sendText("héllo \u{1F600}"));
		for (message in sent) Assert.isTrue(client.send(message));

		Assert.isTrue(pump(function() return texts.length == 1 && datas.length == sent.length), "the echoes did not all arrive");
		Assert.equals("héllo \u{1F600}", texts[0]);
		for (i in 0...sent.length)
		{
			if (i < datas.length) Assert.equals(0, sent[i].compare(datas[i]), "message " + i + " came back changed");
		}
	}

	public function testASubprotocolIsAgreed():Void
	{
		var server = echoServer();
		server.protocols = ["chat.v2", "chat.v1"];
		var client = track(new WebSocket());
		var connected = false;
		client.onConnect.add(function() connected = true);
		client.connect("ws://127.0.0.1:" + server.localPort + "/", ["chat.v1", "chat.v2"]);
		Assert.isTrue(pump(function() return connected));
		Assert.equals("chat.v1", client.protocol);
	}

	public function testAServersSubprotocolsCanChange():Void
	{
		// WebSocketServer.protocols can be set before listening or while it does, and what isn't spoken isn't agreed
		var server = trackServer(new WebSocketServer());
		Assert.isNull(server.protocols);
		server.protocols = ["chat.v2"];
		Assert.isTrue(server.listen(0, "127.0.0.1"));
		Assert.equals("chat.v2", agreed(server, ["chat.v1", "chat.v2"]));

		server.protocols = ["chat.v1"];
		Assert.same(["chat.v1"], server.protocols);
		Assert.equals("chat.v1", agreed(server, ["chat.v2", "chat.v1"]));

		server.protocols = null;
		Assert.isNull(agreed(server, null));
	}

	private function agreed(server:WebSocketServer, protocols:Array<String>):String
	{
		var client = track(new WebSocket());
		var connected = false;
		client.onConnect.add(function() connected = true);
		client.connect("ws://127.0.0.1:" + server.localPort + "/", protocols);
		Assert.isTrue(pump(function() return connected), "the client asking for " + protocols + " did not connect");
		return client.protocol;
	}

	public function testAWebSocketThatHasNotConnected():Void
	{
		// Each member says what it is without a connection, and there is nothing to send through or to end
		var client = track(new WebSocket());
		var heard = 0;
		client.onError.add(function(_, _) heard++);
		client.onClose.add(function(_, _) heard++);
		Assert.isFalse(client.connected);
		Assert.equals(0, client.bytesPending);
		Assert.equals("", client.extensions);
		Assert.isNull(client.protocol);
		Assert.isNull(client.remoteAddress);
		Assert.equals(0, client.remotePort);
		Assert.isNull(client.url);
		Assert.isFalse(client.send(Bytes.ofString("early")));
		Assert.isFalse(client.sendText("early"));
		client.ping();
		client.pong();
		client.close();
		client.maxMessageSize = 2048;
		client.maxQueuedBytes = 4096;
		Assert.equals(2048, client.maxMessageSize);
		Assert.equals(4096, client.maxQueuedBytes);
		pump(function() return false, 0.05);
		Assert.equals(0, heard);

		var server = trackServer(new WebSocketServer());
		Assert.isFalse(server.listening);
		Assert.equals(0, server.localPort);
		server.close();
	}

	public function testNothingIsSentBeforeTheHandshakeIsDone():Void
	{
		var server = echoServer();
		var heard:Array<String> = [];
		server.onConnect.add(function(socket)
		{
			socket.onText.add(function(text) heard.push(text));
			socket.onData.add(function(data) heard.push(data.toString()));
			socket.onPong.add(function(data) heard.push("pong " + data.toString()));
		});

		var client = track(new WebSocket());
		var connected = false;
		client.onConnect.add(function() connected = true);
		client.onPong.add(function(data) heard.push("answer " + data.toString()));
		client.connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isNull(client.remoteAddress);
		Assert.equals(0, client.remotePort);
		client.ping(Bytes.ofString("early"));
		client.pong(Bytes.ofString("early"));
		Assert.isFalse(client.sendText("early"));
		Assert.isFalse(client.send(Bytes.ofString("early")));
		Assert.isTrue(pump(function() return connected), "the client did not connect");

		Assert.isTrue(client.sendText("now"));
		Assert.isTrue(pump(function() return heard.length > 0), "the message did not arrive");
		pump(function() return false, 0.1);
		Assert.same(["now"], heard);
	}

	public function testAServersConnectionHasTheDefaults():Void
	{
		var server = trackServer(new WebSocketServer());
		var taken:WebSocket = null;
		server.onConnect.add(function(socket) taken = track(socket));
		Assert.isTrue(server.listen(0, "127.0.0.1"));
		track(new WebSocket()).connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return taken != null), "the server took no connection");
		if (taken == null) return;

		Assert.isTrue(taken.connected);
		Assert.equals(60000, taken.idleTimeout);
		Assert.equals(30000, taken.pingInterval);
		Assert.equals(1024 * 1024, taken.maxMessageSize);
		Assert.equals(16 * 1024 * 1024, taken.maxQueuedBytes);
		Assert.equals("127.0.0.1", taken.remoteAddress);
		Assert.isTrue(taken.remotePort > 0 && taken.remotePort != server.localPort);
		Assert.isNull(taken.url);
	}

	public function testTheClosingHandshakeReportsThePeersCode():Void
	{
		var server = new WebSocketServer();
		servers.push(server);
		var serverClose:Array<Dynamic> = null;
		server.onConnect.add(function(socket)
		{
			socket.onClose.add(function(code, reason) serverClose = [code, reason]);
		});
		Assert.isTrue(server.listen(0, "127.0.0.1"));

		var client = track(new WebSocket());
		var connected = false;
		var clientClose:Array<Dynamic> = null;
		client.onConnect.add(function() connected = true);
		client.onClose.add(function(code, reason) clientClose = [code, reason]);
		client.connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return connected));

		client.close(4001, "done here");
		Assert.isFalse(client.connected);
		Assert.isTrue(pump(function() return clientClose != null && serverClose != null), "the close was not reported at both ends");
		Assert.equals(4001, serverClose[0]);
		Assert.equals("done here", serverClose[1]);
		Assert.equals(4001, clientClose[0]);
	}

	public function testAConnectNobodyAnswersFails():Void
	{
		// A port that was free a moment ago
		var probe = new WebSocketServer();
		Assert.isTrue(probe.listen(0, "127.0.0.1"));
		var port = probe.localPort;
		probe.close();

		var client = track(new WebSocket());
		var errors:Array<WebSocketError> = [];
		var closed = -1;
		client.onError.add(function(error, _) errors.push(error));
		client.onClose.add(function(code, _) closed = code);
		client.connect("ws://127.0.0.1:" + port + "/", null, 5000);
		Assert.isTrue(pump(function() return closed != -1, 10), "the failed connect was not reported");
		Assert.equals(1006, closed);
		Assert.equals(1, errors.length);
		Assert.equals(WebSocketError.CONNECT_FAILED, errors[0]);
	}

	public function testAConnectThatTakesTooLongTimesOut():Void
	{
		// An address nothing answers from, so the connect would wait for as
		// long as the system lets it
		var client = track(new WebSocket());
		var errors:Array<WebSocketError> = [];
		var closed = -1;
		var started = Timer.stamp();
		var erredAfter = -1;
		client.onError.add(function(error, _)
		{
			errors.push(error);
			if (erredAfter < 0) erredAfter = Math.round((Timer.stamp() - started) * 1000);
		});
		client.onClose.add(function(code, _) closed = code);
		client.connect("ws://10.255.255.1:81/", null, 300);
		Assert.isTrue(pump(function() return closed != -1, 5), "the connect did not time out");

		// A network can answer for the address at once that it can't be reached, as an Intel macOS runner's did in
		// 67 ms, before the timeout could have run, and the client says so. Nothing waited there, so the timeout
		// isn't tested. A failure that comes once the timeout has passed still fails the test
		if (errors.length == 1 && errors[0] == WebSocketError.CONNECT_FAILED && erredAfter < 250)
		{
			trace("The network refused 10.255.255.1 after " + erredAfter + " ms, so the connect's timeout wasn't tested here");
			Assert.pass();
			return;
		}

		Assert.equals(1006, closed);
		Assert.equals(1, errors.length);
		Assert.equals(WebSocketError.TIMEOUT, errors[0], "the connect ended with error " + errors[0] + " after " + erredAfter + " ms");
		Assert.isTrue(Timer.stamp() - started < 3, "took " + (Timer.stamp() - started) + " s");

		#if (lime_cffi && !macro && (cpp || hl || neko))
		// The connect's thread waits on, given up on, for as long as the system lets it. It holds nothing the
		// application hears of, so the loop isn't asked to come back for it each frame period, which kept an
		// application at an idle frame rate awake for minutes
		var delay:Float = @:privateAccess lime._internal.backend.native.NativeApplication.__webSocketsPollDelay();
		Assert.isTrue(delay >= 1000, "with only a connect given up on left, the WebSockets are polled in " + delay + " ms");
		#end
	}

	public function testANonsenseURLFails():Void
	{
		var client = track(new WebSocket());
		var errors:Array<WebSocketError> = [];
		var closed = -1;
		client.onError.add(function(error, _) errors.push(error));
		client.onClose.add(function(code, _) closed = code);
		client.connect("http://127.0.0.1/");
		Assert.equals(1, errors.length);
		Assert.equals(WebSocketError.CONNECT_FAILED, errors[0]);
		Assert.equals(1006, closed);
	}

	public function testAServerThatDoesNotSpeakWebSocketIsRefused():Void
	{
		// A plain TCP listener that answers the upgrade with something else
		var listener = new sys.net.Socket();
		listener.bind(new sys.net.Host("127.0.0.1"), 0);
		listener.listen(1);
		listener.setBlocking(false);
		var port = listener.host().port;

		var client = track(new WebSocket());
		var errors:Array<WebSocketError> = [];
		var messages:Array<String> = [];
		var closed = -1;
		client.onError.add(function(error, message)
		{
			errors.push(error);
			messages.push(message);
		});
		client.onClose.add(function(code, _) closed = code);
		client.connect("ws://127.0.0.1:" + port + "/");

		var accepted:sys.net.Socket = null;
		Assert.isTrue(pump(function()
		{
			if (accepted == null)
			{
				try
				{
					accepted = listener.accept();
					accepted.output.writeString("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
				}
				catch (_:Dynamic) {}
			}
			return closed != -1;
		}), "the refusal was not reported");
		Assert.equals(1006, closed);
		Assert.equals(1, errors.length);
		Assert.equals(WebSocketError.REFUSED, errors[0]);
		Assert.isTrue(messages.length > 0 && messages[0].indexOf("404") >= 0, messages.join("; "));
		if (accepted != null) accepted.close();
		listener.close();
	}

	public function testAPingIsAnswered():Void
	{
		var server = echoServer();
		var heard:Array<Bytes> = [];
		server.onConnect.add(function(socket) socket.onPong.add(function(data) heard.push(data)));
		var client = track(new WebSocket());
		var connected = false;
		var pongs:Array<Bytes> = [];
		client.onConnect.add(function() connected = true);
		client.onPong.add(function(data) pongs.push(data));
		client.connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return connected));

		// The pong that answers a ping carries what the ping did
		client.ping(Bytes.ofString("are you there"));
		Assert.isTrue(pump(function() return pongs.length == 1), "no pong came back");
		Assert.equals("are you there", pongs[0].toString());

		client.ping();
		Assert.isTrue(pump(function() return pongs.length == 2), "no pong came back for a ping with no data");
		Assert.equals(0, pongs[1].length);

		// The end that answered heard pings, and no pong
		Assert.equals(0, heard.length);
	}

	public function testAPongIsSent():Void
	{
		var server = echoServer();
		var heard:Array<Bytes> = [];
		server.onConnect.add(function(socket) socket.onPong.add(function(data) heard.push(data)));
		var client = track(new WebSocket());
		var connected = false;
		var answers = 0;
		client.onConnect.add(function() connected = true);
		client.onPong.add(function(_) answers++);
		client.connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return connected));

		// The server's end hears each pong, with what it carries
		client.pong(Bytes.ofString("still here"));
		client.pong();
		Assert.isTrue(pump(function() return heard.length == 2), "the pongs did not arrive");
		Assert.equals("still here", heard[0].toString());
		Assert.equals(0, heard[1].length);

		// More than a control frame carries is not sent, and nothing answers a pong
		client.pong(Bytes.alloc(126));
		pump(function() return false, 0.2);
		Assert.equals(2, heard.length);
		Assert.equals(0, answers);
		Assert.isTrue(client.connected);
	}

	public function testAMessageTooLongClosesWith1009():Void
	{
		var server = new WebSocketServer();
		servers.push(server);
		var serverClose = -1;
		server.onConnect.add(function(socket)
		{
			socket.maxMessageSize = 1000;
			socket.onClose.add(function(code, _) serverClose = code);
		});
		Assert.isTrue(server.listen(0, "127.0.0.1"));

		var client = track(new WebSocket());
		var connected = false;
		var clientClose = -1;
		client.onConnect.add(function() connected = true);
		client.onClose.add(function(code, _) clientClose = code);
		client.connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return connected));

		client.send(Bytes.alloc(1001));
		Assert.isTrue(pump(function() return serverClose != -1 && clientClose != -1));
		Assert.equals(1009, serverClose);
		Assert.equals(1009, clientClose);
	}

	// Neko's TLS checks a certificate however verifyCertificates is set
	#if !neko
	public function testSecureWebSocketsGoThroughTLS():Void
	{
		var server = echoServer(true);
		var client = track(new WebSocket());
		// The server's certificate is self-signed
		client.verifyCertificates = false;
		var echoed:String = null;
		client.onConnect.add(function() client.sendText("over TLS"));
		client.onText.add(function(text) echoed = text);
		client.connect("wss://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return echoed != null, 10), "nothing came back over wss://");
		Assert.equals("over TLS", echoed);
	}
	#end

	public function testSecureWebSocketsCheckCertificates():Void
	{
		var server = echoServer(true);
		var client = track(new WebSocket());
		var errors:Array<WebSocketError> = [];
		var messages:Array<String> = [];
		var closed = -1;
		client.onError.add(function(error, message)
		{
			errors.push(error);
			messages.push(message);
		});
		client.onClose.add(function(code, _) closed = code);
		client.connect("wss://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return closed != -1, 10), "the untrusted certificate was not reported");
		Assert.equals(1006, closed);
		Assert.isFalse(client.connected);
		Assert.equals(1, errors.length, messages.join("; "));
		Assert.equals(WebSocketError.CERTIFICATE_REJECTED, errors[0], messages.join("; "));
	}

	// Neko's connection to this server ends before the upgrade is answered, with
	// either set of authorities
	#if (!neko && lime_curl && target.threaded)
	public function testSecureWebSocketsTrustWhatHTTPRequestTrusts():Void
	{
		// A public wss:// server whose certificate native HTTPRequest trusts verifies
		// here too, from the same authorities. Needs a network.
		var result = HTTPSTest.fetch("https://echo.websocket.org/");

		// It skipped on any result but OK, so a certificate error passed it too, the fault it is here for (#2670)
		if (HTTPSTest.skippedForNoNetwork(result.code, "WebSocket certificates")) return;
		if (result.code != lime.net.curl.CURLCode.OK)
		{
			Assert.fail("HTTPRequest's authorities rejected the wss:// server's certificate: " + lime.net.curl.CURL.strerror(result.code));
			return;
		}

		var client = track(new WebSocket());
		var heard:Array<String> = [];
		var echoed:String = null;
		client.onConnect.add(function() client.sendText("over the internet"));
		client.onText.add(function(text) if (text == "over the internet") echoed = text);
		client.onError.add(function(error, message) heard.push((error : Int) + " " + message));
		client.connect("wss://echo.websocket.org/", null, 10000);
		Assert.isTrue(pump(function() return echoed != null || heard.length > 0, 15), "nothing came back over wss://");
		Assert.same([], heard, heard.join("; "));
		Assert.equals("over the internet", echoed);
		Assert.notNull(lime._internal.backend.native.NativeWebSocket.trustedCertificates, "the WebSocket was not given HTTPRequest's authorities");
	}
	#end

	public function testASecureConnectToAServerWithoutTlsFails():Void
	{
		// A plain listener that answers HTTP: no certificate was presented, so none was rejected. The
		// message says what TLS failed on, where HashLink's returned error codes once made it Eof.
		var listener = new sys.net.Socket();
		listener.bind(new sys.net.Host("127.0.0.1"), 0);
		listener.listen(1);
		listener.setBlocking(false);
		var port = listener.host().port;

		var accepted:sys.net.Socket = null;
		var failure = failedConnect("wss://127.0.0.1:" + port + "/", function()
		{
			if (accepted == null)
			{
				try
				{
					accepted = listener.accept();
					accepted.output.writeString("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n");
				}
				catch (_:Dynamic) {}
			}
		});

		Assert.equals("error " + (WebSocketError.CONNECT_FAILED : Int) + "|close 1006", failure.heard.join("|"), failure.messages.join("; "));
		var message = failure.messages.length > 0 ? failure.messages[0] : "";
		Assert.isTrue(message.toUpperCase().indexOf("SSL") > -1, "the message names no TLS failure: " + message);
		Assert.isFalse(StringTools.endsWith(StringTools.trim(message), "Eof"), "the message ends in Eof: " + message);

		if (accepted != null) accepted.close();
		listener.close();
	}

	public function testASecureConnectHungUpOnFails():Void
	{
		// A listener that takes the connection and closes it before any TLS is spoken
		var listener = new sys.net.Socket();
		listener.bind(new sys.net.Host("127.0.0.1"), 0);
		listener.listen(1);
		listener.setBlocking(false);
		var port = listener.host().port;

		var failure = failedConnect("wss://127.0.0.1:" + port + "/", function()
		{
			try
			{
				listener.accept().close();
			}
			catch (_:Dynamic) {}
		});

		Assert.equals("error " + (WebSocketError.CONNECT_FAILED : Int) + "|close 1006", failure.heard.join("|"), failure.messages.join("; "));
		listener.close();
	}

	public function testTimingIsInMilliseconds():Void
	{
		var client = new WebSocket();
		Assert.equals(30000, client.pingInterval);
		Assert.equals(60000, client.idleTimeout);
		client.pingInterval = 1500;
		client.idleTimeout = 2500;
		Assert.equals(1500, client.pingInterval);
		Assert.equals(2500, client.idleTimeout);
	}

	public function testAQuietPeerTimesOut():Void
	{
		var peer = new SilentPeer();
		var client = track(new WebSocket());
		client.pingInterval = 100;
		client.idleTimeout = 400;
		var opened = 0.0;
		var errors:Array<WebSocketError> = [];
		var closed = -1;
		client.onConnect.add(function() opened = Timer.stamp());
		client.onError.add(function(error, _) errors.push(error));
		client.onClose.add(function(code, _) closed = code);
		client.connect("ws://127.0.0.1:" + peer.port + "/");

		var done = pump(function()
		{
			peer.step();
			return closed != -1;
		});
		var took = Timer.stamp() - opened;
		peer.close();

		Assert.isTrue(done, "the quiet peer was not given up on");
		Assert.isTrue(opened > 0, "the upgrade was not answered");
		Assert.equals(1, errors.length);
		Assert.equals(WebSocketError.TIMEOUT, errors[0]);
		Assert.equals(1006, closed);
		Assert.isTrue(took >= 0.3 && took < 3, "took " + took + " s");
	}

	public function testAPeerThatStopsReadingOverflows():Void
	{
		Assert.equals(16 * 1024 * 1024, new WebSocket().maxQueuedBytes);

		var peer = new SilentPeer();
		var client = track(new WebSocket());
		client.maxQueuedBytes = 256 * 1024;
		var connected = false;
		var errors:Array<WebSocketError> = [];
		var closed = -1;
		client.onConnect.add(function() connected = true);
		client.onError.add(function(error, _) errors.push(error));
		client.onClose.add(function(code, _) closed = code);
		client.connect("ws://127.0.0.1:" + peer.port + "/");
		Assert.isTrue(pump(function()
		{
			peer.step();
			return connected;
		}), "the upgrade was not answered");

		// Until the system's buffers are full, and then past the limit
		var chunk = Bytes.alloc(64 * 1024);
		var sent = 0;
		while (sent < 256 * 1024 * 1024 && client.send(chunk))
		{
			sent += chunk.length;
		}
		peer.close();

		Assert.isFalse(client.connected);
		Assert.equals(1, errors.length);
		Assert.equals(WebSocketError.OVERFLOW, errors[0]);
		Assert.equals(1011, closed);
		Assert.equals(0, client.bytesPending);
	}

	public function testTimingSetWhileOpenIsUsed():Void
	{
		// The defaults would wait a minute
		var peer = new SilentPeer();
		var client = track(new WebSocket());
		var errors:Array<WebSocketError> = [];
		var closed = -1;
		var connected = false;
		client.onConnect.add(function() connected = true);
		client.onError.add(function(error, _) errors.push(error));
		client.onClose.add(function(code, _) closed = code);
		client.connect("ws://127.0.0.1:" + peer.port + "/");
		Assert.isTrue(pump(function()
		{
			peer.step();
			return connected;
		}), "the upgrade was not answered");

		client.idleTimeout = 400;
		client.pingInterval = 100;
		Assert.equals(400, client.idleTimeout);
		Assert.equals(100, client.pingInterval);
		Assert.isTrue(pump(function() return closed != -1), "the quiet peer was not given up on");
		peer.close();
		Assert.same([WebSocketError.TIMEOUT], errors);
		Assert.equals(1006, closed);
	}

	public function testAPingIntervalSetWhileOpenPings():Void
	{
		var server = trackServer(new WebSocketServer());
		Assert.isTrue(server.listen(0, "127.0.0.1"));
		var client = track(new WebSocket());
		var connected = false;
		var pongs = 0;
		client.onConnect.add(function() connected = true);
		client.onPong.add(function(_) pongs++);
		client.connect("ws://127.0.0.1:" + server.localPort + "/");
		Assert.isTrue(pump(function() return connected), "the client did not connect");
		client.pingInterval = 50;
		Assert.isTrue(pump(function() return pongs >= 2), "nothing answered a ping, as none was sent");
	}

	public function testTheLimitOnWhatWaitsCanBeSetWhileOpen():Void
	{
		var peer = new SilentPeer();
		var client = track(new WebSocket());
		var connected = false;
		var errors:Array<WebSocketError> = [];
		client.onConnect.add(function() connected = true);
		client.onError.add(function(error, _) errors.push(error));
		client.connect("ws://127.0.0.1:" + peer.port + "/");
		Assert.isTrue(pump(function()
		{
			peer.step();
			return connected;
		}), "the upgrade was not answered");
		Assert.equals(0, client.bytesPending);

		var limit = 2 * 1024 * 1024;
		client.maxQueuedBytes = limit;
		Assert.equals(limit, client.maxQueuedBytes);

		// Until the system's buffers are full, from where what is sent waits here
		var chunk = Bytes.alloc(64 * 1024);
		var most = 0;
		var refused = false;
		for (i in 0...4096)
		{
			if (!client.send(chunk))
			{
				refused = true;
				break;
			}
			// The send that goes past the limit is the one that says so
			if (!client.connected) Assert.fail("a send that closed the connection was taken");
			if (client.bytesPending > most) most = client.bytesPending;
		}
		peer.close();

		Assert.isTrue(refused, "a send past the limit was taken");
		Assert.isTrue(most > limit - 2 * chunk.length && most <= limit, most + " bytes waited, with a limit of " + limit);
		Assert.same([WebSocketError.OVERFLOW], errors);
	}

	#if lime_curl
	public function testSecureWebSocketsAreGivenHTTPRequestsAuthorities():Void
	{
		// Where Lime has a list of its own, it is what verifies a wss:// server too, as for HTTPRequest
		var pem = lime.system.CFFI.stringValue(lime._internal.backend.native.NativeCFFI.lime_curl_get_certificates());
		var trusted = lime._internal.backend.native.NativeWebSocket.getTrustedCertificates();
		if (pem == null || pem == "") Assert.isNull(trusted);
		else
		{
			Assert.notNull(trusted, "HTTPRequest's authorities were not read");
			Assert.equals(trusted, lime._internal.backend.native.NativeWebSocket.getTrustedCertificates());
		}
	}
	#end

	public function testAServerThatCannotListenSaysWhy():Void
	{
		var server = new WebSocketServer();
		servers.push(server);
		// An address of no machine's: TEST-NET-1
		Assert.isFalse(server.listen(0, "192.0.2.1"));
		Assert.equals(WebSocketError.LISTEN_FAILED, server.error);
		Assert.isFalse(server.listening);
		Assert.isTrue(server.listen(0, "127.0.0.1"));
		Assert.equals(WebSocketError.NONE, server.error);
	}

	public function testAWebSocketConnectsAgain():Void
	{
		var server = echoServer();
		var serverCloses:Array<Int> = [];
		server.onConnect.add(function(socket) socket.onClose.add(function(code, _) serverCloses.push(code)));
		var client = track(new WebSocket());
		var opened = 0;
		var closes = 0;
		var texts:Array<String> = [];
		client.onConnect.add(function() opened++);
		client.onClose.add(function(_, _) closes++);
		client.onText.add(function(text) texts.push(text));
		var url = "ws://127.0.0.1:" + server.localPort + "/";
		client.connect(url);
		Assert.isTrue(pump(function() return opened == 1), "the first connect did not open");

		client.connect(url);
		Assert.isFalse(client.connected);
		Assert.isTrue(pump(function() return opened == 2 && serverCloses.length == 1), "the second connect did not replace the first");
		Assert.equals(1000, serverCloses[0]);
		Assert.equals(0, closes);

		Assert.isTrue(client.sendText("second"));
		Assert.isTrue(pump(function() return texts.length == 1));
		Assert.equals("second", texts[0]);
	}

	public function testMasksAndKeysAreRandom():Void
	{
		var first = Bytes.alloc(32);
		var second = Bytes.alloc(32);
		Assert.isTrue(lime._internal.backend.native.NativeCFFI.lime_system_get_secure_random_bytes(first, 0, 32));
		Assert.isTrue(lime._internal.backend.native.NativeCFFI.lime_system_get_secure_random_bytes(second, 0, 32));
		Assert.notEquals(first.toHex(), second.toHex());
		Assert.isFalse(lime._internal.backend.native.NativeCFFI.lime_system_get_secure_random_bytes(first, 30, 8));
	}

	private function echoServer(secure:Bool = false):WebSocketServer
	{
		var server = new WebSocketServer();
		servers.push(server);
		if (secure)
		{
			server.setCertificate(sys.ssl.Certificate.fromString(HTTPSTest.SELF_SIGNED_CERTIFICATE), sys.ssl.Key.readPEM(HTTPSTest.SELF_SIGNED_KEY, false));
		}
		server.onConnect.add(function(socket)
		{
			socket.maxMessageSize = 0;
			socket.onText.add(function(text) socket.sendText(text));
			socket.onData.add(function(data) socket.send(data));
		});
		Assert.isTrue(server.listen(0, "127.0.0.1"), "the server did not listen");
		Assert.isTrue(server.listening);
		Assert.isTrue(server.localPort > 0);
		return server;
	}

	/**
		Connects a client to `url` and waits for its close, calling `each` meanwhile, then a moment
		longer for anything that would follow. Gives back the events it heard in order, and the
		errors' messages.
	**/
	private function failedConnect(url:String, each:Void->Void):{heard:Array<String>, messages:Array<String>}
	{
		var client = track(new WebSocket());
		var heard:Array<String> = [];
		var messages:Array<String> = [];
		var closed = false;
		client.onConnect.add(function() heard.push("connect"));
		client.onError.add(function(error, message)
		{
			heard.push("error " + (error : Int));
			messages.push(message);
		});
		client.onClose.add(function(code, _)
		{
			heard.push("close " + code);
			closed = true;
		});
		client.connect(url, null, 5000);

		Assert.isTrue(pump(function()
		{
			each();
			return closed;
		}, 10), "the failed connect to " + url + " was not reported");
		pump(function() return false, 0.2);
		Assert.isFalse(client.connected, "connected after a failed connect to " + url);
		return {heard: heard, messages: messages};
	}

	private function track(socket:WebSocket):WebSocket
	{
		sockets.push(socket);
		return socket;
	}

	private function trackServer(server:WebSocketServer):WebSocketServer
	{
		servers.push(server);
		return server;
	}

	private static function pump(done:Void->Bool, seconds:Float = 5):Bool
	{
		var deadline = Timer.stamp() + seconds;
		while (!done())
		{
			if (Timer.stamp() >= deadline) return false;
			// What the application's loop calls once a frame, set once there
			// is a WebSocket or a server
			var update = lime._internal.backend.native.NativeApplication.__updateWebSockets;
			if (update != null) update();
			Sys.sleep(0.001);
		}
		return true;
	}

	private static function pattern(length:Int, seed:Int):Bytes
	{
		var bytes = Bytes.alloc(length);
		for (i in 0...length)
		{
			bytes.set(i, (i * 131 + seed * 7) & 0xFF);
		}
		return bytes;
	}
	#end
}

#if (lime_cffi && sys)
/**
	A server that answers a WebSocket upgrade, then neither reads nor writes:
	a peer gone quiet, or one that stopped reading.
**/
private class SilentPeer
{
	public var port(default, null):Int;

	private var answered:Bool = false;
	private var connection:sys.net.Socket;
	private var head:String = "";
	private var listener:sys.net.Socket;

	public function new()
	{
		listener = new sys.net.Socket();
		listener.bind(new sys.net.Host("127.0.0.1"), 0);
		listener.listen(1);
		listener.setBlocking(false);
		port = listener.host().port;
	}

	public function close():Void
	{
		if (connection != null) try connection.close() catch (_:Dynamic) {}
		try listener.close() catch (_:Dynamic) {}
	}

	// Takes the connection, and answers its upgrade, as far as it can
	// without waiting
	public function step():Void
	{
		if (answered) return;

		if (connection == null)
		{
			try
			{
				connection = listener.accept();
			}
			catch (_:Dynamic) {}
			if (connection == null) return;
			connection.setBlocking(false);
		}

		var buffer = Bytes.alloc(4096);
		while (head.indexOf("\r\n\r\n") < 0)
		{
			var count = 0;
			try
			{
				count = connection.input.readBytes(buffer, 0, buffer.length);
			}
			catch (_:Dynamic)
			{
				return;
			}
			if (count <= 0) return;
			head += buffer.getString(0, count);
		}

		var key = ~/sec-websocket-key:\s*([^\r\n]+)/i;
		if (!key.match(head)) return;

		var response = wsproto.Handshake.serverResponse(StringTools.trim(key.matched(1)));
		connection.setBlocking(true);
		connection.output.writeFullBytes(response, 0, response.length);
		connection.setBlocking(false);
		answered = true;
	}
}
#end
