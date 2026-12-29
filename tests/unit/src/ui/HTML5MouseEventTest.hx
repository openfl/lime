package ui;

#if (js && html5)
import js.html.Element;
import lime.app.Application;
import lime.ui.Window;
#end
import utest.Assert;
import utest.Test;

/**
	The mouse coming into and leaving an HTML5 window.

	A browser sends a mouseenter just before the mousemove that brought the mouse in, at the same
	position. That move is dispatched, as it is the only one that says where the mouse is until it
	moves again, and as on native targets it is no distance from where the mouse was before (#2829).
**/
class HTML5MouseEventTest extends Test
{
	public function new()
	{
		super();
	}

	#if (js && html5)
	private var element:Element;
	private var heard:Array<String>;
	private var window:Window;

	public function setup():Void
	{
		element = js.Browser.document.createDivElement();
		element.style.cssText = "position: absolute; left: 0; top: 0; width: 200px; height: 100px";
		js.Browser.document.body.appendChild(element);

		heard = [];
		window = Application.current.createWindow({element: element, context: {type: CANVAS}});
		window.onEnter.add(function() heard.push("enter"));
		window.onLeave.add(function() heard.push("leave"));
		window.onMouseMove.add(function(x, y) heard.push('move $x,$y'));
		window.onMouseMoveRelative.add(function(x, y) heard.push('by $x,$y'));
	}

	public function teardown():Void
	{
		// Lets go of a button that a failed test left held
		mouse(js.Browser.document.body, "mouseup", 0, 0);
		window.close();
		if (element.parentNode != null) element.parentNode.removeChild(element);
	}

	public function testTheMoveThatBringsTheMouseInIsDispatched():Void
	{
		enter(50, 40);
		same(["enter", "move 50,40", "by 0,0"]);

		move(53, 41);
		same(["move 53,41", "by 3,1"]);

		// Chromium sends a mousemove for a mouse that stayed where it was, when the page changes
		move(53, 41);
		same([]);
	}

	public function testComingBackIsNoDistanceFromWhereTheMouseLeft():Void
	{
		enter(50, 40);
		leave(250, 40);
		same(["enter", "move 50,40", "by 0,0", "leave"]);

		enter(10, 90);
		same(["enter", "move 10,90", "by 0,0"]);

		// Where it was when it left
		leave(10, 150);
		enter(10, 90);
		same(["leave", "enter", "move 10,90", "by 0,0"]);
	}

	public function testAHeldButtonIsFollowedOutAndBackIn():Void
	{
		enter(190, 40);
		mouse(canvas(), "mousedown", 190, 40, 1);
		same(["enter", "move 190,40", "by 0,0"]);

		leave(210, 40, 1);
		mouse(js.Browser.document.body, "mousemove", 210, 40, 1);
		same(["leave", "move 210,40", "by 20,0"]);

		enter(195, 45, 1);
		same(["enter", "move 195,45", "by -15,5"]);

		// Let go outside, it isn't followed from there
		leave(220, 45, 1);
		mouse(js.Browser.document.body, "mousemove", 220, 45, 1);
		mouse(js.Browser.document.body, "mouseup", 220, 45);
		mouse(js.Browser.document.body, "mousemove", 230, 45);
		same(["leave", "move 220,45", "by 25,0"]);

		enter(20, 20);
		same(["enter", "move 20,20", "by 0,0"]);
	}

	public function testAnElementOverTheWindowDoesNotHideAMove():Void
	{
		var over = js.Browser.document.createDivElement();
		element.appendChild(over);

		enter(50, 40);
		same(["enter", "move 50,40", "by 0,0"]);

		mouse(canvas(), "mouseleave", 60, 40);
		mouse(over, "mouseenter", 60, 40);
		mouse(over, "mousemove", 60, 40);
		same(["move 60,40", "by 10,0"]);
	}

	private function canvas():Element
	{
		return @:privateAccess window.__backend.canvas;
	}

	private function enter(x:Float, y:Float, buttons:Int = 0):Void
	{
		mouse(element, "mouseenter", x, y, buttons);
		mouse(canvas(), "mouseenter", x, y, buttons);
		move(x, y, buttons);
	}

	private function leave(x:Float, y:Float, buttons:Int = 0):Void
	{
		mouse(canvas(), "mouseleave", x, y, buttons);
		mouse(element, "mouseleave", x, y, buttons);
	}

	private function move(x:Float, y:Float, buttons:Int = 0):Void
	{
		mouse(canvas(), "mousemove", x, y, buttons);
	}

	/** Dispatches a mouse event as a browser does: a mouseenter and a mouseleave don't bubble **/
	private static function mouse(target:Element, type:String, x:Float, y:Float, buttons:Int = 0):Void
	{
		var bubbles = type != "mouseenter" && type != "mouseleave";
		target.dispatchEvent(js.Syntax.code("new MouseEvent({0}, {clientX: {1}, clientY: {2}, buttons: {3}, bubbles: {4}, cancelable: {4}, view: window})",
			type, x, y, buttons, bubbles));
	}

	/** Compares what the window has dispatched since the last call **/
	private function same(expected:Array<String>, ?pos:haxe.PosInfos):Void
	{
		Assert.equals(expected.join("; "), heard.join("; "), null, pos);
		heard.splice(0, heard.length);
	}
	#end
}
