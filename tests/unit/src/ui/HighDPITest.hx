package ui;

#if (lime_cffi && !macro && windows)
import haxe.Timer;
import lime.app.Application;
import lime.ui.Window;
#end
import utest.Assert;
#if (lime_cffi && !macro && windows)
import utest.Async;
#end
import utest.Test;

#if (cpp && windows)
@:cppFileCode("#include <windows.h>")
#end
class HighDPITest extends Test
{
	public function new()
	{
		super();
	}

	#if (cpp && windows)
	public function testWindowsDrawsAtEachDisplaysOwnResolution():Void
	{
		// The tests' window allows high DPI, so the process is aware of each
		// display's scale rather than drawn at 96 DPI and stretched
		var awareness:Int = untyped __cpp__("(int)GetAwarenessFromDpiAwarenessContext (GetThreadDpiAwarenessContext ())");
		Assert.equals(2, awareness, "the process is not aware of each display's DPI (DPI_AWARENESS_PER_MONITOR_AWARE is 2)");
	}
	#end

	#if (lime_cffi && !macro && windows)
	// The scale was the ratio of the drawable's width in pixels to the window's in points, which SDL rounds, so at
	// 125% or 150% it read a little above or below the display's scale by the width, and each resize dispatched
	// onDisplayScaleChange though the window never left its display (#2542). Resized through twenty widths, a
	// window's scale stays the display's, and no change is dispatched
	@:timeout(30000)
	public function testResizingAHighDPIWindowLeavesItsScaleAlone(async:Async):Void
	{
		var window = highDPIWindow("HighDPITest scale");
		if (window == null)
		{
			async.done();
			return;
		}

		var changes = 0;
		var scales = [window.scale];
		window.onDisplayScaleChange.add(function() changes++);

		resizeThrough(window, [for (i in 0...20) 401 + i], function()
		{
			scales.push(window.scale);
		}, function()
		{
			var distinct = [];
			for (scale in scales) if (distinct.indexOf(scale) == -1) distinct.push(scale);

			Assert.equals(1, distinct.length, "resizing the window gave the scales " + distinct.join(", "));
			Assert.equals(0, changes, "onDisplayScaleChange was dispatched " + changes + " times while the window was resized on one display");
			async.done();
		});
	}

	// Lime's window subclass pushes a size change for every WM_SIZE, with the client size from lParam, which is in
	// pixels, while SDL's own events and Window.width and height are in points, so at 150% a resize could report the
	// size in pixels (#2560). Every size dispatched while a window is resized is in points
	@:timeout(30000)
	public function testEverySizeDispatchedWhileResizingIsInPoints(async:Async):Void
	{
		var window = highDPIWindow("HighDPITest live resize");
		if (window == null)
		{
			async.done();
			return;
		}

		var widths = [for (i in 0...10) 300 + i * 10];
		var largest = 0;
		window.onResize.add(function(width, height) if (width > largest) largest = width);

		resizeThrough(window, widths, function() {}, function()
		{
			Assert.isTrue(largest <= widths[widths.length - 1], "while resized to widths up to " + widths[widths.length - 1]
				+ " points at a scale of " + window.scale + ", the window dispatched a width of " + largest);
			async.done();
		});
	}

	/** A hidden window that allows high DPI, or null, saying why, where the display's scale is 1 **/
	private static function highDPIWindow(title:String):Window
	{
		var window = Application.current.createWindow({width: 400, height: 300, hidden: true, title: title, allowHighDPI: true});
		if (window == null)
		{
			trace("No window can be made here, so high DPI windows were not tested");
			Assert.pass();
			return null;
		}

		if (window.scale == 1)
		{
			// Left open, hidden, as closing the last window ends the application
			trace("This display's scale is 1, so a high DPI window's sizes and scale were not tested");
			Assert.pass();
			return null;
		}

		return window;
	}

	/** Resizes the window to each width in turn, a few frames apart, calling `each` after each and `done` at the end **/
	private static function resizeThrough(window:Window, widths:Array<Int>, each:Void->Void, done:Void->Void):Void
	{
		var index = 0;
		var step:Void->Void = null;
		step = function()
		{
			if (index > 0) each();
			if (index >= widths.length)
			{
				done();
				return;
			}

			window.resize(widths[index++], 300);
			Timer.delay(step, 100);
		};
		step();
	}
	#end
}
