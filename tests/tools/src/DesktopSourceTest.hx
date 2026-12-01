import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the SDL backend's sources do where a run here can't show it: code that runs in a finalizer, on whichever
	thread the collector runs on; macOS, X11, iOS and WebAssembly paths; events that need hardware or a display to be
	plugged in; and docs that have to say what a platform does.

	Code is read without its comments, so a fix that leaves a comment saying why doesn't fail its own test. Only the
	docs checks read comments.
**/
class DesktopSourceTest extends Test
{
	public function new()
	{
		super();
	}

	// A collected window's handle is deleted by its finalizer, and SDLWindow's destructor unregistered the window
	// from the application there, erasing it from the window list the loop iterates and re-applying the loop's
	// settings from the collector's thread (#2625). The destructor leaves the application's state to the main thread,
	// either by queueing the window for it, or by calling UnregisterWindow where that changes the list under a lock
	// and leaves the loop's settings to be applied again on the main thread
	public function testAWindowsDestructorLeavesTheApplicationsStateAlone():Void
	{
		var source = code(read("project/src/backend/sdl/SDLWindow.cpp"));
		var body = bodyOf(source, "SDLWindow::~SDLWindow");
		Assert.notNull(body, "SDLWindow.cpp has no destructor");
		if (body == null) return;

		var calls = callsIn(body, ["UnregisterWindow", "UpdateWindowsHidden", "RefreshVSyncState"]);

		if (calls.join(", ") == "UnregisterWindow")
		{
			var unregister = bodyOf(code(read("project/src/backend/sdl/SDLApplication.cpp")), "void SDLApplication::UnregisterWindow");
			if (unregister != null && ~/lock|mutex/i.match(unregister) && callsIn(unregister, ["UpdateWindowsHidden", "RefreshVSyncState"]).length == 0)
			{
				calls = [];
			}
		}

		// A finalizer that only queues the window leaves the destructor to the main thread
		var finalizer = bodyOf(code(read("project/src/ExternalInterface.cpp")), "void gc_window (value handle)");
		if (finalizer != null && finalizer.indexOf("QueueWindowDeletion") > -1 && finalizer.indexOf("delete window") == -1
			|| finalizer != null && ~/#ifdef LIME_SDL\s+QueueWindowDeletion/.match(finalizer))
		{
			calls = [];
		}

		Assert.equals("", calls.join(", "), "SDLWindow's destructor, which a finalizer runs, calls " + calls.join(", "));
	}

	// Under Windows high DPI, display modes are in pixels while bounds and window sizes are in points, and the docs
	// gave no unit for either, so a window sized from currentMode was too large by the display's scale (#2622). The
	// docs say which unit each is in. The issue also allows giving the modes in points, and that fix says so in the
	// docs too
	public function testDisplaySizesSayTheirUnits():Void
	{
		var display = read("src/lime/system/Display.hx");
		var mode = read("src/lime/system/DisplayMode.hx");

		Assert.isTrue(~/points|pixels/i.match(docBefore(display, "public var bounds")), "Display.bounds doesn't say whether it is in points or pixels");
		Assert.isTrue(~/points|pixels/i.match(docBefore(mode, "public var width")), "DisplayMode.width doesn't say whether it is in points or pixels");
		Assert.isTrue(~/points|pixels/i.match(docBefore(mode, "public var height")), "DisplayMode.height doesn't say whether it is in points or pixels");
	}

	// SDL 2's Cocoa backend reads the displays once, so after one is unplugged SDL still counts it while NSScreen no
	// longer has it, and GetSafeAreaInsets read [NSScreen screens] at that index unchecked, which raised
	// NSRangeException and ended the application (#2583). The index is checked against NSScreen's count, or the
	// screen is found another way, as by its CGDirectDisplayID, with no index into the list
	public function testMacOSSafeAreaInsetsCheckTheScreenIndex():Void
	{
		var body = bodyOf(code(read("project/src/system/Display.mm")), "void Display::GetSafeAreaInsets");
		Assert.notNull(body, "Display.mm has no GetSafeAreaInsets");
		if (body == null) return;

		var lookup = body.indexOf("objectAtIndex");
		Assert.isTrue(lookup == -1 || ~/screens\]\s*count|\.count|count\]/.match(body.substring(0, lookup)),
			"GetSafeAreaInsets reads [NSScreen screens] by index with no check of its count");
	}

	// Display.onConnect, onDisconnect and onMove say they are dispatched on native desktop targets, and SDL 2 never
	// sends display events on macOS, so on macOS they never were (#2583). Lime follows the screens there itself, in
	// any of its Objective-C sources, or the docs say macOS doesn't dispatch them
	public function testMacOSDisplayEventsAreSentOrDocumentedAsNot():Void
	{
		var followed = false;
		for (source in sources(Path.combine(LimeRepo.path(), "project/src"), ".mm"))
		{
			if (~/NSApplicationDidChangeScreenParametersNotification|CGDisplayRegisterReconfigurationCallback/.match(code(source))) followed = true;
		}

		var display = read("src/lime/system/Display.hx");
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
		var body = bodyOf(code(read("project/src/backend/sdl/SDLMenu.cpp")), "static void FinishDrag (int id, int action) {", true);
		Assert.notNull(body, "SDLMenu.cpp has no FinishDrag that does anything");
		if (body == null) return;

		Assert.isFalse(body.indexOf("SDL_MOUSEBUTTONUP") > -1 && body.indexOf("SDL_PushEvent") > -1,
			"FinishDrag pushes the left button's release onto the event queue, which leaves SDL holding the button as down");
	}

	// Display.onConnect was dispatched with the display at the event's index, looked up when Lime handled the event,
	// and by then a display that disconnected in the same refresh had moved the new one down, so the event was dropped
	// or named another display (#2550). Either the native side reads the display when SDL queues the event and hands
	// on what it read, or the Haxe side doesn't look the display up by the event's index
	public function testAConnectedDisplayIsNotLookedUpByALateIndex():Void
	{
		var haxe = code(read("src/lime/_internal/backend/native/NativeApplication.hx"));
		var start = haxe.indexOf("case DISPLAY_CONNECT:");
		Assert.isTrue(start > -1, "NativeApplication.hx has no DISPLAY_CONNECT case");
		if (start < 0) return;

		var next = haxe.indexOf("case ", start + 5);
		var handler = haxe.substring(start, next > -1 ? next : haxe.length);
		var lookedUpByIndex = ~/System\.getDisplay\(\s*(display|orientationEventInfo\.display)\s*\)/.match(handler);

		var native = code(read("project/src/backend/sdl/SDLApplication.cpp"));
		var connected = native.indexOf("case SDL_DISPLAYEVENT_CONNECTED:");
		var end = connected > -1 ? native.indexOf("break;", connected) : -1;
		var indexCopied = connected > -1
			&& ~/orientationEvent\.display\s*=\s*event->display\.display\s*;/.match(native.substring(connected, end > -1 ? end : native.length));

		Assert.isFalse(lookedUpByIndex && indexCopied, "Display.onConnect is dispatched with System.getDisplay() of the event's index, "
			+ "which SDLApplication copies from SDL's event unchanged, and which a display disconnecting in the same refresh has moved");
	}

	// The custom cursor is documented per window, but SDLWindow keeps one for the process, freeing the last one
	// whichever window set it, and NativeWindow skips a cursor that matches its own window's cache, though another
	// window has changed the one shown since (#2567). Either the cursor is one per window natively, or the docs say
	// it is the application's and every set reaches SDL
	public function testTheCustomCursorIsOnePerWindowOrDocumentedAsTheApplications():Void
	{
		var window = read("src/lime/ui/Window.hx");
		var native = code(read("src/lime/_internal/backend/native/NativeWindow.hx"));
		var sdl = code(read("project/src/backend/sdl/SDLWindow.cpp"));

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
	// nothing to say so (#2601). SDL has HIDAPI on desktop, with the flag kept to the other platforms by its own
	// condition or a section's, or the docs say where these work
	public function testGamepadSensorsAndLightsHaveADriverOrSayWhereTheyWork():Void
	{
		var files = ~/<!--[\s\S]*?-->/g.replace(read("project/lib/sdl-files.xml"), "");
		var gamepad = read("src/lime/ui/Gamepad.hx");

		var flag = ~/<compilerflag value="-DSDL_HIDAPI_DISABLED"[^>]*>/;
		var offEverywhere = flag.match(files) && !~/(if|unless)=/.match(flag.matched(0))
			&& !inAConditionalSection(files.substring(0, flag.matchedPos().pos));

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
	// without the template. The issue also allows the fix in OpenFL's template, which this test can't see, so it holds
	// Lime to doing both itself
	public function testHighDPIAndTheFirstWindowsCheckDoNotNeedLimesTemplate():Void
	{
		var setsHighDPI = false;
		var checksWindow = false;

		for (source in sources(Path.combine(LimeRepo.path(), "src/lime"), ".hx"))
		{
			source = code(source);
			// The flag set outside the template, a define the tools pass, or the native call made without the flag
			if (~/__allowHighDPI\s*=\s*true/.match(source) || ~/#(if|elseif)[^\n]*allow_?high_?dpi/i.match(source)) setsHighDPI = true;
			for (line in source.split("\n"))
			{
				if (~/lime_application_allow_high_dpi\(\)\s*;/.match(line) && line.indexOf("__allowHighDPI") < 0) setsHighDPI = true;
			}
			if (~/Could not create (a |the )?(first )?window/i.match(source)) checksWindow = true;
		}

		Assert.isTrue(setsHighDPI, "only templates/haxe/ApplicationMain.hx makes a Windows process DPI aware for allowHighDPI");
		Assert.isTrue(checksWindow, "only templates/haxe/ApplicationMain.hx reports a first window that could not be made");
	}

	// On Windows, doDragDrop runs OLE's own message loop until the drag ends, and Lime never gave native-desktop the
	// modal callback its drag source calls meanwhile, so no update, render or timer ran for the whole drag, and the
	// docs didn't say so (#2617). Lime sets the callback, with the menus or with its modal loop code, and the docs say
	// what doDragDrop does on Windows
	public function testADragOnWindowsKeepsTheFrameLoopAndIsDocumented():Void
	{
		var native = code(read("project/src/backend/sdl/SDLMenu.cpp")) + code(read("project/src/backend/sdl/SDLApplication.cpp"));
		var window = read("src/lime/ui/Window.hx");

		// native-desktop's Menu::SetModalCallback, not Lime's own SetModalCallbacks for its live resize
		Assert.isTrue(callsIn(native, ["SetModalCallback"]).length > 0, "Lime gives native-desktop no modal callback, so frames stop for a drag on Windows");
		Assert.isTrue(~/Windows/.match(docBefore(window, "public function doDragDrop")), "Window.doDragDrop doesn't say what it does on Windows");
	}

	// On iOS, tvOS and WebAssembly the display calls for each update, at a time that jitters around the refresh, and
	// the frame gate was exact, so a capped frame due on a refresh was missed by a callback a fraction of a
	// millisecond early, and frames came a refresh late and then early (#2615). The gate allows some slack there
	public function testTheDisplayDrivenFrameGateHasSlack():Void
	{
		var source = code(read("project/src/backend/sdl/SDLApplication.cpp"));
		var gate = bodyOf(source, "bool SDLApplication::IsFrameDue");
		Assert.notNull(gate, "SDLApplication.cpp has no IsFrameDue");
		if (gate == null) return;

		var exact = ~/return\s*\(?\s*now\s*>=\s*nextUpdate\s*\)?\s*;/.match(gate) && !~/slack|tolerance|margin|epsilon|leeway/i.match(gate);
		var slackAtCall = ~/IsFrameDue\s*\(\s*currentUpdate\s*\+/.match(source);
		Assert.isFalse(exact && !slackAtCall, "IsFrameDue is now >= nextUpdate with no slack, also where the display calls for each update");
	}

	// On Windows a window message handled during the buffer swap runs RunPendingModalFrame, and the swap set the
	// event wait's flag, which is what that checks, so a window event then could draw a whole frame inside the
	// current one (#2619). The swap is marked apart from the wait, or the modal frame path knows a frame is under way.
	// What a frame in progress is called is the fix's to choose, so the names here are only the likely ones, and the
	// fix session adds its own if it picks another
	public function testAMessageDuringTheSwapDrawsNoFrameInsideTheCurrentOne():Void
	{
		var source = code(read("project/src/backend/sdl/SDLApplication.cpp"));
		var swap = bodyOf(source, "void SDLApplication::EnterSwapBlocking");
		var modal = bodyOf(source, "void SDLApplication::RunPendingModalFrame");
		var pump = bodyOf(source, "void SDLApplication::PumpOneFrameFromWatch");
		Assert.isTrue(swap != null && modal != null, "SDLApplication.cpp has no EnterSwapBlocking or RunPendingModalFrame");
		if (swap == null || modal == null) return;

		var frameNames = ~/inFrame|frameInProgress|frameDepth|dispatchingFrame|inSwap|swapping|swapInProgress|rendering|inRender|renderDepth|inUpdate|updating/i;
		var swapIsAWait = swap.indexOf("s_waitEventBlocking") > -1;
		var knowsTheFrame = frameNames.match(modal) || (pump != null && frameNames.match(pump));
		Assert.isFalse(swapIsAWait && !knowsTheFrame,
			"a swap sets the event wait's flag, and RunPendingModalFrame checks nothing else, so a message during the swap can draw a frame inside the current one");
	}

	// On 64-bit Android from Android 11 a heap address carries a tag in its top byte, which #2495 stopped turning off
	// for Lime's applications, and a double can't hold such an address, so #2495 gives one to Haxe as a DataPointer,
	// with DataPointerFromAddress, and Cairo reads it back with DataPointerToAddress. The pixels a software window's
	// ContextLock gives NativeWindow for its Cairo surface were still a plain number, rounded by a few kilobytes, which
	// Cairo then read as an encoded DataPointer, so a window with hardware off was handed a wild address for its pixels
	// on a 64-bit Android device
	public function testASoftwareWindowsPixelsAreGivenAsADataPointer():Void
	{
		var source = code(read("project/src/backend/sdl/SDLWindow.cpp"));
		var lock = bodyOf(source, "SDLWindow::ContextLock");
		Assert.notNull(lock, "SDLWindow.cpp has no ContextLock");
		if (lock == null) return;

		Assert.isTrue(lock.indexOf("pixels") > -1, "ContextLock gives no pixels");
		var plain = ~/DataPointerFromAddress\s*\(\s*\(\s*uintptr_t\s*\)\s*pixels\s*\)/g.replace(lock, "");
		Assert.isFalse(~/\(\s*uintptr_t\s*\)\s*pixels/.match(plain),
			"ContextLock gives a software window's pixels as a plain number, which rounds an address Android has tagged, where Cairo reads them as a DataPointer");
	}

	// On iOS and tvOS a new window is checked for OpenGL ES 3 by making a context for it, which was never deleted. UIKit
	// gives each context a view of its own with renderbuffers the size of the screen, which stayed for the life of the
	// application, and the window's own context, made while the check's was current, shared with it. The check's
	// context is deleted, or kept as the window's own (#2734)
	public function testTheIOSOpenGLES3CheckLeavesNoContextBehind():Void
	{
		var source = code(read("project/src/backend/sdl/SDLWindow.cpp"));
		var check:String = null;
		var section = ~/#if\s+defined\s*\(\s*IPHONE\s*\)\s*\|\|\s*defined\s*\(\s*APPLETV\s*\)([\s\S]*?)#endif/;
		var rest = source;

		while (section.match(rest))
		{
			if (section.matched(1).indexOf("SDL_GL_CreateContext") > -1)
			{
				check = section.matched(1);
				break;
			}

			rest = section.matchedRight();
		}

		Assert.notNull(check, "SDLWindow.cpp makes no OpenGL context for iOS and tvOS in a section of their own");
		if (check == null) return;

		var kept = ~/(^|[^A-Za-z0-9_])context\s*=\s*SDL_GL_CreateContext\s*\(/.match(check);
		Assert.isTrue(kept || check.indexOf("SDL_GL_DeleteContext") > -1,
			"the iOS and tvOS OpenGL ES 3 check makes a context that nothing deletes or keeps, with its view and renderbuffers");
	}

	private static function read(path:String):String
	{
		return File.getContent(Path.combine(LimeRepo.path(), path));
	}

	/**
		`text` without its line and block comments, each block left as a space, so a comment that names a call isn't
		read as the call. Strings and characters are kept whole, with anything inside them that looks like a comment.
	**/
	private static function code(text:String):String
	{
		var out = new StringBuf();
		var length = text.length;
		var i = 0;

		while (i < length)
		{
			var char = text.charAt(i);
			var next = i + 1 < length ? text.charAt(i + 1) : "";

			if (char == "/" && next == "/")
			{
				while (i < length && text.charAt(i) != "\n") i++;
			}
			else if (char == "/" && next == "*")
			{
				var end = text.indexOf("*/", i + 2);
				i = end < 0 ? length : end + 2;
				out.add(" ");
			}
			else if (char == "\"" || char == "'")
			{
				var start = i++;
				while (i < length && text.charAt(i) != char && text.charAt(i) != "\n")
				{
					if (text.charAt(i) == "\\") i++;
					i++;
				}
				i++;
				out.add(text.substring(start, i));
			}
			else
			{
				out.add(char);
				i++;
			}
		}

		return out.toString();
	}

	/** Which of `names` `body` calls directly, by that name and not as part of a longer one **/
	private static function callsIn(body:String, names:Array<String>):Array<String>
	{
		return [
			for (name in names)
				if (new EReg("(^|[^A-Za-z0-9_])" + name + "\\s*\\(", "").match(body)) name
		];
	}

	/** Whether the end of `before`, an XML file's text, is inside a `<section>` with an `if` or `unless` **/
	private static function inAConditionalSection(before:String):Bool
	{
		var open:Array<Bool> = [];
		var tag = ~/<(\/?)section\b([^>]*)>/;
		var rest = before;

		while (tag.match(rest))
		{
			if (tag.matched(1) == "/") open.pop();
			else if (!StringTools.endsWith(StringTools.trim(tag.matched(2)), "/")) open.push(~/(if|unless)=/.match(tag.matched(2)));
			rest = tag.matchedRight();
		}

		return open.indexOf(true) > -1;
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

	/** The text of every file under `path` whose name ends with `extension` **/
	private static function sources(path:String, extension:String):Array<String>
	{
		var found = [];
		for (name in sys.FileSystem.readDirectory(path))
		{
			var child = Path.combine(path, name);
			if (sys.FileSystem.isDirectory(child)) found = found.concat(sources(child, extension));
			else if (StringTools.endsWith(name, extension)) found.push(File.getContent(child));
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
