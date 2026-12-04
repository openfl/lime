package lime.system;

import lime.app.Event;
#if (lime_cffi && !macro)
import lime._internal.backend.native.NativeCFFI;
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
class Sensor
{
	private static var sensorByID = new Map<Int, Sensor>();
	private static var sensors = new Array<Sensor>();

	/**
		Whether the sensor reports updates through `onUpdate`. A sensor that
		reports uses power, and its updates wake an application that waits
		for input, so only the accelerometer starts enabled.
	**/
	public var enabled(get, set):Bool;

	public var id:Int;
	public var onUpdate = new Event<Float->Float->Float->Void>();
	public var type:SensorType;

	@:noCompletion private var __enabled:Bool;

	@:noCompletion private function new(type:SensorType, id:Int)
	{
		this.type = type;
		this.id = id;
		__enabled = (type == SensorType.ACCELEROMETER);
	}

	public static function getSensors(type:SensorType = null):Array<Sensor>
	{
		if (type == null)
		{
			return sensors.copy();
		}
		else
		{
			var result = [];

			for (sensor in sensors)
			{
				if (sensor.type == type)
				{
					result.push(sensor);
				}
			}

			return result;
		}
	}

	private static function registerSensor(type:SensorType, id:Int):Sensor
	{
		var sensor = new Sensor(type, id);

		sensors.push(sensor);
		sensorByID.set(id, sensor);

		return sensor;
	}

	// Get & Set Methods
	@:noCompletion private function get_enabled():Bool
	{
		return __enabled;
	}

	@:noCompletion private function set_enabled(value:Bool):Bool
	{
		if (value != __enabled)
		{
			#if (lime_cffi && !macro)
			// Native sensors start and stop reading as they are enabled and disabled
			if (!NativeCFFI.lime_sensor_set_enabled(id, value))
			{
				return __enabled;
			}
			#end

			__enabled = value;
		}

		return __enabled;
	}
}
