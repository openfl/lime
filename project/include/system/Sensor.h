#ifndef LIME_SYSTEM_SENSOR_H
#define LIME_SYSTEM_SENSOR_H


namespace lime {


	class Sensor {

		public:

			static int GetGyroscopeCount ();
			static bool SetEnabled (int id, bool enabled);

	};


}


#endif
