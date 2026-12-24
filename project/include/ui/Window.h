#ifndef LIME_UI_WINDOW_H
#define LIME_UI_WINDOW_H


#ifdef CreateWindow
#undef CreateWindow
#endif

#include <app/Application.h>
#include <graphics/ImageBuffer.h>
#include <math/Rectangle.h>
#include <system/CFFI.h>
#include <system/DisplayMode.h>
#include <ui/Cursor.h>
#include <stdint.h>

#ifdef CreateWindow
#undef CreateWindow
#endif


namespace lime {


	class VulkanRenderer;


	class Window {


		public:

			virtual ~Window () {};

			virtual void Alert (const char* message, const char* title) = 0;
			virtual void Close () = 0;
			virtual void ContextFlip () = 0;
			virtual void* ContextLock (bool useCFFIValue) = 0;
			virtual void ContextMakeCurrent () = 0;
			virtual void ContextUnlock () = 0;
			virtual void Focus () = 0;
			// Stacking and dragging, where the platform's own window can do them. StartMoveResize moves the window
			// for edges 0, or resizes it by the edges (1 top, 2 bottom, 4 left, 8 right) while the button is held.
			virtual bool OrderRelative (Window* other, bool above) = 0;
			virtual bool OrderToBack () = 0;
			virtual bool StartMoveResize (int edges) = 0;
			virtual void* GetContext () = 0;
			virtual const char* GetContextType () = 0;
			// virtual Cursor GetCursor () = 0;
			virtual int GetDisplay () = 0;
			virtual void GetDisplayMode (DisplayMode* displayMode) = 0;
			virtual int GetHeight () = 0;
			virtual uint32_t GetID () = 0;
			virtual bool Flash (int mode) { return false; }
			virtual bool GetFullscreen () { return false; }
			virtual bool GetKeyboardGrab () { return false; }
			virtual bool GetMinimizeOnFocusLoss () { return true; }
			virtual bool GetMouseLock () = 0;
			virtual bool GetMouseRect (int* x, int* y, int* width, int* height) { return false; }
			virtual int GetNativeHandle (void** handle, void** display) { return 0; }
			virtual float GetOpacity () = 0;
			virtual double GetScale () = 0;
			virtual bool GetTextInputEnabled () = 0;
			virtual bool GetTransparent () { return false; }
			virtual int GetWidth () = 0;
			virtual int GetX () = 0;
			virtual int GetY () = 0;
			virtual void Move (int x, int y) = 0;
			virtual int PopupMenu (const unsigned char* data, int length, int x, int y, bool atCursor) { return 0; }
			virtual void ReadPixels (ImageBuffer *buffer, Rectangle *rect) = 0;
			virtual void Resize (int width, int height) = 0;
			virtual void SetMinimumSize (int width, int height) = 0;
			virtual void SetMaximumSize (int width, int height) = 0;
			virtual bool SetBorderless (bool borderless) = 0;
			virtual void SetCursor (Cursor cursor) = 0;
			virtual bool SetCustomCursor (ImageBuffer *imageBuffer, int hotSpotX, int hotSpotY) { return false; }
			virtual void SetDisplayMode (DisplayMode* displayMode) = 0;
			virtual bool SetFullscreen (bool fullscreen) = 0;
			virtual void SetIcon (ImageBuffer *imageBuffer) = 0;
			virtual bool SetMaximized (bool minimized) = 0;
			virtual bool SetMenu (const unsigned char* data, int length) { return false; }
			virtual bool SetMinimized (bool minimized) = 0;
			virtual void SetKeyboardGrab (bool keyboardGrab) {}
			virtual void SetMinimizeOnFocusLoss (bool value) {}
			virtual void SetMouseLock (bool mouseLock) = 0;
			virtual void SetMouseRect (int x, int y, int width, int height) {}
			virtual void SetOpacity (float opacity) = 0;
			virtual bool SetResizable (bool resizable) = 0;
			virtual void SetTextInputEnabled (bool enable) = 0;
			virtual void SetTextInputRect (Rectangle *rect) = 0;
			// What the keyboard on the screen is told of the text it types: the kinds and keys are NativeWindow's
			virtual void SetTextInputType (int type, int returnKey) {}
			virtual const char* SetTitle (const char* title) = 0;
			virtual void SetVSyncMode (int vsyncMode) {}
			virtual bool SetVisible (bool visible) = 0;
			virtual bool SetAlwaysOnTop (bool alwaysOnTop) = 0;
			virtual void WarpMouse (int x, int y) = 0;
			virtual int GetVSyncInterval () const { return 0; }
			virtual int GetRequestedVSyncMode () const { return 0; }
			virtual double GetRefreshRate () const { return 60.0; }
			virtual uint64_t CreateVulkanSurface (uintptr_t instance) { return 0; }
			virtual void GetVulkanDrawableSize (int* width, int* height) {

				if (width) *width = 0;
				if (height) *height = 0;

			}
			virtual bool GetVulkanInstanceExtensions (unsigned int* count, const char** names) { return false; }
			virtual void* GetVulkanInstanceProcAddr () { return 0; }
			// Counts a Vulkan present as a swap, so vsync paces the frame loop as it does swaps. One to a
			// swapchain that doesn't wait for the display, as a mailbox one, isn't paced
			virtual void NoteVulkanPresent (bool paced = true) {}
			// Around a Vulkan acquire or present, which wait for the display as a swap does, and are timed as one
			virtual void EnterVulkanSwap () {}
			virtual void ExitVulkanSwap () {}

