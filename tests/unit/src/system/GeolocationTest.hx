package system;

import haxe.Timer;
import lime.app.Application;
import lime.system.Geolocation;
import lime.system.GeolocationAccuracy;
import lime.system.GeolocationError;
import lime.system.GeolocationPosition;
import lime.system.PermissionStatus;
import utest.Assert;
import utest.Async;
import utest.Test;
#if (lime_cffi && !macro)
import lime._internal.backend.native.NativeCFFI;
#end
#if !(js && html5)
import lime._internal.backend.native.NativeGeolocation;
#end

/**
	`Geolocation`, `GeolocationPosition`, `GeolocationAccuracy` and `GeolocationError`.

	Windows and Linux have no location, so there the tests check what an application is told: that it is not
	supported, that its permission is refused, and that `start` reports an error. The locations and errors the
	Android and Apple backends queue are queued here through a test hook, and the application's loop delivers them
	as it delivers theirs. No system asks a user here, so the permission the system reports and the start of the
	watch are stood in for, to follow a start made before the user answers. macOS refuses the location of an
	application without a usage description, as the tests' own has none. On HTML5, `navigator.geolocation` is stood
	in for, but for one test of the browser's own, whose location `playwright_run.py` grants and sets. On the Android
	emulator and the iOS simulator, `mobile_run.py` grants the location and puts the device at `TEST_LATITUDE` and
	`TEST_LONGITUDE`, which the device's own test waits for. CI builds them, and the HTML5 tests, with
	`lime_test_location`, under which the device's and the browser's own tests fail, rather than tracing, where the
	location isn't granted or isn't the test's.
**/
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime._internal.backend.native.NativeGeolocation)
@:access(lime.system.Geolocation)
class GeolocationTest extends Test
{
	// Where mobile_run.py puts the emulator and the simulator, and playwright_run.py the browser
	private static inline var TEST_LATITUDE = 51.5007;
	private static inline var TEST_LONGITUDE = -0.1246;

	#if (lime_cffi && !macro)
	// GeolocationEventType's values in NativeApplication
	private static inline var EVENT_ERROR = 0;
	private static inline var EVENT_UPDATE = 1;
	#end

	private var errors:Array<String>;
	private var permissions:Array<PermissionStatus>;
	private var updates:Array<GeolocationPosition>;

	private var errorListener:GeolocationError->String->Void;
	private var permissionListener:PermissionStatus->Void;
	private var updateListener:GeolocationPosition->Void;

	#if (js && html5)
	private var cleanups:Array<Void->Void>;
	#end

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		errors = [];
		permissions = [];
		updates = [];

		errorListener = function(error:GeolocationError, message:String) errors.push(error + " " + message);
		permissionListener = function(status:PermissionStatus) permissions.push(status);
		updateListener = function(position:GeolocationPosition) updates.push(position);

		Geolocation.onError.add(errorListener);
		Geolocation.onPermission.add(permissionListener);
		Geolocation.onUpdate.add(updateListener);

		#if (lime_cffi && !macro)
		// The runner can run these before the application's loop starts, which is where Lime registers its event
		// handlers, so the same one is registered here
		var backend = @:privateAccess Application.current.__backend;
		NativeCFFI.lime_geolocation_event_manager_register(@:privateAccess backend.handleGeolocationEvent, @:privateAccess backend.geolocationEventInfo);
		#end

