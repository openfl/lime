#include "SDLDisplay.h"

#if defined (HX_WINDOWS) && !defined (HX_WINRT)
#include <windows.h>
#endif


namespace lime {


	static const int POINT_DPI = 96;

	static bool scalingAllowed = false;


	void SDLDisplay::AllowScaling () {

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)
		scalingAllowed = true;
		#endif

	}


	bool SDLDisplay::IsScaled () {

		return scalingAllowed;

	}


	int SDLDisplay::GetCount () {

		int count = 0;
		SDL_free (SDL_GetDisplays (&count));
		return count;

	}


	SDL_DisplayID SDLDisplay::GetID (int index) {

		int count = 0;
		SDL_DisplayID* displays = SDL_GetDisplays (&count);
		SDL_DisplayID displayID = (displays && index >= 0 && index < count) ? displays[index] : 0;

		SDL_free (displays);
		return displayID;

	}


	int SDLDisplay::GetIndex (SDL_DisplayID displayID) {

		int count = 0;
		int index = -1;
		SDL_DisplayID* displays = SDL_GetDisplays (&count);

		for (int i = 0; displays && i < count; i++) {

			if (displays[i] == displayID) {

				index = i;
				break;

			}

		}

		SDL_free (displays);
		return index;

	}


	bool SDLDisplay::GetBounds (SDL_DisplayID displayID, SDL_Rect* bounds) {

		if (!SDL_GetDisplayBounds (displayID, bounds)) return false;

		int dpi = GetDPI (displayID);
		bounds->w = ToPoints (bounds->w, dpi);
		bounds->h = ToPoints (bounds->h, dpi);
		return true;

	}


	void SDLDisplay::GetMode (const SDL_DisplayMode* sdlMode, DisplayMode* mode) {

		mode->width = sdlMode->w;
		mode->height = sdlMode->h;

		// SDL 3 gives the exact rate, as 59.94, which Lime has as a whole number
		mode->refreshRate = (int)SDL_lroundf (sdlMode->refresh_rate);

		switch (sdlMode->format) {

			case SDL_PIXELFORMAT_ARGB8888:

				mode->pixelFormat = ARGB32;
				break;

			case SDL_PIXELFORMAT_BGRA8888:
			case SDL_PIXELFORMAT_BGRX8888:

				mode->pixelFormat = BGRA32;
				break;

			default:

				mode->pixelFormat = RGBA32;

		}

	}


	int SDLDisplay::GetDPI (SDL_DisplayID displayID) {

		if (!scalingAllowed) return POINT_DPI;

		float scale = SDL_GetDisplayContentScale (displayID);
		return scale > 0 ? (int)SDL_lroundf (scale * POINT_DPI) : POINT_DPI;

	}


	int SDLDisplay::GetWindowDPI (SDL_Window* window) {

		if (!scalingAllowed || !window) return POINT_DPI;

		#if defined (HX_WINDOWS) && !defined (HX_WINRT)
		// From Windows 10 1607 on. A window being moved has the scale Windows gives it before SDL has heard of it
		typedef UINT (WINAPI *GetDpiForWindowFunc) (HWND);
		static GetDpiForWindowFunc getDpiForWindow = (GetDpiForWindowFunc)GetProcAddress (GetModuleHandleW (L"user32.dll"), "GetDpiForWindow");

		HWND hwnd = (HWND)SDL_GetPointerProperty (SDL_GetWindowProperties (window), SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL);
		int dpi = (hwnd && getDpiForWindow) ? (int)getDpiForWindow (hwnd) : 0;
		if (dpi > 0) return dpi;
		#endif

		return GetDPI (SDL_GetDisplayForWindow (window));

	}


	int SDLDisplay::ToPixels (int points, int dpi) {

		return dpi == POINT_DPI ? points : (int)SDL_lround ((double)points * dpi / POINT_DPI);

	}


	int SDLDisplay::ToPoints (int pixels, int dpi) {

		return dpi == POINT_DPI ? pixels : (int)SDL_lround ((double)pixels * POINT_DPI / dpi);

	}


	double SDLDisplay::ToPoints (double pixels, int dpi) {

		return dpi == POINT_DPI ? pixels : pixels * POINT_DPI / dpi;

	}


	// The display a position is on, or the nearest to it, whose bounds are given in points or in pixels as the position is
	static SDL_DisplayID FindDisplay (int x, int y, bool inPoints, SDL_Rect* found) {

		int count = 0;
		SDL_DisplayID* displays = SDL_GetDisplays (&count);
		SDL_DisplayID nearest = 0;
		double nearestDistance = 0;

		for (int i = 0; displays && i < count; i++) {

			SDL_Rect bounds;
			if (!(inPoints ? SDLDisplay::GetBounds (displays[i], &bounds) : SDL_GetDisplayBounds (displays[i], &bounds))) continue;

			double distanceX = x < bounds.x ? bounds.x - (double)x : (x >= bounds.x + bounds.w ? (double)x - (bounds.x + bounds.w - 1) : 0);
			double distanceY = y < bounds.y ? bounds.y - (double)y : (y >= bounds.y + bounds.h ? (double)y - (bounds.y + bounds.h - 1) : 0);
			double distance = distanceX * distanceX + distanceY * distanceY;

			if (nearest == 0 || distance < nearestDistance) {

				nearest = displays[i];
				nearestDistance = distance;
				*found = bounds;

			}

		}

		SDL_free (displays);
		return nearest;

	}


	int SDLDisplay::PositionToPixels (int* x, int* y) {

		SDL_Rect bounds;
		if (!scalingAllowed) return POINT_DPI;

		SDL_DisplayID displayID = FindDisplay (*x, *y, true, &bounds);
		if (!displayID) return POINT_DPI;

		int dpi = GetDPI (displayID);
		*x = bounds.x + ToPixels (*x - bounds.x, dpi);
		*y = bounds.y + ToPixels (*y - bounds.y, dpi);
		return dpi;

	}


	int SDLDisplay::PositionToPoints (int* x, int* y) {

		SDL_Rect bounds;
		if (!scalingAllowed) return POINT_DPI;

		SDL_DisplayID displayID = FindDisplay (*x, *y, false, &bounds);
		if (!displayID) return POINT_DPI;

		int dpi = GetDPI (displayID);
		*x = bounds.x + ToPoints (*x - bounds.x, dpi);
		*y = bounds.y + ToPoints (*y - bounds.y, dpi);
		return dpi;

	}


	void SDLDisplay::GetWindowPosition (SDL_Window* window, int* x, int* y) {

		*x = 0;
		*y = 0;
		if (SDL_GetWindowPosition (window, x, y)) PositionToPoints (x, y);

	}


	void SDLDisplay::GetWindowSize (SDL_Window* window, int* width, int* height) {

		*width = 0;
		*height = 0;
		if (!SDL_GetWindowSize (window, width, height)) return;

		int dpi = GetWindowDPI (window);
		*width = ToPoints (*width, dpi);
		*height = ToPoints (*height, dpi);

	}


	void SDLDisplay::SetWindowPosition (SDL_Window* window, int x, int y) {

		int width, height;
		GetWindowSize (window, &width, &height);
		int dpi = GetWindowDPI (window);

		PositionToPixels (&x, &y);
		SDL_SetWindowPosition (window, x, y);

		// On a display of another scale it keeps its size in points, where SDL 3 keeps its pixels
		if (GetWindowDPI (window) != dpi && !(SDL_GetWindowFlags (window) & (SDL_WINDOW_FULLSCREEN | SDL_WINDOW_MAXIMIZED | SDL_WINDOW_MINIMIZED))) {

			SetWindowSize (window, width, height);

		}

	}


	void SDLDisplay::SetWindowSize (SDL_Window* window, int width, int height) {

		int dpi = GetWindowDPI (window);
		SDL_SetWindowSize (window, ToPixels (width, dpi), ToPixels (height, dpi));

	}


}
