import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the SDL backend's sources do where a run here can't show it: code that runs in a finalizer, on whichever
	thread the collector runs on; macOS, X11, iOS and WebAssembly paths; events that need hardware or a display to be
	plugged in; and docs that have to say what a platform does.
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
		var body = bodyOf(source, "SDLWindow::~SDLWindow");
		Assert.notNull(body, "SDLWindow.cpp has no destructor");
		if (body == null) return;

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

	// SDL 2's Cocoa backend reads the displays once, so after one is unplugged SDL still counts it while NSScreen no
	// longer has it, and GetSafeAreaInsets read [NSScreen screens] at that index unchecked, which raised
	// NSRangeException and ended the application (#2583). The index is checked against NSScreen's count
	public function testMacOSSafeAreaInsetsCheckTheScreenIndex():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/system/Display.mm"));
		var lookup = source.indexOf("objectAtIndex");
		Assert.isTrue(lookup == -1 || ~/screens\]\s*count|\.count|count\]/.match(source.substring(0, lookup)),
			"GetSafeAreaInsets reads [NSScreen screens] by index with no check of its count");
	}

	// Display.onConnect, onDisconnect and onMove say they are dispatched on native desktop targets, and SDL 2 never
	// sends display events on macOS, so on macOS they never were (#2583). Lime follows the screens there itself, or
	// the docs say macOS doesn't dispatch them
	public function testMacOSDisplayEventsAreSentOrDocumentedAsNot():Void
	{
		var native = File.getContent(Path.combine(LimeRepo.path(), "project/src/system/Display.mm"));
		var followed = ~/NSApplicationDidChangeScreenParametersNotification|CGDisplayRegisterReconfigurationCallback/.match(native);
		var display = File.getContent(Path.combine(LimeRepo.path(), "src/lime/system/Display.hx"));
		var documented = true;

		for (event in ["onConnect", "onDisconnect", "onMove"])
		{
			if (!~/mac/i.match(docBefore(display, "public static var " + event))) documented = false;
		}

		Assert.isTrue(followed || documented, "macOS dispatches no display events, and Display.onConnect, onDisconnect and onMove don't say so");
	}

	// On macOS and X11 the system takes the button's release for a drag, and FinishDrag made up for it by pushing an
	// SDL_MOUSEBUTTONUP onto the queue. That gives Lime its onMouseUp but leaves SDL holding the button as down, so
	// SDL dropped the next press as no change (#2547). The release reaches SDL's own button state
	public function testTheReleaseAfterADragReachesSDLsButtonState():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/backend/sdl/SDLMenu.cpp"));
		var body = bodyOf(source, "static void FinishDrag (int id, int action) {", true);
		Assert.notNull(body, "SDLMenu.cpp has no FinishDrag that does anything");
		if (body == null) return;

		Assert.isFalse(body.indexOf("SDL_MOUSEBUTTONUP") > -1 && body.indexOf("SDL_PushEvent") > -1,
			"FinishDrag pushes the left button's release onto the event queue, which leaves SDL holding the button as down");
	}

	// Display.onConnect was dispatched with the display at the event's index, looked up when Lime handled the event,
	// and by then a display that disconnected in the same refresh had moved the new one down, so the event was dropped
	// or named another display (#2550). The display is not found by an index read after SDL may have changed its list
	public function testAConnectedDisplayIsNotLookedUpByALateIndex():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "src/lime/_internal/backend/native/NativeApplication.hx"));
		var start = source.indexOf("case DISPLAY_CONNECT:");
		Assert.isTrue(start > -1, "NativeApplication.hx has no DISPLAY_CONNECT case");
		if (start < 0) return;

		var next = source.indexOf("case ", start + 5);
		var handler = source.substring(start, next > -1 ? next : source.length);
		Assert.isFalse(~/System\.getDisplay\(\s*display\s*\)/.match(handler),
			"Display.onConnect is dispatched with System.getDisplay() of the event's index, which a display disconnecting in the same refresh has moved");
	}

	// The custom cursor is documented per window, but SDLWindow keeps one for the process, freeing the last one
	// whichever window set it, and NativeWindow skips a cursor that matches its own window's cache, though another
	// window has changed the one shown since (#2567). Either the cursor is one per window natively, or the docs say
	// it is the application's and every set reaches SDL
	public function testTheCustomCursorIsOnePerWindowOrDocumentedAsTheApplications():Void
	{
		var window = File.getContent(Path.combine(LimeRepo.path(), "src/lime/ui/Window.hx"));
		var native = File.getContent(Path.combine(LimeRepo.path(), "src/lime/_internal/backend/native/NativeWindow.hx"));
		var sdl = File.getContent(Path.combine(LimeRepo.path(), "project/src/backend/sdl/SDLWindow.cpp"));

		var documentedPerWindow = ~/this window|set here/.match(docBefore(window, "public function setCustomCursor"));
		var oneForTheProcess = sdl.indexOf("SDLCursor::customCursor") > -1;
		var setCursor = bodyOf(native, "public function setCursor(value:MouseCursor)");
		var cached = setCursor != null && ~/if\s*\(\s*cursor\s*!=\s*value\s*\)/.match(setCursor);

		Assert.isFalse(documentedPerWindow && oneForTheProcess,
			"Window.setCustomCursor says it shows the image over this window, and SDLWindow keeps one custom cursor for the process");
		Assert.isFalse(oneForTheProcess && cached,
			"NativeWindow.setCursor skips a cursor that matches its window's last one, though the cursor shown is one for the process");
	}

	// Lime builds SDL with SDL_HIDAPI_DISABLED everywhere, and the drivers left on Windows and macOS have no sensors,
	// touchpads, lights or trigger rumble, so the 8.4 gamepad features can't work on a real controller there, with
	// nothing to say so (#2601). SDL has HIDAPI on desktop, or the docs say where these work
	public function testGamepadSensorsAndLightsHaveADriverOrSayWhereTheyWork():Void
	{
		var files = File.getContent(Path.combine(LimeRepo.path(), "project/lib/sdl-files.xml"));
		var gamepad = File.getContent(Path.combine(LimeRepo.path(), "src/lime/ui/Gamepad.hx"));

		var flag = ~/<compilerflag value="-DSDL_HIDAPI_DISABLED"[^>]*>/;
		var offEverywhere = flag.match(files) && !~/(if|unless)=/.match(flag.matched(0));

		var undocumented = [];
		for (name in ["setSensorEnabled", "setLED", "rumbleTriggers", "hasSensor", "hasLED", "hasTriggerRumble"])
		{
			if (!~/HIDAPI|Windows|macOS|platform|driver/.match(docBefore(gamepad, "public function " + name))) undocumented.push(name);
		}

		Assert.isFalse(offEverywhere && undocumented.length > 0, "SDL is built without HIDAPI on every platform, and Gamepad's "
			+ undocumented.join(", ") + " don't say on which platforms or drivers they work");
	}

	// allowHighDPI on Windows and the report of a first window that can't be made were set up by Lime's own
	// ApplicationMain template only, so OpenFL's template, or any project's own, got neither (#2606). Lime does both
	// without the template
	public function testHighDPIAndTheFirstWindowsCheckDoNotNeedLimesTemplate():Void
	{
		var setsHighDPI = false;
		var checksWindow = false;

		for (source in sources(Path.combine(LimeRepo.path(), "src/lime")))
		{
			// The flag set outside the template, a define the tools pass, or the native call made without the flag
			if (~/__allowHighDPI\s*=\s*true/.match(source) || ~/#(if|elseif)[^\n]*allow_?high_?dpi/i.match(source)) setsHighDPI = true;
			for (line in source.split("\n"))
			{
				if (~/lime_application_allow_high_dpi\(\)\s*;/.match(line) && line.indexOf("__allowHighDPI") < 0) setsHighDPI = true;
			}
			if (source.indexOf("Could not create a window") > -1) checksWindow = true;
		}

		Assert.isTrue(setsHighDPI, "only templates/haxe/ApplicationMain.hx makes a Windows process DPI aware for allowHighDPI");
		Assert.isTrue(checksWindow, "only templates/haxe/ApplicationMain.hx reports a first window that could not be made");
	}

	// On Windows, doDragDrop runs OLE's own message loop until the drag ends, and Lime never gave native-desktop the
	// modal callback its drag source calls meanwhile, so no update, render or timer ran for the whole drag, and the
	// docs didn't say so (#2617). Lime sets the callback, and the docs say what doDragDrop does on Windows
	public function testADragOnWindowsKeepsTheFrameLoopAndIsDocumented():Void
	{
		var menu = File.getContent(Path.combine(LimeRepo.path(), "project/src/backend/sdl/SDLMenu.cpp"));
		var window = File.getContent(Path.combine(LimeRepo.path(), "src/lime/ui/Window.hx"));

		Assert.isTrue(menu.indexOf("SetModalCallback") > -1, "Lime gives native-desktop no modal callback, so frames stop for a drag on Windows");
		Assert.isTrue(~/Windows/.match(docBefore(window, "public function doDragDrop")), "Window.doDragDrop doesn't say what it does on Windows");
	}

	// On iOS, tvOS and WebAssembly the display calls for each update, at a time that jitters around the refresh, and
	// the frame gate was exact, so a capped frame due on a refresh was missed by a callback a fraction of a
	// millisecond early, and frames came a refresh late and then early (#2615). The gate allows some slack there
	public function testTheDisplayDrivenFrameGateHasSlack():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/backend/sdl/SDLApplication.cpp"));
		var gate = bodyOf(source, "bool SDLApplication::IsFrameDue");
		Assert.notNull(gate, "SDLApplication.cpp has no IsFrameDue");
		if (gate == null) return;

		var exact = ~/return\s*\(?\s*now\s*>=\s*nextUpdate\s*\)?\s*;/.match(gate) && !~/slack/i.match(gate);
		var slackAtCall = ~/IsFrameDue\s*\(\s*currentUpdate\s*\+/.match(source);
		Assert.isFalse(exact && !slackAtCall, "IsFrameDue is now >= nextUpdate with no slack, also where the display calls for each update");
	}

	// On Windows a window message handled during the buffer swap runs RunPendingModalFrame, and the swap set the
	// event wait's flag, which is what that checks, so a window event then could draw a whole frame inside the
	// current one (#2619). The swap is marked apart from the wait, or the modal frame path knows a frame is under way
	public function testAMessageDuringTheSwapDrawsNoFrameInsideTheCurrentOne():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "project/src/backend/sdl/SDLApplication.cpp"));
		var swap = bodyOf(source, "void SDLApplication::EnterSwapBlocking");
		var modal = bodyOf(source, "void SDLApplication::RunPendingModalFrame");
		Assert.isTrue(swap != null && modal != null, "SDLApplication.cpp has no EnterSwapBlocking or RunPendingModalFrame");
		if (swap == null || modal == null) return;

		var swapIsAWait = swap.indexOf("s_waitEventBlocking") > -1;
		var knowsTheFrame = ~/inFrame|frameInProgress|dispatchingFrame|inSwap|swapping|swapInProgress/i.match(modal);
		Assert.isFalse(swapIsAWait && !knowsTheFrame,
			"a swap sets the event wait's flag, and RunPendingModalFrame checks nothing else, so a message during the swap can draw a frame inside the current one");
	}

	/**
		The body of the function whose definition starts with `signature`, to its matching brace, or null. With
		`nonEmpty`, the first such definition whose body isn't `{}`.
	**/
	private static function bodyOf(source:String, signature:String, nonEmpty:Bool = false):String
	{
		var from = 0;
		while (true)
		{
			var start = source.indexOf(signature, from);
			if (start < 0) return null;

			var open = source.indexOf("{", start + signature.length - 1);
			if (open < 0) return null;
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

			var body = source.substring(open, end + 1);
			if (!nonEmpty || StringTools.trim(body.substring(1, body.length - 1)) != "") return body;
			from = end;
		}
	}

	/** The text of every .hx file under `path` **/
	private static function sources(path:String):Array<String>
	{
		var found = [];
		for (name in sys.FileSystem.readDirectory(path))
		{
			var child = Path.combine(path, name);
			if (sys.FileSystem.isDirectory(child)) found = found.concat(sources(child));
			else if (StringTools.endsWith(name, ".hx")) found.push(File.getContent(child));
		}
		return found;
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
