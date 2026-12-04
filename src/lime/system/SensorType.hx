package lime.system;

enum SensorType
{
	/**
		Reports the acceleration of the device along its x, y and z axes, with
		gravity, in units of standard gravity on native targets.
	**/
	ACCELEROMETER;

	/**
		Reports how fast the device turns around its x, y and z axes, in
		radians per second. It starts disabled: set `Sensor.enabled` to start
		it. Read through SDL on Android and iOS, and through the `devicemotion`
		event on HTML5 where the browser has the Generic Sensor API.
	**/
	GYROSCOPE;
}
