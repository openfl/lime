package lime._internal.backend.html5;

import haxe.Timer;
import js.html.webgl.RenderingContext;
import js.html.CanvasElement;
import js.html.DivElement;
import js.html.DragEvent;
import js.html.Element;
import js.html.FocusEvent;
import js.html.InputElement;
import js.html.InputEvent;
import js.html.LinkElement;
import js.html.MouseEvent;
import js.html.Node;
import js.html.TextAreaElement;
import js.html.TouchEvent;
import js.html.ClipboardEvent;
import js.Browser;
import lime._internal.graphics.ImageCanvasUtil;
import lime.app.Application;
import lime.app.Future;
import lime.app.Promise;
import lime.graphics.opengl.GL;
import lime.graphics.Image;
import lime.graphics.OpenGLRenderContext;
import lime.graphics.RenderContext;
import lime.graphics.RenderContextType;
import lime.math.Rectangle;
import lime.system.Display;
import lime.system.DisplayMode;
import lime.system.System;
import lime.system.Clipboard;
import lime.system.ClipboardFormat;
import lime.ui.DragData;
import lime.ui.DropAction;
import lime.ui.Gamepad;
import lime.ui.Joystick;
import lime.ui.KeyCode;
import lime.ui.KeyModifier;
import lime.ui.Menu;
import lime.ui.MouseCursor;
import lime.ui.MouseWheelMode;
import lime.ui.TextInputReturnKey;
import lime.ui.TextInputType;
import lime.ui.Touch;
import lime.ui.Window;
import lime.ui.WindowHandle;

