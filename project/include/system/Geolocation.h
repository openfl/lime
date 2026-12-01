#ifndef LIME_SYSTEM_GEOLOCATION_H
#define LIME_SYSTEM_GEOLOCATION_H


#include <system/GeolocationEvent.h>


namespace lime {


	// GeolocationError's values, the W3C Geolocation API's codes
	enum GeolocationErrorCode {

		GEOLOCATION_PERMISSION_DENIED = 1,
		GEOLOCATION_POSITION_UNAVAILABLE = 2

	};


	// GeolocationAccuracy's values
	enum GeolocationAccuracy {

		GEOLOCATION_ACCURACY_BEST_FOR_NAVIGATION = 0,
		GEOLOCATION_ACCURACY_BEST = 1,
		GEOLOCATION_ACCURACY_NEAREST_TEN_METERS = 2,
		GEOLOCATION_ACCURACY_HUNDRED_METERS = 3,
		GEOLOCATION_ACCURACY_KILOMETER = 4,
		GEOLOCATION_ACCURACY_THREE_KILOMETERS = 5

	};


	class Geolocation {

		public:

			// Each platform's own, in GeolocationAndroid.cpp, GeolocationApple.mm or GeolocationStub.cpp. The
			// permission is 0 when the user has not been asked, 1 when granted and 2 when refused
			static int GetPermissionStatus ();
			static bool IsSupported ();
			static void RequestPermission ();
			static bool Start (int accuracy, int interval);
			static void Stop ();

			// Queues a location or an error from any thread, for Update to dispatch on the main thread
			static void PushError (int code);
			static void PushLocation (double latitude, double longitude, double altitude, double horizontalAccuracy, double verticalAccuracy, double speed, double heading, double timestamp);
			static void SetWakeHandler (void (*handler) ());
			static void Update ();

	};


}


#endif
