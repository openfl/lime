package org.haxe.lime;


import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.AssetManager;
import android.graphics.Rect;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.text.InputType;
import android.view.DisplayCutout;
import android.util.DisplayMetrics;
import android.util.Log;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.OrientationEventListener;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.Manifest;
import org.haxe.extension.Extension;
import org.libsdl.app.SDLActivity;

import java.io.File;
import java.util.ArrayList;
import java.util.List;


public class GameActivity extends SDLActivity {


	private static AssetManager assetManager;
	private static List<Extension> extensions;
	private static DisplayMetrics metrics;
	private static Vibrator vibrator;
	private static OrientationEventListener orientationListener;
	private static HaxeObject deviceOrientationListener;
	private static int deviceOrientation = SDL_ORIENTATION_UNKNOWN;
	private static String pendingPermission;
	// Requests made while another was open, asked for in turn as each is answered
	private static final List<String> queuedPermissions = new ArrayList<String> ();

	private static final int LIME_PERMISSION_REQUEST = 0x4C4D;
	private static final String LIME_PERMISSION_PREFERENCES = "org.haxe.lime.permissions";

	public Handler handler;

	// The keyboard on the screen, as native code was last told of it
	private boolean screenKeyboardShown;
	private final Rect screenKeyboardArea = new Rect ();
	private boolean screenKeyboardUnlinked;


	// Lime's native code takes the keyboard as an event for the application's loop, from this thread, with
	// the area it covers in the pixels of SDL's surface
	private static native void onNativeScreenKeyboard (boolean shown, int x, int y, int width, int height);

	public static void setDeviceOrientationListener (HaxeObject object) {

		deviceOrientationListener = object;
		if (deviceOrientationListener != null)
		{
			deviceOrientationListener.call1("onOrientationChanged", deviceOrientation);
		}

	}

	public static double getDisplayXDPI () {

		if (metrics == null) {

			metrics = Extension.mainContext.getResources ().getDisplayMetrics ();

		}

		return metrics.xdpi;

	}

	// Read for each call, as a cutout's safe insets are the current rotation's, and the activity, which handles
	// orientation changes itself, isn't made again when the device turns (#2736)
	public static int[] getDisplaySafeAreaInsets () {

		int[] result = {0, 0, 0, 0};

		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {

			WindowInsets windowInsets = ((GameActivity)Extension.mainContext).getWindow ().getDecorView ().getRootWindowInsets ();
			DisplayCutout displayCutout = windowInsets != null ? windowInsets.getDisplayCutout () : null;

			if (displayCutout != null) {

				result[0] = displayCutout.getSafeInsetLeft ();
				result[1] = displayCutout.getSafeInsetTop ();
				result[2] = displayCutout.getSafeInsetRight ();
				result[3] = displayCutout.getSafeInsetBottom ();

			}

		}

		return result;

	}


	protected String[] getLibraries () {

		return new String[] {
			::foreach ndlls::"::name::",
			::end::"ApplicationMain"
		};

	}


	@Override protected String getMainSharedObject () {

		return "libApplicationMain.so";

	}


	@Override protected String getMainFunction () {

		return "hxcpp_main";

	}


	@Override protected void onActivityResult (int requestCode, int resultCode, Intent data) {

		for (Extension extension : extensions) {

			if (!extension.onActivityResult (requestCode, resultCode, data)) {

				return;

			}

		}

		super.onActivityResult (requestCode, resultCode, data);

	}


	@Override public void onBackPressed () {

		for (Extension extension : extensions) {

			if (!extension.onBackPressed ()) {

				return;

			}

		}

		super.onBackPressed ();

	}

	::if (ANDROID_TARGET_SDK_VERSION >= 33)::
	// An application that targets API 36 gets neither onBackPressed nor KEYCODE_BACK on
	// Android 16, only this callback. Before Android 16, unless the manifest opts in with
	// android:enableOnBackInvokedCallback, the callback is not called and the key arrives
	// as before.
	@android.annotation.TargetApi(33) private void registerBackCallback () {

		getOnBackInvokedDispatcher ().registerOnBackInvokedCallback (android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, new android.window.OnBackInvokedCallback () {

			@Override public void onBackInvoked () {

				for (Extension extension : extensions) {

					if (!extension.onBackPressed ()) {

						return;

					}

				}

				// The press reaches Haxe as the key did, as APP_CONTROL_BACK: an application
				// that cancels onKeyUp keeps it, and otherwise the task moves to the back
				SDLActivity.onNativeKeyDown (KeyEvent.KEYCODE_BACK);
				SDLActivity.onNativeKeyUp (KeyEvent.KEYCODE_BACK);

			}

		});

	}
	::end::


