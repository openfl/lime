package ui;

#if (js && html5)
import haxe.Timer;
import lime.app.Application;
import lime.ui.KeyCode;
import lime.ui.KeyModifier;
import lime.ui.Menu;
import lime.ui.MenuItem;
import lime.ui.Window;
#end
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Every key that goes down on HTML5 comes up once, with `onKeyUp` after its
	`onKeyDown`, as on the other targets.

	Browsers on macOS and iOS dispatch no keyup for a key released while
	Command is held. There, when the last Command key is released, the keys
	still down dispatch `onKeyUp`, in the order they went down and ahead of the
	Command key's own, with Command in their modifier, as it was held when they
	were released. A keyup the browser does dispatch, while Command is held or
	after it is released, is not followed by another for the same press. A key
	pressed again while Command is held, and not by key repeat, was released in
	between. Modifier keys dispatch their own keyups, and the keys a menu bar
	took, which dispatched no `onKeyDown`, dispatch no `onKeyUp`.

	On other platforms the browser's key events are dispatched as they come.

	These run only in a browser, which CI doesn't run the unit tests in.
**/
class HTML5KeyEventTest extends Test
{
	public function new()
	{
		super();
	}

	#if (js && html5)
	// The keyCode browsers give each key
	private static inline var META_LEFT = 91;
	// The right Command key in Chrome and Safari
	private static inline var META_RIGHT = 93;
	// Either Command key in Firefox
	private static inline var META_FIREFOX = 224;
	private static inline var SHIFT = 16;
	private static inline var A = 65;
	private static inline var C = 67;
	private static inline var S = 83;
	private static inline var W = 87;
	// A key an input method takes
	private static inline var COMPOSING = 229;

	private var heard:Array<String>;
	private var wasApple:Bool;
	private var window:Window;

	public function setup(async:Async):Void
	{
		// The tests start before the application has opened its window
		var timer = new Timer(10);
		var started = false;
		timer.run = function()
		{
			// A run already queued can come after stop()
			if (started || Application.current.window == null) return;
			started = true;
			timer.stop();

			window = Application.current.window;
			heard = [];
			window.onKeyDown.add(onKeyDown);
			window.onKeyUp.add(onKeyUp);

			wasApple = @:privateAccess Application.current.__backend.metaHidesKeyUp;
			forget();
			async.done();
		};
	}

	public function teardown():Void
	{
		window.onKeyDown.remove(onKeyDown);
		window.onKeyUp.remove(onKeyUp);
		if (window.menu != null) window.menu = null;

		@:privateAccess Application.current.__backend.metaHidesKeyUp = wasApple;
		forget();
	}

	// macOS and iOS

	public function testAKeyReleasedWhileCommandIsHeldComesUpWhenCommandIsReleased():Void
	{
		apple(true);

		for (meta in [META_LEFT, META_RIGHT, META_FIREFOX])
		{
			var name = describe(convert(meta));
			heard = [];

			down(meta, "meta");
			down(C, "meta");
			// C is released here, and the browser dispatches nothing for it
			up(meta);

			Assert.same(['down $name+meta', "down c+meta", "up c+meta", 'up $name'], heard, "with " + meta);
		}
	}

	public function testAKeyupTheBrowserDispatchesWhileCommandIsHeldComesOnce():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(C, "meta");
		up(C, "meta");
		up(META_LEFT);

