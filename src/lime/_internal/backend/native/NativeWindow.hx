package lime._internal.backend.native;

import haxe.Int64;
import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
import lime.app.Application;
import lime.app.Future;
import lime.app.Promise;
import lime.app.VSyncMode;
import lime.graphics.cairo.Cairo;
import lime.graphics.cairo.CairoFormat;
import lime.graphics.cairo.CairoImageSurface;
import lime.graphics.cairo.CairoSurface;
import lime.graphics.opengl.GL;
import lime.graphics.CairoRenderContext;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.OpenGLRenderContext;
import lime.graphics.PixelFormat;
import lime.graphics.RenderContext;
import lime.graphics.RenderContextAttributes;
import lime.graphics.VulkanRenderContext;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.system.CFFI;
import lime.system.Clipboard;
import lime.system.Display;
import lime.system.DisplayMode;
import lime.system.JNI;
import lime.system.System;
import lime.ui.DragData;
import lime.ui.DropAction;
import lime.ui.KeyCode;
import lime.ui.KeyModifier;
import lime.ui.Menu;
import lime.ui.MenuItem;
import lime.ui.MouseCursor;
import lime.ui.TextInputReturnKey;
import lime.ui.TextInputType;
import lime.ui.Window;
import lime.ui.WindowHandle;
import lime.utils.UInt8Array;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeApplication)
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.ui.WindowHandle)
@:access(lime._internal.backend.native.NativeOpenGLRenderContext)
@:access(lime.app.Application)
@:access(lime.graphics.cairo.Cairo)
@:access(lime.graphics.opengl.GL)
@:access(lime.graphics.OpenGLRenderContext)
@:access(lime.graphics.RenderContext)
@:access(lime.system.DisplayMode)
@:access(lime.ui.DragData)
@:access(lime.ui.MenuItem)
@:access(lime.ui.Window)
class NativeWindow
{
	/**
		The window that renders now, whose context stays current while other windows are made or closed.
	**/
	public static var rendering:Window;

	// Drags out that end after doDragDrop returns, as on macOS and X11, by ID
	private static var dragPromises:Map<Int, Promise<DropAction>> = new Map();
	private static var nextDragID:Int = 1;

	#if android
	private static var gameActivitySetTextInputType:Dynamic;
	private static var triedGameActivitySetTextInputType:Bool = false;
	#end

	public var handle:Dynamic;

	private var closing:Bool;
	// The attributes the window's context was made with, which a restored context is given again
	private var contextAttributes:RenderContextAttributes;
	private var cursor:MouseCursor;
	private var displayMode:DisplayMode;

	// Frames left that dispatch onExpose before rendering, after a change of fullscreen, as a window
	// may not keep what was drawn while it changes, and an application that draws only when
	// something changed would otherwise leave it blank
	@:noCompletion public var __exposeFrames:Int = 0;
	private var dropTarget:Bool = false;
	private var frameRate:Float;
	private var menuItems:Array<MenuItem>;
	private var mouseLock:Bool;
	private var parent:Window;
	private var useHardware:Bool;
	#if lime_cairo
	private var cacheLock:Dynamic;
	private var cairo:Cairo;
	private var primarySurface:CairoSurface;
	#end

