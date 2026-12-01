package ui;

import lime.app.Application;
import lime.graphics.Image;
import lime.system.Clipboard;
import lime.system.ClipboardFormat;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	8.4's window, tray, web view and clipboard calls made the ways code goes wrong with them: on a window or tray icon
	that was closed, on a web view after it closed, twice, and with data of the wrong type. Each should do nothing or
	give `false` or `null`, and throw nothing, as a listener can run after what it acts on was closed. Each test runs in
	a copy of the application, so a call that ends the process fails its test and not the run, and says before each
	call what it tries, so the copy's last words name the call that ended it. On HashLink, whose copies show a dialog
	when they crash, in the run itself.
**/
class DesktopMisuseTest extends Test
{
	#if (lime_cffi && !macro && (windows || mac || linux))
	private var failures:Array<String>;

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

	// The window calls 8.4 added, on a window that was closed: ordering, moving, flashing, menus, cursors, icons,
	// drag and drop, and the settings
	public function testTheNewWindowCallsOnAClosedWindowDoNothing():Void
	{
		inChild("testTheNewWindowCallsOnAClosedWindowDoNothing", function()
		{
			var other = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "DesktopMisuseTest other"});
			var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "DesktopMisuseTest"});
			var image = new Image(null, 0, 0, 16, 16, 0xFF00FF00);
			var menu = new lime.ui.Menu();
			menu.add(new lime.ui.MenuItem("Item"));

			attempt("close()", function() window.close());
			attempt("close() again", function() window.close());

			expect("orderAbove() of a closed window", false, function() return window.orderAbove(other));
			expect("orderAbove() a closed window", false, function() return other.orderAbove(window));
			expect("orderBelow() a closed window", false, function() return other.orderBelow(window));
			expect("orderToBack()", false, function() return window.orderToBack());
			expect("startMove()", false, function() return window.startMove());
			expect("startResize()", false, function() return window.startResize(lime.ui.WindowEdge.BOTTOM_RIGHT));
			expect("flash()", false, function() return window.flash());
			attempt("focus()", function() window.focus());
			attempt("setIcon()", function() window.setIcon(image));
			attempt("setCustomCursor()", function() window.setCustomCursor(image, 0, 0));
			attempt("menu = a menu", function() window.menu = menu);
			attempt("menu = null", function() window.menu = null);
			attempt("popping up a menu over it", function() menu.popup(window, 0, 0));
			attempt("alwaysOnTop = true", function() window.alwaysOnTop = true);
			attempt("appearance = DARK", function() window.appearance = lime.ui.WindowAppearance.DARK);
			attempt("mouseRect = a rectangle", function() window.mouseRect = new lime.math.Rectangle(0, 0, 10, 10));
			attempt("keyboardGrab = true", function() window.keyboardGrab = true);
			attempt("minimizeOnFocusLoss = false", function() window.minimizeOnFocusLoss = false);
			attempt("dropTarget = true", function() window.dropTarget = true);
			attempt("doDragDrop()", function()
			{
				var data = new lime.ui.DragData();
				data.setData(ClipboardFormat.TEXT, "dragged");
				window.doDragDrop(data);
			});
			attempt("reading its new properties", function()
			{
				window.alwaysOnTop;
				window.appearance;
				window.effectiveAppearance;
				window.mouseRect;
				window.keyboardGrab;
				window.minimizeOnFocusLoss;
				window.dropTarget;
				window.nativeHandle;
				window.preciseMouseWheel;
			});

			other.close();
		});
	}

	// A tray icon that was closed takes no icon, tooltip or menu, and closes again without effect
	public function testATrayIconThatWasClosedDoesNothing():Void
	{
		inChild("testATrayIconThatWasClosedDoesNothing", function()
		{
			if (!lime.ui.TrayIcon.isSupported)
			{
				trace("Tray icons are not supported here, so closed ones were not misused");
				return;
			}

			var image = new Image(null, 0, 0, 16, 16, 0xFF00FF00);
			var menu = new lime.ui.Menu();
			menu.add(new lime.ui.MenuItem("Item"));
			var tray = new lime.ui.TrayIcon(image, "DesktopMisuseTest");

			attempt("close()", function() tray.close());
			attempt("close() again", function() tray.close());
			attempt("icon = an image", function() tray.icon = image);
			attempt("icon = null", function() tray.icon = null);
			attempt("tooltip = some text", function() tray.tooltip = "closed");
			attempt("menu = a menu", function() tray.menu = menu);
			attempt("menu = null", function() tray.menu = null);
		});
	}

	// A web view that closed loads nothing, runs nothing and closes again without effect
	public function testAWebViewThatClosedDoesNothing():Void
	{
		inChild("testAWebViewThatClosedDoesNothing", function()
		{
			if (!lime.ui.WebView.isSupported)
			{
				trace("Web views are not supported here, so closed ones were not misused");
				return;
			}

			var view = new lime.ui.WebView(Application.current.window, {width: 100, height: 100, hidden: true});
			attempt("close()", function() view.close());
			attempt("close() again", function() view.close());
			attempt("load()", function() view.load("about:blank"));
			attempt("loadHTML()", function() view.loadHTML("<p>closed</p>"));
			attempt("postMessage()", function() view.postMessage("closed"));
			attempt("addInitScript()", function() view.addInitScript("1"));
			attempt("move()", function() view.move(5, 5));
			attempt("resize()", function() view.resize(50, 50));
			attempt("focus()", function() view.focus());
			attempt("reload()", function() view.reload());
			attempt("stop()", function() view.stop());
			attempt("goBack()", function() view.goBack());
			attempt("goForward()", function() view.goForward());
			attempt("evaluateJavaScript()", function() view.evaluateJavaScript("1"));
			attempt("capture()", function() view.capture());
			attempt("printToPDF()", function() view.printToPDF(haxe.io.Path.join([temporaryFolder(), "lime-closed-view.pdf"])));
		});
	}

	// setData() takes Dynamic, so code that passes one path for FILE_LIST, or text for IMAGE, compiles. It should
	// refuse that and leave the clipboard working. setData() kept the item before encoding it, and encoding read it
	// as the type its format names, so it threw, and every later setData(), of any format, wrote the bad item again
	// with its own and threw too, until clear() (#2728)
	public function testClipboardDataOfTheWrongTypeIsRefusedAndLeavesTheClipboardWorking():Void
	{
		inChild("testClipboardDataOfTheWrongTypeIsRefusedAndLeavesTheClipboardWorking", function()
		{
			var text = Clipboard.text;
			attempt("clear()", function() Clipboard.clear());

			expect("setData(IMAGE, some text)", false, function() return Clipboard.setData(ClipboardFormat.IMAGE, "not an image"));
			expect("setData(HTML, some HTML) after it", true, function() return Clipboard.setData(ClipboardFormat.HTML, "<b>after</b>"));
			expect("the HTML set after it", "<b>after</b>", function() return Clipboard.getData(ClipboardFormat.HTML));

			attempt("clear()", function() Clipboard.clear());
			expect("setData(FILE_LIST, one path)", false, function() return Clipboard.setData(ClipboardFormat.FILE_LIST, temporaryFolder()));
			expect("setData(URL, a URL) after it", true, function() return Clipboard.setData(ClipboardFormat.URL, "https://example.com/"));

			attempt("clear()", function() Clipboard.clear());
			expect("setData(FILE_LIST, [null])", false, function() return Clipboard.setData(ClipboardFormat.FILE_LIST, [null]));
			expect("setData(HTML, some HTML) after it", true, function() return Clipboard.setData(ClipboardFormat.HTML, "<i>after</i>"));

			// A drag out's data is encoded as the clipboard's is
			expect("DragData.setData(IMAGE, some text)", false, function() return new lime.ui.DragData().setData(ClipboardFormat.IMAGE, "not an image"));

			attempt("clear()", function() Clipboard.clear());
			attempt("getData() of a format that isn't one", function() Clipboard.getData(cast 99));
			attempt("hasFormat() of a format that isn't one", function() Clipboard.hasFormat(cast 99));
			attempt("setData() of a format that isn't one", function() Clipboard.setData(cast 99, "nothing"));
			expect("setData(HTML, some HTML) after it", true, function() return Clipboard.setData(ClipboardFormat.HTML, "<u>after</u>"));

			attempt("clear()", function() Clipboard.clear());
			if (text != null) Clipboard.text = text;
		});
	}

	// Helpers

	/** Runs `call`, which should throw nothing, saying first what it tries **/
	private function attempt(what:String, call:Void->Void):Void
	{
		Sys.println("trying " + what);
		try
		{
			call();
		}
		catch (e:Dynamic)
		{
			failures.push(what + " threw " + Std.string(e));
		}
	}

	/** Runs `call`, which should give `expected` and throw nothing **/
	private function expect<T>(what:String, expected:T, call:Void->T):Void
	{
		Sys.println("trying " + what);
		try
		{
			var result = call();
			if (result != expected) failures.push(what + " gave " + Std.string(result) + ", not " + Std.string(expected));
		}
		catch (e:Dynamic)
		{
			failures.push(what + " threw " + Std.string(e));
		}
	}

	/**
		Runs `body` in a copy of the application, and there asserts that it noted no failure. On HashLink, whose
		copies show a dialog when they crash, in the run itself
	**/
	private function inChild(test:String, body:Void->Void):Void
	{
		#if (target.threaded && !hl)
		if (!TestChild.isChild())
		{
			var result = TestChild.run(test);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}
		#end

		failures = [];
		body();
		Assert.equals(0, failures.length, failures.join("; "));
	}

	private static function temporaryFolder():String
	{
		var folder = Sys.getEnv("TEMP");
		if (folder == null || folder == "") folder = Sys.getEnv("TMPDIR");
		if (folder == null || folder == "") folder = "/tmp";
		return folder;
	}
	#else
	public function new()
	{
		super();
	}

	public function testMisuseIsDesktopOnly():Void
	{
		Assert.pass();
	}
	#end
}
