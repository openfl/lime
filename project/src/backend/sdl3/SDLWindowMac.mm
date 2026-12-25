#ifdef HX_MACOS

#import <Cocoa/Cocoa.h>
#import <OpenGL/OpenGL.h>
#include <SDL3/SDL.h>

namespace lime {

	static NSWindow* GetCocoaWindow (SDL_Window* window) {

		return window ? (__bridge NSWindow*)SDL_GetPointerProperty (SDL_GetWindowProperties (window), SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, NULL) : nil;

	}

	void SetCocoaWindowAppearance (SDL_Window* native, int appearance) {
		@autoreleasepool {
			NSWindow* window = GetCocoaWindow (native);
			if (!window) return;
			if (@available(macOS 10.14, *)) {
				window.appearance = appearance == 0 ? nil : [NSAppearance appearanceNamed:appearance == 2 ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
			}
		}
	}

	int GetCocoaWindowAppearance (SDL_Window* native) {
		@autoreleasepool {
			NSWindow* window = GetCocoaWindow (native);
			if (!window) return 0;
			if (@available(macOS 10.14, *)) {
				NSAppearance* appearance = [window effectiveAppearance];
				NSString* match = [appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
				return [match isEqualToString:NSAppearanceNameDarkAqua] ? 2 : 1;
			}
			return 0;
		}
	}


	bool EnableTransparentWindow (SDL_Window* sdlWindow) {

		@autoreleasepool {

			NSWindow* window = GetCocoaWindow (sdlWindow);
			if (!window) return false;

			[window setOpaque:NO];
			[window setBackgroundColor:[NSColor clearColor]];

			NSView* contentView = [window contentView];
			if (contentView && [contentView layer]) {

				[[contentView layer] setOpaque:NO];
				[[contentView layer] setBackgroundColor:[[NSColor clearColor] CGColor]];

			}

			return true;

		}

	}


	void EnableTransparentOpenGLSurface () {

		@autoreleasepool {

			NSOpenGLContext* context = [NSOpenGLContext currentContext];
			if (!context) return;

			GLint opaque = 0;
			[context setValues:&opaque forParameter:NSOpenGLCPSurfaceOpacity];

		}

	}


}

#endif
