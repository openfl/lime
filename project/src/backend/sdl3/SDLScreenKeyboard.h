#ifndef LIME_SDL_SCREEN_KEYBOARD_H
#define LIME_SDL_SCREEN_KEYBOARD_H


#include <SDL3/SDL.h>
#include <ui/WindowEvent.h>


namespace lime {


	// The keyboard the system shows on the screen for text input, on Android and iOS, which SDL 2 tells
	// nothing of. The platform's code pushes it as an event from the thread it runs on, and the
	// application's loop takes it, as a window event for the window it covers.
	class SDLScreenKeyboard {

		public:

			static void Init ();
			static bool ProcessEvent (SDL_Event* event, WindowEvent* windowEvent);
			static bool Push (Uint32 windowID, bool shown, int x, int y, int width, int height);
			static void SetType (SDL_Window* window, int type, int returnKey);

		private:

			static void Observe ();

	};


}


#endif