	::if (ANDROID_TARGET_SDK_VERSION >= 35)::
	// From API 35, Android 15 draws an application edge to edge, under the status and
	// navigation bars, and Android 16 doesn't let it opt out. SDL's layout is padded by
	// the bars, so a window that isn't fullscreen stays clear of them as it was before.
	// Fullscreen hides the bars, whose insets are then 0. A cutout is kept clear too,
	// unless the project asked to draw into it, as Android 15 takes the default mode as
	// "always".
	@android.annotation.TargetApi(30) private void keepClearOfSystemBars () {

		if (mLayout == null) return;

		mLayout.setOnApplyWindowInsetsListener (new View.OnApplyWindowInsetsListener () {

			@Override public WindowInsets onApplyWindowInsets (View view, WindowInsets insets) {

				int types = WindowInsets.Type.systemBars ();
				int cutoutMode = getWindow ().getAttributes ().layoutInDisplayCutoutMode;

				if (cutoutMode == WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT || cutoutMode == WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER) {

					types |= WindowInsets.Type.displayCutout ();

				}

				android.graphics.Insets bars = insets.getInsets (types);
				view.setPadding (bars.left, bars.top, bars.right, bars.bottom);
				return insets;

			}

		});

		mLayout.requestApplyInsets ();

	}
	::end::


	protected void onCreate (Bundle state) {

		super.onCreate (state);
		::if (ANDROID_TARGET_SDK_VERSION >= 35)::
		if (Build.VERSION.SDK_INT >= 35) {

			keepClearOfSystemBars ();

		}
		::end::

		orientationListener = new OrientationEventListener(this) {

			public void onOrientationChanged(int degrees) {

				int orientation = SDL_ORIENTATION_UNKNOWN;
				if (degrees >= 315 || (degrees >= 0 && degrees < 45))
				{
					orientation = SDL_ORIENTATION_PORTRAIT;
				}
				else if	(degrees >= 45 && degrees < 135)
				{
					orientation = SDL_ORIENTATION_LANDSCAPE_FLIPPED;
				}
				else if	(degrees >= 135 && degrees < 225)
				{
					orientation = SDL_ORIENTATION_PORTRAIT_FLIPPED;
				}
				else if	(degrees >= 225 && degrees < 315)
				{
					orientation = SDL_ORIENTATION_LANDSCAPE;
				}

				if (deviceOrientation != orientation) {
					deviceOrientation = orientation;
					if (deviceOrientationListener != null)
					{
						deviceOrientationListener.call1("onOrientationChanged", deviceOrientation);
					}
				}

			}

		};

		assetManager = getAssets ();

		if (checkSelfPermission(Manifest.permission.VIBRATE) == PackageManager.PERMISSION_GRANTED) {

			vibrator = (Vibrator)mSingleton.getSystemService (Context.VIBRATOR_SERVICE);

		}

		handler = new Handler (Looper.getMainLooper ());

		Extension.assetManager = assetManager;
		Extension.callbackHandler = handler;
		Extension.mainActivity = this;
		Extension.mainContext = this;
		Extension.mainView = mLayout;
		Extension.packageName = getApplicationContext ().getPackageName ();

		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {

			switch ("::ANDROID_DISPLAY_CUTOUT::") {

				case "always":
					getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
					break;

				case "never":
					getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER;
					break;

				case "shortEdges":
					getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
					break;

				case "default":
					getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT;
					break;

				default:
					getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT;
					break;

			}

		}

		if (extensions == null) {

			extensions = new ArrayList<Extension> ();
			::if (ANDROID_EXTENSIONS != null)::::foreach ANDROID_EXTENSIONS::
			extensions.add (new ::__current__:: ());::end::::end::

		}

		for (Extension extension : extensions) {

			extension.onCreate (state);

		}
		::if (ANDROID_TARGET_SDK_VERSION >= 33)::
		if (Build.VERSION.SDK_INT >= 33) {

			registerBackCallback ();

		}
		::end::

		watchScreenKeyboard ();

	}