@:access(lime._internal.backend.html5.HTML5Application)
@:access(lime._internal.backend.html5.HTML5WebGL2RenderContext)
@:access(lime.app.Application)
@:access(lime.graphics.opengl.GL)
@:access(lime.graphics.OpenGLRenderContext)
@:access(lime.graphics.RenderContext)
@:access(lime.ui.Gamepad)
@:access(lime.ui.Joystick)
@:access(lime.ui.Window)
class HTML5Window
{
	/**
		Whether the page is an Android System WebView's, as in Telegram's in-app browser. A WebView takes the
		system's focus from a tap, and with it shows the keyboard for text input, only where neither the tap's
		touchstart nor its touchend is cancelled, so there a touch is left to the WebView while text input is on
		(#1941).
	**/
	@:noCompletion private static var androidWebView:Bool = isAndroidWebView(untyped #if haxe4 js.Syntax.code #else __js__ #end ("typeof navigator != 'undefined' ? navigator.userAgent : null"));

	private static var dummyCharacter = String.fromCharCode(127);
	private static var textArea:TextAreaElement;
	private static var textInput:InputElement;
	private static var windowID:Int = 0;

	public var canvas:CanvasElement;
	public var div:DivElement;
	#if stats
	public var stats:Dynamic;
	#end

	private var cacheElementHeight:Float;
	private var minimizeOnFocusLoss = true;
	private var cacheElementWidth:Float;
	private var cacheElementScale:Float;
	// The scale the canvas has pixels for
	private var canvasScale:Float;
	// Reports changes of the element's size, where the browser has it, so the size isn't read every frame
	private var elementSizeChanged:Bool;
	// Set to true once the elemnt size observer detected the size change
	private var isObservedSizeValid:Bool;
	// The element width in pixels detected by elementSizeObserver
	private var observedWidth:Int;
	// The element height in pixels detected by elementSizeObserver
	private var observedHeight:Int;
	// Whether the application wants the pointer locked, which a lock the browser grants later is held to
	private var mouseLockWanted:Bool;
	private var mouseLockListening:Bool;
	private var elementSizeObserver:Dynamic;
	private var cacheMouseX:Float;
	private var cacheMouseY:Float;
	// Whether the mouse was last seen at cacheMouseX and cacheMouseY, and hasn't left since
	private var cacheMouseValid:Bool = false;
	private var cursor:MouseCursor;
	private var customCursor:String;
	private var dragDepth:Int = 0;
	private var dragOut:{data:DragData, image:Image, offsetX:Int, offsetY:Int, actions:DropAction, promise:Promise<DropAction>, started:Bool};
	private var dropTarget:Bool = false;
	private var currentTouches = new Map<Int, Touch>();
	private var isFullscreen:Bool;
	private var menus:HTML5Menu;
	private var parent:Window;
	private var primaryTouch:Touch;
	private var renderType:RenderContextType;
	private var requestedFullscreen:Bool;
	private var resizeElement:Bool;
	private var scale = 1.0;
	private var highDPI:Bool;
	#if !lime_disable_window_scale_change
	private var devicePixelRatioMediaQuery:js.html.MediaQueryList;
	#end
	private var setHeight:Int;
	private var setWidth:Int;
	private var textInputEnabled:Bool;
	private var textInputRect:Rectangle;
	private var unusedTouchesPool = new List<Touch>();
	// The browser's VirtualKeyboard API, where it has it, and whether it has reported the keyboard on the
	// screen, after which the visual viewport isn't read for it
	private var virtualKeyboard:Dynamic;
	private var virtualKeyboardReported:Bool = false;
	private var visualViewport:Dynamic;

	private var __focusPending:Bool;

	private var __stopMousePropagation = false;

	public function new(parent:Window)
	{
		this.parent = parent;
		parent.__alwaysOnTop = false;

		cursor = DEFAULT;
		cacheMouseX = 0;
		cacheMouseY = 0;

		var attributes = parent.__attributes;
		if (attributes.context == null) attributes.context = {};

		#if dom
		attributes.context.type = DOM;
		attributes.context.version = "";
		#end

		renderType = attributes.context.type;

		if (Reflect.hasField(attributes, "element"))
		{
			parent.element = attributes.element;
		}

		var element = parent.element;

		highDPI = Reflect.hasField(attributes, "allowHighDPI") && attributes.allowHighDPI && renderType != DOM;

		if (highDPI)
		{
			scale = Browser.window.devicePixelRatio;
		}

		parent.__scale = scale;

		setWidth = Reflect.hasField(attributes, "width") ? attributes.width : 0;
		setHeight = Reflect.hasField(attributes, "height") ? attributes.height : 0;
		parent.__width = setWidth;
		parent.__height = setHeight;

		parent.id = windowID++;

		if ((element is CanvasElement))
		{
			canvas = cast element;
		}
		else
		{
			if (renderType == DOM)
			{
				div = cast Browser.document.createElement("div");
			}
			else
			{
				canvas = cast Browser.document.createElement("canvas");
			}
		}

		if (canvas != null)
		{
			var style = canvas.style;
			style.setProperty("-webkit-transform", "translateZ(0)", null);
			style.setProperty("transform", "translateZ(0)", null);
			// A touch left to an Android WebView, while text input is on, doesn't scroll or zoom the page (#1941)
			if (androidWebView) style.setProperty("touch-action", "none", null);
		}
		else if (div != null)
		{
			var style = div.style;
			style.setProperty("-webkit-transform", "translate3D(0,0,0)", null);
			style.setProperty("transform", "translate3D(0,0,0)", null);
			if (androidWebView) style.setProperty("touch-action", "none", null);
			// style.setProperty ("-webkit-transform-style", "preserve-3d", null);
			// style.setProperty ("transform-style", "preserve-3d", null);
			style.position = "relative";
			style.overflow = "hidden";
			style.setProperty("-webkit-user-select", "none", null);
			style.setProperty("-moz-user-select", "none", null);
			style.setProperty("-ms-user-select", "none", null);
			style.setProperty("-o-user-select", "none", null);
		}

		if (parent.__width == 0 && parent.__height == 0)
		{
			if (element != null)
			{
				parent.__width = element.clientWidth;
				parent.__height = element.clientHeight;
			}
			else
			{
				parent.__width = Browser.window.innerWidth;
				parent.__height = Browser.window.innerHeight;
			}

			cacheElementWidth = parent.__width;
			cacheElementHeight = parent.__height;
			cacheElementScale = scale;

			resizeElement = true;
		}

		// Reading an element's size makes the browser finish layout first, which is every frame in pages
		// whose DOM changes every frame, so the size is read when the browser reports a change. The
		// report comes after layout, so a change made between frames reaches the window a frame later.
		isObservedSizeValid = false;
		if (element != null && untyped Browser.window.ResizeObserver != null)
		{
			// Browsers report the size after the frame's animation callbacks, just before the page is
			// painted, and a new size clears the canvas, so it is taken at the start of the next frame
			var observeF: Int->Int->Void = onResizeObserved;
			var observeF: Int->Int->Void = onResizeObserved;
			var observeErrorF: Void->Void = () -> isObservedSizeValid = false;
			elementSizeObserver = untyped #if haxe4 js.Syntax.code #else __js__ #end 
			("
				new ResizeObserver((entries) => {
					try {
						const width = entries[0].devicePixelContentBoxSize[0].inlineSize;
						const height = entries[0].devicePixelContentBoxSize[0].blockSize;
						observeF(width, height);
					} catch (error) {
						observeErrorF();
					}
				});
			");

			try
			{
				// The border box, as the client size also changes with the padding
				elementSizeObserver.observe(element, {box: "border-box"});
			}
			catch (e:Dynamic)
			{
				elementSizeObserver.observe(element);
			}
		}

		if (canvas != null)
		{
			canvas.width = Math.floor(parent.__width * scale);
			canvas.height = Math.floor(parent.__height * scale);
			canvasScale = scale;

			canvas.style.width = parent.__width + "px";
			canvas.style.height = parent.__height + "px";
		}
		else
		{
			div.style.width = parent.__width + "px";
			div.style.height = parent.__height + "px";
		}

		if ((Reflect.hasField(attributes, "resizable") && attributes.resizable)
			|| (!Reflect.hasField(attributes, "width") && setWidth == 0 && setHeight == 0))
		{
			parent.__resizable = true;
		}

		updateSize();

		#if !lime_disable_window_scale_change
		// Only after the canvas or div exists, since a scale change calls updateSize().
		// Without high DPI the scale stays 1, so there is nothing to watch.
		if (highDPI)
		{
			watchDevicePixelRatio();
		}
		#end

		if (element != null)
		{
			if (canvas != null)
			{
				if (element != cast canvas)
				{
					element.appendChild(canvas);
				}
			}
			else
			{
				element.appendChild(div);
			}

			var events = ["mousedown", "mouseenter", "mouseleave", "mousemove", "mouseup", "wheel"];

			for (event in events)
			{
				element.addEventListener(event, handleMouseEvent, true);
			}

			element.addEventListener("contextmenu", handleContextMenuEvent, true);

			element.addEventListener("dragstart", handleDragEvent, true);
			element.addEventListener("dragend", handleDragEvent, true);
			element.addEventListener("dragenter", handleDragEvent, true);
			element.addEventListener("dragleave", handleDragEvent, true);
			element.addEventListener("dragover", handleDragEvent, true);
			element.addEventListener("drop", handleDragEvent, true);

			element.addEventListener("touchstart", handleTouchEvent, true);
			element.addEventListener("touchmove", handleTouchEvent, true);
			element.addEventListener("touchend", handleTouchEvent, true);
			element.addEventListener("touchcancel", handleTouchEvent, true);

			Browser.window.addEventListener("gamepadconnected", handleGamepadEvent, true);
			Browser.window.addEventListener("gamepaddisconnected", handleGamepadEvent, true);
		}

		// The keyboard on the screen, from the browser's VirtualKeyboard API where it has it, and from the
		// visual viewport, which the keyboard cuts short, where it doesn't or doesn't report through it
		virtualKeyboard = (Browser.navigator : Dynamic).virtualKeyboard;
		if (virtualKeyboard != null)
		{
			virtualKeyboard.addEventListener("geometrychange", handleVirtualKeyboardEvent);
		}

		visualViewport = (Browser.window : Dynamic).visualViewport;
		if (visualViewport != null)
		{
			visualViewport.addEventListener("resize", handleVisualViewportEvent);
			visualViewport.addEventListener("scroll", handleVisualViewportEvent);
		}

		createContext();

		if (parent.context.type == WEBGL)
		{
			canvas.addEventListener("webglcontextlost", handleContextEvent, false);
			canvas.addEventListener("webglcontextrestored", handleContextEvent, false);
		}

		if (parent.application != null && parent.application.__menu != null)
		{
			setMenu(null);
		}
	}

	/**
		Fired when the `elementSizeObserver` detects the element size change.
		Sets `elementSizeChanged` and `isObservedSizeValid` to `true` 
		and requests frame from the parent application.
		@param `width` reported element width in pixels
		@param `height` reported element height in pixels
	**/
	function onResizeObserved(width: Int, height: Int): Void {
		observedWidth = width;
		observedHeight = height;
		elementSizeChanged = true;
		isObservedSizeValid = true;
		#if lime_disable_window_scale_change
		updateScale();
		#end
		if (parent.application != null) parent.application.requestFrame();
	}

	public function alert(message:String, title:String):Void
	{
		if (message != null)
		{
			Browser.alert(message);
		}
	}

	public function close():Void
	{
		if (menus != null)
		{
			menus.close();
			menus = null;
		}

		if (elementSizeObserver != null)
		{
			isObservedSizeValid = false;
			elementSizeObserver.disconnect();
			elementSizeObserver = null;
		}

		#if !lime_disable_window_scale_change
		// A closed window has nothing to scale, and hears no more of the display
		unwatchDevicePixelRatio();
		#end

		if (virtualKeyboard != null)
		{
			virtualKeyboard.removeEventListener("geometrychange", handleVirtualKeyboardEvent);
			virtualKeyboard = null;
		}

		if (visualViewport != null)
		{
			visualViewport.removeEventListener("resize", handleVisualViewportEvent);
			visualViewport.removeEventListener("scroll", handleVisualViewportEvent);
			visualViewport = null;
		}

		var element = parent.element;

		// The element stays in the page, and a lock on it would keep the pointer hidden over it
		mouseLockWanted = false;
		if (mouseLockListening)
		{
			Browser.document.removeEventListener("pointerlockchange", handlePointerLockChange, false);
			mouseLockListening = false;
		}
		if (element != null && (untyped Browser.document.pointerLockElement) == element && (untyped Browser.document.exitPointerLock) != null)
		{
			(Browser.document : Dynamic).exitPointerLock();
		}

		if (element != null)
		{
			if (canvas != null)
			{
				if (element != cast canvas)
				{
					element.removeChild(canvas);
				}
				canvas = null;
			}
			else if (div != null)
			{
				element.removeChild(div);
				div = null;
			}

			var events = ["mousedown", "mouseenter", "mouseleave", "mousemove", "mouseup", "wheel"];

			for (event in events)
			{
				element.removeEventListener(event, handleMouseEvent, true);
			}

			element.removeEventListener("contextmenu", handleContextMenuEvent, true);

			element.removeEventListener("dragstart", handleDragEvent, true);
			element.removeEventListener("dragend", handleDragEvent, true);
			element.removeEventListener("dragenter", handleDragEvent, true);
			element.removeEventListener("dragleave", handleDragEvent, true);
			element.removeEventListener("dragover", handleDragEvent, true);
			element.removeEventListener("drop", handleDragEvent, true);

			element.removeEventListener("touchstart", handleTouchEvent, true);
			element.removeEventListener("touchmove", handleTouchEvent, true);
			element.removeEventListener("touchend", handleTouchEvent, true);
			element.removeEventListener("touchcancel", handleTouchEvent, true);

			Browser.window.removeEventListener("gamepadconnected", handleGamepadEvent, true);
			Browser.window.removeEventListener("gamepaddisconnected", handleGamepadEvent, true);
		}

		parent.application.__removeWindow(parent);
	}

	private function createContext():Void
	{
		var context = new RenderContext();
		var contextAttributes = parent.__attributes.context;

		context.window = parent;
		context.attributes = contextAttributes;

		if (div != null)
		{
			context.dom = cast div;
			context.type = DOM;
			context.version = "";
		}
		else if (canvas != null)
		{
			var webgl:#if !doc_gen HTML5WebGL2RenderContext #else Dynamic #end = null;

			var forceCanvas = #if (canvas || munit) true #else (renderType == CANVAS) #end;
			var forceWebGL = #if webgl true #else (renderType == OPENGL || renderType == OPENGLES || renderType == WEBGL) #end;
			var allowWebGL2 = #if webgl1 false #else (!Reflect.hasField(contextAttributes, "version")
				|| contextAttributes.version != "1") #end;
			var isWebGL2 = false;

			if (forceWebGL || (!forceCanvas && (!Reflect.hasField(contextAttributes, "hardware") || contextAttributes.hardware)))
			{
				var transparentBackground = (Reflect.hasField(contextAttributes, "background") && contextAttributes.background == null)
					|| parent.transparent;
				var colorDepth = Reflect.hasField(contextAttributes, "colorDepth") ? contextAttributes.colorDepth : 16;

				var options =
					{
						alpha: (transparentBackground || colorDepth > 16) ? true : false,
						antialias: Reflect.hasField(contextAttributes, "antialiasing") ? contextAttributes.antialiasing > 0 : false,
						depth: Reflect.hasField(contextAttributes, "depth") ? contextAttributes.depth : true,
						premultipliedAlpha: true,
						stencil: Reflect.hasField(contextAttributes, "stencil") ? contextAttributes.stencil : false,
						preserveDrawingBuffer: Reflect.hasField(contextAttributes, "preserveDrawingBuffer") ? contextAttributes.preserveDrawingBuffer : false,
						failIfMajorPerformanceCaveat: false
					};

				var glContextType = ["webgl", "experimental-webgl"];

				if (allowWebGL2)
				{
					glContextType.unshift("webgl2");
				}

				for (name in glContextType)
				{
					webgl = cast canvas.getContext(name, options);
					if (webgl != null && name == "webgl2") isWebGL2 = true;
					if (webgl != null) break;
				}
			}

			if (webgl == null)
			{
				context.canvas2D = cast canvas.getContext("2d");
				context.type = CANVAS;
				context.version = "";
				context.attributes.hardware = false;
			}
			else
			{
				#if webgl_debug
				webgl = untyped WebGLDebugUtils.makeDebugContext(webgl);
				#end

				#if (js && html5)
				context.webgl = webgl;
				if (isWebGL2) context.webgl2 = webgl;

				if (GL.context == null)
				{
					GL.context = cast webgl;
					GL.type = WEBGL;
					GL.version = isWebGL2 ? 2 : 1;
				}
				#end

				context.type = WEBGL;
				context.version = isWebGL2 ? "2" : "1";
				context.attributes.hardware = true;
			}
		}

		parent.context = context;
	}

	public function orderRelative(other:Window, above:Bool):Bool
	{
		return false;
	}

	public function orderToBack():Bool
	{
		return false;
	}

	public function startMoveResize(edges:Int):Bool
	{
		return false;
	}

	public function focus():Void {}

	private function focusTextInput():Void
	{
		// Avoid changing focus multiple times per frame.
		if (__focusPending) return;
		__focusPending = true;

		Timer.delay(function()
		{
			__focusPending = false;
			if (textInputEnabled) textInput.focus();
		}, 20);
	}

	public function getCursor():MouseCursor
	{
		return cursor;
	}

	public function getDisplay():Display
	{
		return System.getDisplay(0);
	}

	public function getDisplayMode():DisplayMode
	{
		return System.getDisplay(0).currentMode;
	}

	public function getFrameRate():Float
	{
		return (parent.application != null) ? parent.application.__getFrameRate() : 0;
	}

	public function flash(mode:Int):Bool
	{
		return false;
	}

	public function getDropTarget():Bool
	{
		return dropTarget;
	}

	public function getKeyboardGrab():Bool
	{
		return false;
	}

	public function getMinimizeOnFocusLoss():Bool
	{
		return minimizeOnFocusLoss;
	}

	public function getMouseLock():Bool
	{
		return parent.element != null && (untyped Browser.document.pointerLockElement) == parent.element;
	}

	public function getMouseRect():Rectangle
	{
		return null;
	}

	public function getNativeHandle():WindowHandle
	{
		return null;
	}

	public function getOpacity():Float
	{
		return 1.0;
	}

	public function getTextInputEnabled():Bool
	{
		return textInputEnabled;
	}

	private function handleContextEvent(event:js.html.Event):Void
	{
		switch (event.type)
		{
			case "webglcontextlost":
				if (event.cancelable) event.preventDefault();

				// #if !display
				if (GL.context != null)
				{
					// GL.context.__contextLost = true;
				}
				// #end

				parent.context = null;

				parent.onRenderContextLost.dispatch();

			case "webglcontextrestored":
				createContext();

				parent.onRenderContextRestored.dispatch(parent.context);

			default:
		}
	}

	private function handleContextMenuEvent(event:MouseEvent):Void
	{
		if (menus != null && (menus.isOpen || menus.isMenuBarTarget(cast event.target)) && event.cancelable)
		{
			event.preventDefault();
		}
		else if ((parent.onMouseUp.canceled || parent.onMouseDown.canceled) && event.cancelable)
		{
			event.preventDefault();
		}
	}

	private function handleCutOrCopyEvent(event:ClipboardEvent):Void
	{
		var text = Clipboard.text;
		if (text == null)
		{
			text = "";
		}
		event.clipboardData.setData("text/plain", text);
		if (event.cancelable) event.preventDefault();
	}

	private function handleDragEvent(event:DragEvent):Bool
	{
		switch (event.type)
		{
			case "dragstart":
				if (dragOut != null && !dragOut.started && event.dataTransfer != null)
				{
					startDragOut(event);
					return true;
				}

				if (cast(event.target, Element).nodeName.toLowerCase() == "img" && event.cancelable)
				{
					event.preventDefault();
					return false;
				}

			case "dragend":
				if (dragOut != null && dragOut.started)
				{
					var action = getDropAction(event.dataTransfer != null ? event.dataTransfer.dropEffect : "none");
					finishDragOut(action);

					// The browser takes the button's release for the drag
					var position = getWindowPosition(event.clientX, event.clientY);
					Browser.window.removeEventListener("mouseup", handleMouseEvent);
					Browser.window.removeEventListener("mousemove", handleMouseEvent);
					parent.onMouseUp.dispatch(position[0], position[1], 0);
				}

			case "dragenter" if (dropTarget):
				dragDepth++;

				// Entering the element's children is entering it again
				if (dragDepth == 1)
				{
					parent.dropAction = NONE;

					var position = getWindowPosition(event.clientX, event.clientY);
					var data = @:privateAccess DragData.__fromTransfer(event.dataTransfer, getAllowedActions(event.dataTransfer));
					parent.onDragEnter.dispatch(data, position[0], position[1]);
					@:privateAccess data.__active = false;
				}

				return acceptDrag(event);

			case "dragleave" if (dropTarget):
				dragDepth--;

				if (dragDepth <= 0)
				{
					dragDepth = 0;
					parent.onDragLeave.dispatch();
				}

			case "dragover" if (dropTarget):
				var position = getWindowPosition(event.clientX, event.clientY);
				parent.onDragOver.dispatch(position[0], position[1]);
				return acceptDrag(event);

			case "drop" if (dropTarget):
				dragDepth = 0;
				if (event.dataTransfer == null) return true;

				var allowedActions = getAllowedActions(event.dataTransfer);
				var position = getWindowPosition(event.clientX, event.clientY);

				// A drag the window refused is dropped nowhere: not into the application, and not
				// into the browser, which would open a dropped file in place of the page (#2563)
				event.preventDefault();

				if ((parent.dropAction : Int) & (allowedActions : Int) == 0)
				{
					parent.onDragLeave.dispatch();
					return false;
				}

				var data = @:privateAccess DragData.__fromTransfer(event.dataTransfer, allowedActions);
				parent.onDrop.dispatch(data, position[0], position[1]);
				@:privateAccess data.__active = false;

				if ((parent.dropAction : Int) & (allowedActions : Int) != 0)
				{
					dispatchDrop(event);
				}

				return false;

			case "dragover":
				event.preventDefault();
				return false;

			case "drop":
				if (event.dataTransfer == null) return true;

				// TODO: Create a formal API that supports HTML5 file objects
				var hasFiles = event.dataTransfer.files.length > 0;
				var text = hasFiles ? "" : event.dataTransfer.getData("text/plain");

				if (hasFiles || (text != null && text != ""))
				{
					parent.onDropStart.dispatch();
					if (hasFiles) parent.onDropFile.dispatch(cast event.dataTransfer.files);
					else parent.onDropText.dispatch(text);
					parent.onDropEnd.dispatch();
					event.preventDefault();
					return false;
				}
		}

		return true;
	}

	// Lets the drop go ahead, with the window's action, when one of the source's
	private function acceptDrag(event:DragEvent):Bool
	{
		var action:Int = (parent.dropAction : Int) & (getAllowedActions(event.dataTransfer) : Int);

		if (event.dataTransfer != null)
		{
			event.dataTransfer.dropEffect = action & DropAction.COPY != 0 ? "copy" : action & DropAction.MOVE != 0 ? "move" : action & DropAction.LINK != 0 ? "link" : "none";
		}

		// Refused, the drag is still the window's, with the "none" effect, for which the browser gives
		// no drop: left to it, the browser would open a dropped file in place of the page (#2563)
		event.preventDefault();
		return false;
	}

	private function dispatchDrop(event:DragEvent):Void
	{
		var hasFiles = event.dataTransfer.files.length > 0;
		var text = hasFiles ? "" : event.dataTransfer.getData("text/plain");

		if (hasFiles || (text != null && text != ""))
		{
			parent.onDropStart.dispatch();
			if (hasFiles) parent.onDropFile.dispatch(cast event.dataTransfer.files);
			else parent.onDropText.dispatch(text);
			parent.onDropEnd.dispatch();
		}
	}

	private function finishDragOut(action:DropAction):Void
	{
		if (dragOut == null) return;

		var promise = dragOut.promise;
		dragOut = null;
		if (parent.element != null) parent.element.draggable = false;
		promise.complete(action);
	}

	private static function getAllowedActions(transfer:js.html.DataTransfer):DropAction
	{
		if (transfer == null) return COPY | MOVE | LINK;

		return switch (transfer.effectAllowed)
		{
			case "none": NONE;
			case "copy": COPY;
			case "move": MOVE;
			case "link": LINK;
			case "copyMove": COPY | MOVE;
			case "copyLink": COPY | LINK;
			case "linkMove": MOVE | LINK;
			default: COPY | MOVE | LINK;
		}
	}

	private static function getDropAction(effect:String):DropAction
	{
		return switch (effect)
		{
			case "copy": COPY;
			case "move": MOVE;
			case "link": LINK;
			default: NONE;
		}
	}

	public static function supportsScreenKeyboard():Bool
	{
		// Phones and tablets, whose pointer is a finger, type on a keyboard on the screen
		return (Browser.window : Dynamic).matchMedia != null && Browser.window.matchMedia("(pointer: coarse)").matches;
	}

	// The keyboard on the screen, in the page's client coordinates
	private function setScreenKeyboard(x:Float, y:Float, width:Float, height:Float):Void
	{
		var topLeft = getWindowPosition(x, y);
		var bottomRight = getWindowPosition(x + width, y + height);
		parent.__setScreenKeyboard(true, topLeft[0], topLeft[1], bottomRight[0] - topLeft[0], bottomRight[1] - topLeft[1]);
	}

	private function getWindowPosition(clientX:Float, clientY:Float):Array<Float>
	{
		if (parent.element == null) return [clientX, clientY];

		var target:Element = canvas != null ? canvas : (div != null ? div : parent.element);
		var rect = target.getBoundingClientRect();

		if (div != null && canvas == null)
		{
			return [clientX - rect.left, clientY - rect.top];
		}

		return [
			(clientX - rect.left) * (parent.__width / rect.width),
			(clientY - rect.top) * (parent.__height / rect.height)
		];
	}

	// The drag doDragDrop asked for, now that the browser starts it
	private function startDragOut(event:DragEvent):Void
	{
		dragOut.started = true;

		var transfer = event.dataTransfer;
		var data = dragOut.data;
		var actions:Int = dragOut.actions;

		transfer.effectAllowed = switch (actions & 7)
		{
			case 1: "copy";
			case 2: "move";
			case 4: "link";
			case 3: "copyMove";
			case 5: "copyLink";
			case 6: "linkMove";
			case 7: "all";
			default: "none";
		}

		// Pages can only give text to other applications
		var text:Dynamic = data.getData(ClipboardFormat.TEXT);
		var html:Dynamic = data.getData(ClipboardFormat.HTML);
		var url:Dynamic = data.getData(ClipboardFormat.URL);

		if (url != null)
		{
			transfer.setData("text/uri-list", Std.string(url));
			if (text == null) text = url;
		}
		if (html != null) transfer.setData("text/html", Std.string(html));
		if (text != null) transfer.setData("text/plain", Std.string(text));

		if (dragOut.image != null)
		{
			var image = dragOut.image;
			ImageCanvasUtil.convertToCanvas(image);
			var dragCanvas:CanvasElement = cast image.buffer.src;

			// The image must be in the document while the drag starts
			var style = dragCanvas.style;
			var position = style.position, left = style.left, top = style.top;
			style.position = "absolute";
			style.left = "-10000px";
			style.top = "0px";
			Browser.document.body.appendChild(dragCanvas);
			transfer.setDragImage(dragCanvas, dragOut.offsetX, dragOut.offsetY);

			Timer.delay(function()
			{
				if (dragCanvas.parentNode == Browser.document.body) Browser.document.body.removeChild(dragCanvas);
				style.position = position;
				style.left = left;
				style.top = top;
			}, 0);
		}
	}

	private function handleFocusEvent(event:FocusEvent):Void
	{
		if (textInputEnabled)
		{
			if (event.relatedTarget == null || isDescendent(cast event.relatedTarget))
			{
				focusTextInput();
			}
		}
	}

	private function handleFullscreenEvent(event:Dynamic):Void
	{
		var fullscreenElement = untyped (document.fullscreenElement || document.mozFullScreenElement || document.webkitFullscreenElement
			|| document.msFullscreenElement);

		if (fullscreenElement != null)
		{
			isFullscreen = true;
			parent.__fullscreen = true;

			if (requestedFullscreen)
			{
				requestedFullscreen = false;
				parent.onFullscreen.dispatch();
			}
		}
		else
		{
			isFullscreen = false;
			parent.__fullscreen = false;

			// TODO: Handle a different way?
			parent.onRestore.dispatch();
			// parent.onResize.dispatch (parent.__width, parent.__height);

			var changeEvents = [
				"fullscreenchange",
				"mozfullscreenchange",
				"webkitfullscreenchange",
				"MSFullscreenChange"
			];
			var errorEvents = [
				"fullscreenerror",
				"mozfullscreenerror",
				"webkitfullscreenerror",
				"MSFullscreenError"
			];

			for (i in 0...changeEvents.length)
			{
				Browser.document.removeEventListener(changeEvents[i], handleFullscreenEvent, false);
				Browser.document.removeEventListener(errorEvents[i], handleFullscreenEvent, false);
			}
		}
	}

	private function handleGamepadEvent(event:Dynamic):Void
	{
		switch (event.type)
		{
			case "gamepadconnected":
				Joystick.__connect(event.gamepad.index);

				if (event.gamepad.mapping == "standard")
				{
					Gamepad.__connect(event.gamepad.index);
				}

			case "gamepaddisconnected":
				Joystick.__disconnect(event.gamepad.index);
				Gamepad.__disconnect(event.gamepad.index);

			default:
		}
	}

	private function handleInputEvent(event:InputEvent):Void
	{
		if (imeCompositionActive)
		{
			return;
		}

		// In order to ensure that the browser will fire clipboard events, we always need to have something selected.
		// Therefore, `value` cannot be "".
		if (textInput.value != dummyCharacter)
		{
			var value = StringTools.replace(textInput.value, dummyCharacter, "");

			if (value.length > 0)
			{
				parent.onTextInput.dispatch(value);
			}

			textInput.value = dummyCharacter;
		}
	}

	public function handleMenuKeyEquivalent(keyCode:KeyCode, modifier:KeyModifier):Bool
	{
		return menus != null && menus.handleKeyEquivalent(keyCode, modifier);
	}

	private function handleMouseEvent(event:MouseEvent):Void
	{
		// The browser follows a touch left to an Android WebView with mouse events of its own, which say they come from
		// touch, and which the touch has already given the application (#1941)
		if (androidWebView)
		{
			var capabilities:Dynamic = untyped event.sourceCapabilities;
			if (capabilities != null && capabilities.firesTouchEvents == true) return;
		}

		// The menu bar is in the element, but not part of the window's content, other than
		// for a drag that started in the content
		if (menus != null && event.currentTarget == parent.element && menus.isMenuBarTarget(cast event.target)
			&& ((event.type != "mousemove" && event.type != "mouseup") || event.buttons == 0))
		{
			return;
		}

		var x = 0.0;
		var y = 0.0;

		if (event.type != "wheel")
		{
			if (parent.element != null)
			{
				if (canvas != null)
				{
					var rect = canvas.getBoundingClientRect();
					x = (event.clientX - rect.left) * (parent.__width / rect.width);
					y = (event.clientY - rect.top) * (parent.__height / rect.height);
				}
				else if (div != null)
				{
					var rect = div.getBoundingClientRect();
					// x = (event.clientX - rect.left) * (window.__backend.div.style.width / rect.width);
					x = (event.clientX - rect.left);
					// y = (event.clientY - rect.top) * (window.__backend.div.style.height / rect.height);
					y = (event.clientY - rect.top);
				}
				else
				{
					var rect = parent.element.getBoundingClientRect();
					x = (event.clientX - rect.left) * (parent.__width / rect.width);
					y = (event.clientY - rect.top) * (parent.__height / rect.height);
				}
			}
			else
			{
				x = event.clientX;
				y = event.clientY;
			}

			switch (event.type)
			{
				case "mousedown":
					if (event.currentTarget == parent.element)
					{
						// while the mouse button is down, and the mouse has
						// moved outside the bounds of the parent element, we
						// want both onMouseMove and onMouseUp to continue to be
						// dispatched. otherwise, dragging objects around with
						// the mouse will appear broken.
						// however, if the mouse button isn't down, and the
						// mouse is outside the bounds of the parent element,
						// then onMouseMove and onMouseUp don't need to be
						// dispatched.
						// Flash embedded in HTML worked similarly.
						Browser.window.addEventListener("mouseup", handleMouseEvent);
						Browser.window.addEventListener("mousemove", handleMouseEvent);
					}
					// just to be safe, clear the flag on every mouse down
					__stopMousePropagation = false;

					parent.clickCount = event.detail;
					parent.onMouseDown.dispatch(x, y, event.button);
					parent.clickCount = 0;

					if (parent.onMouseDown.canceled && event.cancelable)
					{
						event.preventDefault();
					}

				case "mouseenter":
					if (event.target == parent.element)
					{
						parent.onEnter.dispatch();

						if (parent.onEnter.canceled && event.cancelable)
						{
							event.preventDefault();
						}
					}

				case "mouseleave":
					if (event.target == parent.element)
					{
						parent.onLeave.dispatch();

						if (parent.onLeave.canceled && event.cancelable)
						{
							event.preventDefault();
						}
					}

				case "mouseup":
					// see comment below for mousemove for an explanation of
					// what the __stopMousePropagation flag is used for.
					if (__stopMousePropagation && event.currentTarget != parent.element)
					{
						__stopMousePropagation = false;
						return;
					}

					Browser.window.removeEventListener("mouseup", handleMouseEvent);
					Browser.window.removeEventListener("mousemove", handleMouseEvent);

					// A drag asked for that the browser did not start
					if (dragOut != null && !dragOut.started) finishDragOut(NONE);

					__stopMousePropagation = event.currentTarget == parent.element;

					parent.clickCount = event.detail;
					parent.onMouseUp.dispatch(x, y, event.button);
					parent.clickCount = 0;

					if (parent.onMouseUp.canceled && event.cancelable)
					{
						event.preventDefault();
					}

				case "mousemove":
					// this same listener is added to the parent element and to
					// the browser window for both the mousemove and the mouseup
					// event types, if mousedown happens first. this allows both
					// onMouseMove and onMouseUp to be dispatched if the mouse
					// moves outside the bounds of the parent element.

					// since browser mouse events bubble, this listener will be
					// called for the parent element first, as long as the mouse
					// is still over the parent element. in that case, when the
					// listener is called for the browser window, it should
					// return early so that onMouseMove or onMouseUp isn't
					// dispatched twice. this is done by checking the
					// __stopMousePropagation flag when the current target isn't
					// the parent element.

					// however, if the mouse isn't over the parent element, the
					// listener will be called only for the browser window, and
					// not the parent element. in that case, it can proceed to
					// dispatch either onMouseMove or onMouseUp, since this
					// listener was called only once.

					// again, this applies only if the mouse button is down. if
					// the mouse button isn't down, then the listener won't be
					// added to the browser window, and event won't be
					// dispatched outside the bounds of the parent element.

					if (__stopMousePropagation && event.currentTarget != parent.element)
					{
						// why not call event.stopPropagation() here? well,
						// other JS code in the page may still be interested in
						// the event. listening for the same events on both the
						// parent element and on the browser window is just an
						// implementation detail and shouldn't affect other
						// listeners.
						__stopMousePropagation = false;
						return;
					}
					__stopMousePropagation = event.currentTarget == parent.element;

					// While the pointer is locked, the event's position stays where the lock
					// began, and only its movement says how far the mouse moved, in CSS pixels
					var locked = getMouseLock();

					// The first move since the mouse came in says where it is, and is no distance from
					// where it left, as on native targets
					var entered = !cacheMouseValid;
					if (entered)
					{
						cacheMouseX = x;
						cacheMouseY = y;
					}

					var movementX = x - cacheMouseX;
					var movementY = y - cacheMouseY;

					if (locked)
					{
						// From CSS pixels to the window's own units on each axis, as for its position
						var scaleX = 1.0;
						var scaleY = 1.0;
						var target:Element = canvas != null ? canvas : (div != null ? null : parent.element);

						if (target != null)
						{
							var rect = target.getBoundingClientRect();
							if (rect.width > 0) scaleX = parent.__width / rect.width;
							if (rect.height > 0) scaleY = parent.__height / rect.height;
						}

						movementX = (untyped event.movementX : Float) * scaleX;
						movementY = (untyped event.movementY : Float) * scaleY;
					}

					if (locked ? (movementX != 0 || movementY != 0) : (entered || x != cacheMouseX || y != cacheMouseY))
					{
						parent.onMouseMove.dispatch(x, y);
						parent.onMouseMoveRelative.dispatch(movementX, movementY);

						if ((parent.onMouseMove.canceled || parent.onMouseMoveRelative.canceled) && event.cancelable)
						{
							event.preventDefault();
						}
					}

				default:
			}

			switch (event.type)
			{
				// The browser sends both of these just before the mousemove that caused them, at the same
				// position, so keeping it would leave that move with nothing to report
				case "mouseenter":

				case "mouseleave":
					// With a button held, the mouse is followed outside the element too
					if (event.target == parent.element && event.buttons == 0) cacheMouseValid = false;

				default:
					cacheMouseX = x;
					cacheMouseY = y;
					// Once the button is let go outside the element, the mouse isn't followed from there
					cacheMouseValid = event.type != "mouseup" || event.currentTarget == parent.element;
			}
		}
		else
		{
			var deltaMode:MouseWheelMode = switch (untyped event.deltaMode)
			{
				case 0: PIXELS;
				case 1: LINES;
				case 2: PAGES;
				default: UNKNOWN;
			}

			parent.onMouseWheel.dispatch(untyped event.deltaX, -untyped event.deltaY, deltaMode);

			if (parent.onMouseWheel.canceled && event.cancelable)
			{
				event.preventDefault();
			}
		}
	}

	private function handlePasteEvent(event:ClipboardEvent):Void
	{
		if (untyped event.clipboardData.types.indexOf("text/plain") > -1)
		{
			var text = event.clipboardData.getData("text/plain");
			Clipboard.text = text;

			if (textInputEnabled)
			{
				parent.onTextInput.dispatch(text);
			}

			if (event.cancelable) event.preventDefault();
		}
	}

	private function handleVirtualKeyboardEvent(event:js.html.Event):Void
	{
		if (virtualKeyboard == null) return;

		var rect:Dynamic = virtualKeyboard.boundingRect;

		if (rect != null && rect.width > 0 && rect.height > 0)
		{
			virtualKeyboardReported = true;
			setScreenKeyboard(rect.x, rect.y, rect.width, rect.height);
		}
		else
		{
			parent.__setScreenKeyboard(false, 0, 0, 0, 0);
		}
	}

	private function handleVisualViewportEvent(event:js.html.Event):Void
	{
		// A keyboard that overlays the page leaves the visual viewport as it is
		if (visualViewport == null || virtualKeyboardReported || (virtualKeyboard != null && virtualKeyboard.overlaysContent == true)) return;

		var bottom:Float = visualViewport.offsetTop + visualViewport.height;
		var covered = Browser.window.innerHeight - bottom;

		// A pinch that zooms in cuts it short too, so it is the keyboard only while text input is on and the
		// page is at its own scale
		if (textInputEnabled && covered >= 1 && Math.abs(visualViewport.scale - 1) < 0.01)
		{
			setScreenKeyboard(0, bottom, Browser.window.innerWidth, covered);
		}
		else
		{
			parent.__setScreenKeyboard(false, 0, 0, 0, 0);
		}
	}

	private function handleResizeEvent(event:js.html.Event):Void
	{
		primaryTouch = null;
		#if lime_disable_window_scale_change
		updateScale();
		#end
		updateSize();
	}

	private function handleTouchEvent(event:TouchEvent):Void
	{
		// Left to the browser, so that taps on the menu bar become clicks
		if (menus != null && menus.isMenuBarTarget(cast event.target)) return;

		// Cancelled, so the page doesn't scroll or zoom and the browser sends no mouse events of its own for the touch.
		// An Android WebView decides once the touch has been dispatched, below
		if (event.cancelable && !androidWebView) event.preventDefault();

		if (!androidWebView)
		{
			dispatchTouchEvent(event);
			return;
		}

		// An Android WebView is left the touch that turned text input on, and those while it is on, so the WebView takes
		// the system's focus and shows the keyboard (#1941). Any other is cancelled, even where a listener throws
		try
		{
			dispatchTouchEvent(event);
		}
		catch (e:Dynamic)
		{
			if (event.cancelable && !textInputEnabled) event.preventDefault();
			throw e;
		}

		if (event.cancelable && !textInputEnabled) event.preventDefault();
	}

	private function dispatchTouchEvent(event:TouchEvent):Void
	{
		var rect = null;

		if (parent.element != null)
		{
			if (canvas != null)
			{
				rect = canvas.getBoundingClientRect();
			}
			else if (div != null)
			{
				rect = div.getBoundingClientRect();
			}
			else
			{
				rect = parent.element.getBoundingClientRect();
			}
		}

		// The window's own size, which a mouse event's position is in, where the element's rect is what a transform on
		// it shows, so a window that fills a scaled element gave the first touch's mouse event in the page's pixels (#1437)
		var windowWidth:Float = parent.__width;
		var windowHeight:Float = parent.__height;

		// A DOM window's mouse events are in the page's pixels, as its element shows them, and its touches with them
		if (canvas == null && div != null && rect != null)
		{
			windowWidth = rect.width;
			windowHeight = rect.height;
		}

		if (windowWidth == 0 || windowHeight == 0)
		{
			if (rect != null)
			{
				windowWidth = rect.width;
				windowHeight = rect.height;
			}
			else
			{
				windowWidth = 1;
				windowHeight = 1;
			}
		}

		var touch:Touch;
		var x:Float;
		var y:Float;
		var cacheX:Float;
		var cacheY:Float;

		for (data in event.changedTouches)
		{
			x = 0.0;
			y = 0.0;

			if (rect != null)
			{
				x = (data.clientX - rect.left) * (windowWidth / rect.width);
				y = (data.clientY - rect.top) * (windowHeight / rect.height);
			}
			else
			{
				x = data.clientX;
				y = data.clientY;
			}

			if (event.type == "touchstart")
			{
				touch = unusedTouchesPool.pop();

				if (touch == null)
				{
					touch = new Touch(x / windowWidth, y / windowHeight, data.identifier, 0, 0, data.force, parent.id);
				}
				else
				{
					touch.x = x / windowWidth;
					touch.y = y / windowHeight;
					touch.id = data.identifier;
					touch.dx = 0;
					touch.dy = 0;
					touch.pressure = data.force;
					touch.device = parent.id;
				}

				currentTouches.set(data.identifier, touch);

				Touch.onStart.dispatch(touch);

				if (primaryTouch == null)
				{
					primaryTouch = touch;
				}

				if (touch == primaryTouch)
				{
					parent.onMouseDown.dispatch(x, y, 0);
				}
			}
			else
			{
				touch = currentTouches.get(data.identifier);

				if (touch != null)
				{
					cacheX = touch.x;
					cacheY = touch.y;

					touch.x = x / windowWidth;
					touch.y = y / windowHeight;
					touch.dx = touch.x - cacheX;
					touch.dy = touch.y - cacheY;
					touch.pressure = data.force;

					switch (event.type)
					{
						case "touchmove":
							Touch.onMove.dispatch(touch);

							if (touch == primaryTouch)
							{
								parent.onMouseMove.dispatch(x, y);
							}

						case "touchend":
							Touch.onEnd.dispatch(touch);

							currentTouches.remove(data.identifier);
							unusedTouchesPool.add(touch);

							if (touch == primaryTouch)
							{
								parent.onMouseUp.dispatch(x, y, 0);
								primaryTouch = null;
							}

						case "touchcancel":
							Touch.onCancel.dispatch(touch);

							currentTouches.remove(data.identifier);
							unusedTouchesPool.add(touch);

							if (touch == primaryTouch)
							{
								// parent.onMouseUp.dispatch (x, y, 0);
								primaryTouch = null;
							}

						default:
					}
				}
			}
		}
	}

	/**
		Whether a user agent is an Android System WebView's, as in an application's in-app browser, by the "; wv)"
		token the WebView adds. Chrome, Samsung Internet and Firefox on Android are browsers, not WebViews (#1941).
	**/
	public static function isAndroidWebView(userAgent:String):Bool
	{
		return userAgent != null && userAgent.indexOf("; wv)") > -1;
	}

	private function isDescendent(node:Node):Bool
	{
		if (node == parent.element) return true;

		while (node != null)
		{
			if (node.parentNode == parent.element)
			{
				return true;
			}

			node = node.parentNode;
		}

		return false;
	}

	public function move(x:Int, y:Int):Void {}

	public function popupMenu(menu:Menu, x:Null<Float>, y:Null<Float>):Void
	{
		if (menu == null) return;

		if (x == null || y == null)
		{
			x = cacheMouseX;
			y = cacheMouseY;
		}

		// From window coordinates to the page, as handleMouseEvent does the other way
		var left = 0.0;
		var top = 0.0;
		var scaleX = 1.0;
		var scaleY = 1.0;

		if (canvas != null)
		{
			var rect = canvas.getBoundingClientRect();
			left = rect.left;
			top = rect.top;
			if (parent.__width > 0) scaleX = rect.width / parent.__width;
			if (parent.__height > 0) scaleY = rect.height / parent.__height;
		}
		else if (div != null)
		{
			var rect = div.getBoundingClientRect();
			left = rect.left;
			top = rect.top;
		}

		if (menus == null) menus = new HTML5Menu(parent);
		menus.popup(menu, left + x * scaleX, top + y * scaleY);
	}

	public function readPixels(rect:Rectangle):Image
	{
		// TODO: Handle DIV, improve 3D canvas support

		if (canvas != null)
		{
			var stageRect = new Rectangle(0, 0, canvas.width, canvas.height);

			if (rect == null)
			{
				rect = stageRect;
			}
			else
			{
				rect.intersection(stageRect, rect);
			}

			if (rect.width > 0 && rect.height > 0)
			{
				var canvas2:CanvasElement = cast Browser.document.createElement("canvas");
				canvas2.width = Std.int(rect.width);
				canvas2.height = Std.int(rect.height);

				var context = canvas2.getContext("2d");
				context.drawImage(canvas, -rect.x, -rect.y);

				return Image.fromCanvas(canvas2);
			}
		}

		return null;
	}

	public function resize(width:Int, height:Int):Void {}

	public function setMinSize(width:Int, height:Int):Void {}

	public function setMaxSize(width:Int, height:Int):Void {}

	public function setBorderless(value:Bool):Bool
	{
		return value;
	}

	public function setClipboard(value:String):Void
	{
		if (textArea == null)
		{
			textArea = cast Browser.document.createElement("textarea");
			textArea.style.height = "0px";
			textArea.style.left = "-100px";
			textArea.style.opacity = "0";
			textArea.style.position = "fixed";
			textArea.style.top = "-100px";
			textArea.style.width = "0px";
			Browser.document.body.appendChild(textArea);
		}
		textArea.value = value;
		textArea.focus();
		textArea.select();

		if (Browser.document.queryCommandEnabled("copy"))
		{
			Browser.document.execCommand("copy");
		}
		if (textInputEnabled)
		{
			focusTextInput();
		}
	}

	public function setCursor(value:MouseCursor):MouseCursor
	{
		if (cursor != value)
		{
			if (parent.element == null)
			{
				// A window made without an element has nothing to show a cursor over, so it is only kept
			}
			else if (value == null)
			{
				parent.element.style.cursor = "none";
			}
			else
			{
				parent.element.style.cursor = switch (value)
				{
					case ARROW: "default";
					case CROSSHAIR: "crosshair";
					case MOVE: "move";
					case POINTER: "pointer";
					case RESIZE_NESW: "nesw-resize";
					case RESIZE_NS: "ns-resize";
					case RESIZE_NWSE: "nwse-resize";
					case RESIZE_WE: "ew-resize";
					case TEXT: "text";
					case WAIT: "wait";
					// An arrow with a sign of work going on: the page can still be used
					case WAIT_ARROW: "progress";
					case NOT_ALLOWED: "not-allowed";
					case CUSTOM: customCursor != null ? customCursor : "auto";
					default: "auto";
				}
			}

			cursor = value;
		}

		return cursor;
	}

	public function setCustomCursor(image:Image, hotSpotX:Int, hotSpotY:Int):Bool
	{
		// With no element, there is nothing to show the cursor over (#2626)
		if (parent.element == null || image == null) return false;

		// a copy, as the image is converted to a canvas to be encoded
		var copy = image.clone();
		copy.premultiplied = false;
		ImageCanvasUtil.convertToCanvas(copy);
		var canvas:CanvasElement = @:privateAccess copy.buffer.__srcCanvas;

		if (canvas == null)
		{
			return false;
		}

		customCursor = "url(" + canvas.toDataURL("image/png") + ") " + hotSpotX + " " + hotSpotY + ", auto";
		parent.element.style.cursor = customCursor;
		cursor = CUSTOM;
		return true;
	}

	public function setDisplayMode(value:DisplayMode):DisplayMode
	{
		return value;
	}

	public function setFrameRate(value:Float):Float
	{
		// The application keeps the rate, so frame settings changed later start from it
		if (parent.application != null && parent == parent.application.window)
		{
			return parent.application.__setFrameRateFromWindow(value);
		}

		return value;
	}

	public function setFullscreen(value:Bool):Bool
	{
		if (value)
		{
			if (!requestedFullscreen && !isFullscreen)
			{
				requestedFullscreen = true;

				untyped
				{
					if (parent.element.requestFullscreen)
					{
						document.addEventListener("fullscreenchange", handleFullscreenEvent, false);
						document.addEventListener("fullscreenerror", handleFullscreenEvent, false);
						parent.element.requestFullscreen();
					}
					else if (parent.element.mozRequestFullScreen)
					{
						document.addEventListener("mozfullscreenchange", handleFullscreenEvent, false);
						document.addEventListener("mozfullscreenerror", handleFullscreenEvent, false);
						parent.element.mozRequestFullScreen();
					}
					else if (parent.element.webkitRequestFullscreen)
					{
						document.addEventListener("webkitfullscreenchange", handleFullscreenEvent, false);
						document.addEventListener("webkitfullscreenerror", handleFullscreenEvent, false);
						parent.element.webkitRequestFullscreen();
					}
					else if (parent.element.msRequestFullscreen)
					{
						document.addEventListener("MSFullscreenChange", handleFullscreenEvent, false);
						document.addEventListener("MSFullscreenError", handleFullscreenEvent, false);
						parent.element.msRequestFullscreen();
					}
				}
			}
		}
		else if (isFullscreen)
		{
			requestedFullscreen = false;

			untyped
			{
				if (document.exitFullscreen) document.exitFullscreen();
				else if (document.mozCancelFullScreen) document.mozCancelFullScreen();
				else if (document.webkitExitFullscreen) document.webkitExitFullscreen();
				else if (document.msExitFullscreen) document.msExitFullscreen();
			}
		}

		return value;
	}

	public function setIcon(image:Image):Void
	{
		// var iconWidth = 16;
		// var iconHeight = 16;

		// image = image.clone ();

		// if (image.width != iconWidth || image.height != iconHeight) {
		//
		// image.resize (iconWidth, iconHeight);
		//
		// }

		ImageCanvasUtil.convertToCanvas(image);

		var link:LinkElement = cast Browser.document.querySelector("link[rel*='icon']");

		if (link == null)
		{
			link = cast Browser.document.createElement("link");
		}

		link.type = "image/x-icon";
		link.rel = "shortcut icon";
		link.href = image.buffer.src.toDataURL("image/x-icon");

		Browser.document.getElementsByTagName("head")[0].appendChild(link);
	}

	public function setMaximized(value:Bool):Bool
	{
		return false;
	}

	public function setMenu(menu:Menu):Void
	{
		// Windows without a menu of their own show the application's
		if (menu == null && parent.application != null)
		{
			menu = parent.application.__menu;
		}

		if (menus == null)
		{
			if (menu == null) return;
			menus = new HTML5Menu(parent);
		}

		var height = menus.height;
		menus.setMenu(menu);

		if (menus.height != height)
		{
			cacheElementHeight = -1;
			updateSize();
		}
	}

	public function setMinimized(value:Bool):Bool
	{
		return false;
	}

	public function setDropTarget(value:Bool):Bool
	{
		dropTarget = value;
		dragDepth = 0;
		return dropTarget;
	}

	public function setKeyboardGrab(value:Bool):Bool
	{
		return false;
	}

	// Nothing here minimizes a window when it loses focus, so the value is only kept
	public function setMinimizeOnFocusLoss(value:Bool):Bool
	{
		return minimizeOnFocusLoss = value;
	}

	public function setMouseLock(value:Bool):Void
	{
		var element:Dynamic = parent.element;
		if (element == null) return;

		var document:Dynamic = Browser.document;
		mouseLockWanted = value;

		if (value)
		{
			if (!mouseLockListening)
			{
				// A lock is granted after the request, by which time the application may have turned
				// it off again (#2559)
				Browser.document.addEventListener("pointerlockchange", handlePointerLockChange, false);
				mouseLockListening = true;
			}

			if (document.pointerLockElement != element && element.requestPointerLock != null)
			{
				// Browsers lock the pointer only from a user input event, and some refuse with a
				// promise that would otherwise be reported as unhandled
				var request:Dynamic = element.requestPointerLock();
				if (request != null && request.then != null) request.then(null, function(_) {});
			}
		}
		else if (document.pointerLockElement == element && document.exitPointerLock != null)
		{
			document.exitPointerLock();
		}
	}

	private function handlePointerLockChange(_):Void
	{
		var element:Dynamic = parent.element;
		var document:Dynamic = Browser.document;

		if (!mouseLockWanted && element != null && document.pointerLockElement == element && document.exitPointerLock != null)
		{
			document.exitPointerLock();
		}
	}

	public function setMouseRect(value:Rectangle):Void {}

	public function setOpacity(value:Float):Void {}

	public function setResizable(value:Bool):Bool
	{
		return value;
	}

	public function setTextInputEnabled(value:Bool):Bool
	{
		if (value)
		{
			if (textInput == null)
			{
				textInput = cast Browser.document.createElement('input');
				textInput.style.position = 'absolute';
				textInput.style.opacity = "0";
				textInput.style.color = "transparent";
				textInput.value = dummyCharacter; // See: handleInputEvent()

				untyped textInput.autocapitalize = "off";
				untyped textInput.autocorrect = "off";
				textInput.autocomplete = "off";

				// TODO: Position for mobile browsers better

				textInput.style.left = "0px";
				textInput.style.top = "50%";

				if (~/(iPad|iPhone|iPod).*OS 8_/gi.match(Browser.window.navigator.userAgent))
				{
					textInput.style.fontSize = "0px";
					textInput.style.width = '0px';
					textInput.style.height = '0px';
				}
				else
				{
					textInput.style.width = '1px';
					textInput.style.height = '1px';
				}

				untyped (textInput.style).pointerEvents = 'none';
				textInput.style.zIndex = "-10000000";
			}

			if (textInput.parentNode == null)
			{
				parent.element.appendChild(textInput);
			}

			// The element is every window's, so this window's kind of text is given to it as it is taken
			updateTextInputType();

			if (!textInputEnabled)
			{
				textInput.addEventListener('input', handleInputEvent, true);
				textInput.addEventListener('blur', handleFocusEvent, true);
				textInput.addEventListener('cut', handleCutOrCopyEvent, true);
				textInput.addEventListener('copy', handleCutOrCopyEvent, true);
				textInput.addEventListener('paste', handlePasteEvent, true);
				textInput.addEventListener('compositionstart', handleCompositionstartEvent, true);
				textInput.addEventListener('compositionend', handleCompositionendEvent, true);
			}

			textInput.focus();
			textInput.select();
		}
		else
		{
			if (textInput != null)
			{
				// call blur() before removing the compositionend listener
				// to ensure that incomplete IME input is committed
				textInput.blur();

				textInput.removeEventListener('input', handleInputEvent, true);
				textInput.removeEventListener('blur', handleFocusEvent, true);
				textInput.removeEventListener('cut', handleCutOrCopyEvent, true);
				textInput.removeEventListener('copy', handleCutOrCopyEvent, true);
				textInput.removeEventListener('paste', handlePasteEvent, true);
				textInput.removeEventListener('compositionstart', handleCompositionstartEvent, true);
				textInput.removeEventListener('compositionend', handleCompositionendEvent, true);
			}
		}

		return textInputEnabled = value;
	}

	public function setTextInputRect(value:Rectangle):Rectangle
	{
		return textInputRect = value;
	}

	public function setTextInputType(type:TextInputType, returnKey:TextInputReturnKey):Void
	{
		if (textInputEnabled && textInput != null)
		{
			updateTextInputType();
			textInput.select();
		}
	}

	private function updateTextInputType():Void
	{
		var type = "text";

		#if !lime_enable_html5_ime
		// use password instead of text to avoid IME issues on Android
		if (Browser.navigator.userAgent.indexOf("Android") >= 0) type = "password";
		#end

		// Only for a keyboard on the screen. Without one there is nothing to tell, and the browser would offer to
		// fill a password in, or to save the one it saw
		if (parent.textInputType == PASSWORD && supportsScreenKeyboard()) type = "password";

		if (textInput.type != type) textInput.type = type;

		// Not the type "email", as the browser keeps what it thinks isn't an address from its value
		if (parent.textInputType == EMAIL) textInput.setAttribute("inputmode", "email");
		else
			textInput.removeAttribute("inputmode");

		if (parent.textInputReturnKey != DEFAULT) textInput.setAttribute("enterkeyhint", parent.textInputReturnKey);
		else
			textInput.removeAttribute("enterkeyhint");
	}

	private var imeCompositionActive = false;

	public function handleCompositionstartEvent(e):Void
	{
		imeCompositionActive = true;
	}

	public function handleCompositionendEvent(e):Void
	{
		imeCompositionActive = false;
		handleInputEvent(e);
	}

	public function setAppearance(value:lime.ui.WindowAppearance):Void
	{
		if (parent.element != null) parent.element.style.setProperty("color-scheme", value == lime.ui.WindowAppearance.SYSTEM ? "light dark" : value);
		if (menus != null) menus.setAppearance();
	}

	public function getAppearance():lime.ui.WindowAppearance
	{
		if (parent.appearance != lime.ui.WindowAppearance.SYSTEM) return parent.appearance;
		return Browser.window.matchMedia("(prefers-color-scheme: dark)").matches ? lime.ui.WindowAppearance.DARK : lime.ui.WindowAppearance.LIGHT;
	}

	public function setTitle(value:String):String
	{
		if (value != null)
		{
			Browser.document.title = value;
		}

		return value;
	}

	public function setVisible(value:Bool):Bool
	{
		return value;
	}

	public function setAlwaysOnTop(value:Bool):Bool
	{
		// The page stays where the browser puts it
		return false;
	}

	#if !lime_disable_window_scale_change
	private function watchDevicePixelRatio(?e:Dynamic):Void
	{
		if (updateScale()) updateSize();
		unwatchDevicePixelRatio();
		var mediaQueryString = '(resolution: ${scale}dppx)';
		devicePixelRatioMediaQuery = Browser.window.matchMedia(mediaQueryString);
		// Safari has only addListener here before version 14
		var query:Dynamic = devicePixelRatioMediaQuery;
		if (query.addEventListener != null) query.addEventListener("change", watchDevicePixelRatio);
		else query.addListener(watchDevicePixelRatio);
	}

	private function unwatchDevicePixelRatio():Void
	{
		if (devicePixelRatioMediaQuery != null)
		{
			var query:Dynamic = devicePixelRatioMediaQuery;
			if (query.removeEventListener != null) query.removeEventListener("change", watchDevicePixelRatio);
			else query.removeListener(watchDevicePixelRatio);
			devicePixelRatioMediaQuery = null;
		}
	}
	#end

	/**
		Updates `scale` from `Browser.window.devicePixelRatio`
		If `parent` scale is different, updates it and dispatches `onDisplayScaleChange`
		@return `true` if scale changed
	**/
	private function updateScale(): Bool {
		if (highDPI)
		{
			scale = Browser.window.devicePixelRatio;
		}
		if (parent.__scale != scale)
		{
			parent.__scale = scale;
			parent.onDisplayScaleChange.dispatch();
			return true;
		}
		return false;
	}

	// The size, for a frame, where nothing reports when it changes, or the element's observer has
	// reported a change. A window that fills the page hears of changes from the window's resize event.
	private function updateSizeForFrame():Void
	{
		if (elementSizeObserver != null)
		{
			if (!elementSizeChanged) return;
		}
		else if (parent.element == null)
		{
			return;
		}

		updateSize();
		elementSizeChanged = false;
	}

	private function updateSize():Void
	{
		if (!parent.__resizable)
		{
			updateCanvasScale();
			return;
		}

		var elementWidth:Float;
		var elementHeight:Float;

		if (isObservedSizeValid && scale != 0) {
			elementWidth = observedWidth / scale;
			elementHeight = observedHeight / scale;
		} else {
			if (parent.element != null)
			{
				elementWidth = parent.element.clientWidth;
				elementHeight = parent.element.clientHeight;
			}
			else
			{
				elementWidth = Browser.window.innerWidth;
				elementHeight = Browser.window.innerHeight;
			}
		}

		// The content goes below the menu bar
		if (menus != null && parent.element != cast canvas)
		{
			elementHeight = Math.max(0, elementHeight - menus.height);
		}

		var scaleChanged = scale != cacheElementScale;
		if (elementWidth != cacheElementWidth || elementHeight != cacheElementHeight || scaleChanged || elementSizeChanged)
		{
			cacheElementWidth = elementWidth;
			cacheElementHeight = elementHeight;
			cacheElementScale = scale;

			var stretch = resizeElement || (setWidth == 0 && setHeight == 0);

			if (parent.element != null && (div == null || (div != null && stretch)))
			{
				if (stretch)
				{
					if (parent.__width != elementWidth || parent.__height != elementHeight || scaleChanged || elementSizeChanged)
					{
						// need ceil here, otherwise the gap is immenent. 
						// The other approiach could be to recalc scale after parent dimentions are set,
						// but then the parent scale will be slightly different than devisePixelRatio that seems incorrect
						parent.__width = Math.ceil(elementWidth);
						parent.__height = Math.ceil(elementHeight);

						if (canvas != null)
						{
							if (parent.element != cast canvas)
							{
								if (isObservedSizeValid) {
									canvas.width = observedWidth;
									canvas.height = observedHeight;
								} else {
									canvas.width = Math.floor(elementWidth * scale);
									canvas.height = Math.floor(elementHeight * scale);
								}
								canvasScale = scale;

								canvas.style.width = elementWidth + "px";
								canvas.style.height = elementHeight + "px";
							}
						}
						else
						{
							div.style.width = elementWidth + "px";
							div.style.height = elementHeight + "px";
						}

						parent.onResize.dispatch(Std.int(elementWidth), Std.int(elementHeight));

						// Drawn at its new size without waiting out an idle frame
						if (parent.application != null) parent.application.requestFrame();
					}
				}
				else
				{
					var scaleX = (setWidth != 0) ? (elementWidth / setWidth) : 1;
					var scaleY = (setHeight != 0) ? (elementHeight / setHeight) : 1;

					var targetWidth = elementWidth;
					var targetHeight = elementHeight;

					var marginLeft = 0;
					var marginTop = 0;

					if (scaleX < scaleY)
					{
						targetHeight = Math.floor(setHeight * scaleX);
						marginTop = Math.floor((elementHeight - targetHeight) / 2);
					}
					else
					{
						targetWidth = Math.floor(setWidth * scaleY);
						marginLeft = Math.floor((elementWidth - targetWidth) / 2);
					}

					if (canvas != null)
					{
						if (parent.element != cast canvas)
						{
							canvas.style.width = targetWidth + "px";
							canvas.style.height = targetHeight + "px";
							canvas.style.marginLeft = marginLeft + "px";
							canvas.style.marginTop = marginTop + "px";
						}
					}
					else
					{
						div.style.width = targetWidth + "px";
						div.style.height = targetHeight + "px";
						div.style.marginLeft = marginLeft + "px";
						div.style.marginTop = marginTop + "px";
					}

					updateCanvasScale();
				}
			}
		}
	}

	// A window of a fixed size keeps its size in points, and its canvas has as many pixels for each
	// as the scale gives, as when it opened. onResize lets what draws to it follow, as a resizable
	// window's does, and as native targets report a change of scale.
	private function updateCanvasScale():Void
	{
		if (canvas == null || canvasScale == scale) return;

		canvasScale = scale;

		if (isObservedSizeValid) {
			canvas.width = observedWidth;
			canvas.height = observedHeight;
		} else {
			canvas.width = Math.floor(parent.__width * scale);
			canvas.height = Math.floor(parent.__height * scale);
		}

		parent.onResize.dispatch(parent.__width, parent.__height);

		// Drawn at its new size without waiting out an idle frame
		if (parent.application != null) parent.application.requestFrame();
	}

	// The browser starts a drag as the mouse moves with the button down on a draggable element
	public function doDragDrop(data:DragData, image:Image, offsetX:Int, offsetY:Int, actions:DropAction):Future<DropAction>
	{
		if (parent.element == null) return Future.withValue(DropAction.NONE);
		if (dragOut != null) finishDragOut(NONE);

		var promise = new Promise<DropAction>();
		dragOut = {data: data, image: image, offsetX: offsetX, offsetY: offsetY, actions: actions, promise: promise, started: false};
		parent.element.draggable = true;
		return promise.future;
	}

	public function warpMouse(x:Int, y:Int):Void {}
}