	public function new(parent:Window)
	{
		this.parent = parent;
		cursor = DEFAULT;
		displayMode = new DisplayMode(0, 0, 0, 0);
		var attributes = parent.__attributes;
		var contextAttributes:RenderContextAttributes = attributes.context != null ? attributes.context : {};
		this.contextAttributes = contextAttributes;

		var resolvedFrameRate = parent.application.__resolveFrameRate(attributes);
		var resolvedVSyncMode = parent.application.__resolveVSyncMode(attributes);
		var title = Reflect.hasField(attributes, "title") ? attributes.title : "Lime Application";
		var flags = 0;
		var transparent = Reflect.hasField(attributes, "transparent") && attributes.transparent;
		if (!Reflect.hasField(contextAttributes, "antialiasing")) contextAttributes.antialiasing = 0;
		if (transparent) contextAttributes.background = null;
		else if (!Reflect.hasField(contextAttributes, "background")) contextAttributes.background = 0;
		if (!Reflect.hasField(contextAttributes, "colorDepth")) contextAttributes.colorDepth = transparent ? 32 : 24;
		else if (transparent && contextAttributes.colorDepth < 32) contextAttributes.colorDepth = 32;
		if (!Reflect.hasField(contextAttributes, "depth")) contextAttributes.depth = true;
		if (!Reflect.hasField(contextAttributes, "hardware")) contextAttributes.hardware = true;
		if (!Reflect.hasField(contextAttributes, "stencil")) contextAttributes.stencil = true;
		if (!Reflect.hasField(contextAttributes, "vsync")) contextAttributes.vsync = false;
		if (!Reflect.hasField(contextAttributes, "vsyncMode")
			|| contextAttributes.vsyncMode == null) contextAttributes.vsyncMode = resolvedVSyncMode;
		contextAttributes.vsync = (resolvedVSyncMode != VSyncMode.OFF);

		#if vulkan
		// Windows that name no type use Vulkan, unless they ask for software rendering
		if ((!Reflect.hasField(contextAttributes, "type") || contextAttributes.type == null) && contextAttributes.hardware)
		{
			contextAttributes.type = VULKAN;
		}
		#end

		#if (cairo || (!lime_opengl && !lime_opengles))
		if (!Reflect.hasField(contextAttributes, "type") || contextAttributes.type != VULKAN)
		{
			contextAttributes.type = CAIRO;
		}
		#end
		if (Reflect.hasField(contextAttributes, "type") && contextAttributes.type == CAIRO) contextAttributes.hardware = false;
		if (Reflect.hasField(contextAttributes, "type") && contextAttributes.type == VULKAN) contextAttributes.hardware = true;
		if (Reflect.hasField(attributes, "allowHighDPI") && attributes.allowHighDPI) flags |= cast WindowFlags.WINDOW_FLAG_ALLOW_HIGHDPI;

		if (Reflect.hasField(attributes, "alwaysOnTop") && attributes.alwaysOnTop) flags |= cast WindowFlags.WINDOW_FLAG_ALWAYS_ON_TOP;
		if (Reflect.hasField(attributes, "borderless") && attributes.borderless) flags |= cast WindowFlags.WINDOW_FLAG_BORDERLESS;
		if (Reflect.hasField(attributes, "fullscreen") && attributes.fullscreen) flags |= cast WindowFlags.WINDOW_FLAG_FULLSCREEN;
		if (transparent) flags |= cast WindowFlags.WINDOW_FLAG_TRANSPARENT;

		if (Reflect.hasField(attributes, "hidden") && attributes.hidden) flags |= cast WindowFlags.WINDOW_FLAG_HIDDEN;

		// A position is on the whole desktop. Without one, the window is centered on its display.
		var x:Null<Int> = Reflect.hasField(attributes, "x") ? attributes.x : null;
		var y:Null<Int> = Reflect.hasField(attributes, "y") ? attributes.y : null;
		if (x != null) flags |= cast WindowFlags.WINDOW_FLAG_POSITION_X;
		if (y != null) flags |= cast WindowFlags.WINDOW_FLAG_POSITION_Y;
		var display:Null<Int> = Reflect.hasField(attributes, "display") ? attributes.display : null;

		// A window to open in exclusive fullscreen is shown once its display mode is set, so the
		// display changes mode once
		var startDisplayMode:DisplayMode = Reflect.hasField(attributes, "displayMode") ? attributes.displayMode : null;
		var showOnceModeIsSet = (startDisplayMode != null && (flags & cast WindowFlags.WINDOW_FLAG_FULLSCREEN) != 0
			&& (flags & cast WindowFlags.WINDOW_FLAG_HIDDEN) == 0);
		if (showOnceModeIsSet) flags |= cast WindowFlags.WINDOW_FLAG_HIDDEN;
		if (Reflect.hasField(attributes, "maximized") && attributes.maximized) flags |= cast WindowFlags.WINDOW_FLAG_MAXIMIZED;
		if (Reflect.hasField(attributes, "minimized") && attributes.minimized) flags |= cast WindowFlags.WINDOW_FLAG_MINIMIZED;

		if (Reflect.hasField(attributes, "resizable") && attributes.resizable) flags |= cast WindowFlags.WINDOW_FLAG_RESIZABLE;
		if (contextAttributes.antialiasing >= 4)
		{
			flags |= cast WindowFlags.WINDOW_FLAG_HW_AA_HIRES;
		}
		else if (contextAttributes.antialiasing >= 2)
		{
			flags |= cast WindowFlags.WINDOW_FLAG_HW_AA;
		}

		if (contextAttributes.colorDepth == 32) flags |= cast WindowFlags.WINDOW_FLAG_COLOR_DEPTH_32_BIT;
		if (contextAttributes.depth) flags |= cast WindowFlags.WINDOW_FLAG_DEPTH_BUFFER;

		if (contextAttributes.hardware) flags |= cast WindowFlags.WINDOW_FLAG_HARDWARE;
		if (Reflect.hasField(contextAttributes, "type") && contextAttributes.type == VULKAN) flags |= cast WindowFlags.WINDOW_FLAG_VULKAN;
		if (contextAttributes.stencil) flags |= cast WindowFlags.WINDOW_FLAG_STENCIL_BUFFER;
		if (contextAttributes.vsync) flags |= cast WindowFlags.WINDOW_FLAG_VSYNC;
		#if software_gl
		flags |= cast WindowFlags.WINDOW_FLAG_SOFTWARE_OPENGL;
		#end
		#if lime_keep_compositor
		flags |= cast WindowFlags.WINDOW_FLAG_KEEP_COMPOSITOR;
		#end
		// OpenGL ES 2.0 where the platform would give 3.0, as on Android (#1039)
		#if gles2
		flags |= cast WindowFlags.WINDOW_FLAG_GLES2;
		#end

		var width = Reflect.hasField(attributes, "width") ? attributes.width : #if desktop 800 #else 0 #end;

		var height = Reflect.hasField(attributes, "height") ? attributes.height : #if desktop 600 #else 0 #end;
		#if (!macro && lime_cffi)
		// A new context shares textures, buffers and shaders with the one current as it is
		// made, so that is the main window's
		var mainWindow = getMainOpenGLWindow(parent.application, parent);
		if (mainWindow != null) mainWindow.__backend.contextMakeCurrent();

		handle = NativeCFFI.lime_window_create_at(parent.application.__backend.handle, width, height, flags, title, x != null ? x : 0, y != null ? y : 0,
			display != null ? display : 0);

		if (handle == null)
		{
			parent.application.__windowCreationError = CFFI.stringValue(NativeCFFI.lime_window_get_creation_error());
			// A context made and deleted on the way leaves none current
			restoreCurrentContext(parent.application, parent);
			return;
		}

		parent.__width = NativeCFFI.lime_window_get_width(handle);

		parent.__height = NativeCFFI.lime_window_get_height(handle);
		parent.__x = NativeCFFI.lime_window_get_x(handle);
		parent.__y = NativeCFFI.lime_window_get_y(handle);
		parent.__hidden = (Reflect.hasField(attributes, "hidden") && attributes.hidden);
		parent.__fullscreen = (flags & cast WindowFlags.WINDOW_FLAG_FULLSCREEN) != 0;

		parent.id = NativeCFFI.lime_window_get_id(handle);
		parent.__scale = NativeCFFI.lime_window_get_scale(handle);
		// Transparency can be refused, as with Vulkan or without a compositor
		parent.transparent = NativeCFFI.lime_window_get_transparent(handle);

		var context = new RenderContext();
		context.window = parent;
		var contextType:String = CFFI.stringValue(NativeCFFI.lime_window_get_context_type(handle));
		switch (contextType)

		{
			case "opengl", "vulkan":
				__fillHardwareContext(context, contextType, contextAttributes);
			default:
				useHardware = false;

				contextAttributes.hardware = false;
				#if lime_cairo
				context.cairo = cairo;
				context.type = CAIRO;
				context.version = "";
				parent.context = context;
				render();
				#end

				context.type = CAIRO;
		}
		contextAttributes.type = context.type;
		context.attributes = contextAttributes;
		parent.context = context;

		restoreCurrentContext(parent.application, parent);

		frameRate = resolvedFrameRate;

		if (startDisplayMode != null)
		{
			setDisplayMode(startDisplayMode);
			if (showOnceModeIsSet) NativeCFFI.lime_window_set_visible(handle, true);
		}
		#end
		// SDL 2 enables text input events by default, but we want them only
		// when requested. otherwise, we might get weird behavior like IME
		// candidate windows appearing unexpectedly when holding down a key.
		// See, for example: openfl/openfl#2697
		// it appears that SDL 3 may behave differently, if we ever upgrade.
		// SDL's text input is one for the process, so it is left on where another window has it, which opening a
		// window stopped (#2578)
		var othersOpen = false;
		for (window in parent.application.windows)
		{
			if (window != parent) othersOpen = true;
		}
		if (!othersOpen || !getTextInputEnabled()) setTextInputEnabled(false);
	}

