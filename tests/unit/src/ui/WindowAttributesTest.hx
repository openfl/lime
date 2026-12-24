package ui;

import lime.app.Application;
import lime.app.VSyncMode;
import lime.graphics.Image;
import lime.graphics.PixelFormat;
import lime.graphics.RenderContextAttributes;
import lime.graphics.RenderContextType;
import lime.ui.Window;
import lime.ui.WindowAttributes;
import utest.Assert;
import utest.Async;
import utest.Test;
#if (windows && lime_cffi && !macro)
import haxe.Int64;
import haxe.Timer;
import sys.FileSystem;
import sys.io.File;
#end

/**
	What a window is made with. A window's `context.attributes` say what its context has: what was asked for, or the
	documented default for what was not. On Windows the system is asked what it shows of a window, as its title and
	icon are not read back.
**/
class WindowAttributesTest extends Test
{
	public function new()
	{
		super();
	}

	#if ((lime_cffi && !macro && (windows || mac || linux) && !rpi && !lime_skip_invisible_windows) || (js && html5))
	/**
		`context` is optional, and an optional field may be given as null, as by code that passes on what it was given.
	**/
	public function testAWindowCanBeMadeWithANullContext():Void
	{
		var window:Window = null;

		try
		{
			window = Application.current.createWindow({width: 32, height: 32, hidden: true, title: "WindowAttributesTest", context: null});
		}
		catch (e:Dynamic)
		{
			Assert.fail("a window with a null context threw " + e);
			return;
		}

		if (window == null)
		{
			skip();
			return;
		}

		Assert.notNull(window.context);
		Assert.notNull(window.context.attributes);
		#if (js && html5)
		window.close();
		#end
	}
	#end

	#if (lime_cffi && !macro && (windows || mac || linux) && !rpi && !lime_skip_invisible_windows)
	public function testAContextHasTheDefaultsOfWhatWasNotGiven():Void
	{
		var window = create({});
		if (window == null) return;

		var attributes = window.context.attributes;
		Assert.equals(0, attributes.antialiasing);
		Assert.equals(0, attributes.background);
		Assert.equals(24, attributes.colorDepth);
		Assert.isTrue(attributes.depth);
		Assert.isTrue(attributes.stencil);
		Assert.equals(window.context.type, attributes.type);
		Assert.notNull(attributes.vsyncMode);
		Assert.equals(attributes.vsyncMode != VSyncMode.OFF, attributes.vsync);
	}

	public function testAContextKeepsWhatWasGiven():Void
	{
		var window = create({
			antialiasing: 2,
			background: 0x123456,
			colorDepth: 16,
			depth: false,
			stencil: false,
			type: CAIRO,
			hardware: true
		});
		if (window == null) return;

		var attributes = window.context.attributes;
		Assert.equals(2, attributes.antialiasing);
		Assert.equals(0x123456, attributes.background);
		Assert.equals(16, attributes.colorDepth);
		Assert.isFalse(attributes.depth);
		Assert.isFalse(attributes.stencil);
		Assert.equals(RenderContextType.CAIRO, window.context.type);
		Assert.isFalse(attributes.hardware, "a context that draws in software is said to use hardware");
	}

	public function testABackgroundOfNoneIsKept():Void
	{
		var window = create({background: null});
		if (window == null) return;

		Assert.isNull(window.context.attributes.background);
	}

	/**
		The first window says which vertical sync the application starts with. `vsyncMode` takes the place of `vsync`,
		and null is none given.
	**/
	public function testTheFirstWindowsVSync():Void
	{
		for (given in [
			{context: ({vsync: true} : RenderContextAttributes), mode: VSyncMode.ON},
			{context: ({vsync: true, vsyncMode: null} : RenderContextAttributes), mode: VSyncMode.ON},
			{context: ({vsync: false} : RenderContextAttributes), mode: VSyncMode.OFF},
			{context: ({vsyncMode: VSyncMode.ADAPTIVE} : RenderContextAttributes), mode: VSyncMode.ADAPTIVE},
			{context: ({vsync: true, vsyncMode: VSyncMode.OFF} : RenderContextAttributes), mode: VSyncMode.OFF}
		])
		{
			var what = haxe.Json.stringify(given.context);
			var window = createFirst(given.context);
			if (window == null) return;

			Assert.equals(given.mode, window.context.attributes.vsyncMode, what + " gave " + window.context.attributes.vsyncMode);
			Assert.equals(given.mode != VSyncMode.OFF, window.context.attributes.vsync, what + " gave a vsync of " + window.context.attributes.vsync);
		}
	}

