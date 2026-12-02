#include <system/CFFI.h>
#include <system/GeolocationEvent.h>


namespace lime {


	ValuePointer* GeolocationEvent::callback = 0;
	ValuePointer* GeolocationEvent::eventObject = 0;

	static int id_altitude;
	static int id_code;
	static int id_heading;
	static int id_horizontalAccuracy;
	static int id_latitude;
	static int id_longitude;
	static int id_speed;
	static int id_timestamp;
	static int id_type;
	static int id_verticalAccuracy;
	static bool init = false;


	GeolocationEvent::GeolocationEvent () {

		altitude = 0;
		code = 0;
		heading = 0;
		horizontalAccuracy = 0;
		latitude = 0;
		longitude = 0;
		speed = 0;
		timestamp = 0;
		type = GEOLOCATION_UPDATE;
		verticalAccuracy = 0;

	}


	void GeolocationEvent::Dispatch (GeolocationEvent* event) {

		if (GeolocationEvent::callback) {

			if (GeolocationEvent::eventObject->IsCFFIValue ()) {

				if (!init) {

					id_altitude = val_id ("altitude");
					id_code = val_id ("code");
					id_heading = val_id ("heading");
					id_horizontalAccuracy = val_id ("horizontalAccuracy");
					id_latitude = val_id ("latitude");
					id_longitude = val_id ("longitude");
					id_speed = val_id ("speed");
					id_timestamp = val_id ("timestamp");
					id_type = val_id ("type");
					id_verticalAccuracy = val_id ("verticalAccuracy");
					init = true;

				}

				value object = (value)GeolocationEvent::eventObject->Get ();

				alloc_field (object, id_altitude, alloc_float (event->altitude));
				alloc_field (object, id_code, alloc_int (event->code));
				alloc_field (object, id_heading, alloc_float (event->heading));
				alloc_field (object, id_horizontalAccuracy, alloc_float (event->horizontalAccuracy));
				alloc_field (object, id_latitude, alloc_float (event->latitude));
				alloc_field (object, id_longitude, alloc_float (event->longitude));
				alloc_field (object, id_speed, alloc_float (event->speed));
				alloc_field (object, id_timestamp, alloc_float (event->timestamp));
				alloc_field (object, id_type, alloc_int (event->type));
				alloc_field (object, id_verticalAccuracy, alloc_float (event->verticalAccuracy));

			} else {

				GeolocationEvent* eventObject = (GeolocationEvent*)GeolocationEvent::eventObject->Get ();

				eventObject->altitude = event->altitude;
				eventObject->code = event->code;
				eventObject->heading = event->heading;
				eventObject->horizontalAccuracy = event->horizontalAccuracy;
				eventObject->latitude = event->latitude;
				eventObject->longitude = event->longitude;
				eventObject->speed = event->speed;
				eventObject->timestamp = event->timestamp;
				eventObject->type = event->type;
				eventObject->verticalAccuracy = event->verticalAccuracy;

			}

			GeolocationEvent::callback->Call ();

		}

	}


}
