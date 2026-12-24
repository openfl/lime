package ui;

import lime.app.Application;
import lime.ui.FocusDirection;
import lime.ui.WebView;
import lime.ui.Window;
import utest.Assert;
import utest.Test;

/**
	These drive the system's real engine, so they need it installed. Views made
	without a window are never shown, and windows are hidden.
**/
class WebViewTest extends Test
{
	private var view:WebView;

	// A link first, an input last, and hidden elements that do not take the focus
	private static inline var FOCUS_PAGE = "<!doctype html><html><body><a href='#'>link</a> <input id='first'> <input id='middle'> <input id='last'>"
		+ "<input id='hidden' type='hidden'><button id='gone' style='display: none'>gone</button></body></html>";

	public function new()
	{
		super();
	}

	public function testFocusDirectionsHaveTheEnginesValues():Void
	{
		Assert.equals(0, (FocusDirection.BOTTOM : Int));
		Assert.equals(1, (FocusDirection.NONE : Int));
		Assert.equals(2, (FocusDirection.TOP : Int));
	}

	#if (js && html5)
	@:timeout(10000)
	public function testFocusEntersThePageAtItsFirstOrLastElement(async:utest.Async):Void
	{
		var view:WebView = null;
		var loaded = false;
		var timer = new haxe.Timer(10);
		var started = false;
		var end = haxe.Timer.stamp() + 8;
		timer.run = function()
		{
			// A view is only shown in a window, which the tests start before
			if (view == null)
			{
				if (Application.current.window == null) return;
				view = new WebView(Application.current.window, {width: 200, height: 100});
				view.onLoad.add(function() loaded = true);
				view.loadHTML(FOCUS_PAGE);
				return;
			}

			// A run already queued can come after stop()
			if (started || (!loaded && haxe.Timer.stamp() < end)) return;
			started = true;
			timer.stop();

			if (!loaded)
			{
				Assert.fail("onLoad was not dispatched");
				view.close();
				async.done();
				return;
			}

			var frame:js.html.IFrameElement = @:privateAccess view.__backend.frame;
			var focused = function()
			{
				var element = frame.contentDocument.activeElement;
				return element.id != "" ? element.id : element.tagName;
			};

			view.focus(TOP);
			var top = focused();
			Assert.equals("A", top, "focus(TOP) entered at " + top);

			view.focus(BOTTOM);
			var bottom = focused();
			Assert.equals("last", bottom, "focus(BOTTOM) entered at " + bottom);

			view.focus();
			var none = focused();
			Assert.equals("last", none, "focus() moved the focus to " + none);

			view.close();
			async.done();
		};
	}
	#end

	#if (lime_cffi && !macro)
	public function setup():Void
	{
		view = WebView.isSupported ? new WebView() : null;
	}

	public function teardown():Void
	{
		if (view != null)
		{
			view.close();
			view = null;
		}
	}

	public function testALoadedPageHasItsTitle():Void
	{
		if (!canRun()) return;

		var loaded = false;
		view.onLoad.add(function() loaded = true);
		view.loadHTML("<!doctype html><html><head><title>Lime test</title></head><body>hello</body></html>");

		Assert.isTrue(pumpUntil(function() return loaded), "onLoad was not dispatched");
		Assert.isTrue(pumpUntil(function() return view.title == "Lime test"), 'title is "${view.title}"');
	}

