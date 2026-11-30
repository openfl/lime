import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the SDL backend's sources do where a run can't show it reliably: code that runs in a finalizer, on whichever
	thread the collector runs on.
**/
class DesktopSourceTest extends Test
{
	public function new()
	{
		super();
	}

	// A collected window's handle is deleted by its finalizer, and SDLWindow's destructor unregistered the window
	// from the application there, erasing it from the window list the loop iterates and re-applying the loop's
	// settings from the collector's thread (#2625). The destructor leaves the application's state to the main thread
	public function testAWindowsDestructorLeavesTheApplicationsStateAlone():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/backend/sdl/SDLWindow.cpp"));
		var start = source.indexOf("SDLWindow::~SDLWindow");
		Assert.isTrue(start > -1, "SDLWindow.cpp has no destructor");
		if (start < 0) return;

		// The body, to its matching brace
		var open = source.indexOf("{", start);
		var depth = 0;
		var end = open;
		for (i in open...source.length)
		{
			var char = source.charAt(i);
			if (char == "{") depth++;
			else if (char == "}" && --depth == 0)
			{
				end = i;
				break;
			}
		}

		var body = source.substring(open, end);
		var calls = [for (name in ["UnregisterWindow", "UpdateWindowsHidden", "RefreshVSyncState"]) if (body.indexOf(name) > -1) name];
		Assert.equals("", calls.join(", "), "SDLWindow's destructor, which a finalizer runs, calls " + calls.join(", "));
	}

	// Under Windows high DPI, display modes are in pixels while bounds and window sizes are in points, and the docs
	// gave no unit for either, so a window sized from currentMode was too large by the display's scale (#2622). The
	// docs say which unit each is in
	public function testDisplaySizesSayTheirUnits():Void
	{
		var display = File.getContent(Path.combine(LimeRepo.path(), "src/lime/system/Display.hx"));
		var mode = File.getContent(Path.combine(LimeRepo.path(), "src/lime/system/DisplayMode.hx"));

		Assert.isTrue(~/points|pixels/i.match(docBefore(display, "public var bounds")), "Display.bounds doesn't say whether it is in points or pixels");
		Assert.isTrue(~/points|pixels/i.match(docBefore(mode, "public var width")), "DisplayMode.width doesn't say whether it is in points or pixels");
		Assert.isTrue(~/points|pixels/i.match(docBefore(mode, "public var height")), "DisplayMode.height doesn't say whether it is in points or pixels");
	}

	/** The doc comment just before `declaration`, or "" **/
	private static function docBefore(source:String, declaration:String):String
	{
		var at = source.indexOf(declaration);
		if (at < 0) return "";
		var before = source.substring(0, at);
		var end = before.lastIndexOf("*/");
		var start = before.lastIndexOf("/**");
		// Only a comment that ends just before the declaration
		return (start > -1 && end > start && StringTools.trim(before.substring(end + 2)) == "") ? before.substring(start, end) : "";
	}
}
