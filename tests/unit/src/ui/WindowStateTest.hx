package ui;

#if (lime_cffi && !macro && (windows || mac || linux) && !rpi)
import lime.app.Application;
import lime.ui.Window;
#end
import utest.Assert;
import utest.Test;

/**
	What one native window does to the state of the others and of the process: text input and relative mouse mode,
	which SDL keeps for the process; the OpenGL attributes SDL keeps from one window to the next; the calls made on a
	window after it closed; and the windows drawn in a frame that one of them closes. The calls that may crash or that
	leave state for later windows run in a copy of the application.
**/
class WindowStateTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && (windows || mac || linux) && !rpi)
	// Each new window ended its constructor by turning text input off, and SDL's is one for the process, so opening a
	// window stopped text input in the one being typed into (#2578)
	public function testOpeningAWindowLeavesTextInputInTheOthers():Void
	{
		var typing = create("WindowStateTest typing");
		if (typing == null) return;

		typing.textInputEnabled = true;
		Assert.isTrue(typing.textInputEnabled, "text input didn't start");

		var other = create("WindowStateTest other");
		Assert.isTrue(typing.textInputEnabled, "opening another window stopped text input in the window being typed into");

		// Left open, hidden: these tests can run before the application's own window opens, and closing the last window ends it
		typing.textInputEnabled = false;
	}

	// setMouseLock() skipped a value that matched the window's own cache, while SDL's relative mouse mode is one for
	// the process, so after one window locked the mouse, unlocking it through another did nothing (#2578). It holds
	// Lime to the issue's first option, one lock for the process: kept per window and applied for the focused one, the
	// lock would stay after another window unlocked it. It locks the real pointer, so it runs only where
	// LIME_TEST_MOUSE_LOCK is 1, as on CI's runners
	public function testUnlockingTheMouseThroughAnotherWindowUnlocksIt():Void
	{
		if (Sys.getEnv("LIME_TEST_MOUSE_LOCK") != "1")
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("LIME_TEST_MOUSE_LOCK is not 1, so the pointer was not locked");
			Assert.pass();
			return;
		}

		var locking = create("WindowStateTest locking");
		var other = create("WindowStateTest unlocking");
		if (locking == null || other == null) return;

		// Read first, so the other window's cache holds SDL's state. Unread, it is null on Neko, and null != false
		// sent the unlock below to SDL with the bug still there
		Assert.isFalse(other.mouseLock, "the mouse was locked before the test locked it");

		locking.mouseLock = true;
		var locked = locking.mouseLock;
		other.mouseLock = false;
		var after = locking.mouseLock;
		locking.mouseLock = false;

		Assert.isTrue(locked, "the mouse didn't lock");
		Assert.isFalse(after, "the mouse stayed locked after another window unlocked it");
	}

	// cursor, mouseLock, warpMouse() and readPixels() of a software window gave a closed window's null handle to the
	// bindings, which used it unchecked, so a call on a closed window crashed (#2573). After close() they do nothing.
	// In a copy of the application
	public function testCallsOnAClosedWindowDoNothing():Void
	{
		var result = inChild("closed-window");
		Assert.equals("ok", result, "setting the cursor and mouse lock, warping the mouse and reading the pixels of a closed window: " + result);
	}

	// SDL keeps OpenGL attributes from one window to the next, and a window set only those its flags asked for, so a
	// window made after one with antialiasing and a stencil buffer got them too (#2586). In a copy of the application,
	// as the attributes would carry on into the rest of the run
	public function testAWindowGetsOnlyTheOpenGLAttributesItAsksFor():Void
	{
		var result = inChild("gl-attributes");
		if (result.indexOf("no context") > -1)
		{
			trace("No OpenGL window could be made here, so OpenGL attributes were not tested");
			Assert.pass();
			return;
		}

		var values = parse(result);
		Assert.isTrue(values.exists("first-samples") && values.exists("second-stencil"), "the copy didn't say what its windows have: " + result);

		// Where no multisampled format can be made, the first window falls back to the basic one, which has none
		if (values.get("first-samples") > 0)
		{
			Assert.equals(0, values.get("second-samples"), "the window made after one with antialiasing, asking for none, has samples: " + result);
		}
		else
		{
			trace("No multisampled OpenGL window can be made here, so samples carried over to the next window were not tested");
		}

		// STENCIL_BITS isn't in core profiles, where reading it is an error and gives 0 whatever the window has
		if (values.get("second-stencil") < 0)
		{
			trace("STENCIL_BITS can't be read in this OpenGL context, so a stencil buffer carried over to the next window was not tested");
		}
		else
		{
			Assert.equals(0, values.get("second-stencil"), "the window made after one with a stencil buffer, asking for none, has one: " + result);
		}
	}

	// When SDL_CreateWindow failed for an OpenGL window, SDLWindow tried again with a basic pixel format, and then with
	// software OpenGL, and nothing made a first attempt fail, so neither fallback ran in a test (#2648).
	// LIME_TEST_FAIL_OPENGL_WINDOWS makes the first tries fail: after one, the window has the basic format, with no
	// samples and an 8-bit stencil, though it asked for 4 samples and none. In a copy of the application, as the first
	// window of a process is the one that can fall back to software
	public function testAnOpenGLWindowWhosePixelFormatIsRefusedHasTheBasicOne():Void
	{
		var result = inChild("gl-fallback", 1);
		if (result.indexOf("made=1") < 0 && !openGLWindowsCanBeMade()) return;

		var values = parse(result);
		Assert.equals(1, values.get("made"), "no OpenGL window was made after the pixel format asked for was refused: " + result);
		Assert.equals(0, values.get("samples"), "the window made with the basic pixel format has samples: " + result);
		if (values.get("stencil") < 0) trace("STENCIL_BITS can't be read in this OpenGL context, so the basic format's stencil was not tested");
		else Assert.equals(8, values.get("stencil"), "the window made with the basic pixel format has no 8-bit stencil: " + result);
	}

	// And after the basic format is refused too, the first window draws in software where Lime is built with
	// -Dsoftware-gl, and is made without OpenGL elsewhere. Linux chooses software OpenGL before the first try, from whether
	// the X server has hardware OpenGL, and doesn't try again once a window is refused, so there it has no OpenGL either. CI's
	// -Dsoftware-gl steps run OpenGLTest only, so the software branch runs by hand
	public function testAnOpenGLWindowThatCantBeMadeFallsBackToSoftware():Void
	{
		var result = inChild("gl-fallback", 2);
		#if (software_gl && !linux)
		if (result.indexOf("made=1") < 0 && !openGLWindowsCanBeMade()) return;
		Assert.isTrue(result.indexOf("made=1") > -1, "no OpenGL window was made in software after both pixel formats were refused: " + result);
		Assert.isTrue(~/renderer=.*(llvmpipe|softpipe|Software)/i.match(result), "the window made after both pixel formats were refused doesn't draw in software: " + result);
		#else
		Assert.isTrue(result.indexOf("made=0") > -1, "an OpenGL window was made after both pixel formats were refused, with no fallback left: " + result);
		#end
	}

	/** Whether an OpenGL window can be made here at all, saying so where it can't, as on runners without a display **/
	private static function openGLWindowsCanBeMade():Bool
	{
		var result = inChild("gl-fallback", 0);
		if (result.indexOf("made=1") > -1) return true;
		trace("No OpenGL window can be made here, so its fallbacks were not tested");
		Assert.pass();
		return false;
	}

	#if !lime_skip_invisible_windows
	// Rendering went over the application's window list itself, and a window that closed from its onRender left the
	// list at once, so the window after it moved into its place and wasn't drawn that frame (#2590). Both windows are
	// hidden, which a build with lime_skip_invisible_windows never draws, so it isn't run there
	public function testAWindowClosedWhileRenderingLeavesTheNextOneDrawn():Void
	{
		var closing = create("WindowStateTest closing", true);
		var next = create("WindowStateTest next", true);
		if (closing == null || next == null) return;

		if (closing.context == null || next.context == null)
		{
			trace("These windows have no render context here, so a window closed while rendering was not tested");
			Assert.pass();
			return;
		}

		var drawn = 0;
		closing.onRender.add(function(_) closing.close());
		next.onRender.add(function(_) drawn++);

		var application = Application.current;
		var backend:Dynamic = @:privateAccess application.__backend;
		var info:Dynamic = backend.renderEventInfo;
		var type:Int = info.type;
		var windows = @:privateAccess application.__windows;
		var others = windows.copy();

		try
		{
			// The frame goes to these two only
			@:privateAccess application.__windows = [closing, next];
			info.type = 0;
			backend.handleRenderEvent();
		}
		catch (e:Dynamic)
		{
			Assert.fail("rendering threw " + e);
		}

		info.type = type;
		others.remove(closing);
		@:privateAccess application.__windows = others;

		Assert.equals(1, drawn, "the window after one that closed from its onRender was drawn " + drawn + " times that frame");
	}
	#end

	private static inline var CHILD = "LIME_TEST_WINDOW_STATE";

	/** Whether this is a copy of the application started to try a window's state **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode != null && mode != "";
	}

	/** In the copy, once the application exists: does what the environment names, and says what it found **/
	public static function runChild():Void
	{
		var said = "";

		switch (Sys.getEnv(CHILD))
		{
			case "closed-window":
				// Open throughout, as closing the last window ends the application
				var keeper = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "WindowStateTest keeper"});

				for (type in [lime.graphics.RenderContextType.OPENGL, lime.graphics.RenderContextType.CAIRO])
				{
					var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "WindowStateTest closed", context: {type: type}});
					if (window == null) continue;
					window.close();
					window.cursor = POINTER;
					window.cursor = null;
					window.mouseLock = true;
					window.mouseLock = false;
					window.warpMouse(1, 1);
					// The OpenGL window's readPixels() takes its GL path, which reads whichever context is current and
					// never the handle, so the fix returns null at the top of readPixels() for any closed window
					window.readPixels();
				}
				said = "ok";

			case "gl-fallback":
				// The first window of the copy, so it is the one that may fall back to software OpenGL
				var window = Application.current.createWindow({
					width: 64,
					height: 64,
					hidden: true,
					title: "WindowStateTest fallback",
					context: {type: OPENGL, antialiasing: 4, stencil: false}
				});
				if (window == null || window.context == null || window.context.gl == null)
				{
					said = "made=0";
				}
				else
				{
					var gl = window.context.gl;
					var renderer:String = gl.getParameter(0x1F01);
					said = "made=1 samples=" + glValue(window, 0x80A9) + " stencil=" + glValue(window, 0x0D57) + " renderer=" + StringTools.replace(renderer, " ", "_");
				}
			case "gl-attributes":
				var first = Application.current.createWindow({
					width: 64,
					height: 64,
					hidden: true,
					title: "WindowStateTest first",
					context: {type: OPENGL, antialiasing: 4, stencil: true}
				});
				var second = Application.current.createWindow({
					width: 64,
					height: 64,
					hidden: true,
					title: "WindowStateTest second",
					context: {type: OPENGL, antialiasing: 0, stencil: false}
				});

				if (first == null || first.context == null || first.context.gl == null || second == null || second.context == null || second.context.gl == null)
				{
					said = "no context";
				}
				else
				{
					said = "first-samples=" + glValue(first, 0x80A9) + " second-samples=" + glValue(second, 0x80A9) + " second-stencil=" + glValue(second, 0x0D57);
				}

			default:
		}

		var stdout = Sys.stdout();
		stdout.writeString("window-state " + said + "\n");
		stdout.flush();
	}

	/**
		An integer GL state of the window, read in its own context: SAMPLES is 0x80A9 and STENCIL_BITS 0x0D57. -1 where
		the context can't give it, as a core profile can't give STENCIL_BITS
	**/
	private static function glValue(window:Window, name:Int):Int
	{
		@:privateAccess lime._internal.backend.native.NativeCFFI.lime_window_context_make_current(window.__backend.handle);
		var gl = window.context.gl;
		// Errors left from before, so the one read after is this query's
		for (i in 0...8)
		{
			if (gl.getError() == 0) break;
		}
		var value:Dynamic = gl.getParameter(name);
		return value == null || gl.getError() != 0 ? -1 : Std.int(value);
	}

	private static function parse(result:String):Map<String, Int>
	{
		var values = new Map<String, Int>();
		for (pair in result.split(" "))
		{
			var parts = pair.split("=");
			if (parts.length == 2) values.set(parts[0], Std.parseInt(parts[1]));
		}
		return values;
	}

	/** What a copy of the application said for `mode`, or how it ended if it said nothing **/
	private static function inChild(mode:String, failOpenGLWindows:Int = 0):String
	{
		var child = ChildProcess.run([CHILD => mode, "LIME_TEST_FAIL_OPENGL_WINDOWS" => Std.string(failOpenGLWindows)], CHILD_SECONDS);

		var said = child.output.indexOf("window-state ");
		if (said > -1) return StringTools.trim(child.output.substring(said + 13).split("\n")[0]);
		return child.finished ? "the copy said nothing, and ended with code " + child.code : "the copy said nothing in " + CHILD_SECONDS + " seconds";
	}

	private static inline var CHILD_SECONDS = 20;

	/** A hidden window, or null where none can be made, as on CI's Linux runners without a display **/
	private static function create(title:String, openGL:Bool = false):Window
	{
		var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: title, context: {type: openGL ? OPENGL : CAIRO}});

		if (window == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("No window can be made here, so windows were not tested");
			Assert.pass();
		}

		return window;
	}
	#end
}