	/** As the application's first window, whose attributes set the application's frame timing **/
	@:access(lime.app.Application)
	private static function createFirst(context:RenderContextAttributes):Window
	{
		var application = Application.current;
		var profile = application.__frameProfile;
		var options = application.__frameOptions;
		var mode = application.__vsyncMode;
		var configured = application.__frameConfigured;

		application.__frameConfigured = false;
		application.__vsyncMode = VSyncMode.OFF;
		var window = create(context);
		application.__applyFrameConfiguration(profile, options, mode, configured);
		application.__frameConfigured = configured;
		return window;
	}

	// What shows through a transparent window is in its alpha, and a background would cover it
	public function testATransparentWindowHasAlphaAndNoBackground():Void
	{
		var unset = create({}, true);
		if (unset == null) return;
		var opaque = create({background: 0xFFFFFF, colorDepth: 24}, true);

		for (window in [unset, opaque])
		{
			Assert.isNull(window.context.attributes.background);
			Assert.equals(32, window.context.attributes.colorDepth);
		}
	}

	private static function create(context:RenderContextAttributes, transparent:Bool = false):Window
	{
		// The windows are left open, hidden, as closing the last window of the application ends it
		var window = Application.current.createWindow({
			width: 64,
			height: 64,
			hidden: true,
			title: "WindowAttributesTest",
			transparent: transparent,
			context: context
		});
		if (window == null) skip();
		return window;
	}

	#if windows
	/**
		The icon is drawn from any image, as an OpenFL BitmapData's, which has premultiplied BGRA pixels, or one frame
		of a sheet.
	**/
	@:timeout(40000)
	public function testTheIconHasTheImagesColors(async:Async):Void
	{
		var straight = image(16);
		var bitmapData = image(16);
		bitmapData.format = BGRA32;
		bitmapData.premultiplied = true;

		// The frame is the second of three
		var sheet = new Image(null, 0, 0, 48, 16, 0xFFFFFFFF);
		sheet.copyPixels(image(16), new lime.math.Rectangle(0, 0, 16, 16), new lime.math.Vector2(16, 0));
		var frame = new Image(sheet.buffer, 16, 0, 16, 16);

		var windows = [];
		for (icon in [straight, bitmapData, frame])
		{
			var window = create({});
			if (window == null)
			{
				async.done();
				return;
			}

			window.setIcon(icon);
			windows.push(window);
		}

		Assert.equals(PixelFormat.BGRA32, bitmapData.format, "the image given was changed");
		Assert.isTrue(bitmapData.premultiplied, "the image given was changed");

		// WM_GETICON with ICON_BIG
		var script = "Add-Type -AssemblyName System.Drawing\n"
			+ "foreach ($window in " + handles(windows) + ") {\n"
			+ "  $icon = [LimeTest.Windows]::Send([IntPtr][Int64]$window, 0x7F, 1)\n"
			+ "  if ($icon -eq [IntPtr]::Zero) { 'none'; continue }\n"
			+ "  $bitmap = [System.Drawing.Icon]::FromHandle($icon).ToBitmap()\n"
			+ "  '' + $bitmap.Width + 'x' + $bitmap.Height + ' ' + $bitmap.GetPixel(4, 8).ToArgb().ToString('X8') + ' ' + $bitmap.GetPixel(12, 8).ToArgb().ToString('X8')\n"
			+ "}\n";

		ask(script, function(lines)
		{
			// Red on the left, and half transparent green on the right
			Assert.same(["16x16 FFFF0000 8000FF00", "16x16 FFFF0000 8000FF00", "16x16 FFFF0000 8000FF00"], lines);
			async.done();
		});
	}

	public function testAnImageWithoutPixelsIsNotAnIcon():Void
	{
		var window = create({});
		if (window == null) return;

		try
		{
			window.setIcon(image(16));
			window.setIcon(new Image());
			window.setIcon(null);
			Assert.pass();
		}
		catch (e:Dynamic)
		{
			Assert.fail("setIcon() threw " + e);
		}
	}

