#import <UIKit/UIKit.h>
#include "SDLScreenKeyboard.h"
#include <SDL_syswm.h>
#include <math.h>


namespace lime {


	// The view SDL draws a window in, whose points are the window's coordinates
	static UIView* GetView (SDL_Window* window) {

		SDL_SysWMinfo info;
		SDL_VERSION (&info.version);

		if (!window || !SDL_GetWindowWMInfo (window, &info) || info.subsystem != SDL_SYSWM_UIKIT) return nil;

		UIWindow* uiWindow = info.info.uikit.window;
		return uiWindow.rootViewController.view;

	}


	void SDLScreenKeyboard::Observe () {

		static bool observing = false;
		if (observing) return;
		observing = true;

		NSNotificationCenter* center = [NSNotificationCenter defaultCenter];

		// Posted as the keyboard is shown, and again as its frame changes while it is, on the main thread,
		// which the application's loop runs on
		[center addObserverForName:UIKeyboardWillShowNotification object:nil queue:nil usingBlock:^(NSNotification* notification) {

			SDL_Window* window = SDL_GetKeyboardFocus ();
			UIView* view = GetView (window);
			NSValue* value = [notification.userInfo objectForKey:UIKeyboardFrameEndUserInfoKey];

			if (!view || !view.window || !value) return;

			// The frame is in the screen's coordinates. SDL moves the view up to keep the text input
			// rectangle clear of the keyboard, and the view's coordinates follow it.
			CGRect frame = [view convertRect:[value CGRectValue] fromCoordinateSpace:view.window.screen.coordinateSpace];

			int left = (int)floor (CGRectGetMinX (frame));
			int top = (int)floor (CGRectGetMinY (frame));
			int right = (int)ceil (CGRectGetMaxX (frame));
			int bottom = (int)ceil (CGRectGetMaxY (frame));

			SDLScreenKeyboard::Push (SDL_GetWindowID (window), true, left, top, right - left, bottom - top);

		}];

		[center addObserverForName:UIKeyboardWillHideNotification object:nil queue:nil usingBlock:^(NSNotification* notification) {

			SDLScreenKeyboard::Push (0, false, 0, 0, 0, 0);

		}];

	}


	void SDLScreenKeyboard::SetType (SDL_Window* window, int type, int returnKey) {

		UIReturnKeyType returnKeyType = UIReturnKeyDefault;

		switch (returnKey) {

			case 1: returnKeyType = UIReturnKeyDone; break;
			case 2: returnKeyType = UIReturnKeyGo; break;
			case 3: returnKeyType = UIReturnKeyNext; break;
			case 4: returnKeyType = UIReturnKeySearch; break;
			case 5: returnKeyType = UIReturnKeySend; break;

		}

		// SDL types into a hidden text field in the window's view
		for (UIView* child in GetView (window).subviews) {

			if (![child isKindOfClass:[UITextField class]]) continue;

			UITextField* field = (UITextField*)child;
			field.secureTextEntry = (type == 1);
			field.keyboardType = (type == 2) ? UIKeyboardTypeEmailAddress : UIKeyboardTypeDefault;
			field.returnKeyType = returnKeyType;
			[field reloadInputViews];

		}

	}


}