		#if (js && html5)
		cleanups = [];
		#end
	}

	public function teardown():Void
	{
		Geolocation.stop();

		Geolocation.onError.remove(errorListener);
		Geolocation.onPermission.remove(permissionListener);
		Geolocation.onUpdate.remove(updateListener);

		#if (js && html5)
		for (cleanup in cleanups) cleanup();
		cleanups = [];
		resetBrowserState();
		#else
		resetNativeState();
		#end
	}

	public function testAPositionHoldsWhatItWasGiven():Void
	{
		var position = new GeolocationPosition(48.8584, 2.2945, 35, 5, 3, 1.5, 90, 1700000000000);

		Assert.equals(48.8584, position.latitude);
		Assert.equals(2.2945, position.longitude);
		Assert.equals(35.0, position.altitude);
		Assert.equals(5.0, position.horizontalAccuracy);
		Assert.equals(3.0, position.verticalAccuracy);
		Assert.equals(1.5, position.speed);
		Assert.equals(90.0, position.heading);
		Assert.equals(1700000000000.0, position.timestamp);
	}

	public function testThePermissionStatusIsOneOfTheThree():Void
	{
		var status = Geolocation.permissionStatus;
		Assert.isTrue(status == UNDETERMINED || status == GRANTED || status == DENIED, "the permission status was " + status);
	}

	public function testStoppingWhatWasNotStartedDoesNothing():Void
	{
		Geolocation.stop();
		Geolocation.stop();

		Assert.isFalse(Geolocation.running);
		Assert.equals(0, errors.length, "stop dispatched " + errors.join(", "));
	}

	#if (lime_cffi && !macro)
	// The backends queue what the system gives them on its own thread, and the application's loop dispatches it
	@:timeout(5000)
	public function testALocationTheSystemGivesIsDispatched(async:Async):Void
	{
		// As start leaves it while the system watches the location
		Geolocation.running = true;

		var pushed = push(EVENT_UPDATE, 0, 48.8584, 2.2945, 35, 5, 3, 1.5, 90, 1700000000000);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the location could not be queued");
			Assert.equals(1, updates.length, "the loop dispatched " + updates.length + " locations");

			if (updates.length == 1)
			{
				var position = updates[0];
				Assert.equals(48.8584, position.latitude);
				Assert.equals(2.2945, position.longitude);
				Assert.equals(35.0, position.altitude);
				Assert.equals(5.0, position.horizontalAccuracy);
				Assert.equals(3.0, position.verticalAccuracy);
				Assert.equals(1.5, position.speed);
				Assert.equals(90.0, position.heading);
				Assert.equals(1700000000000.0, position.timestamp);
			}

			async.done();
		}, 300);
	}

	// What the device doesn't know, as the altitude of a location from the network, is NaN
	@:timeout(5000)
	public function testWhatTheSystemDoesNotKnowIsNaN(async:Async):Void
	{
		Geolocation.running = true;

		var pushed = push(EVENT_UPDATE, 0, -33.8568, 151.2153, Math.NaN, 1500, Math.NaN, Math.NaN, Math.NaN, 1700000000000);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the location could not be queued");
			Assert.equals(1, updates.length, "the loop dispatched " + updates.length + " locations");

			if (updates.length == 1)
			{
				var position = updates[0];
				Assert.equals(-33.8568, position.latitude);
				Assert.equals(151.2153, position.longitude);
				Assert.equals(1500.0, position.horizontalAccuracy);
				Assert.isTrue(Math.isNaN(position.altitude), "the altitude was " + position.altitude);
				Assert.isTrue(Math.isNaN(position.verticalAccuracy), "the vertical accuracy was " + position.verticalAccuracy);
				Assert.isTrue(Math.isNaN(position.speed), "the speed was " + position.speed);
				Assert.isTrue(Math.isNaN(position.heading), "the heading was " + position.heading);
			}

			async.done();
		}, 300);
	}

	@:timeout(5000)
	public function testEachLocationQueuedIsDispatchedInOrder(async:Async):Void
	{
		Geolocation.running = true;

		var pushed = true;
		for (i in 0...3)
		{
			pushed = push(EVENT_UPDATE, 0, 10 + i, 20 + i, 0, 5, 5, 0, 0, 1700000000000 + i * 1000) && pushed;
		}

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the locations could not be queued");
			Assert.equals("10,11,12", [for (position in updates) position.latitude].join(","));
			async.done();
		}, 300);
	}

	// A location or an error the system was already giving as stop was called is not the application's
	@:timeout(5000)
	public function testALocationAfterStopIsNotDispatched(async:Async):Void
	{
		Geolocation.running = false;

		var pushed = push(EVENT_UPDATE, 0, 48.8584, 2.2945, 35, 5, 3, 1.5, 90, 1700000000000)
			&& push(EVENT_ERROR, GeolocationError.POSITION_UNAVAILABLE, 0, 0, 0, 0, 0, 0, 0, 0)
			&& push(EVENT_ERROR, GeolocationError.PERMISSION_DENIED, 0, 0, 0, 0, 0, 0, 0, 0);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the location and errors could not be queued");
			Assert.equals(0, updates.length, "a location came after stop");
			Assert.equals(0, errors.length, "errors came after stop: " + errors.join(", "));
			async.done();
		}, 300);
	}

	// As iOS reports a location the user stops allowing while the application watches it
	@:timeout(5000)
	public function testARefusalFromTheSystemEndsTheWatch(async:Async):Void
	{
		Geolocation.running = true;

		var pushed = push(EVENT_ERROR, GeolocationError.PERMISSION_DENIED, 0, 0, 0, 0, 0, 0, 0, 0);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the error could not be queued");
			Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
			if (errors.length == 1) Assert.isTrue(StringTools.startsWith(errors[0], GeolocationError.PERMISSION_DENIED + " ") && errors[0].length > 3,
				"the error was " + errors[0]);
			Assert.isFalse(Geolocation.running, "the watch went on after it was refused");
			async.done();
		}, 300);
	}

	// As a device reports that it can't tell where it is yet, or that its location is switched off
	@:timeout(5000)
	public function testAnUnavailableLocationKeepsWatching(async:Async):Void
	{
		Geolocation.running = true;

		var pushed = push(EVENT_ERROR, GeolocationError.POSITION_UNAVAILABLE, 0, 0, 0, 0, 0, 0, 0, 0);

		Timer.delay(function()
		{
			Assert.isTrue(pushed, "the error could not be queued");
			Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
			if (errors.length == 1) Assert.isTrue(StringTools.startsWith(errors[0], GeolocationError.POSITION_UNAVAILABLE + " ") && errors[0].length > 3,
				"the error was " + errors[0]);
			Assert.isTrue(Geolocation.running, "the watch ended where the location was only unavailable");
			async.done();
		}, 300);
	}

	// A start made before the user answered asks them, and runs while it waits. Once they allow it, the answer is
	// dispatched, and the watch begins with what start asked for
	@:timeout(5000)
	public function testAStartThatAsksBeginsOnceTheUserAllowsIt(async:Async):Void
	{
		var begun = standInForThePlatform();

		Geolocation.start({accuracy: GeolocationAccuracy.KILOMETER, interval: 2000});
		Assert.isTrue(Geolocation.running, "start did not run while the user was asked");

		// Three of the permission's polls, in which nothing may come, as the user hasn't answered
		Timer.delay(function()
		{
			Assert.equals(0, begun.length, "the watch began before the user answered");
			Assert.equals(0, permissions.length, "an answer came before the user gave one");
			NativeGeolocation.__testPermissionStatus = 1;

			waitUntil(function() return permissions.length > 0 && begun.length > 0, 5, function()
			{
				Assert.same([PermissionStatus.GRANTED], permissions);
				Assert.same([GeolocationAccuracy.KILOMETER + " 2000"], begun);
				Assert.isTrue(Geolocation.running);
				Assert.equals(0, errors.length, "errors came: " + errors.join(", "));
				async.done();
			});
		}, 300);
	}

	@:timeout(5000)
	public function testAStartThatAsksEndsWhenTheUserRefuses(async:Async):Void
	{
		var begun = standInForThePlatform();

		Geolocation.start();

		Timer.delay(function()
		{
			NativeGeolocation.__testPermissionStatus = 2;

			waitUntil(function() return permissions.length > 0 && errors.length > 0, 5, function()
			{
				Assert.same([PermissionStatus.DENIED], permissions);
				Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
				if (errors.length == 1) Assert.isTrue(StringTools.startsWith(errors[0], GeolocationError.PERMISSION_DENIED + " "), "the error was " + errors[0]);
				Assert.isFalse(Geolocation.running, "the watch went on after the user refused");
				Assert.equals(0, begun.length, "the watch began after the user refused");
				async.done();
			});
		}, 300);
	}

	// The docs promise an answer for each request, and one more for the prompt a start showed, so one prompt answers
	// all three here
	@:timeout(5000)
	public function testEachRequestAndAStartThatAskedAreAnswered(async:Async):Void
	{
		var begun = standInForThePlatform();

		Geolocation.requestPermission();
		Geolocation.requestPermission();
		Geolocation.start();

		Timer.delay(function()
		{
			Assert.equals(0, permissions.length, "an answer came before the user gave one");
			NativeGeolocation.__testPermissionStatus = 1;

			// The answers are dispatched together, before the watch begins
			waitUntil(function() return begun.length > 0, 5, function()
			{
				Assert.same([PermissionStatus.GRANTED, PermissionStatus.GRANTED, PermissionStatus.GRANTED], permissions);
				Assert.equals(1, begun.length, "the watch began " + begun.length + " times");
				async.done();
			});
		}, 300);
	}

	// The prompt was shown, so its answer still comes, but the watch the application stopped doesn't begin
	@:timeout(5000)
	public function testAStartStoppedWhileTheUserIsAskedDoesNotBegin(async:Async):Void
	{
		var begun = standInForThePlatform();

		Geolocation.start();
		Geolocation.stop();

		Timer.delay(function()
		{
			NativeGeolocation.__testPermissionStatus = 1;

			// The answer and the watch's start come in the same poll, so the stopped watch would have begun by then
			waitUntil(function() return permissions.length > 0, 5, function()
			{
				Assert.same([PermissionStatus.GRANTED], permissions);
				Assert.equals(0, begun.length, "the stopped watch began");
				Assert.isFalse(Geolocation.running);
				async.done();
			});
		}, 300);
	}

	// The answer to a request is that request's alone: it doesn't start the running watch over, nor answer the start's
	// prompt again
	@:timeout(8000)
	public function testARequestMadeWhileTheLocationIsWatchedLeavesTheWatch(async:Async):Void
	{
		var begun = standInForThePlatform();

		Geolocation.start({accuracy: GeolocationAccuracy.KILOMETER, interval: 2000});

		Timer.delay(function()
		{
			NativeGeolocation.__testPermissionStatus = 1;

			waitUntil(function() return begun.length > 0, 2, function()
			{
				permissions = [];
				Geolocation.requestPermission();

				waitUntil(function() return permissions.length > 0, 2, function()
				{
					Assert.same([PermissionStatus.GRANTED], permissions);
					Assert.same([GeolocationAccuracy.KILOMETER + " 2000"], begun);

					// Allowed already, so this start asks nobody
					Geolocation.start({accuracy: GeolocationAccuracy.BEST, interval: 500});
					permissions = [];
					Geolocation.requestPermission();

					waitUntil(function() return permissions.length > 0, 2, function()
					{
						Assert.same([PermissionStatus.GRANTED], permissions);
						Assert.same([GeolocationAccuracy.KILOMETER + " 2000", GeolocationAccuracy.BEST + " 500"], begun);
						Assert.isTrue(Geolocation.running);
						async.done();
					});
				});
			});
		}, 150);
	}

	/**
		Stands in for a system that hasn't asked the user yet, and returns what the watch begins with, as
		`"accuracy interval"` for each time it begins
	**/
	private static function standInForThePlatform():Array<String>
	{
		var begun:Array<String> = [];
		resetNativeState();
		NativeGeolocation.__testPermissionStatus = 0;
		NativeGeolocation.__testBegin = function(accuracy:GeolocationAccuracy, interval:Int):Bool
		{
			begun.push(accuracy + " " + interval);
			return true;
		};
		return begun;
	}

	private static function push(type:Int, code:Int, latitude:Float, longitude:Float, altitude:Float, horizontalAccuracy:Float,
			verticalAccuracy:Float, speed:Float, heading:Float, timestamp:Float):Bool
	{
		// As text, which carries NaN, where HashLink on x86-64 Linux and macOS can't pass eight floats to a native
		var values = [latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy, speed, heading, timestamp];
		return NativeCFFI.lime_geolocation_test_push_event(type, code, [for (value in values) Math.isNaN(value) ? "nan" : Std.string(value)].join(" "));
	}
	#end

	#if !(js && html5)
	private static function resetNativeState():Void
	{
		NativeGeolocation.__testPermissionStatus = null;
		NativeGeolocation.__testBegin = null;

		if (NativeGeolocation.permissionTimer != null)
		{
			NativeGeolocation.permissionTimer.stop();
			NativeGeolocation.permissionTimer = null;
		}

		NativeGeolocation.permissionRequests = 0;
		NativeGeolocation.startAsked = false;
		NativeGeolocation.waiting = false;
	}
	#end

	#if (lime_cffi && !macro && (windows || linux))
	public function testDesktopsHaveNoLocation():Void
	{
		Assert.isFalse(Geolocation.isSupported);
		Assert.equals(PermissionStatus.DENIED, Geolocation.permissionStatus);
	}

	@:timeout(5000)
	public function testEachRequestIsAnsweredDeniedOnALaterUpdate(async:Async):Void
	{
		Geolocation.requestPermission();
		Geolocation.requestPermission();
		Assert.equals(0, permissions.length, "a request was answered before it returned");

		Timer.delay(function()
		{
			Assert.same([PermissionStatus.DENIED, PermissionStatus.DENIED], permissions);
			async.done();
		}, 500);
	}

	@:timeout(5000)
	public function testStartingReportsThatThereIsNoLocation(async:Async):Void
	{
		Geolocation.start();
		Assert.isFalse(Geolocation.running, "a desktop watches a location it doesn't have");
		Assert.equals(0, errors.length, "the error was dispatched before start returned");

		Timer.delay(function()
		{
			Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
			if (errors.length == 1) Assert.isTrue(StringTools.startsWith(errors[0], GeolocationError.POSITION_UNAVAILABLE + " "), "the error was " + errors[0]);
			Assert.equals(0, updates.length);
			Assert.isFalse(Geolocation.running);
			async.done();
		}, 300);
	}

	// An error start was to report on a later update is not reported once the application has stopped
	@:timeout(5000)
	public function testStopBeforeTheErrorIsDispatchedDropsIt(async:Async):Void
	{
		Geolocation.start();
		Geolocation.stop();

		Timer.delay(function()
		{
			Assert.equals(0, errors.length, "onError was dispatched after stop: " + errors.join(", "));
			async.done();
		}, 300);
	}
	#end

	#if (lime_cffi && !macro && mac)
	// The tests have no <config:mac location-usage-description>, and macOS never asks the user for an application
	// without one
	@:timeout(5000)
	public function testWithoutAUsageDescriptionTheLocationIsRefused(async:Async):Void
	{
		Assert.isTrue(Geolocation.isSupported, "macOS has no CoreLocation");
		Assert.equals(PermissionStatus.DENIED, Geolocation.permissionStatus);

		Geolocation.requestPermission();
		Geolocation.start();

		Timer.delay(function()
		{
			Assert.same([PermissionStatus.DENIED], permissions);
			Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
			if (errors.length == 1) Assert.isTrue(StringTools.startsWith(errors[0], GeolocationError.PERMISSION_DENIED + " "), "the error was " + errors[0]);
			Assert.isFalse(Geolocation.running);
			async.done();
		}, 500);
	}
	#end

	#if (lime_cffi && !macro && (android || ios))
	// mobile_run.py grants the location as it installs the tests and gives the emulator or simulator the test's
	// location, which the first update near it must carry. An update from anywhere else, as on a real device, is
	// checked for what any location holds, except under lime_test_location, which CI builds with
	@:timeout(60000)
	public function testTheDevicesLocationIsDelivered(async:Async):Void
	{
		if (!Geolocation.isSupported)
		{
			#if lime_test_location
			Assert.fail("the device has no location provider");
			#else
			trace("The device has no location provider, so no location was read");
			Assert.pass("no location provider");
			#end
			async.done();
			return;
		}

		if (Geolocation.permissionStatus != GRANTED)
		{
			#if lime_test_location
			Assert.fail("the location is " + Geolocation.permissionStatus + ", where mobile_run.py grants it");
			#else
			trace("The location is " + Geolocation.permissionStatus + ", where only mobile_run.py grants it, so no location was read");
			Assert.pass("not granted");
			#end
			async.done();
			return;
		}

		Geolocation.start({accuracy: GeolocationAccuracy.BEST, interval: 1000});
		Assert.isTrue(Geolocation.running, "start did not run with the location granted");

		waitForTheTestLocation(async, 45, "mobile_run.py", 4000);
	}
	#end

	#if (js && html5)
	@:timeout(5000)
	public function testUpdatesCarryWhatTheBrowserGives(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.start({accuracy: GeolocationAccuracy.BEST});
		Assert.isTrue(Geolocation.running);
		Assert.equals(1, browser.watches.length, "watchPosition was called " + browser.watches.length + " times");
		if (browser.watches.length != 1)
		{
			async.done();
			return;
		}

		var watch = browser.watches[0];
		Assert.isTrue(watch.options.enableHighAccuracy == true, "the best accuracy did not ask for high accuracy");

		watch.success({
			coords: {latitude: 48.8584, longitude: 2.2945, altitude: 35, accuracy: 5, altitudeAccuracy: 3, speed: 1.5, heading: 90},
			timestamp: 1700000000000
		});

		// A browser gives null for what it doesn't know
		watch.success({
			coords: {latitude: -33.8568, longitude: 151.2153, altitude: null, accuracy: 1500, altitudeAccuracy: null, speed: null, heading: null},
			timestamp: 1700000001000
		});

		Timer.delay(function()
		{
			Assert.equals(2, updates.length, "onUpdate was dispatched " + updates.length + " times");

			if (updates.length == 2)
			{
				var position = updates[0];
				Assert.equals(48.8584, position.latitude);
				Assert.equals(2.2945, position.longitude);
				Assert.equals(35.0, position.altitude);
				Assert.equals(5.0, position.horizontalAccuracy);
				Assert.equals(3.0, position.verticalAccuracy);
				Assert.equals(1.5, position.speed);
				Assert.equals(90.0, position.heading);
				Assert.equals(1700000000000.0, position.timestamp);

				position = updates[1];
				Assert.equals(-33.8568, position.latitude);
				Assert.equals(1500.0, position.horizontalAccuracy);
				Assert.isTrue(Math.isNaN(position.altitude), "the altitude was " + position.altitude);
				Assert.isTrue(Math.isNaN(position.verticalAccuracy), "the vertical accuracy was " + position.verticalAccuracy);
				Assert.isTrue(Math.isNaN(position.speed), "the speed was " + position.speed);
				Assert.isTrue(Math.isNaN(position.heading), "the heading was " + position.heading);
				Assert.equals(1700000001000.0, position.timestamp);
			}

			// The watch's first position answered the prompt start showed, and the second answers nothing
			Assert.same([PermissionStatus.GRANTED], permissions);
			async.done();
		}, 50);
	}

	// playwright_run.py grants the page the location and puts it at TEST_LATITUDE and TEST_LONGITUDE. Nothing is stood
	// in for here: the browser's callbacks come later, its positions' values are getters, and the Permissions API
	// answers for a page it has allowed
	@:timeout(20000)
	public function testTheBrowsersOwnLocationIsDelivered(async:Async):Void
	{
		if (!Geolocation.isSupported)
		{
			#if lime_test_location
			Assert.fail("this browser has no navigator.geolocation");
			#else
			trace("This browser has no navigator.geolocation, so its location was not read");
			Assert.pass("no navigator.geolocation");
			#end
			async.done();
			return;
		}

		// The first read asks the Permissions API, which answers later, or never in a browser without one
		var before = Geolocation.permissionStatus;

		waitUntil(function() return Geolocation.permissionStatus != UNDETERMINED, 5, function()
		{
			if (Geolocation.permissionStatus != GRANTED)
			{
				#if lime_test_location
				Assert.fail("the location is " + Geolocation.permissionStatus + " (" + before + " at first), where playwright_run.py grants it");
				#else
				trace("The location is " + Geolocation.permissionStatus + " (" + before + " at first), where only playwright_run.py grants it, so the browser's location was not read");
				Assert.pass("not granted");
				#end
				async.done();
				return;
			}

			Geolocation.start({accuracy: GeolocationAccuracy.BEST});
			Assert.isTrue(Geolocation.running, "start did not run with the location granted");

			waitForTheTestLocation(async, 10, "playwright_run.py", 500);
		});
	}

	public function testACoarseAccuracyDoesNotAskForHighAccuracy():Void
	{
		var browser = stubBrowser();
		if (browser == null) return;

		Geolocation.start({accuracy: GeolocationAccuracy.KILOMETER});

		Assert.equals(1, browser.watches.length, "watchPosition was called " + browser.watches.length + " times");
		if (browser.watches.length == 1) Assert.isTrue(browser.watches[0].options.enableHighAccuracy != true, "a kilometer asked for high accuracy");
	}

	@:timeout(5000)
	public function testStopClearsTheWatch(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.start();
		Geolocation.stop();

		Assert.isFalse(Geolocation.running);
		Assert.equals(1, browser.watches.length, "watchPosition was called " + browser.watches.length + " times");
		if (browser.watches.length != 1)
		{
			async.done();
			return;
		}

		Assert.same([browser.watches[0].id], browser.cleared);

		// A position the browser had queued before clearWatch
		browser.watches[0].success({coords: {latitude: 1, longitude: 2, accuracy: 5}, timestamp: 1700000000000});

		Timer.delay(function()
		{
			Assert.equals(0, updates.length, "a position came after stop");
			async.done();
		}, 50);
	}

	@:timeout(5000)
	public function testStartingAgainWatchesWithTheNewOptions(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.start({accuracy: GeolocationAccuracy.BEST});
		Geolocation.start({accuracy: GeolocationAccuracy.THREE_KILOMETERS});

		Assert.equals(2, browser.watches.length, "watchPosition was called " + browser.watches.length + " times");
		if (browser.watches.length != 2)
		{
			async.done();
			return;
		}

		Assert.same([browser.watches[0].id], browser.cleared);
		Assert.isTrue(browser.watches[1].options.enableHighAccuracy != true, "the new watch kept the old accuracy");

		browser.watches[0].success({coords: {latitude: 1, longitude: 1, accuracy: 5}, timestamp: 1700000000000});
		browser.watches[1].success({coords: {latitude: 2, longitude: 2, accuracy: 5}, timestamp: 1700000000000});

		Timer.delay(function()
		{
			Assert.equals("2", [for (position in updates) position.latitude].join(","), "the old watch's positions came too");
			async.done();
		}, 50);
	}

	@:timeout(5000)
	public function testARefusalEndsTheWatchAndAnswersItsPrompt(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.start();
		if (browser.watches.length != 1)
		{
			Assert.fail("watchPosition was called " + browser.watches.length + " times");
			async.done();
			return;
		}

		browser.watches[0].error({code: 1, message: "User denied Geolocation"});

		Timer.delay(function()
		{
			Assert.same([GeolocationError.PERMISSION_DENIED + " User denied Geolocation"], errors);
			Assert.isFalse(Geolocation.running, "the watch went on after it was refused");
			Assert.same([browser.watches[0].id], browser.cleared);
			Assert.equals(PermissionStatus.DENIED, Geolocation.permissionStatus);
			Assert.same([PermissionStatus.DENIED], permissions);
			async.done();
		}, 50);
	}

	@:timeout(5000)
	public function testAnUnavailablePositionKeepsWatching(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.start();
		if (browser.watches.length != 1)
		{
			Assert.fail("watchPosition was called " + browser.watches.length + " times");
			async.done();
			return;
		}

		browser.watches[0].error({code: 2, message: "Position unavailable"});
		// A browser times out only where a timeout was asked for, which Lime doesn't
		browser.watches[0].error({code: 3, message: "Timeout expired"});

		Timer.delay(function()
		{
			Assert.same([
				GeolocationError.POSITION_UNAVAILABLE + " Position unavailable",
				GeolocationError.POSITION_UNAVAILABLE + " Timeout expired"
			], errors);
			Assert.isTrue(Geolocation.running, "the watch ended where the position was only unavailable");
			Assert.equals(0, browser.cleared.length, "the watch was cleared");
			async.done();
		}, 50);
	}

	// Browsers only ask when a page reads the location, so a request reads it once
	@:timeout(5000)
	public function testARequestIsAnsweredByTheBrowser(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.requestPermission();
		Geolocation.requestPermission();
		Geolocation.requestPermission();
		Assert.equals(0, permissions.length, "a request was answered before it returned");
		Assert.equals(3, browser.reads.length, "getCurrentPosition was called " + browser.reads.length + " times");
		if (browser.reads.length != 3)
		{
			async.done();
			return;
		}

		browser.reads[0].success({coords: {latitude: 1, longitude: 2, accuracy: 5}, timestamp: 1700000000000});
		// Only an allowed page is told that there is no position
		browser.reads[1].error({code: 2, message: "Position unavailable"});
		browser.reads[2].error({code: 1, message: "User denied Geolocation"});

		Timer.delay(function()
		{
			Assert.same([PermissionStatus.GRANTED, PermissionStatus.GRANTED, PermissionStatus.DENIED], permissions);
			Assert.equals(PermissionStatus.DENIED, Geolocation.permissionStatus);
			Assert.equals(0, updates.length, "a request's position was dispatched as an update");
			Assert.equals(0, errors.length, "a request's error was dispatched: " + errors.join(", "));
			async.done();
		}, 50);
	}

	// As on native targets, each request is answered, and a start made before the user answered is answered once
	// more, whichever the browser answers first
	@:timeout(5000)
	public function testEachRequestAndAStartThatAskedAreAnsweredByTheBrowser(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		Geolocation.requestPermission();
		Geolocation.requestPermission();
		Geolocation.start();

		if (browser.reads.length != 2 || browser.watches.length != 1)
		{
			Assert.fail("the browser was asked " + browser.reads.length + " times and watched " + browser.watches.length + " times");
			async.done();
			return;
		}

		browser.reads[0].success({coords: {latitude: 1, longitude: 2, accuracy: 5}, timestamp: 1700000000000});
		browser.reads[1].success({coords: {latitude: 1, longitude: 2, accuracy: 5}, timestamp: 1700000000000});
		browser.watches[0].success({coords: {latitude: 1, longitude: 2, accuracy: 5}, timestamp: 1700000000000});
		browser.watches[0].success({coords: {latitude: 1, longitude: 2, accuracy: 5}, timestamp: 1700000001000});

		Timer.delay(function()
		{
			Assert.same([PermissionStatus.GRANTED, PermissionStatus.GRANTED, PermissionStatus.GRANTED], permissions);
			async.done();
		}, 50);
	}

	// The Permissions API tells the page what the user decided before, and when they change it in the browser
	@:timeout(5000)
	public function testThePermissionTheBrowserReportsIsReadAndFollowed(async:Async):Void
	{
		var browser = stubBrowser();
		if (browser == null)
		{
			async.done();
			return;
		}

		var status:Dynamic = {state: "granted", onchange: null};
		var navigator:Dynamic = js.Browser.navigator;
		if (navigator.permissions == null)
		{
			trace("This browser has no Permissions API, so the permission it reports was not read");
			Assert.pass("no Permissions API");
			async.done();
			return;
		}

		var names = [];
		navigator.permissions.query = function(descriptor:Dynamic):Dynamic
		{
			names.push(descriptor.name);
			return js.lib.Promise.resolve(status);
		};
		cleanups.push(function() js.Syntax.code("delete {0}.query", navigator.permissions));
		@:privateAccess lime._internal.backend.html5.HTML5Geolocation.permissionQueried = false;

		// The first read asks the browser, which answers later
		var before = Geolocation.permissionStatus;
		Assert.equals(PermissionStatus.UNDETERMINED, before, "the status was known before the browser answered");

		Timer.delay(function()
		{
			Assert.same(["geolocation"], names);
			Assert.equals(PermissionStatus.GRANTED, Geolocation.permissionStatus);
			Assert.equals(0, permissions.length, "reading the status dispatched " + permissions.join(", "));

			status.state = "denied";
			if (status.onchange != null) status.onchange({});

			Assert.equals(PermissionStatus.DENIED, Geolocation.permissionStatus);
			Assert.same([PermissionStatus.DENIED], permissions);
			async.done();
		}, 50);
	}

	@:timeout(5000)
	public function testWithoutGeolocationNothingIsSupported(async:Async):Void
	{
		var navigator:Dynamic = js.Browser.navigator;
		if (!stand(navigator, "geolocation", null))
		{
			async.done();
			return;
		}

		Assert.isFalse(Geolocation.isSupported);

		Geolocation.requestPermission();
		Geolocation.start();
		Assert.isFalse(Geolocation.running);
		Assert.equals(0, permissions.length + errors.length, "the answers came before the calls returned");

		Timer.delay(function()
		{
			Assert.same([PermissionStatus.DENIED], permissions);
			Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
			if (errors.length == 1) Assert.isTrue(StringTools.startsWith(errors[0], GeolocationError.POSITION_UNAVAILABLE + " "), "the error was " + errors[0]);
			async.done();
		}, 50);
	}

	/**
		Stands in for `navigator.geolocation`, whose watches and reads are kept to be answered, or returns `null`
		where it can't be stood in for. The Permissions API is left unasked, as before the page reads the location.
	**/
	private function stubBrowser():BrowserStub
	{
		var browser:BrowserStub = {watches: [], reads: [], cleared: []};
		var nextID = 7;

		var geolocation:Dynamic = {
			watchPosition: function(success:Dynamic, error:Dynamic, options:Dynamic):Int
			{
				var id = nextID++;
				browser.watches.push({id: id, success: success, error: error, options: options != null ? options : {}});
				return id;
			},
			clearWatch: function(id:Int):Void
			{
				browser.cleared.push(id);
			},
			getCurrentPosition: function(success:Dynamic, error:Dynamic, options:Dynamic):Void
			{
				browser.reads.push({id: 0, success: success, error: error, options: options != null ? options : {}});
			}
		};

		if (!stand(js.Browser.navigator, "geolocation", geolocation)) return null;

		resetBrowserState();
		@:privateAccess lime._internal.backend.html5.HTML5Geolocation.permissionQueried = true;
		return browser;
	}

	/** Stands `value` in for `object[name]` until the test ends **/
	private function stand(object:Dynamic, name:String, value:Dynamic):Bool
	{
		try
		{
			js.Syntax.code("Object.defineProperty({0}, {1}, {value: {2}, configurable: true, writable: true})", object, name, value);
		}
		catch (e:Dynamic)
		{
			trace("navigator." + name + " can't be stood in for here (" + e + "), so the browser's location was not tested");
			Assert.pass("navigator." + name + " can't be stood in for");
			return false;
		}

		cleanups.push(function() js.Syntax.code("delete {0}[{1}]", object, name));
		resetBrowserState();
		return true;
	}

	private static function resetBrowserState():Void
	{
		@:privateAccess lime._internal.backend.html5.HTML5Geolocation.startAsked = false;
		@:privateAccess lime._internal.backend.html5.HTML5Geolocation.permissionQueried = false;
		@:privateAccess lime._internal.backend.html5.HTML5Geolocation.permissionRequests = 0;
		@:privateAccess lime._internal.backend.html5.HTML5Geolocation.permissionState = PermissionStatus.UNDETERMINED;
	}
	#end

	/**
		Calls `then` once `condition` holds, or once `seconds` have passed, whichever comes first, so a slow runner only
		waits longer. `then` asserts what was waited for.
	**/
	private static function waitUntil(condition:Void->Bool, seconds:Float, then:Void->Void):Void
	{
		var end = Timer.stamp() + seconds;
		var timer = new Timer(20);

		timer.run = function()
		{
			if (!condition() && Timer.stamp() < end) return;

			timer.stop();
			then();
		};
	}

	#if ((lime_cffi && !macro && (android || ios)) || (js && html5))
	/**
		Waits up to `seconds` for an update near the test's location, which `runner` gives, and checks it, then that
		`stop` ends the updates over `stopWait` milliseconds. An update from anywhere else is checked for what any
		location holds, and fails under lime_test_location.
	**/
	private function waitForTheTestLocation(async:Async, seconds:Float, runner:String, stopWait:Int):Void
	{
		var end = Timer.stamp() + seconds;
		var timer = new Timer(100);

		timer.run = function()
		{
			var found = nearestTo(TEST_LATITUDE, TEST_LONGITUDE);
			if (found == null && Timer.stamp() < end) return;

			timer.stop();

			if (found != null)
			{
				Assert.floatEquals(TEST_LATITUDE, found.latitude, 0.0001);
				Assert.floatEquals(TEST_LONGITUDE, found.longitude, 0.0001);
				checkPosition(found);
				checkStopEndsTheUpdates(async, stopWait);
				return;
			}

			Assert.isNull(nearestTo(TEST_LONGITUDE, TEST_LATITUDE), "the latitude and the longitude came swapped");

			if (updates.length == 0)
			{
				Assert.fail("no location came in " + seconds + " s with the location granted, with errors " + errors.join(", "));
				async.done();
				return;
			}

			var last = updates[updates.length - 1];
			#if lime_test_location
			Assert.fail("the location was " + last.latitude + ", " + last.longitude + ", not " + runner + "'s");
			#else
			trace("The location was " + last.latitude + ", " + last.longitude + ", not " + runner + "'s, so it was not compared");
			#end
			checkPosition(last);
			checkStopEndsTheUpdates(async, stopWait);
		};
	}

	private function nearestTo(latitude:Float, longitude:Float):GeolocationPosition
	{
		for (position in updates)
		{
			if (Math.abs(position.latitude - latitude) < 0.01 && Math.abs(position.longitude - longitude) < 0.01) return position;
		}

		return null;
	}

	private static function checkPosition(position:GeolocationPosition):Void
	{
		Assert.isTrue(position.latitude >= -90 && position.latitude <= 90, "the latitude was " + position.latitude);
		Assert.isTrue(position.longitude >= -180 && position.longitude <= 180, "the longitude was " + position.longitude);
		Assert.isTrue(Math.isNaN(position.horizontalAccuracy) || position.horizontalAccuracy >= 0, "the accuracy was " + position.horizontalAccuracy);

		// Milliseconds since 1970, within a day of now
		var now = Date.now().getTime();
		Assert.isTrue(Math.abs(now - position.timestamp) < 24 * 60 * 60 * 1000, "the timestamp was " + position.timestamp + " at " + now);
	}

	// mobile_run.py gives the location again every second or two, which must not reach the application once it stops
	private function checkStopEndsTheUpdates(async:Async, wait:Int):Void
	{
		Geolocation.stop();
		Assert.isFalse(Geolocation.running);
		var count = updates.length;

		Timer.delay(function()
		{
			Assert.equals(count, updates.length, "locations came after stop");
			async.done();
		}, wait);
	}
	#end
}

#if (js && html5)
private typedef BrowserCall =
{
	var id:Int;
	var success:Dynamic;
	var error:Dynamic;
	var options:Dynamic;
}

private typedef BrowserStub =
{
	var watches:Array<BrowserCall>;
	var reads:Array<BrowserCall>;
	var cleared:Array<Int>;
}
#end
