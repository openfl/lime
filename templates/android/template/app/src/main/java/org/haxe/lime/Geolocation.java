package org.haxe.lime;


import android.Manifest;
import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Looper;
import android.util.Log;
import org.haxe.extension.Extension;

import java.util.ArrayList;
import java.util.List;


// The device's location through LocationManager, for lime.system.Geolocation. Lime's native code calls it through
// JNI, and it hands each location and error back through the native methods, on the main thread's looper, which
// queue them for the application's own thread.
public class Geolocation {


	private static final String TAG = "Geolocation";

	// GeolocationError's values
	private static final int PERMISSION_DENIED = 1;
	private static final int POSITION_UNAVAILABLE = 2;

	// GeolocationAccuracy's NEAREST_TEN_METERS, and the finer accuracies before it, which need the GPS
	private static final int NEAREST_TEN_METERS = 2;

	private static final String[] PERMISSIONS = new String[] { Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION };

	private static Listener listener;


	private static native void onError (int code);
	private static native void onLocation (double latitude, double longitude, double altitude, double horizontalAccuracy, double verticalAccuracy, double speed, double heading, double timestamp);


	// 0 when the user has not been asked, 1 when either location permission is granted, and 2 when each one the
	// manifest lists is refused, or it lists neither
	public static int getPermissionStatus () {

		String[] permissions = getDeclaredPermissions ();
		if (permissions.length == 0) return 2;

		int status = 2;

		for (String permission : permissions) {

			int each = GameActivity.getPermissionStatus (permission);
			if (each == 1) return 1;
			if (each == 0) status = 0;

		}

		return status;

	}


	public static boolean isSupported () {

		LocationManager manager = getManager ();
		if (manager == null) return false;

		List<String> providers = manager.getAllProviders ();
		return providers.contains (LocationManager.GPS_PROVIDER) || providers.contains (LocationManager.NETWORK_PROVIDER);

	}


	// Both permissions are asked for in one dialog, as Android 12 and later want, where the user can choose an
	// approximate location. One the manifest doesn't list would be refused without a dialog
	public static void requestPermission () {

		String[] permissions = getDeclaredPermissions ();
		if (permissions.length == 0) return;

		StringBuilder names = new StringBuilder ();

		for (String permission : permissions) {

			if (names.length () > 0) names.append (',');
			names.append (permission);

		}

		GameActivity.requestPermission (names.toString ());

	}


	// The GPS gives the finer accuracies, with the network's location until it has a fix, and the network the
	// coarser ones, or the GPS where there is no network provider. The GPS needs ACCESS_FINE_LOCATION
	public static synchronized boolean start (int accuracy, int interval) {

		LocationManager manager = getManager ();
		if (manager == null) return false;

		stop ();

		List<String> available = manager.getAllProviders ();
		boolean fine = isGranted (Manifest.permission.ACCESS_FINE_LOCATION);
		boolean gps = fine && available.contains (LocationManager.GPS_PROVIDER);
		boolean network = available.contains (LocationManager.NETWORK_PROVIDER);

		List<String> providers = new ArrayList<String> ();
		if (gps && (accuracy <= NEAREST_TEN_METERS || !network)) providers.add (LocationManager.GPS_PROVIDER);
		if (network) providers.add (LocationManager.NETWORK_PROVIDER);
		if (providers.isEmpty ()) return false;

		Listener started = new Listener (manager, providers);

		try {

			for (String provider : providers) {

				manager.requestLocationUpdates (provider, Math.max (interval, 0), 0, started, Looper.getMainLooper ());

			}

		} catch (SecurityException e) {

			manager.removeUpdates (started);
			Log.w (TAG, "The location was refused: " + e);
			onError (PERMISSION_DENIED);
			return true;

		} catch (IllegalArgumentException e) {

			manager.removeUpdates (started);
			Log.w (TAG, "The location could not be watched: " + e);
			return false;

		}

		listener = started;

		// A provider that is off says nothing until it is switched on, so an application with each one off is told
		if (!started.anyEnabled ()) onError (POSITION_UNAVAILABLE);

		return true;

	}


	public static synchronized void stop () {

		if (listener == null) return;

		listener.manager.removeUpdates (listener);
		listener = null;

	}


	private static String[] getDeclaredPermissions () {

		List<String> declared = new ArrayList<String> ();
		Context context = Extension.mainContext;
		if (context == null) return new String[0];

		try {

			PackageInfo info = context.getPackageManager ().getPackageInfo (context.getPackageName (), PackageManager.GET_PERMISSIONS);

			if (info.requestedPermissions != null) {

				for (String permission : PERMISSIONS) {

					for (String requested : info.requestedPermissions) {

						if (permission.equals (requested)) declared.add (permission);

					}

				}

			}

		} catch (PackageManager.NameNotFoundException e) {}

		return declared.toArray (new String[declared.size ()]);

	}


	private static LocationManager getManager () {

		Context context = Extension.mainContext;
		return context != null ? (LocationManager)context.getSystemService (Context.LOCATION_SERVICE) : null;

	}


	private static boolean isGranted (String permission) {

		Context context = Extension.mainContext;
		return context != null && context.checkPermission (permission, android.os.Process.myPid (), android.os.Process.myUid ()) == PackageManager.PERMISSION_GRANTED;

	}


	// One for each start, so what a listener stopped since still hears is dropped
	private static class Listener implements LocationListener {


		private final LocationManager manager;
		private final List<String> providers;


		Listener (LocationManager manager, List<String> providers) {

			this.manager = manager;
			this.providers = providers;

		}


		boolean anyEnabled () {

			for (String provider : providers) {

				if (manager.isProviderEnabled (provider)) return true;

			}

			return false;

		}


		private boolean isCurrent () {

			synchronized (Geolocation.class) {

				return listener == this;

			}

		}


		@Override public void onLocationChanged (Location location) {

			if (!isCurrent () || location == null) return;

			double altitude = location.hasAltitude () ? location.getAltitude () : Double.NaN;
			double horizontalAccuracy = location.hasAccuracy () ? location.getAccuracy () : Double.NaN;
			double verticalAccuracy = (Build.VERSION.SDK_INT >= 26 && location.hasVerticalAccuracy ()) ? location.getVerticalAccuracyMeters () : Double.NaN;
			double speed = location.hasSpeed () ? location.getSpeed () : Double.NaN;
			double heading = location.hasBearing () ? location.getBearing () : Double.NaN;

			onLocation (location.getLatitude (), location.getLongitude (), altitude, horizontalAccuracy, verticalAccuracy, speed, heading, (double)location.getTime ());

		}


		@Override public void onProviderDisabled (String provider) {

			if (isCurrent () && !anyEnabled ()) onError (POSITION_UNAVAILABLE);

		}


		@Override public void onProviderEnabled (String provider) {}


		// Before Android 11 this has no default, and Android calls it
		@Override public void onStatusChanged (String provider, int status, Bundle extras) {}


	}


}
