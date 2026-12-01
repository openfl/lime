import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the Android template's Java, and the native code only Android runs, do where no device runs here: the sources
	are read, as DesktopSourceTest reads the native ones for platforms the tests can't run on. Code is read without its
	comments, as DesktopSourceTest reads it, apart from the first test, which predates that.
**/
@:access(DesktopSourceTest)
class AndroidSourceTest extends Test
{
	public function new()
	{
		super();
	}

	// GameActivity kept a flag for each permission it had asked for, to tell a refusal from never having asked, and set
	// it for every permission in the result, granted or not. So a permission granted once and lapsed since (granted
	// "Only this time", reset for an app not used in months, revoked in the settings) read as refused, and was never
	// asked for again (#2577). Only a refusal is recorded, from each permission's own result, and a grant clears it, in
	// the result or when the status is read
	public function testOnlyARefusedPermissionIsRecordedAsRefused():Void
	{
		var source = File.getContent(Path.combine(LimeRepo.path(), "templates/android/template/app/src/main/java/org/haxe/lime/GameActivity.java"));
		var handler = bodyOf(source, "public void onRequestPermissionsResult");
		var block = handler != null ? bodyOf(handler, "if (requestCode == LIME_PERMISSION_REQUEST)") : null;
		var status = bodyOf(source, "public static int getPermissionStatus");
		Assert.isTrue(block != null && status != null, "GameActivity.java has no LIME_PERMISSION_REQUEST result handler or getPermissionStatus");
		if (block == null || status == null) return;

		Assert.isTrue(block.indexOf("grantResults") > -1 && ~/PERMISSION_DENIED|PERMISSION_GRANTED/.match(block),
			"onRequestPermissionsResult records every permission in the result as asked, without looking at whether it was granted");
		Assert.isTrue(~/\.remove\s*\(|putBoolean\s*\([^;]*,\s*false\s*\)/.match(block + status),
			"nothing clears a permission's refusal once it is granted, so one that lapses later reads as refused");
	}

	// Android answers a permission request made while another is still on screen at once, with empty lists, as a cancel
	// ("Can request only one set of permissions at a time"), and GameActivity took an empty answer for a refusal of the
	// permission it had asked for last. So asking for the camera and then the microphone, as a video call does, recorded
	// the microphone as refused without showing its dialog, and AudioInput.requestPermission() asks only for a
	// permission whose status is undetermined, so it was never asked for again. A request waits for the one before it to
	// be answered, or an empty answer isn't taken for a refusal
	public function testARequestMadeWhileAnotherIsOpenIsNotRecordedAsRefused():Void
	{
		var source = code("templates/android/template/app/src/main/java/org/haxe/lime/GameActivity.java");
		var request = bodyOf(source, "public static void requestPermission");
		var handler = bodyOf(source, "public void onRequestPermissionsResult");
		var block = handler != null ? bodyOf(handler, "if (requestCode == LIME_PERMISSION_REQUEST)") : null;
		Assert.isTrue(request != null && block != null, "GameActivity.java has no requestPermission or LIME_PERMISSION_REQUEST result handler");
		if (request == null || block == null) return;

		var ask = request.indexOf("requestPermissions");
		var waits = ask > -1 && ~/pendingPermission\s*!=\s*null|pendingPermission\s*==\s*null|queue|pending\w*\s*\.\s*(add|offer|push)\s*\(/i.match(request.substring(0, ask));
		var empty = bodyOf(block, "if (permissions.length == 0");
		var emptyIsRefusal = empty != null && ~/putBoolean\s*\(/.match(empty);
		Assert.isTrue(waits || !emptyIsRefusal,
			"a permission request made while another is open gets Android's empty answer at once, which is recorded as a refusal of the permission asked for last");
	}

	// SDL 2.32.10's SDLActivity sets the window's cutout mode to SHORT_EDGES with every change of window style, which SDL
	// sends as a fullscreen window is made, so the project's display-cutout, which GameActivity sets as it starts, was
	// replaced, and keepClearOfSystemBars, which reads the mode to know whether to keep clear of the cutout, stopped
	// doing so. SDL 2.30.12 in Lime 8.3 had no such line
	public function testTheProjectsDisplayCutoutModeIsKept():Void
	{
		var source = code("templates/android/template/app/src/main/java/org/libsdl/app/SDLActivity.java");
		var start = source.indexOf("case COMMAND_CHANGE_WINDOW_STYLE:");
		Assert.isTrue(start > -1, "SDLActivity.java handles no COMMAND_CHANGE_WINDOW_STYLE");
		if (start < 0) return;

		var end = source.indexOf("case COMMAND_", start + 1);
		var style = source.substring(start, end > -1 ? end : source.length);
		Assert.isFalse(~/layoutInDisplayCutoutMode\s*=\s*WindowManager\s*\.\s*LayoutParams\s*\.\s*LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES/.match(style),
			"SDLActivity sets the cutout mode to SHORT_EDGES with each window style change, over the project's display-cutout");
	}

	// GameActivity kept the first DisplayCutout it read in a static and gave its insets from then on. The insets are the
	// rotation's, and the activity isn't made again when the device turns, as it handles orientation changes itself, so
	// Display.safeArea kept the first orientation's insets: a top inset in landscape, say. The cutout is read for each
	// call, or forgotten when the configuration or the insets change (#2736)
	public function testTheSafeAreaIsReadForTheCurrentRotation():Void
	{
		var source = code("templates/android/template/app/src/main/java/org/haxe/lime/GameActivity.java");
		var insets = bodyOf(source, "public static int[] getDisplaySafeAreaInsets");
		Assert.notNull(insets, "GameActivity.java has no getDisplaySafeAreaInsets");
		if (insets == null) return;

		var cachedOnce = ~/if\s*\(\s*displayCutout\s*==\s*null\s*\)/.match(insets);
		var forgotten = ~/displayCutout\s*=\s*null\s*;/.match(source.split(insets).join(""));
		Assert.isFalse(cachedOnce && !forgotten, "the display cutout is read once and kept, so the safe area keeps the insets of the first rotation");
	}

	// openFile gave the file to the app that opens it as a file:// URI, which Android refuses for an application that
	// targets SDK 24 or higher, with a FileUriExposedException, and Lime's default target is 36. The exception was caught
	// and logged, so System.openFile() opened nothing on Android (#2735)
	public function testOpenFileDoesNotHandAFileURIToAnotherApp():Void
	{
		var source = code("templates/android/template/app/src/main/java/org/haxe/lime/GameActivity.java");
		var open = bodyOf(source, "public static void openFile");
		Assert.notNull(open, "GameActivity.java has no openFile");
		if (open == null) return;

		Assert.isFalse(~/Uri\s*\.\s*fromFile\s*\(/.match(open), "openFile hands another app a file:// URI, which Android refuses from SDK 24");
	}

	// JNI.getEnv() gave the JNIEnv pointer as a plain number. ART allocates it on the heap, whose addresses carry a tag
	// in their top byte on 64-bit Android from Android 11, which #2495 stopped turning off for Lime's applications, and a
	// double can't hold such an address, so it was rounded. #2495 gives such addresses as DataPointers, which keep them
	// (#2733)
	public function testTheJNIEnvironmentIsGivenWhole():Void
	{
		var bindings = [
			{file: "project/src/system/JNI.cpp", name: "lime_jni_get_env ("},
			{file: "project/src/ExternalInterface.cpp", name: "lime_jni_getenv ("},
			{file: "project/src/ExternalInterface.cpp", name: "HL_NAME(hl_jni_getenv) ("}
		];

		for (binding in bindings)
		{
			var body = bodyOf(code(binding.file), binding.name);
			Assert.notNull(body, binding.file + " has no " + binding.name);
			if (body == null) continue;

			var plain = ~/DataPointerFromAddress\s*\(\s*\(\s*uintptr_t\s*\)\s*[^)]*\)/g.replace(body, "");
			Assert.isFalse(~/return\s*\(\s*uintptr_t\s*\)/.match(plain), binding.name + "...) gives the JNIEnv pointer as a plain number, which rounds an address Android has tagged");
		}
	}

	// A Java exception from a static method is cleared and thrown to Haxe, but one from a member method was left pending,
	// so the next JNI call aborted where CheckJNI runs, as it does for a debuggable application, and misbehaved where it
	// doesn't. And a static call pushes a local frame that it popped only on its way out without an exception, so a call
	// that threw, or whose arguments couldn't be passed, left a frame and its references on the SDL thread, which never
	// returns to Java to free them (#2737)
	public function testAJavaExceptionFromAMemberCallIsClearedAndEveryLocalFrameIsPopped():Void
	{
		var source = code("project/src/system/JNI.cpp");
		var member = bodyOf(source, "value CallMember (");
		var call = bodyOf(source, "value CallStatic (");
		Assert.isTrue(member != null && call != null, "JNI.cpp has no CallMember or CallStatic");
		if (member == null || call == null) return;

		Assert.isTrue(~/CheckException\s*\(|ExceptionCheck\s*\(|ExceptionOccurred\s*\(/.match(member),
			"CallMember never checks for a Java exception, which is left pending for the next JNI call");

		var badArguments = bodyOf(call, "if (!HaxeToJNIArgs");
		Assert.isTrue(badArguments == null || badArguments.indexOf("PopLocalFrame") > -1,
			"CallStatic returns for arguments it can't pass without popping the local frame it pushed");

		var lastThrow = call.lastIndexOf("CheckException (env)");
		var lastPop = call.lastIndexOf("PopLocalFrame");
		Assert.isFalse(lastThrow > -1 && lastThrow < lastPop,
			"CallStatic throws a Java exception to Haxe before it pops its local frame, which is then never popped");
	}

	// Android 12 and later ignore a request for ACCESS_FINE_LOCATION on its own: it is asked for with
	// ACCESS_COARSE_LOCATION, in one dialog, where the user can choose an approximate location. GameActivity asked for
	// one permission at a time, so Geolocation names both, separated by a comma, which is asked for as one request, and
	// a dialog dismissed without an answer refuses each of them
	public function testSeveralPermissionsAreAskedForInOneDialog():Void
	{
		var source = code("templates/android/template/app/src/main/java/org/haxe/lime/GameActivity.java");
		var request = bodyOf(source, "public static void requestPermission");
		var handler = bodyOf(source, "public void onRequestPermissionsResult");
		var block = handler != null ? bodyOf(handler, "if (requestCode == LIME_PERMISSION_REQUEST)") : null;
		Assert.isTrue(request != null && block != null, "GameActivity.java has no requestPermission or LIME_PERMISSION_REQUEST result handler");
		if (request == null || block == null) return;

		Assert.isTrue(~/requestPermissions\s*\(\s*\w+\s*\.\s*split\s*\(\s*","\s*\)/.match(request),
			"requestPermission asks for what it is given as one permission, where Geolocation names two separated by a comma");

		var empty = bodyOf(block, "if (permissions.length == 0");
		Assert.isTrue(empty != null && ~/split\s*\(\s*","\s*\)/.match(empty) && ~/putBoolean\s*\(/.match(empty),
			"a dismissed dialog for several permissions is recorded as the refusal of one permission with a comma in its name");

		var queued = block.indexOf("queuedPermissions.remove");
		Assert.isTrue(queued > -1 && ~/requestPermissions\s*\(\s*pendingPermission\s*\.\s*split\s*\(\s*","\s*\)/.match(block.substr(queued)),
			"a request that waited for another asks for what it was given as one permission");
	}

	// Before Android 11, LocationListener's onStatusChanged, onProviderEnabled and onProviderDisabled have no default,
	// so a listener that leaves one out, as the SDK Lime compiles with lets it, ends the application when Android calls
	// it. getVerticalAccuracyMeters came in Android 8, and Lime's applications start at Android 5
	public function testTheLocationListenerAnswersEveryCallOlderAndroidMakes():Void
	{
		var source = code("templates/android/template/app/src/main/java/org/haxe/lime/Geolocation.java");

		for (method in ["onLocationChanged", "onStatusChanged", "onProviderEnabled", "onProviderDisabled"])
		{
			Assert.isTrue(new EReg("public\\s+void\\s+" + method + "\\s*\\(", "").match(source), "Geolocation's listener has no " + method);
		}

		var vertical = source.indexOf("getVerticalAccuracyMeters");
		Assert.isTrue(vertical > -1, "Geolocation gives no vertical accuracy");
		if (vertical > -1)
		{
			var line = source.substring(source.lastIndexOf("\n", vertical), vertical);
			Assert.isTrue(~/SDK_INT\s*>=\s*(26|Build\s*\.\s*VERSION_CODES\s*\.\s*O)\b/.match(line),
				"getVerticalAccuracyMeters is called without checking for Android 8: " + StringTools.trim(line));
		}
	}

	/** `path`, from the repository's root, without its comments, as DesktopSourceTest reads code **/
	private static function code(path:String):String
	{
		return DesktopSourceTest.code(File.getContent(Path.combine(LimeRepo.path(), path)));
	}

	/** The body of the block whose text starts with `signature`, to its matching brace, or null **/
	private static function bodyOf(source:String, signature:String):String
	{
		var start = source.indexOf(signature);
		if (start < 0) return null;

		var open = source.indexOf("{", start + signature.length - 1);
		if (open < 0) return null;

		var depth = 0;
		for (i in open...source.length)
		{
			var char = source.charAt(i);
			if (char == "{") depth++;
			else if (char == "}" && --depth == 0) return source.substring(open, i + 1);
		}

		return null;
	}
}
