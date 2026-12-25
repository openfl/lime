#include "SDLWindow.h"
#include "SDLCursor.h"
#include "SDLApplication.h"
#include "SDLDisplay.h"
#include "SDLMenu.h"
#include "SDLScreenKeyboard.h"
#include "../../graphics/opengl/OpenGL.h"
#include "../../graphics/opengl/OpenGLBindings.h"
#include "../../graphics/opengl/OpenGLShareGroups.h"
#include <utils/DataPointer.h>
#include <string.h>
#include <vector>

#ifdef LIME_VULKAN
#include <graphics/vulkan/VKRenderer.h>
#endif

#ifdef HX_WINDOWS
#include <windows.h>
#ifndef HX_WINRT
#include <commctrl.h>
#endif
#undef CreateWindow
#endif

#if defined (HX_LINUX) && !defined (RASPBERRYPI)
#include <GL/glx.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#endif

#ifdef IPHONE
#include <TargetConditionals.h>
#endif

// Desktop OpenGL can fall back to a software renderer, see LoadSoftwareOpenGL
#if (defined (HX_WINDOWS) && !defined (HX_WINRT) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)) || (defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)) || (defined (HX_LINUX) && !defined (RASPBERRYPI))
#define SOFTWARE_OPENGL
#endif


namespace lime {


	static Cursor currentCursor = DEFAULT;

	#if defined (NATIVE_TOOLKIT_SDL_ANGLE) && !defined (HX_WINRT)
	// Set once ANGLE could not give OpenGL ES 3.0, so later windows ask for 2.0
	static bool angleES2Only = false;
	#endif

	#if defined (HX_ANDROID)
	// Android gives OpenGL ES 3.0 where the GPU has it, and 2.0 on older GPUs, or where the application was built
	// with gles2 (#1038, #1039)
	static bool androidES2Only = false;
	#endif

	SDL_Cursor* SDLCursor::arrowCursor = 0;
	SDL_Cursor* SDLCursor::crosshairCursor = 0;
	SDL_Cursor* SDLCursor::customCursor = 0;
	SDL_Cursor* SDLCursor::moveCursor = 0;
	SDL_Cursor* SDLCursor::notAllowedCursor = 0;
	SDL_Cursor* SDLCursor::pointerCursor = 0;
	SDL_Cursor* SDLCursor::resizeNESWCursor = 0;
	SDL_Cursor* SDLCursor::resizeNSCursor = 0;
	SDL_Cursor* SDLCursor::resizeNWSECursor = 0;
	SDL_Cursor* SDLCursor::resizeWECursor = 0;
	SDL_Cursor* SDLCursor::textCursor = 0;
	SDL_Cursor* SDLCursor::waitCursor = 0;
	SDL_Cursor* SDLCursor::waitArrowCursor = 0;

#if defined (HX_LINUX) && !defined (RASPBERRYPI)
	// Asks SDL for a 32-bit visual, which a compositor blends by its alpha, for
	// the next window. Returns whether it set the hint, which is then reset, so
	// that later windows are not made transparent too.
	static bool SetTransparentX11VisualHint (int flags) {

		bool set = false;

		#ifdef SDL_HINT_VIDEO_X11_WINDOW_VISUALID
		const char* existingVisualID = SDL_GetHint (SDL_HINT_VIDEO_X11_WINDOW_VISUALID);
		if (existingVisualID && existingVisualID[0] != '\0') return false;

		const char* videoDriver = SDL_GetHint (SDL_HINT_VIDEO_DRIVER);
		if (videoDriver && videoDriver[0] != '\0' && SDL_strcmp (videoDriver, "x11") != 0) return false;

		SDL_SharedObject* x11 = SDL_LoadObject ("libX11.so.6");
		if (!x11) return false;

		SDL_SharedObject* gl = SDL_LoadObject ("libGL.so.1");
		if (!gl) {

			SDL_UnloadObject (x11);
			return false;

		}

		typedef Display* (*XOpenDisplayFunction) (const char*);
		typedef int (*XCloseDisplayFunction) (Display*);
		typedef int (*XDefaultScreenFunction) (Display*);
		typedef int (*XFreeFunction) (void*);
		typedef GLXFBConfig* (*glXChooseFBConfigFunction) (Display*, int, const int*, int*);
		typedef XVisualInfo* (*glXGetVisualFromFBConfigFunction) (Display*, GLXFBConfig);

		XOpenDisplayFunction limeXOpenDisplay = (XOpenDisplayFunction)SDL_LoadFunction (x11, "XOpenDisplay");
		XCloseDisplayFunction limeXCloseDisplay = (XCloseDisplayFunction)SDL_LoadFunction (x11, "XCloseDisplay");
		XDefaultScreenFunction limeXDefaultScreen = (XDefaultScreenFunction)SDL_LoadFunction (x11, "XDefaultScreen");
		XFreeFunction limeXFree = (XFreeFunction)SDL_LoadFunction (x11, "XFree");
		glXChooseFBConfigFunction limeGlXChooseFBConfig = (glXChooseFBConfigFunction)SDL_LoadFunction (gl, "glXChooseFBConfig");
		glXGetVisualFromFBConfigFunction limeGlXGetVisualFromFBConfig = (glXGetVisualFromFBConfigFunction)SDL_LoadFunction (gl, "glXGetVisualFromFBConfig");

		if (limeXOpenDisplay && limeXCloseDisplay && limeXDefaultScreen && limeXFree && limeGlXChooseFBConfig && limeGlXGetVisualFromFBConfig) {

			Display* display = limeXOpenDisplay (NULL);
			if (display) {

				int attribs[64];
				int i = 0;
				attribs[i++] = GLX_X_RENDERABLE;
				attribs[i++] = True;
				attribs[i++] = GLX_DRAWABLE_TYPE;
				attribs[i++] = GLX_WINDOW_BIT;
				attribs[i++] = GLX_RENDER_TYPE;
				attribs[i++] = GLX_RGBA_BIT;
				attribs[i++] = GLX_X_VISUAL_TYPE;
				attribs[i++] = GLX_TRUE_COLOR;
				attribs[i++] = GLX_RED_SIZE;
				attribs[i++] = 8;
				attribs[i++] = GLX_GREEN_SIZE;
				attribs[i++] = 8;
				attribs[i++] = GLX_BLUE_SIZE;
				attribs[i++] = 8;
				attribs[i++] = GLX_ALPHA_SIZE;
				attribs[i++] = 8;

				if (flags & WINDOW_FLAG_DEPTH_BUFFER) {

					attribs[i++] = GLX_DEPTH_SIZE;
					attribs[i++] = 24;

				}

				if (flags & WINDOW_FLAG_STENCIL_BUFFER) {

					attribs[i++] = GLX_STENCIL_SIZE;
					attribs[i++] = 8;

				}

				if (flags & WINDOW_FLAG_HW_AA_HIRES) {

					attribs[i++] = GLX_SAMPLE_BUFFERS;
					attribs[i++] = 1;
					attribs[i++] = GLX_SAMPLES;
					attribs[i++] = 4;

				} else if (flags & WINDOW_FLAG_HW_AA) {

					attribs[i++] = GLX_SAMPLE_BUFFERS;
					attribs[i++] = 1;
					attribs[i++] = GLX_SAMPLES;
					attribs[i++] = 2;

				}

				attribs[i++] = None;

				int fbcount = 0;
				GLXFBConfig* configs = limeGlXChooseFBConfig (display, limeXDefaultScreen (display), attribs, &fbcount);
				if (configs) {

					for (int config = 0; config < fbcount; config++) {

						XVisualInfo* visualInfo = limeGlXGetVisualFromFBConfig (display, configs[config]);
						if (visualInfo) {

							if (visualInfo->depth == 32) {

								char visualID[32];
								SDL_snprintf (visualID, sizeof (visualID), "0x%lx", (unsigned long)visualInfo->visualid);
								set = SDL_SetHint (SDL_HINT_VIDEO_X11_WINDOW_VISUALID, visualID);
								limeXFree (visualInfo);
								break;

							}

							limeXFree (visualInfo);

						}

					}

					limeXFree (configs);

				}

				limeXCloseDisplay (display);

			}

		}

		SDL_UnloadObject (gl);
		SDL_UnloadObject (x11);
		#endif

		return set;

	}
#endif

#if defined (HX_WINDOWS) && !defined (HX_WINRT)
	static HWND GetWin32Window (SDL_Window* sdlWindow) {

		return (HWND)SDL_GetPointerProperty (SDL_GetWindowProperties (sdlWindow), SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL);

	}

	static const UINT_PTR LIME_SDL_RESIZE_SUBCLASS_ID = 1;
	// Outside the documented WM_MOUSEMOVE key/button bits. Never reaches SDL.
	static const WPARAM LIME_SDL_CAPTION_WAKE_TAG = (WPARAM)0x4C490000;
	static const wchar_t* LIME_SDL_IN_SIZE_MOVE_PROP = L"LimeSDL.InSizeMove";
	static const wchar_t* LIME_SDL_WINDOW_ID_PROP = L"LimeSDL.WindowID";
	static const wchar_t* LIME_SDL_LAST_RESIZE_WIDTH_PROP = L"LimeSDL.LastResizeWidth";
	static const wchar_t* LIME_SDL_LAST_RESIZE_HEIGHT_PROP = L"LimeSDL.LastResizeHeight";

	static bool ShouldQueueLiveResizeEvent (HWND hwnd, int width, int height) {

		if (width < 1 || height < 1) return false;

		int lastWidth = (int)(INT_PTR)GetPropW (hwnd, LIME_SDL_LAST_RESIZE_WIDTH_PROP);
		int lastHeight = (int)(INT_PTR)GetPropW (hwnd, LIME_SDL_LAST_RESIZE_HEIGHT_PROP);
		if (width == lastWidth && height == lastHeight) return false;

		SetPropW (hwnd, LIME_SDL_LAST_RESIZE_WIDTH_PROP, (HANDLE)(INT_PTR)width);
		SetPropW (hwnd, LIME_SDL_LAST_RESIZE_HEIGHT_PROP, (HANDLE)(INT_PTR)height);
		return true;

	}

	static void PushLiveResizeEvent (HWND hwnd, int width, int height) {

		// WM_SIZE gives the client size in pixels, as SDL's own event does. The application reads the size in points
		// as it takes either
		if (!ShouldQueueLiveResizeEvent (hwnd, width, height)) return;

		Uint32 windowID = (Uint32)(UINT_PTR)GetPropW (hwnd, LIME_SDL_WINDOW_ID_PROP);
		if (!windowID) return;

		SDL_Event event;
		SDL_zero (event);
		event.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED;
		event.window.windowID = windowID;
		event.window.data1 = width;
		event.window.data2 = height;
		SDL_PushEvent (&event);

	}

	static void ClearResizeEventProperties (HWND hwnd) {

		if (RemovePropW (hwnd, LIME_SDL_IN_SIZE_MOVE_PROP)) SDLApplication::ExitNativeModalLoop ();
		RemovePropW (hwnd, LIME_SDL_WINDOW_ID_PROP);
		RemovePropW (hwnd, LIME_SDL_LAST_RESIZE_WIDTH_PROP);
		RemovePropW (hwnd, LIME_SDL_LAST_RESIZE_HEIGHT_PROP);
	}

