#include <system/Geolocation.h>


namespace lime {


	// Windows and Linux have no location for Lime yet, as AIR has none on the desktop. Windows.Devices.Geolocation
	// and GeoClue could give one later
	int Geolocation::GetPermissionStatus () {

		return 2;

	}


	bool Geolocation::IsSupported () {

		return false;

	}


	void Geolocation::RequestPermission () {}


	bool Geolocation::Start (int accuracy, int interval) {

		return false;

	}


	void Geolocation::Stop () {}


}