	// Fills a RenderContext for the window's OpenGL or Vulkan context, which is current, when the window is made and
	// again once its context is restored
	@:noCompletion private function __fillHardwareContext(context:RenderContext, contextType:String,
			contextAttributes:RenderContextAttributes):Void
	{
		#if (!macro && lime_cffi)
		switch (contextType)
		{
			case "opengl":
				var gl = new NativeOpenGLRenderContext();
				useHardware = true;

				// The new context is current. It may draw in software, as software-gl falls back
				// to, or as a machine without a GPU does
				contextAttributes.hardware = !isSoftwareRenderer(gl.getString(gl.RENDERER));
				#if lime_opengl
				context.gl = gl;
				#end
				context.gles2 = gl;
				context.webgl = gl;
				context.type = gl.type;

				context.version = Std.string(gl.version);
				if (gl.type == OPENGLES && gl.version >= 3)
				{
					context.gles3 = gl;
					context.webgl2 = gl;
				}
				if (GL.context == null)
				{
					GL.context = gl;
				}
			case "vulkan":
				useHardware = true;
				contextAttributes.hardware = true;
				context.vulkan = new VulkanRenderContext(handle);
				context.type = VULKAN;
				context.version = Reflect.hasField(contextAttributes, "version")
					&& contextAttributes.version != null ? contextAttributes.version : "";
			default:
		}
		#end
	}

