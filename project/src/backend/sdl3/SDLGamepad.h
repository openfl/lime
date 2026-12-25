#ifndef LIME_SDL_GAMEPAD_H
#define LIME_SDL_GAMEPAD_H


#include <SDL3/SDL.h>
#include <ui/Gamepad.h>
#include <map>


namespace lime {


	class SDLGamepad {

		public:

			static bool Connect (int deviceID);
			static int GetInstanceID (int deviceID);
			static bool Disconnect (int id);
			// Lime's button for SDL's. A, B, X and Y are the buttons with those letters on them
			static int GetButton (int id, int button);

	};


}


#endif