	static LRESULT CALLBACK LimeResizeWndProc (HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam, UINT_PTR subclassID, DWORD_PTR referenceData) {

		if (message == WM_MOUSEMOVE && wParam == LIME_SDL_CAPTION_WAKE_TAG && lParam == 0) {

			// This message only wakes Windows' pre-drag mouse wait. Do not turn
			// it into game input or move the application's remembered pointer.
			return 0;

		} else if (message == WM_NCLBUTTONDOWN && wParam == HTCAPTION) {

			// DefWindowProc otherwise waits about 500 ms for caption drag intent
			// before WM_ENTERSIZEMOVE, where SDL's modal timer finally starts.
			// A posted zero-position move wakes that wait. Tag our message so
			// the existing window chain never interprets it as physical input.
			PostMessageW (hwnd, WM_MOUSEMOVE, LIME_SDL_CAPTION_WAKE_TAG, 0);

		} else if (message == WM_ENTERSIZEMOVE) {

			if (!GetPropW (hwnd, LIME_SDL_IN_SIZE_MOVE_PROP) && SetPropW (hwnd, LIME_SDL_IN_SIZE_MOVE_PROP, (HANDLE)1))
				SDLApplication::EnterNativeModalLoop ();

		} else if (message == WM_EXITSIZEMOVE) {

			if (RemovePropW (hwnd, LIME_SDL_IN_SIZE_MOVE_PROP)) SDLApplication::ExitNativeModalLoop ();

		} else if (message == WM_SIZE) {

			if (wParam != SIZE_MINIMIZED) {

				// Every size the window really takes, unthrottled. Not WM_SIZING's: that is a size Windows only proposes,
				// and laying out and drawing at it, before the window has it, draws a frame the window then stretches.
				PushLiveResizeEvent (hwnd, LOWORD (lParam), HIWORD (lParam));

			}

		}

		if (message == WM_NCDESTROY) {
			RemoveWindowSubclass (hwnd, LimeResizeWndProc, subclassID);
			ClearResizeEventProperties (hwnd);
		}

		LRESULT result = DefSubclassProc (hwnd, message, wParam, lParam);

		// A frame the window's events asked for while the application waits or Windows resizes it, drawn
		// now that SDL has queued them and let go of its event lock
		SDLApplication::RunPendingModalFrame ();
		return result;

	}

	static void InstallResizeEventHook (SDL_Window* sdlWindow) {

		if (!sdlWindow) return;

		HWND hwnd = GetWin32Window (sdlWindow);
		if (!hwnd) return;
		DWORD_PTR data;
		if (GetWindowSubclass (hwnd, LimeResizeWndProc, LIME_SDL_RESIZE_SUBCLASS_ID, &data)) return;
		if (!SetPropW (hwnd, LIME_SDL_WINDOW_ID_PROP, (HANDLE)(UINT_PTR)SDL_GetWindowID (sdlWindow))) return;
		if (!SetWindowSubclass (hwnd, LimeResizeWndProc, LIME_SDL_RESIZE_SUBCLASS_ID, 0))
			ClearResizeEventProperties (hwnd);

	}

	static void RestoreResizeEventHook (SDL_Window* sdlWindow) {

		if (!sdlWindow) return;

		HWND hwnd = GetWin32Window (sdlWindow);
		if (!hwnd) return;

		if (RemoveWindowSubclass (hwnd, LimeResizeWndProc, LIME_SDL_RESIZE_SUBCLASS_ID))
			ClearResizeEventProperties (hwnd);

	}

	static bool EnableTransparentWindow (SDL_Window* sdlWindow) {

		if (!sdlWindow) return false;

		HWND hwnd = GetWin32Window (sdlWindow);
		if (!hwnd) return false;

		typedef struct {
			int leftWidth;
			int rightWidth;
			int topHeight;
			int bottomHeight;
		} DwmMargins;
		typedef HRESULT (WINAPI *DwmExtendFrameIntoClientAreaFunc) (HWND hwnd, const DwmMargins* margins);

		HMODULE dwmapi = LoadLibraryW (L"dwmapi.dll");
		if (!dwmapi) return false;

		DwmExtendFrameIntoClientAreaFunc extendFrame = (DwmExtendFrameIntoClientAreaFunc)GetProcAddress (dwmapi, "DwmExtendFrameIntoClientArea");
		bool enabled = false;

		if (extendFrame) {

			DwmMargins margins = { -1, -1, -1, -1 };
			enabled = SUCCEEDED (extendFrame (hwnd, &margins));

		}

		FreeLibrary (dwmapi);
		return enabled;

	}

	// The window keeps this icon, and destroys it as it is replaced or closed, where SDL 2 left
	// each one, with its USER and GDI objects, until none could be made (#2730)
	static HICON CreateWindowIcon (SDL_Surface* surface) {

		SDL_Surface* icon = SDL_ConvertSurface (surface, SDL_PIXELFORMAT_ARGB8888);
		if (!icon) return NULL;

		int rowLength = icon->w * 4;
		int maskLength = ((icon->w + 31) / 32) * 4 * icon->h;
		int iconLength = sizeof (BITMAPINFOHEADER) + rowLength * icon->h + maskLength;
		BYTE* iconData = (BYTE*)SDL_calloc (1, iconLength);

		if (!iconData) {

			SDL_DestroySurface (icon);
			return NULL;

		}

		BITMAPINFOHEADER* header = (BITMAPINFOHEADER*)iconData;
		header->biSize = sizeof (BITMAPINFOHEADER);
		header->biWidth = icon->w;
		header->biHeight = icon->h * 2;
		header->biPlanes = 1;
		header->biBitCount = 32;
		header->biCompression = BI_RGB;
		header->biSizeImage = rowLength * icon->h;

		// The rows go bottom up, and the mask, which the alpha takes the place of, is all set
		BYTE* data = iconData + sizeof (BITMAPINFOHEADER);

		for (int y = icon->h - 1; y >= 0; y--) {

			memcpy (data, (Uint8*)icon->pixels + y * icon->pitch, rowLength);
			data += rowLength;

		}

		memset (data, 0xFF, maskLength);

		// Not CreateIconFromResource, as SDL calls, which makes a shared icon that DestroyIcon leaves.
		// At its own size, where SDL scaled it to the system's
		HICON result = ::CreateIconFromResourceEx (iconData, iconLength, TRUE, 0x00030000, 0, 0, LR_DEFAULTCOLOR);

		SDL_free (iconData);
		SDL_DestroySurface (icon);
		return result;

	}

	static void SetExecutableIcon (SDL_Window* sdlWindow) {

		HINSTANCE handle = ::GetModuleHandle (nullptr);
		HICON icon = ::LoadIcon (handle, MAKEINTRESOURCE (1));

		if (icon != nullptr) {

			HWND hwnd = GetWin32Window (sdlWindow);

			if (hwnd) {

				#ifdef _WIN64
				::SetClassLongPtr (hwnd, GCLP_HICON, reinterpret_cast<LONG_PTR>(icon));
				#else
				::SetClassLong (hwnd, GCL_HICON, reinterpret_cast<LONG>(icon));
				#endif

			}

		}

	}
#endif

#ifdef HX_MACOS
	bool EnableTransparentWindow (SDL_Window* sdlWindow);
	void EnableTransparentOpenGLSurface ();
#else
	static void EnableTransparentOpenGLSurface () {}
#endif

#if defined (HX_LINUX) && !defined (RASPBERRYPI)
	// Whether the window has a 32-bit visual, which a compositor blends by its
	// alpha. Its visual is chosen when it is created, see SetTransparentX11VisualHint.
	static bool HasTransparentX11Visual (SDL_Window* sdlWindow) {

		if (!sdlWindow) return false;

		SDL_PropertiesID properties = SDL_GetWindowProperties (sdlWindow);
		Display* display = (Display*)SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_X11_DISPLAY_POINTER, NULL);
		::Window window = (::Window)SDL_GetNumberProperty (properties, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0);
		if (!display || !window) return false;

		SDL_SharedObject* x11 = SDL_LoadObject ("libX11.so.6");
		if (!x11) return false;

		typedef Status (*XGetWindowAttributesFunction) (Display*, ::Window, XWindowAttributes*);
		XGetWindowAttributesFunction limeXGetWindowAttributes = (XGetWindowAttributesFunction)SDL_LoadFunction (x11, "XGetWindowAttributes");

		XWindowAttributes attributes;
		bool transparent = limeXGetWindowAttributes && limeXGetWindowAttributes (display, window, &attributes) && attributes.depth == 32;

		SDL_UnloadObject (x11);
		return transparent;

	}

	static bool EnableTransparentWindow (SDL_Window* sdlWindow) {

		return HasTransparentX11Visual (sdlWindow);

	}
#elif !defined (HX_WINDOWS) || defined (HX_WINRT)
	#ifndef HX_MACOS
	static bool EnableTransparentWindow (SDL_Window* sdlWindow) { return false; }
	#endif
#endif


#ifdef LIME_VULKAN
	// SDL looks for the Vulkan library by name, which on macOS finds one installed on the system, but not the
	// MoltenVK that a Vulkan application carries in its bundle's Frameworks folder, so that one is opened by its path.
	// SDL_VULKAN_LIBRARY still names another. On iOS, the MoltenVK framework is linked into the application, where
	// SDL finds it by itself
	static bool LoadVulkanLibrary () {

		// MoltenVK's descriptor sets in Metal argument buffers don't work on the iOS simulator (KhronosGroup/MoltenVK#2285):
		// writing an image to one took down the simulator's Metal service, and the application with it. There they bind
		// their resources one at a time instead, unless the environment already sets MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS.
		// MoltenVK reads its settings at the first Vulkan call, which SDL makes as it loads the library
		#if defined (IPHONE) && TARGET_OS_SIMULATOR
		SDL_setenv_unsafe ("MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS", "0", 0);
		#endif

		#ifdef HX_MACOS
		if (!SDL_getenv ("SDL_VULKAN_LIBRARY") && SDL_Vulkan_LoadLibrary ("@executable_path/../Frameworks/libMoltenVK.dylib")) {

			return true;

		}
		#endif

		return SDL_Vulkan_LoadLibrary (NULL);

	}
#endif

	// LIME_TEST_FAIL_OPENGL_WINDOWS=<n> makes the first n tries at an OpenGL window fail before SDL makes them, so the
	// unit tests can run the fallbacks that a driver refusing a pixel format, or a system without OpenGL, leads to. It
	// is read in release builds too, as LIME_SOFTWARE_GL is, and is meant for the tests only. The software OpenGL
	// retries call MakeSDLWindow themselves, so this can refuse at most the first try and the basic format's, which
	// is what lets -Dsoftware-gl reach its fallback: keep them off this function
	static int testFailedOpenGLWindows = 0;

	// SDL_CreateWindow with a position, in the pixels SDL 3 has on Windows and in points elsewhere
	static SDL_Window* MakeSDLWindow (const char* title, int x, int y, int width, int height, SDL_WindowFlags flags) {

		SDL_PropertiesID properties = SDL_CreateProperties ();
		if (!properties) return NULL;

		if (title && title[0] != '\0') SDL_SetStringProperty (properties, SDL_PROP_WINDOW_CREATE_TITLE_STRING, title);
		SDL_SetNumberProperty (properties, SDL_PROP_WINDOW_CREATE_X_NUMBER, x);
		SDL_SetNumberProperty (properties, SDL_PROP_WINDOW_CREATE_Y_NUMBER, y);
		SDL_SetNumberProperty (properties, SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, width);
		SDL_SetNumberProperty (properties, SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, height);
		SDL_SetNumberProperty (properties, SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, (Sint64)flags);

		SDL_Window* window = SDL_CreateWindowWithProperties (properties);
		SDL_DestroyProperties (properties);
		return window;

	}

	static SDL_Window* CreateSDLWindow (const char* title, int x, int y, int width, int height, SDL_WindowFlags flags) {

		if (flags & SDL_WINDOW_OPENGL) {

			const char* fail = SDL_getenv ("LIME_TEST_FAIL_OPENGL_WINDOWS");

			if (fail && testFailedOpenGLWindows < SDL_atoi (fail)) {

				testFailedOpenGLWindows++;
				SDL_SetError ("Refused for LIME_TEST_FAIL_OPENGL_WINDOWS");
				return NULL;

			}

		}

		return MakeSDLWindow (title, x, y, width, height, flags);

	}


