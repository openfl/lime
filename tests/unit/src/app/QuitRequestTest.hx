package app;

#if (lime_cffi && cpp && windows && !macro)
import lime.app.Application;
import lime.ui.Window;
#end
import utest.Assert;
import utest.Test;

/**
	A request to quit that the application did not make itself, such as Ctrl+C, asks each window to
	close, the application's own window first. A window whose `onClose` is canceled ends the request:
	the windows after it stay open and the application runs on. Where none is, every window closes
	once and `Application.onExit` follows.

	The request is made in a copy of the application started for it, as one that isn't canceled ends
	the application. Windows only, where the copy sends itself Ctrl+C, and on C++, which can.
**/
#if (lime_cffi && cpp && windows && !macro)
@:cppFileCode('
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <stdlib.h>

// The copy of the application has a console of its own, so Ctrl+C reaches no other process. It
// is made before SDL starts, as SDL handles Ctrl+C only where there was a console to hear it.
static bool lime_test_own_console ()
{
	const char *mode = getenv ("LIME_TEST_QUIT_REQUEST");
	if (!mode || !*mode) return false;

	HANDLE input = GetStdHandle (STD_INPUT_HANDLE);
	HANDLE output = GetStdHandle (STD_OUTPUT_HANDLE);
	HANDLE error = GetStdHandle (STD_ERROR_HANDLE);

	FreeConsole ();
	if (!AllocConsole ()) return false;

	HWND console = GetConsoleWindow ();
	if (console) ShowWindow (console, SW_HIDE);

	SetStdHandle (STD_INPUT_HANDLE, input);
	SetStdHandle (STD_OUTPUT_HANDLE, output);
	SetStdHandle (STD_ERROR_HANDLE, error);

	SetConsoleCtrlHandler (NULL, FALSE);
	return true;
}

static bool lime_test_has_console = lime_test_own_console ();

static bool lime_test_send_ctrl_c ()
{
	return lime_test_has_console && GenerateConsoleCtrlEvent (CTRL_C_EVENT, 0) != 0;
}
')
#end
class QuitRequestTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && cpp && windows && !macro)
	private static inline var CHILD = "LIME_TEST_QUIT_REQUEST";

	@:timeout(30000)
	public function testAQuitRequestEndsAtTheFirstWindowThatCancelsItsClose():Void
	{
		var lines = runChild("cancel");
		var first = lines.indexOf("quit") > -1 ? lines.slice(0, lines.indexOf("quit")) : lines;

		Assert.equals(1, count(first, "close main"), "the application's window was asked to close " + count(first, "close main") + " times by the first request: " + lines);

		var refused = find(lines, "refused ");
		Assert.equals("refused main=1 palette=0 open=2 exit=0", refused, "after the application's window canceled its close: " + lines);
	}

	@:timeout(30000)
	public function testAQuitRequestNoWindowCancelsClosesEveryWindowOnceThenExits():Void
	{
		var lines = runChild("close");
		var start = lines.indexOf("quit");

		Assert.isTrue(start > -1, "the second request was not made: " + lines);
		if (start < 0) return;

		var after = lines.slice(start + 1);
		Assert.same(["close main", "close palette", "exit"], after, "after a request no window canceled");
	}

	private static function runChild(mode:String):Array<String>
	{
		Sys.putEnv(CHILD, mode);
		var process = new sys.io.Process(Sys.programPath(), []);
		Sys.putEnv(CHILD, "");

		var output = process.stdout.readAll().toString();
		process.exitCode();
		process.close();

		return [for (line in output.split("\n")) if (StringTools.trim(line) != "") StringTools.trim(line)];
	}

	private static function count(lines:Array<String>, line:String):Int
	{
		var total = 0;
		for (each in lines) if (each == line) total++;
		return total;
	}

	private static function find(lines:Array<String>, prefix:String):String
	{
		for (line in lines) if (StringTools.startsWith(line, prefix)) return line;
		return null;
	}

	/** Whether this is the copy of the application the tests start **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode == "cancel" || mode == "close";
	}

	/**
		In the copy: a second window, then a request to quit that the application's window cancels
		followed by one nothing cancels, or only the second. What each window and the application
		hear is written out a line each.
	**/
	public static function startChild(application:Application):Void
	{
		var palette:Window = null;
		var cancel = Sys.getEnv(CHILD) == "cancel";
		var mainCloses = 0;
		var paletteCloses = 0;
		var exits = 0;
		var updates = 0;
		var refusedAt = -1;

		function say(line:String):Void
		{
			var stdout = Sys.stdout();
			stdout.writeString(line + "\n");
			stdout.flush();
		}

		application.onExit.add(function(_:Int)
		{
			exits++;
			say("exit");
		});

		application.onUpdate.add(function(_:Int)
		{
			updates++;

			if (updates == 1)
			{
				var main = application.window;
				main.onClose.add(function()
				{
					mainCloses++;
					say("close main");
					if (cancel) main.onClose.cancel();
				});

				palette = application.createWindow({width: 64, height: 64, hidden: true, title: "QuitRequestTest"});
				palette.onClose.add(function()
				{
					paletteCloses++;
					say("close palette");
				});
			}
			else if (updates == 5)
			{
				if (!cancel) say("quit");
				if (!untyped __cpp__("lime_test_send_ctrl_c ()")) say("no ctrl c");
			}
			else if (cancel && refusedAt < 0 && mainCloses > 0)
			{
				refusedAt = updates;
			}
			else if (refusedAt > 0 && updates == refusedAt + 10)
			{
				say("refused main=" + mainCloses + " palette=" + paletteCloses + " open=" + application.windows.length + " exit=" + exits);

				cancel = false;
				say("quit");
				if (!untyped __cpp__("lime_test_send_ctrl_c ()")) say("no ctrl c");
			}
			else if (updates > 600)
			{
				say("timeout");
				Sys.exit(2);
			}
		});
	}
	#end
}
