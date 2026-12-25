#include "SDLKeyCode.h"
#include <ui/KeyCode.h>


namespace lime {


	struct ScanCodePair {

		SDL_Scancode sdl;
		int32_t lime;

	};


	// Every key whose number differs. Going back to SDL 3 takes the first with Lime's number
	static const ScanCodePair movedKeys[] = {

		{ SDL_SCANCODE_MEDIA_NEXT_TRACK, 258 },
		{ SDL_SCANCODE_MEDIA_PREVIOUS_TRACK, 259 },
		{ SDL_SCANCODE_MEDIA_STOP, 260 },
		{ SDL_SCANCODE_MEDIA_PLAY_PAUSE, 261 },
		{ SDL_SCANCODE_MEDIA_PLAY, 261 },
		{ SDL_SCANCODE_MEDIA_SELECT, 263 },
		{ SDL_SCANCODE_AC_SEARCH, 268 },
		{ SDL_SCANCODE_AC_HOME, 269 },
		{ SDL_SCANCODE_AC_BACK, 270 },
		{ SDL_SCANCODE_AC_FORWARD, 271 },
		{ SDL_SCANCODE_AC_STOP, 272 },
		{ SDL_SCANCODE_AC_REFRESH, 273 },
		{ SDL_SCANCODE_AC_BOOKMARKS, 274 },
		{ SDL_SCANCODE_MEDIA_EJECT, 281 },
		{ SDL_SCANCODE_SLEEP, 282 },
		{ SDL_SCANCODE_MEDIA_REWIND, 285 },
		{ SDL_SCANCODE_MEDIA_FAST_FORWARD, 286 }

	};

	static const int movedKeyCount = sizeof (movedKeys) / sizeof (movedKeys[0]);

	// Between these two, either SDL's numbers may be another key's, or no key's
	static const int32_t FIRST_MOVED_KEY = 258;
	static const int32_t LAST_MOVED_KEY = 286;

	// SDL 2's key for muting, where SDL 3 has only the keyboard's own
	static const int32_t LIME_AUDIO_MUTE = 262;


	int32_t SDLKeyCode::FromSDLScancode (SDL_Scancode scancode) {

		if ((int32_t)scancode < FIRST_MOVED_KEY || (int32_t)scancode > LAST_MOVED_KEY) return (int32_t)scancode;

		for (int i = 0; i < movedKeyCount; i++) {

			if (movedKeys[i].sdl == scancode) return movedKeys[i].lime;

		}

		return 0;

	}


	SDL_Scancode SDLKeyCode::ToSDLScancode (int32_t scanCode) {

		if (scanCode < 0 || scanCode >= SDL_SCANCODE_COUNT) return SDL_SCANCODE_UNKNOWN;
		if (scanCode < FIRST_MOVED_KEY || scanCode > LAST_MOVED_KEY) return (SDL_Scancode)scanCode;
		if (scanCode == LIME_AUDIO_MUTE) return SDL_SCANCODE_MUTE;

		for (int i = 0; i < movedKeyCount; i++) {

			if (movedKeys[i].lime == scanCode) return movedKeys[i].sdl;

		}

		return SDL_SCANCODE_UNKNOWN;

	}


	int32_t SDLKeyCode::FromSDL (SDL_Keycode keyCode) {

		if (!(keyCode & SDLK_SCANCODE_MASK)) return (int32_t)keyCode;

		int32_t scanCode = FromSDLScancode ((SDL_Scancode)(keyCode & ~SDLK_SCANCODE_MASK));
		return scanCode ? (scanCode | (int32_t)SDLK_SCANCODE_MASK) : 0;

	}


	SDL_Keycode SDLKeyCode::ToSDL (int32_t keyCode) {

		if (!(keyCode & SDLK_SCANCODE_MASK)) return (SDL_Keycode)keyCode;

		SDL_Scancode scancode = ToSDLScancode (keyCode & ~(int32_t)SDLK_SCANCODE_MASK);
		return scancode == SDL_SCANCODE_UNKNOWN ? SDLK_UNKNOWN : SDL_SCANCODE_TO_KEYCODE (scancode);

	}


	const char* SDLKeyCode::GetName (int32_t keyCode) {

		return SDL_GetKeyName (ToSDL (keyCode));

	}


	int32_t KeyCode::FromScanCode (int32_t scanCode) {

		SDL_Scancode scancode = SDLKeyCode::ToSDLScancode (scanCode);

		// A key Lime names and SDL 3 doesn't. No layout gives it a character
		if (scancode == SDL_SCANCODE_UNKNOWN || scanCode == LIME_AUDIO_MUTE) {

			return (scanCode >= FIRST_MOVED_KEY && scanCode <= LAST_MOVED_KEY) ? (scanCode | (int32_t)SDLK_SCANCODE_MASK) : 0;

		}

		// As a key event has it
		return SDLKeyCode::FromSDL (SDL_GetKeyFromScancode (scancode, SDL_KMOD_NONE, true));

	}


	int32_t KeyCode::ToScanCode (int32_t keyCode) {

		// SDL 3 gives one of the scan codes that has no key
		if (keyCode == (int32_t)SDLK_UNKNOWN) return 0;

		if (keyCode & SDLK_SCANCODE_MASK) {

			int32_t scanCode = keyCode & ~(int32_t)SDLK_SCANCODE_MASK;
			if (scanCode >= FIRST_MOVED_KEY && scanCode <= LAST_MOVED_KEY) return scanCode;

		}

		SDL_Keycode sdlKey = SDLKeyCode::ToSDL (keyCode);
		SDL_Scancode scancode = SDL_GetScancodeFromKey (sdlKey, NULL);

		// SDL 3 takes the number out of any key code with the mask, also where no key has that code
		if ((keyCode & SDLK_SCANCODE_MASK) && SDL_GetKeyFromScancode (scancode, SDL_KMOD_NONE, true) != sdlKey) return 0;

		return SDLKeyCode::FromSDLScancode (scancode);

	}


}
