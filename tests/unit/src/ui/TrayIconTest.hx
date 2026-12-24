package ui;

import haxe.Timer;
import lime.app.Application;
import lime.graphics.Image;
import lime.graphics.PixelFormat;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.ui.Menu;
import lime.ui.MenuItem;
import lime.ui.MouseButton;
import lime.ui.TrayIcon;
import utest.Assert;
import utest.Async;
import utest.Test;
#if (lime_cffi && !macro)
import lime._internal.backend.native.NativeTrayIcon;
#end

/**
	A tray icon's clicks and mouse events carry the pointer's position on the
	screen, and the mouse events their button.

	Native tray icons report these through native-desktop, from 1.2.0. With an
	older native-desktop, clicks carry no position and the mouse events are not
	dispatched, and the test that clicks a real icon says so and passes.
**/
class TrayIconTest extends Test
{
	private var trayIcon:TrayIcon;

	public function new()
	{
		super();
	}

	public function teardown():Void
	{
		if (trayIcon != null)
		{
			trayIcon.close();
			trayIcon = null;
		}
	}

	#if (lime_cffi && !macro)
	private static inline var TRAY_ICON_CLICK = 0;
	private static inline var TRAY_ICON_MENU_SELECT = 1;
	private static inline var TRAY_ICON_RIGHT_CLICK = 2;
	private static inline var TRAY_ICON_MOUSE_DOWN = 3;
	private static inline var TRAY_ICON_MOUSE_UP = 4;
	private static inline var TRAY_ICON_DOUBLE_CLICK = 5;

	public function testTheEventsCarryThePositionAndButton():Void
	{
		if (!open()) return;

		var heard = [];
		listen(heard);

		event(TRAY_ICON_MOUSE_DOWN, 10, 20, MouseButton.LEFT);
		event(TRAY_ICON_MOUSE_UP, 11, 21, MouseButton.LEFT);
		event(TRAY_ICON_CLICK, 12, 22, 0);
		event(TRAY_ICON_DOUBLE_CLICK, 13, 23, MouseButton.MIDDLE);
		// Left of and above the primary display
		event(TRAY_ICON_MOUSE_DOWN, -40, -5, MouseButton.RIGHT);
		event(TRAY_ICON_RIGHT_CLICK, -40, -5, 0);

		Assert.same([
			"down 10,20 0",
			"up 11,21 0",
			"click 12,22",
			"double click 13,23 1",
			"down -40,-5 2",
			"right click -40,-5"
		], heard);
	}

	/**
		A right click shows the menu, unless a listener canceled the click or the platform shows the menu by itself.
	**/
	public function testARightClickShowsTheMenu():Void
	{
		if (!open()) return;

		// The menu itself would wait for the user
		var backend = new RecordingTrayIcon(trayIcon);
		@:privateAccess trayIcon.__backend.close();
		@:privateAccess trayIcon.__backend = backend;

		var menu = new Menu();
		menu.add(new MenuItem("Item"));

		event(TRAY_ICON_RIGHT_CLICK, 1, 2, 0);
		Assert.equals(0, backend.shown.length, "a menu was shown without one to show");

		trayIcon.menu = menu;
		@:privateAccess backend.menuShownByPlatform = false;
		event(TRAY_ICON_RIGHT_CLICK, 1, 2, 0);
		Assert.isTrue(backend.shown.length == 1 && backend.shown[0] == menu, "the menu was shown " + backend.shown.length + " times for a right click");

		@:privateAccess backend.menuShownByPlatform = true;
		event(TRAY_ICON_RIGHT_CLICK, 1, 2, 0);
		Assert.equals(1, backend.shown.length, "the menu was shown over the platform's own");
		@:privateAccess backend.menuShownByPlatform = false;

		var cancel = function(x, y) trayIcon.onRightClick.cancel();
		trayIcon.onRightClick.add(cancel);
		event(TRAY_ICON_RIGHT_CLICK, 1, 2, 0);
		Assert.equals(1, backend.shown.length, "the menu was shown for a canceled right click");
		trayIcon.onRightClick.remove(cancel);

		event(TRAY_ICON_RIGHT_CLICK, 1, 2, 0);
		Assert.equals(2, backend.shown.length, "the menu was not shown again after a canceled right click");
	}