	/**
		A RenderContext for the window's native context again, after a device reset dropped the one it had: the native
		context survives the reset, and nothing made another, so onRenderContextRestored was given null and the window,
		whose context stayed null, never rendered again (#2663).
	**/
	@:noCompletion private function __restoreRenderContext():RenderContext
	{
		#if (!macro && lime_cffi)
		if (handle == null) return null;
		if (parent.context != null) return parent.context;

		var contextType:String = CFFI.stringValue(NativeCFFI.lime_window_get_context_type(handle));
		if (contextType != "opengl" && contextType != "vulkan") return null;

		contextMakeCurrent();
		var context = new RenderContext();
		context.window = parent;
		__fillHardwareContext(context, contextType, contextAttributes);
		contextAttributes.type = context.type;
		context.attributes = contextAttributes;
		parent.context = context;
		return context;
		#else
		return null;
		#end
	}

	public function alert(message:String, title:String):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_alert(handle, message, title);
			#end
		}
	}

	public function close():Void
	{
		if (!closing)
		{
			closing = true;
			parent.onClose.dispatch();
			if (!parent.onClose.canceled)
			{
				if (handle != null)
				{
					#if (!macro && lime_cffi)
					// The system keeps a drop target registered until it is given back
					if (dropTarget) setDropTarget(false);
					NativeCFFI.lime_window_close(handle);
					#end

					NativeMenu.setInstalled(NativeMenu.SOURCE_WINDOW, parent.id, null, null);
					menuItems = null;
					handle = null;

					// Closing the window whose context was current leaves none current
					restoreCurrentContext(parent.application, parent);
				}
			}
			else
			{
				closing = false;
			}
		}
	}

	public function contextFlip():Void
	{
		#if (!macro && lime_cffi)
		// The window may have been closed while it rendered
		if (handle == null) return;

		if (!useHardware)
		{
			#if lime_cairo
			if (cairo != null)
			{
				primarySurface.flush();
			}
			#end
			NativeCFFI.lime_window_context_unlock(handle);
		}
		NativeCFFI.lime_window_context_flip(handle);
		#end
	}

	public function orderRelative(other:Window, above:Bool):Bool
	{
		#if (!macro && lime_cffi)
		var otherHandle:Dynamic = other != null ? other.__backend.handle : null;
		if (handle != null && otherHandle != null) return NativeCFFI.lime_window_order_relative(handle, otherHandle, above);
		#end
		return false;
	}

	public function orderToBack():Bool
	{
		#if (!macro && lime_cffi)
		if (handle != null) return NativeCFFI.lime_window_order_to_back(handle);
		#end
		return false;
	}

	public function startMoveResize(edges:Int):Bool
	{
		#if (!macro && lime_cffi)
		if (handle != null) return NativeCFFI.lime_window_start_move_resize(handle, edges);
		#end
		return false;
	}

	public function focus():Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_focus(handle);
			#end
		}
	}

	public function getCursor():MouseCursor
	{
		return cursor;
	}

	public function getDisplay():Display
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			var index = NativeCFFI.lime_window_get_display(handle);

			if (index > -1)
			{
				return System.getDisplay(index);
			}
			#end
		}
		return null;
	}

	public function getDisplayMode():DisplayMode
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			#if hl
			NativeCFFI.lime_window_get_display_mode(handle, displayMode);
			#else
			var data:Dynamic = NativeCFFI.lime_window_get_display_mode(handle);
			displayMode.width = data.width;
			displayMode.height = data.height;
			displayMode.pixelFormat = data.pixelFormat;
			displayMode.refreshRate = data.refreshRate;
			#end
			#end
		}

		return displayMode;
	}

	public function getFrameRate():Float
	{
		return (parent.application != null) ? parent.application.__getFrameRate() : frameRate;
	}

	public function flash(mode:Int):Bool
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			return NativeCFFI.lime_window_flash(handle, mode);
		}
		#end
		return false;
	}

	public function getDropTarget():Bool
	{
		return dropTarget;
	}

	/**
		Whether SDL has the window in fullscreen. SDL keeps a window's fullscreen while it is
		minimized and gives it back on restore, and macOS enters fullscreen with a maximize, so the
		window events read this rather than leaving fullscreen.
	**/
	public function getFullscreen():Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_get_fullscreen(handle);
			#end
		}
		return parent.__fullscreen;
	}

	public function getKeyboardGrab():Bool
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			return NativeCFFI.lime_window_get_keyboard_grab(handle);
		}
		#end
		return false;
	}

	public function getMouseRect():Rectangle
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			var rect:Dynamic = NativeCFFI.lime_window_get_mouse_rect(handle);
			if (rect != null) return new Rectangle(rect.x, rect.y, rect.width, rect.height);
		}
		#end
		return null;
	}

	public function getNativeHandle():WindowHandle
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			var info:Dynamic = NativeCFFI.lime_window_get_native_handle(handle);
			if (info != null)
			{
				return new WindowHandle(info.type, Int64.make(info.window.high, info.window.low), Int64.make(info.display.high, info.display.low));
			}
		}
		#end
		return null;
	}

	public function getMinimizeOnFocusLoss():Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_get_minimize_on_focus_loss(handle);
			#end
		}
		return true;
	}

	public function getMouseLock():Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			mouseLock = NativeCFFI.lime_window_get_mouse_lock(handle);
			#end
		}
		return mouseLock;
	}

	public function getOpacity():Float
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_get_opacity(handle);
			#end
		}
		return 1.0;
	}

	public function getTextInputEnabled():Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_get_text_input_enabled(handle);
			#end
		}
		return false;
	}

	public function handleMenuKeyEquivalent(keyCode:KeyCode, modifier:KeyModifier):Bool
	{
		var item = NativeMenu.getKeyEquivalentItem(menuItems, keyCode, modifier, parent.__menu);
		if (item == null) return false;

		item.__select();
		return true;
	}

	public function handleMenuSelect(id:Int):Void
	{
		var item = NativeMenu.getItem(menuItems, id);
		if (item != null) item.__select();
	}

	public function move(x:Int, y:Int):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_move(handle, x, y);
			#end
		}
	}

	public function popupMenu(menu:Menu, x:Null<Float>, y:Null<Float>):Void
	{
		if (handle != null && menu != null)
		{
			#if (!macro && lime_cffi)
			var items = [];
			var data = NativeMenu.encode(menu, items);
			var atCursor = (x == null || y == null);
			NativeMenu.setPopup(NativeMenu.SOURCE_WINDOW, parent.id, menu, items);
			NativeApplication.popupDepth++;
			var id = try
			{
				NativeCFFI.lime_window_popup_menu(handle, data, atCursor ? 0 : Std.int(x), atCursor ? 0 : Std.int(y), atCursor);
			}
			catch (exception:Dynamic)
			{
				NativeApplication.popupDepth--;
				throw exception;
			}
			NativeApplication.popupDepth--;

			// What onOpen threw while the menu was shown is thrown from popup(), as onSelect's is
			NativeApplication.throwDeferredException(false);

			var item = NativeMenu.getItem(items, id);
			if (item != null) item.__select();
			#end
		}
	}

	public function readPixels(rect:Rectangle):Image
	{
		// Nothing after close(), when the handle is gone (#2573)
		if (handle == null) return null;

		var imageBuffer:ImageBuffer = null;

		// Every context type is read natively: an OpenGL window in its own context and default framebuffer, which the
		// read here took from whichever context and framebuffer were current (#2649)
		#if (!macro && lime_cffi)
		#if !cs
		imageBuffer = NativeCFFI.lime_window_read_pixels(handle, rect, new ImageBuffer(new UInt8Array(Bytes.alloc(0))));
		#else
		var data:Dynamic = NativeCFFI.lime_window_read_pixels(handle, rect, null);

		if (data != null)
		{
			imageBuffer = new ImageBuffer(new UInt8Array(@:privateAccess new Bytes(data.data.length, data.data.b)), data.width, data.height,
				data.bitsPerPixel);
		}
		#end
		#end
		if (imageBuffer != null)
		{
			imageBuffer.format = RGBA32;
		}
		if (imageBuffer != null)
		{
			return new Image(imageBuffer);
		}
		return null;
	}

	public function contextMakeCurrent():Void
	{
		#if (!macro && lime_cffi)
		if (handle != null) NativeCFFI.lime_window_context_make_current(handle);
		#end
	}

	/**
		The window whose OpenGL context is current outside of rendering: the main
		window, or the first other window open with one.
	**/
	public static function getMainOpenGLWindow(application:Application, except:Window = null):Window
	{
		if (hasOpenGLContext(application.window, except)) return application.window;

		for (window in application.__windows)
		{
			if (hasOpenGLContext(window, except)) return window;
		}

		return null;
	}

	/**
		Makes current the context of the window that renders now, or outside of rendering, the
		main window's.
	**/
	private static function restoreCurrentContext(application:Application, except:Window):Void
	{
		var window = hasOpenGLContext(rendering, except) ? rendering : getMainOpenGLWindow(application, except);
		if (window != null) window.__backend.contextMakeCurrent();
	}

	private static function isSoftwareRenderer(renderer:String):Bool
	{
		if (renderer == null) return false;

		renderer = renderer.toLowerCase();

		for (name in ["llvmpipe", "softpipe", "swiftshader", "apple software renderer", "gdi generic", "microsoft basic render driver"])
		{
			if (renderer.indexOf(name) > -1) return true;
		}

		return false;
	}

	private static function hasOpenGLContext(window:Window, except:Window):Bool
	{
		return window != null && window != except && window.__backend.handle != null && window.context != null
			&& (window.context.type == OPENGL || window.context.type == OPENGLES);
	}

	public function render():Void
	{
		#if (!macro && lime_cffi)
		if (handle == null) return;

		contextMakeCurrent();
		if (!useHardware)
		{
			#if lime_cairo
			var lock:Dynamic = NativeCFFI.lime_window_context_lock(handle);
			if (lock != null
				&& (cacheLock == null || cacheLock.pixels != lock.pixels || cacheLock.width != lock.width || cacheLock.height != lock.height))
			{
				primarySurface = CairoImageSurface.create(lock.pixels, CairoFormat.ARGB32, lock.width, lock.height, lock.pitch);
				if (cairo != null)
				{
					cairo.recreate(primarySurface);
				}
				else
				{
					cairo = new Cairo(primarySurface);
				}
				parent.context.cairo = cairo;
			}
			cacheLock = lock;
			#else
			parent.context = null;
			#end
		}
		#end
	}

	public function resize(width:Int, height:Int):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_resize(handle, width, height);
			#end
		}
	}

	public function setMinSize(width:Int, height:Int):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_minimum_size(handle, width, height);
			#end
		}
	}

	public function setMaxSize(width:Int, height:Int):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_maximum_size(handle, width, height);
			#end
		}
	}

	public function setBorderless(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_borderless(handle, value);
			#end
		}

		return value;
	}

	public function setCursor(value:MouseCursor):MouseCursor
	{
		// Every set reaches SDL, as the cursor shown is one for the application, which another window may have changed
		// since this one last set it (#2567), and none after close(), when the handle is gone (#2573)
		if (handle != null)
		{
			if (value == null)
			{
				#if (!macro && lime_cffi)
				NativeCFFI.lime_window_set_cursor(handle, 0);
				#end
			}
			else
			{
				var type:MouseCursorType = switch (value)
				{
					case ARROW: ARROW;
					case CROSSHAIR: CROSSHAIR;
					case MOVE: MOVE;
					case POINTER: POINTER;
					case RESIZE_NESW: RESIZE_NESW;

					case RESIZE_NS: RESIZE_NS;
					case RESIZE_NWSE: RESIZE_NWSE;
					case RESIZE_WE: RESIZE_WE;

					case TEXT: TEXT;
					case WAIT: WAIT;
					case WAIT_ARROW: WAIT_ARROW;
					case CUSTOM: CUSTOM;
					case NOT_ALLOWED: NOT_ALLOWED;
					default: DEFAULT;
				}
				#if (!macro && lime_cffi)
				NativeCFFI.lime_window_set_cursor(handle, type);
				#end
			}

			cursor = value;
		}

		return cursor;
	}

	public function setCustomCursor(image:Image, hotSpotX:Int, hotSpotY:Int):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			// the cursor is made from straight RGBA pixels
			if (image.format != PixelFormat.RGBA32 || image.premultiplied)
			{
				image = image.clone();
				image.format = RGBA32;
				image.premultiplied = false;
			}

			if (NativeCFFI.lime_window_set_custom_cursor(handle, image.buffer, hotSpotX, hotSpotY))
			{
				cursor = MouseCursor.CUSTOM;
				return true;
			}
			#end
		}

		return false;
	}

	public function setDisplayMode(value:DisplayMode):DisplayMode
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			#if hl
			NativeCFFI.lime_window_set_display_mode(handle, value, displayMode);
			#else
			var data:Dynamic = NativeCFFI.lime_window_set_display_mode(handle, value);

			displayMode.width = data.width;
			displayMode.height = data.height;
			displayMode.pixelFormat = data.pixelFormat;
			displayMode.refreshRate = data.refreshRate;
			#end
			#end
		}
		return displayMode;
	}

	public function doDragDrop(data:DragData, image:Image, offsetX:Int, offsetY:Int, actions:DropAction):Future<DropAction>
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			var imageBytes:Bytes = null;

			if (image != null)
			{
				var pixels = image.getPixels(image.rect, RGBA32);
				imageBytes = Bytes.alloc(8 + pixels.length);
				imageBytes.setInt32(0, image.width);
				imageBytes.setInt32(4, image.height);
				imageBytes.blit(8, pixels, 0, pixels.length);
			}

			var id = nextDragID++;
			var promise = new Promise<DropAction>();
			dragPromises.set(id, promise);

			var result = NativeCFFI.lime_window_start_drag(handle, @:privateAccess Clipboard.__encodeItems(data.__items), imageBytes, offsetX, offsetY,
				actions, id);

			// -1 when the drag ends later, with a complete event carrying id
			if (result >= 0)
			{
				dragPromises.remove(id);
				promise.complete(result);
			}

			return promise.future;
		}
		#end
		return Future.withValue(DropAction.NONE);
	}

	public function setDropTarget(value:Bool):Bool
	{
		#if (!macro && lime_cffi)
		if (handle != null && value != dropTarget && NativeCFFI.lime_window_set_drag_target(handle, value))
		{
			dropTarget = value;
		}
		#end
		return dropTarget;
	}

	public function setKeyboardGrab(value:Bool):Bool
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			NativeCFFI.lime_window_set_keyboard_grab(handle, value);
		}
		#end
		return getKeyboardGrab();
	}

	public function setMouseRect(value:Rectangle):Void
	{
		#if (!macro && lime_cffi)
		if (handle != null)
		{
			// A negative size lets the cursor move freely
			if (value != null)
			{
				NativeCFFI.lime_window_set_mouse_rect(handle, Std.int(value.x), Std.int(value.y), Std.int(value.width), Std.int(value.height));
			}
			else
			{
				NativeCFFI.lime_window_set_mouse_rect(handle, 0, 0, -1, -1);
			}
		}
		#end
	}

	public function setMinimizeOnFocusLoss(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_minimize_on_focus_loss(handle, value);
			#end
		}
		return value;
	}

	public function setMouseLock(value:Bool):Bool
	{
		// SDL's relative mouse mode is one for the process, so a value that matches this window's last one may still
		// change it, where another window had set it since (#2578), and none after close() (#2573)
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_mouse_lock(handle, value);
			#end
		}
		mouseLock = value;
		return mouseLock;
	}

	public static function supportsScreenKeyboard():Bool
	{
		#if (!macro && lime_cffi)
		return NativeCFFI.lime_window_supports_screen_keyboard();
		#else
		return false;
		#end
	}

	public function setTextInputEnabled(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_text_input_enabled(handle, value);
			#end
		}
		return value;
	}

	public function setTextInputRect(value:Rectangle):Rectangle
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			if (value != null) NativeCFFI.lime_window_set_text_input_rect(handle, value);
			#end
		}

		return value;
	}

	public function setTextInputType(type:TextInputType, returnKey:TextInputReturnKey):Void
	{
		#if android
		if (!triedGameActivitySetTextInputType)
		{
			// A project's own GameActivity from before this has no such method, and its keyboard is as it was
			triedGameActivitySetTextInputType = true;
			gameActivitySetTextInputType = JNI.createStaticMethod("org/haxe/lime/GameActivity", "setTextInputType",
				"(Ljava/lang/String;Ljava/lang/String;)V", false, true);
		}

		if (gameActivitySetTextInputType != null) gameActivitySetTextInputType((type : String), (returnKey : String));
		#elseif (ios && lime_cffi && !macro)
		if (handle != null)
		{
			var nativeType = switch (type)
			{
				case PASSWORD: 1;
				case EMAIL: 2;
				default: 0;
			}

			var nativeReturnKey = switch (returnKey)
			{
				case DONE: 1;
				case GO: 2;
				case NEXT: 3;
				case SEARCH: 4;
				case SEND: 5;
				default: 0;
			}

			NativeCFFI.lime_window_set_text_input_type(handle, nativeType, nativeReturnKey);
		}
		#end
	}

	public function setFrameRate(value:Float):Float
	{
		frameRate = (parent.application != null) ? parent.application.__setFrameRateFromWindow(value) : value;
		return frameRate;
	}

	public function setFullscreen(value:Bool):Bool
	{
		if (handle != null)
		{
			var wasFullscreen = parent.__fullscreen;

			#if (!macro && lime_cffi)
			value = NativeCFFI.lime_window_set_fullscreen(handle, value);
			parent.__width = NativeCFFI.lime_window_get_width(handle);
			parent.__height = NativeCFFI.lime_window_get_height(handle);
			parent.__x = NativeCFFI.lime_window_get_x(handle);
			parent.__y = NativeCFFI.lime_window_get_y(handle);
			#end

			// Set before the events, so their listeners read the new state
			parent.__fullscreen = value;

			if (value != wasFullscreen) __exposeFrames = 2;

			if (value && !wasFullscreen)
			{
				parent.onFullscreen.dispatch();
			}
			else if (!value && wasFullscreen)
			{
				parent.onRestore.dispatch();
			}
		}
		return value;
	}

	public function setIcon(image:Image):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			// Native code reads straight RGBA pixels that cover the whole buffer
			var buffer = NativeTrayIcon.getIconBuffer(image);
			if (buffer != null) NativeCFFI.lime_window_set_icon(handle, buffer);
			#end
		}
	}

	public function setMaximized(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_set_maximized(handle, value);
			#end
		}

		return value;
	}

	public function setMenu(menu:Menu):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			if (menu != null)
			{
				var items = NativeMenu.newItems(NativeMenu.SOURCE_WINDOW, parent.id, menu);
				var data = NativeMenu.encode(menu, items);
				menuItems = NativeCFFI.lime_window_set_menu(handle, data) ? items : null;
			}
			else
			{
				NativeCFFI.lime_window_set_menu(handle, null);
				menuItems = null;
			}

			NativeMenu.setInstalled(NativeMenu.SOURCE_WINDOW, parent.id, menuItems != null ? menu : null, menuItems);
			#end
		}
	}

	public function setMinimized(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_set_minimized(handle, value);
			#end
		}

		return value;
	}

	public function setOpacity(value:Float):Void
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_opacity(handle, value);
			#end
		}
	}

	public function setResizable(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_resizable(handle, value);

			// TODO: remove need for workaround
			NativeCFFI.lime_window_set_borderless(handle, !parent.__borderless);
			NativeCFFI.lime_window_set_borderless(handle, parent.__borderless);
			#end
		}
		return value;
	}

	public function setAppearance(value:lime.ui.WindowAppearance):Void
	{
		#if (lime_cffi && !macro)
		if (handle != null) NativeCFFI.lime_window_set_appearance(handle, switch value { case LIGHT: 1; case DARK: 2; default: 0; });
		#end
	}

	public function getAppearance():lime.ui.WindowAppearance
	{
		#if (lime_cffi && !macro)
		if (handle != null) return switch NativeCFFI.lime_window_get_appearance(handle) {
			case 1: LIGHT; case 2: DARK; default: SYSTEM;
		};
		#end
		return SYSTEM;
	}

	public function setTitle(value:String):String
	{
		if (value == null) value = "";

		if (handle != null)
		{
			#if (!macro && lime_cffi)
			return NativeCFFI.lime_window_set_title(handle, value);
			#end
		}
		return value;
	}

	public function setVisible(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_visible(handle, value);
			#end
		}
		return value;
	}

	public function setAlwaysOnTop(value:Bool):Bool
	{
		if (handle != null)
		{
			#if (!macro && lime_cffi)
			NativeCFFI.lime_window_set_always_on_top(handle, value);
			#end
		}
		return value;
	}

	public function warpMouse(x:Int, y:Int):Void
	{
		// Nothing after close(), when the handle is gone (#2573)
		#if (!macro && lime_cffi)
		if (handle != null) NativeCFFI.lime_window_warp_mouse(handle, x, y);
		#end
	}
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract MouseCursorType(Int) from Int to Int
{
	var HIDDEN = 0;
	var ARROW = 1;
	var CROSSHAIR = 2;
	var DEFAULT = 3;
	var MOVE = 4;
	var POINTER = 5;
	var RESIZE_NESW = 6;
	var RESIZE_NS = 7;
	var RESIZE_NWSE = 8;
	var RESIZE_WE = 9;
	var TEXT = 10;
	var WAIT = 11;
	var WAIT_ARROW = 12;
	var CUSTOM = 13;
	var NOT_ALLOWED = 14;
}