#ifdef SOFTWARE_OPENGL
	// The first OpenGL window settles whether OpenGL is drawn in software, and later
	// windows share its library
	static bool softwareOpenGLChecked = false;
	static bool softwareOpenGLLoaded = false;

	// LIME_SOFTWARE_GL=1 skips the GPU, to test as a machine without one would run
	static bool IsSoftwareOpenGLForced () {

		const char* value = SDL_getenv ("LIME_SOFTWARE_GL");
		return value && value[0] != '\0' && SDL_strcmp (value, "0") != 0;

	}

	// Readies the next OpenGL context for a software renderer: Mesa's llvmpipe on
	// Windows and Linux, and Apple's software renderer on macOS
	static bool LoadSoftwareOpenGL () {

		if (softwareOpenGLLoaded) return true;

		#if defined (HX_WINDOWS)
		// Mesa is kept in a folder of its own, as beside the executable Windows would
		// load its opengl32.dll in place of the system's, even with a GPU
		const char* basePath = SDL_GetBasePath ();
		if (!basePath) return false;

		char* galliumPath = NULL;
		char* openGLPath = NULL;
		SDL_asprintf (&galliumPath, "%smesa\\libgallium_wgl.dll", basePath);
		SDL_asprintf (&openGLPath, "%smesa\\opengl32.dll", basePath);

		// Mesa would choose its D3D12 driver, which draws on the GPU, where it can
		if (!SDL_getenv ("GALLIUM_DRIVER")) {

			SDL_setenv_unsafe ("GALLIUM_DRIVER", "llvmpipe", 1);

		}

		// Mesa's opengl32.dll finds its driver from another folder only once it is loaded
		SDL_SharedObject* gallium = galliumPath ? SDL_LoadObject (galliumPath) : NULL;
		bool loaded = gallium && openGLPath && SDL_GL_LoadLibrary (openGLPath);

		if (!loaded) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "Mesa could not be loaded for software OpenGL: %s", SDL_GetError ());
			if (gallium) SDL_UnloadObject (gallium);

		}

		SDL_free (galliumPath);
		SDL_free (openGLPath);
		if (!loaded) return false;

		OpenGLBindings::Reload ();
		#elif defined (HX_MACOS)
		SDL_GL_SetAttribute (SDL_GL_ACCELERATED_VISUAL, 0);
		#else
		// Mesa and GLVND read these as SDL's display first uses GLX, see ProbeX11HardwareOpenGL
		SDL_setenv_unsafe ("LIBGL_ALWAYS_SOFTWARE", "1", 1);
		SDL_setenv_unsafe ("__GLX_VENDOR_LIBRARY_NAME", "mesa", 1);
		#endif

		softwareOpenGLLoaded = true;
		return true;

	}

	#if defined (HX_LINUX)
	static int IgnoreX11Error (Display* display, XErrorEvent* event) { return 0; }

	// Mesa and GLVND choose a display's renderer once, as it first uses GLX, so SDL's
	// display could not be asked for software after it failed on the GPU. A display of
	// its own tries the GPU first instead
	// 1 where X11 has a hardware OpenGL, 0 where it has only software, and -1
	// where that can't be told, without X11 or its libraries
	static int ProbeX11HardwareOpenGL () {

		int hardware = -1;

		SDL_SharedObject* x11 = SDL_LoadObject ("libX11.so.6");
		if (!x11) return -1;

		SDL_SharedObject* gl = SDL_LoadObject ("libGL.so.1");
		if (!gl) {

			SDL_UnloadObject (x11);
			return -1;

		}

		typedef Display* (*XOpenDisplayFunction) (const char*);
		typedef int (*XCloseDisplayFunction) (Display*);
		typedef int (*XDefaultScreenFunction) (Display*);
		typedef int (*XFreeFunction) (void*);
		typedef int (*XSyncFunction) (Display*, Bool);
		typedef XErrorHandler (*XSetErrorHandlerFunction) (XErrorHandler);
		typedef GLXFBConfig* (*glXChooseFBConfigFunction) (Display*, int, const int*, int*);
		typedef GLXPbuffer (*glXCreatePbufferFunction) (Display*, GLXFBConfig, const int*);
		typedef void (*glXDestroyPbufferFunction) (Display*, GLXPbuffer);
		typedef GLXContext (*glXCreateNewContextFunction) (Display*, GLXFBConfig, int, GLXContext, Bool);
		typedef void (*glXDestroyContextFunction) (Display*, GLXContext);
		typedef Bool (*glXMakeContextCurrentFunction) (Display*, GLXDrawable, GLXDrawable, GLXContext);
		typedef const GLubyte* (*glGetStringFunction) (GLenum);

		XOpenDisplayFunction limeXOpenDisplay = (XOpenDisplayFunction)SDL_LoadFunction (x11, "XOpenDisplay");
		XCloseDisplayFunction limeXCloseDisplay = (XCloseDisplayFunction)SDL_LoadFunction (x11, "XCloseDisplay");
		XDefaultScreenFunction limeXDefaultScreen = (XDefaultScreenFunction)SDL_LoadFunction (x11, "XDefaultScreen");
		XFreeFunction limeXFree = (XFreeFunction)SDL_LoadFunction (x11, "XFree");
		XSyncFunction limeXSync = (XSyncFunction)SDL_LoadFunction (x11, "XSync");
		XSetErrorHandlerFunction limeXSetErrorHandler = (XSetErrorHandlerFunction)SDL_LoadFunction (x11, "XSetErrorHandler");
		glXChooseFBConfigFunction limeGlXChooseFBConfig = (glXChooseFBConfigFunction)SDL_LoadFunction (gl, "glXChooseFBConfig");
		glXCreatePbufferFunction limeGlXCreatePbuffer = (glXCreatePbufferFunction)SDL_LoadFunction (gl, "glXCreatePbuffer");
		glXDestroyPbufferFunction limeGlXDestroyPbuffer = (glXDestroyPbufferFunction)SDL_LoadFunction (gl, "glXDestroyPbuffer");
		glXCreateNewContextFunction limeGlXCreateNewContext = (glXCreateNewContextFunction)SDL_LoadFunction (gl, "glXCreateNewContext");
		glXDestroyContextFunction limeGlXDestroyContext = (glXDestroyContextFunction)SDL_LoadFunction (gl, "glXDestroyContext");
		glXMakeContextCurrentFunction limeGlXMakeContextCurrent = (glXMakeContextCurrentFunction)SDL_LoadFunction (gl, "glXMakeContextCurrent");
		glGetStringFunction limeGlGetString = (glGetStringFunction)SDL_LoadFunction (gl, "glGetString");

		Display* display = NULL;

		if (limeXOpenDisplay && limeXCloseDisplay && limeXDefaultScreen && limeXFree && limeXSync && limeXSetErrorHandler && limeGlXChooseFBConfig && limeGlXCreatePbuffer && limeGlXDestroyPbuffer && limeGlXCreateNewContext && limeGlXDestroyContext && limeGlXMakeContextCurrent && limeGlGetString) {

			display = limeXOpenDisplay (NULL);

		}

		if (display) {

			hardware = 0;

			// A failed request would otherwise end the process
			XErrorHandler previousHandler = limeXSetErrorHandler (IgnoreX11Error);

			int attribs[] = { GLX_DRAWABLE_TYPE, GLX_PBUFFER_BIT, GLX_RENDER_TYPE, GLX_RGBA_BIT, None };
			int fbcount = 0;
			GLXFBConfig* configs = limeGlXChooseFBConfig (display, limeXDefaultScreen (display), attribs, &fbcount);

			if (configs && fbcount > 0) {

				int pbufferAttribs[] = { GLX_PBUFFER_WIDTH, 1, GLX_PBUFFER_HEIGHT, 1, None };
				GLXPbuffer pbuffer = limeGlXCreatePbuffer (display, configs[0], pbufferAttribs);
				GLXContext context = limeGlXCreateNewContext (display, configs[0], GLX_RGBA_TYPE, NULL, True);

				if (pbuffer && context && limeGlXMakeContextCurrent (display, pbuffer, pbuffer, context)) {

					const char* version = (const char*)limeGlGetString (GL_VERSION);
					float versionScan = 0;
					hardware = (version && sscanf (version, "%f", &versionScan) == 1 && versionScan >= 2) ? 1 : 0;

					limeGlXMakeContextCurrent (display, None, None, NULL);

				}

				if (context) limeGlXDestroyContext (display, context);
				if (pbuffer) limeGlXDestroyPbuffer (display, pbuffer);

			}

			if (configs) limeXFree (configs);

			limeXSync (display, False);
			limeXSetErrorHandler (previousHandler);
			limeXCloseDisplay (display);

		}

		SDL_UnloadObject (gl);
		SDL_UnloadObject (x11);

		return hardware;

	}
	#endif
