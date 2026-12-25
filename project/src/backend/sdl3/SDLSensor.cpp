#include "SDLSensor.h"
#include "SDLJoystick.h"
#include <system/Sensor.h>
#include <vector>


namespace lime {


	struct SDLGyroscope {

		SDL_SensorID deviceID;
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

		int count = 0;
		SDL_SensorID* sensors = SDL_GetSensors (&count);

		for (int i = 0; sensors && i < count; i++) {

			if (SDL_GetSensorTypeForID (sensors[i]) == SDL_SENSOR_GYRO) {

				SDLGyroscope gyroscope = { sensors[i], NULL, 0 };
				gyroscopes.push_back (gyroscope);

			}

		}

		SDL_free (sensors);

	}


	bool SDLSensor::ProcessEvent (SDL_Event* event, SensorEvent* sensorEvent) {

		if (event->type != SDL_EVENT_SENSOR_UPDATE) return false;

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

			gyroscope.sensor = SDL_OpenSensor (gyroscope.deviceID);
			if (!gyroscope.sensor) return false;
			gyroscope.instanceID = SDL_GetSensorID (gyroscope.sensor);

		} else if (!enabled && gyroscope.sensor) {

			SDL_CloseSensor (gyroscope.sensor);
			gyroscope.sensor = NULL;
			gyroscope.instanceID = 0;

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