#if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract WindowFlags(Int)
{
	var WINDOW_FLAG_FULLSCREEN = 0x00000001;
	var WINDOW_FLAG_BORDERLESS = 0x00000002;
	var WINDOW_FLAG_RESIZABLE = 0x00000004;
	var WINDOW_FLAG_HARDWARE = 0x00000008;
	var WINDOW_FLAG_VSYNC = 0x00000010;
	var WINDOW_FLAG_HW_AA = 0x00000020;
	var WINDOW_FLAG_HW_AA_HIRES = 0x00000060;
	var WINDOW_FLAG_ALLOW_SHADERS = 0x00000080;
	var WINDOW_FLAG_REQUIRE_SHADERS = 0x00000100;
	var WINDOW_FLAG_DEPTH_BUFFER = 0x00000200;
	var WINDOW_FLAG_STENCIL_BUFFER = 0x00000400;
	var WINDOW_FLAG_ALLOW_HIGHDPI = 0x00000800;
	var WINDOW_FLAG_HIDDEN = 0x00001000;
	var WINDOW_FLAG_MINIMIZED = 0x00002000;
	var WINDOW_FLAG_MAXIMIZED = 0x00004000;
	var WINDOW_FLAG_ALWAYS_ON_TOP = 0x00008000;
	var WINDOW_FLAG_COLOR_DEPTH_32_BIT = 0x00010000;
	var WINDOW_FLAG_VULKAN = 0x00020000;
	var WINDOW_FLAG_TRANSPARENT = 0x00040000;
	var WINDOW_FLAG_SOFTWARE_OPENGL = 0x00080000;
	var WINDOW_FLAG_POSITION_X = 0x00100000;
	var WINDOW_FLAG_POSITION_Y = 0x00200000;
	var WINDOW_FLAG_KEEP_COMPOSITOR = 0x00400000;
	var WINDOW_FLAG_GLES2 = 0x00800000;
}