	public function testThePageAndTheApplicationTalkBothWays():Void
	{
		if (!canRun()) return;

		var messages:Array<String> = [];
		view.onMessage.add(function(message)
		{
			messages.push(message);
			if (message == "ready") view.postMessage("ping é \"quoted\"");
		});

		view.loadHTML("<!doctype html><html><body><script>
			window.chrome.webview.addEventListener('message', function (event) {
				window.chrome.webview.postMessage('echo:' + event.data);
			});
			window.chrome.webview.postMessage('ready');
		</script></body></html>");

		Assert.isTrue(pumpUntil(function() return messages.length >= 2), 'expected two messages, got $messages');
		Assert.equals("ready", messages[0]);
		Assert.equals("echo:ping é \"quoted\"", messages[1]);
	}

	public function testScriptsRunInThePage():Void
	{
		if (!canRun()) return;

		var messages:Array<String> = [];
		view.onMessage.add(messages.push);
		view.addInitScript("window.fromInit = 'init';");

		var loaded = false;
		view.onLoad.add(function() loaded = true);
		view.loadHTML("<!doctype html><html><body></body></html>");

		Assert.isTrue(pumpUntil(function() return loaded), "onLoad was not dispatched");
		view.evaluateJavaScript("window.chrome.webview.postMessage(window.fromInit + ':ran');");
		Assert.isTrue(pumpUntil(function() return messages.length > 0), "the script did not report");
		Assert.equals("init:ran", messages[0]);
	}

	public function testAScriptGivesItsValue():Void
	{
		if (!canRun()) return;

		loadAndWait("<!doctype html><html><head><title>Value</title></head><body></body></html>");

		var value:String = null;
		view.evaluateJavaScript("document.title + ' ' + (6 * 7)").onComplete(function(result) value = result);

		Assert.isTrue(pumpUntil(function() return value != null), "the script did not report back");
		Assert.equals('"Value 42"', value);
	}

	public function testAClosedViewFailsAScript():Void
	{
		if (!canRun()) return;

		view.close();

		var failed = false;
		view.evaluateJavaScript("1").onError(function(_) failed = true);
		Assert.isTrue(failed);
	}

	public function testAScriptInFlightFailsWhenTheViewCloses():Void
	{
		if (!canRun()) return;

		loadAndWait("<!doctype html><html><body></body></html>");

		var failed = false;
		view.evaluateJavaScript("1").onError(function(_) failed = true);
		view.close();

		Assert.isTrue(failed);
		pumpFor(0.2);
	}

	public function testAPageFromHTMLIsNotAskedAbout():Void
	{
		if (!canRun()) return;

		var asked:Array<String> = [];
		view.onNavigate.add(asked.push);
		loadAndWait("<!doctype html><html><body></body></html>");

		Assert.equals(0, asked.length, Std.string(asked));
		Assert.equals("about:blank", view.url);
	}

	public function testAPageCannotForgeAnEvent():Void
	{
		if (!canRun()) return;

		var messages:Array<String> = [];
		view.onMessage.add(messages.push);
		view.loadHTML("<!doctype html><html><body><script>
			window.chrome.webview.postMessage('a\u001E1\u001Fmessage\u001Fb');
		</script></body></html>");

		Assert.isTrue(pumpUntil(function() return messages.length > 0), "the message did not arrive");
		Assert.equals(1, messages.length);
		Assert.equals("a\x1E1\x1Fmessage\x1Fb", messages[0]);
	}

	public function testCaptureReportsBack():Void
	{
		if (!canRun()) return;

		loadAndWait("<!doctype html><html><body></body></html>");

		var reported = false;
		view.capture().onComplete(function(_) reported = true).onError(function(_) reported = true);
		Assert.isTrue(pumpUntil(function() return reported), "capture did not report back");
	}

	#if windows
	public function testACaptureIsAPictureOfThePage():Void
	{
		if (!canRun()) return;

		loadAndWait("<!doctype html><html><body style='margin: 0; background: #ff0000'></body></html>");
		pumpFor(0.3);

		var image:lime.graphics.Image = null;
		var failed:String = null;
		view.capture().onComplete(function(value) image = value).onError(function(error) failed = Std.string(error));
		Assert.isTrue(pumpUntil(function() return image != null || failed != null), "capture did not report back");
		Assert.isNull(failed);
		if (image == null) return;

		Assert.isTrue(image.width > 0 && image.height > 0, "the picture is " + image.width + " by " + image.height);
		Assert.equals("FF0000FF", StringTools.hex(image.getPixel32(Std.int(image.width / 2), Std.int(image.height / 2), RGBA32), 8));
	}
	#end

	public function testAClosedViewHasNothingToGive():Void
	{
		if (!canRun()) return;

		view.close();
		var failures = 0;
		view.capture().onComplete(function(_) Assert.fail("a closed view was captured")).onError(function(_) failures++);
		view.printToPDF("closed.pdf").onComplete(function(_) Assert.fail("a closed view was printed")).onError(function(_) failures++);
		Assert.isTrue(pumpUntil(function() return failures == 2, 2), "a closed view did not say it has nothing");

		view.reload();
		view.stop();
		view.goBack();
		view.goForward();
		Assert.isFalse(view.canGoBack);
		Assert.isFalse(view.canGoForward);
		Assert.isNull(view.url);
		Assert.isNull(view.title);
	}

	public function testHistoryAndReload():Void
	{
		if (!canRun()) return;

		var server = new net.ScriptedServer(function(request) return net.ScriptedServer.ScriptedResponse.text(200,
			"<!doctype html><html><head><title>" + request.path + "</title></head><body></body></html>",
			["Content-Type: text/html", "Cache-Control: no-store"]));
		var asked = function(path:String) return Lambda.count(server.requests(), function(request) return request.path == path);
		var shows = function(path:String) return pumpUntil(function() return view.title == path, 10);

		Assert.isFalse(view.canGoBack);
		Assert.isFalse(view.canGoForward);

		view.load(server.url("/first"));
		Assert.isTrue(shows("/first"), "title is " + view.title);
		view.load(server.url("/second"));
		Assert.isTrue(shows("/second"), "title is " + view.title);
		Assert.isTrue(pumpUntil(function() return view.canGoBack, 5), "there is no page to go back to");
		Assert.isFalse(view.canGoForward);

		view.goBack();
		Assert.isTrue(shows("/first"), "after goBack() the title is " + view.title);
		Assert.isTrue(pumpUntil(function() return view.canGoForward, 5), "there is no page to go forward to");
		Assert.equals(server.url("/first"), view.url);

		view.goForward();
		Assert.isTrue(shows("/second"), "after goForward() the title is " + view.title);

		var before = asked("/second");
		view.reload();
		Assert.isTrue(pumpUntil(function() return asked("/second") > before, 10), "reload() did not ask for the page again");

		server.stop();
	}

	public function testStopEndsALoad():Void
	{
		if (!canRun()) return;

		var server = new net.ScriptedServer(function(_)
		{
			var response = net.ScriptedServer.ScriptedResponse.text(200, "<!doctype html><title>late</title>", ["Content-Type: text/html"]);
			response.delay = 2;
			return response;
		});

		loadAndWait("<!doctype html><html><head><title>there</title></head><body></body></html>");
		view.load(server.url("/slow"));
		Assert.isTrue(pumpUntil(function() return server.requests().length > 0, 10), "the page was not asked for");
		view.stop();
		pumpFor(3);
		Assert.notEquals("late", view.title);

		server.stop();
	}

	public function testClosingDispatchesOnCloseOnce():Void
	{
		if (!canRun()) return;

		var closed = 0;
		view.onClose.add(function() closed++);
		view.close();
		view.close();

		Assert.equals(1, closed);
	}

	public function testCancelingANavigationStopsIt():Void
	{
		if (!canRun()) return;

		var loaded = false;
		view.onLoad.add(function() loaded = true);
		view.loadHTML("<!doctype html><html><head><title>Stays</title></head><body></body></html>");
		Assert.isTrue(pumpUntil(function() return loaded), "the first page did not load");

		var asked:Array<String> = [];
		var changed:Array<String> = [];
		var errors:Array<String> = [];
		view.onError.add(errors.push);
		view.onURLChange.add(changed.push);
		view.onNavigate.add(function(url)
		{
			asked.push(url);
			view.onNavigate.cancel();
		});

		view.load("https://example.invalid/never");

		Assert.isTrue(pumpUntil(function() return asked.length > 0), "onNavigate was not dispatched");
		Assert.equals("https://example.invalid/never", asked[0]);
		pumpFor(0.5);
		Assert.equals(0, changed.length);
		Assert.equals(0, errors.length, Std.string(errors));
		Assert.equals("Stays", view.title);
	}

	public function testAViewCanCloseFromItsOwnListener():Void
	{
		if (!canRun()) return;

		var closing = view;
		var asked = 0;
		closing.onNavigate.add(function(_)
		{
			asked++;
			closing.close();
		});

		closing.load("about:blank");
		Assert.isTrue(pumpUntil(function() return asked > 0), "onNavigate was not dispatched");
		pumpFor(0.2);

		// What is asked of a closed view does nothing
		closing.load("about:blank");
		Assert.equals(null, closing.url);
	}

	// onNavigate is dispatched from inside the web engine's own callback, and a listener's exception unwound
	// through it: on C++ that is undefined and usually ends the process, and on HashLink it left the view
	// dispatching for good, so its close() was deferred for ever (#2612). As menus and drags have since #2459,
	// what the listener throws is kept for the frame loop to throw, and the navigation goes ahead. Where it isn't,
	// this test can end the run, which is why CI runs WebViewTest in steps of its own
	public function testAnExceptionFromAnOnNavigateListenerIsThrownFromTheFrameLoop():Void
	{
		if (!canRun()) return;

		#if target.threaded
		// Where the report holds, the exception unwinds through the engine's own handler, after which no view or
		// window could be made in the process, so it runs in a copy of the application
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testAnExceptionFromAnOnNavigateListenerIsThrownFromTheFrameLoop", 20);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}
		#end

		var thrown = "thrown by onNavigate";
		var asked = 0;
		var changed:Array<String> = [];
		view.onNavigate.add(function(_)
		{
			asked++;
			throw thrown;
		});
		view.onURLChange.add(changed.push);

		var caught:Dynamic = null;

		// A page of its own, as a new view is at about:blank already, so loading that changes no URL
		var server = new net.ScriptedServer(function(_) return net.ScriptedServer.ScriptedResponse.text(200, "next"));

		try
		{
			view.load(server.url("/next"));
			pumpUntil(function() return asked > 0 && changed.length > 0, 10);
		}
		catch (e:Dynamic)
		{
			caught = e;
		}

		server.stop();

		var pending = @:privateAccess lime._internal.backend.native.NativeApplication.deferredExceptionPending;
		var deferred = @:privateAccess lime._internal.backend.native.NativeApplication.deferredException;
		// Nothing is left to come out of the application's own next update
		@:privateAccess lime._internal.backend.native.NativeApplication.deferredException = null;
		@:privateAccess lime._internal.backend.native.NativeApplication.deferredExceptionPending = false;

		Assert.isTrue(asked > 0, "onNavigate was not dispatched");
		Assert.isNull(caught, "the listener's exception came out of the web engine's callback: " + caught);
		Assert.isTrue(pending && Std.string(deferred) == thrown, "the listener's exception wasn't kept for the frame loop: " + deferred);
		Assert.isTrue(changed.length > 0, "the navigation didn't go ahead");
	}

	public function testAViewClosedFromItsOwnListenerCanBeCollected():Void
	{
		if (!canRun()) return;

		var asked = [0];
		closeFromListener(asked);

		// Collect after the listener, while the closed view still waits for the next update
		var end = Sys.time() + 20;

		while (asked[0] == 0 && Sys.time() < end)
		{
			@:privateAccess lime._internal.backend.native.NativeCFFI.lime_web_view_process_events();
			Sys.sleep(0.005);
		}

		Assert.equals(1, asked[0], "onNavigate was not dispatched");
		collect();

		// New views can be given the memory of the collected one
		var others = [for (i in 0...8) new WebView()];
		var loaded = 0;

		for (other in others)
		{
			other.onLoad.add(function() loaded++);
			other.loadHTML("<!doctype html><html><body></body></html>");
		}

		Assert.isTrue(pumpUntil(function() return loaded == others.length), loaded + " of " + others.length + " views loaded");

		for (other in others)
		{
			other.close();
		}
	}

	public function testAPageCanBeSavedAsAPDF():Void
	{
		if (!canRun()) return;

		var path = haxe.io.Path.join([Sys.getCwd(), "web-view-test.pdf"]);
		if (sys.FileSystem.exists(path)) sys.FileSystem.deleteFile(path);

		var loaded = false;
		view.onLoad.add(function() loaded = true);
		view.loadHTML("<!doctype html><html><body><h1>Report</h1></body></html>");
		Assert.isTrue(pumpUntil(function() return loaded), "onLoad was not dispatched");

		var saved:String = null;
		var failed:String = null;
		view.printToPDF(path).onComplete(function(value) saved = value).onError(function(error) failed = Std.string(error));

		Assert.isTrue(pumpUntil(function() return saved != null || failed != null), "printToPDF did not report back");
		Assert.equals(null, failed);
		Assert.equals(path, saved);

		if (sys.FileSystem.exists(path))
		{
			Assert.equals("%PDF", sys.io.File.getBytes(path).getString(0, 4));
			sys.FileSystem.deleteFile(path);
		}
	}

	public function testAPDFHasTheSizeAskedFor():Void
	{
		if (!canRun()) return;

		loadAndWait("<!doctype html><html><body><h1>Report</h1></body></html>");

		// WebViewPDFOptions: inches, and Letter without any. A PDF's points are 72 to the inch
		Assert.same([612, 792], pageSize(null));
		Assert.same([612, 792], pageSize({}));
		Assert.same([360, 792], pageSize({pageWidth: 5}));
		Assert.same([612, 432], pageSize({pageHeight: 6}));
		Assert.same([360, 432], pageSize({pageWidth: 5, pageHeight: 6}));
	}

	private function pageSize(options:lime.ui.WebViewPDFOptions):Array<Int>
	{
		var path = haxe.io.Path.join([Sys.getCwd(), "web-view-size-test.pdf"]);
		var ended = false;
		view.printToPDF(path, options).onComplete(function(_) ended = true).onError(function(error)
		{
			Assert.fail("the PDF failed: " + error);
			ended = true;
		});
		Assert.isTrue(pumpUntil(function() return ended), "printToPDF did not report back");
		if (!sys.FileSystem.exists(path)) return null;

		var bytes = sys.io.File.getBytes(path);
		sys.FileSystem.deleteFile(path);
		var text = new StringBuf();
		for (i in 0...bytes.length)
		{
			var code = bytes.get(i);
			text.addChar(code > 31 && code < 127 ? code : 32);
		}
		var box = ~/\/MediaBox *\[ *0 +0 +([0-9.]+) +([0-9.]+)/;
		return box.match(text.toString()) ? [Math.round(Std.parseFloat(box.matched(1))), Math.round(Std.parseFloat(box.matched(2)))] : null;
	}

	public function testAPDFInAFolderThatIsNotThereFails():Void
	{
		if (!canRun()) return;

		var loaded = false;
		view.onLoad.add(function() loaded = true);
		view.loadHTML("<!doctype html><html><body></body></html>");
		Assert.isTrue(pumpUntil(function() return loaded), "onLoad was not dispatched");

		var saved = false;
		var message = "";
		var failed = false;
		view.printToPDF(haxe.io.Path.join([Sys.getCwd(), "no-such-folder", "report.pdf"])).onComplete(function(_) saved = true)
			.onError(function(error)
			{
				failed = true;
				message = Std.string(error);
			});

		Assert.isTrue(pumpUntil(function() return saved || failed), "printToPDF did not report back");
		Assert.isTrue(failed);
		Assert.isTrue(message.indexOf("no-such-folder") > -1, "the error was " + message);
	}

	public function testAViewLetsGoOfItsWindow():Void
	{
		if (!canRun()) return;

		var window = create();
		if (window == null)
		{
			trace("No window can be created here, so a view in one was not tested");
			Assert.pass();
			return;
		}

		// A window that outlives its views would keep each of them otherwise
		var held = function() return @:privateAccess window.onClose.__listeners.length + @:privateAccess window.onMouseDown.__listeners.length
			+ @:privateAccess window.onDisplayScaleChange.__listeners.length;
		var before = held();
		var inWindow = new WebView(window, {width: 20, height: 20});
		Assert.isTrue(held() > before);
		inWindow.close();
		Assert.equals(before, held());

		// The window is left open, hidden, as closing the last window of the application ends it
	}

	#if windows
	public function testAPageHasTheSizeOfItsView():Void
	{
		if (!canRun()) return;

		var window = create();
		if (window == null)
		{
			trace("No window can be created here, so a view in one was not tested");
			Assert.pass();
			return;
		}

		view.close();
		view = new WebView(window, {width: 300, height: 200});
		loadAndWait("<!doctype html><html><body></body></html>");
		Assert.isTrue(hasPageSize(300, 200), "the page is " + pageSizeInView() + " in a view of 300 by 200");
		view.resize(240, 160);
		Assert.isTrue(hasPageSize(240, 160), "the page is " + pageSizeInView() + " in a view of 240 by 160");
	}

	private function hasPageSize(width:Int, height:Int):Bool
	{
		// The engine resizes the page on its own thread
		return pumpUntil(function() return pageSizeInView() == '"' + width + "x" + height + '"', 5);
	}

	private function pageSizeInView():String
	{
		var value:String = null;
		view.evaluateJavaScript("window.innerWidth + 'x' + window.innerHeight").onComplete(function(result) value = result);
		pumpUntil(function() return value != null, 2);
		return value;
	}
	#end

	public function testAViewSitsInItsWindowAndClosesWithIt():Void
	{
		if (!canRun()) return;

		var window = create();
		var other = create();
		if (window == null || other == null)
		{
			trace("No window can be created here, so a view in one was not tested");
			Assert.pass();
			return;
		}

		var inWindow = new WebView(window, {x: 2, y: 3, width: 40, height: 30});
		Assert.equals(window, inWindow.window);
		Assert.equals(2, inWindow.x);
		Assert.equals(3, inWindow.y);
		Assert.equals(40, inWindow.width);
		Assert.equals(30, inWindow.height);

		var loaded = false;
		inWindow.onLoad.add(function() loaded = true);
		inWindow.loadHTML("<!doctype html><html><head><title>In a window</title></head><body></body></html>");
		Assert.isTrue(pumpUntil(function() return loaded), "onLoad was not dispatched");

		inWindow.x = 5;
		inWindow.width = 50;
		Assert.equals(5, inWindow.x);
		Assert.equals(50, inWindow.width);
		inWindow.visible = false;
		Assert.isFalse(inWindow.visible);
		inWindow.visible = true;

		window.close();
		pumpFor(0.1);
		Assert.equals(null, inWindow.title);
	}

	public function testAViewFillsItsWindowByDefault():Void
	{
		if (!canRun()) return;

		var window = create();
		var other = create();
		if (window == null || other == null)
		{
			Assert.pass();
			return;
		}

		var filling = new WebView(window);
		Assert.equals(0, filling.x);
		Assert.equals(window.width, filling.width);
		Assert.equals(window.height, filling.height);
		Assert.isTrue(filling.visible);

		filling.move(4, 6);
		filling.resize(20, 10);
		Assert.equals(4, filling.x);
		Assert.equals(6, filling.y);
		Assert.equals(20, filling.width);
		Assert.equals(10, filling.height);

		var hidden = new WebView(window, {hidden: true});
		Assert.isFalse(hidden.visible);

		window.close();
		pumpFor(0.1);
	}

	public function testAViewStaysWhileItsWindowStaysOpen():Void
	{
		if (!canRun()) return;

		var window = create();
		var other = create();
		if (window == null || other == null)
		{
			Assert.pass();
			return;
		}

		var inWindow = new WebView(window);
		var closed = 0;
		inWindow.onClose.add(function() closed++);

		var keepOpen = function() window.onClose.cancel();
		window.onClose.add(keepOpen);
		window.close();
		Assert.equals(0, closed);

		window.onClose.remove(keepOpen);
		window.close();
		pumpFor(0.1);
		Assert.equals(1, closed);
	}

	public function testFocusEntersThePageAtItsFirstOrLastElement():Void
	{
		if (!canRun()) return;

		// Shown in a window, which the focus can go to
		var window = create();
		if (window == null)
		{
			trace("No window can be created here, so the focus was not tested");
			Assert.pass();
			return;
		}

		view.close();
		view = new WebView(window);
		loadAndWait(FOCUS_PAGE);

		view.focus(TOP);
		var top = focused();

		#if !(StageWebView > "1.0.1")
		if (top != '"A"')
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("StageWebView " + haxe.macro.Compiler.getDefine("StageWebView") + " does not enter a page at an element, so the direction was not tested");
			Assert.pass();
			return;
		}
		#end

		Assert.equals('"A"', top, "focus(TOP) did not enter at the first element");

		view.focus(BOTTOM);
		Assert.equals('"last"', focused(), "focus(BOTTOM) did not enter at the last element");

		// Wherever it was
		view.focus();
		Assert.equals('"last"', focused(), "focus() moved the focus within the page");

		// The window is left open, hidden, as closing the last window of the application ends it
	}

	private function focused():String
	{
		// The engine moves the focus on its own thread
		pumpFor(0.3);

		var value:String = null;
		view.evaluateJavaScript("document.activeElement.id || document.activeElement.tagName").onComplete(function(result) value = result);
		pumpUntil(function() return value != null);
		return value;
	}

	private function loadAndWait(html:String):Void
	{
		var loaded = false;
		var listener = function() loaded = true;
		view.onLoad.add(listener);
		view.loadHTML(html);
		Assert.isTrue(pumpUntil(function() return loaded), "onLoad was not dispatched");
		view.onLoad.remove(listener);
	}

	private static function canRun():Bool
	{
		if (WebView.isSupported) return true;

		// utest takes a warning as a failure, so the test passes, saying why
		trace("No web engine here, so views were not tested");
		Assert.pass();
		return false;
	}

	private static function closeFromListener(asked:Array<Int>):Void
	{
		// Made here, so that nothing on the test's stack keeps the view
		var closing = new WebView();

		closing.onNavigate.add(function(_)
		{
			asked[0]++;
			closing.close();
		});

		closing.load("about:blank");
	}

	private static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}

	private static function create():Window
	{
		// As in WindowTest: closing the last window of the application ends it
		return Application.current.createWindow({
			width: 64,
			height: 64,
			hidden: true,
			title: "WebViewTest"
		});
	}

	private static function pump():Void
	{
		// The application's loop does not run yet, so this does what it would
		@:privateAccess lime._internal.backend.native.NativeCFFI.lime_web_view_process_events();
		var update = @:privateAccess lime._internal.backend.native.NativeApplication.__updateWebViews;
		if (update != null) update();
		Sys.sleep(0.005);
	}

	private static function pumpFor(seconds:Float):Void
	{
		var end = Sys.time() + seconds;
		while (Sys.time() < end) pump();
	}

	private static function pumpUntil(condition:Void->Bool, seconds:Float = 20):Bool
	{
		var end = Sys.time() + seconds;

		while (Sys.time() < end)
		{
			pump();
			if (condition()) return true;
		}

		return condition();
	}
	#end
}
