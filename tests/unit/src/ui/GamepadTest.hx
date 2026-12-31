package ui;

import lime._internal.backend.native.NativeCFFI;
import lime.app.Application;
import lime.ui.Gamepad;
import lime.ui.GamepadSensorType;
import lime.ui.GamepadType;
import utest.Assert;
import utest.Test;

/**
	A virtual gamepad stands in for a real one, and keeps the light color and
	rumble it is told to use. Sensors and touchpads can't be made virtual, so
	their events are handed to the application as its event loop would. With the
	`lime-disable-gamepads` define, none can be attached; CI runs that too.
**/
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.ui.Gamepad)
class GamepadTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	#if lime_disable_gamepads
	public function testNoGamepadIsReadWithTheDefine():Void
	{
		Assert.equals(-1, NativeCFFI.lime_gamepad_attach_virtual(), "a gamepad could be attached");
		Assert.isFalse(Gamepad.devices.iterator().hasNext(), "a gamepad was found");
	}
	#else
	public function testAVirtualGamepadIsTold():Void
	{
		var id = NativeCFFI.lime_gamepad_attach_virtual();
		Assert.isTrue(id >= 0, "no virtual gamepad could be attached");
		if (id < 0) return;

		Gamepad.__connect(id);
		var gamepad = Gamepad.devices.get(id);

		Assert.equals(GamepadType.VIRTUAL, gamepad.type);

		Assert.isTrue(gamepad.hasLED(), "the gamepad has no light");
		Assert.isTrue(gamepad.setLED(0x336699), "the light could not be set");

		Assert.isTrue(gamepad.hasTriggerRumble(), "the gamepad has no trigger rumble");
		Assert.isTrue(gamepad.rumbleTriggers(0.5, 1, 100), "the triggers could not rumble");
		gamepad.rumble(1, 0.25, 100);

		Assert.isFalse(gamepad.hasSensor(GYROSCOPE), "a virtual gamepad has a gyroscope");
		Assert.isFalse(gamepad.setSensorEnabled(GYROSCOPE, true), "a missing gyroscope was turned on");

		var output:Dynamic = NativeCFFI.lime_gamepad_get_virtual_output(id);
		NativeCFFI.lime_gamepad_detach_virtual(id);
		Gamepad.__disconnect(id);

		Assert.equals(0x336699, output.led);
		Assert.equals(32767, output.leftRumble);
		Assert.equals(65535, output.rightRumble);
		Assert.equals(65535, output.lowRumble);
		Assert.equals(16383, output.highRumble);
	}
	#end

	public function testAGamepadThatIsGoneIsToldNothing():Void
	{
		var gamepad = new Gamepad(-2);

		Assert.equals(GamepadType.UNKNOWN, gamepad.type);
		Assert.isFalse(gamepad.hasLED());
		Assert.isFalse(gamepad.setLED(0xFFFFFF));
		Assert.isFalse(gamepad.rumbleTriggers(1, 1, 100));
	}

	public function testSensorReadingsAreDispatched():Void
	{
		var gamepad = connect();
		var readings = "";
		gamepad.onSensorUpdate.add(function(sensor:GamepadSensorType, x, y, z) readings = [sensor, x, y, z].join(","));

		dispatch(5, 0, GamepadSensorType.GYROSCOPE, 0.5, -1.5, 2);
		Gamepad.__disconnect(ID);

		Assert.equals("2,0.5,-1.5,2", readings);
	}

	public function testTouchpadTouchesAreDispatched():Void
	{
		var gamepad = connect();
		var touches = [];
		gamepad.onTouchpadDown.add(function(finger, x, y) touches.push("down " + [finger, x, y].join(",")));
		gamepad.onTouchpadMove.add(function(finger, x, y) touches.push("move " + [finger, x, y].join(",")));
		gamepad.onTouchpadUp.add(function(finger, x, y) touches.push("up " + [finger, x, y].join(",")));

		dispatch(6, 1, 0, 0.25, 0.5, 1);
		dispatch(7, 1, 0, 0.5, 0.5, 1);
		dispatch(8, 1, 0, 0.75, 0.5, 0);
		Gamepad.__disconnect(ID);

		Assert.equals("down 1,0.25,0.5|move 1,0.5,0.5|up 1,0.75,0.5", touches.join("|"));
	}

	// The sensor and touchpad tests above start at the Haxe handler, so SDL's sensor and touchpad events were
	// translated by no test, and they passed with the translation deleted, the sensor in the wrong field or the
	// finger and pressure swapped (#2643). SDL's own events are pushed here, for a virtual gamepad, and the
	// application's loop takes and translates them
	@:timeout(5000)
	public function testSDLsSensorAndTouchpadEventsReachTheGamepad(async:utest.Async):Void
	{
		var gamepad = connect();
		var heard = [];
		gamepad.onSensorUpdate.add(function(sensor:GamepadSensorType, x, y, z) heard.push("sensor " + [sensor, x, y, z].join(",")));
		gamepad.onTouchpadDown.add(function(finger, x, y) heard.push("down " + [finger, x, y].join(",")));
		gamepad.onTouchpadMove.add(function(finger, x, y) heard.push("move " + [finger, x, y].join(",")));
		gamepad.onTouchpadUp.add(function(finger, x, y) heard.push("up " + [finger, x, y].join(",")));

		// SDL_SENSOR_GYRO is 2, SDL's own value rather than Lime's; the touchpad's finger 2 at a pressure of 0.5
		// throughout, so a finger read from the pressure, or the pressure from the finger, shows in every event
		var pushed = push(SDL_CONTROLLERSENSORUPDATE, 2, 0, 0.5, -1.5, 2)
			&& push(SDL_CONTROLLERTOUCHPADDOWN, 0, 2, 0.25, 0.5, 0.5)
			&& push(SDL_CONTROLLERTOUCHPADMOTION, 0, 2, 0.5, 0.5, 0.5)
			&& push(SDL_CONTROLLERTOUCHPADUP, 0, 2, 0.75, 0.5, 0.5);

		haxe.Timer.delay(function()
		{
			Gamepad.__disconnect(ID);
			Assert.isTrue(pushed, "SDL's gamepad events could not be pushed");
			Assert.equals("sensor 2,0.5,-1.5,2|down 2,0.25,0.5|move 2,0.5,0.5|up 2,0.75,0.5", heard.join("|"));
			async.done();
		}, 300);
	}

	private static inline var SDL_CONTROLLERTOUCHPADDOWN = 0x656;
	private static inline var SDL_CONTROLLERTOUCHPADMOTION = 0x657;
	private static inline var SDL_CONTROLLERTOUCHPADUP = 0x658;
	private static inline var SDL_CONTROLLERSENSORUPDATE = 0x659;

	/**
		Pushes an SDL controller event for the gamepad: a sensor's readings, with `index` the sensor, or a touchpad's,
		with `index` the touchpad, `finger` the finger and `z` the pressure
	**/
	private static function push(type:Int, index:Int, finger:Int, x:Float, y:Float, z:Float):Bool
	{
		return NativeCFFI.lime_application_test_push_event(type, ID, index, finger, x, y, z, "");
	}

	private static inline var ID = 1000;

	private static function connect():Gamepad
	{
		Gamepad.__connect(ID);
		return Gamepad.devices.get(ID);
	}

	private static function dispatch(type:Int, button:Int, axis:Int, x:Float, y:Float, z:Float):Void
	{
		// The event as native code fills it in, then the handler it calls
		var backend = @:privateAccess Application.current.__backend;
		var info = @:privateAccess backend.gamepadEventInfo;
		info.type = cast type;
		info.id = ID;
		info.button = button;
		info.axis = axis;
		info.x = x;
		info.y = y;
		info.z = z;
		@:privateAccess backend.handleGamepadEvent();
	}
	#end
}
