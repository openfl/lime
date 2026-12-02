package ui;

import haxe.Timer;
import lime.app.Application;
import lime.math.Rectangle;
import lime.ui.Window;
#if (js && html5)
import lime.ui.WindowAttributes;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	The keyboard that text input shows on the screen, on Android, iOS and in
	mobile browsers.

	`Window.supportsScreenKeyboard` says whether the platform shows one, as SDL
	says Android and iOS do and desktops don't. While one is shown over a
	window, the window's `screenKeyboardShown` is `true` and its
	`screenKeyboardRect` is the area it covers, in window coordinates. While
	none is, the area is empty. `onScreenKeyboardShow` is dispatched as the
	keyboard is shown and again as its area changes, and `onScreenKeyboardHide`
	as it is hidden, once for each change.

	On native targets the keyboard's events are pushed to the application's
	loop as Lime's Android and UIKit code pushes them, and the loop takes and
	translates them, so the window they name hears them. Pushed without a
	window, as that code does, they go to the window with the keyboard focus.
	On Android and iOS, turning on text input is also expected to show the
	system's own keyboard over the window and turning it off to hide it.

	On HTML5, `navigator.virtualKeyboard` reports the keyboard where the page
	has opted in with `overlaysContent = true`, which Lime leaves to the
	application: the browser then dispatches `geometrychange` with the
	keyboard's area and leaves the visual viewport as it is. Otherwise, as in
	Chrome on Android by default, or where the browser has no such API, the
	keyboard cuts the visual viewport short while text input is on, which
	reports it. Both are mocked, as the browser behaves in each mode.
