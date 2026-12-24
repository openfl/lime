package ui;

import lime.app.Application;
import lime.graphics.Image;
import lime.ui.DockIcon;
import lime.ui.Menu;
import lime.ui.MenuItem;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	8.4's platform features where the platform has none: they say so and do nothing, rather than throw, so code that
	sets a dock icon or flashes a window runs everywhere. Nothing used `DockIcon` or `Window.flash()`.
**/
class PlatformFallbackTest extends Test
{
	public function new()
	{
		super();
	}

	public function setupClass(async:Async):Void
	{
		// The run starts before the application's window is made
		async.setTimeout(10000);
		var timer = new haxe.Timer(20);
		timer.run = function()
		{
			if (Application.current != null && Application.current.window != null)
			{
				timer.stop();
				async.done();
			}
		};
	}

	public function teardownClass(async:Async):Void
	{
		// A class whose setupClass is async needs an async teardownClass, or a narrowed run never moves on (#2714)
		async.setTimeout(10000);
		haxe.Timer.delay(function() async.done(), 0);
	}

	// The Dock is macOS's. Elsewhere DockIcon says it is not supported, and its icon, menu and bounce do nothing
	public function testTheDockIconIsSupportedOnlyOnMacOSAndDoesNothingElsewhere():Void
	{
		#if (mac && lime_cffi)
		Assert.isTrue(DockIcon.isSupported, "macOS has a Dock, and DockIcon says it is not supported");
		#else
		Assert.isFalse(DockIcon.isSupported, "DockIcon says it is supported where there is no Dock");

		var image = new Image(null, 0, 0, 16, 16, 0xFF0000FF);
		var menu = new Menu();
		menu.add(new MenuItem("Item"));

		try
		{
			DockIcon.icon = image;
			DockIcon.menu = menu;
			Assert.equals(image, DockIcon.icon);
			Assert.equals(menu, DockIcon.menu);
			Assert.isTrue(@:privateAccess menu.__dockIcon);
			menu.add(new MenuItem("Added"));
			var other = new Menu();
			DockIcon.menu = other;
			Assert.isFalse(@:privateAccess menu.__dockIcon, "a menu the Dock icon no longer has still updates it");
			DockIcon.menu = menu;
			#if (lime_cffi && !macro)
			Assert.isNull(@:privateAccess lime._internal.backend.native.NativeDockIcon.menuItems, "a menu no Dock shows is kept for its selections");
			#end
			DockIcon.bounce();
			DockIcon.bounce(true);
			DockIcon.icon = null;
			DockIcon.menu = null;
			Assert.pass();
		}
		catch (e:Dynamic)
		{
			Assert.fail("the DockIcon calls threw where there is no Dock: " + e);
		}
		#end
	}

	// flash() asks for the user's attention where the platform has a way to, and says whether it did. A browser
	// tab can't, so on HTML5 it gives false, and it throws nowhere
	public function testFlashingAWindowSaysWhetherItCould():Void
	{
		var window = Application.current.window;
		var flashed = false;

		try
		{
			flashed = window.flash(lime.ui.WindowFlashMode.BRIEFLY);
			window.flash(lime.ui.WindowFlashMode.CANCEL);
		}
		catch (e:Dynamic)
		{
			Assert.fail("flash() threw: " + e);
			return;
		}

		#if (lime_cffi && windows)
		Assert.isTrue(flashed, "flash() on Windows, which can flash a window's taskbar button, said it could not");
		#elseif (js && html5)
		Assert.isFalse(flashed, "flash() in a browser, which can't flash a tab, said it did");
		#else
		Assert.pass();
		#end
	}
}
