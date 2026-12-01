#include <system/CFFI.h>
#include <system/Geolocation.h>
#include <system/GeolocationEvent.h>
#include <stdlib.h>


namespace lime {


	void lime_geolocation_event_manager_register (value callback, value eventObject) {

		GeolocationEvent::callback = new ValuePointer (callback);
		GeolocationEvent::eventObject = new ValuePointer (eventObject);

	}


	HL_PRIM void HL_NAME(hl_geolocation_event_manager_register) (vclosure* callback, GeolocationEvent* eventObject) {

		GeolocationEvent::callback = new ValuePointer (callback);
		GeolocationEvent::eventObject = new ValuePointer ((vobj*)eventObject);

	}


	int lime_geolocation_get_permission_status () {

		return Geolocation::GetPermissionStatus ();

	}


	HL_PRIM int HL_NAME(hl_geolocation_get_permission_status) () {

		return Geolocation::GetPermissionStatus ();

	}


	bool lime_geolocation_is_supported () {

		return Geolocation::IsSupported ();

	}


	HL_PRIM bool HL_NAME(hl_geolocation_is_supported) () {

		return Geolocation::IsSupported ();

	}


	void lime_geolocation_request_permission () {

		Geolocation::RequestPermission ();

	}


	HL_PRIM void HL_NAME(hl_geolocation_request_permission) () {

		Geolocation::RequestPermission ();

	}


	bool lime_geolocation_start (int accuracy, int interval) {

		return Geolocation::Start (accuracy, interval);

	}


	HL_PRIM bool HL_NAME(hl_geolocation_start) (int accuracy, int interval) {

		return Geolocation::Start (accuracy, interval);

	}


	void lime_geolocation_stop () {

		Geolocation::Stop ();

	}


	HL_PRIM void HL_NAME(hl_geolocation_stop) () {

		Geolocation::Stop ();

	}


	// For the unit tests: a location or an error queued as a platform queues it, which the application's own loop
	// then dispatches. The location's eight values come as text, separated by spaces, as HashLink's JIT passes only
	// six floating-point arguments in registers on x86-64 Linux and macOS, where a C function looks for eight
	static bool PushTestEvent (int type, int code, const char* values) {

		switch (type) {

			case GEOLOCATION_ERROR:

				Geolocation::PushError (code);
				return true;

			case GEOLOCATION_UPDATE: {

				double value[8];
				const char* next = values ? values : "";

				for (int i = 0; i < 8; i++) {

					char* end = 0;
					value[i] = strtod (next, &end);
					if (end == next) return false;
					next = end;

				}

				Geolocation::PushLocation (value[0], value[1], value[2], value[3], value[4], value[5], value[6], value[7]);
				return true;

			}

			default:

				return false;

		}

	}


	bool lime_geolocation_test_push_event (int type, int code, HxString values) {

		return PushTestEvent (type, code, hxs_utf8 (values, nullptr));

	}


	HL_PRIM bool HL_NAME(hl_geolocation_test_push_event) (int type, int code, hl_vstring* values) {

		return PushTestEvent (type, code, values ? (const char*)hl_to_utf8 ((const uchar*)values->bytes) : NULL);

	}


	DEFINE_PRIME2v (lime_geolocation_event_manager_register);
	DEFINE_PRIME0 (lime_geolocation_get_permission_status);
	DEFINE_PRIME0 (lime_geolocation_is_supported);
	DEFINE_PRIME0v (lime_geolocation_request_permission);
	DEFINE_PRIME2 (lime_geolocation_start);
	DEFINE_PRIME0v (lime_geolocation_stop);
	DEFINE_PRIME3 (lime_geolocation_test_push_event);


	#define _TGEOLOCATION_EVENT _OBJ (_F64 _I32 _F64 _F64 _F64 _F64 _F64 _F64 _I32 _F64)

	DEFINE_HL_PRIM (_VOID, hl_geolocation_event_manager_register, _FUN (_VOID, _NO_ARG) _TGEOLOCATION_EVENT);
	DEFINE_HL_PRIM (_I32, hl_geolocation_get_permission_status, _NO_ARG);
	DEFINE_HL_PRIM (_BOOL, hl_geolocation_is_supported, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_geolocation_request_permission, _NO_ARG);
	DEFINE_HL_PRIM (_BOOL, hl_geolocation_start, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_geolocation_stop, _NO_ARG);
	DEFINE_HL_PRIM (_BOOL, hl_geolocation_test_push_event, _I32 _I32 _STRING);


}


extern "C" int lime_geolocation_register_prims () {

	return 0;

}
