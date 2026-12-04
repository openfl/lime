package system;

import lime.app.Application;
import lime.system.Sensor;
import lime.system.SensorType;
import utest.Assert;
import utest.Test;

/**
	A sensor reports through `onUpdate` only while it is enabled. Reading one uses power, and its updates wake an
	application that waits for input, so only the accelerometer starts enabled, and a gyroscope starts when it is
	enabled. The gyroscope reports how fast the device turns, in radians a second.
**/
@:access(lime.system.Sensor)
class SensorTest extends Test
{
	// An id no sensor of the system has
	private static inline var TEST_ID = 1000;

	private var sensor:Sensor;

	public function new()
	{
		super();
	}

	public function teardown():Void
	{
		if (sensor != null)
		{
			Sensor.sensors.remove(sensor);
			Sensor.sensorByID.remove(sensor.id);
			sensor = null;
		}
	}

	public function testOnlyTheAccelerometerStartsEnabled():Void
	{
		for (sensor in Sensor.getSensors())
		{
			Assert.equals(sensor.type == SensorType.ACCELEROMETER, sensor.enabled, sensor.type + " " + sensor.id + " started "
				+ (sensor.enabled ? "enabled" : "disabled"));
		}

		#if (lime_cffi && !macro && desktop)
		// SDL reads gyroscopes only on mobile devices
		Assert.equals(0, Sensor.getSensors(SensorType.GYROSCOPE).length);
		#else
		Assert.pass();
		#end
	}

	#if (lime_cffi && !macro)
	public function testASensorTheSystemDoesNotHaveCannotBeEnabled():Void
	{
		sensor = Sensor.registerSensor(SensorType.GYROSCOPE, TEST_ID);
		sensor.enabled = true;
		Assert.isFalse(sensor.enabled);
	}

	public function testOnlyAnEnabledSensorReportsItsUpdates():Void
	{
		sensor = Sensor.registerSensor(SensorType.GYROSCOPE, TEST_ID);
		var updates = [];
		sensor.onUpdate.add(function(x, y, z) updates.push([x, y, z]));

		var backend = @:privateAccess Application.current.__backend;
		var info = @:privateAccess backend.sensorEventInfo;
		info.id = TEST_ID;
		info.x = 0.5;
		info.y = -1.25;
		info.z = 2;

		@:privateAccess backend.handleSensorEvent();
		Assert.equals(0, updates.length, "a disabled sensor reported an update");

		// As the native sensor does once it starts
		sensor.__enabled = true;
		@:privateAccess backend.handleSensorEvent();
		Assert.same([[0.5, -1.25, 2.0]], updates);
	}
	#end

	#if (js && html5)
	// The application listens for devicemotion once it runs, and the tests start as it is made, so this waits for it
	@:timeout(5000)
	public function testTheBrowsersGyroscopeReportsRadiansASecond(async:utest.Async):Void
	{
		haxe.Timer.delay(function()
		{
			checkBrowserGyroscope();
			async.done();
		}, 1);
	}

	private static function checkBrowserGyroscope():Void
	{
		var gyroscopes = Sensor.getSensors(SensorType.GYROSCOPE);

		if (gyroscopes.length == 0)
		{
			// Only browsers with the Generic Sensor API name a gyroscope
			trace("This browser has no Gyroscope, so the gyroscope was not tested");
			Assert.pass();
			return;
		}

		var gyroscope = gyroscopes[0];
		var updates = [];
		var listener = function(x, y, z) updates.push([x, y, z]);
		gyroscope.onUpdate.add(listener);

		var init:Dynamic = {rotationRate: {alpha: 90, beta: 180, gamma: 45}};
		dispatchMotion(init);
		Assert.equals(0, updates.length, "the gyroscope reported before it was enabled");

		gyroscope.enabled = true;
		dispatchMotion(init);
		gyroscope.enabled = false;
		gyroscope.onUpdate.remove(listener);

		// beta turns around x, gamma around y and alpha around z, in degrees a second
		Assert.equals(1, updates.length);

		if (updates.length == 1)
		{
			Assert.floatEquals(Math.PI, updates[0][0]);
			Assert.floatEquals(Math.PI / 4, updates[0][1]);
			Assert.floatEquals(Math.PI / 2, updates[0][2]);
		}
	}

	private static function dispatchMotion(init:Dynamic):Void
	{
		var event = untyped __new__(js.Browser.window.DeviceMotionEvent, "devicemotion", init);
		js.Browser.window.dispatchEvent(event);
	}
	#end
}
