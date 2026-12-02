#include <system/Geolocation.h>
#include <system/GeolocationEvent.h>
#include <mutex>
#include <vector>


namespace lime {


	// More than a minute of locations, which is only reached while nothing takes them
	static const size_t MAX_QUEUED = 64;

	static bool dispatching = false;
	static std::mutex queueMutex;
	static std::vector<GeolocationEvent> queue;
	static void (*wakeHandler) () = 0;


	// Lets Update dispatch again when a listener it called throws
	struct DispatchScope {

		DispatchScope () { dispatching = true; }
		~DispatchScope () { dispatching = false; }

	};


	// The platforms report on their own threads and run loops, so what they report waits here for the
	// application's loop, which the wake handler ends the wait of
	static void Push (const GeolocationEvent& event) {

		{
			std::lock_guard<std::mutex> lock (queueMutex);
			if (queue.size () >= MAX_QUEUED) queue.erase (queue.begin ());
			queue.push_back (event);
		}

		if (wakeHandler) wakeHandler ();

	}


	void Geolocation::PushError (int code) {

		GeolocationEvent event;
		event.type = GEOLOCATION_ERROR;
		event.code = code;
		Push (event);

	}


	void Geolocation::PushLocation (double latitude, double longitude, double altitude, double horizontalAccuracy, double verticalAccuracy, double speed, double heading, double timestamp) {

		GeolocationEvent event;
		event.type = GEOLOCATION_UPDATE;
		event.latitude = latitude;
		event.longitude = longitude;
		event.altitude = altitude;
		event.horizontalAccuracy = horizontalAccuracy;
		event.verticalAccuracy = verticalAccuracy;
		event.speed = speed;
		event.heading = heading;
		event.timestamp = timestamp;
		Push (event);

	}


	void Geolocation::SetWakeHandler (void (*handler) ()) {

		wakeHandler = handler;

	}


	// Called by the application's loop on the main thread. A listener that runs the loop again, as a modal dialog
	// does, leaves the rest for the next update
	void Geolocation::Update () {

		if (dispatching || !GeolocationEvent::callback) return;

		std::vector<GeolocationEvent> events;

		{
			std::lock_guard<std::mutex> lock (queueMutex);
			if (queue.empty ()) return;
			events.swap (queue);
		}

		DispatchScope scope;

		for (size_t i = 0; i < events.size (); i++) {

			GeolocationEvent::Dispatch (&events[i]);

		}

	}


}