	// Android lays the window out again as the keyboard is shown or hidden, where it resizes or pans the
	// window for it, and from API 30 dispatches the window's insets, which hold the keyboard's, as they
	// change, which is all it does where the application is drawn edge to edge
	private void watchScreenKeyboard () {

		if (mLayout == null) return;

		getWindow ().getDecorView ().getViewTreeObserver ().addOnGlobalLayoutListener (new ViewTreeObserver.OnGlobalLayoutListener () {

			@Override public void onGlobalLayout () {

				updateScreenKeyboard ();

			}

		});

		if (Build.VERSION.SDK_INT >= 30) {

			View watcher = new View (this);
			watcher.setOnApplyWindowInsetsListener (new View.OnApplyWindowInsetsListener () {

				@Override public WindowInsets onApplyWindowInsets (View view, WindowInsets insets) {

					updateScreenKeyboard ();
					return insets;

				}

			});
			mLayout.addView (watcher, new ViewGroup.LayoutParams (0, 0));

		}

	}


	private void updateScreenKeyboard () {

		if (mSurface == null || screenKeyboardUnlinked) return;

		View decor = getWindow ().getDecorView ();
		boolean shown = false;
		int top = 0;
		int height = 0;

		if (Build.VERSION.SDK_INT >= 30) {

			WindowInsets insets = decor.getRootWindowInsets ();

			if (insets != null && insets.isVisible (WindowInsets.Type.ime ())) {

				shown = true;
				height = insets.getInsets (WindowInsets.Type.ime ()).bottom;
				top = decor.getHeight () - height;

			}

		} else {

			// The keyboard pans or resizes the window, which shows the part of the screen above it
			Rect visible = new Rect ();
			decor.getWindowVisibleDisplayFrame (visible);
			int[] origin = new int[2];
			decor.getLocationOnScreen (origin);

			// The navigation bar can be below that too
			int bars = 0;

			if (Build.VERSION.SDK_INT >= 23) {

				WindowInsets insets = decor.getRootWindowInsets ();
				if (insets != null) bars = insets.getStableInsetBottom ();

			}

			int covered = origin[1] + decor.getHeight () - bars - visible.bottom;

			// A bar of the system's takes less, and a keyboard far more
			if (covered > decor.getHeight () / 6) {

				shown = true;
				height = covered;
				top = visible.bottom - origin[1];

			}

		}

		// SDL's window is its surface, which the window's insets and a panned window move
		int[] surface = new int[2];
		mSurface.getLocationInWindow (surface);
		int x = shown ? -surface[0] : 0;
		int y = shown ? top - surface[1] : 0;
		int width = shown ? decor.getWidth () : 0;

		if (shown == screenKeyboardShown && screenKeyboardArea.left == x && screenKeyboardArea.top == y && screenKeyboardArea.width () == width && screenKeyboardArea.height () == height) return;

		screenKeyboardShown = shown;
		screenKeyboardArea.set (x, y, x + width, y + height);

		try {

			onNativeScreenKeyboard (shown, x, y, width, height);

		} catch (UnsatisfiedLinkError e) {

			// Native code from before the screen keyboard, as an extension's own copy of Lime's might be
			Log.w ("GameActivity", "The screen keyboard can't be reported: " + e);
			screenKeyboardUnlinked = true;

		}

	}


	@Override protected void onDestroy () {

		for (Extension extension : extensions) {

			extension.onDestroy ();

		}

		super.onDestroy ();

	}


	@Override public void onLowMemory () {

		super.onLowMemory ();

		for (Extension extension : extensions) {

			extension.onLowMemory ();

		}

	}


	@Override protected void onNewIntent (final Intent intent) {

		for (Extension extension : extensions) {

			extension.onNewIntent (intent);

		}

		super.onNewIntent (intent);

	}


	@Override protected void onPause () {

		if (vibrator != null) {

			vibrator.cancel ();

		}

		orientationListener.disable();

		super.onPause ();

		for (Extension extension : extensions) {

			extension.onPause ();

		}

	}


