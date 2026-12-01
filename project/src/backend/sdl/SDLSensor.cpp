#include "SDLSensor.h"
#include "SDLJoystick.h"
#include <system/Sensor.h>
#include <vector>


namespace lime {


	struct SDLGyroscope {

		int deviceIndex;
		SDL_Sensor* sensor;
		SDL_SensorID instanceID;

	};


	// In the order SDL listed them as it started, which their Lime ids follow
	static std::vector<SDLGyroscope> gyroscopes;


	int SDLSensor::GetGyroscopeCount () {

		return (int)gyroscopes.size ();

	}


	void SDLSensor::Init () {

		gyroscopes.clear ();

		if (!SDL_WasInit (SDL_INIT_SENSOR)) return;

		for (int i = 0; i < SDL_NumSensors (); i++) {

			if (SDL_SensorGetDeviceType (i) == SDL_SENSOR_GYRO) {

				SDLGyroscope gyroscope = { i, NULL, -1 };
				gyroscopes.push_back (gyroscope);

			}

		}

	}


	bool SDLSensor::ProcessEvent (SDL_Event* event, SensorEvent* sensorEvent) {

		if (event->type != SDL_SENSORUPDATE) return false;

		for (size_t i = 0; i < gyroscopes.size (); i++) {

			if (gyroscopes[i].sensor && gyroscopes[i].instanceID == event->sensor.which) {

				// Radians a second around each axis
				sensorEvent->type = SENSOR_GYROSCOPE;
				sensorEvent->id = (int)i + 1;
				sensorEvent->x = event->sensor.data[0];
				sensorEvent->y = event->sensor.data[1];
				sensorEvent->z = event->sensor.data[2];
				return true;

			}

		}

		return false;

	}


	bool SDLSensor::SetEnabled (int id, bool enabled) {

		if (id == 0) {

			return SDLJoystick::SetAccelerometerEnabled (enabled);

		}

		if (id < 1 || id > (int)gyroscopes.size ()) return false;

		// Open only while enabled, as a sensor that is open reports many times a
		// second, which uses power and wakes an idle frame loop
		SDLGyroscope& gyroscope = gyroscopes[id - 1];

		if (enabled && !gyroscope.sensor) {

			gyroscope.sensor = SDL_SensorOpen (gyroscope.deviceIndex);
			if (!gyroscope.sensor) return false;
			gyroscope.instanceID = SDL_SensorGetInstanceID (gyroscope.sensor);

		} else if (!enabled && gyroscope.sensor) {

			SDL_SensorClose (gyroscope.sensor);
			gyroscope.sensor = NULL;
			gyroscope.instanceID = -1;

		}

		return true;

	}


	int Sensor::GetGyroscopeCount () {

		return SDLSensor::GetGyroscopeCount ();

	}


	bool Sensor::SetEnabled (int id, bool enabled) {

		return SDLSensor::SetEnabled (id, enabled);

	}


}