#endif

	SDLWindow::SDLWindow (Application* application, int width, int height, int flags, const char* title, int x, int y, int display) {

		// Centered on the display asked for, where no position is given, and a fullscreen window fills that display. A
		// position given is on the whole desktop.
		SDL_DisplayID displayID = SDLDisplay::GetID (display);
		if (displayID == 0) displayID = SDL_GetPrimaryDisplay ();
		int windowX = (flags & WINDOW_FLAG_POSITION_X) ? x : (int)SDL_WINDOWPOS_UNDEFINED_DISPLAY (displayID);
		int windowY = (flags & WINDOW_FLAG_POSITION_Y) ? y : (int)SDL_WINDOWPOS_UNDEFINED_DISPLAY (displayID);

		#if (defined (HX_WINDOWS) && !defined (HX_WINRT)) || defined (HX_MACOS)
		// On the whole display, as SDL 2 centered a window, where SDL 3 leaves out the taskbar or the Dock. The sizes
		// become SDL's here, in pixels on Windows, for the display the window opens on
		SDL_Rect displayBounds;

		if (!(flags & (WINDOW_FLAG_POSITION_X | WINDOW_FLAG_POSITION_Y))) {

			int dpi = SDLDisplay::GetDPI (displayID);
			width = SDLDisplay::ToPixels (width, dpi);
			height = SDLDisplay::ToPixels (height, dpi);

			if (SDL_GetDisplayBounds (displayID, &displayBounds)) {

				windowX = displayBounds.x + (displayBounds.w - width) / 2;
				windowY = displayBounds.y + (displayBounds.h - height) / 2;

			}

		} else if (SDLDisplay::GetBounds (displayID, &displayBounds)) {

			if (!(flags & WINDOW_FLAG_POSITION_X)) windowX = displayBounds.x + (displayBounds.w - width) / 2;
			if (!(flags & WINDOW_FLAG_POSITION_Y)) windowY = displayBounds.y + (displayBounds.h - height) / 2;

			int dpi = SDLDisplay::PositionToPixels (&windowX, &windowY);
			width = SDLDisplay::ToPixels (width, dpi);
			height = SDLDisplay::ToPixels (height, dpi);

		}
		#endif

		activeSwapInterval = 0;
		requestedVSyncMode = (flags & WINDOW_FLAG_VSYNC) ? 1 : 0;
		windowIcon = 0;
		sdlTexture = 0;
		sdlRenderer = 0;
		context = 0;
		transparent = false;
		useVulkan = (flags & WINDOW_FLAG_VULKAN) != 0;

		#ifdef LIME_VULKAN
		bool heldVulkanLibrary = false;
		#endif

		if (useVulkan) {

			// Without Vulkan in this build, or a Vulkan loader on this system, the window is made for
			// OpenGL instead, as no window could be made for Vulkan. The library stays open until the window
			// is made, as SDL would otherwise open it again by name, which misses one opened by its path
			#ifdef LIME_VULKAN
			bool available = LoadVulkanLibrary ();
			heldVulkanLibrary = available;
			#else
			bool available = false;
			#endif

			if (!available) {

				SDL_LogWarn (SDL_LOG_CATEGORY_RENDER, "Vulkan is not available, so the window uses OpenGL");
				useVulkan = false;
				flags &= ~WINDOW_FLAG_VULKAN;

			}

		}

		contextWidth = 0;
		contextHeight = 0;

		currentApplication = application;
		this->flags = flags;

		// The first window is titled for the application, which Linux names it by
		// as it keeps the screen awake, unless SDL_APP_NAME says otherwise
		if (title && title[0] != '\0' && !SDL_GetHint (SDL_HINT_APP_NAME)) {

			SDL_SetHint (SDL_HINT_APP_NAME, title);

		}

		SDL_WindowFlags sdlWindowFlags = 0;

		#ifdef SOFTWARE_OPENGL
		bool retrySoftwareOpenGL = false;
		#endif

		if (flags & WINDOW_FLAG_FULLSCREEN) sdlWindowFlags |= SDL_WINDOW_FULLSCREEN;
		if (flags & WINDOW_FLAG_RESIZABLE) sdlWindowFlags |= SDL_WINDOW_RESIZABLE;
		if (flags & WINDOW_FLAG_BORDERLESS) sdlWindowFlags |= SDL_WINDOW_BORDERLESS;
		if (flags & WINDOW_FLAG_HIDDEN) sdlWindowFlags |= SDL_WINDOW_HIDDEN;
		if (flags & WINDOW_FLAG_MINIMIZED) sdlWindowFlags |= SDL_WINDOW_MINIMIZED;
		if (flags & WINDOW_FLAG_MAXIMIZED) sdlWindowFlags |= SDL_WINDOW_MAXIMIZED;

		#ifndef EMSCRIPTEN
		if (flags & WINDOW_FLAG_ALWAYS_ON_TOP) sdlWindowFlags |= SDL_WINDOW_ALWAYS_ON_TOP;
		#endif

		#if !defined(EMSCRIPTEN) && !defined(LIME_SWITCH)
		SDL_SetHint (SDL_HINT_ANDROID_TRAP_BACK_BUTTON, "0");
		SDL_SetHint (SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH, "1");
		SDL_SetHint (SDL_HINT_MOUSE_TOUCH_EVENTS, "0");
		SDL_SetHint (SDL_HINT_TOUCH_MOUSE_EVENTS, "1");
		#endif

		if (flags & WINDOW_FLAG_TRANSPARENT) {

			// X11 and Wayland need to know as the window is made. Windows and macOS make it transparent afterwards
			#if defined (HX_LINUX) && !defined (RASPBERRYPI)
			if (!useVulkan) sdlWindowFlags |= SDL_WINDOW_TRANSPARENT;
			#endif

		}

		// SDL asks an X11 compositor to bypass each window, which KWin takes as a
		// request to stop compositing the whole desktop while the window is open. A
		// transparent window needs the compositor, and lime-keep-compositor keeps it
		// for every window.
		#ifdef SDL_HINT_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR
		bool keepCompositor = (flags & (WINDOW_FLAG_TRANSPARENT | WINDOW_FLAG_KEEP_COMPOSITOR)) != 0;

		if (keepCompositor) {

			SDL_SetHint (SDL_HINT_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR, "0");

		}
		#endif

		if (flags & WINDOW_FLAG_HARDWARE) {

			if (useVulkan) {

				sdlWindowFlags |= SDL_WINDOW_VULKAN;

			} else {

				sdlWindowFlags |= SDL_WINDOW_OPENGL;

			}

			if (flags & WINDOW_FLAG_ALLOW_HIGHDPI) {

				sdlWindowFlags |= SDL_WINDOW_HIGH_PIXEL_DENSITY;

			}

			if (!useVulkan) {

				#if defined (NATIVE_TOOLKIT_SDL_ANGLE)
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
				#ifdef HX_WINRT
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 2);
				#else
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, angleES2Only ? 2 : 3);
				#endif
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MINOR_VERSION, 0);
				#ifdef HX_WINDOWS
				SDL_SetHint (SDL_HINT_VIDEO_WIN_D3DCOMPILER, "d3dcompiler_47.dll");
				#endif
				#ifdef HX_MACOS
				// SDL opens ANGLE's libraries by name, which doesn't reach the bundle's
				// Frameworks folder that the tools copy them into. Paths set before stay.
				SDL_setenv_unsafe ("SDL_VIDEO_EGL_DRIVER", "@executable_path/../Frameworks/libEGL.dylib", 0);
				SDL_setenv_unsafe ("SDL_VIDEO_GL_DRIVER", "@executable_path/../Frameworks/libGLESv2.dylib", 0);
				#endif
				#endif

				#if defined (RASPBERRYPI)
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 2);
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MINOR_VERSION, 0);
				SDL_SetHint (SDL_HINT_RENDER_DRIVER, "opengles2");
				#endif

				#if defined (IPHONE) || defined (APPLETV)
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 3);
				#endif

				#if defined (HX_ANDROID)
				// SDL asks for OpenGL ES 2.0, which a driver may give as 2.0, without the 3.0 calls Lime has
				if (flags & WINDOW_FLAG_GLES2) androidES2Only = true;
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, androidES2Only ? 2 : 3);
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MINOR_VERSION, 0);
				#endif

				// Each attribute is set for every window, SDL's default where the
				// window's flags don't ask for more, as SDL keeps them for the
				// process and a window took the last one's samples and stencil (#2586)
				SDL_GL_SetAttribute (SDL_GL_DEPTH_SIZE, (flags & WINDOW_FLAG_DEPTH_BUFFER) ? 24 : 16);
				SDL_GL_SetAttribute (SDL_GL_STENCIL_SIZE, (flags & WINDOW_FLAG_STENCIL_BUFFER) ? 8 : 0);

				if (flags & WINDOW_FLAG_HW_AA_HIRES) {

					SDL_GL_SetAttribute (SDL_GL_MULTISAMPLEBUFFERS, true);
					SDL_GL_SetAttribute (SDL_GL_MULTISAMPLESAMPLES, 4);

				} else if (flags & WINDOW_FLAG_HW_AA) {

					SDL_GL_SetAttribute (SDL_GL_MULTISAMPLEBUFFERS, true);
					SDL_GL_SetAttribute (SDL_GL_MULTISAMPLESAMPLES, 2);

				} else {

					SDL_GL_SetAttribute (SDL_GL_MULTISAMPLEBUFFERS, 0);
					SDL_GL_SetAttribute (SDL_GL_MULTISAMPLESAMPLES, 0);

				}

				if (flags & (WINDOW_FLAG_COLOR_DEPTH_32_BIT | WINDOW_FLAG_TRANSPARENT)) {

					SDL_GL_SetAttribute (SDL_GL_RED_SIZE, 8);
					SDL_GL_SetAttribute (SDL_GL_GREEN_SIZE, 8);
					SDL_GL_SetAttribute (SDL_GL_BLUE_SIZE, 8);
					SDL_GL_SetAttribute (SDL_GL_ALPHA_SIZE, 8);

				} else {

					SDL_GL_SetAttribute (SDL_GL_RED_SIZE, 5);
					SDL_GL_SetAttribute (SDL_GL_GREEN_SIZE, 6);
					SDL_GL_SetAttribute (SDL_GL_BLUE_SIZE, 5);
					SDL_GL_SetAttribute (SDL_GL_ALPHA_SIZE, 0);

				}

				#ifdef SOFTWARE_OPENGL
				if ((flags & WINDOW_FLAG_SOFTWARE_OPENGL) && !softwareOpenGLChecked) {

					softwareOpenGLChecked = true;

					#if defined (HX_LINUX)
					// Software only where X11 is known to lack hardware OpenGL. Where
					// SDL runs without X11, as on Wayland or KMSDRM, or the probe can't
					// run, the GPU is tried first and software after a failed context,
					// as elsewhere, where a probe that couldn't run chose software (#2671)
					const char* videoDriver = SDL_GetCurrentVideoDriver ();
					int x11Hardware = (videoDriver && strcmp (videoDriver, "x11") == 0) ? ProbeX11HardwareOpenGL () : -1;

					if (IsSoftwareOpenGLForced () || x11Hardware == 0) {

						LoadSoftwareOpenGL ();

					} else if (x11Hardware < 0 && videoDriver) {

						// Not without a video driver, as with no DISPLAY where SDL
						// has only X11, which software OpenGL can't help

						retrySoftwareOpenGL = true;

					}
					#else
					if (IsSoftwareOpenGLForced ()) {

						LoadSoftwareOpenGL ();

					} else {

						retrySoftwareOpenGL = true;

					}
					#endif

				}
				#endif

			}

		}

		#if defined (HX_LINUX) && !defined (RASPBERRYPI)
		bool transparentVisual = false;

		if ((flags & WINDOW_FLAG_TRANSPARENT) && (flags & WINDOW_FLAG_HARDWARE) && !useVulkan) {

			transparentVisual = SetTransparentX11VisualHint (flags);

		}
		#endif

		sdlWindow = CreateSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

		// A Vulkan window holds the library itself once it is made
		#ifdef LIME_VULKAN
		if (heldVulkanLibrary) SDL_Vulkan_UnloadLibrary ();
		#endif

		// The window has its visual now, and later windows choose their own
		#if defined (HX_LINUX) && !defined (RASPBERRYPI)
		if (transparentVisual) {

			SDL_ResetHint (SDL_HINT_VIDEO_X11_WINDOW_VISUALID);

		}
		#endif

		#if defined (IPHONE) || defined (APPLETV)
		// A context is made to see whether OpenGL ES 3 is there, and deleted, as on UIKit each context has a view
		// with renderbuffers the size of the screen. SDL makes it current, and none current as it is deleted, so
		// the context current before it is made current again, for the window's own to share with
		if (!useVulkan && sdlWindow) {

			SDL_GLContext currentContext = SDL_GL_GetCurrentContext ();
			SDL_Window* currentWindow = SDL_GL_GetCurrentWindow ();
			SDL_GLContext check = SDL_GL_CreateContext (sdlWindow);

			if (check) {

				SDL_GL_DestroyContext (check);

				if (currentContext) {

					SDL_GL_MakeCurrent (currentWindow, currentContext);

				}

			} else {

				SDL_DestroyWindow (sdlWindow);
				SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 2);

				sdlWindow = MakeSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

			}

		}
		#endif

		// A driver can refuse the pixel format asked for, as over Remote Desktop on
		// Windows Server, so OpenGL tries again with the most common one
		if (!sdlWindow && (sdlWindowFlags & SDL_WINDOW_OPENGL)) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "Could not create an OpenGL window with the pixel format asked for, trying a basic one: %s", SDL_GetError ());

			SDL_GL_SetAttribute (SDL_GL_RED_SIZE, 8);
			SDL_GL_SetAttribute (SDL_GL_GREEN_SIZE, 8);
			SDL_GL_SetAttribute (SDL_GL_BLUE_SIZE, 8);
			SDL_GL_SetAttribute (SDL_GL_ALPHA_SIZE, 8);
			SDL_GL_SetAttribute (SDL_GL_DEPTH_SIZE, 24);
			SDL_GL_SetAttribute (SDL_GL_STENCIL_SIZE, 8);
			SDL_GL_SetAttribute (SDL_GL_MULTISAMPLEBUFFERS, 0);
			SDL_GL_SetAttribute (SDL_GL_MULTISAMPLESAMPLES, 0);

			sdlWindow = CreateSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

		}

		#if defined (NATIVE_TOOLKIT_SDL_ANGLE) && !defined (HX_WINRT)
		// ANGLE gives OpenGL ES 3.0 only where the GPU's Direct3D feature level, or
		// its Metal family on macOS, is high enough, and 2.0 on older GPUs
		if (!sdlWindow && (sdlWindowFlags & SDL_WINDOW_OPENGL) && !angleES2Only) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "Could not create an OpenGL ES 3.0 window, trying 2.0: %s", SDL_GetError ());

			angleES2Only = true;
			SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 2);

			sdlWindow = MakeSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

		}
		#endif

		#if defined (HX_ANDROID)
		// A GPU without OpenGL ES 3.0, as the Mali-400 is, has no configuration for it, and SDL makes no window
		if (!sdlWindow && (sdlWindowFlags & SDL_WINDOW_OPENGL) && !androidES2Only) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "Could not create an OpenGL ES 3.0 window, trying 2.0: %s", SDL_GetError ());

			androidES2Only = true;
			SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 2);

			sdlWindow = MakeSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

		}
		#endif

		#ifdef SOFTWARE_OPENGL
		// Where the system's OpenGL cannot make a window at all, the first window
		// tries again in software
		if (!sdlWindow && retrySoftwareOpenGL) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "Could not create an OpenGL window, trying software OpenGL: %s", SDL_GetError ());
			retrySoftwareOpenGL = false;

			if (LoadSoftwareOpenGL ()) {

				sdlWindow = MakeSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

			}

		}
		#endif

		// Each try above keeps the compositor, and later windows ask for themselves
		#ifdef SDL_HINT_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR
		if (keepCompositor) {

			SDL_ResetHint (SDL_HINT_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR);

		}
		#endif

		if (!sdlWindow) {

			printf ("Could not create SDL window: %s.\n", SDL_GetError ());

			return;

		}

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)
		InstallResizeEventHook (sdlWindow);
		#endif

		if ((flags & WINDOW_FLAG_TRANSPARENT) && !useVulkan) {

			transparent = EnableTransparentWindow (sdlWindow);

		}

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)
		SetExecutableIcon (sdlWindow);
		#endif

		if ((flags & WINDOW_FLAG_HARDWARE) && !useVulkan) {

			CreateOpenGLContext ();

			#ifdef SOFTWARE_OPENGL
			// Without a hardware context, the first window tries again in software
			if (!context && retrySoftwareOpenGL) {

				#if defined (HX_WINDOWS)
				// A window keeps the pixel format of the OpenGL library it was made with,
				// and SDL unloads the system's with its only window
				SDL_DestroyWindow (sdlWindow);
				bool loaded = LoadSoftwareOpenGL ();
				sdlWindow = MakeSDLWindow (title, windowX, windowY, width, height, sdlWindowFlags);

				if (!sdlWindow) {

					printf ("Could not create SDL window: %s.\n", SDL_GetError ());
					return;

				}

				InstallResizeEventHook (sdlWindow);

				if (flags & WINDOW_FLAG_TRANSPARENT) {

					transparent = EnableTransparentWindow (sdlWindow);

				}

				SetExecutableIcon (sdlWindow);

				if (loaded) {

					CreateOpenGLContext ();

				}
				#else
				if (LoadSoftwareOpenGL ()) {

					CreateOpenGLContext ();

				}
				#endif

			}
			#endif

		}

		if (!context && !useVulkan) {

			sdlRenderer = SDL_CreateRenderer (sdlWindow, "software");

			if (!sdlRenderer) {

				sdlRenderer = SDL_CreateRenderer (sdlWindow, NULL);

			}

		}

		if (context || sdlRenderer || useVulkan) {

			((SDLApplication*)currentApplication)->RegisterWindow (this);

		} else {

			printf ("Could not create SDL renderer: %s.\n", SDL_GetError ());

		}

	}


	void SDLWindow::CreateOpenGLContext () {

		// Windows share textures, buffers and shaders through the context current as
		// one is made, which Lime keeps to the main window's
		SDL_GLContext shareWith = SDL_GL_GetCurrentContext ();
		SDL_Window* shareWindow = SDL_GL_GetCurrentWindow ();
		bool shareContext = shareWith != NULL;

		// A texture made in the context to share with, which a context that
		// joins its group can see. SDL's legacy path on Windows ignores
		// wglShareLists' result, so a context that failed to share was taken
		// for one that did (#2667)
		GLuint probe = 0;

		if (shareContext) {

			GLint boundTexture = 0;
			glGetIntegerv (GL_TEXTURE_BINDING_2D, &boundTexture);
			glGenTextures (1, &probe);
			glBindTexture (GL_TEXTURE_2D, probe);
			glBindTexture (GL_TEXTURE_2D, boundTexture);

		}

		SDL_GL_SetAttribute (SDL_GL_SHARE_WITH_CURRENT_CONTEXT, shareContext ? 1 : 0);
		context = SDL_GL_CreateContext (sdlWindow);
		bool shared = context && shareContext;

		if (!context && shareContext) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "The window's OpenGL context could not share with the other windows: %s", SDL_GetError ());
			SDL_GL_SetAttribute (SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 0);
			context = SDL_GL_CreateContext (sdlWindow);

		}

		SDL_GL_SetAttribute (SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 0);

		#if defined (HX_ANDROID)
		// A driver may have a configuration for OpenGL ES 3.0 and still not make its context
		if (!context && !androidES2Only) {

			SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "Could not create an OpenGL ES 3.0 context, trying 2.0: %s", SDL_GetError ());

			androidES2Only = true;
			SDL_GL_SetAttribute (SDL_GL_CONTEXT_MAJOR_VERSION, 2);
			context = SDL_GL_CreateContext (sdlWindow);
			shared = false;

		}
		#endif

		if (probe) {

			// SDL makes a new context current
			if (shared && SDL_GL_GetCurrentContext () == context && !glIsTexture (probe)) {

				SDL_LogWarn (SDL_LOG_CATEGORY_VIDEO, "The window's OpenGL context could not share with the other windows");
				shared = false;

			}

			if (shared) {

				glDeleteTextures (1, &probe);

			} else if (SDL_GL_MakeCurrent (shareWindow, shareWith)) {

				glDeleteTextures (1, &probe);
				if (context) SDL_GL_MakeCurrent (sdlWindow, context);

			}

		}

		// Video decoders keep their textures for every context in the group
		OpenGLShareGroups::Add (context, shared ? shareWith : NULL);

		if (context && SDL_GL_MakeCurrent (sdlWindow, context)) {

			if (flags & WINDOW_FLAG_TRANSPARENT) {

				EnableTransparentOpenGLSurface ();

			}

			SetVSyncMode (requestedVSyncMode);

			OpenGLBindings::Init ();

			#ifndef LIME_GLES

			int version = 0;
			glGetIntegerv (GL_MAJOR_VERSION, &version);

			if (version == 0) {

				float versionScan = 0;
				sscanf ((const char*)glGetString (GL_VERSION), "%f", &versionScan);
				version = versionScan;

			}

			if (version < 2 && !strstr ((const char*)glGetString (GL_VERSION), "OpenGL ES")) {

				OpenGLShareGroups::Remove (context);
				SDL_GL_DestroyContext (context);
				context = 0;

			}

			#elif defined(IPHONE) || defined(APPLETV)

			glGetIntegerv (GL_FRAMEBUFFER_BINDING, &OpenGLBindings::defaultFramebuffer);
			glGetIntegerv (GL_RENDERBUFFER_BINDING, &OpenGLBindings::defaultRenderbuffer);

			#endif

		} else {

			OpenGLShareGroups::Remove (context);
			SDL_GL_DestroyContext (context);
			context = NULL;

		}

	}


	SDLWindow::~SDLWindow () {

		if (currentApplication) {

			((SDLApplication*)currentApplication)->UnregisterWindow (this);

		}

		if (sdlRenderer) {

			SDL_DestroyRenderer (sdlRenderer);
			sdlRenderer = 0;

		} else if (context) {

			if (SDL_GL_GetCurrentContext () == context) {

				SDL_GL_MakeCurrent (sdlWindow, NULL);

			}

			OpenGLShareGroups::Remove (context);
			SDL_GL_DestroyContext (context);
			context = 0;

		}

		if (sdlWindow) {

			#if defined (HX_WINDOWS) && !defined (HX_WINRT)
			RestoreResizeEventHook (sdlWindow);
			#endif

			SDLMenu::Remove (sdlWindow);
			SDL_DestroyWindow (sdlWindow);
			sdlWindow = 0;

		}

		DestroyWindowIcon ();

	}


	void SDLWindow::Alert (const char* message, const char* title) {

		// As Windows always did, until the window comes to the front
		Flash (SDL_FLASH_UNTIL_FOCUSED);

		if (message) {

			SDL_ShowSimpleMessageBox (SDL_MESSAGEBOX_INFORMATION, title, message, sdlWindow);

		}

	}


	void SDLWindow::Close () {

		if (sdlWindow) {

			if (currentApplication) {

				((SDLApplication*)currentApplication)->UnregisterWindow (this);

			}

			#if defined (HX_WINDOWS) && !defined (HX_WINRT)
			RestoreResizeEventHook (sdlWindow);
			#endif

			if (sdlRenderer) {

				SDL_DestroyRenderer (sdlRenderer);
				sdlRenderer = 0;

			} else if (context) {

				if (SDL_GL_GetCurrentContext () == context) {

					SDL_GL_MakeCurrent (sdlWindow, NULL);

				}

				OpenGLShareGroups::Remove (context);
				SDL_GL_DestroyContext (context);
				context = 0;

			}

			SDLMenu::Remove (sdlWindow);
			SDL_DestroyWindow (sdlWindow);
			sdlWindow = 0;

			DestroyWindowIcon ();

		}

	}


	// The icon setIcon() gave the window, once the window that used it is gone
	void SDLWindow::DestroyWindowIcon () {

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)
		if (windowIcon) {

			::DestroyIcon ((HICON)windowIcon);
			windowIcon = 0;

		}
		#endif

	}


	bool SDLWindow::SetVisible (bool visible) {

		if (visible) {

			SDL_ShowWindow (sdlWindow);

		} else {

			SDL_HideWindow (sdlWindow);

		}

		return !(SDL_GetWindowFlags (sdlWindow) & SDL_WINDOW_HIDDEN);

	}


	void SDLWindow::NoteVulkanPresent (bool paced) {

		if (!useVulkan) return;
		SDLApplication::NoteContextFlip ();
		if (!paced) SDLApplication::NoteUnpacedSwap ();

	}


	void SDLWindow::EnterVulkanSwap () {

		if (useVulkan) SDLApplication::EnterSwapBlocking ();

	}


	void SDLWindow::ExitVulkanSwap () {

		if (useVulkan) SDLApplication::ExitSwapBlocking ();

	}


	void SDLWindow::ContextFlip () {

		if (useVulkan) {

			return;

		}

		if (context && !sdlRenderer) {

			SDLApplication::EnterSwapBlocking ();
			SDL_GL_SwapWindow (sdlWindow);
			SDLApplication::ExitSwapBlocking ();
			SDLApplication::NoteContextFlip ();

		} else if (sdlRenderer) {

			SDLApplication::EnterSwapBlocking ();
			SDL_RenderPresent (sdlRenderer);
			SDLApplication::ExitSwapBlocking ();
			SDLApplication::NoteContextFlip ();

		}

	}


	int SDLWindow::GetVSyncInterval () const {

		return activeSwapInterval;

	}


	int SDLWindow::GetRequestedVSyncMode () const {

		return requestedVSyncMode;

	}


	double SDLWindow::GetRefreshRate () const {

		if (!sdlWindow) {

			return 60.0;

		}

		const SDL_DisplayMode* displayMode = SDL_GetWindowFullscreenMode (sdlWindow);
		if (displayMode && displayMode->refresh_rate > 0) {

			return displayMode->refresh_rate;

		}

		SDL_DisplayID displayID = SDL_GetDisplayForWindow (sdlWindow);
		displayMode = SDL_GetCurrentDisplayMode (displayID);
		if (displayMode && displayMode->refresh_rate > 0) {

			return displayMode->refresh_rate;

		}

		return 60.0;

	}


	uint64_t SDLWindow::CreateVulkanSurface (uintptr_t instance) {

		if (!useVulkan || !instance) {

			return 0;

		}

		VkSurfaceKHR surface = 0;
		if (!SDL_Vulkan_CreateSurface (sdlWindow, (VkInstance)instance, NULL, &surface)) {

			return 0;

		}

		#if defined(__LP64__) || defined(_WIN64) || defined(__x86_64__) || defined(_M_X64) || defined(__ia64) || defined (_M_IA64) || defined(__aarch64__) || defined(__powerpc64__)
		return (uint64_t)(uintptr_t)surface;
		#else
		return (uint64_t)surface;
		#endif

	}


	void SDLWindow::GetVulkanDrawableSize (int* width, int* height) {

		if (!useVulkan) {

			if (width) *width = 0;
			if (height) *height = 0;
			return;

		}

		SDL_GetWindowSizeInPixels (sdlWindow, width, height);

	}


	bool SDLWindow::GetVulkanInstanceExtensions (unsigned int* count, const char** names) {

		if (!useVulkan) {

			if (count) *count = 0;
			return false;

		}

		Uint32 extensionCount = 0;
		char const * const *extensions = SDL_Vulkan_GetInstanceExtensions (&extensionCount);

		if (count) *count = extensionCount;

		if (!extensions) {

			return false;

		}

		if (names) {

			for (Uint32 i = 0; i < extensionCount; i++) {

				names[i] = extensions[i];

			}

		}

		return true;

	}


	void* SDLWindow::GetVulkanInstanceProcAddr () {

		if (!useVulkan) {

			return 0;

		}

		return reinterpret_cast<void*> (SDL_Vulkan_GetVkGetInstanceProcAddr ());

	}


	void* SDLWindow::ContextLock (bool useCFFIValue) {

		if (sdlRenderer) {

			int width;
			int height;

			SDL_GetCurrentRenderOutputSize (sdlRenderer, &width, &height);

			if (width != contextWidth || height != contextHeight) {

				if (sdlTexture) {

					SDL_DestroyTexture (sdlTexture);

				}

				sdlTexture = SDL_CreateTexture (sdlRenderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, width, height);

				contextWidth = width;
				contextHeight = height;

			}

			void *pixels;
			int pitch;

			if (useCFFIValue) {

				if (SDL_LockTexture (sdlTexture, NULL, &pixels, &pitch)) {

					value result = alloc_empty_object ();
					alloc_field (result, val_id ("width"), alloc_int (contextWidth));
					alloc_field (result, val_id ("height"), alloc_int (contextHeight));
					// As a DataPointer, which Cairo reads them as, where a plain number rounded
					// an address Android tags in its top byte
					alloc_field (result, val_id ("pixels"), alloc_float (DataPointerFromAddress ((uintptr_t)pixels)));
					alloc_field (result, val_id ("pitch"), alloc_int (pitch));
					return result;

				} else {

					return alloc_null ();

				}

			} else {

				const int id_width = hl_hash_utf8 ("width");
				const int id_height = hl_hash_utf8 ("height");
				const int id_pixels = hl_hash_utf8 ("pixels");
				const int id_pitch = hl_hash_utf8 ("pitch");

				if (SDL_LockTexture (sdlTexture, NULL, &pixels, &pitch)) {

					vdynamic* result = (vdynamic*)hl_alloc_dynobj();
					hl_dyn_seti (result, id_width, &hlt_i32, contextWidth);
					hl_dyn_seti (result, id_height, &hlt_i32, contextHeight);
					hl_dyn_setd (result, id_pixels, DataPointerFromAddress ((uintptr_t)pixels));
					hl_dyn_seti (result, id_pitch, &hlt_i32, pitch);
					return result;

				} else {

					return 0;

				}

			}

		} else {

			if (useCFFIValue) {

				return alloc_null ();

			} else {

				return 0;

			}

		}

	}


	void SDLWindow::ContextMakeCurrent () {

		if (useVulkan) {

			return;

		}

		if (sdlWindow && context) {

			SDL_GL_MakeCurrent (sdlWindow, context);

		}

	}

	#ifdef LIME_CONTEXT_RECOVERY_TESTS
	bool SDLWindow::TestContextReplacement (bool create) {

		if (!sdlWindow || sdlRenderer || useVulkan) return false;
		if (create) {

			if (context) return false;
			CreateOpenGLContext ();
			return context != NULL;

		}
		if (!context) return false;
		if (SDL_GL_GetCurrentContext () == context && !SDL_GL_MakeCurrent (sdlWindow, NULL)) return false;
		OpenGLShareGroups::Remove (context);
		SDL_GL_DestroyContext (context);
		context = NULL;
		return true;

	}
	#endif


	void SDLWindow::ContextUnlock () {

		if (sdlTexture) {

			SDL_UnlockTexture (sdlTexture);
			SDL_RenderClear (sdlRenderer);
			SDL_RenderTexture (sdlRenderer, sdlTexture, NULL, NULL);

		}

	}


	void SDLWindow::Focus () {

		SDL_RaiseWindow (sdlWindow);

	}


	bool SDLWindow::OrderRelative (Window* other, bool above) {

		return other && SDLMenu::OrderWindow (sdlWindow, ((SDLWindow*)other)->sdlWindow, above ? 1 : 2);

	}


	bool SDLWindow::OrderToBack () {

		return SDLMenu::OrderWindow (sdlWindow, NULL, 0);

	}


	bool SDLWindow::StartMoveResize (int edges) {

		return SDLMenu::DragWindow (sdlWindow, edges);

	}


	void* SDLWindow::GetContext () {

		if (useVulkan) {

			return sdlWindow;

		}

		return context;

	}


	const char* SDLWindow::GetContextType () {

		if (useVulkan) {

			return "vulkan";

		}

		if (context) {

			return "opengl";

		} else if (sdlRenderer) {

			return "software";

		}

		return "none";

	}


	int SDLWindow::GetDisplay () {

		int index = SDLDisplay::GetIndex (SDL_GetDisplayForWindow (sdlWindow));
		return index < 0 ? 0 : index;

	}


	void SDLWindow::GetDisplayMode (DisplayMode* displayMode) {

		// The mode the window was given for fullscreen, or else the one its display is in, which desktop fullscreen keeps
		const SDL_DisplayMode* mode = SDL_GetWindowFullscreenMode (sdlWindow);
		const SDL_DisplayMode* current = SDL_GetCurrentDisplayMode (SDL_GetDisplayForWindow (sdlWindow));

		if (!mode) mode = current;

		if (!mode) {

			displayMode->width = GetWidth ();
			displayMode->height = GetHeight ();
			displayMode->pixelFormat = RGBA32;
			displayMode->refreshRate = 60;
			return;

		}

		SDLDisplay::GetMode (mode, displayMode);

		// SDL can give a mode a refresh rate of 0, as on Linux (#1951): the display's current mode has it, as
		// GetRefreshRate reads it
		if (displayMode->refreshRate == 0 && current) displayMode->refreshRate = (int)SDL_lroundf (current->refresh_rate);

	}


	int SDLWindow::GetHeight () {

		int width, height;
		SDLDisplay::GetWindowSize (sdlWindow, &width, &height);
		return height;

	}


	uint32_t SDLWindow::GetID () {

		return SDL_GetWindowID (sdlWindow);

	}


	// SDL keeps the flag while a fullscreen window is minimized, and puts it back in fullscreen on restore
	bool SDLWindow::GetFullscreen () {

		return sdlWindow && (SDL_GetWindowFlags (sdlWindow) & SDL_WINDOW_FULLSCREEN) != 0;

	}


	bool SDLWindow::GetMinimizeOnFocusLoss () {

		return !SDL_GetBooleanProperty (SDL_GetWindowProperties (sdlWindow), "Lime.KeepOnFocusLoss", false);

	}


	bool SDLWindow::GetMouseLock () {

		return SDL_GetWindowRelativeMouseMode (sdlWindow);

	}


	bool SDLWindow::GetTransparent () {

		// Linux checks the window's visual, which a window can have without asking
		#if defined (HX_LINUX) && !defined (RASPBERRYPI)
		return HasTransparentX11Visual (sdlWindow);
		#else
		return transparent;
		#endif

	}


	float SDLWindow::GetOpacity () {

		return SDL_GetWindowOpacity (sdlWindow);

	}


	double SDLWindow::GetScale () {

		int outputWidth = 0;
		int outputHeight = 0;

		if (sdlRenderer) {

			SDL_GetCurrentRenderOutputSize (sdlRenderer, &outputWidth, &outputHeight);

		} else if (context) {

			SDL_GetWindowSizeInPixels (sdlWindow, &outputWidth, &outputHeight);

		} else if (useVulkan) {

			// As an OpenGL window's, where a Vulkan window's was always 1 (#2690)
			GetVulkanDrawableSize (&outputWidth, &outputHeight);

		} else {

			return 1;

		}

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)
		// A size in points is rounded, so at a fractional scale the ratio of the sizes read a little above or below it
		// by the width, and changed as the window was resized on one display (#2542). A scaled window is scaled by its
		// display's DPI, which is the scale, minimised or not
		if (SDLDisplay::IsScaled ()) return SDLDisplay::GetWindowDPI (sdlWindow) / 96.0;
		#endif

		int width = 0;
		int height = 0;

		SDL_GetWindowSize (sdlWindow, &width, &height);

		if (outputWidth <= 0 || width <= 0) return 1;

		return double (outputWidth) / width;

	}


	bool SDLWindow::GetTextInputEnabled () {

		return SDL_TextInputActive (sdlWindow);

	}


	int SDLWindow::GetWidth () {

		int width, height;
		SDLDisplay::GetWindowSize (sdlWindow, &width, &height);
		return width;

	}


	int SDLWindow::GetX () {

		int x, y;
		SDLDisplay::GetWindowPosition (sdlWindow, &x, &y);
		return x;

	}


	int SDLWindow::GetY () {

		int x, y;
		SDLDisplay::GetWindowPosition (sdlWindow, &x, &y);
		return y;

	}


	void SDLWindow::Move (int x, int y) {

		SDLDisplay::SetWindowPosition (sdlWindow, x, y);

	}


	int SDLWindow::PopupMenu (const unsigned char* data, int length, int x, int y, bool atCursor) {

		return SDLMenu::Popup (sdlWindow, data, length, x, y, atCursor);

	}


	void SDLWindow::ReadPixels (ImageBuffer *buffer, Rectangle *rect) {

		#ifdef LIME_VULKAN
		// Through the renderer that last presented to the window, where a
		// Vulkan window gave an empty image (#2652)
		if (useVulkan) {

			if (presentingVulkanRenderer) presentingVulkanRenderer->ReadPixels (buffer, rect);
			return;

		}
		#endif

		if (sdlRenderer) {

			SDL_Rect bounds = { 0, 0, 0, 0 };

			if (rect) {

				bounds.x = rect->x;
				bounds.y = rect->y;
				bounds.w = rect->width;
				bounds.h = rect->height;

			} else {

				SDL_GetCurrentRenderOutputSize (sdlRenderer, &bounds.w, &bounds.h);

			}

			buffer->Resize (bounds.w, bounds.h, 32);

			SDL_Surface* surface = SDL_RenderReadPixels (sdlRenderer, &bounds);

			if (surface) {

				SDL_Surface* converted = SDL_ConvertSurface (surface, SDL_PIXELFORMAT_ABGR8888);
				SDL_Surface* source = converted ? converted : surface;
				Uint8* input = (Uint8*)source->pixels;
				Uint8* output = (Uint8*)buffer->data->buffer->b;
				int copyPitch = source->pitch < buffer->Stride () ? source->pitch : buffer->Stride ();

				for (int y = 0; y < bounds.h; y++) {

					memcpy (output + y * buffer->Stride (), input + y * source->pitch, copyPitch);

				}

				if (converted) {

					SDL_DestroySurface (converted);

				}

				SDL_DestroySurface (surface);

			}

		} else if (context && !useVulkan) {

			// The window's own default framebuffer, in its own context, which is
			// made current for the read and put back after it with whatever
			// framebuffer was bound, where the read went to whichever context and
			// framebuffer were current (#2649)
			SDL_Window* oldWindow = SDL_GL_GetCurrentWindow ();
			SDL_GLContext oldContext = SDL_GL_GetCurrentContext ();
			bool switched = (oldWindow != sdlWindow || oldContext != context);

			if (switched && !SDL_GL_MakeCurrent (sdlWindow, context)) return;

			int drawableWidth = 0;
			int drawableHeight = 0;
			SDL_GetWindowSizeInPixels (sdlWindow, &drawableWidth, &drawableHeight);

			int x = 0;
			int y = 0;
			int width = drawableWidth;
			int height = drawableHeight;

			if (rect) {

				x = (int)rect->x;
				y = drawableHeight - (int)rect->y - (int)rect->height;
				width = (int)rect->width;
				height = (int)rect->height;

			}

			if (width > 0 && height > 0) {

				GLint framebuffer = 0;
				glGetIntegerv (GL_FRAMEBUFFER_BINDING, &framebuffer);
				glBindFramebuffer (GL_FRAMEBUFFER, OpenGLBindings::defaultFramebuffer);

				buffer->Resize (width, height, 32);
				unsigned char* pixels = buffer->data->buffer->b;
				glReadPixels (x, y, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);

				glBindFramebuffer (GL_FRAMEBUFFER, framebuffer);

				// GL's rows are bottom first
				int stride = width * 4;
				std::vector<unsigned char> row (stride);

				for (int top = 0, bottom = height - 1; top < bottom; top++, bottom--) {

					memcpy (&row[0], pixels + top * stride, stride);
					memcpy (pixels + top * stride, pixels + bottom * stride, stride);
					memcpy (pixels + bottom * stride, &row[0], stride);

				}

			}

			if (switched) SDL_GL_MakeCurrent (oldWindow, oldContext);

		}

	}


	void SDLWindow::Resize (int width, int height) {

		SDLDisplay::SetWindowSize (sdlWindow, width, height);

	}


	void SDLWindow::SetMinimumSize (int width, int height) {

		int dpi = SDLDisplay::GetWindowDPI (sdlWindow);
		SDL_SetWindowMinimumSize (sdlWindow, SDLDisplay::ToPixels (width, dpi), SDLDisplay::ToPixels (height, dpi));

	}


	void SDLWindow::SetMaximumSize (int width, int height) {

		int dpi = SDLDisplay::GetWindowDPI (sdlWindow);
		SDL_SetWindowMaximumSize (sdlWindow, SDLDisplay::ToPixels (width, dpi), SDLDisplay::ToPixels (height, dpi));

	}


	bool SDLWindow::SetBorderless (bool borderless) {

		if (borderless) {

			SDL_SetWindowBordered (sdlWindow, false);

		} else {

			SDL_SetWindowBordered (sdlWindow, true);

		}

		return borderless;

	}


	void SDLWindow::SetCursor (Cursor cursor) {

		if (cursor != currentCursor) {

			if (currentCursor == HIDDEN) {

				SDL_ShowCursor ();

			}

			switch (cursor) {

				case HIDDEN:

					SDL_HideCursor ();

				case CROSSHAIR:

					if (!SDLCursor::crosshairCursor) {

						SDLCursor::crosshairCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_CROSSHAIR);

					}

					SDL_SetCursor (SDLCursor::crosshairCursor);
					break;

				case CUSTOM:

					if (!SDLCursor::customCursor) {

						if (!SDLCursor::arrowCursor) {

							SDLCursor::arrowCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_DEFAULT);

						}

						SDL_SetCursor (SDLCursor::arrowCursor);
						break;

					}

					SDL_SetCursor (SDLCursor::customCursor);
					break;

				case MOVE:

					if (!SDLCursor::moveCursor) {

						SDLCursor::moveCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_MOVE);

					}

					SDL_SetCursor (SDLCursor::moveCursor);
					break;

				case POINTER:

					if (!SDLCursor::pointerCursor) {

						SDLCursor::pointerCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_POINTER);

					}

					SDL_SetCursor (SDLCursor::pointerCursor);
					break;

				case RESIZE_NESW:

					if (!SDLCursor::resizeNESWCursor) {

						SDLCursor::resizeNESWCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_NESW_RESIZE);

					}

					SDL_SetCursor (SDLCursor::resizeNESWCursor);
					break;

				case RESIZE_NS:

					if (!SDLCursor::resizeNSCursor) {

						SDLCursor::resizeNSCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_NS_RESIZE);

					}

					SDL_SetCursor (SDLCursor::resizeNSCursor);
					break;

				case RESIZE_NWSE:

					if (!SDLCursor::resizeNWSECursor) {

						SDLCursor::resizeNWSECursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_NWSE_RESIZE);

					}

					SDL_SetCursor (SDLCursor::resizeNWSECursor);
					break;

				case RESIZE_WE:

					if (!SDLCursor::resizeWECursor) {

						SDLCursor::resizeWECursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_EW_RESIZE);

					}

					SDL_SetCursor (SDLCursor::resizeWECursor);
					break;

				case TEXT:

					if (!SDLCursor::textCursor) {

						SDLCursor::textCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_TEXT);

					}

					SDL_SetCursor (SDLCursor::textCursor);
					break;

				case WAIT:

					if (!SDLCursor::waitCursor) {

						SDLCursor::waitCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_WAIT);

					}

					SDL_SetCursor (SDLCursor::waitCursor);
					break;

				case NOT_ALLOWED:

					if (!SDLCursor::notAllowedCursor) {

						SDLCursor::notAllowedCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_NOT_ALLOWED);

					}

					SDL_SetCursor (SDLCursor::notAllowedCursor);
					break;

				case WAIT_ARROW:

					if (!SDLCursor::waitArrowCursor) {

						SDLCursor::waitArrowCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_PROGRESS);

					}

					SDL_SetCursor (SDLCursor::waitArrowCursor);
					break;

				default:

					if (!SDLCursor::arrowCursor) {

						SDLCursor::arrowCursor = SDL_CreateSystemCursor (SDL_SYSTEM_CURSOR_DEFAULT);

					}

					SDL_SetCursor (SDLCursor::arrowCursor);
					break;

			}

			currentCursor = cursor;

		}

	}


	bool SDLWindow::SetCustomCursor (ImageBuffer *imageBuffer, int hotSpotX, int hotSpotY) {

		SDL_Surface *surface = SDL_CreateSurfaceFrom (imageBuffer->width, imageBuffer->height, SDL_GetPixelFormatForMasks (imageBuffer->bitsPerPixel, 0x000000FF, 0x0000FF00, 0x00FF0000, 0xFF000000), imageBuffer->data->buffer->b, imageBuffer->Stride ());

		if (!surface) {

			return false;

		}

		SDL_Cursor *cursor = SDL_CreateColorCursor (surface, hotSpotX, hotSpotY);
		SDL_DestroySurface (surface);

		if (!cursor) {

			return false;

		}

		if (currentCursor == HIDDEN) {

			SDL_ShowCursor ();

		}

		// the new cursor is shown before the previous one is freed, which SDL would otherwise replace with its default
		SDL_SetCursor (cursor);

		if (SDLCursor::customCursor) {

			SDL_DestroyCursor (SDLCursor::customCursor);

		}

		SDLCursor::customCursor = cursor;
		currentCursor = CUSTOM;
		return true;

	}


	void SDLWindow::SetDisplayMode (DisplayMode* displayMode) {

		// No display mode returns the window to desktop (borderless) fullscreen, which,
		// unlike an exclusive mode, is not minimized when another window takes focus
		if (!displayMode) {

			SDL_SetWindowFullscreenMode (sdlWindow, NULL);
			return;

		}

		// SDL 3 takes only a mode of the display's own, and switches a window that is fullscreen by itself
		SDL_DisplayMode mode;
		bool highDensity = (SDL_GetWindowFlags (sdlWindow) & SDL_WINDOW_HIGH_PIXEL_DENSITY) != 0;

		if (SDL_GetClosestFullscreenDisplayMode (SDL_GetDisplayForWindow (sdlWindow), displayMode->width, displayMode->height, (float)displayMode->refreshRate, highDensity, &mode)) {

			SDL_SetWindowFullscreenMode (sdlWindow, &mode);

		}

	}


	bool SDLWindow::SetFullscreen (bool fullscreen) {

		if (fullscreen) {

			// At the mode SetDisplayMode gave the window, or the desktop's
			SDL_SetWindowFullscreen (sdlWindow, true);

		} else {

			SDL_SetWindowFullscreen (sdlWindow, false);

			#if defined (HX_WINDOWS) && !defined (HX_WINRT)
			// Windows restores the window at its windowed size even where that no
			// longer fits the display, and treats a window whose client area covers
			// the whole display as fullscreen. Other systems keep windows on screen.
			// A maximized window fits already, with its borders past the display's edge.
			SDL_Rect usable;

			if (!(SDL_GetWindowFlags (sdlWindow) & SDL_WINDOW_MAXIMIZED) && SDL_GetDisplayUsableBounds (SDL_GetDisplayForWindow (sdlWindow), &usable)) {

				int top = 0, left = 0, bottom = 0, right = 0;
				SDL_GetWindowBordersSize (sdlWindow, &top, &left, &bottom, &right);

				int maxWidth = usable.w - left - right;
				int maxHeight = usable.h - top - bottom;
				int width, height;
				SDL_GetWindowSize (sdlWindow, &width, &height);

				if (maxWidth > 0 && maxHeight > 0 && (width > maxWidth || height > maxHeight)) {

					double scale = (double)maxWidth / width;
					if ((double)maxHeight / height < scale) scale = (double)maxHeight / height;
					width = (int)(width * scale);
					height = (int)(height * scale);

					SDL_SetWindowSize (sdlWindow, width, height);
					SDL_SetWindowPosition (sdlWindow, usable.x + left + (maxWidth - width) / 2, usable.y + top + (maxHeight - height) / 2);

				}

			}
			#endif

		}

		return fullscreen;

	}


	void SDLWindow::SetIcon (ImageBuffer *imageBuffer) {

		SDL_Surface *surface = SDL_CreateSurfaceFrom (imageBuffer->width, imageBuffer->height, SDL_GetPixelFormatForMasks (imageBuffer->bitsPerPixel, 0x000000FF, 0x0000FF00, 0x00FF0000, 0xFF000000), imageBuffer->data->buffer->b, imageBuffer->Stride ());

		if (surface) {

			#if defined (HX_WINDOWS) && !defined (HX_WINRT)
			HWND hwnd = GetWin32Window (sdlWindow);

			if (hwnd) {

				HICON icon = CreateWindowIcon (surface);

				if (icon) {

					::SendMessage (hwnd, WM_SETICON, ICON_SMALL, (LPARAM)icon);
					::SendMessage (hwnd, WM_SETICON, ICON_BIG, (LPARAM)icon);

					if (windowIcon) ::DestroyIcon ((HICON)windowIcon);
					windowIcon = icon;

				}

			}
			#else
			SDL_SetWindowIcon (sdlWindow, surface);
			#endif

			SDL_DestroySurface (surface);

		}

	}


	bool SDLWindow::SetMaximized (bool maximized) {

		if (maximized) {

			SDL_MaximizeWindow (sdlWindow);

		} else {

			SDL_RestoreWindow (sdlWindow);

		}

		return maximized;

	}


	bool SDLWindow::SetMenu (const unsigned char* data, int length) {

		return SDLMenu::SetWindowMenu (sdlWindow, data, length);

	}


	bool SDLWindow::SetMinimized (bool minimized) {

		if (minimized) {

			SDL_MinimizeWindow (sdlWindow);

		} else {

			#if defined (HX_WINDOWS) && !defined (HX_WINRT)
			// SDL 3 restores only windows that aren't fullscreen, and leaves a fullscreen one minimized, so it is
			// restored as the taskbar does it, which SDL follows
			SDL_WindowFlags flags = SDL_GetWindowFlags (sdlWindow);

			if ((flags & SDL_WINDOW_FULLSCREEN) && (flags & SDL_WINDOW_MINIMIZED)) {

				HWND handle = GetWin32Window (sdlWindow);
				if (handle) ShowWindow (handle, SW_RESTORE);
				return minimized;

			}
			#endif

			SDL_RestoreWindow (sdlWindow);

		}

		return minimized;

	}


	bool SDLWindow::Flash (int mode) {

		return sdlWindow && SDL_FlashWindow (sdlWindow, (SDL_FlashOperation)mode);

	}


	bool SDLWindow::GetKeyboardGrab () {

		// Asked for, rather than SDL_GetWindowKeyboardGrab, which is true only
		// while the window has the focus and the keys are taken
		return sdlWindow && (SDL_GetWindowFlags (sdlWindow) & SDL_WINDOW_KEYBOARD_GRABBED) != 0;

	}


	bool SDLWindow::GetMouseRect (int* x, int* y, int* width, int* height) {

		const SDL_Rect* rect = sdlWindow ? SDL_GetWindowMouseRect (sdlWindow) : NULL;
		if (!rect) return false;

		int dpi = SDLDisplay::GetWindowDPI (sdlWindow);
		*x = SDLDisplay::ToPoints (rect->x, dpi);
		*y = SDLDisplay::ToPoints (rect->y, dpi);
		*width = SDLDisplay::ToPoints (rect->w, dpi);
		*height = SDLDisplay::ToPoints (rect->h, dpi);
		return true;

	}


	int SDLWindow::GetNativeHandle (void** handle, void** display) {

		return GetNativeHandle (sdlWindow, handle, display);

	}


	int SDLWindow::GetNativeHandle (SDL_Window* window, void** handle, void** display) {

		*handle = NULL;
		*display = NULL;

		// A window has the properties of the video driver that made it, and no other's
		SDL_PropertiesID properties = window ? SDL_GetWindowProperties (window) : 0;
		if (!properties) return WINDOW_HANDLE_NONE;

		if ((*handle = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL))) return WINDOW_HANDLE_WINDOWS;
		if ((*handle = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, NULL))) return WINDOW_HANDLE_COCOA;

		if ((*handle = (void*)(uintptr_t)SDL_GetNumberProperty (properties, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0))) {

			*display = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_X11_DISPLAY_POINTER, NULL);
			return WINDOW_HANDLE_X11;

		}

		if ((*handle = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, NULL))) {

			*display = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_WAYLAND_DISPLAY_POINTER, NULL);
			return WINDOW_HANDLE_WAYLAND;

		}

		if ((*handle = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, NULL))) return WINDOW_HANDLE_UIKIT;
		if ((*handle = SDL_GetPointerProperty (properties, SDL_PROP_WINDOW_ANDROID_WINDOW_POINTER, NULL))) return WINDOW_HANDLE_ANDROID;

		return WINDOW_HANDLE_NONE;

	}


	void SDLWindow::SetKeyboardGrab (bool keyboardGrab) {

		if (sdlWindow) {

			SDL_SetWindowKeyboardGrab (sdlWindow, keyboardGrab ? true : false);

		}

	}


	void SDLWindow::SetMouseRect (int x, int y, int width, int height) {

		if (!sdlWindow) return;

		if (width < 0 || height < 0) {

			SDL_SetWindowMouseRect (sdlWindow, NULL);

		} else {

			int dpi = SDLDisplay::GetWindowDPI (sdlWindow);
			SDL_Rect rect = { SDLDisplay::ToPixels (x, dpi), SDLDisplay::ToPixels (y, dpi), SDLDisplay::ToPixels (width, dpi), SDLDisplay::ToPixels (height, dpi) };
			SDL_SetWindowMouseRect (sdlWindow, &rect);

		}

	}


	void SDLWindow::SetMinimizeOnFocusLoss (bool value) {

		SDL_SetBooleanProperty (SDL_GetWindowProperties (sdlWindow), "Lime.KeepOnFocusLoss", !value);

		// SDLApplication sets SDL's hint for the window that gains focus, which is the only one that
		// can lose it, so a window that has focus now sets it itself
		if (SDL_GetKeyboardFocus () == sdlWindow) {

			SDL_SetHint (SDL_HINT_VIDEO_MINIMIZE_ON_FOCUS_LOSS, value ? "auto" : "0");

		}

	}


	void SDLWindow::SetMouseLock (bool mouseLock) {

		if (mouseLock) {

			SDL_SetWindowRelativeMouseMode (sdlWindow, true);

		} else {

			SDL_SetWindowRelativeMouseMode (sdlWindow, false);

		}

	}


	void SDLWindow::SetOpacity (float opacity) {

		SDL_SetWindowOpacity (sdlWindow, opacity);

	}


	bool SDLWindow::SetResizable (bool resizable) {

		#ifndef EMSCRIPTEN

		if (resizable) {

			SDL_SetWindowResizable (sdlWindow, true);

		} else {

			SDL_SetWindowResizable (sdlWindow, false);

		}

		return (SDL_GetWindowFlags (sdlWindow) & SDL_WINDOW_RESIZABLE);

		#else

		return resizable;

		#endif

	}


	void SDLWindow::SetTextInputEnabled (bool enabled) {

		if (enabled) {

			SDL_StartTextInput (sdlWindow);

		} else {

			SDL_StopTextInput (sdlWindow);

		}

	}


	void SDLWindow::SetTextInputRect (Rectangle * rect) {

		SDL_Rect bounds = { 0, 0, 0, 0 };

		if (rect) {

			int dpi = SDLDisplay::GetWindowDPI (sdlWindow);
			bounds.x = SDLDisplay::ToPixels ((int)rect->x, dpi);
			bounds.y = SDLDisplay::ToPixels ((int)rect->y, dpi);
			bounds.w = SDLDisplay::ToPixels ((int)rect->width, dpi);
			bounds.h = SDLDisplay::ToPixels ((int)rect->height, dpi);

		}

		SDL_SetTextInputArea (sdlWindow, &bounds, 0);
	}


	void SDLWindow::SetTextInputType (int type, int returnKey) {

		SDLScreenKeyboard::SetType (sdlWindow, type, returnKey);

	}


	void SDLWindow::SetVSyncMode (int vsyncMode) {

		requestedVSyncMode = vsyncMode;
		activeSwapInterval = 0;

		if (useVulkan) {

			switch (vsyncMode) {

				case 1:
					activeSwapInterval = 1;
					flags |= WINDOW_FLAG_VSYNC;
					break;

				case 2:
					activeSwapInterval = -1;
					flags |= WINDOW_FLAG_VSYNC;
					break;

				case 3:
					activeSwapInterval = 1;
					flags |= WINDOW_FLAG_VSYNC;
					break;

				default:
					flags &= ~WINDOW_FLAG_VSYNC;
					break;

			}

			return;

		}

		if (!sdlWindow || !context || sdlRenderer) {

			flags &= ~WINDOW_FLAG_VSYNC;
			return;

		}

		SDL_Window* oldWindow = SDL_GL_GetCurrentWindow ();
		SDL_GLContext oldContext = SDL_GL_GetCurrentContext ();
		bool restoreContext = (oldWindow != sdlWindow || oldContext != context);

		if (restoreContext) {

			SDL_GL_MakeCurrent (sdlWindow, context);

		}

		switch (vsyncMode) {

			case 1:

				if (SDL_GL_SetSwapInterval (1)) {

					activeSwapInterval = 1;

				}

				break;

			case 2:
			case 3:

				if (SDL_GL_SetSwapInterval (-1)) {

					activeSwapInterval = -1;

				} else if (SDL_GL_SetSwapInterval (1)) {

					activeSwapInterval = 1;

				}

				break;

			default:

				SDL_GL_SetSwapInterval (0);
				activeSwapInterval = 0;
				break;

		}

		if (activeSwapInterval == 0) {

			SDL_GL_SetSwapInterval (0);
			flags &= ~WINDOW_FLAG_VSYNC;

		} else {

			flags |= WINDOW_FLAG_VSYNC;

		}

		if (restoreContext && oldWindow && oldContext) {

			SDL_GL_MakeCurrent (oldWindow, oldContext);

		}
	}


	const char* SDLWindow::SetTitle (const char* title) {

		SDL_SetWindowTitle (sdlWindow, title);

		return title;

	}


	bool SDLWindow::SetAlwaysOnTop (bool alwaysOnTop) {

		if (alwaysOnTop) {

			SDL_SetWindowAlwaysOnTop (sdlWindow, true);

		} else {

			SDL_SetWindowAlwaysOnTop (sdlWindow, false);

		}

		return alwaysOnTop;

	}


	void SDLWindow::WarpMouse (int x, int y) {

		int dpi = SDLDisplay::GetWindowDPI (sdlWindow);
		SDL_WarpMouseInWindow (sdlWindow, (float)SDLDisplay::ToPixels (x, dpi), (float)SDLDisplay::ToPixels (y, dpi));

	}


	Window* CreateWindow (Application* application, int width, int height, int flags, const char* title, int x, int y, int display) {

		SDLWindow* window = new SDLWindow (application, width, height, flags, title, x, y, display);

		if (!window->sdlWindow) {

			// Cleanup can replace SDL's error before Haxe reads it.
			char* error = SDL_strdup (SDL_GetError ());
			delete window;
			if (error) {

				SDL_SetError ("%s", error);
				SDL_free (error);

			}
			return 0;

		}

		return window;

	}


	const char* GetWindowCreationError () {

		return SDL_GetError ();

	}


	void AlertWindow (const char* message, const char* title) {

		SDL_ShowSimpleMessageBox (SDL_MESSAGEBOX_ERROR, title ? title : "Lime", message, NULL);

	}


}