	public function testASelectionReachesTheMenusItem():Void
	{
		if (!open()) return;

		var heard = [];
		var menu = new Menu();
		var submenu = new Menu();
		menu.add(new MenuItem("First"));
		menu.addSubmenu("More", submenu);
		submenu.add(new MenuItem("Second"));
		menu.onSelect.add(function(item) heard.push(item.label));

		trayIcon.menu = menu;
		event(TRAY_ICON_MENU_SELECT, 0, 0, 1);
		event(TRAY_ICON_MENU_SELECT, 0, 0, 3);
		Assert.equals("First,Second", heard.join(","));

		// One made as the menu was taken away
		trayIcon.menu = null;
		event(TRAY_ICON_MENU_SELECT, 0, 0, 1);
		Assert.equals("First,Second", heard.join(","));
	}

	public function testEventsForAClosedIconAreIgnored():Void
	{
		if (!open()) return;

		var heard = [];
		listen(heard);
		var id = @:privateAccess trayIcon.__backend.id;
		trayIcon.close();

		try
		{
			for (type in [TRAY_ICON_CLICK, TRAY_ICON_MENU_SELECT, TRAY_ICON_RIGHT_CLICK, TRAY_ICON_MOUSE_DOWN, TRAY_ICON_MOUSE_UP, TRAY_ICON_DOUBLE_CLICK])
			{
				event(type, 0, 0, 0, id);
			}
		}
		catch (e:Dynamic)
		{
			Assert.fail("an event for a closed tray icon threw " + e);
		}

		Assert.equals("", heard.join(","));
	}

	/**
		Native icons are made from straight RGBA pixels that cover the whole buffer, whatever the image is.
	**/
	public function testAMenuUpdatesOnlyTheIconsThatShowIt():Void
	{
		if (!TrayIcon.isSupported)
		{
			trace("Tray icons are not supported here, so their menus were not tested");
			Assert.pass();
			return;
		}

		var first = new Menu();
		var second = new Menu();
		trayIcon = new TrayIcon(null, "TrayIconTest");
		Assert.equals("TrayIconTest", trayIcon.tooltip);

		trayIcon.menu = first;
		Assert.equals(1, @:privateAccess first.__trayIcons.length);
		trayIcon.menu = second;
		Assert.equals(second, trayIcon.menu);
		Assert.equals(0, @:privateAccess first.__trayIcons.length, "the menu before still updates the icon");
		Assert.equals(1, @:privateAccess second.__trayIcons.length);

		trayIcon.close();
		Assert.isNull(trayIcon.menu);
		Assert.equals(0, @:privateAccess second.__trayIcons.length, "a menu still updates an icon that was closed");
		Assert.isFalse(@:privateAccess TrayIcon.__trayIcons.indexOf(trayIcon) > -1, "an icon that was closed is kept");
	}

	public function testIconsAreGivenStraightRGBAPixels():Void
	{
		var straight = quadrants(4, 4);
		Assert.isTrue(NativeTrayIcon.getIconBuffer(straight) == straight.buffer, "pixels that need no change were copied");

		var bgra = quadrants(4, 4);
		bgra.format = BGRA32;
		var premultiplied = quadrants(4, 4);
		premultiplied.premultiplied = true;

		checkIcon("BGRA pixels", bgra);
		checkIcon("premultiplied pixels", premultiplied);

		// Parts of a larger image, to the right, below, and at its corner
		for (part in [{x: 4, y: 0, width: 8, height: 4}, {x: 0, y: 4, width: 4, height: 8}, {x: 0, y: 0, width: 8, height: 4}, {x: 0, y: 0, width: 4, height: 8}])
		{
			var sheet = new Image(null, 0, 0, part.width, part.height, 0xFFFFFFFF);
			sheet.copyPixels(quadrants(4, 4), new Rectangle(0, 0, 4, 4), new Vector2(part.x, part.y));
			checkIcon("a part at " + part.x + "," + part.y + " of " + part.width + "x" + part.height, new Image(sheet.buffer, part.x, part.y, 4, 4));
		}

		Assert.isNull(NativeTrayIcon.getIconBuffer(null));
		Assert.isNull(NativeTrayIcon.getIconBuffer(new Image()));
	}

