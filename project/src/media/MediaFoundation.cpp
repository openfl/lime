#include <media/MediaFoundation.h>
#include <mfapi.h>
#include <mutex>


namespace lime {


	// Each MFStartup a video or a camera makes is balanced by its MFShutdown, so when the last one closed, Media
	// Foundation shut down, and it started again with the next. Each start makes two thread pools, and the
	// shutdown ends one, so each restart kept about 22 handles, without bound (#2760). This startup, made
	// once, keeps Media Foundation started between them.
	//
	// It is never shut down. A shutdown at exit would have to come after every video and camera is released,
	// which a static destructor or DllMain can't promise, and MFShutdown there can hang, as it waits for work
	// queue threads under the loader lock. The process's exit ends those threads and frees what they hold, as
	// for any application that leaves Media Foundation started.
	bool KeepMediaFoundationStarted (MediaFoundationStartupFunc startup) {

		static std::once_flag flag;
		static bool started = false;

		std::call_once (flag, [startup] {

			// Full, as video may read from the network, a superset of the lite startup a camera makes
			started = startup && SUCCEEDED (startup (MF_VERSION, MFSTARTUP_FULL));

		});

		return started;

	}


}