	::if (ANDROID_TARGET_SDK_VERSION >= 23)::
	@Override public void onRequestPermissionsResult (int requestCode, String permissions[], int[] grantResults) {

		if (requestCode == LIME_PERMISSION_REQUEST) {

			// Without this, a refusal looks the same as never having asked. Only a refusal is recorded, and a
			// grant clears it, so a permission granted once that lapses later can be asked for again
			SharedPreferences.Editor editor = getSharedPreferences (LIME_PERMISSION_PREFERENCES, Context.MODE_PRIVATE).edit ();

			// The list is empty when the dialog is dismissed, which counts as a refusal of each permission it asked for
			if (permissions.length == 0 && pendingPermission != null) {

				for (String permission : pendingPermission.split (",")) {

					editor.putBoolean (permission, true);

				}

			}

			for (int i = 0; i < permissions.length; i++) {

				if (i < grantResults.length && grantResults[i] == PackageManager.PERMISSION_GRANTED) {

					editor.remove (permissions[i]);

				} else {

					editor.putBoolean (permissions[i], true);

				}

			}

			pendingPermission = null;

			editor.apply ();

			// The next request made while this one was open
			if (!queuedPermissions.isEmpty () && Build.VERSION.SDK_INT >= 23) {

				pendingPermission = queuedPermissions.remove (0);
				requestPermissions (pendingPermission.split (","), LIME_PERMISSION_REQUEST);

			}

			return;

		}

		for (Extension extension : extensions) {

			if (!extension.onRequestPermissionsResult (requestCode, permissions, grantResults)) {

				return;

			}

		}

		super.onRequestPermissionsResult (requestCode, permissions, grantResults);

	}
	::end::


	@Override protected void onRestart () {

		super.onRestart ();

		for (Extension extension : extensions) {

			extension.onRestart ();

		}

	}


	@Override protected void onResume () {

		super.onResume ();

		orientationListener.enable();

		for (Extension extension : extensions) {

			extension.onResume ();

		}

	}


	@Override protected void onRestoreInstanceState (Bundle savedState) {

		super.onRestoreInstanceState (savedState);

		for (Extension extension : extensions) {

			extension.onRestoreInstanceState (savedState);

		}

	}


	@Override protected void onSaveInstanceState (Bundle outState) {

		super.onSaveInstanceState (outState);

		for (Extension extension : extensions) {

			extension.onSaveInstanceState (outState);

		}

	}


	@Override protected void onStart () {

		super.onStart ();

		for (Extension extension : extensions) {

			extension.onStart ();

		}

	}


	@Override protected void onStop () {

		super.onStop ();

		for (Extension extension : extensions) {

			extension.onStop ();

		}

	}


	::if (ANDROID_TARGET_SDK_VERSION >= 14)::
	@Override public void onTrimMemory (int level) {

		if (Build.VERSION.SDK_INT >= 14) {

			super.onTrimMemory (level);

			for (Extension extension : extensions) {

				extension.onTrimMemory (level);

			}

		}

	}
	::end::


	public static void openFile (String path) {

		try {

			// A content:// URI, which the viewer is granted to read, as Android refuses a file:// URI from SDK 24
			if (Extension.mainContext.getPackageManager ().resolveContentProvider (OpenFileProvider.getAuthority (Extension.mainContext), 0) == null) {

				Log.e ("GameActivity", "openFile needs org.haxe.lime.OpenFileProvider, which a manifest template copied from an earlier Lime doesn't declare");
				return;

			}

			Uri uri = OpenFileProvider.getUri (Extension.mainContext, new File (path));

			Intent intent = new Intent ();
			intent.setAction (Intent.ACTION_VIEW);
			intent.setDataAndType (uri, OpenFileProvider.getMimeType (path));
			intent.addFlags (Intent.FLAG_GRANT_READ_URI_PERMISSION);

			Extension.mainActivity.startActivity (intent);

		} catch (Exception e) {

			Log.e ("GameActivity", e.toString ());
			return;

		}

	}


	public static void openURL (String url, String target) {

		Intent browserIntent = new Intent (Intent.ACTION_VIEW).setData (Uri.parse (url));

		try {

			Extension.mainActivity.startActivity (browserIntent);

		} catch (Exception e) {

			Log.e ("GameActivity", e.toString ());
			return;

		}

	}


