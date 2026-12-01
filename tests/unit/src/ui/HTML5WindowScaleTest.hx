package ui;

#if (js && html5)
import lime.app.Application;
import lime.ui.Window;
import lime.ui.WindowAttributes;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	An HTML5 window's scale and its canvas, on a page whose `devicePixelRatio` is not 1.

	The 8.4.0 changelog: `HTML5Window` no longer crashes when the display scale differs at startup,
	a window without `allowHighDPI` keeps a scale of 1, and `Window.scale` follows changes to the
	display scale, which `onDisplayScaleChange` reports. A high-DPI window's canvas has
	`scale` pixels for each point of its size, as the window makes it.

	The page's ratio is set for each test, and the change the browser reports through
	`matchMedia` is dispatched on the media query the window listens to, as the browser would
	once the ratio changed.
**/
class HTML5WindowScaleTest extends Test
{
	public function new()
	{
		super();
	}

	#if (js && html5)
	private var cleanups:Array<Void->Void> = [];

	/** The first tests of a run start before the application has made its window **/
	public function setup(async:Async):Void
	{
		var wait:Void->Void = null;
		wait = function()
		{
			if (Application.current != null && Application.current.window != null) async.done();
			else haxe.Timer.delay(wait, 50);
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

	public function testAWindowWithoutHighDPIOpensWithAScaleOf1OnAScaledDisplay():Void
	{
		setRatio(2);
		var window = open({width: 100, height: 50, allowHighDPI: false});
		if (window == null) return;

		Assert.equals(1.0, window.scale);
		Assert.equals(100, canvasOf(window).width);
		Assert.equals(50, canvasOf(window).height);
	}

	public function testAHighDPIWindowOpensAtTheDisplaysScale():Void
	{
		setRatio(2);
		var window = open({width: 100, height: 50, allowHighDPI: true});
		if (window == null) return;

		Assert.equals(2.0, window.scale);
		Assert.equals(200, canvasOf(window).width);
		Assert.equals(100, canvasOf(window).height);
		Assert.equals("100px", canvasOf(window).style.width);
	}

	public function testAResizableHighDPIWindowFollowsAChangeOfScale():Void
	{
		setRatio(1);
		var window = open({allowHighDPI: true, resizable: true}, 100, 50);
		if (window == null) return;

		var heard = 0;
		window.onDisplayScaleChange.add(function() heard++);

		setRatio(2);
		changeScale(window);

		Assert.equals(1, heard, "onDisplayScaleChange was dispatched " + heard + " times");
		Assert.equals(2.0, window.scale);
		Assert.equals(200, canvasOf(window).width);
		Assert.equals(100, canvasOf(window).height);
	}

	/**
		A window of a fixed size has as many points after the change, and its canvas as many pixels
		as the new scale gives them, as it had when it opened
	**/
	public function testAHighDPIWindowOfAFixedSizeFollowsAChangeOfScale():Void
	{
		setRatio(1);
		var window = open({width: 100, height: 50, allowHighDPI: true});
		if (window == null) return;

		var heard = 0;
		window.onDisplayScaleChange.add(function() heard++);

		setRatio(2);
		changeScale(window);

		Assert.equals(1, heard, "onDisplayScaleChange was dispatched " + heard + " times");
		Assert.equals(2.0, window.scale);
		Assert.equals(100, window.width);
		Assert.equals(200, canvasOf(window).width, "the canvas is " + canvasOf(window).width + " pixels wide for 100 points at a scale of 2");
		Assert.equals(100, canvasOf(window).height);
	}

	/**
		The same for a window of a fixed size that may be resized, which a project's
		`<window width="..." height="..." />` makes by default: it is fitted into its element, and its
		canvas still has `scale` pixels for each point of its own size
	**/
	public function testAResizableHighDPIWindowOfAFixedSizeFollowsAChangeOfScale():Void
	{
		setRatio(1);
		var window = open({width: 100, height: 50, allowHighDPI: true, resizable: true}, 100, 50);
		if (window == null) return;

		Assert.equals(100, canvasOf(window).width);

		setRatio(2);
		changeScale(window);

		Assert.equals(2.0, window.scale);
		Assert.equals(100, window.width);
		Assert.equals(200, canvasOf(window).width, "the canvas is " + canvasOf(window).width + " pixels wide for 100 points at a scale of 2");
		Assert.equals(100, canvasOf(window).height);
	}

	/** A window that was closed has no canvas to resize, and hears nothing more **/
	public function testAClosedWindowHearsNoChangeOfScale():Void
	{
		setRatio(1);
		var window = open({allowHighDPI: true, resizable: true}, 100, 50);
		if (window == null) return;

		var query:Dynamic = @:privateAccess window.__backend.devicePixelRatioMediaQuery;
		var heard = 0;
		window.onDisplayScaleChange.add(function() heard++);
		window.close();

		var errors:Array<String> = [];
		var listener = function(event:Dynamic)
		{
			errors.push(Std.string(event.message));
			event.preventDefault();
		};
		js.Browser.window.addEventListener("error", listener);

		setRatio(2);
		if (query != null) query.dispatchEvent(new js.html.Event("change"));

		js.Browser.window.removeEventListener("error", listener);

		Assert.equals(0, errors.length, "the change of scale threw: " + errors.join("; "));
		Assert.equals(0, heard, "onDisplayScaleChange was dispatched for a closed window");
	}

	// A window in an element hears the element's size from a ResizeObserver, which browsers call after the
	// frame's animation callbacks, just before paint, and setting the canvas's size there cleared the frame
	// Lime had drawn, so the page was painted blank (#2556). Whatever the window's own observer does, the
	// canvas still holds a frame when the page is painted, and the new size comes in
	// Each of its two waits gives up after 5 s, and the test is to fail with what it found rather than time out
	@:timeout(15000)
	public function testAnElementOnlyResizeLeavesAFrameOnTheCanvas(async:Async):Void
	{
		// Where automation runs the page, as on CI, a window opened this late in the run got no frames, until #2743 is
		// fixed. It runs in a browser opened by hand
		if (js.Syntax.code("navigator.webdriver === true"))
		{
			trace("Skipped where automation runs the page, as a window there got no frames (#2743)");
			Assert.pass();
			async.done();
			return;
		}

		setRatio(1);
		var window = open({context: {type: CANVAS}}, 64, 48);
		if (window == null)
		{
			async.done();
			return;
		}

		var canvas = canvasOf(window);
		var element = window.element;
		var frames = 0;
		window.onRender.add(function(context)
		{
			var context2D = context.canvas2D;
			context2D.fillStyle = "#ff0000";
			context2D.fillRect(0, 0, canvas.width, canvas.height);
			frames++;
		});

		// Called after the window's own, which was made first, and once at the start for the size it observes
		var observations = 0;
		var alphas = [];
		var observer:Dynamic = js.Syntax.code("new ResizeObserver({0})", function(_, _)
		{
			if (++observations == 1) return;
			alphas.push(canvas.getContext2d().getImageData(canvas.width >> 1, canvas.height >> 1, 1, 1).data[3]);
		});
		cleanups.push(function() observer.disconnect());

		whenTrue(function() return frames >= 2, function()
		{
			observer.observe(element);

			haxe.Timer.delay(function()
			{
				element.style.width = "96px";
				element.style.height = "72px";
				var framesAtResize = frames;

				whenTrue(function() return alphas.length > 0 && frames >= framesAtResize + 2, function()
				{
					// What the browser gave, where a headless one on CI seemed to give no frames
					var seen = " (" + frames + " frames, " + (frames - framesAtResize) + " since the resize, " + alphas.length + " observations, the page "
						+ js.Browser.document.visibilityState + ")";
					Assert.equals(255, alphas[0], "the canvas's alpha where the page was painted after the element's size changed" + seen);
					Assert.equals("96x72", canvas.width + "x" + canvas.height, "the canvas's size two frames after the element's changed" + seen);
					async.done();
				});
			}, 100);
		});
	}

	// Helpers

	private static function whenTrue(condition:Void->Bool, then:Void->Void):Void
	{
		var end = haxe.Timer.stamp() + 5;
		var check:Void->Void = null;
		check = function()
		{
			if (condition() || haxe.Timer.stamp() > end) then();
			else haxe.Timer.delay(check, 10);
		};
		check();
	}

	/** Gives the page a `devicePixelRatio` of `value` until the test ends **/
	private function setRatio(value:Float):Void
	{
		var saved:Dynamic = js.Syntax.code("Object.getOwnPropertyDescriptor(window, 'devicePixelRatio')");
		js.Syntax.code("Object.defineProperty(window, 'devicePixelRatio', { value: {0}, configurable: true, writable: true })", value);
		cleanups.push(function()
		{
			if (saved != null) js.Syntax.code("Object.defineProperty(window, 'devicePixelRatio', {0})", saved);
			else js.Syntax.code("delete window.devicePixelRatio");
		});
	}

	/** What the browser does once the ratio changes: the window's media query no longer matches **/
	private static function changeScale(window:Window):Void
	{
		var query:Dynamic = @:privateAccess window.__backend.devicePixelRatioMediaQuery;
		if (query == null)
		{
			Assert.fail("the window does not watch the display's scale");
			return;
		}
		query.dispatchEvent(new js.html.Event("change"));
	}

	/** A window in an element of its own, `width` by `height` where it fills it **/
	private function open(attributes:WindowAttributes, width:Int = 0, height:Int = 0):Window
	{
		var element = js.Browser.document.createDivElement();
		if (width > 0)
		{
			element.style.width = width + "px";
			element.style.height = height + "px";
		}
		js.Browser.document.body.appendChild(element);
		attributes.element = element;
		attributes.context = {type: CANVAS};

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

	private static function canvasOf(window:Window):js.html.CanvasElement
	{
		return @:privateAccess window.__backend.canvas;
	}
	#end
}
