#ifndef LIME_SDL_DISPLAY_H
#define LIME_SDL_DISPLAY_H


#include <SDL3/SDL.h>
#include <system/DisplayMode.h>


namespace lime {


	// Lime numbers displays from 0, where SDL 3 gives each an ID, and measures windows and displays in points on every
	// platform, where SDL 3 measures them in pixels on Windows. SDL 2 converted between the two, and this does as it
	// did: a display's own position stays in pixels, as displays side by side may differ in scale, and everything on a
	// display is measured from there in points.
	class SDLDisplay {

		public:

			// Whether Windows lets the application draw at each display's own scale. Points are pixels until it does,
			// and on every other platform
			static void AllowScaling ();
			static bool IsScaled ();

			static int GetCount ();
			// 0 where there is no display with the index, and -1 where there is none with the ID
			static SDL_DisplayID GetID (int index);
			static int GetIndex (SDL_DisplayID displayID);

			// In points
			static bool GetBounds (SDL_DisplayID displayID, SDL_Rect* bounds);
			static void GetMode (const SDL_DisplayMode* sdlMode, DisplayMode* mode);

			// 96 where a point is a pixel, which is everywhere but on Windows
			static int GetDPI (SDL_DisplayID displayID);
			static int GetWindowDPI (SDL_Window* window);

			static int ToPixels (int points, int dpi);
			static int ToPoints (int pixels, int dpi);
			static double ToPoints (double pixels, int dpi);

			// Positions on the desktop. Gives the DPI of the display the position is on
			static int PositionToPixels (int* x, int* y);
			static int PositionToPoints (int* x, int* y);

			// SDL's own window calls, in points
			static void GetWindowPosition (SDL_Window* window, int* x, int* y);
			static void GetWindowSize (SDL_Window* window, int* width, int* height);
			static void SetWindowPosition (SDL_Window* window, int x, int y);
			static void SetWindowSize (SDL_Window* window, int width, int height);

	};


}


#endif
