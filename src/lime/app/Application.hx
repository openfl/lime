package lime.app;

#if (haxe_ver < 4.307)
#error "Lime 9 requires Haxe 4.3.7 or later"
#end

import lime.graphics.RenderContext;
import lime.system.System;
import lime.system.Orientation;
import lime.ui.Gamepad;
import lime.ui.GamepadAxis;
import lime.ui.GamepadButton;
import lime.ui.Joystick;
import lime.ui.JoystickHatPosition;
import lime.ui.KeyCode;
import lime.ui.KeyModifier;
import lime.ui.Menu;
import lime.ui.MouseButton;
import lime.ui.MouseWheelMode;
import lime.ui.Touch;
import lime.ui.Window;
import lime.ui.WindowAttributes;
import lime.utils.Preloader;

/**
	The Application class forms the foundation for most Lime projects.
	It is common to extend this class in a main class. It is then possible
	to override "on" functions in the class in order to handle standard events
	that are relevant.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.ui.Menu)
@:access(lime.ui.Window)
class Application extends Module
{
	/**
		The current Application instance that is executing
	**/
	public static var current(default, null):Application;

	/**
		Whether the application has its own menu bar, set using `menu`.

		This is `true` on macOS, where the menu bar belongs to the application
		rather than to its windows, and on HTML5, where windows without a menu
		of their own show it. Elsewhere, use `Window.menu` when
		`Window.supportsMenu` is `true`.
	**/
	public static var supportsMenu(get, never):Bool;

	/**
		The device's orientation.
	**/
	public var deviceOrientation(get, never):Orientation;

	/**
		Meta-data values for the application, such as a version or a package name
	**/
	public var meta:Map<String, String>;

	/**
		The menu bar of the application, or `null` for the default menu bar.

		On macOS, the submenu of the first item becomes the application menu,
		which is titled with the application name. Other top-level items should
		have submenus. Changes to the menu are applied immediately.

		On macOS, the menu starts as a copy of the default menu bar, with its
		About, Hide, Services, Quit and Window items, so that items can be added
		to it. Those items still do what they do on the default menu bar, and are
		selected as other items are, although canceling `onSelect` does not stop
		them. Setting `null` restores the default.

		Has no visible effect where `Application.supportsMenu` is `false`.
	**/
	public var menu(get, set):Menu;

	/**
		A list of currently attached Module instances
	**/
	public var modules(default, null):Array<IModule>;

	/**
		Advanced frame pacing options for the current application.
		On native targets, these settings apply to the shared
		application main loop.
	**/
	public var frameOptions(get, set):FrameOptions;

	/**
		The time between this update and the one before it, in milliseconds.

		`onUpdate` gives the same time rounded to whole milliseconds, carrying what
		it rounds off to the next update. This is the time as the frame loop
		measured it: at 60 frames a second it stays near 16.67, where `onUpdate`
		gives 17, 17 and 16 in turn, so movement that is scaled by it is even from
		one frame to the next. On Flash and AIR it is in whole milliseconds.
	**/
	public var frameDeltaTime(default, null):Float = 0;

	/**
		The current frame pacing profile for this application.
		On native targets, this controls the shared application
		main loop strategy. See `FrameProfile` for how it combines with
		`frameOptions`, `vsyncMode` and `Window.frameRate`.
	**/
	public var frameProfile(get, set):FrameProfile;

	/**
		Update events are dispatched each frame (usually just before rendering),
		with the milliseconds since the last one. `frameDeltaTime` has that time
		with its fractions.

		On native targets, every event that reached the application before a frame
		is dispatched before that frame's update, however long frames or listeners
		take, so an update always follows the input that came before it.
	**/
	public var onUpdate = new Event<Int->Void>();

	/**
		Dispatched when a new window has been created by this application
	**/
	public var onCreateWindow = new Event<Window->Void>();

	/**
		Dispatched when the orientation of the display has changed.
	**/
	public var onDisplayOrientationChange = new Event<Int->Orientation->Void>();

	/**
		Dispatched when the orientation of the device has changed. Typically,
		the display and device orientation values are the same. However, if the
		display orientation is locked to portrait or landscape, the display and
		device orientations may be different.
	**/
	public var onDeviceOrientationChange = new Event<Orientation->Void>();

	/**
		The Preloader for the current Application
	**/
	public var preloader(get, null):Preloader;

	/**
		The Window associated with this Application, or the first Window
		if there are multiple Windows active
	**/
	public var window(get, null):Window;

	/**
		A list of active Window instances associated with this Application
	**/
	public var windows(get, null):Array<Window>;

	/**
		The requested vertical-sync behavior for this application.
		On native targets, this applies to the shared application
		render loop and active windows.
	**/
	public var vsyncMode(get, set):VSyncMode;

	@:noCompletion private var __backend:ApplicationBackend;
	@:noCompletion private var __frameRate:Float;
	@:noCompletion private var __frameConfigured:Bool;
	@:noCompletion private var __frameOptions:FrameOptions;
	@:noCompletion private var __frameProfile:FrameProfile;
	// What the application set before its first window, which the window's attributes then leave alone
	@:noCompletion private var __frameOptionsSet:FrameOptions;
	@:noCompletion private var __frameProfileSet:Bool;
	@:noCompletion private var __vsyncModeSet:Bool;
	@:noCompletion private var __menu:Menu;
	// What threads hand to the main thread is handed over in each update. Where frames come at
	// an idle rate it is handed over between them as well, with no update or render, by this.
	@:noCompletion private var __onDeliver = new Event<Void->Void>();
	@:noCompletion private var __preloader:Preloader;
	@:noCompletion private var __vsyncMode:VSyncMode;
	@:noCompletion private var __window:Window;
	@:noCompletion private var __windowCreationError:String;
	@:noCompletion private var __windowByID:Map<Int, Window>;
	@:noCompletion private var __windows:Array<Window>;

	private static function __init__()
	{
		var _init = ApplicationBackend;
		#if commonjs
		var p = untyped Application.prototype;
		untyped Object.defineProperties(p,
			{
				"frameOptions": {get: p.get_frameOptions, set: p.set_frameOptions},
				"frameProfile": {get: p.get_frameProfile, set: p.set_frameProfile},
				"menu": {get: p.get_menu, set: p.set_menu},
				"preloader": {get: p.get_preloader},
				"vsyncMode": {get: p.get_vsyncMode, set: p.set_vsyncMode},
				"window": {get: p.get_window},
				"windows": {get: p.get_windows}
			});
		#end
	}

	/**
		Creates a new Application instance
	**/
	public function new()
	{
		super();

		if (Application.current == null)
		{
			Application.current = this;
		}

		meta = new Map();
		modules = new Array();
		__frameRate = 60;
		__frameConfigured = false;
		__frameOptions =
			{
				timePrecision: TimePrecision.AUTO,
				busyWait: BusyWaitMode.AUTO,
				uncapMode: UncapMode.OFF,
				backgroundFrameRate: 30,
				idleFrameRate: 0
			};
		__frameProfile = FrameProfile.BALANCED;
		__frameProfileSet = false;
		__vsyncModeSet = false;
		__windowByID = new Map();
		__windows = new Array();
		__vsyncMode = VSyncMode.OFF;

		__backend = new ApplicationBackend(this);
		__backend.configureFrameTiming(__frameProfile, __frameRate, __copyFrameOptions(__frameOptions));
		__backend.setVSyncMode(__vsyncMode);

		__registerLimeModule(this);

		__preloader = new Preloader();
		__preloader.onProgress.add(onPreloadProgress);
		__preloader.onComplete.add(onPreloadComplete);
	}

	/**
		Adds a new module to the Application
		@param	module	A module to add
	**/
	public function addModule(module:IModule):Void
	{
		module.__registerLimeModule(this);
		modules.push(module);
	}

	/**
		Creates a new Window and adds it to the Application
		@param	attributes	A set of parameters to initialize the window
		@return	The new Window, or null if it could not be created
	**/
	public function createWindow(attributes:WindowAttributes):Window
	{
		var window = __createWindow(attributes);
		__addWindow(window);
		return window;
	}

	#if (lime_cffi && sys && !macro)
	@:noCompletion private function __failFirstWindow():Void
	{
		var message = "Could not create a window";
		if (__windowCreationError != null && __windowCreationError != "") message += ": " + __windowCreationError;
		#if software_gl
		message += "\n\nSetting the environment variable LIME_SOFTWARE_GL=1 draws without the GPU.";
		#end
		try
		{
			Sys.stderr().writeString(message + "\n");
		}
		catch (e:Dynamic)
		{
			// A desktop application may have no stderr
		}
		var title = meta != null && meta.exists("title") ? meta.get("title") : "";
		@:privateAccess lime._internal.backend.native.NativeCFFI.lime_window_alert(null, message, title);
		lime.system.System.exit(1);
	}
	#end

	/**
		Execute the Application. On native platforms, this method
		blocks until the application is finished running. On other
		platforms, it will return immediately
		@return	An exit code, 0 if there was no error
	**/
	public function exec():Int
	{
		Application.current = this;

		#if (lime_cffi && sys && !macro)
		// An application that starts with no window, as its first one couldn't be made, says why and ends, whichever
		// template made it, where only Lime's own ApplicationMain did (#2606)
		if (window == null && __windows.length == 0 && __windowCreationError != null) __failFirstWindow();
		#end

		return __backend.exec();
	}

	/**
		Configure the frame pacing profile, optional pacing overrides,
		and optional vertical-sync mode at runtime.
	**/
	public function configureFrameTiming(profile:FrameProfile, ?options:FrameOptions, ?vsyncMode:VSyncMode):Void
	{
		__setFrameConfiguration(profile, options, vsyncMode);
	}

	/**
		Called when a gamepad axis move event is fired
		@param	gamepad	The current gamepad
		@param	axis	The axis that was moved
		@param	value	The axis value (between 0 and 1)
	**/
	public function onGamepadAxisMove(gamepad:Gamepad, axis:GamepadAxis, value:Float):Void {}

	/**
		Called when a gamepad button down event is fired
		@param	gamepad	The current gamepad
		@param	button	The button that was pressed
	**/
	public function onGamepadButtonDown(gamepad:Gamepad, button:GamepadButton):Void {}

	/**
		Called when a gamepad button up event is fired
		@param	gamepad	The current gamepad
		@param	button	The button that was released
	**/
	public function onGamepadButtonUp(gamepad:Gamepad, button:GamepadButton):Void {}

	/**
		Called when a gamepad is connected
		@param	gamepad	The gamepad that was connected
	**/
	public function onGamepadConnect(gamepad:Gamepad):Void {}

	/**
		Called when a gamepad is disconnected
		@param	gamepad	The gamepad that was disconnected
	**/
	public function onGamepadDisconnect(gamepad:Gamepad):Void {}

	/**
		Called when a joystick axis move event is fired
		@param	joystick	The current joystick
		@param	axis	The axis that was moved
		@param	value	The axis value (between 0 and 1)
	**/
	public function onJoystickAxisMove(joystick:Joystick, axis:Int, value:Float):Void {}

	/**
		Called when a joystick button down event is fired
		@param	joystick	The current joystick
		@param	button	The button that was pressed
	**/
	public function onJoystickButtonDown(joystick:Joystick, button:Int):Void {}

	/**
		Called when a joystick button up event is fired
		@param	joystick	The current joystick
		@param	button	The button that was released
	**/
	public function onJoystickButtonUp(joystick:Joystick, button:Int):Void {}

	/**
		Called when a joystick is connected
		@param	joystick	The joystick that was connected
	**/
	public function onJoystickConnect(joystick:Joystick):Void {}

	/**
		Called when a joystick is disconnected
		@param	joystick	The joystick that was disconnected
	**/
	public function onJoystickDisconnect(joystick:Joystick):Void {}

	/**
		Called when a joystick hat move event is fired
		@param	joystick	The current joystick
		@param	hat	The hat that was moved
		@param	position	The current hat position
	**/
	public function onJoystickHatMove(joystick:Joystick, hat:Int, position:JoystickHatPosition):Void {}

	/**
		Called when a key down event is fired on the primary window
		@param	keyCode	The code of the key that was pressed
		@param	modifier	The modifier of the key that was pressed
	**/
	public function onKeyDown(keyCode:KeyCode, modifier:KeyModifier):Void {}

	/**
		Called when a key up event is fired on the primary window
		@param	keyCode	The code of the key that was released
		@param	modifier	The modifier of the key that was released
	**/
	public function onKeyUp(keyCode:KeyCode, modifier:KeyModifier):Void {}

	/**
		Called when the module is exiting
	**/
	public function onModuleExit(code:Int):Void {}

	/**
		Called when a mouse down event is fired on the primary window
		@param	x	The current x coordinate of the mouse
		@param	y	The current y coordinate of the mouse
		@param	button	The ID of the mouse button that was pressed
	**/
	public function onMouseDown(x:Float, y:Float, button:MouseButton):Void {}

	/**
		Called when a mouse move event is fired on the primary window
		@param	x	The current x coordinate of the mouse
		@param	y	The current y coordinate of the mouse
	**/
	public function onMouseMove(x:Float, y:Float):Void {}

	/**
		Called when a mouse move relative event is fired on the primary window
		@param	x	The x movement of the mouse
		@param	y	The y movement of the mouse
	**/
	public function onMouseMoveRelative(x:Float, y:Float):Void {}

	/**
		Called when a mouse up event is fired on the primary window
		@param	x	The current x coordinate of the mouse
		@param	y	The current y coordinate of the mouse
		@param	button	The ID of the button that was released
	**/
	public function onMouseUp(x:Float, y:Float, button:MouseButton):Void {}

	/**
		Called when a mouse wheel event is fired on the primary window
		@param	deltaX	The amount of horizontal scrolling (if applicable)
		@param	deltaY	The amount of vertical scrolling (if applicable)
		@param	deltaMode	The units of measurement used
	**/
	public function onMouseWheel(deltaX:Float, deltaY:Float, deltaMode:MouseWheelMode):Void {}

	/**
		Called when a preload complete event is fired
	**/
	public function onPreloadComplete():Void {}

	/**
		Called when a preload progress event is fired
		@param	loaded	The number of items that are loaded
		@param	total	The total number of items will be loaded
	**/
	public function onPreloadProgress(loaded:Float, total:Float):Void {}

	/**
		Called when a render context is lost on the primary window
	**/
	public function onRenderContextLost():Void {}

	/**
		Called when a render context is restored on the primary window
		@param	context	The render context relevant to the event
	**/
	public function onRenderContextRestored(context:RenderContext):Void {}

	/**
		Called when a text edit event is fired on the primary window
		@param	text	The current replacement text
		@param	start	The starting index for the edit
		@param	length	The length of the edit
	**/
	public function onTextEdit(text:String, start:Int, length:Int):Void {}

	/**
		Called when a text input event is fired on the primary window
		@param	text	The current input text
	**/
	public function onTextInput(text:String):Void {}

	/**
		Called when a touch cancel event is fired
		@param	touch	The current touch object
	**/
	public function onTouchCancel(touch:Touch):Void {}

	/**
		Called when a touch end event is fired
		@param	touch	The current touch object
	**/
	public function onTouchEnd(touch:Touch):Void {}

	/**
		Called when a touch move event is fired
		@param	touch	The current touch object
	**/
	public function onTouchMove(touch:Touch):Void {}

	/**
		Called when a touch start event is fired
		@param	touch	The current touch object
	**/
	public function onTouchStart(touch:Touch):Void {}

	/**
		Called when a window activate event is fired on the primary window
	**/
	public function onWindowActivate():Void {}

	/**
		Called when a window close event is fired on the primary window
	**/
	public function onWindowClose():Void {}

	/**
		Called when the primary window is created
	**/
	public function onWindowCreate():Void {}

	/**
		Called when a window deactivate event is fired on the primary window
	**/
	public function onWindowDeactivate():Void {}

	/**
		Called when a window drop file event is fired on the primary window
	**/
	public function onWindowDropFile(file:String):Void {}

	/**
		Called when a window enter event is fired on the primary window
	**/
	public function onWindowEnter():Void {}

	/**
		Called when a window expose event is fired on the primary window
	**/
	public function onWindowExpose():Void {}

	/**
		Called when a window focus in event is fired on the primary window
	**/
	public function onWindowFocusIn():Void {}

	/**
		Called when a window focus out event is fired on the primary window
	**/
	public function onWindowFocusOut():Void {}

	/**
		Called when the primary window enters fullscreen
	**/
	public function onWindowFullscreen():Void {}

	/**
		Called when a window leave event is fired on the primary window
	**/
	public function onWindowLeave():Void {}

	/**
		Called when a window move event is fired on the primary window
		@param	x	The x position of the window in desktop coordinates
		@param	y	The y position of the window in desktop coordinates
	**/
	public function onWindowMove(x:Float, y:Float):Void {}

	/**
		Called when the primary window is minimized
	**/
	public function onWindowMinimize():Void {}

	/**
		Called when a window resize event is fired on the primary window
		@param	width	The width of the window
		@param	height	The height of the window
	**/
	public function onWindowResize(width:Int, height:Int):Void {}

	/**
		Called when the primary window is restored from being minimized or fullscreen
	**/
	public function onWindowRestore():Void {}

	/**
		Removes a module from the Application
		@param	module	A module to remove
	**/
	public function removeModule(module:IModule):Void
	{
		if (module != null)
		{
			module.__unregisterLimeModule(this);
			modules.remove(module);
		}
	}

	/**
		Asks for a frame: an update, and a render of each window.

		It is for applications that set `FrameOptions.idleFrameRate` to draw only
		when something changes. The frame comes once the events being handled have
		been, and no sooner than the frame rate allows after the last one, so asking
		on every mouse move still draws no more than `Window.frameRate` frames a
		second. Asking several times before the frame comes gives one frame. An
		application that animates asks again from each update, and gets its frames
		at the frame rate.

		It can be called from any thread, which wakes an application that is
		waiting, as when work on another thread ends with something to show.

		Without an idle frame rate, frames already come as often as the frame rate
		allows, and this changes nothing. While every window is minimised or
		hidden, frames keep to `FrameOptions.backgroundFrameRate`. On HTML5 the
		frame comes with the browser's next animation frame. Flash and AIR frames
		follow the stage frame rate, where this does nothing.
	**/
	public function requestFrame():Void
	{
		if (__backend != null) __backend.requestFrame();
	}

	// Asks for `__onDeliver`, for something that waits to be handed over on the main thread.
	// From any thread. It brings no frame: a listener that changes what is drawn asks for one.
	@:noCompletion private function __requestDelivery():Void
	{
		if (__backend != null) __backend.requestDelivery();
	}

	/**
		Called when a render event is fired on the primary window
		@param	context	The render context ready to be rendered
	**/
	public function render(context:RenderContext):Void {}

	/**
		Called when an update event is fired on the primary window
		@param	deltaTime	The amount of time in milliseconds that has elapsed since the last update
	**/
	public function update(deltaTime:Int):Void {}

	@:noCompletion private function __addWindow(window:Window):Void
	{
		if (window != null)
		{
			__windows.push(window);
			__windowByID.set(window.id, window);

			window.onClose.add(__onWindowClose.bind(window), false, -10000);

			if (__window == null)
			{
				__window = window;

				window.onActivate.add(onWindowActivate);
				window.onRenderContextLost.add(onRenderContextLost);
				window.onRenderContextRestored.add(onRenderContextRestored);
				window.onDeactivate.add(onWindowDeactivate);
				window.onDropFile.add(onWindowDropFile);
				window.onEnter.add(onWindowEnter);
				window.onExpose.add(onWindowExpose);
				window.onFocusIn.add(onWindowFocusIn);
				window.onFocusOut.add(onWindowFocusOut);
				window.onFullscreen.add(onWindowFullscreen);
				window.onKeyDown.add(onKeyDown);
				window.onKeyUp.add(onKeyUp);
				window.onLeave.add(onWindowLeave);
				window.onMinimize.add(onWindowMinimize);
				window.onMouseDown.add(onMouseDown);
				window.onMouseMove.add(onMouseMove);
				window.onMouseMoveRelative.add(onMouseMoveRelative);
				window.onMouseUp.add(onMouseUp);
				window.onMouseWheel.add(onMouseWheel);
				window.onMove.add(onWindowMove);
				window.onRender.add(render);
				window.onResize.add(onWindowResize);
				window.onRestore.add(onWindowRestore);
				window.onTextEdit.add(onTextEdit);
				window.onTextInput.add(onTextInput);

				onWindowCreate();
			}

			onCreateWindow.dispatch(window);
		}
	}

	@:noCompletion private function __createWindow(attributes:WindowAttributes):Window
	{
		__windowCreationError = null;
		var window = new Window(this, attributes);
		if (window.id == -1)
		{
			// A failure without a message is still one, which exec() reports
			if (__windowCreationError == null) __windowCreationError = "";
			return null;
		}
		__seedFrameConfiguration(attributes);
		return window;
	}

	@:noCompletion private override function __registerLimeModule(application:Application):Void
	{
		application.onUpdate.add(update);
		application.onExit.add(onModuleExit, false, 0);
		application.onExit.add(__onModuleExit, false, -1000);

		for (gamepad in Gamepad.devices)
		{
			__onGamepadConnect(gamepad);
		}

		Gamepad.onConnect.add(__onGamepadConnect);

		for (joystick in Joystick.devices)
		{
			__onJoystickConnect(joystick);
		}

		Joystick.onConnect.add(__onJoystickConnect);

		Touch.onCancel.add(onTouchCancel);
		Touch.onStart.add(onTouchStart);
		Touch.onMove.add(onTouchMove);
		Touch.onEnd.add(onTouchEnd);
	}

	@:noCompletion private function __removeWindow(window:Window):Void
	{
		if (window != null && __windowByID.exists(window.id))
		{
			if (__window == window)
			{
				__window = null;
			}

			__windows.remove(window);
			__windowByID.remove(window.id);
			window.close();

			if (window.__menu != null)
			{
				@:privateAccess window.__menu.__windows.remove(window);
			}

			__checkForAllWindowsClosed();
		}
	}

	@:noCompletion private function __checkForAllWindowsClosed():Void
	{
		// air handles this automatically with NativeApplication.autoExit
		#if !air
		if (__windows.length == 0)
		{
			#if !lime_doc_gen
			System.exit(0);
			#end
		}
		#end
	}

	@:noCompletion private function __onGamepadConnect(gamepad:Gamepad):Void
	{
		onGamepadConnect(gamepad);

		gamepad.onAxisMove.add(onGamepadAxisMove.bind(gamepad));
		gamepad.onButtonDown.add(onGamepadButtonDown.bind(gamepad));
		gamepad.onButtonUp.add(onGamepadButtonUp.bind(gamepad));
		gamepad.onDisconnect.add(onGamepadDisconnect.bind(gamepad));
	}

	@:noCompletion private function __onJoystickConnect(joystick:Joystick):Void
	{
		onJoystickConnect(joystick);

		joystick.onAxisMove.add(onJoystickAxisMove.bind(joystick));
		joystick.onButtonDown.add(onJoystickButtonDown.bind(joystick));
		joystick.onButtonUp.add(onJoystickButtonUp.bind(joystick));
		joystick.onDisconnect.add(onJoystickDisconnect.bind(joystick));
		joystick.onHatMove.add(onJoystickHatMove.bind(joystick));
	}

	@:noCompletion private function __onModuleExit(code:Int):Void
	{
		if (onExit.canceled)
		{
			return;
		}

		__unregisterLimeModule(this);
		__backend.exit();
		if (Application.current == this)
		{
			Application.current = null;
		}
	}

	@:noCompletion private function __onWindowClose(window:Window):Void
	{
		if (this.window == window)
		{
			onWindowClose();
		}

		__removeWindow(window);
	}

	@:noCompletion private override function __unregisterLimeModule(application:Application):Void
	{
		application.onUpdate.remove(update);
		application.onExit.remove(__onModuleExit);
		application.onExit.remove(onModuleExit);

		Gamepad.onConnect.remove(__onGamepadConnect);
		Joystick.onConnect.remove(__onJoystickConnect);
		Touch.onCancel.remove(onTouchCancel);
		Touch.onStart.remove(onTouchStart);
		Touch.onMove.remove(onTouchMove);
		Touch.onEnd.remove(onTouchEnd);
	}

	// Get & Set Methods
	@:noCompletion private inline function get_preloader():Preloader
	{
		return __preloader;
	}

	@:noCompletion private inline function get_frameOptions():FrameOptions
	{
		return __copyFrameOptions(__frameOptions);
	}

	@:noCompletion private inline function get_frameProfile():FrameProfile
	{
		return __frameProfile;
	}

	@:noCompletion private function get_menu():Menu
	{
		#if (lime_cffi && !macro && mac)
		// macOS has a menu bar of its own from the start, which the menu copies
		if (__menu == null)
		{
			var defaultMenu = lime._internal.backend.native.NativeMenu.getApplicationMenu();
			if (defaultMenu != null) set_menu(defaultMenu);
		}
		#end

		return __menu;
	}

	@:noCompletion private static function get_supportsMenu():Bool
	{
		#if (lime_cffi && !macro)
		return (lime._internal.backend.native.NativeMenu.getSupport() & lime._internal.backend.native.NativeMenu.SUPPORT_APPLICATION) != 0;
		#elseif (js && html5)
		return true;
		#else
		return false;
		#end
	}

	@:noCompletion private inline function get_window():Window
	{
		return __window;
	}

	@:noCompletion private inline function get_windows():Array<Window>
	{
		return __windows;
	}

	@:noCompletion private inline function get_vsyncMode():VSyncMode
	{
		return __vsyncMode;
	}

	@:noCompletion private function set_frameOptions(value:FrameOptions):FrameOptions
	{
		__setFrameConfiguration(null, value, null);
		return __copyFrameOptions(__frameOptions);
	}

	@:noCompletion private function set_frameProfile(value:FrameProfile):FrameProfile
	{
		__setFrameConfiguration(value, null, null);
		return __frameProfile;
	}

	@:noCompletion private function set_menu(value:Menu):Menu
	{
		if (value != __menu)
		{
			if (__menu != null) __menu.__application = null;
			__menu = value;
			if (value != null) value.__application = this;

			__backend.setMenu(value);
		}

		return value;
	}

	@:noCompletion private function set_vsyncMode(value:VSyncMode):VSyncMode
	{
		__setFrameConfiguration(null, null, value);
		return __vsyncMode;
	}

	@:noCompletion private function get_deviceOrientation():Orientation
	{
		return __backend.getDeviceOrientation();
	}

	// Sets those that aren't null. Before the first window this leaves the frame rate, and what else isn't set, to
	// the window's attributes
	@:noCompletion private function __setFrameConfiguration(profile:FrameProfile, options:FrameOptions, vsyncMode:VSyncMode):Void
	{
		if (!__frameConfigured)
		{
			if (profile != null) __frameProfileSet = true;
			if (vsyncMode != null) __vsyncModeSet = true;
			if (options != null)
			{
				if (__frameOptionsSet == null) __frameOptionsSet = {};
				for (field in Reflect.fields(options))
				{
					Reflect.setField(__frameOptionsSet, field, Reflect.field(options, field));
				}
			}
		}

		__applyFrameConfiguration(profile, options, vsyncMode, false);
	}

	@:noCompletion private function __applyFrameConfiguration(profile:FrameProfile, ?options:FrameOptions, ?vsyncMode:VSyncMode, lock:Bool):Void
	{
		__frameProfile = (profile != null) ? profile : __frameProfile;
		__frameOptions = __normalizeFrameOptions(options, __frameOptions);
		__vsyncMode = (vsyncMode != null) ? vsyncMode : __vsyncMode;

		if (lock)
		{
			__frameConfigured = true;
		}

		if (__backend != null)
		{
			__backend.configureFrameTiming(__frameProfile, __frameRate, __copyFrameOptions(__frameOptions));
			__backend.setVSyncMode(__vsyncMode);
		}
	}

	@:noCompletion private function __copyFrameOptions(value:FrameOptions):FrameOptions
	{
		if (value == null)
		{
			return {
				timePrecision: TimePrecision.AUTO,
				busyWait: BusyWaitMode.AUTO,
				uncapMode: UncapMode.OFF,
				backgroundFrameRate: 30,
				idleFrameRate: 0
			};
		}

		return {
			timePrecision: value.timePrecision,
			busyWait: value.busyWait,
			uncapMode: value.uncapMode,
			backgroundFrameRate: Reflect.hasField(value, "backgroundFrameRate") ? value.backgroundFrameRate : 30,
			idleFrameRate: Reflect.hasField(value, "idleFrameRate") ? value.idleFrameRate : 0
		};
	}

	@:noCompletion private function __normalizeFrameOptions(value:FrameOptions, fallback:FrameOptions):FrameOptions
	{
		var base = __copyFrameOptions(fallback);

		if (value == null)
		{
			return base;
		}

		if (Reflect.hasField(value, "timePrecision")) base.timePrecision = value.timePrecision;
		if (Reflect.hasField(value, "busyWait")) base.busyWait = value.busyWait;
		if (Reflect.hasField(value, "uncapMode")) base.uncapMode = value.uncapMode;
		if (Reflect.hasField(value, "backgroundFrameRate")) base.backgroundFrameRate = value.backgroundFrameRate;
		if (Reflect.hasField(value, "idleFrameRate")) base.idleFrameRate = value.idleFrameRate;

		return base;
	}

	@:noCompletion private function __resolveFrameRate(attributes:WindowAttributes):Float
	{
		if (__frameConfigured)
		{
			return __frameRate;
		}

		if (attributes != null && Reflect.hasField(attributes, "frameRate"))
		{
			return __normalizeFrameRate(attributes.frameRate);
		}

		return __frameRate;
	}

	@:noCompletion private function __resolveFrameOptions(attributes:WindowAttributes):FrameOptions
	{
		if (__frameConfigured)
		{
			return __copyFrameOptions(__frameOptions);
		}

		var options = __copyFrameOptions(__frameOptions);

		if (attributes != null)
		{
			if (Reflect.hasField(attributes, "frameOptions") && attributes.frameOptions != null)
			{
				options = __normalizeFrameOptions(attributes.frameOptions, options);
			}
		}

		return __normalizeFrameOptions(__frameOptionsSet, options);
	}

	@:noCompletion private function __resolveFrameProfile(attributes:WindowAttributes):FrameProfile
	{
		if (__frameConfigured || __frameProfileSet)
		{
			return __frameProfile;
		}

		if (attributes != null && Reflect.hasField(attributes, "frameProfile") && attributes.frameProfile != null)
		{
			return attributes.frameProfile;
		}

		return __frameProfile;
	}

	@:noCompletion private function __resolveVSyncMode(attributes:WindowAttributes):VSyncMode
	{
		if (__frameConfigured || __vsyncModeSet)
		{
			return __vsyncMode;
		}

		if (attributes != null && Reflect.hasField(attributes, "context") && attributes.context != null)
		{
			var context = attributes.context;

			if (Reflect.hasField(context, "vsyncMode") && context.vsyncMode != null)
			{
				return context.vsyncMode;
			}

			if (Reflect.hasField(context, "vsync") && context.vsync)
			{
				return VSyncMode.ON;
			}
		}

		return __vsyncMode;
	}

	@:allow(lime.ui.Window)
	@:noCompletion private function __seedFrameConfiguration(attributes:WindowAttributes):Void
	{
		if (__frameConfigured)
		{
			return;
		}

		__frameRate = __resolveFrameRate(attributes);
		__applyFrameConfiguration(__resolveFrameProfile(attributes), __resolveFrameOptions(attributes), __resolveVSyncMode(attributes), true);
	}

	@:noCompletion private function __setFrameRateFromWindow(value:Float):Float
	{
		var frameRate = __normalizeFrameRate(value);

		// Setting the frame rate it has, as applications that set it often do, changes nothing
		if (frameRate == __frameRate && __frameConfigured)
		{
			return __frameRate;
		}

		__frameRate = frameRate;
		__applyFrameConfiguration(__frameProfile, __frameOptions, __vsyncMode, true);
		return __frameRate;
	}

	@:noCompletion private inline function __getFrameRate():Float
	{
		return __frameRate;
	}

	@:noCompletion private inline function __normalizeFrameRate(value:Float):Float
	{
		return (value > 10000) ? 10000 : value;
	}
}

#if air
@:noCompletion private typedef ApplicationBackend = lime._internal.backend.air.AIRApplication;
#elseif flash
@:noCompletion private typedef ApplicationBackend = lime._internal.backend.flash.FlashApplication;
#elseif (js && html5)
@:noCompletion private typedef ApplicationBackend = lime._internal.backend.html5.HTML5Application;
#else
@:noCompletion private typedef ApplicationBackend = lime._internal.backend.native.NativeApplication;
#end