	public static void postUICallback (final long handle) {

		Extension.callbackHandler.post (new Runnable () {

			@Override public void run () {

				Lime.onCallback (handle);

			}

		});

	}


	// 0 when the user has not been asked, 1 when granted and 2 when refused
	public static int getPermissionStatus (String permission) {

		if (mSingleton == null) {

			return 0;

		}

		SharedPreferences preferences = mSingleton.getSharedPreferences (LIME_PERMISSION_PREFERENCES, Context.MODE_PRIVATE);

		if (mSingleton.checkPermission (permission, android.os.Process.myPid (), android.os.Process.myUid ()) == PackageManager.PERMISSION_GRANTED) {

			// Granted since, in the settings: a refusal recorded before no longer holds
			if (preferences.contains (permission)) preferences.edit ().remove (permission).apply ();
			return 1;

		}

		if (Build.VERSION.SDK_INT < 23) {

			// Granted at install or not at all, from the manifest
			return 2;

		}

		boolean refused = preferences.getBoolean (permission, false);
		return (refused || mSingleton.shouldShowRequestPermissionRationale (permission)) ? 2 : 0;

	}


	// The answer is read back with getPermissionStatus once onRequestPermissionsResult records it. Permissions
	// separated by commas are asked for in one dialog, as Android 12 and later want the two location permissions
	public static void requestPermission (final String permission) {

		if (mSingleton == null || Build.VERSION.SDK_INT < 23) {

			return;

		}

		mSingleton.runOnUiThread (new Runnable () {

			@Override public void run () {

				// Android answers a request made while another is open at once, with empty lists, which was
				// recorded as a refusal of this one without its dialog being shown: it waits its turn instead
				if (pendingPermission != null) {

					if (!permission.equals (pendingPermission) && !queuedPermissions.contains (permission)) {

						queuedPermissions.add (permission);

					}

					return;

				}

				pendingPermission = permission;
				mSingleton.requestPermissions (permission.split (","), LIME_PERMISSION_REQUEST);

			}

		});

	}


	// What the keyboard on the screen is told of the text it types, as lime.ui.TextInputType and
	// lime.ui.TextInputReturnKey name it
	public static void setTextInputType (String type, String returnKey) {

		int inputType = InputType.TYPE_CLASS_TEXT;
		int imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN;

		if ("password".equals (type)) {

			inputType |= InputType.TYPE_TEXT_VARIATION_PASSWORD;
			imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;

		} else if ("email".equals (type)) {

			inputType |= InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS;

		} else if ("default".equals (returnKey)) {

			// The return key begins a new line, where a field of one line has it say what it does
			inputType |= InputType.TYPE_TEXT_FLAG_MULTI_LINE;

		}

		if ("done".equals (returnKey)) imeOptions |= EditorInfo.IME_ACTION_DONE;
		else if ("go".equals (returnKey)) imeOptions |= EditorInfo.IME_ACTION_GO;
		else if ("next".equals (returnKey)) imeOptions |= EditorInfo.IME_ACTION_NEXT;
		else if ("search".equals (returnKey)) imeOptions |= EditorInfo.IME_ACTION_SEARCH;
		else if ("send".equals (returnKey)) imeOptions |= EditorInfo.IME_ACTION_SEND;

		setTextInputOptions (inputType, imeOptions);

	}


	public static void vibrate (int period, int duration) {

		if (vibrator == null || !vibrator.hasVibrator () || period < 0 || duration <= 0) {

			return;

		}

		if (period == 0) {

			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {

				vibrator.vibrate (VibrationEffect.createOneShot (duration, VibrationEffect.DEFAULT_AMPLITUDE));

			} else {

				vibrator.vibrate (duration);

			}

		} else {

			// each period has two halves (vibrator off/vibrator on), and each half requires a separate entry in the array
			int periodMS = (int)Math.ceil (period / 2.0);
			int count = (int)Math.ceil (duration / (double) periodMS);
			long[] pattern = new long[count];

			// the first entry is the delay before vibration starts, so leave it as 0
			for (int i = 1; i < count; i++) {

				pattern[i] = periodMS;

			}

			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {

				vibrator.vibrate (VibrationEffect.createWaveform (pattern, -1));

			} else {

				vibrator.vibrate (pattern, -1);

			}

		}

	}


}
