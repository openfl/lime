package net;

import haxe.io.Bytes;
import utest.Assert;
import utest.Async;
import utest.Test;
#if (lime_cffi && lime_curl)
import lime._internal.backend.native.NativeHTTPRequest;
import lime.net.HTTPRequest;
#end
#if (lime_cffi && lime_curl && sys && target.threaded)
import net.ScriptedServer;
#end

/**
	Native HTTP requests that cannot finish fail rather than wait: refused
	connections, names that do not resolve, servers that close early or go
	quiet, and requests that are cancelled. Requests that can finish do, many at
	a time.
**/
#if (lime_cffi && lime_curl)
@:access(lime._internal.backend.native.NativeHTTPRequest)
#end
class HTTPRequestTransferTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && lime_curl && sys && target.threaded)
	private var servers:Array<ScriptedServer>;

	public function setup():Void
	{
		servers = [];
	}

	public function teardown():Void
	{
		for (server in servers) server.stop();
	}

	@:timeout(10000)
	public function testARefusedConnectionFails(async:Async):Void
	{
		// HTTPStatusEvent.status is 0 when no status came back
		var request = new HTTPRequest<String>();
		LoadOutcome.watch(request.load(ScriptedServer.refusedURL()), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			Assert.notNull(outcome.error);
			Assert.equals(0, request.responseStatus);
			Assert.isTrue(outcome.seconds < 5, "the refusal took " + outcome.seconds + " s");
			async.done();
		});
	}

	@:timeout(25000)
	public function testANameThatDoesNotResolveFails(async:Async):Void
	{
		// RFC 6761 section 6.4: names under .invalid never resolve
		var request = new HTTPRequest<String>();
		request.timeout = 20000;
		LoadOutcome.watch(request.load("http://lime-unit-test.invalid/"), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			Assert.notNull(outcome.error);
			Assert.equals(0, request.responseStatus);
			async.done();
		});
	}

	@:timeout(10000)
	public function testAServerThatClosesWithoutAnsweringFails(async:Async):Void
	{
		var server = serve(function(_) return ScriptedResponse.rawText(""));
		var request = new HTTPRequest<String>();
		LoadOutcome.watch(request.load(server.url("/nothing")), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			Assert.equals(0, request.responseStatus);
			async.done();
		});
	}

	// libcurl 8.23 reports a response cut off in its headers as complete, and Lime took it as one (#2708)
	@:timeout(10000)
	public function testAServerThatClosesPartwayThroughTheHeaderFails(async:Async):Void
	{
		var server = serve(function(_) return ScriptedResponse.rawText("HTTP/1.1 200 OK\r\nContent-Type: text/pl"));
		var request = new HTTPRequest<String>();
		LoadOutcome.watch(request.load(server.url("/cut")), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			async.done();
		});
	}

	@:timeout(10000)
	public function testABodyShorterThanItsContentLengthFails(async:Async):Void
	{
		// RFC 9112 section 8: a message whose connection closes before the
		// Content-Length is received is incomplete
		var server = serve(function(_)
		{
			var response = ScriptedResponse.text(200, StringTools.lpad("", "x", 1000));
			response.cutAfter = 400;
			return response;
		});

		ScriptedServer.each(["text", "bytes"], function(type, next)
		{
			var future:lime.app.Future<Dynamic> = type == "text" ? cast new HTTPRequest<String>().load(server.url("/short")) : cast new HTTPRequest<Bytes>().load(server.url("/short"));
			LoadOutcome.watch(future, async, function(outcome)
			{
				Assert.isTrue(outcome.failed, type + " " + outcome);
				next();
			});
		}, function() async.done());
	}

	@:timeout(10000)
	public function testAChunkedBodyWithoutItsLastChunkFails(async:Async):Void
	{
		// RFC 9112 section 8: a chunked message is incomplete until its
		// zero-sized last chunk arrives
		var server = serve(function(_)
		{
			var response = new ScriptedResponse(200);
			response.chunks = [Bytes.ofString("first "), Bytes.ofString("second")];
			response.finishChunks = false;
			return response;
		});

		var request = new HTTPRequest<String>();
		LoadOutcome.watch(request.load(server.url("/chunks")), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			async.done();
		});
	}

	@:timeout(5000)
	public function testAServerThatNeverAnswersTimesOut(async:Async):Void
	{
		var server = serve(function(_) return ScriptedResponse.unanswered());
		var request = new HTTPRequest<String>();
		request.timeout = 400;
		LoadOutcome.watch(request.load(server.url("/quiet")), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			Assert.equals(0, request.responseStatus);
			Assert.isTrue(outcome.seconds >= 0.3 && outcome.seconds < 3, "the timeout of 400 ms took " + outcome.seconds + " s");
			async.done();
		});
	}

	@:timeout(5000)
	public function testABodyThatStopsComingTimesOut(async:Async):Void
	{
		var server = serve(function(_)
		{
			var response = ScriptedResponse.text(200, StringTools.lpad("", "x", 1000));
			response.cutAfter = 100;
			response.hold = true;
			return response;
		});

		var request = new HTTPRequest<String>();
		request.timeout = 400;
		LoadOutcome.watch(request.load(server.url("/stalled")), async, function(outcome)
		{
			Assert.isTrue(outcome.failed, Std.string(outcome));
			Assert.isTrue(outcome.seconds >= 0.3 && outcome.seconds < 3, "the timeout of 400 ms took " + outcome.seconds + " s");
			async.done();
		});
	}

	// OpenFL passes URLRequest.idleTimeout, 30 s by default, as the timeout, so a
	// download or upload still under way when it passes has to carry on
	@:timeout(15000)
	public function testABodyThatKeepsComingOutlastsTheTimeout(async:Async):Void
	{
		var server = serve(function(_)
		{
			var response = ScriptedResponse.text(200, StringTools.lpad("", "z", 3000));
			response.pieceSize = 100;
			response.pause = 0.1;
			return response;
		});

		var request = new HTTPRequest<String>();
		request.timeout = 1000;
		LoadOutcome.watch(request.load(server.url("/steady")), async, function(outcome)
		{
			Assert.isTrue(outcome.completed, "a body still arriving after the timeout of 1 s failed after " + outcome.seconds + " s: " + Std.string(outcome));
			Assert.equals(3000, outcome.value == null ? -1 : outcome.value.length);
			async.done();
		});
	}

	@:timeout(10000)
	public function testAnAnswerWithinTheTimeoutCompletes(async:Async):Void
	{
		var server = serve(function(_)
		{
			var response = ScriptedResponse.text(200, StringTools.lpad("", "y", 4000));
			response.delay = 0.2;
			response.pieceSize = 1000;
			response.pause = 0.05;
			return response;
		});

		var request = new HTTPRequest<String>();
		request.timeout = 3000;
		LoadOutcome.watch(request.load(server.url("/slow")), async, function(outcome)
		{
			Assert.isTrue(outcome.completed, Std.string(outcome));
			Assert.equals(4000, outcome.value == null ? -1 : outcome.value.length);
			async.done();
		});
	}

	@:timeout(10000)
	public function testCancellingBeforeLoadingChangesNothing(async:Async):Void
	{
		var server = serve(function(_) return ScriptedResponse.text(200, "loaded"));
		var request = new HTTPRequest<String>();
		request.cancel();
		LoadOutcome.watch(request.load(server.url("/after-cancel")), async, function(outcome)
		{
			Assert.isTrue(outcome.completed, Std.string(outcome));
			Assert.equals("loaded", outcome.value);
			async.done();
		});
	}

	@:timeout(15000)
	public function testCancellingStopsTheTransfer(async:Async):Void
	{
		// URLLoader.close(): a load in progress is terminated at once, and
		// nothing completes afterwards
		var server = serve(function(_) return ScriptedResponse.unanswered());
		var request = new HTTPRequest<String>();
		var outcome:LoadOutcome<String> = null;
		LoadOutcome.watch(request.load(server.url("/cancelled")), async, function(result) outcome = result);

		ScriptedServer.poll(function() return server.requests().length > 0, 5, function(arrived)
		{
			Assert.isTrue(arrived, "the request never reached the server");
			request.cancel();

			ScriptedServer.poll(function() return server.countDisconnects() > 0, 3, function(closed)
			{
				Assert.isTrue(closed, "the connection stayed open after cancelling");

				// A moment for a late completion to show
				haxe.Timer.delay(function()
				{
					Assert.isFalse(outcome != null && outcome.completed, "the cancelled load " + outcome);
					async.done();
				}, 300);
			});
		});
	}

	@:timeout(10000)
	public function testACancelledLoadDoesNotComplete(async:Async):Void
	{
		// URLLoader.close() and XMLHttpRequest.abort(): an answer that comes
		// after cancelling is not delivered
		var server = serve(function(_)
		{
			var response = ScriptedResponse.text(200, "too late");
			response.delay = 0.5;
			return response;
		});

		var request = new HTTPRequest<String>();
		var outcome:LoadOutcome<String> = null;
		LoadOutcome.watch(request.load(server.url("/late")), async, function(result) outcome = result);

		ScriptedServer.poll(function() return server.requests().length > 0, 5, function(arrived)
		{
			Assert.isTrue(arrived, "the request never reached the server");
			request.cancel();

			// Longer than the server takes to answer
			haxe.Timer.delay(function()
			{
				Assert.isFalse(outcome != null && outcome.completed, "the cancelled load " + outcome);
				Assert.isNull(request.responseData, "the cancelled load set responseData");
				async.done();
			}, 1200);
		});
	}

	@:timeout(15000)
	public function testARequestLoadsAgainAfterCancelling(async:Async):Void
	{
		var server = serve(function(request)
		{
			if (request.path == "/held") return ScriptedResponse.unanswered();
			return ScriptedResponse.text(200, "answered " + request.path);
		});

		var request = new HTTPRequest<String>();
		var first:LoadOutcome<String> = null;
		LoadOutcome.watch(request.load(server.url("/held")), async, function(result) first = result);

		ScriptedServer.poll(function() return server.requests().length > 0, 5, function(arrived)
		{
			Assert.isTrue(arrived, "the first request never reached the server");
			request.cancel();

			LoadOutcome.watch(request.load(server.url("/second")), async, function(outcome)
			{
				Assert.isTrue(outcome.completed, Std.string(outcome));
				Assert.equals("answered /second", outcome.value);
				Assert.equals(200, request.responseStatus);
				Assert.isFalse(first != null && first.completed, "the cancelled load " + first);
				async.done();
			});
		});
	}

	@:timeout(10000)
	public function testARequestMadeWhileAnotherWaitsIsSentAtOnce(async:Async):Void
	{
		// The transfer thread waits on the sockets of the transfers it has. A new request wakes
		// it, rather than waiting for one of those to have activity or for the wait to run out.
		var quiet = serve(function(_) return ScriptedResponse.unanswered());
		var quick = serve(function(_) return ScriptedResponse.text(200, "ok"));

		var waiting = new HTTPRequest<String>();
		waiting.timeout = 4000;
		waiting.load(quiet.url("/quiet"));

		ScriptedServer.poll(function() return quiet.requests().length > 0, 5, function(arrived)
		{
			Assert.isTrue(arrived, "the first request never reached its server");

			// Long enough for the transfer thread to be waiting on the quiet connection
			haxe.Timer.delay(function()
			{
				var request = new HTTPRequest<String>();
				LoadOutcome.watch(request.load(quick.url("/quick")), async, function(outcome)
				{
					Assert.isTrue(outcome.completed, Std.string(outcome));
					Assert.isTrue(outcome.seconds < 0.5, "the second request took " + outcome.seconds + " s");
					async.done();
				});
			}, 150);
		});
	}

	@:timeout(10000)
	public function testTwoRequestsLoadAtOnce(async:Async):Void
	{
		var server = serve(function(request)
		{
			var response = ScriptedResponse.text(200, "answer for " + request.path);
			response.delay = 0.3;
			return response;
		});

		var results = new Map<String, String>();
		var finished = 0;

		for (path in ["/first", "/second"])
		{
			var request = new HTTPRequest<String>();
			LoadOutcome.watch(request.load(server.url(path)), async, function(outcome)
			{
				Assert.isTrue(outcome.completed, path + " " + outcome);
				Assert.equals(200, request.responseStatus);
				results.set(path, outcome.value);
				if (++finished == 2)
				{
					Assert.equals("answer for /first", results.get("/first"));
					Assert.equals("answer for /second", results.get("/second"));
					async.done();
				}
			});
		}
	}

	@:timeout(20000)
	public function testManyRequestsLoadInParallel(async:Async):Void
	{
		var count = 24;
		var server = serve(function(request)
		{
			var response = ScriptedResponse.text(200, "answer for " + request.path);
			response.delay = 0.1;
			return response;
		});

		var finished = 0;
		var mismatched = [];
		var failed = [];

		for (i in 0...count)
		{
			var request = new HTTPRequest<String>();
			LoadOutcome.watch(request.load(server.url("/parallel/" + i)), async, function(outcome)
			{
				if (!outcome.completed) failed.push(i + ": " + outcome);
				else if (outcome.value != "answer for /parallel/" + i) mismatched.push(i + ": " + outcome.value);

				if (++finished == count)
				{
					Assert.same([], failed, "requests failed");
					Assert.same([], mismatched, "requests got another's answer");
					Assert.equals(count, server.requests().length);
					async.done();
				}
			});
		}
	}

	@:timeout(15000)
	public function testACancelledFileLoadDoesNotFinish(async:Async):Void
	{
		// The load thread is busy with a large file, so the cancelled load is still
		// queued when it is cancelled, and when it is loaded again
		var large = Sys.getCwd() + "lime-test-cancel-large.bin";
		var first = Sys.getCwd() + "lime-test-cancel-first.txt";
		var second = Sys.getCwd() + "lime-test-cancel-second.txt";
		sys.io.File.saveBytes(large, Bytes.alloc(32 * 1024 * 1024));
		sys.io.File.saveContent(first, "first");
		sys.io.File.saveContent(second, "second");

		var busy = new HTTPRequest<Bytes>();
		var cancelled = new HTTPRequest<String>();
		var reloaded = new HTTPRequest<String>();

		var cancelledOutcome:LoadOutcome<String> = null;
		var staleOutcome:LoadOutcome<String> = null;
		var cancelledProgress = 0;
		var reloadedOutcome:LoadOutcome<String> = null;

		LoadOutcome.watch(busy.load(large), async, function(_) {});
		var cancelledFuture = cancelled.load(first);
		cancelledFuture.onProgress(function(_, _) cancelledProgress++);
		LoadOutcome.watch(cancelledFuture, async, function(result) cancelledOutcome = result);
		cancelled.cancel();
		LoadOutcome.watch(reloaded.load(first), async, function(result) staleOutcome = result);
		reloaded.cancel();
		LoadOutcome.watch(reloaded.load(second), async, function(result) reloadedOutcome = result);

		ScriptedServer.poll(function() return reloadedOutcome != null, 10, function(finished)
		{
			// A moment for the cancelled loads to show
			haxe.Timer.delay(function()
			{
				Assert.isTrue(finished, "the load after cancelling never finished");
				if (reloadedOutcome != null)
				{
					Assert.isTrue(reloadedOutcome.completed, Std.string(reloadedOutcome));
					Assert.equals("second", reloadedOutcome.value);
				}
				Assert.isNull(cancelledOutcome, "the cancelled load " + cancelledOutcome);
				Assert.equals(0, cancelledProgress, "the cancelled load reported progress");
				Assert.isNull(staleOutcome, "the load cancelled before loading again " + staleOutcome);
				for (path in [large, first, second]) sys.FileSystem.deleteFile(path);
				async.done();
			}, 300);
		});
	}

	@:timeout(15000)
	public function testCancellingAnotherRequestFromAProgressHandler(async:Async):Void
	{
		// Both bodies come in pieces, so both requests report progress on the same ticks
		var server = serve(function(_)
		{
			var response = ScriptedResponse.bytes(200, Bytes.alloc(64 * 1024));
			response.pieceSize = 1024;
			response.pause = 0.002;
			return response;
		});

		var first = new HTTPRequest<Bytes>();
		var second = new HTTPRequest<Bytes>();
		var firstOutcome:LoadOutcome<Bytes> = null;
		var secondOutcome:LoadOutcome<Bytes> = null;
		var secondProgressAfterCancel = false;
		var cancelledSecond = false;

		var firstFuture = first.load(server.url("/first"));
		firstFuture.onProgress(function(_, _)
		{
			if (!cancelledSecond)
			{
				cancelledSecond = true;
				second.cancel();
			}
		});
		LoadOutcome.watch(firstFuture, async, function(result) firstOutcome = result);
		var future = second.load(server.url("/second"));
		future.onProgress(function(_, _) if (cancelledSecond) secondProgressAfterCancel = true);
		LoadOutcome.watch(future, async, function(result) secondOutcome = result);

		ScriptedServer.poll(function() return firstOutcome != null, 10, function(finished)
		{
			haxe.Timer.delay(function()
			{
				Assert.isTrue(finished, "the first request never finished");
				Assert.isTrue(firstOutcome != null && firstOutcome.completed, Std.string(firstOutcome));
				Assert.isTrue(cancelledSecond, "the first request reported no progress");
				Assert.isFalse(secondProgressAfterCancel, "the cancelled request reported progress");
				Assert.isNull(secondOutcome, "the cancelled request " + secondOutcome);
				async.done();
			}, 300);
		});
	}

	@:timeout(15000)
	public function testCancellingARequestThatHasJustEnded(async:Async):Void
	{
		// Both answers are in before the main thread takes either, as while a level loads, so the second's end is
		// already on its way when the first's handler cancels it. It is heard no more, as with URLLoader.close()
		endTogether(async, function(second, _) second.cancel(), function(second, outcome, _)
		{
			Assert.isNull(outcome, "the cancelled request " + outcome);
			Assert.isNull(second.responseData);
			async.done();
		});
	}

	@:timeout(15000)
	public function testLoadingAgainARequestThatHasJustEnded(async:Async):Void
	{
		var again:LoadOutcome<String> = null;
		endTogether(async, function(second, server)
		{
			LoadOutcome.watch(second.load(server.url("/again")), async, function(result) again = result);
		}, function(second, outcome, _)
		{
			ScriptedServer.poll(function() return again != null, 5, function(_)
			{
				Assert.isNull(outcome, "the load that was replaced " + outcome);
				Assert.isTrue(again != null && again.completed, "the load after it " + again);
				if (again != null) Assert.equals("answer for /again", again.value);
				async.done();
			});
		});
	}

	// Loads two requests that have both ended by the time the application's loop goes on, runs change from the first's
	// handler, and gives then what the second's first load came to
	private function endTogether(async:Async, change:HTTPRequest<String>->ScriptedServer->Void,
			then:HTTPRequest<String>->LoadOutcome<String>->ScriptedServer->Void):Void
	{
		var server = serve(function(request)
		{
			var response = ScriptedResponse.text(200, "answer for " + request.path);
			response.delay = 0.3;
			return response;
		});
		var first = new HTTPRequest<String>();
		var second = new HTTPRequest<String>();
		var ended:Array<HTTPRequest<String>> = [];
		var outcome:LoadOutcome<String> = null;

		// Whichever ends first changes the other
		var watch = function(request:HTTPRequest<String>, path:String)
		{
			LoadOutcome.watch(request.load(server.url(path)), async, function(result)
			{
				ended.push(request);
				if (ended.length > 1)
				{
					outcome = result;
					return;
				}

				var other = request == first ? second : first;
				change(other, server);
				haxe.Timer.delay(function() then(other, outcome, server), 500);
			});
		};
		watch(first, "/first");
		watch(second, "/second");

		// Long enough for both answers to come back while the loop waits
		ScriptedServer.poll(function() return server.requests().length == 2, 5, function(arrived)
		{
			Assert.isTrue(arrived, "the requests never reached the server");
			Sys.sleep(1);
		});
	}

	@:timeout(20000)
	public function testNothingIsLeftRunningOnceTransfersEnd(async:Async):Void
	{
		// The transfer thread and the timer that reports progress, 125 times a second, end with the last transfer, so an
		// application that has loaded what it needs can sleep, and a cancelled request can be collected
		var server = serve(function(request)
		{
			if (request.path == "/held") return ScriptedResponse.unanswered();
			return ScriptedResponse.text(200, "ok");
		});
		var held = new HTTPRequest<String>();
		held.load(server.url("/held"));

		LoadOutcome.watch(new HTTPRequest<String>().load(server.url("/first")), async, function(outcome)
		{
			Assert.isTrue(outcome.completed, Std.string(outcome));
			held.cancel();

			LoadOutcome.watch(new HTTPRequest<String>().load(server.url("/second")), async, function(outcome)
			{
				Assert.isTrue(outcome.completed, Std.string(outcome));
				ScriptedServer.poll(function() return !NativeHTTPRequest.multiThreadPoolRunning, 5, function(ended)
				{
					Assert.isTrue(ended, "the transfer thread went on with no transfers");
					Assert.isNull(NativeHTTPRequest.multiProgressTimer, "the progress timer went on with no transfers");
					Assert.equals(0, NativeHTTPRequest.activeInstances.length, "a request that ended is still held");
					Assert.equals(0, Lambda.count(NativeHTTPRequest.multiInstances), "a transfer that ended is still held");
					async.done();
				});
			});
		});
	}

	@:timeout(10000)
	public function testCancellingFromTheLastProgressReport(async:Async):Void
	{
		// A chunked body has no length, so only the last report has loaded == total
		var server = serve(function(_)
		{
			var response = new ScriptedResponse(200);
			response.chunks = [Bytes.ofString("first "), Bytes.ofString("last")];
			return response;
		});

		var request = new HTTPRequest<String>();
		var outcome:LoadOutcome<String> = null;
		var cancelled = false;
		var future = request.load(server.url("/chunked"));
		future.onProgress(function(loaded, total)
		{
			if (loaded > 0 && loaded == total && !cancelled)
			{
				cancelled = true;
				request.cancel();
			}
		});
		LoadOutcome.watch(future, async, function(result) outcome = result);

		ScriptedServer.poll(function() return cancelled, 5, function(_)
		{
			haxe.Timer.delay(function()
			{
				Assert.isTrue(cancelled, "the last progress report never came");
				Assert.isNull(outcome, "the load cancelled from its progress handler " + outcome);
				async.done();
			}, 300);
		});
	}

	// Loading again gave the new load a handle of its own and left the transfer it replaced running, which a stalled
	// server never ends: its connection stayed open for as long as the application ran (#2585)
	@:timeout(20000)
	public function testLoadingAgainStopsTheTransferItReplaces(async:Async):Void
	{
		var server = serve(function(request)
		{
			if (request.path == "/stalls") return ScriptedResponse.unanswered();
			return ScriptedResponse.text(200, "ok");
		});

		var request = new HTTPRequest<String>();
		request.load(server.url("/stalls"));

		// The first transfer has reached the server before the request is loaded again
		ScriptedServer.poll(function() return server.requests().length > 0, 5, function(arrived)
		{
			Assert.isTrue(arrived, "the first load never reached the server");

			LoadOutcome.watch(request.load(server.url("/answers")), async, function(outcome)
			{
				Assert.isTrue(outcome.completed, Std.string(outcome));

				ScriptedServer.poll(function() return server.countDisconnects() > 0, 5, function(closed)
				{
					Assert.isTrue(closed, "the transfer the second load replaced still held its connection 5 seconds later");
					async.done();
				});
			});
		});
	}

	// A URL was told from a file path by finding http:// or https:// anywhere in it, case-sensitively, so an HTTP URL
	// with its scheme in capitals was read as a file, and another scheme's URL with http:// later in it went to curl (#2611)
	@:timeout(10000)
	public function testAnHTTPSchemeInCapitalsIsAURL(async:Async):Void
	{
		var server = serve(function(request) return ScriptedResponse.text(200, "answered"));
		var request = new HTTPRequest<String>();
		LoadOutcome.watch(request.load(StringTools.replace(server.url("/capitals"), "http://", "HTTP://")), async, function(outcome)
		{
			Assert.isTrue(outcome.completed, "HTTP:// was not loaded as a URL: " + outcome);
			Assert.equals(1, server.requests().length, "the server was not asked");
			async.done();
		});
	}

	@:timeout(10000)
	public function testAnotherSchemeWithHTTPInItIsNotSentToCurl(async:Async):Void
	{
		var ftp = new CountingListener();
		var request = new HTTPRequest<String>();
		LoadOutcome.watch(request.load("ftp://127.0.0.1:" + ftp.port + "/list?next=http://127.0.0.1/"), async, function(outcome)
		{
			ftp.stop();
			Assert.isTrue(outcome.failed, "an ftp:// URL loaded: " + outcome);
			Assert.equals(0, ftp.connections(), "an ftp:// URL with http:// later in it was sent to curl, which connected to the FTP port");
			async.done();
		});
	}

	private function serve(answer:RecordedRequest->ScriptedResponse):ScriptedServer
	{
		var server = new ScriptedServer(answer);
		servers.push(server);
		return server;
	}
	#end
}
