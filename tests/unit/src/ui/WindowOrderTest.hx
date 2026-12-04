package ui;

import lime.app.Application;
import lime.ui.Window;
import lime.ui.WindowEdge;
import utest.Assert;
import utest.Test;

/**
	`Window.orderToBack`, `orderAbove` and `orderBelow`, which change where a
	window is stacked, and `startMove` and `startResize`, which only start
	while the left button is held, so here they only refuse to.

	Native windows do this through native-desktop, from 1.2.0. With an older
	native-desktop every call returns `false`, and the tests say so and pass.
**/
class WindowOrderTest extends Test
{
	public function new()
	{
		super();
	}

	public function testEdgesCombineIntoCorners():Void
	{
		Assert.equals(1, (WindowEdge.TOP : Int));
		Assert.equals(2, (WindowEdge.BOTTOM : Int));
		Assert.equals(4, (WindowEdge.LEFT : Int));
		Assert.equals(8, (WindowEdge.RIGHT : Int));
		Assert.equals(WindowEdge.TOP | WindowEdge.LEFT, (WindowEdge.TOP_LEFT : Int));
		Assert.equals(WindowEdge.TOP | WindowEdge.RIGHT, (WindowEdge.TOP_RIGHT : Int));
		Assert.equals(WindowEdge.BOTTOM | WindowEdge.LEFT, (WindowEdge.BOTTOM_LEFT : Int));
		Assert.equals(WindowEdge.BOTTOM | WindowEdge.RIGHT, (WindowEdge.BOTTOM_RIGHT : Int));
	}

	#if (lime_cffi && !macro && (windows || mac || linux))
	private static var first:Window;
	private static var second:Window;

	public function testAWindowIsNotOrderedAgainstItselfOrNothing():Void
	{
		if (!open()) return;

		Assert.isFalse(first.orderAbove(first));
		Assert.isFalse(first.orderBelow(first));
		Assert.isFalse(first.orderAbove(null));
		Assert.isFalse(first.orderBelow(null));
	}

	public function testMovingAndResizingNeedTheButtonHeld():Void
	{
		if (!open()) return;

		var moved = first.startMove();
		var resized = first.startResize(BOTTOM_RIGHT);
		Assert.isFalse(first.startResize(cast 0));

		// The system reads the real button, which someone using the machine may hold, but nobody does on CI
		if ((moved || resized) && Sys.getEnv("CI") != "true")
		{
			trace("The left button was held, so only an edge of 0 was refused");
			return;
		}

		Assert.isFalse(moved, "a move started with the left button up");
		Assert.isFalse(resized, "a resize started with the left button up");
	}

	public function testWindowsAreStackedAsAsked():Void
	{
		if (!open()) return;

		var toBack = first.orderToBack();

		#if mac
		#if (native_desktop >= "1.2.1")
		// AppKit shows a window to order it, so hidden windows are left alone, and stay hidden
		Assert.isFalse(toBack, "a hidden window was ordered to the back");
		Assert.isFalse(first.orderAbove(second), "a hidden window was ordered above another");
		Assert.isFalse(first.orderBelow(second), "a hidden window was ordered below another");
		#end

		// Shown windows are stacked as asked, as the system has them
		stackShownWindows();
		#else
		if (!isSupported(toBack)) return;

		#if windows
		Assert.isTrue(isAbove(second, first), "the second window is not above the first after first.orderToBack()");

		Assert.isTrue(first.orderAbove(second));
		Assert.isTrue(isAbove(first, second), "the first window is not above the second after first.orderAbove(second)");

		Assert.isTrue(first.orderBelow(second));
		Assert.isTrue(isAbove(second, first), "the second window is not above the first after first.orderBelow(second)");

		Assert.isTrue(second.orderBelow(first));
		Assert.isTrue(isAbove(first, second), "the first window is not above the second after second.orderBelow(first)");
		#else
		stackShownWindows();
		#end
		#end
	}

