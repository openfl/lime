#include "SDLScreenKeyboard.h"
#include "SDLApplication.h"
#include <ui/Window.h>

#ifdef ANDROID
#include <jni.h>
#endif


namespace lime {


	// Registered as the first application starts
	static Uint32 screenKeyboardEventType = 0;

	// The window the keyboard was last over, for an event that names no window while none has the
	// keyboard focus, as when the keyboard is hidden as the application goes to the background
	static Uint32 lastWindowID = 0;


	void SDLScreenKeyboard::Init () {

		if (screenKeyboardEventType == 0) {

			screenKeyboardEventType = SDL_RegisterEvents (1);

			// The first type registered is SDL_USEREVENT, which other code may push by name
			if (screenKeyboardEventType == SDL_USEREVENT) {

				screenKeyboardEventType = SDL_RegisterEvents (1);

			}

			if (screenKeyboardEventType == (Uint32)-1) {

				screenKeyboardEventType = 0;

			}

		}

		Observe ();

	}


	bool SDLScreenKeyboard::ProcessEvent (SDL_Event* event, WindowEvent* windowEvent) {

		if (screenKeyboardEventType == 0 || event->type != screenKeyboardEventType) return false;

		int* area = (int*)event->user.data1;
		Uint32 windowID = event->user.windowID;

		if (windowID == 0) {

			// The platform's code can't tell SDL's windows apart, and the keyboard types into the window
			// with the keyboard focus
			SDL_Window* window = SDL_GetKeyboardFocus ();
			windowID = window ? SDL_GetWindowID (window) : lastWindowID;

		}

		if (SDL_GetWindowFromID (windowID)) {

			lastWindowID = windowID;

		}

		windowEvent->type = event->user.code ? WINDOW_SCREEN_KEYBOARD_SHOW : WINDOW_SCREEN_KEYBOARD_HIDE;
		windowEvent->windowID = windowID;
		windowEvent->x = area ? area[0] : 0;
		windowEvent->y = area ? area[1] : 0;
		windowEvent->width = area ? area[2] : 0;
		windowEvent->height = area ? area[3] : 0;

		SDL_free (area);
		return true;

	}


	// From any thread. A window ID of 0 is the window with the keyboard focus as the loop takes the event.
	bool SDLScreenKeyboard::Push (Uint32 windowID, bool shown, int x, int y, int width, int height) {

		if (screenKeyboardEventType == 0) return false;

		SDL_Event event;
		SDL_zero (event);
		event.type = screenKeyboardEventType;
		event.user.windowID = windowID;
		event.user.code = shown ? 1 : 0;

		if (shown) {

			// The loop frees it once it has taken the event
			int* area = (int*)SDL_malloc (4 * sizeof (int));
			if (!area) return false;

			area[0] = x;
			area[1] = y;
			area[2] = width;
			area[3] = height;
			event.user.data1 = area;

		}

		if (SDL_PushEvent (&event) == 1) {

			#if defined(HX_WINDOWS) && !defined(HX_WINRT)
			// The loop's wait on Windows is its own, which SDL's queue doesn't end
			SDLApplication::Wake ();
			#endif

			return true;

		}

		SDL_free (event.user.data1);
		return false;

	}


	#if !defined(IPHONE) || defined(APPLETV)
	// iOS observes UIKit's notifications, in SDLScreenKeyboardUIKit.mm. Android's GameActivity calls in
	// through JNI, below.
	void SDLScreenKeyboard::Observe () {}

	// Only iOS is told here what the keyboard types. Android's GameActivity is told by Haxe
	void SDLScreenKeyboard::SetType (SDL_Window* window, int type, int returnKey) {}
	#endif


	bool SupportsScreenKeyboard () {

		return SDL_HasScreenKeyboardSupport () == SDL_TRUE;

	}


}


#ifdef ANDROID
extern "C" {

	// From GameActivity, on Android's UI thread, as the keyboard is shown, moves or is hidden, with the area
	// it covers in the pixels of SDL's surface
	JNIEXPORT void JNICALL Java_org_haxe_lime_GameActivity_onNativeScreenKeyboard (JNIEnv* env, jclass cls, jboolean shown, jint x, jint y, jint width, jint height) {

		lime::SDLScreenKeyboard::Push (0, shown == JNI_TRUE, x, y, width, height);

	}

}
#endif
