#ifndef LIME_SDL_KEY_CODE_H
#define LIME_SDL_KEY_CODE_H


#include <SDL3/SDL.h>
#include <stdint.h>


namespace lime {


	// Lime's KeyCode and ScanCode have the numbers SDL 2 gave the media, browser and power keys, which mobile builds
	// still use and applications may have saved. SDL 3 gave some of those keys other numbers, and has none for others.
	class SDLKeyCode {

		public:

			static int32_t FromSDL (SDL_Keycode keyCode);
			static SDL_Keycode ToSDL (int32_t keyCode);

			// 0 for a key the other side has no number for
			static int32_t FromSDLScancode (SDL_Scancode scancode);
			static SDL_Scancode ToSDLScancode (int32_t scanCode);

			// A key's name, by Lime's number
			static const char* GetName (int32_t keyCode);

	};


}


#endif
