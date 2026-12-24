package ui;

import haxe.Timer;
import lime.app.Application;
#if android
import lime.system.JNI;
import lime.ui.KeyCode;
#end
import lime.ui.TextInputReturnKey;
import lime.ui.TextInputType;
import lime.ui.Window;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	What the keyboard on the screen is told of the text a window takes.

	`Window.textInputType` and `Window.textInputReturnKey` are kept on every
	target, and a window takes ordinary text until it is told otherwise. On
	Android they reach the editor the keyboard types into, so one that types a
	password offers no words and learns none. On iOS they reach the hidden text
	field SDL has the keyboard type into. On HTML5 they reach the element that
	takes the text, as the element of a page whose pointer is a finger is the
	one a keyboard on the screen types into.
**/
#if (ios && cpp)
@:cppFileCode('#include <objc/runtime.h>
#include <objc/message.h>

// Asks UIKit directly, through the Objective-C runtime, what the field SDL types into tells the keyboard

static id LimeTestSend (id target, const char* selector) {
	return ((id (*) (id, SEL)) objc_msgSend) (target, sel_registerName (selector));
}

static long LimeTestGet (id target, const char* selector) {
	return ((long (*) (id, SEL)) objc_msgSend) (target, sel_registerName (selector));
}

static bool LimeTestIs (id target, const char* selector) {
	return ((BOOL (*) (id, SEL)) objc_msgSend) (target, sel_registerName (selector));
}

static id LimeTestAt (id array, long index) {
	return ((id (*) (id, SEL, unsigned long)) objc_msgSend) (array, sel_registerName ("objectAtIndex:"), (unsigned long)index);
}

static id LimeTestTextField () {
	id windows = LimeTestSend (LimeTestSend ((id)objc_getClass ("UIApplication"), "sharedApplication"), "windows");
	for (long i = 0; i < LimeTestGet (windows, "count"); i++) {
		id views = LimeTestSend (LimeTestSend (LimeTestSend (LimeTestAt (windows, i), "rootViewController"), "view"), "subviews");
		for (long j = 0; j < LimeTestGet (views, "count"); j++) {
			id view = LimeTestAt (views, j);
			bool isField = ((BOOL (*) (id, SEL, Class)) objc_msgSend) (view, sel_registerName ("isKindOfClass:"), objc_getClass ("UITextField"));
			if (isField) return view;
		}
	}
	return 0;
}
')
#end
class TextInputTypeTest extends Test
{
	private var cleanups:Array<Void->Void> = [];

	public function new()
	{
		super();
	}

	public function setupClass(async:Async):Void
	{
		// The run starts before the application's window is made
		async.setTimeout(10000);
		var wait:Void->Void = null;
		wait = function()
		{
			if (Application.current != null && Application.current.window != null) async.done();
			else Timer.delay(wait, 20);
		};
		Timer.delay(wait, 20);
	}

	public function teardownClass(async:Async):Void
	{
		// A class whose setupClass is async needs an async teardownClass, or a narrowed run never moves on (#2714)
		async.setTimeout(10000);
		Timer.delay(function() async.done(), 0);
	}

	public function teardown():Void
	{
		var window = Application.current.window;
		window.textInputEnabled = false;
		window.textInputType = TEXT;
		window.textInputReturnKey = DEFAULT;

		var list = cleanups;
		cleanups = [];
		list.reverse();
		for (cleanup in list) cleanup();
	}

	public function testAWindowTakesOrdinaryTextUntilItIsToldOtherwise():Void
	{
		var window = Application.current.window;
		Assert.equals(TextInputType.TEXT, window.textInputType);
		Assert.equals(TextInputReturnKey.DEFAULT, window.textInputReturnKey);
	}

	public function testWhatItIsToldIsKept():Void
	{
		var window = Application.current.window;

		for (type in [TextInputType.PASSWORD, TextInputType.EMAIL, TextInputType.TEXT])
		{
			window.textInputType = type;
			Assert.equals(type, window.textInputType);
		}

		for (key in [TextInputReturnKey.DONE, TextInputReturnKey.NEXT, TextInputReturnKey.DEFAULT])
		{
			window.textInputReturnKey = key;
			Assert.equals(key, window.textInputReturnKey);
		}

		window.textInputType = TextInputType.PASSWORD;
		window.textInputType = null;
		Assert.equals(TextInputType.TEXT, window.textInputType);
	}

	#if android
	// android.text.InputType and android.view.inputmethod.EditorInfo's
	private static inline var TYPE_CLASS_TEXT = 0x1;
	private static inline var TYPE_TEXT_VARIATION_EMAIL_ADDRESS = 0x20;
	private static inline var TYPE_TEXT_VARIATION_PASSWORD = 0x80;
	private static inline var TYPE_TEXT_FLAG_MULTI_LINE = 0x20000;
	private static inline var IME_MASK_ACTION = 0xFF;
	private static inline var IME_ACTION_SEARCH = 3;
	private static inline var IME_ACTION_NEXT = 5;

	@:timeout(10000)
	public function testAndroidsKeyboardIsToldOfAPassword(async:Async):Void
	{
		var window = Application.current.window;
		window.textInputType = PASSWORD;
		window.textInputReturnKey = NEXT;

		// Set on Android's UI thread
		Timer.delay(function()
		{
			Assert.equals(TYPE_CLASS_TEXT | TYPE_TEXT_VARIATION_PASSWORD, activity("mTextInputType"));
			Assert.equals(IME_ACTION_NEXT, activity("mTextInputOptions") & IME_MASK_ACTION);

			window.textInputType = EMAIL;

			Timer.delay(function()
			{
				Assert.equals(TYPE_CLASS_TEXT | TYPE_TEXT_VARIATION_EMAIL_ADDRESS, activity("mTextInputType"));

				window.textInputType = TEXT;
				window.textInputReturnKey = DEFAULT;

				Timer.delay(function()
				{
					Assert.equals(TYPE_CLASS_TEXT | TYPE_TEXT_FLAG_MULTI_LINE, activity("mTextInputType"));
					Assert.equals(0, activity("mTextInputOptions") & IME_MASK_ACTION);
					async.done();
				}, 500);
			}, 500);
		}, 500);
	}

	/** A keyboard whose return key says what it does asks for that action, where one that begins a new line types it **/
	@:timeout(30000)
	public function testAReturnKeyThatSaysSearchIsHeardAsReturn(async:Async):Void
	{
		var window = Application.current.window;
		var heard:Array<KeyCode> = [];
		var onKeyDown = function(key:KeyCode, _) heard.push(key);
		window.onKeyDown.add(onKeyDown);
		cleanups.push(function() window.onKeyDown.remove(onKeyDown));

		window.textInputReturnKey = SEARCH;
		window.textInputEnabled = true;

		var typesIntoSearch = function() return window.screenKeyboardShown
			&& inputConnection() != null
			&& (activity("mTextInputOptions") & IME_MASK_ACTION) == IME_ACTION_SEARCH;

		whenTrue(typesIntoSearch, 10, function()
		{
			var connection = inputConnection();
			Assert.notNull(connection, "the keyboard never took the window's text");
			if (connection != null)
			{
				JNI.createMemberMethod("android/view/inputmethod/BaseInputConnection", "performEditorAction", "(I)Z")(connection, IME_ACTION_SEARCH);
			}

			whenTrue(function() return heard.length > 0, 5, function()
			{
				Assert.equals(1, heard.length);
				Assert.equals(KeyCode.RETURN, heard[0]);

				// The next test may look at the keyboard, so this one's is put away first
				window.textInputEnabled = false;
				whenTrue(function() return !window.screenKeyboardShown, 10, function() async.done());
			});
		});
	}

	/** Calls back once the condition holds, or after so many seconds without it **/
	private static function whenTrue(condition:Void->Bool, seconds:Float, callback:Void->Void):Void
	{
		if (seconds <= 0 || condition()) callback();
		else
			Timer.delay(function() whenTrue(condition, seconds - 0.05, callback), 50);
	}

	/** What the keyboard on the screen types into, once it has begun to **/
	private static function inputConnection():Dynamic
	{
		var edit:Dynamic = JNI.createStaticField("org/libsdl/app/SDLActivity", "mTextEdit", "Lorg/libsdl/app/DummyEdit;").get();
		if (edit == null) return null;
		return JNI.createMemberField("org/libsdl/app/DummyEdit", "ic", "Landroid/view/inputmethod/InputConnection;").get(edit);
	}

	private static function activity(field:String):Int
	{
		return JNI.createStaticField("org/libsdl/app/SDLActivity", field, "I").get();
	}
	#end

	#if (ios && cpp)
	// UIKeyboardType and UIReturnKeyType's
	private static inline var KEYBOARD_DEFAULT = 0;
	private static inline var KEYBOARD_EMAIL_ADDRESS = 7;
	private static inline var RETURN_KEY_DEFAULT = 0;
	private static inline var RETURN_KEY_NEXT = 4;

	public function testTheFieldTheKeyboardTypesIntoIsToldOfAPassword():Void
	{
		var window = Application.current.window;
		Assert.isTrue((untyped __cpp__("LimeTestTextField () != 0") : Bool), "SDL has no text field in the window's view");
		Assert.equals("false " + KEYBOARD_DEFAULT + " " + RETURN_KEY_DEFAULT, field());

		window.textInputType = PASSWORD;
		window.textInputReturnKey = NEXT;
		Assert.equals("true " + KEYBOARD_DEFAULT + " " + RETURN_KEY_NEXT, field());

		window.textInputType = EMAIL;
		Assert.equals("false " + KEYBOARD_EMAIL_ADDRESS + " " + RETURN_KEY_NEXT, field());

		window.textInputType = TEXT;
		window.textInputReturnKey = DEFAULT;
		Assert.equals("false " + KEYBOARD_DEFAULT + " " + RETURN_KEY_DEFAULT, field());
	}

	/** Whether the field hides its text, then its keyboard and the keyboard's return key **/
	private static function field():String
	{
		var secure:Bool = untyped __cpp__("LimeTestIs (LimeTestTextField (), \"isSecureTextEntry\")");
		var keyboard:Int = untyped __cpp__("(int)LimeTestGet (LimeTestTextField (), \"keyboardType\")");
		var returnKey:Int = untyped __cpp__("(int)LimeTestGet (LimeTestTextField (), \"returnKeyType\")");
		var result = secure + " " + keyboard + " " + returnKey;
		// A crash later in the run keeps utest's report from being printed (#2745), so what was found is in the log here
		Sys.println("The text field tells the keyboard: " + result);
		return result;
	}
	#end

	#if (js && html5)
	public function testAPasswordOnATouchScreenIsTypedIntoAPasswordElement():Void
	{
		touchScreen(true);
		var window = Application.current.window;
		window.textInputType = PASSWORD;
		window.textInputEnabled = true;
		Assert.equals("password", element().type);

		window.textInputEnabled = false;
		window.textInputType = TEXT;
		window.textInputEnabled = true;
		Assert.equals("text", element().type);

		window.textInputType = PASSWORD;
		Assert.equals("password", element().type, "set while text input was on");
	}

	/** Where there is no keyboard on the screen to tell, the browser would offer to save the password **/
	public function testAPasswordWithAKeyboardOfItsOwnIsTypedIntoATextElement():Void
	{
		touchScreen(false);
		var window = Application.current.window;
		window.textInputType = PASSWORD;
		window.textInputEnabled = true;
		Assert.equals("text", element().type);
	}

	public function testTheElementSaysWhatTheKeyboardIsFor():Void
	{
		touchScreen(true);
		var window = Application.current.window;
		window.textInputType = EMAIL;
		window.textInputReturnKey = NEXT;
		window.textInputEnabled = true;
		Assert.equals("email", element().getAttribute("inputmode"));
		Assert.equals("next", element().getAttribute("enterkeyhint"));

		window.textInputType = TEXT;
		window.textInputReturnKey = DEFAULT;
		Assert.isNull(element().getAttribute("inputmode"));
		Assert.isNull(element().getAttribute("enterkeyhint"));
	}

	private static function element():js.html.InputElement
	{
		return @:privateAccess lime._internal.backend.html5.HTML5Window.textInput;
	}

	/** Whether the page's pointer is a finger, until the test ends **/
	private function touchScreen(value:Bool):Void
	{
		var page:Dynamic = js.Browser.window;
		var matchMedia:Dynamic = page.matchMedia;
		page.matchMedia = function(query:String):Dynamic return {matches: value && query == "(pointer: coarse)", media: query};
		cleanups.push(function() page.matchMedia = matchMedia);
	}
	#end
}
