package ui;

import haxe.Int64;
import lime.app.Application;
import lime.ui.Window;
import lime.ui.WindowHandleType;
import utest.Assert;
import utest.Test;

/**
	SDL asks an X11 compositor to bypass each window it makes, through the
	window's `_NET_WM_BYPASS_COMPOSITOR` property, which KWin takes as a request
	to stop compositing the whole desktop while the window is open. A transparent
	window never asks, as it needs the compositor, and with the
	`lime-keep-compositor` define no window asks. Without it, every other window
	asks, as it always has.

	The property is read with `xprop`, so the tests pass, saying why, where there
	is no X11 window to read or no `xprop` to read it with. CI runs them with the
	define too.
**/
class WindowCompositorTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && linux && !rpi)
	private static inline var NOT_SET = "not set";

	// What an opaque window asks of the compositor: nothing with
	// lime-keep-compositor, and SDL's default, to bypass it, without
	private static inline var OPAQUE = #if lime_keep_compositor NOT_SET #else "1" #end;

	public function testAnOpaqueWindowAsksToBypassTheCompositorUnlessTheApplicationKeepsIt():Void
	{
		var window = create(false);
		if (!canRead(window)) return;

		Assert.equals(OPAQUE, bypassCompositor(window));
	}

	public function testATransparentWindowDoesNotAskToBypassTheCompositor():Void
	{
		var window = create(true);
		if (!canRead(window)) return;

		Assert.equals(NOT_SET, bypassCompositor(window));
	}

	public function testAWindowAfterATransparentOneAsksAsAnOpaqueOne():Void
	{
		// The transparent window's choice is SDL's setting while it is made, which
		// would otherwise hold for every window made after it
		create(true);
		var window = create(false);
		if (!canRead(window)) return;

		Assert.equals(OPAQUE, bypassCompositor(window), "a window made after a transparent one");
	}

	public function testEachOpaqueWindowAsksTheSame():Void
	{
		var first = create(false);
		var second = create(false);
		if (!canRead(first) || !canRead(second)) return;

		Assert.equals(OPAQUE, bypassCompositor(first), "the first window");
		Assert.equals(OPAQUE, bypassCompositor(second), "a window made after another opaque one");
	}

	private static function create(transparent:Bool):Window
	{
		// The windows are left open, hidden, as closing the last window of the
		// application ends it, and the tests run before its own window opens
		return Application.current.createWindow({
			width: 64,
			height: 64,
			hidden: true,
			title: "WindowCompositorTest",
			transparent: transparent
		});
	}

	private static function canRead(window:Window):Bool
	{
		// utest takes a warning as a failure, so a test that cannot read the
		// property passes, saying why
		if (window == null)
		{
			if (create(false) != null)
			{
				Assert.fail("the window could not be created");
			}
			else
			{
				trace("No window can be created here, so what windows ask of the compositor was not tested");
				Assert.pass();
			}

			return false;
		}

		if (window.nativeHandle == null || window.nativeHandle.type != WindowHandleType.X11)
		{
			trace("The windows here are not X11 windows, which are the only ones SDL asks to bypass the compositor, so that was not tested");
			Assert.pass();
			return false;
		}

		// SDL takes the environment's value over the one Lime sets
		if (Sys.getEnv("SDL_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR") != null)
		{
			trace("SDL_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR is set here, which decides what every window asks of the compositor, so that was not tested");
			Assert.pass();
			return false;
		}

		if (findXprop() == null)
		{
			trace("xprop is not installed here, so what windows ask of the compositor was not tested");
			Assert.pass();
			return false;
		}

		return true;
	}

	/**
		The window's `_NET_WM_BYPASS_COMPOSITOR`, as xprop gives it: `1` to ask
		the compositor to bypass the window, `2` to ask it not to, or `NOT_SET`.
	**/
	private static function bypassCompositor(window:Window):String
	{
		var process = new sys.io.Process(findXprop(), ["-id", Int64.toStr(window.nativeHandle.window), "-notype", "_NET_WM_BYPASS_COMPOSITOR"]);
		var output = StringTools.trim(process.stdout.readAll().toString());
		var error = StringTools.trim(process.stderr.readAll().toString());
		process.exitCode();
		process.close();

		// "_NET_WM_BYPASS_COMPOSITOR = 1", or "_NET_WM_BYPASS_COMPOSITOR:  not found.", or, where no
		// window has ever set it, so the X server has no such atom, "_NET_WM_BYPASS_COMPOSITOR:  no
		// such atom on any window."
		var equals = output.indexOf(" = ");
		if (equals > -1) return StringTools.trim(output.substr(equals + 3));
		if (output.indexOf("not found") > -1 || output.indexOf("no such atom") > -1) return NOT_SET;
		return "xprop gave \"" + output + "\" and \"" + error + "\"";
	}

	private static function findXprop():String
	{
		var path = Sys.getEnv("PATH");
		if (path == null) return null;

		for (directory in path.split(":"))
		{
			if (directory == "") continue;
			var candidate = directory + "/xprop";
			if (sys.FileSystem.exists(candidate) && !sys.FileSystem.isDirectory(candidate)) return candidate;
		}

		return null;
	}
	#end
}
