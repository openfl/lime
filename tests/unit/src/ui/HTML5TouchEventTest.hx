package ui;

#if (js && html5)
import haxe.Timer;
import lime.app.Application;
import lime.ui.Touch;
import lime.ui.Window;
import lime.ui.WindowAttributes;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Touches on an HTML5 window.

	A touch's position is a fraction of the window, and the first touch also comes as a mouse
	event, whose position is in the window's own units, as a mouse's is. Neither may depend on
	how a transform shows the element on the page, for a window that fills its element or one
	of a size of its own (#1437).

	Lime cancels every touch, to keep the page from scrolling or zooming and the browser from
	sending mouse events of its own for it. An Android System WebView, as in Telegram's in-app
	browser, gives itself the system's focus from a tap only when neither the tap's touchstart nor
	its touchend is cancelled, and without that focus no keyboard comes for text input (#1941). So
	in a WebView, whose user agent has the "; wv)" token, a touch is cancelled only while text input
	is off, once it has been dispatched. The mouse events the browser then sends for the tap say in
	their `sourceCapabilities` that they come from touch, and are not heard a second time, and the
	element that takes the touches has a touch-action of "none", so a touch left to the WebView
	doesn't scroll or zoom the page. Everywhere else every touch is cancelled and every mouse event
	heard, as before.
**/
class HTML5TouchEventTest extends Test
{
	public function new()
	{
		super();
	}

	#if (js && html5)
	private var cleanups:Array<Void->Void> = [];

	public function teardown():Void
	{
		var list = cleanups;
		cleanups = [];
		list.reverse();
		for (cleanup in list) cleanup();
	}

	public function testATouchInAScaledElementIsInTheWindowsOwnUnits():Void
	{
		for (fixed in [false, true])
		{
			var what = fixed ? "a window of a size of its own" : "a window that fills its element";
			var window = open(fixed);
			if (window == null) return;

			var target:js.html.Element = @:privateAccess window.__backend.canvas;
			var rect = target.getBoundingClientRect();
			Assert.floatEquals(100, rect.width, 0.5, "the element is shown at half its size for " + what);

			var mouse:Array<Float> = null;
			var started:Touch = null;
			var onMouseDown = function(x:Float, y:Float, button) mouse = [x, y];
			var onStart = function(touch:Touch) if (touch.device == window.id) started = touch;
			window.onMouseDown.add(onMouseDown);
			Touch.onStart.add(onStart);

			// A quarter of the way across and halfway down, as the page shows it
			var x = rect.left + rect.width / 4;
			var y = rect.top + rect.height / 2;
			touch(target, "touchstart", x, y);
			touch(target, "touchend", x, y);

			window.onMouseDown.remove(onMouseDown);
			Touch.onStart.remove(onStart);

			Assert.notNull(started, "the touch was not heard for " + what);
			if (started != null)
			{
				Assert.floatEquals(0.25, started.x, 0.01, "the touch's x as a fraction of " + what);
				Assert.floatEquals(0.5, started.y, 0.01, "the touch's y as a fraction of " + what);
			}

			Assert.notNull(mouse, "the first touch did not come as a mouse event for " + what);
			if (mouse != null)
			{
				Assert.floatEquals(50, mouse[0], 0.5, "the mouse event's x in the window's units for " + what);
				Assert.floatEquals(50, mouse[1], 0.5, "the mouse event's y in the window's units for " + what);
			}
		}
	}

	/**
		Whether the page is an Android System WebView's is decided from its user agent, by the "; wv)" token
		Android's WebView adds, in `HTML5Window.isAndroidWebView(userAgent)`. Chrome, Samsung Internet and
		Firefox on the same phone are browsers, not WebViews, and nothing changes in them (#1941)
	**/
	public function testAnAndroidWebViewIsToldByItsUserAgent():Void
	{
		var detect = detection();
		if (detect == null) return;

		for (agent in [
			{webView: true, name: "an Android 13 WebView", userAgent: "Mozilla/5.0 (Linux; Android 13; Pixel 7 Build/TQ3A.230805.001; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/120.0.6099.230 Mobile Safari/537.36"},
			{webView: true, name: "an Android 5 WebView", userAgent: "Mozilla/5.0 (Linux; Android 5.1.1; Nexus 5 Build/LMY48B; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/43.0.2357.65 Mobile Safari/537.36"},
			{webView: true, name: "Telegram's in-app browser", userAgent: "Mozilla/5.0 (Linux; Android 14; SM-S918B Build/UP1A.231005.007; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/124.0.6367.82 Mobile Safari/537.36 Telegram-Android/10.12.0 (Samsung SM-S918B; Android 14; SDK 34; HIGH)"},
			{webView: false, name: "Chrome on Android", userAgent: "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.6099.230 Mobile Safari/537.36"},
			{webView: false, name: "Chrome on Android with the reduced user agent", userAgent: "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"},
			{webView: false, name: "Samsung Internet", userAgent: "Mozilla/5.0 (Linux; Android 13; SAMSUNG SM-S911B) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/23.0 Chrome/115.0.0.0 Mobile Safari/537.36"},
			{webView: false, name: "Firefox for Android", userAgent: "Mozilla/5.0 (Android 13; Mobile; rv:121.0) Gecko/121.0 Firefox/121.0"},
			{webView: false, name: "Chrome on Windows", userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"},
			{webView: false, name: "Firefox on Windows", userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:121.0) Gecko/20100101 Firefox/121.0"},
			{webView: false, name: "Safari on iOS", userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.2 Mobile/15E148 Safari/604.1"},
			{webView: false, name: "an iOS app's WKWebView", userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"},
			{webView: false, name: "no user agent", userAgent: null}
		])
		{
			Assert.equals(agent.webView, detect(agent.userAgent), agent.name + (agent.webView ? " was not" : " was") + " taken for an Android WebView");
		}
	}

	/**
		In an Android WebView, a tap whose mouse down turns text input on, as OpenFL's stage does when a
		text field takes focus, leaves its touchstart and touchend to the WebView, which then takes the
		system's focus and shows the keyboard. So does a tap while text input is on, as after the keyboard
		was put away, and a touch that moves, which touch-action keeps from scrolling the page (#1941)
	**/
	public function testInAnAndroidWebViewATapThatTurnsTextInputOnIsLeftToTheWebView(async:Async):Void
	{
		withApplication(async, function()
		{
			var window = openInWebView();
			if (window == null) return;

			var onMouseDown = function(x:Float, y:Float, button) window.textInputEnabled = true;
			window.onMouseDown.add(onMouseDown);
			cleanups.push(function() window.onMouseDown.remove(onMouseDown));

			var cancelled = tap(window);
			Assert.isTrue(window.textInputEnabled, "the mouse down of the tap did not turn text input on");
			Assert.isFalse(cancelled[0], "the touchstart of a tap that turned text input on was cancelled in an Android WebView");
			Assert.isFalse(cancelled[1], "the touchend of a tap that turned text input on was cancelled in an Android WebView");

			var again = tap(window, true);
			Assert.isFalse(again[0], "the touchstart of a tap with text input on was cancelled in an Android WebView");
			Assert.isFalse(again[1], "the touchmove of a tap with text input on was cancelled in an Android WebView");
			Assert.isFalse(again[2], "the touchend of a tap with text input on was cancelled in an Android WebView");
		});
	}

	public function testInAnAndroidWebViewATapWithTextInputOffIsCancelled(async:Async):Void
	{
		withApplication(async, function()
		{
			var window = openInWebView();
			if (window == null) return;

			var cancelled = tap(window, true);
			Assert.isTrue(cancelled[0], "the touchstart of a tap with text input off was left to the browser in an Android WebView");
			Assert.isTrue(cancelled[1], "the touchmove of a tap with text input off was left to the browser in an Android WebView");
			Assert.isTrue(cancelled[2], "the touchend of a tap with text input off was left to the browser in an Android WebView");
		});
	}

	/**
		A browser follows a tap it was left with by a mouse move, a mouse down, a mouse up and a click of its
		own, which the tap has already given the application. Each says in its `sourceCapabilities` that it
		comes from touch, as every mouse event in an Android WebView's Chromium says one way or the other,
		and that is what keeps them from being heard again: not when or where they come, as a browser that
		waits for a double tap sends them some 300 ms later, and a few pixels from the touch (#1941)
	**/
	@:timeout(5000)
	public function testInAnAndroidWebViewTheMouseEventsATapBringsAreNotHeardAgain(async:Async):Void
	{
		withApplication(null, function()
		{
			if (!hasSourceCapabilities(async)) return;

			var window = openInWebView();
			if (window == null)
			{
				async.done();
				return;
			}

			var heard = listen(window, true);
			var point = middleOf(window);
			tap(window);
			var fromTap = heard.copy();

			browserMouse(window, point[0], point[1]);
			Assert.equals(fromTap.join(", "), heard.join(", "), "the mouse events the browser sent at once after a tap were heard");

			Timer.delay(function()
			{
				browserMouse(window, point[0] + 6, point[1]);
				Assert.equals(fromTap.join(", "), heard.join(", "), "the mouse events the browser sent 400 ms after a tap, 6 px from it, were heard");
				async.done();
			}, 400);
		});
	}

	/**
		Every other browser goes on cancelling every touch, with text input on or off, and hearing the mouse
		events that follow, with the touch element's touch-action as it was, so nothing changes there. The
		mode is the one detected here, and CI's Chromium is no Android WebView (#1941)
	**/
	public function testOutsideAnAndroidWebViewEveryTouchIsCancelled(async:Async):Void
	{
		withApplication(async, function()
		{
			var backend:Dynamic = lime._internal.backend.html5.HTML5Window;
			Assert.isFalse(Reflect.field(backend, "androidWebView") == true, "the backend took this browser for an Android WebView");
			var detect = Reflect.field(backend, "isAndroidWebView");
			if (detect != null)
			{
				Assert.isFalse(Reflect.callMethod(backend, detect, [js.Browser.navigator.userAgent]) == true,
					"isAndroidWebView took this browser's user agent for an Android WebView's: " + js.Browser.navigator.userAgent);
			}

			var window = open(false, false);
			if (window == null) return;
			cleanups.push(function() window.textInputEnabled = false);

			Assert.equals("auto", touchAction(window), "the touch element's touch-action outside an Android WebView");

			var off = tap(window, true);
			Assert.isTrue(off[0] && off[1] && off[2], "a tap with text input off was left to the browser outside an Android WebView");

			var heard = listen(window, true);
			var turnedOn = tap(window);
			Assert.isTrue(window.textInputEnabled, "the mouse down of the tap did not turn text input on");
			Assert.isTrue(turnedOn[0] && turnedOn[1], "a tap that turned text input on was left to the browser outside an Android WebView");

			var on = tap(window, true);
			Assert.isTrue(on[0] && on[1] && on[2], "a tap with text input on was left to the browser outside an Android WebView");

			// The mouse events a browser sends for a tap are heard as they always were
			var point = middleOf(window);
			var downs = count(heard, "down");
			var ups = count(heard, "up");
			browserMouse(window, point[0], point[1]);
			Assert.equals(downs + 1, count(heard, "down"), "mouse downs heard for the browser's mouse events after a tap, outside an Android WebView");
			Assert.equals(ups + 1, count(heard, "up"), "mouse ups heard for the browser's mouse events after a tap, outside an Android WebView");
		});
	}

	/**
		What keeps a tap's own mouse events from being heard again lets a real mouse through: one at the tap's
		own place at once, one at another place, and one at the tap's place a while later (#1941)
	**/
	@:timeout(5000)
	public function testInAnAndroidWebViewAMouseAwayFromATapOrLaterIsHeard(async:Async):Void
	{
		withApplication(null, function()
		{
			var window = openInWebView();
			if (window == null)
			{
				async.done();
				return;
			}

			var heard = listen(window, true);
			var point = middleOf(window);
			var rect = touchElementOf(window).getBoundingClientRect();
			tap(window);
			var downs = count(heard, "down");

			if (js.Syntax.code("typeof InputDeviceCapabilities != 'undefined'"))
			{
				// A mouse says so, so it is told from the tap's own events at the same place and time
				mouse(touchElementOf(window), "mousedown", point[0], point[1], false);
				mouse(touchElementOf(window), "mouseup", point[0], point[1], false);
				Assert.equals(++downs, count(heard, "down"), "mouse downs heard for a tap and a mouse at its place at once");
			}

			// Across the window, at once
			mouse(touchElementOf(window), "mousedown", rect.left + 2, rect.top + 2, false);
			mouse(touchElementOf(window), "mouseup", rect.left + 2, rect.top + 2, false);
			Assert.equals(++downs, count(heard, "down"), "mouse downs heard for a tap and a mouse at another place just after it");

			Timer.delay(function()
			{
				mouse(touchElementOf(window), "mousedown", point[0], point[1], false);
				mouse(touchElementOf(window), "mouseup", point[0], point[1], false);
				Assert.equals(++downs, count(heard, "down"), "mouse downs heard for a tap and a mouse at its place 1.5 s later");
				async.done();
			}, 1500);
		});
	}

	/**
		Runs `test` once the application has made its window, as the tests can start before it has, and
		then ends the test where `async` is given
	**/
	private static function withApplication(async:Async, test:Void->Void):Void
	{
		if (Application.current == null || Application.current.window == null)
		{
			Timer.delay(withApplication.bind(async, test), 50);
			return;
		}

		test();
		if (async != null) async.done();
	}

	/**
		Taps the middle of the window, as a browser sends a tap, with a move between where `moves`, and gives
		whether each of its events was cancelled. Lime's template cancels every touchmove that reaches the
		page's window, which an application in a page of its own doesn't have, so the move doesn't bubble
		there: Lime hears it on its element first, and its own choice is what shows
	**/
	private static function tap(window:Window, moves:Bool = false):Array<Bool>
	{
		var point = middleOf(window);
		var target = touchElementOf(window);
		var cancelled = [touch(target, "touchstart", point[0], point[1]).defaultPrevented];
		if (moves) cancelled.push(touch(target, "touchmove", point[0] + 1, point[1], false).defaultPrevented);
		cancelled.push(touch(target, "touchend", point[0] + (moves ? 1 : 0), point[1]).defaultPrevented);
		return cancelled;
	}

	/** The element that takes the window's touches: its canvas, or its div where it draws with the DOM **/
	private static function touchElementOf(window:Window):js.html.Element
	{
		var backend:Dynamic = @:privateAccess window.__backend;
		return backend.canvas != null ? backend.canvas : backend.div;
	}

	private static function touchAction(window:Window):String
	{
		return js.Browser.window.getComputedStyle(touchElementOf(window)).touchAction;
	}

	private static function middleOf(window:Window):Array<Float>
	{
		var rect = touchElementOf(window).getBoundingClientRect();
		return [rect.left + rect.width / 2, rect.top + rect.height / 2];
	}

	/** The mouse events the window dispatches from now on, as "move", "down" and "up", and where `textInput` a down turns text input on **/
	private function listen(window:Window, textInput:Bool):Array<String>
	{
		var heard:Array<String> = [];
		var onMouseMove = function(x:Float, y:Float) heard.push("move");
		var onMouseDown = function(x:Float, y:Float, button)
		{
			heard.push("down");
			if (textInput) window.textInputEnabled = true;
		};
		var onMouseUp = function(x:Float, y:Float, button) heard.push("up");
		window.onMouseMove.add(onMouseMove);
		window.onMouseDown.add(onMouseDown);
		window.onMouseUp.add(onMouseUp);
		cleanups.push(function()
		{
			window.onMouseMove.remove(onMouseMove);
			window.onMouseDown.remove(onMouseDown);
			window.onMouseUp.remove(onMouseUp);
		});
		return heard;
	}

	private static function count(heard:Array<String>, what:String):Int
	{
		return [for (event in heard) if (event == what) event].length;
	}

	/** The mouse events Chromium sends for a tap it was left with, at a point **/
	private static function browserMouse(window:Window, x:Float, y:Float):Void
	{
		for (type in ["mousemove", "mousedown", "mouseup", "click"])
		{
			mouse(touchElementOf(window), type, x, y, true);
		}
	}

	/**
		Whether mouse events here say where they come from, as in every Chromium. Where they don't, the test
		passes, saying why
	**/
	private static function hasSourceCapabilities(async:Async):Bool
	{
		if (js.Syntax.code("typeof InputDeviceCapabilities != 'undefined'")) return true;

		trace("Mouse events don't say whether they come from touch in this browser, so the browser's mouse events after a tap weren't tested");
		Assert.pass();
		async.done();
		return false;
	}

	/**
		Dispatches a mouse event at a point on the page. One the browser sends for a touch says so in its
		`sourceCapabilities`, as Chromium's do, and a real mouse's says it fires no touch events
	**/
	private static function mouse(target:js.html.Element, type:String, clientX:Float, clientY:Float, fromTouch:Bool):Void
	{
		var buttons = type == "mousedown" ? 1 : 0;
		var event:js.html.Event = js.Syntax.code("new MouseEvent({0}, { clientX: {1}, clientY: {2}, button: 0, buttons: {3}, bubbles: true, cancelable: true, view: window, sourceCapabilities: typeof InputDeviceCapabilities != 'undefined' ? new InputDeviceCapabilities({ firesTouchEvents: {4} }) : null })",
			type, clientX, clientY, buttons, fromTouch);
		target.dispatchEvent(event);
	}

	/** `HTML5Window.isAndroidWebView`, or null, failing, where the backend has none **/
	private static function detection():String->Bool
	{
		var backend:Dynamic = lime._internal.backend.html5.HTML5Window;
		var detect = Reflect.field(backend, "isAndroidWebView");
		if (detect == null || !Reflect.isFunction(detect))
		{
			Assert.fail("HTML5Window has no static isAndroidWebView(userAgent:String):Bool to tell an Android WebView's page by its user agent");
			return null;
		}

		return function(userAgent:String):Bool return Reflect.callMethod(backend, detect, [userAgent]) == true;
	}

	/**
		A window in a 200 by 100 element, made with the backend taking the page for an Android WebView's. The
		backend decides that once from the user agent, with `isAndroidWebView`, into the static
		`HTML5Window.androidWebView`, which the test sets for the window it makes and puts back after. The
		mode shows on the window as the touch-action of the element that takes its touches, which is "none"
		so that a touch left to the WebView doesn't scroll or zoom the page. A window without it didn't get
		the mode, and the test stops there, failing
	**/
	private function openInWebView():Window
	{
		var backend:Dynamic = lime._internal.backend.html5.HTML5Window;
		var hadField = Reflect.hasField(backend, "androidWebView");
		var previous = Reflect.field(backend, "androidWebView");
		Reflect.setField(backend, "androidWebView", true);
		cleanups.push(function()
		{
			if (hadField) Reflect.setField(backend, "androidWebView", previous);
			else Reflect.deleteField(backend, "androidWebView");
		});

		var window = open(false, false);
		if (window == null) return null;
		cleanups.push(function() window.textInputEnabled = false);

		if (touchAction(window) != "none")
		{
			Assert.fail("a window made with HTML5Window.androidWebView set to true has a touch-action of \"" + touchAction(window)
				+ "\" where it takes touches, not \"none\": the Android WebView mode didn't reach it");
			return null;
		}

		return window;
	}

	/** Dispatches a touch of `type` at a point on the page, as a browser does, and gives the event **/
	private static function touch(target:js.html.Element, type:String, clientX:Float, clientY:Float, bubbles:Bool = true):js.html.Event
	{
		var point:Dynamic = js.Syntax.code("new Touch({ identifier: 1, target: {0}, clientX: {1}, clientY: {2} })", target, clientX, clientY);
		var list = type == "touchend" ? [] : [point];
		var event:js.html.Event = js.Syntax.code("new TouchEvent({0}, { touches: {1}, targetTouches: {1}, changedTouches: [{2}], bubbles: {3}, cancelable: true })",
			type, list, point, bubbles);
		target.dispatchEvent(event);
		return event;
	}

	/** A window in a 200 by 100 element, which a transform shows at half its size where `scaled` **/
	private function open(fixed:Bool, scaled:Bool = true):Window
	{
		var element = js.Browser.document.createDivElement();
		element.style.width = "200px";
		element.style.height = "100px";
		if (scaled)
		{
			element.style.transform = "scale(0.5)";
			element.style.transformOrigin = "0 0";
		}
		js.Browser.document.body.appendChild(element);

		var attributes:WindowAttributes = {element: element, context: {type: CANVAS}};
		if (fixed)
		{
			attributes.width = 200;
			attributes.height = 100;
		}

		var window:Window = null;
		try
		{
			window = Application.current.createWindow(attributes);
		}
		catch (e:Dynamic)
		{
			Assert.fail("the window could not be made: " + e);
		}

		cleanups.push(function()
		{
			if (window != null && Application.current.windows.indexOf(window) > -1) window.close();
			if (element.parentNode != null) element.parentNode.removeChild(element);
		});

		return window;
	}
	#end
}
