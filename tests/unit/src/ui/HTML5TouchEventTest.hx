package ui;

#if (js && html5)
import lime.app.Application;
import lime.ui.Touch;
import lime.ui.Window;
import lime.ui.WindowAttributes;
#end
import utest.Assert;
import utest.Test;

/**
	A touch on an HTML5 window whose element a CSS transform scales (#1437).

	A touch's position is a fraction of the window, and the first touch also comes as a mouse
	event, whose position is in the window's own units, as a mouse's is. Neither may depend on
	how a transform shows the element on the page, for a window that fills its element or one
	of a size of its own.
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

	/** Dispatches a touch of `type` at a point on the page, as a browser does **/
	private static function touch(target:js.html.Element, type:String, clientX:Float, clientY:Float):Void
	{
		var point:Dynamic = js.Syntax.code("new Touch({ identifier: 1, target: {0}, clientX: {1}, clientY: {2} })", target, clientX, clientY);
		var list = type == "touchend" ? [] : [point];
		var event:js.html.Event = js.Syntax.code("new TouchEvent({0}, { touches: {1}, targetTouches: {1}, changedTouches: [{2}], bubbles: true, cancelable: true })",
			type, list, point);
		target.dispatchEvent(event);
	}

	/** A window in a 200 by 100 element that a transform shows at half its size **/
	private function open(fixed:Bool):Window
	{
		var element = js.Browser.document.createDivElement();
		element.style.width = "200px";
		element.style.height = "100px";
		element.style.transform = "scale(0.5)";
		element.style.transformOrigin = "0 0";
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