			Application* currentApplication;
			int flags;
			// The renderer that last presented to this window, which readPixels reads through
			VulkanRenderer* presentingVulkanRenderer = 0;


	};


	Window* CreateWindow (Application* application, int width, int height, int flags, const char* title, int x = 0, int y = 0, int display = 0);

	// A collected window is deleted on the main thread, at the loop's next turn, as its finalizer runs on the
	// collector's thread, and deleting it changed the application's window list and loop settings there (#2625)
	void QueueWindowDeletion (Window* window);
	void DeleteQueuedWindows ();
	const char* GetWindowCreationError ();
	bool SupportsScreenKeyboard ();
	void AlertWindow (const char* message, const char* title);
	void SetWindowAppearance (Window* window, int appearance);
	int GetWindowAppearance (Window* window);


	enum WindowFlags {

		WINDOW_FLAG_FULLSCREEN = 0x00000001,
		WINDOW_FLAG_BORDERLESS = 0x00000002,
		WINDOW_FLAG_RESIZABLE = 0x00000004,
		WINDOW_FLAG_HARDWARE = 0x00000008,
		WINDOW_FLAG_VSYNC = 0x00000010,
		WINDOW_FLAG_HW_AA = 0x00000020,
		WINDOW_FLAG_HW_AA_HIRES = 0x00000060,
		WINDOW_FLAG_ALLOW_SHADERS = 0x00000080,
		WINDOW_FLAG_REQUIRE_SHADERS = 0x00000100,
		WINDOW_FLAG_DEPTH_BUFFER = 0x00000200,
		WINDOW_FLAG_STENCIL_BUFFER = 0x00000400,
		WINDOW_FLAG_ALLOW_HIGHDPI = 0x00000800,
		WINDOW_FLAG_HIDDEN = 0x00001000,
		WINDOW_FLAG_MINIMIZED = 0x00002000,
		WINDOW_FLAG_MAXIMIZED = 0x00004000,
		WINDOW_FLAG_ALWAYS_ON_TOP = 0x00008000,
		WINDOW_FLAG_COLOR_DEPTH_32_BIT = 0x00010000,
		WINDOW_FLAG_VULKAN = 0x00020000,
		WINDOW_FLAG_TRANSPARENT = 0x00040000,
		WINDOW_FLAG_SOFTWARE_OPENGL = 0x00080000,
		WINDOW_FLAG_POSITION_X = 0x00100000,
		WINDOW_FLAG_POSITION_Y = 0x00200000,
		WINDOW_FLAG_KEEP_COMPOSITOR = 0x00400000,
		WINDOW_FLAG_GLES2 = 0x00800000

	};


	enum WindowHandleType {

		WINDOW_HANDLE_NONE = 0,
		WINDOW_HANDLE_WINDOWS = 1,
		WINDOW_HANDLE_COCOA = 2,
		WINDOW_HANDLE_X11 = 3,
		WINDOW_HANDLE_WAYLAND = 4,
		WINDOW_HANDLE_UIKIT = 5,
		WINDOW_HANDLE_ANDROID = 6

	};

}


#endif