		Assert.same(["down LEFT_META+meta", "down c+meta", "up c+meta", "up LEFT_META"], heard);
	}

	public function testAKeyStillHeldWhenCommandIsReleasedComesUpOnce():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(C, "meta");
		up(META_LEFT);
		// C was still held, and the browser dispatches its keyup when it is released
		up(C);

		Assert.same(["down LEFT_META+meta", "down c+meta", "up c+meta", "up LEFT_META"], heard);

		// and its next press is its own
		heard = [];
		down(C);
		up(C);

		Assert.same(["down c", "up c"], heard);
	}

	public function testARepeatingKeyComesUpOnce():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(C, "meta");
		down(C, "meta repeat");
		down(C, "meta repeat");
		up(META_LEFT);

		Assert.same(["down LEFT_META+meta", "down c+meta", "down c+meta", "down c+meta", "up c+meta", "up LEFT_META"], heard);
	}

	public function testAKeyPressedAgainWhileCommandIsHeldComesUpInBetween():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(C, "meta");
		down(C, "meta");
		up(META_LEFT);

		Assert.same(["down LEFT_META+meta", "down c+meta", "up c+meta", "down c+meta", "up c+meta", "up LEFT_META"], heard);
	}

	public function testKeysComeUpInTheOrderTheyWentDown():Void
	{
		apple(true);

		down(W);
		down(META_LEFT, "meta");
		down(C, "meta");
		up(META_LEFT);

		Assert.same(["down w", "down LEFT_META+meta", "down c+meta", "up w+meta", "up c+meta", "up LEFT_META"], heard);
	}

	public function testKeysComeUpWhenTheLastCommandKeyIsReleased():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(META_RIGHT, "meta");
		down(C, "meta");
		// The right Command key is still held
		up(META_LEFT, "meta");

		Assert.same(["down LEFT_META+meta", "down RIGHT_META+meta", "down c+meta", "up LEFT_META+meta"], heard);

		heard = [];
		up(META_RIGHT);

		Assert.same(["up c+meta", "up RIGHT_META"], heard);
	}

	public function testModifierKeysHeldWithCommandComeUpByThemselves():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(SHIFT, "meta shift");
		down(C, "meta shift");
		// Shift is still held
		up(META_LEFT, "shift");
		up(SHIFT);

		Assert.same([
			"down LEFT_META+meta",
			"down LEFT_SHIFT+shift+meta",
			"down c+shift+meta",
			"up c+shift+meta",
			"up LEFT_META+shift",
			"up LEFT_SHIFT"
		], heard);
	}

	public function testAKeyupWithoutAKeydownIsStillDispatched():Void
	{
		apple(true);

		// Pressed before the page had focus
		up(C);
		down(META_LEFT, "meta");
		up(META_LEFT);

		Assert.same(["up c", "down LEFT_META+meta", "up LEFT_META"], heard);
	}

	public function testAKeyAnInputMethodTookIsNotReleasedAgain():Void
	{
		apple(true);

		// The keydown has the code 229, and the keyup the key's own
		down(COMPOSING);
		up(A);
		down(META_LEFT, "meta");
		up(META_LEFT);

		Assert.same(["down 229", "up a", "down LEFT_META+meta", "up LEFT_META"], heard);
	}

	public function testAKeyTheMenuBarTookDoesNotComeUp():Void
	{
		apple(true);

		var save = new MenuItem("Save");
		save.keyCode = KeyCode.S;
		save.keyModifier = KeyModifier.META;
		save.onSelect.add(function() heard.push("save"));
		var file = new Menu();
		file.add(save);
		var bar = new Menu();
		var item = new MenuItem("File");
		item.submenu = file;
		bar.add(item);
		window.menu = bar;

		down(META_LEFT, "meta");
		down(S, "meta");
		up(META_LEFT);

		Assert.same(["down LEFT_META+meta", "save", "up LEFT_META"], heard);
	}

	public function testKeysDownWhenThePageLosesFocusAreNotReleasedByCommand():Void
	{
		apple(true);

		down(META_LEFT, "meta");
		down(C, "meta");
		js.Browser.window.dispatchEvent(new js.html.Event("blur"));
		js.Browser.window.dispatchEvent(new js.html.Event("focus"));

		// Whether C was released while the page had no focus is not known
		heard = [];
		up(META_LEFT);

		Assert.same(["up LEFT_META"], heard);
	}

	public function testTheKeyupsCarryTheTimeCommandWasReleased():Void
	{
		apple(true);

		var times = [];
		var listener = function(keyCode:KeyCode, modifier:KeyModifier) times.push(window.onKeyUp.timestamp);
		window.onKeyUp.add(listener);

		down(META_LEFT, "meta");
		down(C, "meta");
		down(W, "meta");
		var release = up(META_LEFT);
		window.onKeyUp.remove(listener);

		var time = Std.int(release.timeStamp);
		Assert.same([time, time, time], times);
	}

	// Other platforms

	public function testOtherPlatformsDispatchTheKeyEventsAsTheyCome():Void
	{
		apple(false);

		down(META_LEFT, "meta");
		down(C, "meta");
		down(C, "meta");
		up(META_LEFT);
		up(C);

		Assert.same(["down LEFT_META+meta", "down c+meta", "down c+meta", "up LEFT_META", "up c"], heard);
	}

	private function onKeyDown(keyCode:KeyCode, modifier:KeyModifier):Void
	{
		heard.push("down " + describe(keyCode) + describeModifier(modifier));
	}

	private function onKeyUp(keyCode:KeyCode, modifier:KeyModifier):Void
	{
		heard.push("up " + describe(keyCode) + describeModifier(modifier));
	}

	private static function apple(value:Bool):Void
	{
		@:privateAccess Application.current.__backend.metaHidesKeyUp = value;
	}

	private static function convert(keyCode:Int):KeyCode
	{
		return @:privateAccess Application.current.__backend.convertKeyCode(keyCode);
	}

	private static function describe(keyCode:KeyCode):String
	{
		var code:Int = keyCode;

		return switch (keyCode)
		{
			case LEFT_META: "LEFT_META";
			case RIGHT_META: "RIGHT_META";
			case LEFT_SHIFT: "LEFT_SHIFT";
			default: (code >= KeyCode.A && code <= KeyCode.Z) ? String.fromCharCode(code) : Std.string(code);
		}
	}

	private static function describeModifier(modifier:KeyModifier):String
	{
		return (modifier.shiftKey ? "+shift" : "") + (modifier.ctrlKey ? "+ctrl" : "") + (modifier.altKey ? "+alt" : "") + (modifier.metaKey ? "+meta" : "");
	}

	private static function down(keyCode:Int, flags:String = ""):js.html.KeyboardEvent
	{
		return send("keydown", keyCode, flags);
	}

	private static function forget():Void
	{
		@:privateAccess Application.current.__backend.keysDown = [];
		@:privateAccess Application.current.__backend.keysUpWithMeta = [];
	}

	private static function send(type:String, keyCode:Int, flags:String):js.html.KeyboardEvent
	{
		var event = new js.html.KeyboardEvent(type, {
			bubbles: true,
			cancelable: true,
			metaKey: flags.indexOf("meta") > -1,
			shiftKey: flags.indexOf("shift") > -1,
			repeat: flags.indexOf("repeat") > -1
		});
		// keyCode cannot be given to the constructor
		js.Syntax.code("Object.defineProperty({0}, 'keyCode', {value: {1}})", event, keyCode);
		js.Browser.window.dispatchEvent(event);
		return event;
	}

	private static function up(keyCode:Int, flags:String = ""):js.html.KeyboardEvent
	{
		return send("keyup", keyCode, flags);
	}
	#end
}
