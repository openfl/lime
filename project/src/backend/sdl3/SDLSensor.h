#ifndef LIME_SDL_SENSOR_H
#define LIME_SDL_SENSOR_H


#include <SDL3/SDL.h>
#include <system/SensorEvent.h>


namespace lime {


	// The sensors SDL reads through its own sensor API, as the gyroscope. Lime's id 0 is
	// the accelerometer, which SDL reads as a joystick, and each gyroscope follows it.
	class SDLSensor {

		public:

			static int GetGyroscopeCount ();
			static void Init ();
			static bool ProcessEvent (SDL_Event* event, SensorEvent* sensorEvent);
			static bool SetEnabled (int id, bool enabled);

	};


}


#endif