	#if (mac || linux)
	/**
		On macOS and X11 the test only checked that the calls returned true, or on X11 nothing at all,
		so calls that did nothing, or stacked the windows the wrong way round, passed (#2679). Two
		shown windows are stacked as asked, read back from the system: on macOS from
		CGWindowListCopyWindowInfo, front to back, and on X11 from the window manager's
		_NET_CLIENT_LIST_STACKING or, with none, from the X server's own order. A call that is
		refused on X11, as a window manager may refuse it, is said in the output, and on macOS,
		which has no window manager, fails. The windows are closed after, so none is left on screen.

		Under Xvfb with no window manager this fails at a.orderAbove(b): native-desktop's X11
		orderAbove and orderBelow only message a window manager, and return true without one
		(DimensionscapeOrg/native-desktop#10), so Lime's side of that fix is a native-desktop update.
		The macOS branch hasn't run yet.
	**/
	private static function stackShownWindows():Void
	{
		// Apart, so macOS can tell them by where they are
		var a = Application.current.createWindow({width: 64, height: 64, x: 137, y: 211, title: "WindowOrderTest shown"});
		var b = Application.current.createWindow({width: 64, height: 64, x: 389, y: 211, title: "WindowOrderTest shown other"});

		if (a == null || b == null)
		{
			if (a != null) a.close();
			if (b != null) b.close();
			trace("No shown window can be created here, so their order was not read back");
			Assert.pass();
			return;
		}

		var steps:Array<Array<Dynamic>> = [
			["a.orderToBack()", function() return a.orderToBack(), b, a],
			["a.orderAbove(b)", function() return a.orderAbove(b), a, b],
			["a.orderBelow(b)", function() return a.orderBelow(b), b, a],
			["b.orderBelow(a)", function() return b.orderBelow(a), a, b]
		];

		for (step in steps)
		{
			var call:String = step[0];
			var ordered:Bool = (step[1] : Void->Bool)();

			if (!ordered)
			{
				if (call == "a.orderToBack()")
				{
					isSupported(false);
				}
				else
				{
					#if mac
					// macOS has no window manager to refuse, so a refusal is native-desktop's
					Assert.fail(call + " was refused for shown windows");
					#else
					trace(call + " was refused here, as a window manager may, so the order after it was not read back");
					Assert.pass();
					#end
				}
				break;
			}

			var above = isAbove(step[2], step[3], a, b);
			if (above == null)
			{
				trace("The windows' order can't be read here, so it was not read back after " + call);
				Assert.pass();
				break;
			}

			var upper = step[2] == a ? "a" : "b";
			Assert.isTrue(above, "window " + upper + " is not above the other after " + call);
		}

		a.close();
		b.close();
	}

	/** Whether `upper` is stacked above `lower`, as the system has them, or null where that can't be read **/
	private static function isAbove(upper:Window, lower:Window, a:Window, b:Window):Null<Bool>
	{
		// Each step's order once the system has made it
		Sys.sleep(0.2);

		var order = stackingOrder();
		if (order == null) return null;

		#if mac
		// Front to back, found by where each window is
		var upperAt = order.indexOf(Std.string(upper.x));
		var lowerAt = order.indexOf(Std.string(lower.x));
		if (upperAt < 0 || lowerAt < 0) return null;
		return upperAt < lowerAt;
		#else
		// Bottom to top, by the windows' X ids
		var upperAt = order.indexOf(haxe.Int64.toStr(upper.nativeHandle.window));
		var lowerAt = order.indexOf(haxe.Int64.toStr(lower.nativeHandle.window));
		if (upperAt < 0 || lowerAt < 0) return null;
		return upperAt > lowerAt;
		#end
	}

	/**
		The order the system has the windows in: on macOS the left edge of each on-screen window, front
		to back, and on X11 the ids of the top-level windows, bottom to top. Null where it can't be read.
	**/
	private static function stackingOrder():Array<String>
	{
		#if mac
		// Only this process's windows, so another application's window at the same place can't be taken for one of
		// them: the shell's parent is this process, and the script is given its id
		var command = "/bin/sh";
		var args = [
			"-c",
			"exec osascript -l JavaScript -e \"$0\" \"$PPID\"",
			"function run(argv) { ObjC.import('CoreGraphics');"
			+ " var list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0)));"
			+ " return list.filter(function(w) { return w.kCGWindowLayer == 0 && w.kCGWindowOwnerPID == Number(argv[0]); })"
			+ ".map(function(w) { return Math.round(w.kCGWindowBounds.X); }).join(' '); }"
		];
		#else
		var command = "python3";
		var args = [
			"-c",
			"import ctypes, ctypes.util\n"
			+ "P = ctypes.POINTER\n"
			+ "x = ctypes.cdll.LoadLibrary('libX11.so.6')\n"
			+ "x.XOpenDisplay.restype = ctypes.c_void_p\n"
			+ "x.XOpenDisplay.argtypes = [ctypes.c_char_p]\n"
			+ "x.XDefaultRootWindow.restype = ctypes.c_ulong\n"
			+ "x.XDefaultRootWindow.argtypes = [ctypes.c_void_p]\n"
			+ "x.XInternAtom.restype = ctypes.c_ulong\n"
			+ "x.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]\n"
			+ "x.XGetWindowProperty.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_long, ctypes.c_long, ctypes.c_int, ctypes.c_ulong, P(ctypes.c_ulong), P(ctypes.c_int), P(ctypes.c_ulong), P(ctypes.c_ulong), P(P(ctypes.c_ulong))]\n"
			+ "x.XQueryTree.argtypes = [ctypes.c_void_p, ctypes.c_ulong, P(ctypes.c_ulong), P(ctypes.c_ulong), P(P(ctypes.c_ulong)), P(ctypes.c_uint)]\n"
			+ "d = x.XOpenDisplay(None)\n"
			+ "root = x.XDefaultRootWindow(d) if d else 0\n"
			+ "order = None\n"
			+ "atom = x.XInternAtom(d, b'_NET_CLIENT_LIST_STACKING', 1) if d else 0\n"
			+ "if atom:\n"
			+ "    t, f, n, left, data = ctypes.c_ulong(), ctypes.c_int(), ctypes.c_ulong(), ctypes.c_ulong(), P(ctypes.c_ulong)()\n"
			// XA_WINDOW is 33
			+ "    if x.XGetWindowProperty(d, root, atom, 0, 4096, 0, 33, ctypes.byref(t), ctypes.byref(f), ctypes.byref(n), ctypes.byref(left), ctypes.byref(data)) == 0 and n.value > 0:\n"
			+ "        order = [data[i] for i in range(n.value)]\n"
			+ "if order is None and d:\n"
			+ "    r, p, kids, n = ctypes.c_ulong(), ctypes.c_ulong(), P(ctypes.c_ulong)(), ctypes.c_uint()\n"
			+ "    if x.XQueryTree(d, root, ctypes.byref(r), ctypes.byref(p), ctypes.byref(kids), ctypes.byref(n)):\n"
			+ "        order = [kids[i] for i in range(n.value)]\n"
			+ "print('order ' + ' '.join(str(w) for w in order) if order is not None else 'none')\n"
		];
		#end

		try
		{
			var process = new sys.io.Process(command, args);
			var output = StringTools.trim(process.stdout.readAll().toString());
			var code = process.exitCode();
			process.close();
			if (code != 0 || output == "" || output == "none") return null;

			#if mac
			return output.split(" ");
			#else
			if (!StringTools.startsWith(output, "order ")) return null;
			return output.substr(6).split(" ");
			#end
		}
		catch (error:Dynamic)
		{
			return null;
		}
	}
	#end

