package net;

import haxe.Timer;
import lime.app.Application;
import lime.net.LocalServer;
import lime.net.LocalSocket;
import lime.net.LocalSocketError;
import lime.utils.Bytes;
import utest.Assert;
import utest.Test;

/**
	Local sockets between a server and its clients in this process, over the
	same named pipes and Unix sockets as between processes. Their events are
	dispatched as the application's loop runs, and these tests dispatch them
	themselves while they wait.
**/
@:access(lime._internal.backend.native.NativeApplication)
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.app.Application)
class LocalSocketTest extends Test
{
	private static var counter = 0;

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && (windows || mac || linux))
	public function setup():Void
	{
		// The runner can run these before the application's loop starts, which
		// is where Lime registers its event handlers, so the same one is
		// registered here
		var backend = Application.current.__backend;
		lime._internal.backend.native.NativeCFFI.lime_local_socket_event_manager_register(backend.handleLocalSocketEvent, backend.localSocketEventInfo);
	}

	public function testIsSupported():Void
	{
		Assert.isTrue(LocalSocket.isSupported);
		Assert.isTrue(LocalServer.isSupported);
	}

	public function testMessagesArriveWholeAndInOrder():Void
	{
		var name = uniqueName("order");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		var received:Array<Bytes> = [];
		server.onConnect.add(function(socket)
		{
			taken = socket;
			socket.onData.add(function(data) received.push(data));
		});
		Assert.isTrue(server.listen(name), "the server did not listen: " + server.error);
		Assert.isTrue(server.listening);

		var client = new LocalSocket();
		var connected = false;
		var replies:Array<Bytes> = [];
		client.onConnect.add(function() connected = true);
		client.onData.add(function(data) replies.push(data));
		client.connect(name, 3000);

		// Sent before the connection is made: goes once it is.
		var sent = [pattern(10, 1), Bytes.alloc(0), pattern(1, 2), pattern(70000, 3), pattern(3 * 1024 * 1024, 4)];
		for (message in sent)
		{
			Assert.isTrue(client.send(message));
		}

		Assert.isTrue(pump(function() return connected && received.length == sent.length), "the messages did not all arrive");
		Assert.isTrue(client.connected);
		Assert.notNull(taken);
		Assert.equals(sent.length, received.length);
		for (i in 0...sent.length)
		{
			if (i < received.length) Assert.equals(0, sent[i].compare(received[i]), "message " + i + " arrived changed");
		}

		if (taken != null)
		{
			Assert.isTrue(taken.connected);
			Assert.equals(name, taken.name);
			Assert.isTrue(taken.send(Bytes.ofString("reply"), 0, 5));
			Assert.isTrue(pump(function() return replies.length == 1));
			if (replies.length == 1) Assert.equals("reply", replies[0].toString());
		}

		client.close();
		if (taken != null) taken.close();
		server.close();
		Assert.isFalse(server.listening);
	}

	public function testPartOfABufferIsSent():Void
	{
		var name = uniqueName("part");
		var server = new LocalServer();
		var received:Bytes = null;
		server.onConnect.add(function(socket) socket.onData.add(function(data) received = data));
		server.listen(name);

		var client = new LocalSocket();
		client.connect(name, 3000);
		var data = Bytes.ofString("0123456789");
		Assert.isTrue(client.send(data, 2, 5));
		Assert.isFalse(client.send(data, 8, 5), "a range past the end was sent");
		Assert.isFalse(client.send(data, -1, 2), "a negative offset was sent");
		Assert.isFalse(client.send(null));
		Assert.isFalse(client.send(Bytes.alloc(LocalSocket.MAX_MESSAGE_SIZE + 1)), "a message too long was sent");

		Assert.isTrue(pump(function() return received != null));
		if (received != null) Assert.equals("23456", received.toString());

		client.close();
		server.close();
	}

	public function testANameInUseIsRefused():Void
	{
		var name = uniqueName("inuse");
		var first = new LocalServer();
		var second = new LocalServer();

		Assert.isTrue(first.listen(name));
		Assert.isFalse(second.listen(name));
		Assert.equals(LocalSocketError.NAME_IN_USE, second.error);
		Assert.isFalse(second.listening);

		// Free again once closed.
		first.close();
		Assert.isTrue(second.listen(name));
		Assert.equals(LocalSocketError.NONE, second.error);
		second.close();
	}

	public function testAConnectNothingTakesEndsAtItsTimeout():Void
	{
		var client = new LocalSocket();
		var errors:Array<LocalSocketError> = [];
		var closed = false;
		client.onError.add(function(error) errors.push(error));
		client.onClose.add(function() closed = true);

		var start = Timer.stamp();
		client.connect(uniqueName("nobody"), 200);
		Assert.isTrue(pump(function() return closed), "the connect never ended");
		var took = Timer.stamp() - start;

		Assert.equals(1, errors.length);
		if (errors.length == 1) Assert.equals(LocalSocketError.TIMEOUT, errors[0]);
		Assert.isFalse(client.connected);
		Assert.isTrue(took < 2, "a connect with a 200 ms timeout took " + took + " s");
		Assert.isFalse(client.send(Bytes.ofString("late")));
	}

	public function testClosingOneEndClosesTheOther():Void
	{
		var name = uniqueName("close");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		var serverClosed = false;
		server.onConnect.add(function(socket)
		{
			taken = socket;
			socket.onClose.add(function() serverClosed = true);
		});
		server.listen(name);

		var client = new LocalSocket();
		var clientClosed = false;
		client.onClose.add(function() clientClosed = true);
		client.connect(name, 3000);
		Assert.isTrue(pump(function() return taken != null && client.connected));

		client.close();
		Assert.isTrue(pump(function() return serverClosed), "the server's end did not see the client go");
		Assert.isFalse(clientClosed, "onClose was dispatched for close()");
		if (taken != null) Assert.isFalse(taken.connected);

		// And the other way.
		var second = new LocalSocket();
		var secondClosed = false;
		taken = null;
		second.onClose.add(function() secondClosed = true);
		second.connect(name, 3000);
		Assert.isTrue(pump(function() return taken != null && second.connected));
		if (taken != null) taken.close();
		Assert.isTrue(pump(function() return secondClosed), "the client did not see the server's end go");

		server.close();
	}

	public function testAConnectWithNoTimeoutWaitsForItsServer():Void
	{
		// LocalSocket.connect(): a timeout of 0 waits for as long as it takes
		for (timeout in [0, -1])
		{
			var name = uniqueName("later");
			var client = new LocalSocket();
			var ended = 0;
			client.onError.add(function(_) ended++);
			client.onClose.add(function() ended++);
			client.connect(name, timeout);
			pump(function() return ended > 0, 0.7);
			Assert.equals(0, ended, "a connect with a timeout of " + timeout + " ended before there was a server");
			Assert.isFalse(client.connected);

			var server = new LocalServer();
			Assert.isTrue(server.listen(name));
			Assert.isTrue(pump(function() return client.connected), "a connect with a timeout of " + timeout + " didn't reach the server");
			client.close();
			server.close();
		}
	}

	public function testMaxQueuedBytesBoundsWhatWaits():Void
	{
		// Whether it is set before the connect or while the socket is open
		waitsWithin(true);
		waitsWithin(false);
	}

	private function waitsWithin(setBefore:Bool):Void
	{
		var name = uniqueName("pending");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		server.onConnect.add(function(socket) taken = socket);
		server.listen(name);

		var limit = 512 * 1024;
		var when = setBefore ? " set before the connect" : " set while open";
		var client = new LocalSocket();
		Assert.equals(0, client.bytesPending);
		var errors:Array<LocalSocketError> = [];
		client.onError.add(function(error) errors.push(error));
		if (setBefore) client.maxQueuedBytes = limit;
		client.connect(name, 3000);
		Assert.isTrue(pump(function() return taken != null && client.connected));
		if (taken == null) return;
		Assert.equals(0, client.bytesPending);
		if (!setBefore) client.maxQueuedBytes = limit;
		Assert.equals(limit, client.maxQueuedBytes);

		// Nothing reads the other end while the loop does not run, and it holds little
		taken.maxQueuedBytes = 1024;
		var chunk = Bytes.alloc(64 * 1024);
		var most = 0;
		var sent = 0;
		while (sent < 64 * 1024 * 1024 && client.send(chunk))
		{
			sent += chunk.length;
			if (client.bytesPending > most) most = client.bytesPending;
			Sys.sleep(0.001);
		}

		Assert.isTrue(most > 0 && most <= limit, most + " bytes waited, with a limit of " + limit + when);
		// What the system and the other end took besides
		Assert.isTrue(sent < 4 * 1024 * 1024, sent + " bytes were taken, with a limit of " + limit + when);
		pump(function() return errors.length > 0);
		Assert.same([LocalSocketError.OVERFLOW], errors);

		client.close();
		taken.close();
		server.close();
	}

	public function testAServerTakesManyClients():Void
	{
		var name = uniqueName("many");
		var server = new LocalServer();
		var seen = [for (i in 0...6) false];
		var taken:Array<LocalSocket> = [];
		server.onConnect.add(function(socket)
		{
			taken.push(socket);
			socket.onData.add(function(data) if (data.length == 1 && data.get(0) < seen.length) seen[data.get(0)] = true);
		});
		server.listen(name);

		var clients = [];
		for (i in 0...seen.length)
		{
			var client = new LocalSocket();
			client.connect(name, 3000);
			var byte = Bytes.alloc(1);
			byte.set(0, i);
			client.send(byte);
			clients.push(client);
		}

		Assert.isTrue(pump(function() return seen.indexOf(false) < 0), "not every client's message arrived");
		Assert.equals(seen.length, taken.length);

		for (client in clients) client.close();
		for (socket in taken) socket.close();
		server.close();
	}

	public function testAPeerThatStopsReadingIsAnOverflow():Void
	{
		var name = uniqueName("overflow");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		server.onConnect.add(function(socket) taken = socket);
		server.listen(name);

		var client = new LocalSocket();
		var errors:Array<LocalSocketError> = [];
		var closed = false;
		client.onError.add(function(error) errors.push(error));
		client.onClose.add(function() closed = true);
		client.maxQueuedBytes = 256 * 1024;
		client.connect(name, 3000);
		Assert.isTrue(pump(function() return taken != null && client.connected));
		if (taken == null) return;

		// The server's end holds little, and the loop does not run while the
		// client sends, so what it sends piles up past its limit.
		taken.maxQueuedBytes = 1024;
		var chunk = Bytes.alloc(64 * 1024);
		var refused = false;
		for (i in 0...1000)
		{
			if (!client.send(chunk))
			{
				refused = true;
				break;
			}
			Sys.sleep(0.001);
		}

		Assert.isTrue(refused, "a send past the limit was taken");
		Assert.isTrue(pump(function() return closed), "the client was not closed");
		Assert.equals(1, errors.length);
		if (errors.length == 1) Assert.equals(LocalSocketError.OVERFLOW, errors[0]);

		taken.close();
		server.close();
	}

	public function testAHeldBackPeerSendsEverythingOnceRead():Void
	{
		var name = uniqueName("pressure");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		var received = 0;
		server.onConnect.add(function(socket)
		{
			taken = socket;
			socket.maxQueuedBytes = 8 * 1024;
			socket.onData.add(function(_) received++);
		});
		server.listen(name);

		var client = new LocalSocket();
		client.maxQueuedBytes = 0;
		client.connect(name, 3000);
		Assert.isTrue(pump(function() return taken != null && client.connected));

		var count = 200;
		var message = Bytes.alloc(4096);
		for (i in 0...count)
		{
			Assert.isTrue(client.send(message));
		}

		Assert.isTrue(pump(function() return received == count), "only " + received + " of " + count + " messages arrived");
		Assert.isTrue(pump(function() return client.bytesPending == 0), "the client still holds " + client.bytesPending + " bytes");

		client.close();
		if (taken != null) taken.close();
		server.close();
	}

	public function testAClosedServerKeepsTheConnectionsItTook():Void
	{
		var name = uniqueName("keeps");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		var received:String = null;
		server.onConnect.add(function(socket)
		{
			taken = socket;
			socket.onData.add(function(data) received = data.toString());
		});
		server.listen(name);

		var client = new LocalSocket();
		client.connect(name, 3000);
		Assert.isTrue(pump(function() return taken != null && client.connected));

		server.close();
		client.send(Bytes.ofString("still here"));
		Assert.isTrue(pump(function() return received != null));
		Assert.equals("still here", received);

		client.close();
		if (taken != null) taken.close();
	}

	// Update clears its dispatching flag in a C++ destructor, which a HashLink throw, a longjmp, skips on Linux
	// and macOS, so once a local socket handler threw, no local socket event was dispatched again for any
	// socket in the process (#2589). What the handler throws is caught here, as an application's uncaught
	// error handler would, and the next message must still arrive. The throw may come out of the update, or, as
	// #2459 does for other handlers, be caught by the dispatcher and kept for the application's next frame
	public function testAHandlerThatThrowsLeavesLaterEventsDispatched():Void
	{
		#if target.threaded
		// Where the report holds, no local socket event is dispatched again in the process, which failed the tests
		// of this class that came after, so it runs in a copy of the application
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testAHandlerThatThrowsLeavesLaterEventsDispatched");
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}
		#end

		var name = uniqueName("throw");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		var received = 0;
		server.onConnect.add(function(socket)
		{
			taken = socket;
			socket.onData.add(function(data)
			{
				received++;
				if (received == 1) throw "thrown by the handler";
			});
		});
		Assert.isTrue(server.listen(name), "the server did not listen: " + server.error);

		var client = new LocalSocket();
		client.connect(name, 3000);
		Assert.isTrue(client.send(pattern(10, 1)));

		var thrown = 0;
		function pumpCatching(done:Void->Bool):Bool
		{
			var deadline = Timer.stamp() + 5;
			while (!done())
			{
				if (Timer.stamp() >= deadline) return false;

				try
				{
					lime._internal.backend.native.NativeCFFI.lime_local_socket_update();
				}
				catch (e:Dynamic)
				{
					thrown++;
				}

				Sys.sleep(0.001);
			}
			return true;
		}

		Assert.isTrue(pumpCatching(function() return received >= 1), "the first message did not arrive");
		var deferred = @:privateAccess lime._internal.backend.native.NativeApplication.deferredExceptionPending
			&& @:privateAccess lime._internal.backend.native.NativeApplication.deferredException == "thrown by the handler";
		// Nothing is left to come out of the application's own next update
		@:privateAccess lime._internal.backend.native.NativeApplication.deferredException = null;
		@:privateAccess lime._internal.backend.native.NativeApplication.deferredExceptionPending = false;
		Assert.isTrue(thrown == 1 || (thrown == 0 && deferred), "what the handler threw neither came out of the update that dispatched it nor was kept for the next frame");

		Assert.isTrue(client.send(pattern(10, 2)));
		Assert.isTrue(pumpCatching(function() return received >= 2), "no message was dispatched once a handler had thrown");

		client.close();
		if (taken != null) taken.close();
		server.close();
	}

	private static function pump(done:Void->Bool, seconds:Float = 5):Bool
	{
		var deadline = Timer.stamp() + seconds;
		while (!done())
		{
			if (Timer.stamp() >= deadline) return false;
			lime._internal.backend.native.NativeCFFI.lime_local_socket_update();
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

	private static function uniqueName(what:String):String
	{
		return "lime-test-" + what + "-" + Std.random(0x3FFFFFFF) + "-" + (++counter);
	}
	#elseif (js && html5)
	// Pages of the same origin, and objects in the same page, share a
	// BroadcastChannel, so the server and its clients are all in this page.
	public function testIsSupported():Void
	{
		var supported = js.Syntax.code("typeof BroadcastChannel !== 'undefined'");
		Assert.equals(supported, LocalSocket.isSupported);
		Assert.equals(supported, LocalServer.isSupported);
	}

	public function testNothingIsSentBeforeConnecting():Void
	{
		Assert.isFalse(new LocalSocket().send(Bytes.ofString("early")));
	}

	@:timeout(10000)
	public function testMessagesArriveWholeAndInOrderBothWays(async:utest.Async):Void
	{
		var name = uniqueName("order");
		var server = new LocalServer();
		var taken:LocalSocket = null;
		var received:Array<Bytes> = [];
		server.onConnect.add(function(socket)
		{
			taken = socket;
			socket.onData.add(function(data) received.push(data));
		});
		Assert.isTrue(server.listen(name), "the server did not listen: " + server.error);
		Assert.isTrue(server.listening);

		var client = new LocalSocket();
		var connected = false;
		var replies:Array<Bytes> = [];
		client.onConnect.add(function() connected = true);
		client.onData.add(function(data) replies.push(data));
		client.connect(name, 3000);

		// Sent before the connection is made: goes once it is, in order
		var sent = [pattern(10, 1), Bytes.alloc(0), pattern(1, 2), pattern(70000, 3)];
		for (message in sent)
		{
			Assert.isTrue(client.send(message));
		}

		var data = Bytes.ofString("0123456789");
		Assert.isTrue(client.send(data, 2, 5));
		Assert.isFalse(client.send(data, 8, 5), "a range past the end was sent");
		Assert.isFalse(client.send(data, -1, 2), "a negative offset was sent");
		Assert.isFalse(client.send(null));
		sent.push(Bytes.ofString("23456"));

		waitUntil(function() return connected && received.length == sent.length, function(done)
		{
			Assert.isTrue(done, "the messages did not all arrive: " + received.length + " of " + sent.length);
			Assert.isTrue(client.connected);

			for (i in 0...sent.length)
			{
				if (i < received.length) Assert.equals(0, sent[i].compare(received[i]), "message " + i + " arrived changed");
			}

			if (taken == null)
			{
				Assert.fail("the server did not take the connection");
				finish(async, [client], [server]);
				return;
			}

			Assert.isTrue(taken.connected);
			Assert.equals(name, taken.name);
			Assert.isTrue(taken.send(Bytes.ofString("reply")));

			waitUntil(function() return replies.length == 1, function(_)
			{
				if (replies.length == 1) Assert.equals("reply", replies[0].toString());
				else Assert.fail("the reply did not arrive");
				finish(async, [client, taken], [server]);
			});
		});
	}

	@:timeout(10000)
	public function testClosingOneEndClosesTheOther(async:utest.Async):Void
	{
		var name = uniqueName("close");
		var server = new LocalServer();
		var taken:Array<LocalSocket> = [];
		var serverClosed = 0;
		server.onConnect.add(function(socket)
		{
			taken.push(socket);
			socket.onClose.add(function() serverClosed++);
		});
		server.listen(name);

		var client = new LocalSocket();
		var clientClosed = false;
		client.onClose.add(function() clientClosed = true);
		client.connect(name, 3000);

		waitUntil(function() return taken.length == 1 && client.connected, function(_)
		{
			client.close();

			waitUntil(function() return serverClosed == 1, function(seen)
			{
				Assert.isTrue(seen, "the server's end did not see the client go");
				Assert.isFalse(clientClosed, "onClose was dispatched for close()");
				if (taken.length > 0) Assert.isFalse(taken[0].connected);

				// And the other way
				var second = new LocalSocket();
				var secondClosed = false;
				second.onClose.add(function() secondClosed = true);
				second.connect(name, 3000);

				waitUntil(function() return taken.length == 2 && second.connected, function(_)
				{
					if (taken.length == 2) taken[1].close();

					waitUntil(function() return secondClosed, function(seen)
					{
						Assert.isTrue(seen, "the client did not see the server's end go");
						Assert.isFalse(second.connected);
						finish(async, [second], [server]);
					});
				});
			});
		});
	}

	@:timeout(10000)
	public function testANameInUseIsRefusedOnceTheServerAnswers(async:utest.Async):Void
	{
		var name = uniqueName("inuse");
		var first = new LocalServer();
		var second = new LocalServer();

		Assert.isTrue(first.listen(name));
		// The listening server answers on the channel, which comes later
		Assert.isTrue(second.listen(name));

		waitUntil(function() return !second.listening, function(refused)
		{
			Assert.isTrue(refused, "the second server kept listening on a name in use");
			Assert.equals(LocalSocketError.NAME_IN_USE, second.error);
			Assert.isTrue(first.listening);

			// Free again once closed
			first.close();
			var third = new LocalServer();
			Assert.isTrue(third.listen(name));

			Timer.delay(function()
			{
				Assert.isTrue(third.listening, "a name freed by close() was refused");
				Assert.equals(LocalSocketError.NONE, third.error);
				finish(async, [], [second, third]);
			}, 600);
		});
	}

	@:timeout(10000)
	public function testAConnectNothingTakesEndsAtItsTimeout(async:utest.Async):Void
	{
		var client = new LocalSocket();
		var heard = [];
		client.onError.add(function(error) heard.push("error " + error));
		client.onClose.add(function() heard.push("close"));

		var start = Timer.stamp();
		client.connect(uniqueName("nobody"), 400);

		waitUntil(function() return heard.indexOf("close") > -1, function(_)
		{
			var took = Timer.stamp() - start;
			Assert.same(["error " + LocalSocketError.TIMEOUT, "close"], heard);
			Assert.isFalse(client.connected);
			Assert.isTrue(took >= 0.3 && took < 2, "a connect with a 400 ms timeout took " + took + " s");
			Assert.isFalse(client.send(Bytes.ofString("late")));
			async.done();
		});
	}

	/**
		`LocalServer`: on HTML5 "`listen` returns `true`, and a moment later the server stops listening,
		with `error` set to `NAME_IN_USE`, if the name was taken". Whichever of the two servers' IDs is
		the lower, the name was taken by the one already listening, so the second stops and the first
		goes on. The IDs are random, so each order is made here.
	**/
	@:timeout(15000)
	public function testTheServerListeningFirstKeepsTheNameWhicheverIDIsLower(async:utest.Async):Void
	{
		var backend:Dynamic = lime._internal.backend.html5.HTML5LocalSocket;
		var createID:Dynamic = backend.createID;
		var orders = [["b-first", "a-second"], ["a-first", "b-second"]];

		var next:Void->Void = null;
		next = function()
		{
			if (orders.length == 0)
			{
				backend.createID = createID;
				async.done();
				return;
			}

			var ids = orders.shift();
			var given = 0;
			backend.createID = function() return given < ids.length ? ids[given++] : createID();

			var name = uniqueName("order");
			var first = new LocalServer();
			var second = new LocalServer();
			Assert.isTrue(first.listen(name));
			Assert.isTrue(second.listen(name));
			backend.createID = createID;

			// Past the time a server waits for its probe to be answered
			Timer.delay(function()
			{
				var order = ids.join(" then ");
				Assert.isTrue(first.listening, "with IDs " + order + ", the server listening first stopped, with error " + first.error);
				Assert.isFalse(second.listening, "with IDs " + order + ", the second server kept listening on a name in use");
				Assert.equals(LocalSocketError.NAME_IN_USE, second.error, "with IDs " + order);
				first.close();
				second.close();
				next();
			}, 800);
		};

		next();
	}

	/**
		Of two servers that start at once, each hearing the other's probe, the one with the lower ID
		keeps the name. The other is a page here, listening on the name's channel as its server would.
	**/
	@:timeout(15000)
	public function testOfTwoServersThatStartAtOnceTheLowerIDKeepsTheName(async:utest.Async):Void
	{
		var backend:Dynamic = lime._internal.backend.html5.HTML5LocalSocket;
		var createID:Dynamic = backend.createID;
		var rivals = ["0-lower", "z-higher"];

		var next:Void->Void = null;
		next = function()
		{
			if (rivals.length == 0)
			{
				async.done();
				return;
			}

			var rival = rivals.shift();
			var name = uniqueName("atonce");
			var channel:Dynamic = js.Syntax.code("new BroadcastChannel({0})", backend.channelName(name));
			channel.onmessage = function(event:Dynamic)
			{
				// It heard the server's probe, so answers it, as every server does
				if (event.data.t == "probe") channel.postMessage({t: "taken", s: rival, to: event.data.s});
			};

			backend.createID = function() return "m-server";
			var server = new LocalServer();
			Assert.isTrue(server.listen(name));
			backend.createID = createID;
			// And its own probe, sent as the server started
			channel.postMessage({t: "probe", s: rival});

			Timer.delay(function()
			{
				if (rival < "m-server")
				{
					Assert.isFalse(server.listening, "the server kept the name from " + rival + ", which started with it");
					Assert.equals(LocalSocketError.NAME_IN_USE, server.error);
				}
				else
				{
					Assert.isTrue(server.listening, "the server gave the name to " + rival + ", which started with it");
				}
				server.close();
				channel.close();
				next();
			}, 800);
		};

		next();
	}

	private static function finish(async:utest.Async, sockets:Array<LocalSocket>, servers:Array<LocalServer>):Void
	{
		for (socket in sockets)
		{
			if (socket != null) socket.close();
		}

		for (server in servers)
		{
			server.close();
		}

		async.done();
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

	private static function uniqueName(what:String):String
	{
		return "lime-test-" + what + "-" + Std.random(0x3FFFFFFF) + "-" + (++counter);
	}

	private static function waitUntil(condition:Void->Bool, then:Bool->Void, seconds:Float = 5):Void
	{
		var deadline = Timer.stamp() + seconds;
		var timer = new Timer(10);
		var ended = false;
		timer.run = function()
		{
			// A run already queued can come after stop()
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
	#else
	public function testIsNotSupported():Void
	{
		Assert.isFalse(LocalSocket.isSupported);
		Assert.isFalse(new LocalServer().listen("x"));
	}
	#end
}