	@:timeout(40000)
	public function testTheSystemShowsWhatWasAskedFor(async:Async):Void
	{
		var attributes:Array<WindowAttributes> = [
			{width: 64, height: 64, hidden: true},
			{width: 64, height: 64, hidden: true, title: "Given title"},
			// Its display mode is set as it opens, which shows a window that is not hidden
			{width: 64, height: 64, hidden: true, title: "Hidden", fullscreen: true, displayMode: lime.system.System.getDisplay(0).currentMode}
		];
		var windows = [];

		for (item in attributes)
		{
			var window = Application.current.createWindow(item);
			if (window == null)
			{
				skip();
				async.done();
				return;
			}
			windows.push(window);
		}

		var script = "foreach ($window in " + handles(windows) + ") {\n"
			+ "  $window = [IntPtr][Int64]$window\n"
			+ "  $title = New-Object System.Text.StringBuilder 100\n"
			+ "  [LimeTest.Windows]::GetWindowText($window, $title, 100) | Out-Null\n"
			+ "  '' + $title + ', ' + [LimeTest.Windows]::IsWindowVisible($window)\n"
			+ "}\n";

		ask(script, function(lines)
		{
			Assert.same(["Lime Application, False", "Given title, False", "Hidden, False"], lines);
			async.done();
		});
	}

	private static function image(size:Int):Image
	{
		var image = new Image(null, 0, 0, size, size, 0xFF0000FF);
		image.fillRect(new lime.math.Rectangle(size / 2, 0, size / 2, size), 0x00FF0080);
		return image;
	}

	private static function handles(windows:Array<Window>):String
	{
		return "@(" + [for (window in windows) "'" + Int64.toStr(window.nativeHandle.window) + "'"].join(",") + ")";
	}

	/**
		Runs a PowerShell script and gives the lines it wrote. They come through a file, looked for as the application
		runs, as a window answers other processes from the application's loop. On HashLink a thread reading them from
		the process can stop that loop: a garbage collection waits for it.
	**/
	private static function ask(script:String, then:Array<String>->Void):Void
	{
		script = "Add-Type -Namespace LimeTest -Name Windows -MemberDefinition @'\n"
			+ "[DllImport(\"user32.dll\")] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);\n"
			+ "[DllImport(\"user32.dll\")] public static extern bool IsWindowVisible(IntPtr hWnd);\n"
			+ "[DllImport(\"user32.dll\", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder text, int length);\n"
			+ "public static IntPtr Send(IntPtr hWnd, uint msg, int wParam) {\n"
			+ "  IntPtr result; SendMessageTimeout(hWnd, msg, new IntPtr(wParam), IntPtr.Zero, 0, 5000, out result); return result;\n"
			+ "}\n"
			+ "'@\n"
			+ "$lines = & {\n" + script + "}\n"
			+ "[IO.File]::WriteAllLines($env:LIME_TEST_ANSWER + '.part', [string[]]@($lines))\n"
			+ "Move-Item -LiteralPath ($env:LIME_TEST_ANSWER + '.part') $env:LIME_TEST_ANSWER\n";

		// An encoded command is UTF-16, and needs no quoting
		var utf16 = haxe.io.Bytes.alloc(script.length * 2);
		for (i in 0...script.length)
		{
			utf16.setUInt16(i * 2, StringTools.fastCodeAt(script, i));
		}

		// HashLink starts a process by its path, without looking through PATH
		var root = Sys.getEnv("SystemRoot");
		var path = root != null ? root + "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" : null;
		var executable = path != null && FileSystem.exists(path) ? path : "powershell";
		var answer = haxe.io.Path.join([Sys.getCwd(), "window-answer-" + Std.random(0x3FFFFFFF) + ".txt"]);
		Sys.putEnv("LIME_TEST_ANSWER", answer);
		var process = new sys.io.Process(executable, ["-NoProfile", "-NonInteractive", "-EncodedCommand", haxe.crypto.Base64.encode(utf16)]);

		var end = Timer.stamp() + 30;
		var timer = new Timer(50);
		timer.run = function()
		{
			var text = FileSystem.exists(answer) ? File.getContent(answer) : null;
			if (text == null && Timer.stamp() < end) return;

			timer.stop();
			if (text == null)
			{
				process.kill();
				text = "nothing after 30 seconds";
			}
			else
			{
				FileSystem.deleteFile(answer);
			}
			process.close();
			then([for (line in text.split("\n")) if (StringTools.trim(line) != "") StringTools.trim(line)]);
		};
	}
	#end
	#end

	#if ((lime_cffi && !macro && (windows || mac || linux) && !rpi && !lime_skip_invisible_windows) || (js && html5))
	private static function skip():Void
	{
		// Without a display, as on the Linux runners, no window can be created. utest takes a warning as a failure,
		// so the test passes, saying why
		trace("No window can be created here, so its attributes were not tested");
		Assert.pass();
	}
	#end
}