	private static function checkIcon(what:String, image:Image):Void
	{
		var format = image.format;
		var premultiplied = image.premultiplied;
		var buffer = NativeTrayIcon.getIconBuffer(image);

		Assert.equals("4x4", buffer.width + "x" + buffer.height, what + " gave an icon of " + buffer.width + "x" + buffer.height);
		Assert.isTrue(buffer.format == PixelFormat.RGBA32 && !buffer.premultiplied, what + " gave an icon that is not straight RGBA");

		// Read as the native side does
		var pixels = [];
		for (point in [0, 3, 12, 15])
		{
			pixels.push([for (channel in 0...4) buffer.data[point * 4 + channel]].join(","));
		}
		Assert.equals("255,0,0,255 0,255,0,128 0,0,255,255 255,255,0,255", pixels.join(" "), what + " gave " + pixels.join(" "));

		Assert.isTrue(image.format == format && image.premultiplied == premultiplied, what + " were changed in the image given");
	}

	/** Red, half transparent green, blue and yellow, from the top left **/
	private static function quadrants(width:Int, height:Int):Image
	{
		var image = new Image(null, 0, 0, width, height, 0xFF0000FF);
		var x = width / 2, y = height / 2;
		image.fillRect(new Rectangle(x, 0, x, y), 0x00FF0080);
		image.fillRect(new Rectangle(0, y, x, y), 0x0000FFFF);
		image.fillRect(new Rectangle(x, y, x, y), 0xFFFF00FF);
		return image;
	}

	#if windows
	/**
		Posts the messages Windows sends a tray icon's window for clicks of the
		left and right buttons and a double-click, through PowerShell, as no
		real pointer is moved.
	**/
	@:timeout(20000)
	public function testRealClicksCarryTheirPositions(async:Async):Void
	{
		if (!open())
		{
			async.done();
			return;
		}

		var heard = [];
		listen(heard);

		// Posted from the application's loop, where the icon's window gets its messages
		Timer.delay(function()
		{
			var posted = postClicks(@:privateAccess trayIcon.__backend.id);

			Timer.delay(function()
			{
				Assert.isTrue(posted, "the tray icon's window was not found");

				var expected = [
					"down 1500,1050 0",
					"up 1500,1050 0",
					"click 1500,1050",
					"double click 1501,1051 0",
					"up 1501,1051 0",
					"down -40,20 2",
					"up -40,20 2",
					"right click -40,20"
				];

				#if (native_desktop >= "1.2.0")
				Assert.same(expected, heard);
				#else
				if (heard.length > 0 && StringTools.startsWith(heard[0], "down"))
				{
					Assert.same(expected, heard);
				}
				else
				{
					// utest takes a warning as a failure, so the test passes, saying why
					trace("native-desktop " + haxe.macro.Compiler.getDefine("native-desktop")
						+ " has no tray icon positions or mouse events, so only the clicks were tested: " + heard.join(", "));
					Assert.isTrue(heard.indexOf("click 0,0") > -1 && heard.indexOf("right click 0,0") > -1, "heard " + heard.join(", "));
				}
				#end

				async.done();
			}, 500);
		}, 10);
	}

