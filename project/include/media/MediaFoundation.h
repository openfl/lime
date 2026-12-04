#ifndef LIME_MEDIA_MEDIA_FOUNDATION_H
#define LIME_MEDIA_MEDIA_FOUNDATION_H


#include <windows.h>


namespace lime {


	typedef HRESULT (WINAPI *MediaFoundationStartupFunc) (ULONG, DWORD);

	// Starts Media Foundation once for the process, the first time video or a camera needs it, and leaves it
	// started until the process exits, so each user's own startup and shutdown stay inside that one. Gives
	// whether it is started. `startup` is MFStartup from the caller's own mfplat.dll (#2760)
	bool KeepMediaFoundationStarted (MediaFoundationStartupFunc startup);


}


#endif
