#ifndef LIME_SYSTEM_GEOLOCATION_EVENT_H
#define LIME_SYSTEM_GEOLOCATION_EVENT_H


#include <system/CFFI.h>
#include <system/ValuePointer.h>


namespace lime {


	enum GeolocationEventType {

		GEOLOCATION_ERROR,
		GEOLOCATION_UPDATE

	};


	// HashLink copies this over NativeApplication's GeolocationEventInfo, so the
	// fields are in the same order
	struct GeolocationEvent {

		hl_type* t;
		double altitude;
		int code;
		double heading;
		double horizontalAccuracy;
		double latitude;
		double longitude;
		double speed;
		double timestamp;
		GeolocationEventType type;
		double verticalAccuracy;

		static ValuePointer* callback;
		static ValuePointer* eventObject;

		GeolocationEvent ();

		static void Dispatch (GeolocationEvent* event);

	};


}


#endif
