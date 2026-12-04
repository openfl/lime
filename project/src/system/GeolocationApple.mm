#include <system/Geolocation.h>
#import <CoreLocation/CoreLocation.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>


// CoreLocation is found as the application runs, and Lime's own code names none of its classes, constants or
// functions, so an iOS application links it only when it reads the location, with
// <config:ios location-usage-description="..." />. App Store Connect asks an application that links the calls
// asking for the location to say why it reads it. macOS links it with Lime.


@interface LimeGeolocationDelegate : NSObject <CLLocationManagerDelegate>
@end


namespace lime {


	// CLAuthorizationStatus, whose names after the first three are newer than the systems Lime is built for
	static const int AUTHORIZATION_NOT_DETERMINED = 0;
	static const int AUTHORIZATION_RESTRICTED = 1;
	static const int AUTHORIZATION_DENIED = 2;
	static const int AUTHORIZATION_ALWAYS = 3;
	static const int AUTHORIZATION_WHEN_IN_USE = 4;

	// CLError's kCLErrorDenied
	static const NSInteger ERROR_DENIED = 1;

	static CLLocationManager* manager = nil;
	static LimeGeolocationDelegate* delegate = nil;
	static bool updating = false;
	static bool warned = false;


	static Class GetManagerClass () {

		return NSClassFromString (@"CLLocationManager");

	}


	// Without its usage description, the system never asks the user, and gives the application no location
	static bool HasUsageDescription () {

		NSDictionary* info = [[NSBundle mainBundle] infoDictionary];
		if ([info objectForKey:@"NSLocationWhenInUseUsageDescription"] != nil) return true;

		#ifdef HX_MACOS
		if ([info objectForKey:@"NSLocationUsageDescription"] != nil) return true;
		#endif

		if (!warned) {

			#ifdef HX_MACOS
			printf ("Geolocation needs <config:mac location-usage-description=\"...\" /> in project.xml, without which macOS gives no location\n");
			#else
			printf ("Geolocation needs <config:ios location-usage-description=\"...\" /> in project.xml, without which iOS gives no location\n");
			#endif
			warned = true;

		}

		return false;

	}


	// CoreLocation's constants for each GeolocationAccuracy, written out as they are only found as it runs
	static CLLocationAccuracy GetAccuracy (int accuracy) {

		switch (accuracy) {

			case GEOLOCATION_ACCURACY_BEST_FOR_NAVIGATION: return -2;
			case GEOLOCATION_ACCURACY_NEAREST_TEN_METERS: return 10;
			case GEOLOCATION_ACCURACY_HUNDRED_METERS: return 100;
			case GEOLOCATION_ACCURACY_KILOMETER: return 1000;
			case GEOLOCATION_ACCURACY_THREE_KILOMETERS: return 3000;
			default: return -1;

		}

	}


	// Made on the main thread, where Lime runs, whose run loop CoreLocation reports on
	static CLLocationManager* GetManager () {

		if (!manager) {

			Class managerClass = GetManagerClass ();
			if (!managerClass) return nil;

			manager = [[managerClass alloc] init];
			delegate = [[LimeGeolocationDelegate alloc] init];
			manager.delegate = delegate;

		}

		return manager;

	}


	static int GetAuthorizationStatus () {

		Class managerClass = GetManagerClass ();
		if (!managerClass) return AUTHORIZATION_DENIED;

		if (@available (macOS 11.0, iOS 14.0, *)) {

			CLLocationManager* current = GetManager ();
			return current ? (int)current.authorizationStatus : AUTHORIZATION_DENIED;

		}

		// The class's own, which macOS 11 and iOS 14 replace with the manager's
		#pragma clang diagnostic push
		#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		return (int)[managerClass authorizationStatus];
		#pragma clang diagnostic pop

	}


	int Geolocation::GetPermissionStatus () {

		@autoreleasepool {

			switch (GetAuthorizationStatus ()) {

				case AUTHORIZATION_ALWAYS:
				case AUTHORIZATION_WHEN_IN_USE:
					return 1;

				case AUTHORIZATION_NOT_DETERMINED:
					return HasUsageDescription () ? 0 : 2;

				default:
					return 2;

			}

		}

	}


	bool Geolocation::IsSupported () {

		return GetManagerClass () != nil;

	}


	void Geolocation::RequestPermission () {

		@autoreleasepool {

			CLLocationManager* current = GetManager ();
			if (!current || !HasUsageDescription ()) return;

			if (@available (macOS 10.15, iOS 8.0, *)) {

				[current requestWhenInUseAuthorization];

			} else if (!updating) {

				// Earlier versions of macOS ask as the location is first read, which stops once the user answers
				[current startUpdatingLocation];

			}

		}

	}


	bool Geolocation::Start (int accuracy, int interval) {

		@autoreleasepool {

			CLLocationManager* current = GetManager ();
			if (!current) return false;

			// The system reports as the location changes, so the interval is only a hint, which it has no use for
			current.desiredAccuracy = GetAccuracy (accuracy);
			updating = true;
			[current startUpdatingLocation];
			return true;

		}

	}


	void Geolocation::Stop () {

		@autoreleasepool {

			updating = false;
			if (manager) [manager stopUpdatingLocation];

		}

	}


	static void OnAuthorizationChange () {

		// Where reading the location asked, it is read no longer than the answer
		if (!updating && manager && GetAuthorizationStatus () != AUTHORIZATION_NOT_DETERMINED) [manager stopUpdatingLocation];

	}


	static void OnError (NSError* error) {

		if (!updating) return;

		if ([[error domain] isEqualToString:@"kCLErrorDomain"] && [error code] == ERROR_DENIED) {

			// The user or the system stopped allowing it, which CoreLocation goes on reporting until it is stopped
			updating = false;
			[manager stopUpdatingLocation];
			Geolocation::PushError (GEOLOCATION_PERMISSION_DENIED);

		} else {

			// kCLErrorLocationUnknown and the rest, after which CoreLocation keeps trying
			Geolocation::PushError (GEOLOCATION_POSITION_UNAVAILABLE);

		}

	}


	static void OnLocations (NSArray* locations) {

		if (!updating) return;

		for (CLLocation* location in locations) {

			// A negative accuracy says that the value it goes with is not known
			double horizontalAccuracy = location.horizontalAccuracy;
			if (horizontalAccuracy < 0) continue;

			double verticalAccuracy = location.verticalAccuracy;
			double altitude = verticalAccuracy >= 0 ? location.altitude : NAN;
			double speed = location.speed >= 0 ? location.speed : NAN;
			double heading = location.course >= 0 ? location.course : NAN;
			double timestamp = [location.timestamp timeIntervalSince1970] * 1000.0;

			Geolocation::PushLocation (location.coordinate.latitude, location.coordinate.longitude, altitude, horizontalAccuracy, verticalAccuracy >= 0 ? verticalAccuracy : NAN, speed, heading, timestamp);

		}

	}


}


@implementation LimeGeolocationDelegate

- (void)locationManager:(CLLocationManager*)manager didUpdateLocations:(NSArray*)locations {

	lime::OnLocations (locations);

}

- (void)locationManager:(CLLocationManager*)manager didFailWithError:(NSError*)error {

	lime::OnError (error);

}

- (void)locationManager:(CLLocationManager*)manager didChangeAuthorizationStatus:(CLAuthorizationStatus)status {

	lime::OnAuthorizationChange ();

}

- (void)locationManagerDidChangeAuthorization:(CLLocationManager*)manager {

	lime::OnAuthorizationChange ();

}

@end