**/
class ScreenKeyboardTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	private static inline var SHOW = 15;
	private static inline var HIDE = 16;

	// Lime's own events have numbers SDL gives out as the application starts, so the test hook takes them as
	// SDL_USEREVENT and the name of the event
	private static inline var SDL_USEREVENT = 0x8000;

	// SDL numbers windows from 1 as they are created
	private static inline var NO_WINDOW = 0x3FFFFF;

	private var window:Window;
	private var other:Window;
	private var reported:Bool = false;
	private var removals:Array<Void->Void> = [];

	/**
		Making the windows can take seconds the first time, which would count against an asynchronous test's time.
		On Android and iOS the first tests of a run start before the application has made its only window.
	**/
	@:timeout(10000)
	public function setup(async:Async):Void
	{
		#if mobile
		var wait:Void->Void = null;
		wait = function()
		{
			if (Application.current.window != null) async.done();
			else Timer.delay(wait, 50);
		};
		wait();
		#else
		if (window == null && Application.current != null)
		{
			// The application listens to the first window it is given
			if (Application.current.window == null) create();

			window = create();
			other = create();
		}
		async.done();
		#end
	}

	public function teardown():Void
	{
		var list = removals;
		removals = [];
		for (remove in list) remove();

		for (opened in [window, other])
		{
			// The keyboard is left hidden for the next test, as the handler hides it
			if (opened != null) dispatch(HIDE, opened.id);
		}
	}

	public function testOnlyMobileTargetsSupportAScreenKeyboard():Void
	{
		#if (android || ios)
		Assert.isTrue(Window.supportsScreenKeyboard, "SDL says this platform shows no screen keyboard");
		#elseif linux
		if (Sys.getEnv("SteamDeck") == "1")
		{
			// SDL takes the Steam Deck's on-screen keyboard for one
			trace("This is a Steam Deck, whose keyboard SDL reports, so the desktop's was not tested");
			Assert.pass();
			return;
		}
		Assert.isFalse(Window.supportsScreenKeyboard, "SDL says this desktop shows a screen keyboard");
		#else
		Assert.isFalse(Window.supportsScreenKeyboard, "SDL says this desktop shows a screen keyboard");
		#end
	}

	#if !mobile
	public function testAWindowOpensWithNoScreenKeyboard():Void
	{
		var window = open();
		if (window == null) return;

		Assert.isFalse(window.screenKeyboardShown, "a new window says a screen keyboard is shown over it");
		Assert.equals("0,0,0,0", area(window.screenKeyboardRect));
	}
	#end

	@:timeout(5000)
	public function testTheKeyboardsEventsGiveTheAreaItCoversAsTheyAreDispatched(async:Async):Void
	{
		var window = open();
		if (window == null)
		{
			async.done();
			return;
		}

		var heard = [];
		listen(window, "", heard);

		var pushed = push(window.id, true, 0, 412, 360, 228) && push(window.id, false, 0, 0, 0, 0);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the screen keyboard's events could not be pushed");
			Assert.equals("show true 0,412,360,228|hide false 0,0,0,0", heard.join("|"));
			async.done();
		}, 300);
	}

	@:timeout(5000)
	public function testTheKeyboardsAreaIsKeptUntilItIsHidden(async:Async):Void
	{
		var window = open();
		if (window == null)
		{
			async.done();
			return;
		}

		var pushed = push(window.id, true, -4, 300, 800, 250);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the screen keyboard's event could not be pushed");
			Assert.isTrue(window.screenKeyboardShown, "the window says no keyboard is shown over it");
			Assert.equals("-4,300,800,250", area(window.screenKeyboardRect));
			async.done();
		}, 300);
	}

	@:timeout(5000)
	public function testTheKeyboardReachesOnlyTheWindowItNames(async:Async):Void
	{
		var window = open();
		if (window == null || other == null)
		{
			if (window != null) skip("Only one window can be opened here, so the keyboard was not sent to another");
			async.done();
			return;
		}

		var heard = [];
		listen(window, "window ", heard);
		listen(other, "other ", heard);

		var pushed = push(other.id, true, 0, 40, 64, 24) && push(NO_WINDOW, true, 0, 40, 64, 24);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the screen keyboard's events could not be pushed");
			Assert.equals("other show true 0,40,64,24", heard.join("|"));
			Assert.isFalse(window.screenKeyboardShown, "a keyboard sent to another window is shown over this one");
			async.done();
		}, 300);
	}

	#if (android || ios)
	@:timeout(5000)
	public function testAKeyboardSentToNoWindowGoesToTheWindowWithTheKeyboardFocus(async:Async):Void
	{
		var window = open();
		if (window == null)
		{
			async.done();
			return;
		}

		var heard = [];
		listen(window, "", heard);

		// As Lime's Android and UIKit code sends it, which can't tell SDL's windows apart
		var pushed = push(0, true, 0, 900, 1080, 700) && push(0, false, 0, 0, 0, 0);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the screen keyboard's events could not be pushed");
			Assert.equals("show true 0,900,1080,700|hide false 0,0,0,0", heard.join("|"));
			async.done();
		}, 300);
	}

	@:timeout(30000)
	public function testTextInputShowsAndHidesTheSystemsKeyboard(async:Async):Void
	{
		var window = Application.current.window;
		var shown:Rectangle = null;
		var hides = 0;
		var onShow = function() if (shown == null) shown = window.screenKeyboardRect;
		var onHide = function() hides++;
		window.onScreenKeyboardShow.add(onShow);
		window.onScreenKeyboardHide.add(onHide);
		removals.push(function()
		{
			window.onScreenKeyboardShow.remove(onShow);
			window.onScreenKeyboardHide.remove(onHide);
			window.textInputEnabled = false;
		});

		window.textInputEnabled = true;

		whenTrue(function() return shown != null, 10, function()
		{
			window.textInputEnabled = false;

			whenTrue(function() return hides > 0, 10, function()
			{
				if (shown == null)
				{
					// mobile_run.py has Android show the keyboard with a hardware keyboard attached, as the
					// emulator has
					Assert.fail("no onScreenKeyboardShow came within 10 s of turning on text input, and the window says "
						+ (window.screenKeyboardShown ? "one is shown" : "none is shown"));
				}
				else
				{
					// The keyboard rises from the bottom of the screen, over the bottom of the window
					var seen = "the keyboard covered " + area(shown) + " of a window " + window.width + "x" + window.height;
					Assert.isTrue(shown.width > 0 && shown.height > 0, seen);
					Assert.isTrue(shown.y < window.height, seen);
					Assert.isTrue(shown.y + shown.height >= window.height - 1, seen);
				}

				Assert.equals(1, hides, "onScreenKeyboardHide came " + hides + " times within 10 s of turning off text input");
				Assert.isFalse(window.screenKeyboardShown, "the window says the keyboard is still shown");
				async.done();
			});
		});
	}
	#end

	public function testAnUnchangedAreaIsNotDispatchedAgain():Void
	{
		var window = open();
		if (window == null) return;

		var heard = [];
		listen(window, "", heard);

		dispatch(SHOW, window.id, 0, 500, 400, 300);
		dispatch(SHOW, window.id, 0, 500, 400, 300);
		dispatch(SHOW, window.id, 0, 450, 400, 350);
		dispatch(HIDE, window.id);
		dispatch(HIDE, window.id);

		Assert.equals("show true 0,500,400,300|show true 0,450,400,350|hide false 0,0,0,0", heard.join("|"));
	}

	public function testChangingTheAreaReadLeavesTheWindows():Void
	{
		var window = open();
		if (window == null) return;

		dispatch(SHOW, window.id, 0, 500, 400, 300);

		var rect = window.screenKeyboardRect;
		rect.setTo(1, 2, 3, 4);

		Assert.equals("0,500,400,300", area(window.screenKeyboardRect));
	}

	public function testAKeyboardForNoOpenWindowIsIgnored():Void
	{
		var window = open();
		if (window == null) return;

		var heard = [];
		listen(window, "", heard);

		for (windowID in [0, NO_WINDOW])
		{
			dispatch(SHOW, windowID, 0, 500, 400, 300);
			dispatch(HIDE, windowID);
		}

		Assert.equals("", heard.join("|"));
		Assert.isFalse(window.screenKeyboardShown, "a keyboard for no open window is shown over this one");
	}

	private function open():Window
	{
		#if mobile
		// The application's only window
		window = Application.current.window;
		return window;
		#else
		if (window == null)
		{
			// Without a display, no window can be created.
			// utest takes a warning as a failure, so the test passes, saying why
			if (!reported) trace("No window can be created here, so the screen keyboard was not tested");
			reported = true;
			Assert.pass();
			return null;
		}

		return window;
		#end
	}

	private static function create():Window
	{
		// The windows are left open, hidden, as closing the last window of the
		// application ends it
		return Application.current.createWindow({
			width: 64,
			height: 64,
			hidden: true,
			title: "ScreenKeyboardTest"
		});
	}

	private function listen(window:Window, name:String, heard:Array<String>):Void
	{
		var show = function() heard.push(name + "show " + window.screenKeyboardShown + " " + area(window.screenKeyboardRect));
		var hide = function() heard.push(name + "hide " + window.screenKeyboardShown + " " + area(window.screenKeyboardRect));
		window.onScreenKeyboardShow.add(show);
		window.onScreenKeyboardHide.add(hide);
		removals.push(function()
		{
			window.onScreenKeyboardShow.remove(show);
			window.onScreenKeyboardHide.remove(hide);
		});
	}

	/**
		Pushes the screen keyboard's event, for the application's loop to take, as Lime's Android and UIKit code
		does, for the window with the ID given, or with 0, the window with the keyboard focus
	**/
	private static function push(windowID:Int, shown:Bool, x:Int, y:Int, width:Int, height:Int):Bool
	{
		// Neko types the hook by its first call, so x, y and z are given as the Floats they are
		var left:Float = x, top:Float = y, wide:Float = width;
		return @:privateAccess lime._internal.backend.native.NativeCFFI.lime_application_test_push_event(SDL_USEREVENT, windowID, shown ? 1 : 0,
			height, left, top, wide, "screenKeyboard");
	}

	private static function dispatch(type:Int, windowID:Int, x:Int = 0, y:Int = 0, width:Int = 0, height:Int = 0):Void
	{
		// The event as native code fills it in, then the handler it calls
		var backend = @:privateAccess Application.current.__backend;
		var info = @:privateAccess backend.windowEventInfo;
		info.type = cast type;
		info.windowID = windowID;
		info.x = x;
		info.y = y;
		info.width = width;
		info.height = height;
		@:privateAccess backend.handleWindowEvent();
	}

	private function skip(why:String):Void
	{
		trace(why);
		Assert.pass();
	}
	#end

	#if (js && html5)
	private var cleanups:Array<Void->Void> = [];

	/** The first tests of a run start before the application has made its window **/
	public function setup(async:Async):Void
	{
		var wait:Void->Void = null;
		wait = function()
		{
			if (Application.current != null && Application.current.window != null) async.done();
			else Timer.delay(wait, 50);
		};
		wait();
	}

	public function teardown():Void
	{
		var list = cleanups;
		cleanups = [];
		list.reverse();
		for (cleanup in list) cleanup();
	}

	public function testOnlyACoarsePointerSupportsAScreenKeyboard():Void
	{
		mockMatchMedia(false);
		var desktop = Window.supportsScreenKeyboard;
		mockMatchMedia(true);
		var touch = Window.supportsScreenKeyboard;

		Assert.isFalse(desktop, "a page whose pointer is fine is said to have a screen keyboard");
		Assert.isTrue(touch, "a page whose pointer is coarse is said to have no screen keyboard");
	}

	public function testTheVirtualKeyboardsGeometryGivesTheAreaItCovers():Void
	{
		// As an application that opts in, before its window is made
		var keyboard = mockVirtualKeyboard(true, true);
		var window = open(20, 30, 200, 300);
		if (window == null) return;

		var heard = [];
		listen(window, heard);

		// Client coordinates, from the window's element at 20, 30
		geometry(keyboard, 0, 250, 400, 120);
		geometry(keyboard, 0, 250, 400, 120);
		geometry(keyboard, 0, 230, 400, 140);
		geometry(keyboard, 0, 0, 0, 0);

		Assert.equals("show true -20,220,400,120|show true -20,200,400,140|hide false 0,0,0,0", heard.join("|"));
	}

	public function testTheVisualViewportCutShortWhileTextInputIsOnGivesTheArea():Void
	{
		mockVirtualKeyboard(false);
		var viewport = mockVisualViewport();
		var window = open(20, 30, 200, 300);
		if (window == null) return;

		var heard = [];
		listen(window, heard);

		var width = js.Browser.window.innerWidth;
		var height = js.Browser.window.innerHeight;

		// Cut short with text input off, as by a pinch or a bar of the browser's, it is no keyboard
		resize(viewport, height - 200);
		resize(viewport, height);
		var withoutTextInput = heard.join("|");

		// Nor with text input on, where the page is zoomed in
		window.textInputEnabled = true;
		viewport.scale = 2;
		resize(viewport, height - 200);
		viewport.scale = 1;
		resize(viewport, height);
		var zoomed = heard.join("|");

		resize(viewport, height - 200);
		resize(viewport, height);
		window.textInputEnabled = false;

		Assert.equals("", withoutTextInput);
		Assert.equals("", zoomed, "a zoomed viewport cut short was taken for the keyboard");
		Assert.equals("show true -20," + (height - 200 - 30) + "," + width + ",200|hide false 0,0,0,0", heard.join("|"));
	}

	/**
		Chrome on Android has `navigator.virtualKeyboard`, with `overlaysContent` `false` unless the page sets it, and
		then dispatches no `geometrychange`: the keyboard cuts the visual viewport short, which reports it
	**/
	public function testAVirtualKeyboardThatDoesNotOverlayThePageIsReadFromTheVisualViewport():Void
	{
		mockVirtualKeyboard();
		var viewport = mockVisualViewport();
		var window = open(20, 30, 200, 300);
		if (window == null) return;

		var heard = [];
		listen(window, heard);

		var width = js.Browser.window.innerWidth;
		var height = js.Browser.window.innerHeight;

		window.textInputEnabled = true;
		resize(viewport, height - 200);
		resize(viewport, height);
		window.textInputEnabled = false;

		Assert.equals("show true -20," + (height - 200 - 30) + "," + width + ",200|hide false 0,0,0,0", heard.join("|"));
	}

	/** A page that has the keyboard overlay it hears it only from `geometrychange`, as its visual viewport keeps its size **/
	public function testAVirtualKeyboardThatOverlaysThePageIsNotReadFromTheVisualViewport():Void
	{
		mockVirtualKeyboard(true, true);
		var viewport = mockVisualViewport();
		var window = open(20, 30, 200, 300);
		if (window == null) return;

		var heard = [];
		listen(window, heard);

		var height = js.Browser.window.innerHeight;
		window.textInputEnabled = true;
		resize(viewport, height - 200);
		resize(viewport, height);
		window.textInputEnabled = false;

		Assert.equals("", heard.join("|"));
	}

	/**
		A browser that reports the keyboard through `geometrychange` without the page setting `overlaysContent`, which
		the specification doesn't have one do, and also cuts the visual viewport short for it: once the keyboard has been
		reported, the viewport isn't read, so the same keyboard isn't heard again with another area
	**/
	public function testOnceTheVirtualKeyboardReportsTheVisualViewportIsNotRead():Void
	{
		var keyboard = mockVirtualKeyboard();
		var viewport = mockVisualViewport();
		var window = open(20, 30, 200, 300);
		if (window == null) return;

		var heard = [];
		listen(window, heard);

		var height = js.Browser.window.innerHeight;
		window.textInputEnabled = true;
		geometry(keyboard, 0, 250, 400, 120);
		resize(viewport, height - 100);
		geometry(keyboard, 0, 0, 0, 0);
		resize(viewport, height);
		window.textInputEnabled = false;

		Assert.equals("show true -20,220,400,120|hide false 0,0,0,0", heard.join("|"));
	}

	/** In the browser itself, with nothing standing in for it, a desktop's text input shows no keyboard **/
	@:timeout(5000)
	public function testADesktopBrowsersTextInputShowsNoScreenKeyboard(async:Async):Void
	{
		if (Window.supportsScreenKeyboard)
		{
			trace("This browser's pointer is coarse, as a phone's is, so a desktop's was not tested");
			Assert.pass();
			async.done();
			return;
		}

		var window = open(20, 30, 200, 300);
		if (window == null)
		{
			async.done();
			return;
		}

		var heard = [];
		listen(window, heard);
		window.textInputEnabled = true;

		Timer.delay(function()
		{
			var shown = window.screenKeyboardShown;
			window.textInputEnabled = false;

			Timer.delay(function()
			{
				Assert.isFalse(shown, "the window said a screen keyboard was shown while text input was on");
				Assert.equals("", heard.join("|"));
				async.done();
			}, 300);
		}, 300);
	}

	/** A window in an element of its own, at `left`, `top` in the page **/
	private function open(left:Int, top:Int, width:Int, height:Int):Window
	{
		var element = js.Browser.document.createDivElement();
		element.style.position = "fixed";
		element.style.left = left + "px";
		element.style.top = top + "px";
		element.style.width = width + "px";
		element.style.height = height + "px";
		js.Browser.document.body.appendChild(element);

		var attributes:WindowAttributes = {element: element, context: {type: CANVAS}};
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

	private function listen(window:Window, heard:Array<String>):Void
	{
		window.onScreenKeyboardShow.add(function() heard.push("show " + window.screenKeyboardShown + " " + area(window.screenKeyboardRect)));
		window.onScreenKeyboardHide.add(function() heard.push("hide " + window.screenKeyboardShown + " " + area(window.screenKeyboardRect)));
	}

	/**
		`navigator.virtualKeyboard` until the test ends, or none where `present` is `false`. As the W3C VirtualKeyboard
		API (https://w3c.github.io/virtual-keyboard/) and MDN's guide to it have it, the browser gives the keyboard's
		area and `geometrychange` only to a page that sets `overlaysContent` to `true`, and then leaves the visual
		viewport as it is; with it `false`, the default, it cuts the visual viewport short instead. Tests that dispatch
		`geometrychange` set `overlays`, and none resizes the visual viewport for the keyboard where it is set, except
		the one of Lime's defence against a browser outside the specification, which does both without it.
	**/
	private function mockVirtualKeyboard(present:Bool = true, overlays:Bool = false):Dynamic
	{
		var keyboard:Dynamic = null;
		if (present)
		{
			keyboard = js.Syntax.code("new EventTarget()");
			keyboard.overlaysContent = overlays;
			keyboard.boundingRect = js.Syntax.code("new DOMRect(0, 0, 0, 0)");
		}
		replace(js.Browser.navigator, "virtualKeyboard", keyboard);
		return keyboard;
	}

	/** `window.visualViewport` until the test ends, at the size of the layout viewport and a scale of 1 **/
	private function mockVisualViewport():Dynamic
	{
		var viewport:Dynamic = js.Syntax.code("new EventTarget()");
		viewport.offsetLeft = 0;
		viewport.offsetTop = 0;
		viewport.pageLeft = 0;
		viewport.pageTop = 0;
		viewport.width = js.Browser.window.innerWidth;
		viewport.height = js.Browser.window.innerHeight;
		viewport.scale = 1;
		replace(js.Browser.window, "visualViewport", viewport);
		return viewport;
	}

	/** `window.matchMedia` until the test ends, where only `(pointer: coarse)` matches, if `coarse` is set **/
	private function mockMatchMedia(coarse:Bool):Void
	{
		var matchMedia = function(query:String):Dynamic
		{
			return {matches: coarse && query == "(pointer: coarse)", media: query};
		};
		replace(js.Browser.window, "matchMedia", matchMedia);
	}

	private function replace(object:Dynamic, name:String, value:Dynamic):Void
	{
		var saved:Dynamic = js.Syntax.code("Object.getOwnPropertyDescriptor({0}, {1})", object, name);
		js.Syntax.code("Object.defineProperty({0}, {1}, { value: {2}, configurable: true, writable: true })", object, name, value);
		cleanups.push(function()
		{
			if (saved != null) js.Syntax.code("Object.defineProperty({0}, {1}, {2})", object, name, saved);
			else js.Syntax.code("delete {0}[{1}]", object, name);
		});
	}

	/** What the browser does as the keyboard moves: the new rectangle, then `geometrychange` **/
	private static function geometry(keyboard:Dynamic, x:Int, y:Int, width:Int, height:Int):Void
	{
		keyboard.boundingRect = js.Syntax.code("new DOMRect({0}, {1}, {2}, {3})", x, y, width, height);
		keyboard.dispatchEvent(new js.html.Event("geometrychange"));
	}

	/** What the browser does as the keyboard cuts the visual viewport short **/
	private static function resize(viewport:Dynamic, height:Float):Void
	{
		viewport.height = height;
		viewport.dispatchEvent(new js.html.Event("resize"));
	}
	#end

	private static function area(rect:Rectangle):String
	{
		return rect == null ? "null" : [rect.x, rect.y, rect.width, rect.height].join(",");
	}

	private static function whenTrue(condition:Void->Bool, seconds:Float, then:Void->Void):Void
	{
		var end = haxe.Timer.stamp() + seconds;
		var check:Void->Void = null;
		check = function()
		{
			if (condition() || haxe.Timer.stamp() > end) then();
			else Timer.delay(check, 50);
		};
		check();
	}
}