	private static function open():Bool
	{
		if (first == null)
		{
			// The application listens to the first window it is given, and the
			// windows are left open, hidden, as closing the last one ends it
			if (Application.current.window == null) create("WindowOrderTest");
			first = create("WindowOrderTest first");
			second = create("WindowOrderTest second");
		}

		if (first == null || second == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("No window can be created here, so windows were not ordered");
			Assert.pass();
			return false;
		}

		return true;
	}

	private static function create(title:String):Window
	{
		return Application.current.createWindow({width: 64, height: 64, hidden: true, title: title});
	}

	private static function isSupported(result:Bool):Bool
	{
		if (result) return true;

		#if (native_desktop >= "1.2.0" && windows)
		Assert.fail("orderToBack() did not order the window");
		#else
		trace("native-desktop " + haxe.macro.Compiler.getDefine("native-desktop") + " does not order windows here, so ordering was not tested");
		Assert.pass();
		#end
		return false;
	}

	#if windows
	/**
		Whether `upper` is stacked above `lower`, found by walking down the
		windows from `upper`, through PowerShell.
	**/
	private static function isAbove(upper:Window, lower:Window):Bool
	{
		var script = "Add-Type -Namespace LimeTest -Name Order -MemberDefinition '[DllImport(\"user32.dll\")] public static extern IntPtr GetWindow(IntPtr hWnd, uint command);'\n"
			+ "$window = [IntPtr][Int64]" + haxe.Int64.toStr(upper.nativeHandle.window) + "\n"
			+ "$lower = [IntPtr][Int64]" + haxe.Int64.toStr(lower.nativeHandle.window) + "\n"
			// GW_HWNDNEXT, the window below
			+ "while ($window -ne [IntPtr]::Zero) { $window = [LimeTest.Order]::GetWindow($window, 2); if ($window -eq $lower) { exit 0 } }\n"
			+ "exit 1\n";

		// An encoded command is UTF-16, and needs no quoting
		var utf16 = haxe.io.Bytes.alloc(script.length * 2);
		for (i in 0...script.length)
		{
			utf16.setUInt16(i * 2, StringTools.fastCodeAt(script, i));
		}

		// HashLink starts a process by its path, without looking through PATH
		var root = Sys.getEnv("SystemRoot");
		var path = root != null ? root + "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" : null;
		var executable = path != null && sys.FileSystem.exists(path) ? path : "powershell";

		var process = new sys.io.Process(executable, ["-NoProfile", "-NonInteractive", "-EncodedCommand", haxe.crypto.Base64.encode(utf16)]);
		var exitCode = process.exitCode();
		process.close();
		return exitCode == 0;
	}
	#end
	#else
	@:timeout(10000)
	public function testWindowsCannotBeOrderedOrMoved(async:utest.Async):Void
	{
		// The tests start before the application has opened its window
		var timer = new haxe.Timer(10);
		var started = false;
		timer.run = function()
		{
			var window = Application.current.window;
			// A run already queued can come after stop()
			if (started || window == null) return;
			started = true;
			timer.stop();

			// Browsers and Flash do not let a page order or move its window
			Assert.isFalse(window.orderToBack());
			Assert.isFalse(window.orderBelow(window));
			Assert.isFalse(window.startMove());
			Assert.isFalse(window.startResize(BOTTOM_RIGHT));
			async.done();
		};
	}
	#end
}
