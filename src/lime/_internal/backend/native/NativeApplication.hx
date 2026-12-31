package lime._internal.backend.native;

import haxe.Timer;
import lime._internal.backend.native.NativeCFFI;
import lime.app.Application;
import lime.app.BusyWaitMode;
import lime.app.FrameOptions;
import lime.app.FrameProfile;
import lime.app.TimePrecision;
import lime.app.UncapMode;
import lime.app.VSyncMode;
import lime.graphics.opengl.GL;
import lime.graphics.OpenGLRenderContext;
import lime.graphics.RenderContext;
import lime.math.Rectangle;
import lime.media.AudioManager;
import lime.system.CFFI;
import lime.system.Clipboard;
import lime.system.Display;
import lime.system.DisplayMode;
import lime.system.GeolocationPosition;
import lime.system.JNI;
import lime.system.Orientation;
import lime.system.Sensor;
import lime.system.SensorType;
import lime.system.System;
import lime.ui.DragData;
import lime.ui.DropAction;
import lime.ui.Gamepad;
import lime.ui.Joystick;
import lime.ui.JoystickHatPosition;
import lime.ui.KeyCode;
import lime.ui.KeyModifier;
import lime.ui.Menu;
import lime.ui.MenuItem;
import lime.ui.Touch;
import lime.ui.Window;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
#if android
// 64-bit devices with 16 KB pages need the application's LOAD segments aligned to 16 KB.
// NDK r28 and later do that by default, and hxcpp 4.3.2 doesn't ask older ones to. The NDK
// is found before the toolchain is read, as in project/Build.xml, to know its version here.
@:buildXml('
<setup name="androidNdk" />
<linker id="dll" unless="NDKV28+">
	<flag value="-Wl,-z,max-page-size=16384" if="HXCPP_ARM64 || HXCPP_X86_64" />
	<flag value="-Wl,-z,common-page-size=16384" if="HXCPP_ARM64 || HXCPP_X86_64" />
</linker>
')
#end
#if linux
// The runtime tries lime.ndll in the folder the application is started from, then by its name alone, which Linux
// looks for beside the program only when the program was linked to
@:buildXml('
<linker id="exe">
	<flag value="-Wl,-rpath,$ORIGIN" />
</linker>
')
#end
@:access(haxe.Timer)
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime._internal.backend.native.NativeOpenGLRenderContext)
@:access(lime._internal.backend.native.NativeWindow)
@:access(lime.app.Application)
@:access(lime.graphics.opengl.GL)
@:access(lime.graphics.OpenGLRenderContext)
@:access(lime.graphics.Renderer)
@:access(lime.system.Clipboard)
@:access(lime.system.Sensor)
@:access(lime.system.System)
@:access(lime.ui.DragData)
@:access(lime.ui.Gamepad)
@:access(lime.ui.Joystick)
@:access(lime.ui.MenuItem)
@:access(lime.ui.Window)
class NativeApplication
{
	private var applicationEventInfo = new ApplicationEventInfo(UPDATE);
	private var clipboardEventInfo = new ClipboardEventInfo();
	private var currentTouches = new Map<Int, Touch>();
	private var dragEventInfo = new DragEventInfo();
	private var dropEventInfo = new DropEventInfo();
	private var gamepadEventInfo = new GamepadEventInfo();
	private var geolocationEventInfo = new GeolocationEventInfo();
	private var joystickEventInfo = new JoystickEventInfo();
	private var keyEventInfo = new KeyEventInfo();
	private var localSocketEventInfo = new LocalSocketEventInfo();
	private var menuEventInfo = new MenuEventInfo();
	private var orientationEventInfo = new OrientationEventInfo();

	/**
		Whether a window allows high DPI, which Windows is told as the application
		is created, before any window is. Set by ApplicationMain.
	**/
	// Set by the tools' define for a window that allows high DPI, whichever template the project uses (#2606), and still
	// by Lime's own template for projects built with older tools
	@:noCompletion private static var __allowHighDPI:Bool = #if lime_allow_high_dpi true #else false #end;

	// TODO: Fold these update hooks into one list when a third subsystem needs one
	/**
		Reads and writes every WebSocket, once a frame. Set by NativeWebSocket
		once there is one, so an application without any compiles none of it.
	**/
	@:noCompletion private static var __updateWebSockets:Void->Void = null;

	/**
		The milliseconds until the WebSockets are next to be polled: 0 while any
		WebSocket or server is open, as they are polled each frame, or infinity
		with none. With an idle frame rate the loop comes back for them then.
	**/
	@:noCompletion private static var __webSocketsPollDelay:Void->Float = null;

	/**
		Delivers what every WebView reported, once a frame. Set by NativeWebView
		once there is one, so an application without any compiles none of it.
	**/
	@:noCompletion private static var __updateWebViews:Void->Void = null;

	/**
		The milliseconds until the WebViews' engine is next to be given time, where it
		has no part in the application's own event loop, or infinity. Set by NativeWebView.
	**/
	@:noCompletion private static var __webViewsPollDelay:Void->Float = null;

	// Called in the time left before a frame is due
	@:noCompletion private var __idleCallback:Void->Void;
	// Set by an idle callback that has more to do, to be called again before the frame
	@:noCompletion private var __idleAgain:Bool = false;
	// Whether frames come at an idle rate while none is asked for
	@:noCompletion private var __idleFrameRate:Bool = false;
	#if (haxe_ver >= 4.2)
	#if target.threaded
	@:noCompletion private static var __eventWatcher:sys.thread.Thread = null;
	#end
	#end
	private var mouseEventInfo = new MouseEventInfo();
	private var renderEventInfo = new RenderEventInfo(RENDER);
	private var sensorEventInfo = new SensorEventInfo();
	private var textEventInfo = new TextEventInfo();
	private var touchEventInfo = new TouchEventInfo();
	private var trayIconEventInfo = new TrayIconEventInfo();
	private var unusedTouchesPool = new List<Touch>();
	private var windowEventInfo = new WindowEventInfo();
	#if (!macro && lime_cffi && windows && !winrt)
	private var modalException:Dynamic;
	private var modalExceptionPending = false;
	#end

	// What a listener threw where native code drops exceptions, as while a menu opens or a drag goes over a
	// window. It is thrown again from the frame loop, so that it reaches the application's handler.
	private static var deferredException:Dynamic;
	private static var deferredExceptionPending = false;

	// While popup() shows a menu, which on Windows runs the frame loop from its modal loop, what onOpen throws
	// is left for popup() to throw, or the frame loop threw it there, where nothing above it could catch it
	private static var popupDepth = 0;

	public var handle:Dynamic;

	#if android
	private var deviceOrientationListener:OrientationChangeListener;
	#end
	private var menuItems:Array<MenuItem>;
	private var pauseTimer:Float;
	private var parent:Application;
	private var toggleFullscreen:Bool;

	private static function __init__()
	{
		#if (lime_cffi && !macro)
		var init = NativeCFFI;
		#end
	}

	public function new(parent:Application):Void
	{
		this.parent = parent;
		pauseTimer = -1;
		toggleFullscreen = true;
		AudioManager.init();

		#if (ios || android || tvos)
		Sensor.registerSensor(SensorType.ACCELEROMETER, 0);
		#end
		#if android
		var setDeviceOrientationListener = JNI.createStaticMethod("org/haxe/lime/GameActivity", "setDeviceOrientationListener",
			"(Lorg/haxe/lime/HaxeObject;)V");
		deviceOrientationListener = new OrientationChangeListener(handleJNIOrientationEvent);
		setDeviceOrientationListener(deviceOrientationListener);
		#end
		#if (!macro && lime_cffi)
		if (__allowHighDPI) NativeCFFI.lime_application_allow_high_dpi();
		#if lime_disable_gamepads
		NativeCFFI.lime_application_disable_gamepads();
		#end
		handle = NativeCFFI.lime_application_create();

		// After the application starts SDL, which lists the sensors
		for (i in 0...NativeCFFI.lime_sensor_get_gyroscope_count())
		{
			Sensor.registerSensor(SensorType.GYROSCOPE, i + 1);
		}
		#if (cpp && libhxcpp && HXCPP_GC_INCREMENTAL && !no_idle_gc)
		__setIdleCallback(__stepCollector);
		#end
		#end
	}

	private function advanceTimer():Void
	{
		#if (lime_cffi && !macro)
		if (pauseTimer > -1)
		{
			NativeTimers.take();
			var offset = System.__getTimer() - pauseTimer;
			for (timer in Timer.sRunningTimers)
			{
				if (timer.mRunning) timer.mFireAt += offset;
			}
			pauseTimer = -1;
		}
		#end
	}

	public function exec():Int
	{
		#if !macro
		#if lime_cffi
		NativeCFFI.lime_application_event_manager_register(handleApplicationEvent, applicationEventInfo);
		NativeCFFI.lime_clipboard_event_manager_register(handleClipboardEvent, clipboardEventInfo);
		NativeCFFI.lime_drag_event_manager_register(handleDragEvent, dragEventInfo);
		NativeCFFI.lime_drop_event_manager_register(handleDropEvent, dropEventInfo);
		NativeCFFI.lime_gamepad_event_manager_register(handleGamepadEvent, gamepadEventInfo);
		NativeCFFI.lime_geolocation_event_manager_register(handleGeolocationEvent, geolocationEventInfo);
		NativeCFFI.lime_joystick_event_manager_register(handleJoystickEvent, joystickEventInfo);
		NativeCFFI.lime_key_event_manager_register(handleKeyEvent, keyEventInfo);
		NativeCFFI.lime_local_socket_event_manager_register(handleLocalSocketEvent, localSocketEventInfo);
		NativeCFFI.lime_menu_event_manager_register(handleMenuEvent, menuEventInfo);
		NativeMenu.init();
		NativeCFFI.lime_mouse_event_manager_register(handleMouseEvent, mouseEventInfo);
		NativeCFFI.lime_render_event_manager_register(handleRenderEvent, renderEventInfo);

		NativeCFFI.lime_text_event_manager_register(handleTextEvent, textEventInfo);
		NativeCFFI.lime_touch_event_manager_register(handleTouchEvent, touchEventInfo);
		NativeCFFI.lime_tray_icon_event_manager_register(handleTrayIconEvent, trayIconEventInfo);
		NativeCFFI.lime_window_event_manager_register(handleWindowEvent, windowEventInfo);
		#if (windows && !winrt)
		NativeCFFI.lime_application_set_modal_callbacks(handle,
			function() runModalCallback(handleApplicationEvent),
			function() runModalCallback(handleRenderEvent),
			function() runModalCallback(handleWindowEvent), rethrowModalException);
		#end

		// Also carries the display connect, disconnect and move events of desktop targets
		NativeCFFI.lime_orientation_event_manager_register(handleOrientationEvent, orientationEventInfo);
		#if (ios || android || tvos)
		NativeCFFI.lime_sensor_event_manager_register(handleSensorEvent, sensorEventInfo);
		#end
		#end
		#if (nodejs && lime_cffi)
		NativeCFFI.lime_application_init(handle);
		var eventLoop = function()
		{
			var active = NativeCFFI.lime_application_update(handle);

			if (!active)
			{
				untyped process.exitCode = NativeCFFI.lime_application_quit(handle);
				parent.onExit.dispatch(untyped process.exitCode);
			}
			else
			{
				untyped setImmediate(eventLoop);
			}
		}
		untyped setImmediate(eventLoop);
		return 0;
		#elseif lime_cffi
		var result = NativeCFFI.lime_application_exec(handle);

		#if (!webassembly && !ios && !nodejs)
		parent.onExit.dispatch(result);
		#end

		return result;
		#end
		#end
		return 0;
	}

	public function exit():Void
	{
		// Tray icons would otherwise remain in the notification area on some platforms
		NativeTrayIcon.closeAll();
		AudioManager.shutdown();
		#if (!macro && lime_cffi)
		NativeCFFI.lime_application_quit(handle);
		#end
	}

	public function getDeviceOrientation():Orientation
	{
		#if (!macro && lime_cffi)
		return cast NativeCFFI.lime_system_get_device_orientation();
		#else
		return UNKNOWN;
		#end
	}

	public function configureFrameTiming(profile:FrameProfile, frameRate:Float, options:FrameOptions):Void
	{
		#if (!macro && lime_cffi)
		NativeCFFI.lime_application_set_main_loop(handle, __convertFrameProfile(profile), frameRate, __convertTimePrecision(options.timePrecision),
			__convertBusyWaitMode(options.busyWait), __convertUncapMode(options.uncapMode));
		var backgroundFrameRate:Null<Float> = Reflect.hasField(options, "backgroundFrameRate") ? options.backgroundFrameRate : null;
		NativeCFFI.lime_application_set_background_frame_rate(handle, backgroundFrameRate != null ? backgroundFrameRate : 30);
		var idleFrameRate:Null<Float> = Reflect.hasField(options, "idleFrameRate") ? options.idleFrameRate : null;
		NativeCFFI.lime_application_set_idle_frame_rate(handle, idleFrameRate != null ? idleFrameRate : 0);
		__idleFrameRate = (idleFrameRate != null && idleFrameRate > 0);
		if (__idleFrameRate) __watchMainThreadEvents();
		#end
	}

	// The main thread's events are run with the timers. One that another thread adds would
	// wait for the next of those, which an idle frame rate may have put a long way off, so
	// a thread waits on the event loop for as long as the application runs, and asks for the
	// timers to run when something is added. The loop's lock is released once for each event
	// added, and events.progress() takes what releases there are itself before it collects
	// the events, so one this thread doesn't get to see is one the main thread is collecting.
	@:noCompletion private function __watchMainThreadEvents():Void
	{
		#if (haxe_ver >= 4.2)
		#if target.threaded
		if (__eventWatcher != null) return;

		var events = sys.thread.Thread.current().events;

		__eventWatcher = sys.thread.Thread.create(function()
		{
			while (true)
			{
				if (events.wait() && __idleFrameRate) __requestTimer(0);
			}
		});
		#end
		#end
	}

	public function requestFrame():Void
	{
		#if (!macro && lime_cffi)
		// From any thread: it sets a flag, and wakes the loop if it waits
		if (handle != null) NativeCFFI.lime_application_request_frame(handle);
		#end
	}

	// What waits to be handed over on the main thread is handed over with the timers, which
	// run between frames where frames come at an idle rate, and in the next update elsewhere.
	// From any thread.
	public function requestDelivery():Void
	{
		__requestTimer(0);
	}

	// Asks for the timers to be run in the milliseconds given. They run from the application's
	// updates, and with an idle frame rate the next update may be a long way off, so the loop
	// runs them on their own when this time comes first. It keeps the earliest time asked for
	// until they run, and they ask again then for the one after.
	@:noCompletion private function __requestTimer(milliseconds:Float):Void
	{
		#if (!macro && lime_cffi)
		if (handle != null) NativeCFFI.lime_application_request_timer(handle, milliseconds);
		#end
	}

	public function setMenu(menu:Menu):Void
	{
		#if (!macro && lime_cffi)
		if (handle == null) return;

		if (menu != null)
		{
			var items = NativeMenu.newItems(NativeMenu.SOURCE_APPLICATION, 0, menu);
			var data = NativeMenu.encode(menu, items);
			menuItems = NativeCFFI.lime_application_set_menu(handle, data) ? items : null;
		}
		else
		{
			NativeCFFI.lime_application_set_menu(handle, null);
			menuItems = null;
		}

		NativeMenu.setInstalled(NativeMenu.SOURCE_APPLICATION, 0, menuItems != null ? menu : null, menuItems);
		#end
	}

	public function setVSyncMode(mode:VSyncMode):Void
	{
		#if (!macro && lime_cffi)
		NativeCFFI.lime_application_set_vsync_mode(handle, __convertVSyncMode(mode));
		#end
	}

	#if (!macro && lime_cffi && windows && !winrt)
	private function runModalCallback(callback:Void->Void):Void
	{
		if (modalExceptionPending) return;
		try
		{
			callback();
		}
		catch (exception:Dynamic)
		{
			// Keep the value rooted in Haxe; do not unwind through SDL/Win32.
			modalException = exception;
			modalExceptionPending = true;
			NativeCFFI.lime_application_defer_modal_exception(handle);
		}
	}

	private function rethrowModalException():Void
	{
		var exception = modalException;
		modalException = null;
		modalExceptionPending = false;
		throw exception;
	}
	#end

	private static function deferException(exception:Dynamic):Void
	{
		// The first one thrown explains the rest
		if (deferredExceptionPending) return;

		deferredException = exception;
		deferredExceptionPending = true;
	}

	private static function throwDeferredException(fromFrameLoop:Bool = true):Void
	{
		if (!deferredExceptionPending || (fromFrameLoop && popupDepth > 0)) return;

		var exception = deferredException;
		deferredException = null;
		deferredExceptionPending = false;
		throw exception;
	}

	private function handleApplicationEvent():Void
	{
		switch (applicationEventInfo.type)
		{
			case UPDATE:
				throwDeferredException();
				updateTimer();

				// WebSockets are read and written once a frame, once there are any
				if (__updateWebSockets != null) __updateWebSockets();
				if (__updateWebViews != null) __updateWebViews();

				#if (!macro && lime_cffi)
				parent.frameDeltaTime = NativeCFFI.lime_application_get_frame_delta_time(handle);
				#end
				parent.onUpdate.dispatch(applicationEventInfo.deltaTime);
			case TIMER:
				// What is due between two updates, where frames come at an idle rate: timers,
				// the main thread's events, what is polled for, and what threads handed over
				throwDeferredException();
				updateTimer();
				if (__updateWebSockets != null) __updateWebSockets();
				if (__updateWebViews != null) __updateWebViews();
				parent.__onDeliver.dispatch();
			case IDLE:
				if (__idleCallback != null) __idleCallback();

				// The loop reads the answer from deltaTime: below zero asks for another idle event
				// before the frame, and anything else lets it sleep until the frame is due
				if (__idleAgain)
				{
					__idleAgain = false;
					applicationEventInfo.deltaTime = -1;
				}
			default:
		}
	}

	// The time SDL took an input, on the clock of System.getTimer(). SDL's clock is
	// that clock already, but -Dsimulate_uptime moves getTimer() on, so the input
	// times move with it, wrapping as getTimer() does
	private static inline function __inputTime(timestamp:Int):Int
	{
		#if (simulate_uptime && !macro)
		var time = (timestamp < 0 ? timestamp + 4294967296.0 : timestamp) + Std.parseFloat(haxe.macro.Compiler.getDefine("simulate_uptime"));
		time = time % 4294967296.0;
		return Std.int(time < 2147483648.0 ? time : time - 4294967296.0);
		#else
		return timestamp;
		#end
	}

	private function __setIdleCallback(callback:Void->Void):Void
	{
		__idleCallback = callback;

		#if (!macro && lime_cffi)
		NativeCFFI.lime_application_set_idle_events(handle, callback != null);
		#end
	}

	#if (cpp && libhxcpp && HXCPP_GC_INCREMENTAL && !no_idle_gc)
	private function __stepCollector():Void
	{
		// With no cycle to advance, a step would start one. One that is under way is advanced
		// for as long as there is time before the frame.
		if (hxcpp.gc.Incremental.isActive())
		{
			hxcpp.gc.Incremental.step();
			__idleAgain = hxcpp.gc.Incremental.isActive();
		}
	}
	#end

	private function handleClipboardEvent():Void
	{
		Clipboard.__update();
	}

	private inline function __convertBusyWaitMode(value:BusyWaitMode):Int
	{
		return switch (value)
		{
			case OFF: 1;
			case ON: 2;

			default: 0;
		};
	}

	private inline function __convertFrameProfile(value:FrameProfile):Int
	{
		return switch (value)
		{
			case PRECISION: 1;
			case LOW_ENERGY: 2;
			case UNCAPPED: 3;

			default: 0;
		};
	}

	private inline function __convertTimePrecision(value:TimePrecision):Int
	{
		return switch (value)
		{
			case MILLISECOND: 1;

			case HIGH_RESOLUTION: 2;
			default: 0;
		};
	}

	private inline function __convertUncapMode(value:UncapMode):Int
	{
		return switch (value)
		{
			case SOFT: 1;
			case HARD: 2;
			default: 0;
		};
	}

	private inline function __convertVSyncMode(value:VSyncMode):Int
	{
		return switch (value)
		{
			case ON: 1;
			case ADAPTIVE: 2;
			case AUTO: 3;
			default: 0;
		};
	}

	// Dispatched while the system waits for the action a drop would take, which is read back from dragEventInfo
	private function handleDragEvent():Void
	{
		// The system's drag and drop calls this, and native code there drops what is thrown
		try
		{
			dispatchDragEvent();
		}
		catch (exception:Dynamic)
		{
			deferException(exception);
		}
	}

	private function dispatchDragEvent():Void
	{
		var info = dragEventInfo;

		if (info.type == DRAG_COMPLETE)
		{
			// A drag out ended, with the ID it started with
			var promise = NativeWindow.dragPromises.get(info.windowID);

			if (promise != null)
			{
				NativeWindow.dragPromises.remove(info.windowID);
				promise.complete(info.action);
			}

			return;
		}

		var window = parent.__windowByID.get(info.windowID);
		var allowedActions:DropAction = info.allowedActions;
		info.action = DropAction.NONE;
		if (window == null) return;

		switch (info.type)
		{
			case DRAG_ENTER:
				window.dropAction = DropAction.NONE;

				var data = DragData.__fromSystem(allowedActions);
				window.onDragEnter.dispatch(data, info.x, info.y);
				data.__active = false;

			case DRAG_OVER:
				window.onDragOver.dispatch(info.x, info.y);

			case DRAG_LEAVE:
				window.onDragLeave.dispatch();
				return;

			case DRAG_DROP:
				var data = DragData.__fromSystem(allowedActions);
				window.onDrop.dispatch(data, info.x, info.y);

				if ((window.dropAction : Int) & (allowedActions : Int) != 0)
				{
					// The window takes drops in place of SDL, so its file and text drops are dispatched from here
					var files:Array<String> = data.getData(FILE_LIST);
					var text:String = files == null || files.length == 0 ? data.getData(TEXT) : null;

					if ((files != null && files.length > 0) || text != null)
					{
						window.onDropStart.dispatch();

						if (files != null && files.length > 0)
						{
							for (file in files)
							{
								window.onDropFile.dispatch(file);
							}
						}
						else
						{
							window.onDropText.dispatch(text);
						}

						window.onDropEnd.dispatch();
					}
				}

				data.__active = false;

			default:
		}

		info.action = (window.dropAction : Int) & (allowedActions : Int);
	}

	private function handleDropEvent():Void
	{
		var text = CFFI.stringValue(dropEventInfo.file);
		var window = parent.__windowByID.get(dropEventInfo.windowID);

		if (window != null)
		{
			dispatchDropEvent(window, dropEventInfo.type, text);
		}
		else
		{
			// SDL doesn't always know the window, as for a file dropped on the application's icon
			for (window in parent.windows)
			{
				dispatchDropEvent(window, dropEventInfo.type, text);
			}
		}
	}

	private function dispatchDropEvent(window:Window, type:DropEventType, text:String):Void
	{
		switch (type)
		{
			case DROP_TEXT:
				window.onDropText.dispatch(text);
			case DROP_BEGIN:
				window.onDropStart.dispatch();
			case DROP_COMPLETE:
				window.onDropEnd.dispatch();
			default:
				window.onDropFile.dispatch(text);
		}
	}

	private function handleGamepadEvent():Void
	{
		switch (gamepadEventInfo.type)

		{
			case AXIS_MOVE:
				var gamepad = Gamepad.devices.get(gamepadEventInfo.id);
				if (gamepad != null) @:privateAccess gamepad.onAxisMove.__dispatchWithTimestamp(__inputTime(gamepadEventInfo.timestamp), gamepadEventInfo.axis,
					gamepadEventInfo.axisValue);
			case BUTTON_DOWN:
				var gamepad = Gamepad.devices.get(gamepadEventInfo.id);
				if (gamepad != null) @:privateAccess gamepad.onButtonDown.__dispatchWithTimestamp(__inputTime(gamepadEventInfo.timestamp), gamepadEventInfo.button);
			case BUTTON_UP:
				var gamepad = Gamepad.devices.get(gamepadEventInfo.id);
				if (gamepad != null) @:privateAccess gamepad.onButtonUp.__dispatchWithTimestamp(__inputTime(gamepadEventInfo.timestamp), gamepadEventInfo.button);
			case CONNECT:
				Gamepad.__connect(gamepadEventInfo.id);

			case DISCONNECT:
				Gamepad.__disconnect(gamepadEventInfo.id);

			case SENSOR_UPDATE:
				// The sensor comes in axis, and its readings in x, y and z
				var gamepad = Gamepad.devices.get(gamepadEventInfo.id);
				if (gamepad != null) @:privateAccess gamepad.onSensorUpdate.__dispatchWithTimestamp(__inputTime(gamepadEventInfo.timestamp), gamepadEventInfo.axis,
					gamepadEventInfo.x, gamepadEventInfo.y, gamepadEventInfo.z);

			case TOUCHPAD_DOWN, TOUCHPAD_MOVE, TOUCHPAD_UP:
				// The finger comes in button, and where it is in x and y
				var gamepad = Gamepad.devices.get(gamepadEventInfo.id);
				if (gamepad != null)
				{
					var event = gamepadEventInfo.type == TOUCHPAD_DOWN ? gamepad.onTouchpadDown : (gamepadEventInfo.type == TOUCHPAD_MOVE ? gamepad.onTouchpadMove : gamepad.onTouchpadUp);
					@:privateAccess event.__dispatchWithTimestamp(__inputTime(gamepadEventInfo.timestamp), gamepadEventInfo.button, gamepadEventInfo.x, gamepadEventInfo.y);
				}
		}
	}

	private function handleGeolocationEvent():Void
	{
		switch (geolocationEventInfo.type)
		{
			case GEOLOCATION_ERROR:
				NativeGeolocation.handleError(geolocationEventInfo.code);

			case GEOLOCATION_UPDATE:
				var info = geolocationEventInfo;
				NativeGeolocation.handleUpdate(new GeolocationPosition(info.latitude, info.longitude, info.altitude, info.horizontalAccuracy,
					info.verticalAccuracy, info.speed, info.heading, info.timestamp));
		}
	}

	private function handleJoystickEvent():Void
	{
		switch (joystickEventInfo.type)
		{
			case AXIS_MOVE:
				var joystick = Joystick.devices.get(joystickEventInfo.id);
				if (joystick != null) joystick.onAxisMove.dispatch(joystickEventInfo.index, joystickEventInfo.x);
			case HAT_MOVE:
				var joystick = Joystick.devices.get(joystickEventInfo.id);
				if (joystick != null) joystick.onHatMove.dispatch(joystickEventInfo.index, joystickEventInfo.eventValue);

			case BUTTON_DOWN:
				var joystick = Joystick.devices.get(joystickEventInfo.id);
				if (joystick != null) joystick.onButtonDown.dispatch(joystickEventInfo.index);
			case BUTTON_UP:
				var joystick = Joystick.devices.get(joystickEventInfo.id);
				if (joystick != null) joystick.onButtonUp.dispatch(joystickEventInfo.index);
			case CONNECT:
				Joystick.__connect(joystickEventInfo.id);
			case DISCONNECT:
				Joystick.__disconnect(joystickEventInfo.id);
		}
	}

	private function handleKeyEvent():Void
	{
		var window = parent.__windowByID.get(keyEventInfo.windowID);
		if (window != null)
		{
			var type:KeyEventType = keyEventInfo.type;

			var int32:Float = keyEventInfo.keyCode;
			var keyCode:KeyCode = Std.int(int32);
			var modifier:KeyModifier = keyEventInfo.modifier;

			switch (type)
			{
				case KEY_DOWN:
					// Key equivalents of the menu bar take priority, like native accelerators
					if (window.__backend.handleMenuKeyEquivalent(keyCode, modifier)) return;
					@:privateAccess window.onKeyDown.__dispatchWithTimestamp(__inputTime(keyEventInfo.timestamp), keyCode, modifier);
				case KEY_UP:
					@:privateAccess window.onKeyUp.__dispatchWithTimestamp(__inputTime(keyEventInfo.timestamp), keyCode, modifier);
			}

			#if (windows || linux)
			if (keyCode == RETURN)
			{
				if (type == KEY_DOWN)
				{
					if (toggleFullscreen && modifier.altKey && (!modifier.ctrlKey && !modifier.shiftKey && !modifier.metaKey))
					{
						toggleFullscreen = false;
						if (!window.onKeyDown.canceled)
						{
							window.fullscreen = !window.fullscreen;
						}
					}
				}
				else
				{
					toggleFullscreen = true;
				}
			}

			#if rpi
			if (keyCode == ESCAPE && modifier.ctrlKey && type == KEY_DOWN)
			{
				System.exit(0);
			}
			#end
			#elseif mac
			if (keyCode == F)
			{
				if (type == KEY_DOWN)
				{
					if (toggleFullscreen && (modifier.ctrlKey && modifier.metaKey) && (!modifier.altKey && !modifier.shiftKey))
					{
						toggleFullscreen = false;
						if (!window.onKeyDown.canceled)
						{
							window.fullscreen = !window.fullscreen;
						}
					}
				}
				else
				{
					toggleFullscreen = true;
				}
			}
			#elseif android
			if (keyCode == APP_CONTROL_BACK && modifier == KeyModifier.NONE && type == KEY_UP && !window.onKeyUp.canceled)
			{
				var mainActivity = JNI.createStaticField("org/haxe/extension/Extension", "mainActivity", "Landroid/app/Activity;");
				var moveTaskToBack = JNI.createMemberMethod("android/app/Activity", "moveTaskToBack", "(Z)Z");
				moveTaskToBack(mainActivity.get(), true);
			}
			#end
		}
	}

	// Native code calls this while it dispatches, with a flag its own cleanup clears, which a HashLink or Neko throw,
	// a longjmp, skipped: no local socket event was dispatched again. What a handler throws is thrown from the frame
	// loop instead, as for menus and drags (#2589)
	private function handleLocalSocketEvent():Void
	{
		try
		{
			dispatchLocalSocketEvent();
		}
		catch (exception:Dynamic)
		{
			deferException(exception);
		}
	}

	private function dispatchLocalSocketEvent():Void
	{
		switch (localSocketEventInfo.type)
		{
			case LOCAL_SOCKET_ACCEPT:
				var server = NativeLocalServer.getServer(localSocketEventInfo.id);
				if (server != null) server.handleAccept();

			case LOCAL_SOCKET_CLOSE:
				var socket = NativeLocalSocket.getSocket(localSocketEventInfo.id);
				if (socket != null) socket.handleClose();

			case LOCAL_SOCKET_CONNECT:
				var socket = NativeLocalSocket.getSocket(localSocketEventInfo.id);
				if (socket != null) socket.handleConnect();

			case LOCAL_SOCKET_DATA:
				var socket = NativeLocalSocket.getSocket(localSocketEventInfo.id);
				if (socket != null) socket.handleData(localSocketEventInfo.length);

			case LOCAL_SOCKET_ERROR:
				var socket = NativeLocalSocket.getSocket(localSocketEventInfo.id);
				if (socket != null) socket.handleError(localSocketEventInfo.error);
		}
	}

	private function handleMenuEvent():Void
	{
		switch (menuEventInfo.type)
		{
			case MENU_DOCK_SELECT:
				NativeDockIcon.handleMenuSelect(menuEventInfo.id);

			case MENU_CLOSE_WINDOW:
				NativeMenu.handleClose(NativeMenu.SOURCE_WINDOW, menuEventInfo.windowID, menuEventInfo.id);

			case MENU_CLOSE_TRAY_ICON:
				NativeMenu.handleClose(NativeMenu.SOURCE_TRAY_ICON, menuEventInfo.windowID, menuEventInfo.id);

			case MENU_CLOSE_APPLICATION:
				NativeMenu.handleClose(NativeMenu.SOURCE_APPLICATION, menuEventInfo.windowID, menuEventInfo.id);

			case MENU_CLOSE_DOCK:
				NativeMenu.handleClose(NativeMenu.SOURCE_DOCK, menuEventInfo.windowID, menuEventInfo.id);

			case MENU_SELECT:
				if (menuEventInfo.windowID == 0)
				{
					// Application menu
					var item = NativeMenu.getItem(menuItems, menuEventInfo.id);
					if (item != null) item.__select();
				}
				else
				{
					var window = parent.__windowByID.get(menuEventInfo.windowID);
					if (window != null) window.__backend.handleMenuSelect(menuEventInfo.id);
				}
		}
	}

	private function handleMouseEvent():Void
	{
		var window = parent.__windowByID.get(mouseEventInfo.windowID);

		if (window != null)
		{
			switch (mouseEventInfo.type)
			{
				case MOUSE_DOWN:
					window.clickCount = mouseEventInfo.clickCount;

					@:privateAccess window.onMouseDown.__dispatchWithTimestamp(__inputTime(mouseEventInfo.timestamp), mouseEventInfo.x, mouseEventInfo.y, mouseEventInfo.button);
					window.clickCount = 0;
				case MOUSE_UP:
					window.clickCount = mouseEventInfo.clickCount;
					@:privateAccess window.onMouseUp.__dispatchWithTimestamp(__inputTime(mouseEventInfo.timestamp), mouseEventInfo.x, mouseEventInfo.y, mouseEventInfo.button);

					window.clickCount = 0;
				case MOUSE_MOVE:
					@:privateAccess window.onMouseMove.__dispatchWithTimestamp(__inputTime(mouseEventInfo.timestamp), mouseEventInfo.x, mouseEventInfo.y);

					@:privateAccess window.onMouseMoveRelative.__dispatchWithTimestamp(__inputTime(mouseEventInfo.timestamp), mouseEventInfo.movementX, mouseEventInfo.movementY);
				case MOUSE_WHEEL:
					// The fractions of a step come in movementX and movementY
					if (window.preciseMouseWheel) @:privateAccess window.onMouseWheel.__dispatchWithTimestamp(__inputTime(mouseEventInfo.timestamp), mouseEventInfo.movementX,
						mouseEventInfo.movementY, UNKNOWN);
					else
						@:privateAccess window.onMouseWheel.__dispatchWithTimestamp(__inputTime(mouseEventInfo.timestamp), mouseEventInfo.x, mouseEventInfo.y, UNKNOWN);
				default:
			}
		}
	}

	private function handleOrientationEvent():Void
	{
		var orientation:Orientation = cast orientationEventInfo.orientation;
		var display = orientationEventInfo.display;
		switch (orientationEventInfo.type)
		{
			case DISPLAY_ORIENTATION_CHANGE:
				parent.onDisplayOrientationChange.dispatch(display, orientation);
			case DEVICE_ORIENTATION_CHANGE:
				parent.onDeviceOrientationChange.dispatch(orientation);
			case DISPLAY_CONNECT:
				var connected = System.getDisplay(display);
				if (connected != null) Display.onConnect.dispatch(connected);
			case DISPLAY_DISCONNECT:
				Display.onDisconnect.dispatch(display);
			case DISPLAY_MOVE:
				Display.onMove.dispatch(display);
		}
	}

	#if android
	private function handleJNIOrientationEvent(newOrientation:Int):Void
	{
		var orientation:Orientation = cast newOrientation;
		parent.onDeviceOrientationChange.dispatch(orientation);
	}
	#end

	private function handleRenderEvent():Void
	{
		// TODO: Allow windows to render independently
		// Over a copy, as a listener can close a window, which takes it out of the list and made the loop skip the next
		// one, and without the windows closed along the way (#2590)
		for (window in parent.__windows.copy())
		{
			if (window == null || parent.__windows.indexOf(window) == -1) continue;
			// parent.renderer = renderer;
			switch (renderEventInfo.type)
			{
				case RENDER:
					#if lime_skip_invisible_windows
					if (!window.visible) continue;
					#end
					if (window.context != null)
					{
						NativeWindow.rendering = window;

						if (window.__backend.__exposeFrames > 0)
						{
							window.__backend.__exposeFrames--;
							window.onExpose.dispatch();
						}

						window.__backend.render();
						window.onRender.dispatch(window.context);

						if (!window.onRender.canceled && parent.__windows.indexOf(window) > -1)
						{
							window.__backend.contextFlip();
						}

						NativeWindow.rendering = null;
					}

				case RENDER_CONTEXT_LOST:
					if (window.__backend.useHardware && window.context != null)
					{
						switch (window.context.type)
						{
							case OPENGL, OPENGLES, WEBGL:
								#if (lime_cffi && (lime_opengl || lime_opengles) && !display)
								var gl = window.context.gl;

								(gl : NativeOpenGLRenderContext).__contextLost();
								if (GL.context == gl) GL.context = null;
								#end
							default:
						}

						window.context = null;
						window.onRenderContextLost.dispatch();
					}
				case RENDER_CONTEXT_RESTORED:
					if (window.__backend.useHardware)
					{
						// The window's context again, made for its native context, which survives the reset (#2663)
						var context = window.__backend.__restoreRenderContext();
						if (context != null) window.onRenderContextRestored.dispatch(context);
					}
			}
		}

		if (renderEventInfo.type == RENDER)
		{
			// Each window made its own context current, so the main one is made current again
			// for what the application does with OpenGL until the next render
			var mainWindow = NativeWindow.getMainOpenGLWindow(parent);
			if (mainWindow != null) mainWindow.__backend.contextMakeCurrent();
		}
	}

	private function handleSensorEvent():Void
	{
		var sensor = Sensor.sensorByID.get(sensorEventInfo.id);
		if (sensor != null && sensor.enabled)
		{
			sensor.onUpdate.dispatch(sensorEventInfo.x, sensorEventInfo.y, sensorEventInfo.z);
		}
	}

	private function handleTextEvent():Void
	{
		var window = parent.__windowByID.get(textEventInfo.windowID);

		if (window != null)
		{
			switch (textEventInfo.type)

			{
				case TEXT_INPUT:
					window.onTextInput.dispatch(CFFI.stringValue(textEventInfo.text));
				case TEXT_EDIT:
					window.onTextEdit.dispatch(CFFI.stringValue(textEventInfo.text), textEventInfo.start, textEventInfo.length);
				default:
			}
		}
	}

	private function handleTouchEvent():Void
	{
		switch (touchEventInfo.type)
		{
			case TOUCH_START:
				var touch = unusedTouchesPool.pop();
				if (touch == null)
				{
					touch = new Touch(touchEventInfo.x, touchEventInfo.y, touchEventInfo.id, touchEventInfo.dx, touchEventInfo.dy, touchEventInfo.pressure,
						touchEventInfo.device);
				}
				else
				{
					touch.x = touchEventInfo.x;
					touch.y = touchEventInfo.y;
					touch.id = touchEventInfo.id;
					touch.dx = touchEventInfo.dx;
					touch.dy = touchEventInfo.dy;
					touch.pressure = touchEventInfo.pressure;

					touch.device = touchEventInfo.device;
				}
				currentTouches.set(touch.id, touch);

				@:privateAccess Touch.onStart.__dispatchWithTimestamp(__inputTime(touchEventInfo.timestamp), touch);
			case TOUCH_END:
				var touch = currentTouches.get(touchEventInfo.id);

				if (touch != null)
				{
					touch.x = touchEventInfo.x;
					touch.y = touchEventInfo.y;
					touch.dx = touchEventInfo.dx;

					touch.dy = touchEventInfo.dy;
					touch.pressure = touchEventInfo.pressure;

					@:privateAccess Touch.onEnd.__dispatchWithTimestamp(__inputTime(touchEventInfo.timestamp), touch);
					currentTouches.remove(touchEventInfo.id);
					unusedTouchesPool.add(touch);
				}

			case TOUCH_MOVE:
				var touch = currentTouches.get(touchEventInfo.id);
				if (touch != null)
				{
					touch.x = touchEventInfo.x;
					touch.y = touchEventInfo.y;
					touch.dx = touchEventInfo.dx;

					touch.dy = touchEventInfo.dy;
					touch.pressure = touchEventInfo.pressure;
					@:privateAccess Touch.onMove.__dispatchWithTimestamp(__inputTime(touchEventInfo.timestamp), touch);
				}
			default:
		}
	}

	private function handleTrayIconEvent():Void
	{
		var trayIcon = NativeTrayIcon.getTrayIcon(trayIconEventInfo.id);

		if (trayIcon != null)
		{
			switch (trayIconEventInfo.type)
			{
				case TRAY_ICON_CLICK:
					trayIcon.handleClick(trayIconEventInfo.x, trayIconEventInfo.y);
				case TRAY_ICON_MENU_SELECT:
					trayIcon.handleMenuSelect(trayIconEventInfo.itemID);
				case TRAY_ICON_RIGHT_CLICK:
					trayIcon.handleRightClick(trayIconEventInfo.x, trayIconEventInfo.y);
				case TRAY_ICON_MOUSE_DOWN:
					trayIcon.handleMouseDown(trayIconEventInfo.x, trayIconEventInfo.y, trayIconEventInfo.itemID);
				case TRAY_ICON_MOUSE_UP:
					trayIcon.handleMouseUp(trayIconEventInfo.x, trayIconEventInfo.y, trayIconEventInfo.itemID);
				case TRAY_ICON_DOUBLE_CLICK:
					trayIcon.handleDoubleClick(trayIconEventInfo.x, trayIconEventInfo.y, trayIconEventInfo.itemID);
			}
		}
	}

	private function handleWindowEvent():Void
	{
		var window = parent.__windowByID.get(windowEventInfo.windowID);
		if (window != null)
		{
			switch (windowEventInfo.type)
			{
				case WINDOW_ACTIVATE:
					advanceTimer();
					window.onActivate.dispatch();
					AudioManager.resume();
				case WINDOW_CLOSE:
					window.close();

				case WINDOW_DEACTIVATE:
					window.onDeactivate.dispatch();
					AudioManager.suspend();
					pauseTimer = System.__getTimer();
				case WINDOW_ENTER:
					window.onEnter.dispatch();
				case WINDOW_EXPOSE:
					window.onExpose.dispatch();
				case WINDOW_FOCUS_IN:
					window.onFocusIn.dispatch();

				case WINDOW_FOCUS_OUT:
					window.onFocusOut.dispatch();
				case WINDOW_LEAVE:
					window.onLeave.dispatch();

				case WINDOW_MAXIMIZE:
					window.__maximized = true;
					window.__fullscreen = window.__backend.getFullscreen();
					window.__minimized = false;
					window.onMaximize.dispatch();

				case WINDOW_MINIMIZE:
					window.__minimized = true;
					window.__maximized = false;
					window.__fullscreen = window.__backend.getFullscreen();
					window.onMinimize.dispatch();

				case WINDOW_MOVE:
					window.__x = windowEventInfo.x;
					window.__y = windowEventInfo.y;
					window.onMove.dispatch(windowEventInfo.x, windowEventInfo.y);

				case WINDOW_RESIZE:
					#if !lime_disable_window_scale_change
					#if (lime_cffi && !macro)
					// SDL2 reports scale changes as window resizes
					var newScale = NativeCFFI.lime_window_get_scale(window.__backend.handle);
					if (window.__scale != newScale)
					{
						window.__scale = newScale;
						window.onDisplayScaleChange.dispatch();
					}
					#end
					#end
					window.__width = windowEventInfo.width;
					window.__height = windowEventInfo.height;
					window.onResize.dispatch(windowEventInfo.width, windowEventInfo.height);

				case WINDOW_RESTORE:
					if (window.__fullscreen) window.__backend.__exposeFrames = 2;
					window.__fullscreen = window.__backend.getFullscreen();
					window.__maximized = false;
					window.__minimized = false;
					window.onRestore.dispatch();

				case WINDOW_SHOW:
					window.onShow.dispatch();
				case WINDOW_HIDE:
					window.onHide.dispatch();

				case WINDOW_SCREEN_KEYBOARD_SHOW:
					window.__setScreenKeyboard(true, windowEventInfo.x, windowEventInfo.y, windowEventInfo.width, windowEventInfo.height);
				case WINDOW_SCREEN_KEYBOARD_HIDE:
					window.__setScreenKeyboard(false, 0, 0, 0, 0);
			}
		}
	}

	private function updateTimer():Void
	{
		#if (lime_cffi && !macro)
		// The milliseconds until this should next run. The loop is asked to come back then,
		// if that is before an update, as it may be with an idle frame rate.
		var next = Math.POSITIVE_INFINITY;

		NativeTimers.take();
		if (Timer.sRunningTimers.length > 0)
		{
			var currentTime = System.__getTimer();

			var foundStopped = false;
			for (timer in Timer.sRunningTimers)
			{
				if (timer.mRunning)
				{
					if (currentTime >= timer.mFireAt)
					{
						// One that fell more than a period behind, as each does while the main thread is busy, keeps
						// no more than a period of the runs it missed, so it makes up one at most. It ran again at each
						// turn of the timers until it had made up every run, which kept an application at an idle
						// frame rate awake for as long, waking 130 times a second after a 10 s stall. One that is
						// always due, as one shorter than the frame period is, still runs with every update
						if (currentTime - timer.mFireAt > timer.mTime) timer.mFireAt = currentTime - timer.mTime;
						timer.mFireAt += timer.mTime;
						timer.run();
					}
				}
				else
				{
					foundStopped = true;
				}
			}

			if (foundStopped)
			{
				Timer.sRunningTimers = Timer.sRunningTimers.filter(function(val)
				{
					return val.mRunning;
				});
			}

			currentTime = System.__getTimer();

			for (timer in Timer.sRunningTimers)
			{
				if (timer.mRunning && timer.mFireAt - currentTime < next) next = timer.mFireAt - currentTime;
			}
		}
		#if (haxe_ver >= 4.2)
		#if target.threaded
		switch (sys.thread.Thread.current().events.progress())
		{
			case Now:
				next = 0;
			case At(time):
				var wait = (time - Sys.time()) * 1000;
				if (wait < next) next = wait;
			case AnyTime(time):
				if (time != null)
				{
					var wait = (time - Sys.time()) * 1000;
					if (wait < next) next = wait;
				}
			case Never:
		}
		#else
		// Duplicate code required because Haxe 3 can't handle
		// #if (haxe_ver >= 4.2 && target.threaded)
		@:privateAccess haxe.EntryPoint.processEvents();
		#end
		#else
		@:privateAccess haxe.EntryPoint.processEvents();
		#end

		if (__webSocketsPollDelay != null)
		{
			var delay = __webSocketsPollDelay();
			if (delay < next) next = delay;
		}
		if (__webViewsPollDelay != null)
		{
			var delay = __webViewsPollDelay();
			if (delay < next) next = delay;
		}
		if (next != Math.POSITIVE_INFINITY) __requestTimer(next > 0 ? next : 0);
		#end
	}
}

@:keep /*private*/ class ApplicationEventInfo
{
	public var deltaTime:Int;
	public var type:ApplicationEventType;

	public function new(type:ApplicationEventType = null, deltaTime:Int = 0)
	{
		this.type = type;
		this.deltaTime = deltaTime;
	}

	public function clone():ApplicationEventInfo
	{
		return new ApplicationEventInfo(type, deltaTime);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract ApplicationEventType(Int)
{
	var UPDATE = 0;
	var EXIT = 1;
	var IDLE = 2;
	var TIMER = 3;
}

@:keep /*private*/ class ClipboardEventInfo
{
	public var type:ClipboardEventType;

	public function new(type:ClipboardEventType = null)
	{
		this.type = type;
	}

	public function clone():ClipboardEventInfo
	{
		return new ClipboardEventInfo(type);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract ClipboardEventType(Int)
{
	var UPDATE = 0;
}

@:keep /*private*/ class DragEventInfo
{
	// In the order of lime::DragEvent, for HashLink
	public var action:Int;
	public var allowedActions:Int;
	public var type:DragEventType;
	public var windowID:Int;
	public var x:Float;
	public var y:Float;

	public function new(type:DragEventType = null, windowID:Int = 0, x:Float = 0, y:Float = 0, allowedActions:Int = 0, action:Int = 0)
	{
		this.type = type;
		this.windowID = windowID;
		this.x = x;
		this.y = y;
		this.allowedActions = allowedActions;
		this.action = action;
	}

	public function clone():DragEventInfo
	{
		return new DragEventInfo(type, windowID, x, y, allowedActions, action);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract DragEventType(Int)
{
	var DRAG_ENTER = 1;
	var DRAG_OVER = 2;
	var DRAG_LEAVE = 3;
	var DRAG_DROP = 4;
	var DRAG_COMPLETE = 5;
}

@:keep /*private*/ class DropEventInfo
{
	public var file:#if hl hl.Bytes #else String #end;
	public var type:DropEventType;
	public var windowID:Int;

	public function new(type:DropEventType = null, file = null, windowID:Int = 0)
	{
		this.type = type;
		this.file = file;
		this.windowID = windowID;
	}

	public function clone():DropEventInfo
	{
		return new DropEventInfo(type, file, windowID);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract DropEventType(Int)
{
	var DROP_FILE = 0;
	var DROP_TEXT = 1;
	var DROP_BEGIN = 2;
	var DROP_COMPLETE = 3;
}

@:keep /*private*/ class GamepadEventInfo
{
	public var axis:Int;
	public var button:Int;
	public var id:Int;
	public var type:GamepadEventType;
	public var axisValue:Float;
	public var timestamp:Int;
	public var x:Float;
	public var y:Float;
	public var z:Float;

	public function new(type:GamepadEventType = null, id:Int = 0, button:Int = 0, axis:Int = 0, value:Float = 0, timestamp:Int = 0, x:Float = 0, y:Float = 0,
			z:Float = 0)
	{
		this.type = type;
		this.id = id;
		this.button = button;
		this.axis = axis;
		this.axisValue = value;
		this.timestamp = timestamp;
		this.x = x;
		this.y = y;
		this.z = z;
	}

	public function clone():GamepadEventInfo
	{
		return new GamepadEventInfo(type, id, button, axis, axisValue, timestamp, x, y, z);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract GamepadEventType(Int)
{
	var AXIS_MOVE = 0;
	var BUTTON_DOWN = 1;
	var BUTTON_UP = 2;
	var CONNECT = 3;
	var DISCONNECT = 4;
	var SENSOR_UPDATE = 5;
	var TOUCHPAD_DOWN = 6;
	var TOUCHPAD_MOVE = 7;
	var TOUCHPAD_UP = 8;
}

// HashLink copies the native GeolocationEvent over this, so its fields are in the same order
@:keep /*private*/ class GeolocationEventInfo
{
	public var altitude:Float;
	public var code:Int;
	public var heading:Float;
	public var horizontalAccuracy:Float;
	public var latitude:Float;
	public var longitude:Float;
	public var speed:Float;
	public var timestamp:Float;
	public var type:GeolocationEventType;
	public var verticalAccuracy:Float;

	public function new(type:GeolocationEventType = null, code:Int = 0)
	{
		this.type = type;
		this.code = code;
		altitude = 0;
		heading = 0;
		horizontalAccuracy = 0;
		latitude = 0;
		longitude = 0;
		speed = 0;
		timestamp = 0;
		verticalAccuracy = 0;
	}

	public function clone():GeolocationEventInfo
	{
		var event = new GeolocationEventInfo(type, code);
		event.altitude = altitude;
		event.heading = heading;
		event.horizontalAccuracy = horizontalAccuracy;
		event.latitude = latitude;
		event.longitude = longitude;
		event.speed = speed;
		event.timestamp = timestamp;
		event.verticalAccuracy = verticalAccuracy;
		return event;
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract GeolocationEventType(Int)
{
	var GEOLOCATION_ERROR = 0;
	var GEOLOCATION_UPDATE = 1;
}

@:keep /*private*/ class JoystickEventInfo
{
	public var id:Int;
	public var index:Int;
	public var type:JoystickEventType;
	public var eventValue:Int;
	public var x:Float;
	public var y:Float;

	public function new(type:JoystickEventType = null, id:Int = 0, index:Int = 0, value:Int = 0, x:Float = 0, y:Float = 0)
	{
		this.type = type;
		this.id = id;
		this.index = index;

		this.eventValue = value;
		this.x = x;
		this.y = y;
	}

	public function clone():JoystickEventInfo
	{
		return new JoystickEventInfo(type, id, index, eventValue, x, y);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract JoystickEventType(Int)
{
	var AXIS_MOVE = 0;
	var HAT_MOVE = 1;
	var BUTTON_DOWN = 3;
	var BUTTON_UP = 4;
	var CONNECT = 5;
	var DISCONNECT = 6;
}

@:keep /*private*/ class KeyEventInfo
{
	public var keyCode:Float;
	public var modifier:Int;
	public var type:KeyEventType;
	public var windowID:Int;
	public var timestamp:Int;

	public function new(type:KeyEventType = null, windowID:Int = 0, keyCode:Float = 0, modifier:Int = 0, timestamp:Int = 0)
	{
		this.type = type;
		this.windowID = windowID;
		this.keyCode = keyCode;
		this.modifier = modifier;
		this.timestamp = timestamp;
	}

	public function clone():KeyEventInfo
	{
		return new KeyEventInfo(type, windowID, keyCode, modifier, timestamp);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract KeyEventType(Int)
{
	var KEY_DOWN = 0;
	var KEY_UP = 1;
}

@:keep /*private*/ class LocalSocketEventInfo
{
	public var error:Int;
	public var id:Int;
	public var length:Int;
	public var type:LocalSocketEventType;

	public function new(type:LocalSocketEventType = null, id:Int = 0, length:Int = 0, error:Int = 0)
	{
		this.type = type;
		this.id = id;
		this.length = length;
		this.error = error;
	}

	public function clone():LocalSocketEventInfo
	{
		return new LocalSocketEventInfo(type, id, length, error);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract LocalSocketEventType(Int)
{
	var LOCAL_SOCKET_ACCEPT = 0;
	var LOCAL_SOCKET_CLOSE = 1;
	var LOCAL_SOCKET_CONNECT = 2;
	var LOCAL_SOCKET_DATA = 3;
	var LOCAL_SOCKET_ERROR = 4;
}

@:keep /*private*/ class MenuEventInfo
{
	public var id:Int;
	public var type:MenuEventType;
	public var windowID:Int;

	public function new(type:MenuEventType = null, windowID:Int = 0, id:Int = 0)
	{
		this.type = type;
		this.windowID = windowID;
		this.id = id;
	}

	public function clone():MenuEventInfo
	{
		return new MenuEventInfo(type, windowID, id);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract MenuEventType(Int)
{
	var MENU_SELECT = 0;
	var MENU_DOCK_SELECT = 1;
	var MENU_CLOSE_WINDOW = 2;
	var MENU_CLOSE_TRAY_ICON = 3;
	var MENU_CLOSE_APPLICATION = 4;
	var MENU_CLOSE_DOCK = 5;
}

@:keep /*private*/ class MouseEventInfo
{
	public var button:Int;
	public var movementX:Float;
	public var movementY:Float;
	public var type:MouseEventType;
	public var windowID:Int;
	public var x:Float;
	public var y:Float;
	public var clickCount:Int;
	public var timestamp:Int;

	public function new(type:MouseEventType = null, windowID:Int = 0, x:Float = 0, y:Float = 0, button:Int = 0, movementX:Float = 0, movementY:Float = 0,
			clickCount:Int = 0, timestamp:Int = 0)
	{
		this.type = type;
		this.windowID = windowID;

		this.x = x;
		this.y = y;
		this.button = button;
		this.movementX = movementX;
		this.movementY = movementY;
		this.clickCount = clickCount;
		this.timestamp = timestamp;
	}

	public function clone():MouseEventInfo
	{
		return new MouseEventInfo(type, windowID, x, y, button, movementX, movementY, clickCount, timestamp);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract MouseEventType(Int)
{
	var MOUSE_DOWN = 0;
	var MOUSE_UP = 1;
	var MOUSE_MOVE = 2;
	var MOUSE_WHEEL = 3;
}

@:keep /*private*/ class RenderEventInfo
{
	public var type:RenderEventType;

	public function new(type:RenderEventType = null)
	{
		this.type = type;
	}

	public function clone():RenderEventInfo
	{
		return new RenderEventInfo(type);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract RenderEventType(Int)
{
	var RENDER = 0;
	var RENDER_CONTEXT_LOST = 1;
	var RENDER_CONTEXT_RESTORED = 2;
}

@:keep /*private*/ class SensorEventInfo
{
	public var id:Int;
	public var x:Float;
	public var y:Float;
	public var z:Float;
	public var type:SensorEventType;

	public function new(type:SensorEventType = null, id:Int = 0, x:Float = 0, y:Float = 0, z:Float = 0)
	{
		this.type = type;
		this.id = id;
		this.x = x;

		this.y = y;
		this.z = z;
	}

	public function clone():SensorEventInfo
	{
		return new SensorEventInfo(type, id, x, y, z);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract SensorEventType(Int)
{
	var ACCELEROMETER = 0;
	var GYROSCOPE = 1;
}

@:keep /*private*/ class TextEventInfo
{
	public var id:Int;
	public var length:Int;
	public var start:Int;
	public var text:#if hl hl.Bytes #else String #end;
	public var type:TextEventType;
	public var windowID:Int;

	public function new(type:TextEventType = null, windowID:Int = 0, text = null, start:Int = 0, length:Int = 0)
	{
		this.type = type;
		this.windowID = windowID;
		this.text = text;
		this.start = start;
		this.length = length;
	}

	public function clone():TextEventInfo
	{
		return new TextEventInfo(type, windowID, text, start, length);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract TextEventType(Int)
{
	var TEXT_INPUT = 0;
	var TEXT_EDIT = 1;
}

@:keep /*private*/ class TouchEventInfo
{
	public var device:Int;
	public var dx:Float;
	public var dy:Float;
	public var id:Int;
	public var pressure:Float;
	public var type:TouchEventType;
	public var x:Float;
	public var y:Float;
	public var timestamp:Int;

	public function new(type:TouchEventType = null, x:Float = 0, y:Float = 0, id:Int = 0, dx:Float = 0, dy:Float = 0, pressure:Float = 0, device:Int = 0,
			timestamp:Int = 0)
	{
		this.type = type;
		this.x = x;

		this.y = y;
		this.id = id;
		this.dx = dx;
		this.dy = dy;
		this.pressure = pressure;
		this.device = device;
		this.timestamp = timestamp;
	}

	public function clone():TouchEventInfo
	{
		return new TouchEventInfo(type, x, y, id, dx, dy, pressure, device, timestamp);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract TouchEventType(Int)
{
	var TOUCH_START = 0;
	var TOUCH_END = 1;
	var TOUCH_MOVE = 2;
}

@:keep /*private*/ class TrayIconEventInfo
{
	public var id:Int;
	public var itemID:Int;
	public var type:TrayIconEventType;
	public var x:Int;
	public var y:Int;

	public function new(type:TrayIconEventType = null, id:Int = 0, itemID:Int = 0, x:Int = 0, y:Int = 0)
	{
		this.type = type;
		this.id = id;
		this.itemID = itemID;
		this.x = x;
		this.y = y;
	}

	public function clone():TrayIconEventInfo
	{
		return new TrayIconEventInfo(type, id, itemID, x, y);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract TrayIconEventType(Int)
{
	var TRAY_ICON_CLICK = 0;
	var TRAY_ICON_MENU_SELECT = 1;
	var TRAY_ICON_RIGHT_CLICK = 2;
	var TRAY_ICON_MOUSE_DOWN = 3;
	var TRAY_ICON_MOUSE_UP = 4;
	var TRAY_ICON_DOUBLE_CLICK = 5;
}

@:keep /*private*/ class WindowEventInfo
{
	public var height:Int;
	public var type:WindowEventType;
	public var width:Int;
	public var windowID:Int;
	public var x:Int;
	public var y:Int;

	public function new(type:WindowEventType = null, windowID:Int = 0, width:Int = 0, height:Int = 0, x:Int = 0, y:Int = 0)
	{
		this.type = type;
		this.windowID = windowID;
		this.width = width;
		this.height = height;
		this.x = x;
		this.y = y;
	}

	public function clone():WindowEventInfo
	{
		return new WindowEventInfo(type, windowID, width, height, x, y);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract WindowEventType(Int)
{
	var WINDOW_ACTIVATE = 0;
	var WINDOW_CLOSE = 1;
	var WINDOW_DEACTIVATE = 2;
	var WINDOW_ENTER = 3;
	var WINDOW_EXPOSE = 4;
	var WINDOW_FOCUS_IN = 5;
	var WINDOW_FOCUS_OUT = 6;
	var WINDOW_LEAVE = 7;
	var WINDOW_MAXIMIZE = 8;
	var WINDOW_MINIMIZE = 9;
	var WINDOW_MOVE = 10;
	var WINDOW_RESIZE = 11;
	var WINDOW_RESTORE = 12;
	var WINDOW_SHOW = 13;
	var WINDOW_HIDE = 14;
	var WINDOW_SCREEN_KEYBOARD_SHOW = 15;
	var WINDOW_SCREEN_KEYBOARD_HIDE = 16;
}

@:keep /*private*/ class OrientationEventInfo
{
	public var orientation:Int;
	public var display:Int;
	public var type:OrientationEventType;

	public function new(type:OrientationEventType = null, orientation:Int = 0, display:Int = -1)
	{
		this.type = type;
		this.orientation = orientation;
		this.display = display;
	}

	public function clone():OrientationEventInfo
	{
		return new OrientationEventInfo(type, orientation, display);
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract OrientationEventType(Int)
{
	var DISPLAY_ORIENTATION_CHANGE = 0;
	var DEVICE_ORIENTATION_CHANGE = 1;
	var DISPLAY_CONNECT = 2;
	var DISPLAY_DISCONNECT = 3;
	var DISPLAY_MOVE = 4;
}

#if android
@:keep
private class OrientationChangeListener implements JNISafety
{
	private var callback:Int->Void;

	public function new(callback:Int->Void)
	{
		this.callback = callback;
	}

	@:runOnMainThread
	public function onOrientationChanged(orientation:Int):Void
	{
		callback(orientation);
	}
}
#end