	private static function postClicks(iconID:Int):Bool
	{
		var script = "Add-Type -Namespace LimeTest -Name Tray -MemberDefinition @'\n"
			+ "[DllImport(\"user32.dll\")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);\n"
			+ "[DllImport(\"user32.dll\")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);\n"
			+ "[DllImport(\"user32.dll\", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string className, string title);\n"
			+ "public static IntPtr Find(uint process) {\n"
			+ "  IntPtr window = IntPtr.Zero;\n"
			+ "  while ((window = FindWindowEx(IntPtr.Zero, window, \"NativeDesktopTrayIconWindow\", null)) != IntPtr.Zero) {\n"
			+ "    uint owner; GetWindowThreadProcessId(window, out owner); if (owner == process) return window;\n"
			+ "  }\n"
			+ "  return IntPtr.Zero;\n"
			+ "}\n"
			+ "'@\n"
			// This process started the script
			+ "$parent = (Get-CimInstance Win32_Process -Filter \"ProcessId=$PID\").ParentProcessId\n"
			+ "$tray = [LimeTest.Tray]::Find([uint32]$parent)\n"
			+ "if ($tray -eq [IntPtr]::Zero) { exit 1 }\n"
			+ "function Send($message, $x, $y) {\n"
			// NOTIFYICON_VERSION_4: the position in wParam, the message and the icon's ID in lParam
			+ "  $w = [IntPtr](($x -band 0xFFFF) + (($y -band 0xFFFF) -shl 16))\n"
			+ "  [LimeTest.Tray]::PostMessage($tray, 0x8001, $w, [IntPtr]($message + (" + iconID + " -shl 16))) | Out-Null\n"
			+ "}\n"
			// WM_LBUTTONDOWN, WM_LBUTTONUP, NIN_SELECT, then WM_LBUTTONDBLCLK and WM_LBUTTONUP
			+ "Send 0x0201 1500 1050; Send 0x0202 1500 1050; Send 0x0400 1500 1050\n"
			+ "Send 0x0203 1501 1051; Send 0x0202 1501 1051\n"
			// WM_RBUTTONDOWN, WM_RBUTTONUP, WM_CONTEXTMENU
			+ "Send 0x0204 -40 20; Send 0x0205 -40 20; Send 0x007B -40 20\n"
			+ "exit 0\n";

		// An encoded command is UTF-16, and needs no quoting
		var utf16 = haxe.io.Bytes.alloc(script.length * 2);
		for (i in 0...script.length)
		{
			utf16.setUInt16(i * 2, StringTools.fastCodeAt(script, i));
		}

		var process = new sys.io.Process(powerShell(), ["-NoProfile", "-NonInteractive", "-EncodedCommand", haxe.crypto.Base64.encode(utf16)]);
		var exitCode = process.exitCode();
		process.close();
		return exitCode == 0;
	}

	private static function powerShell():String
	{
		// HashLink starts a process by its path, without looking through PATH
		var root = Sys.getEnv("SystemRoot");
		var path = root != null ? root + "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" : null;
		return path != null && sys.FileSystem.exists(path) ? path : "powershell";
	}

	#end

	private function open():Bool
	{
		if (!TrayIcon.isSupported)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("Tray icons are not supported here, so their events were not tested");
			Assert.pass();
			return false;
		}

		trayIcon = new TrayIcon(null, "TrayIconTest");
		return true;
	}

	private function listen(heard:Array<String>):Void
	{
		trayIcon.onMouseDown.add(function(x, y, button) heard.push('down $x,$y ${(button : Int)}'));
		trayIcon.onMouseUp.add(function(x, y, button) heard.push('up $x,$y ${(button : Int)}'));
		trayIcon.onClick.add(function(x, y) heard.push('click $x,$y'));
		trayIcon.onDoubleClick.add(function(x, y, button) heard.push('double click $x,$y ${(button : Int)}'));
		trayIcon.onRightClick.add(function(x, y) heard.push('right click $x,$y'));
	}

	private function event(type:Int, x:Int, y:Int, button:Int, ?id:Int):Void
	{
		// The event as native code fills it in, then the handler it calls
		var backend = @:privateAccess Application.current.__backend;
		var info = @:privateAccess backend.trayIconEventInfo;
		info.type = cast type;
		info.id = id != null ? id : @:privateAccess trayIcon.__backend.id;
		info.itemID = button;
		info.x = x;
		info.y = y;
		@:privateAccess backend.handleTrayIconEvent();
	}
	#end
}

#if (lime_cffi && !macro)
private class RecordingTrayIcon extends NativeTrayIcon
{
	public var shown:Array<Menu> = [];

	public override function popupMenu(menu:Menu):Void
	{
		shown.push(menu);
	}
}
#end
