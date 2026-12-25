#include <string>
#include "SDLApplication.h"
#include "SDLDisplay.h"
#include "SDLGamepad.h"
#include "SDLJoystick.h"
#include "SDLKeyCode.h"
#include "SDLMenu.h"
#include "SDLScreenKeyboard.h"
#include "SDLSensor.h"
#include "SDLTrayIcon.h"
#include <algorithm>
#include <cmath>
#include <limits>
#include <net/LocalSocket.h>
#include <system/Geolocation.h>
#include <system/System.h>

#ifdef HX_MACOS
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#endif

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 0x00000002
#endif

// Looked up at run time: MinGW's headers declare CreateWaitableTimerExW only
// when _WIN32_WINNT says Vista or later
typedef HANDLE (WINAPI *CreateWaitableTimerExWFunc) (LPSECURITY_ATTRIBUTES, LPCWSTR, DWORD, DWORD);

static HANDLE CreateHighResolutionTimer ()
{
	HMODULE kernel32 = GetModuleHandleW (L"kernel32.dll");
	if (!kernel32) return NULL;
	CreateWaitableTimerExWFunc create = (CreateWaitableTimerExWFunc)GetProcAddress (kernel32, "CreateWaitableTimerExW");
	if (!create) return NULL;
	return create (NULL, NULL, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
}
#elif !defined(HX_WINDOWS)
#include <time.h>
#endif

#ifdef EMSCRIPTEN
#include "emscripten.h"
#endif

#ifdef LIME_SDL_SOUND
#include "media/SDLSound.h"
#endif

namespace lime
{

	AutoGCRoot *Application::callback = 0;
	SDLApplication *SDLApplication::currentApplication = 0;

	const int analogAxisDeadZone = 1000;
	std::map<int, std::map<int, int>> gamepadsAxisMap;
	// The application is in the background, where iOS ends an application that draws. A watch takes it as SDL sends
	// the event, as SDL asks, where the queue was read only at the next update, from whatever thread sends it (#1337)
	static SDL_AtomicInt s_inBackground;
	static inline bool InBackground() { return SDL_GetAtomicInt(&s_inBackground) != 0; }

	static SDL_AtomicInt s_waitEventBlocking;
	// Set during a swap, which a window message can arrive in, apart from the event wait's flag,
	// which the swap sets too, so a message then draws no frame inside the current one (#2619)
	static SDL_AtomicInt s_swapInProgress;

	// Swaps made by every window, counted on the main thread
	static unsigned int s_contextFlips = 0;
	static unsigned int s_unpacedSwaps = 0;

	// The swaps that were timed, and how long they took, in performance counter ticks
	static unsigned int s_timedSwaps = 0;
	static Uint64 s_swapTicks = 0;
	static Uint64 s_swapStart = 0;

	// Frames that swapped and started under this part of a refresh after the one before, this
	// many times running, show that swaps don't wait for the display. A display that paces
	// frames can't bring them closer than a refresh for longer than its queue of frames is deep.
	static const double UNPACED_SWAP_INTERVAL = 0.85;
	static const int UNPACED_SWAP_COUNT = 5;

	// Set by RequestFrame on any thread, and taken by the loop
	static SDL_AtomicInt s_frameRequested;

	// Whether there is an idle frame rate. Without one a frame that is asked for changes
	// nothing, and the loop isn't woken for it.
	static SDL_AtomicInt s_idleRate;

	// Whether timers run between frames: with an idle frame rate, or while frames are timed at
	// the background frame rate. Elsewhere they run with the next update, which is soon.
	static SDL_AtomicInt s_timedBetweenFrames;

	// The earliest time RequestTimer has asked to be woken at since timers last ran, on the
	// loop's clock, or below zero for none
	static SDL_SpinLock s_timedLock = 0;
	static double s_timedRequest = -1.0;
	static SDL_AtomicInt s_timedChanged;

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	// Signalled from another thread to end the loop's wait. It is kept for as long as the
	// process runs, as a thread may signal it while the application is being let go of.
	static HANDLE s_wakeEvent = NULL;
	// An event was pushed from another thread. SDL queues it once its watches have seen it.
	static SDL_AtomicInt s_foreignPush;
#else
	// Pushed from another thread to end SDL's wait, one at a time
	static Uint32 s_wakeEventType = 0;
	static SDL_AtomicInt s_wakeQueued;
#endif

#ifdef HX_MACOS
	// Ends the wait for a frame when it is due, which macOS doesn't hold SDL's wait to. See WaitEvent.
	static dispatch_source_t s_strictTimer = NULL;
	// How long after the strict timer SDL's own wait ends, in milliseconds, in case it didn't
	static const int STRICT_TIMER_LATE = 2;

	static void StrictTimerFired(void *)
	{
		SDLApplication::Wake();
	}

	// Sets the strict timer to fire once, the milliseconds given from now, or stops it for less than 0
	static void SetStrictTimer(double ms)
	{
		if (!s_strictTimer)
		{
			if (ms < 0.0)
				return;

			s_strictTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT,
				dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0));
			if (!s_strictTimer)
				return;

			dispatch_source_set_event_handler_f(s_strictTimer, StrictTimerFired);
			dispatch_source_set_timer(s_strictTimer, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
			dispatch_resume(s_strictTimer);
		}

		if (ms < 0.0)
			dispatch_source_set_timer(s_strictTimer, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
		else
			dispatch_source_set_timer(s_strictTimer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ms * 1000000.0) + 1000), DISPATCH_TIME_FOREVER, 0);
	}
#endif

	// Pushed from native-ipc's threads when local socket events wait, so a loop
	// waiting for events wakes and dispatches them.
	static Uint32 localSocketEventType = 0;

	static void WakeLocalSockets()
	{
		SDL_Event event;
		SDL_zero(event);
		event.type = localSocketEventType;
		SDL_PushEvent(&event);
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		// The loop's wait on Windows is its own, which SDL's queue doesn't end
		SDLApplication::Wake();
#endif
	}

	class ScopedModalGC {
		bool wasBlocking;
	public:
		ScopedModalGC():wasBlocking(SDL_GetAtomicInt(&s_waitEventBlocking) != 0) {
			if (wasBlocking) {
				System::GCExitBlocking();
				SDL_SetAtomicInt(&s_waitEventBlocking, 0);
			}
		}
		~ScopedModalGC() {
			if (wasBlocking) {
				System::GCEnterBlocking();
				SDL_SetAtomicInt(&s_waitEventBlocking, 1);
			}
		}
	};

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	static SDL_AtomicInt s_nativeModalLoopDepth;
	static SDL_AtomicInt s_inModalEventWatch;

	// Restore native callback state even if a dispatched callback throws.
	class ScopedModalWatch {
		bool entered;
	public:
		ScopedModalWatch():entered(SDL_CompareAndSwapAtomicInt(&s_inModalEventWatch, 0, 1) != 0) {}
		~ScopedModalWatch() { if (entered) SDL_SetAtomicInt(&s_inModalEventWatch, 0); }
		bool Entered() const { return entered; }
	};

	class ScopedModalCallbacks {
		ValuePointer* update;
		ValuePointer* render;
		ValuePointer* window;
	public:
		ScopedModalCallbacks(ValuePointer** callbacks):update(ApplicationEvent::callback),render(RenderEvent::callback),window(WindowEvent::callback)
		{
			ApplicationEvent::callback = callbacks[0];
			RenderEvent::callback = callbacks[1];
			WindowEvent::callback = callbacks[2];
		}
		~ScopedModalCallbacks()
		{
			ApplicationEvent::callback = update;
			RenderEvent::callback = render;
			WindowEvent::callback = window;
		}
	};
#endif

	// For native code that the system calls back while it waits for events, and
	// which needs an answer from Haxe before it returns
	void SDLApplication::CallFromEventPump(void (*callback)(void*), void* data)
	{
		ScopedModalGC gc;
		callback(data);
	}

	// The tests name displays by index, which there may be no display for, so theirs have IDs of their own from here on
	static const SDL_DisplayID TEST_DISPLAY_ID = 0xFFFF0000u;

	// The event types that SDL 2 had and SDL 3 doesn't, which the tests push whichever SDL Lime is built with
	static const int SDL2_DISPLAY_EVENT = 0x150;
	static const int SDL2_TEXT_EDITING_EXT = 0x305;

	// For the unit tests, which can't make a display connect or a controller report its sensors: an event as SDL
	// queues it, so the application's own loop translates it. a, b and c, and x, y and z, are its fields by type
	bool SDLApplication::PushTestEvent(int type, int a, int b, int c, double x, double y, double z, const char* text)
	{
		SDL_Event event;
		SDL_zero(event);
		event.type = (Uint32)type;
		event.common.timestamp = SDL_GetTicksNS();

		switch (type)
		{
			case SDL2_DISPLAY_EVENT:
				// Orientation, connected, disconnected and moved, from 1, in both SDLs' order
				if (b < 1 || b > 4)
					return false;
				event.type = (Uint32)(SDL_EVENT_DISPLAY_ORIENTATION + b - 1);
				event.display.displayID = TEST_DISPLAY_ID + (Uint32)a;
				event.display.data1 = c;
				break;

			case SDL_EVENT_GAMEPAD_SENSOR_UPDATE:
				event.gsensor.which = a;
				event.gsensor.sensor = b;
				event.gsensor.data[0] = (float)x;
				event.gsensor.data[1] = (float)y;
				event.gsensor.data[2] = (float)z;
				event.gsensor.sensor_timestamp = event.common.timestamp;
				break;

			case SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN:
			case SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION:
			case SDL_EVENT_GAMEPAD_TOUCHPAD_UP:
				event.gtouchpad.which = a;
				event.gtouchpad.touchpad = b;
				event.gtouchpad.finger = c;
				event.gtouchpad.x = (float)x;
				event.gtouchpad.y = (float)y;
				event.gtouchpad.pressure = (float)z;
				break;

			case SDL2_TEXT_EDITING_EXT:
			{
				// SDL 3 has one event for a composition of any length, and keeps the text of its own until it is
				// handled. A test's is kept here, until the next
				static std::string composition;
				composition = text ? text : "";
				event.type = SDL_EVENT_TEXT_EDITING;
				event.edit.windowID = (Uint32)a;
				event.edit.start = b;
				event.edit.length = c;
				event.edit.text = composition.c_str();
				break;
			}

			case SDL_EVENT_WILL_ENTER_BACKGROUND:
			case SDL_EVENT_DID_ENTER_BACKGROUND:
			case SDL_EVENT_WILL_ENTER_FOREGROUND:
			case SDL_EVENT_DID_ENTER_FOREGROUND:
				break;

			case SDL_EVENT_USER:
				// Lime's own events, whose types SDL gives out as the application starts, by name. The screen
				// keyboard's: a the window, b whether it is shown, x and y its position, z its width and c its height
				if (text && SDL_strcmp(text, "screenKeyboard") == 0)
					return SDLScreenKeyboard::Push((Uint32)a, b != 0, (int)x, (int)y, (int)z, c);
				return false;

			default:
				return false;
		}

		return SDL_PushEvent(&event);
	}

	// For the unit tests, which can't tell from Lime whether a fullscreen window is in exclusive fullscreen or in the
	// desktop's: SDL 2's flags for it, 0x1 in either and 0x1000 as well in the desktop's, or 0 for any other window.
	// SDL 3 has one flag for both, and a mode only for exclusive fullscreen
	int SDLApplication::GetTestWindowFlags(int windowID)
	{
		SDL_Window *window = SDL_GetWindowFromID((Uint32)windowID);
		if (!window || !(SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN))
			return 0;

		return SDL_GetWindowFullscreenMode(window) ? 0x1 : 0x1001;
	}

	// For the unit tests: reads the primary display's ICC profile once, as SDL's WIN_UpdateWindowICCProfile does for
	// each window it makes, so a test can measure the handles Windows keeps for each read (#2757). Elsewhere it reads
	// nothing and gives false
	bool SDLApplication::TestReadICCProfile()
	{
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		MONITORINFOEXW info;
		ZeroMemory(&info, sizeof(info));
		info.cbSize = sizeof(info);
		POINT origin = {0, 0};
		HMONITOR monitor = MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY);

		if (!monitor || !GetMonitorInfoW(monitor, (MONITORINFO *)&info))
		{
			return false;
		}

		HDC dc = CreateDCW(info.szDevice, NULL, NULL, NULL);

		if (!dc)
		{
			return false;
		}

		WCHAR path[MAX_PATH];
		DWORD length = MAX_PATH;
		BOOL read = GetICMProfileW(dc, &length, path);
		DeleteDC(dc);
		return read != FALSE;
#else
		return false;
#endif
	}

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	// SDL 3 reads this hint without naming it in its headers
	static const char *const DPI_AWARENESS_HINT = "SDL_WINDOWS_DPI_AWARENESS";
#endif

	void AllowHighDPI()
	{

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		// Windows otherwise draws the application at 96 DPI and stretches it to
		// each display's scale. Window sizes stay in points, as on macOS, with
		// the drawable in pixels. SDL reads the awareness as it starts, and
		// SDLDisplay converts the sizes.
		SDL_SetHint(DPI_AWARENESS_HINT, "permonitorv2");
		SDLDisplay::AllowScaling();
#endif
	}

	// Idle events leave this many milliseconds before a frame, and come this often to a listener
	// that has more to do
	static const double IDLE_MIN_REMAINING = 2.0;
	static const double IDLE_INTERVAL = 1.0;

	// The least time between two wakes for a stream of input, by profile, in milliseconds. Mouse
	// moves, raw input, touches and posted messages that come sooner after the last wait out
	// the rest, and are still handled before the next frame. A key, a mouse button and a
	// message whose sender waits for the answer wake the loop at once.
	// On Windows, where it is measured. Elsewhere input wakes the loop as it comes.
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	static const double INPUT_INTERVAL_BALANCED = 2.0;
	static const double INPUT_INTERVAL_LOW_ENERGY = 8.0;
#else
	static const double INPUT_INTERVAL_BALANCED = 0.0;
	static const double INPUT_INTERVAL_LOW_ENERGY = 0.0;
#endif

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	// Why SleepUntilWork returned
	static const int SLEEP_TIME_UP = 0;
	static const int SLEEP_WOKEN = 1;
	static const int SLEEP_INPUT = 2;

	// What ends a wait: any input, or, within the interval after the last, what a person does
	// once (a key, a mouse button, a hot key) and a message another thread sent and waits on
	static const DWORD WAKE_ON_INPUT = QS_ALLINPUT;
	static const DWORD WAKE_ON_HELD = QS_KEY | QS_MOUSEBUTTON | QS_HOTKEY | QS_SENDMESSAGE;

	// An event another thread pushes is queued just after the loop is woken for it. A loop
	// that got there first and found nothing looks once more after this long.
	static const double LOOK_AGAIN = 1.0;

	// The high-resolution timer ends a wait within about half a millisecond, so a loop that
	// busy-waits spins for the last one
	static const double SPIN_MARGIN = 1.0;

	// Input ends the spin as it ends the wait. Asking the system whether there is any costs a
	// call that can block, so it is asked this often and not every time round.
	static const double SPIN_LOOK = 0.05;

	// A wait on the timer is exact while it is shorter than a tick of Windows' default clock,
	// about 15.6 ms. A longer one can come back tens of milliseconds late: measured on Windows
	// Server 2022, at 5 frames a second and at 60, where two waits of 12 and 4 ms never ran
	// late and one of 16 did. So a profile that keeps its frames on time waits in steps no
	// longer than this, without pumping between them.
	static const double WAIT_STEP = 12.0;
	static const double WAIT_STEP_PART = 0.75;

	// Every profile waits this way, the low energy one too. It waited by the system's clock
	// for a while, in whole milliseconds, and that held up on a quiet machine: on a busy one
	// those waits stretched to three and four times their length for seconds at a time, and
	// it lost a sixth of its frames in runs where these steps lost none.
	// An idle frame is one nobody asked for, so the loop sleeps towards it in one.

	// SDL reads game controllers and sensors as it pumps, and its own wait wakes to pump for
	// them: every millisecond while one is connected, every few seconds to find new ones
	static int DevicePollInterval()
	{
		int interval = 0;

		if (SDL_WasInit(SDL_INIT_JOYSTICK) && SDL_GetHintBoolean(SDL_HINT_AUTO_UPDATE_JOYSTICKS, true))
			interval = SDL_HasJoystick() ? 1 : 3000;

		if (SDL_WasInit(SDL_INIT_SENSOR) && SDL_GetHintBoolean(SDL_HINT_AUTO_UPDATE_SENSORS, true))
		{
			int count = 0;
			SDL_free(SDL_GetSensors(&count));
			int sensors = (count > 0) ? 1 : 3000;
			if (interval == 0 || sensors < interval)
				interval = sensors;
		}

		return interval;
	}
#endif

	static inline int QueuedEvents()
	{
		return SDL_PeepEvents(NULL, 0, SDL_PEEKEVENT, SDL_EVENT_FIRST, SDL_EVENT_LAST);
	}

	// Whether an event is Wake's, which only ends the wait
	static inline bool IsWakeEvent(const SDL_Event &event)
	{
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		return false;
#else
		return s_wakeEventType != 0 && event.type == s_wakeEventType;
#endif
	}

	// The displays as the application last heard of them, in the order Lime numbers them. SDL names the display of an
	// event by its ID, and one that has gone no longer has an index of its own, so its last one is found here
	static std::vector<SDL_DisplayID> s_displays;

	static void RememberDisplays()
	{
		int count = 0;
		SDL_DisplayID *displays = SDL_GetDisplays(&count);

		s_displays.clear();
		if (displays)
			s_displays.assign(displays, displays + count);
		SDL_free(displays);
	}

	// The index a display has now, or last had where it has gone, or -1 for one the application never heard of
	static int GetDisplayIndex(SDL_DisplayID displayID, bool connected)
	{
		if (displayID >= TEST_DISPLAY_ID)
			return (int)(displayID - TEST_DISPLAY_ID);

		int index = SDLDisplay::GetIndex(displayID);
		if (index >= 0 || connected)
			return index;

		std::vector<SDL_DisplayID>::iterator found = std::find(s_displays.begin(), s_displays.end(), displayID);
		return found == s_displays.end() ? -1 : (int)(found - s_displays.begin());
	}

	// SDL asks for the background events to be taken in a watch, which it calls as it sends them, as the queue may
	// not be read before the application is suspended, and a frame drawn after that ends it on iOS (#1337)
	static bool SDLCALL BackgroundWatch(void *userdata, SDL_Event *event)
	{
		if (event->type == SDL_EVENT_WILL_ENTER_BACKGROUND || event->type == SDL_EVENT_DID_ENTER_BACKGROUND)
		{
			SDL_SetAtomicInt(&s_inBackground, 1);
#if defined(IPHONE) || defined(APPLETV)
			// What was drawn is finished before the application goes, as Apple asks (QA1766). UIKit sends these on
			// the main thread, which the context is current on
			if (SDL_GL_GetCurrentContext())
			{
				typedef void (*FinishFunc)(void);
				FinishFunc finish = (FinishFunc)SDL_GL_GetProcAddress("glFinish");
				if (finish)
					finish();
			}
#endif
		}

		return true;
	}

	static int GetEventTimestamp(SDL_Event *event)
	{
		return (int)SDL_NS_TO_MS(event->common.timestamp);
	}

	SDLApplication::SDLApplication()
	{

		active = false;
		activePeriod = 1000.0 / 60.0;
		allowBusyWait = true;
		busyWaitOnly = false;
		earliestUpdate = 0.0;
		frameDeltaTime = 0.0;
		frameForced = false;
		framePending = false;
		frameSlot = 0.0;
		idleArmed = false;
		idlePeriod = 0.0;
		inputHoldUntil = 0.0;
		inputInterval = INPUT_INTERVAL_BALANCED;
		lookAgain = false;
		mainLoopApplied = false;
		mainThreadID = SDL_GetCurrentThreadID();
		requestedIdleFrameRate = 0.0;
		timedUpdate = -1.0;
		timersRanAt = 0.0;
		SDL_SetAtomicInt(&s_frameRequested, 0);
		SDL_SetAtomicInt(&s_idleRate, 0);
		SDL_SetAtomicInt(&s_timedBetweenFrames, 0);
		SDL_SetAtomicInt(&s_timedChanged, 0);
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		// Windows 10 1803 and later; without it a wait ends on the system's timer tick, and the
		// remainder of a frame is spun as before
		frameTimer = CreateHighResolutionTimer ();
		if (!s_wakeEvent) s_wakeEvent = CreateEventW (NULL, FALSE, FALSE, NULL);
		SDL_SetAtomicInt(&s_foreignPush, 0);
#else
		SDL_SetAtomicInt(&s_wakeQueued, 0);
#endif
		swapPaced = false;
		swapFallback = false;
		shortSwaps = 0;
		lastSwapFrame = 0.0;
		currentUpdate = 0.0;
		deltaRemainder = 0.0;
		dispatchedFrames = 0;
		displayRefreshRate = 60.0;
		initFlags = SDL_INIT_VIDEO | SDL_INIT_GAMEPAD | SDL_INIT_JOYSTICK;
		firstTime = true;
		mouseCaptureRequested = false;
#if defined(LIME_MOJOAL) || defined(LIME_OPENALSOFT)
		initFlags |= SDL_INIT_AUDIO;
#endif
#if defined(IPHONE) || defined(ANDROID)
		// For the gyroscope, which SDL reads only on mobile devices
		initFlags |= SDL_INIT_SENSOR;
#endif

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		// SDL 3 draws at each display's own scale unless it is told not to. Without
		// allowHighDPI, Windows scales the application, or its manifest decides.
		if (!SDLDisplay::IsScaled())
			SDL_SetHint(DPI_AWARENESS_HINT, "");
#endif

		// A window has its new size, position or state as each call returns, where
		// the system may take a moment to change it, as X11 and macOS do
		SDL_SetHint(SDL_HINT_VIDEO_SYNC_WINDOW_OPERATIONS, "1");

		if (!SDL_Init(initFlags))
		{

			printf("Could not initialize SDL: %s.\n", SDL_GetError());
		}

		// Lime's cancelable window-close callback owns last-window termination.
		SDL_SetHintWithPriority(SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0", SDL_HINT_OVERRIDE);

#ifdef LIME_SDL_SOUND
		// For each application: the one before may have quit SDL_sound
		if (!SDLSound::Init ()) {

			printf ("Could not initialize SDL_sound: %s.\n", Sound_GetError ());

		}
#endif

		SDL_SetLogPriority(SDL_LOG_CATEGORY_APPLICATION, SDL_LOG_PRIORITY_WARN);

		if (localSocketEventType == 0)
		{
			localSocketEventType = SDL_RegisterEvents(1);

			// The first type registered is SDL_EVENT_USER, which other code may push by name
			if (localSocketEventType == SDL_EVENT_USER)
				localSocketEventType = SDL_RegisterEvents(1);

		}

#if !defined(HX_WINDOWS) || defined(HX_WINRT)
		if (s_wakeEventType == 0)
		{
			s_wakeEventType = SDL_RegisterEvents(1);

			if (s_wakeEventType == SDL_EVENT_USER)
				s_wakeEventType = SDL_RegisterEvents(1);
		}
#endif

		if (localSocketEventType != 0)
			LocalSocket::SetWakeHandler(WakeLocalSockets);

		// Locations come on the platform's own thread or run loop, and wait for the loop
		Geolocation::SetWakeHandler(SDLApplication::Wake);

		currentApplication = this;
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		modalWatchInstalled = false;
		modalExceptionPending = false;
		modalFramePending = false;
		SDL_zero(modalFrameEvent);
		for (int i = 0; i < 4; ++i)
			modalCallbacks[i] = 0;
#endif

		framePeriod = 1000.0 / 60.0;
		idleEvents = false;
		lastUpdate = 0.0;
		lastSleepCalibration = 0;
		nextIdle = 0.0;
		nextUpdate = 0.0;
		performanceFrequency = SDL_GetPerformanceFrequency();
		clockStartCounter = SDL_GetPerformanceCounter();
		clockStartTicks = SDL_GetTicks();
		realVSyncActive = false;
		requestedBackgroundFrameRate = 30.0;
		requestedBusyWaitMode = MAIN_LOOP_BUSY_WAIT_AUTO;
		windowsHidden = false;
		backgroundLimited = false;
		timerPeriod = 1000.0 / 60.0;
		requestedFrameRate = 60.0;
		requestedProfile = MAIN_LOOP_PROFILE_BALANCED;
		requestedTimePrecisionMode = MAIN_LOOP_TIME_PRECISION_AUTO;
		requestedUncapMode = MAIN_LOOP_UNCAP_OFF;
		activeUncapMode = MAIN_LOOP_UNCAP_OFF;
		requestedVSyncMode = MAIN_LOOP_VSYNC_OFF;
		schedulerUnthrottled = false;
		sleepGuardMs = 2.0;
		swapPaced = false;
		useDisplayDrivenFallback = false;
		useHighResolutionTimer = false;

		ApplicationEvent applicationEvent;
		ClipboardEvent clipboardEvent;
		DropEvent dropEvent;
		GamepadEvent gamepadEvent;
		JoystickEvent joystickEvent;
		KeyEvent keyEvent;
		MouseEvent mouseEvent;
		OrientationEvent orientationEvent;
		RenderEvent renderEvent;
		SensorEvent sensorEvent;
		TextEvent textEvent;
		TouchEvent touchEvent;
		WindowEvent windowEvent;

		SDL_SetEventEnabled(SDL_EVENT_DROP_FILE, true);
		SDL_SetEventEnabled(SDL_EVENT_DROP_TEXT, true);
		SDL_SetEventEnabled(SDL_EVENT_DROP_BEGIN, true);
		SDL_SetEventEnabled(SDL_EVENT_DROP_COMPLETE, true);
		SDLJoystick::Init();
		SDLScreenKeyboard::Init();
		SDLSensor::Init();
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		SDL_SetAtomicInt(&s_nativeModalLoopDepth, 0);
		SDL_SetAtomicInt(&s_inModalEventWatch, 0);
		SDL_SetAtomicInt(&s_waitEventBlocking, 0);
		SDL_AddEventWatch(ModalEventWatch, this);
		modalWatchInstalled = true;
#endif
		SDL_AddEventWatch(MinimizeOnFocusLossWatch, NULL);

		SDL_AddEventWatch(BackgroundWatch, NULL);
		RememberDisplays();

#ifdef HX_MACOS
		CFURLRef resourcesURL = CFBundleCopyResourcesDirectoryURL(CFBundleGetMainBundle());
		char path[PATH_MAX];

		if (CFURLGetFileSystemRepresentation(resourcesURL, TRUE, (UInt8 *)path, PATH_MAX))
		{

			chdir(path);
		}

		CFRelease(resourcesURL);
#endif
	}

	void SDLApplication::AdvanceNextUpdate()
	{

		// A frame keeps the place it was due at, so frames that start a little late stay evenly
		// apart. One that starts a whole period late, or before it was due, starts the count
		// afresh: nothing is made up for, and the frame after it is a whole period away.
		double slot = nextUpdate;
		if (schedulerUnthrottled || framePeriod <= 0.0 || slot > currentUpdate || currentUpdate - slot >= framePeriod)
			slot = currentUpdate;

		frameSlot = slot;
		activePeriod = framePeriod;
		Reschedule();
	}

	void SDLApplication::Reschedule()
	{

		// The one place the next frame's time is worked out, from when the last one was due
		double period = (schedulerUnthrottled || activePeriod <= 0.0) ? 0.0 : activePeriod;
		earliestUpdate = frameSlot + period;

		// Rounding at a large clock value must not leave a timed deadline where the last one was
		if (period > 0.0 && earliestUpdate <= frameSlot)
			earliestUpdate = std::nextafter(frameSlot, (std::numeric_limits<double>::infinity)());

		nextUpdate = earliestUpdate;

		// While no frame is asked for, frames come at the idle rate where that is the slower
		if (idlePeriod > period && !framePending)
			nextUpdate = frameSlot + idlePeriod;
	}

	double SDLApplication::GetFrameDeltaTime()
	{

		return frameDeltaTime;
	}

	void SDLApplication::MakeFrameDue(double now)
	{

		frameSlot = now;
		earliestUpdate = now;
		nextUpdate = now;
	}

	void SDLApplication::TakeFrameRequest()
	{

		if (SDL_GetAtomicInt(&s_timedChanged) != 0)
		{
			SDL_SetAtomicInt(&s_timedChanged, 0);
			SDL_LockSpinlock(&s_timedLock);
			timedUpdate = s_timedRequest;
			SDL_UnlockSpinlock(&s_timedLock);
		}

		if (SDL_GetAtomicInt(&s_frameRequested) == 0)
			return;

		SDL_SetAtomicInt(&s_frameRequested, 0);

		// The frame comes as soon as the frame rate allows. Where frames already come at that
		// rate there is nothing to bring forward.
		if (!framePending)
		{
			framePending = true;
			if (nextUpdate > earliestUpdate)
				nextUpdate = earliestUpdate;
		}
	}

	void SDLApplication::RequestFrame()
	{

		// From any thread. The loop takes the request before it waits and before it decides
		// whether a frame is due, so only a loop that may be waiting needs waking, and only
		// where frames come at an idle rate: elsewhere the next frame is as soon as one can be.
		if (SDL_SetAtomicInt(&s_frameRequested, 1) == 0 && SDL_GetAtomicInt(&s_idleRate) != 0 && !CalledBeforeWait())
			Wake();
	}

	void Application::RequestDeliveryOfCurrent()
	{

		SDLApplication *application = SDLApplication::GetCurrent();
		if (application)
			application->RequestTimer(0.0);
	}

	void SDLApplication::RequestTimer(double milliseconds)
	{

		// Timers run from the application's updates. With an idle frame rate the next update
		// may be a long way off, so the loop is asked to run them at the time the next one is
		// due. The earliest time asked for is kept until they run, and they ask again then for
		// the one after.
		double time = GetCurrentTimeMs() + (milliseconds > 0.0 ? milliseconds : 0.0);
		bool sooner = false;

		SDL_LockSpinlock(&s_timedLock);
		if (s_timedRequest < 0.0 || time < s_timedRequest)
		{
			s_timedRequest = time;
			sooner = true;
		}
		SDL_UnlockSpinlock(&s_timedLock);

		if (sooner)
		{
			// As with a frame that is asked for, the loop is woken only where frames come at
			// an idle rate, or the background frame rate. Elsewhere the timers run with the next
			// update, which is soon.
			SDL_SetAtomicInt(&s_timedChanged, 1);
			if (SDL_GetAtomicInt(&s_timedBetweenFrames) != 0 && !CalledBeforeWait())
				Wake();
		}
	}

	bool SDLApplication::CalledBeforeWait()
	{

		// The main thread asks before the loop waits, which takes what was asked then, unless it
		// asks from inside the wait, as a web view's message on macOS is handled there, which then
		// waited for whatever ended the wait next
		return SDL_GetCurrentThreadID() == mainThreadID && SDL_GetAtomicInt(&s_waitEventBlocking) == 0;
	}

	void SDLApplication::Wake()
	{

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		if (s_wakeEvent)
			SetEvent(s_wakeEvent);
#else
		// SDL ends its wait for an event pushed from another thread. One is enough until the
		// loop has taken it.
		if (s_wakeEventType != 0 && SDL_CompareAndSwapAtomicInt(&s_wakeQueued, 0, 1))
		{
			SDL_Event event;
			SDL_zero(event);
			event.type = s_wakeEventType;
			if (!SDL_PushEvent(&event))
				SDL_SetAtomicInt(&s_wakeQueued, 0);
		}
#endif
	}

	void SDLApplication::SetIdleFrameRate(double frameRate)
	{

		double rate = (frameRate > 0.0) ? frameRate : 0.0;
		if (rate == requestedIdleFrameRate)
			return;

		requestedIdleFrameRate = rate;
		idlePeriod = (rate > 0.0) ? 1000.0 / rate : 0.0;
		SDL_SetAtomicInt(&s_idleRate, idlePeriod > 0.0 ? 1 : 0);
		SDL_SetAtomicInt(&s_timedBetweenFrames, (idlePeriod > 0.0 || backgroundLimited) ? 1 : 0);
		Reschedule();
	}

	void SDLApplication::ApplyMainLoopSettings()
	{

		bool wasUnthrottled = schedulerUnthrottled;
		bool wasSwapPaced = swapPaced;
		bool wasDisplayDriven = useDisplayDrivenFallback;
		bool wasBusyWaitOnly = busyWaitOnly;

		double clampedFrameRate = requestedFrameRate;
		if (clampedFrameRate > 0.0 && clampedFrameRate > 10000.0)
			clampedFrameRate = 10000.0;

		displayRefreshRate = GetDisplayRefreshRate();
		if (displayRefreshRate <= 0.0)
			displayRefreshRate = 60.0;

		realVSyncActive = false;
		for (std::vector<SDLWindow*>::const_iterator iter = windows.begin (); iter != windows.end (); ++iter)
		{
			if (*iter && (*iter)->GetVSyncInterval () != 0)
			{
				realVSyncActive = true;
				break;
			}
		}

		useDisplayDrivenFallback = false;
		schedulerUnthrottled = false;
		swapPaced = false;
		swapFallback = false;
		shortSwaps = 0;

		bool hasExplicitFrameRate = (clampedFrameRate > 0.0);
		double effectiveFrameRate = hasExplicitFrameRate ? clampedFrameRate : 1.0;

		// The uncapped profile uncaps the loop unless the options ask for more
		activeUncapMode = requestedUncapMode;
		if (activeUncapMode == MAIN_LOOP_UNCAP_OFF && requestedProfile == MAIN_LOOP_PROFILE_UNCAPPED)
			activeUncapMode = MAIN_LOOP_UNCAP_SOFT;

		if (activeUncapMode == MAIN_LOOP_UNCAP_SOFT || activeUncapMode == MAIN_LOOP_UNCAP_HARD)
		{
			schedulerUnthrottled = true;
		}
		else if (realVSyncActive && hasExplicitFrameRate && clampedFrameRate >= displayRefreshRate)
		{
			schedulerUnthrottled = true;
			swapPaced = true;
		}
		else if (requestedVSyncMode == MAIN_LOOP_VSYNC_AUTO && !realVSyncActive && hasExplicitFrameRate && clampedFrameRate >= displayRefreshRate)
		{
			useDisplayDrivenFallback = true;
			effectiveFrameRate = displayRefreshRate;
		}

		framePeriod = 1000.0 / effectiveFrameRate;

		// Timers keep the time they have at the frame rate, while the frames are slowed
		timerPeriod = framePeriod;

		// While every window is minimised or hidden, nothing shows the frames, so they are
		// timed at no more than the background frame rate, whatever the profile
		backgroundLimited = windowsHidden && requestedBackgroundFrameRate > 0.0;

		if (backgroundLimited)
		{
			double backgroundPeriod = 1000.0 / requestedBackgroundFrameRate;
			schedulerUnthrottled = false;
			swapPaced = false;
			useDisplayDrivenFallback = false;
			if (framePeriod < backgroundPeriod)
				framePeriod = backgroundPeriod;
		}

		switch (requestedTimePrecisionMode)
		{
			case MAIN_LOOP_TIME_PRECISION_MILLISECOND:
				useHighResolutionTimer = false;
				break;

			case MAIN_LOOP_TIME_PRECISION_HIGH_RESOLUTION:
				useHighResolutionTimer = true;
				break;

			default:
				// The performance counter in every profile. A clock in whole milliseconds reads up
				// to a millisecond behind, so a wait measured by it ends that late.
				useHighResolutionTimer = true;
				break;
		}

		switch (requestedBusyWaitMode)
		{
			case MAIN_LOOP_BUSY_WAIT_OFF:
				allowBusyWait = false;
				break;

			case MAIN_LOOP_BUSY_WAIT_ON:
				allowBusyWait = true;
				break;

			default:
				allowBusyWait = (requestedProfile != MAIN_LOOP_PROFILE_LOW_ENERGY);
				break;
		}

		if (backgroundLimited)
			allowBusyWait = false;

		busyWaitOnly = allowBusyWait && (activeUncapMode == MAIN_LOOP_UNCAP_HARD || (framePeriod > 0.0 && framePeriod <= 2.0));

		switch (requestedProfile)
		{
			case MAIN_LOOP_PROFILE_PRECISION:
				inputInterval = 0.0;
				break;

			case MAIN_LOOP_PROFILE_LOW_ENERGY:
				inputInterval = INPUT_INTERVAL_LOW_ENERGY;
				break;

			default:
				inputInterval = INPUT_INTERVAL_BALANCED;
				break;
		}

		idlePeriod = (requestedIdleFrameRate > 0.0) ? 1000.0 / requestedIdleFrameRate : 0.0;
		activePeriod = framePeriod;
		SDL_SetAtomicInt(&s_timedBetweenFrames, (idlePeriod > 0.0 || backgroundLimited) ? 1 : 0);

		bool samePacing = mainLoopApplied && wasUnthrottled == schedulerUnthrottled && wasSwapPaced == swapPaced &&
			wasDisplayDriven == useDisplayDrivenFallback && wasBusyWaitOnly == busyWaitOnly;
		mainLoopApplied = true;

		if (samePacing && !schedulerUnthrottled && framePeriod > 0.0)
		{
			// The next frame stays a period after the last one, by the new period, so setting
			// the frame rate often doesn't make a frame due each time
			Reschedule();
		}
		else
		{
			currentUpdate = GetCurrentTimeMs();
			MakeFrameDue(currentUpdate);
		}
	}

	void SDLApplication::CalibrateSleepGuard(bool force)
	{

		Uint32 now = SDL_GetTicks();
		if (!force && lastSleepCalibration != 0 && (now - lastSleepCalibration) < 5000)
			return;

		Uint32 t0 = SDL_GetTicks();
		SDL_Delay(1);
		Uint32 t1 = SDL_GetTicks();

		Uint32 observed = t1 - t0;
		if (observed < 1)
			observed = 1;

		double observedD = (double)observed;

		if (lastSleepCalibration == 0 || force)
		{

			sleepGuardMs = observedD;
		}
		else
		{

			// bend in scheduler changes passively so pacing stays stable
			sleepGuardMs = (sleepGuardMs * 0.8) + (observedD * 0.2);
		}

		if (sleepGuardMs < 1.0)
			sleepGuardMs = 1.0;
		if (sleepGuardMs > 16.0)
			sleepGuardMs = 16.0;

		lastSleepCalibration = now;
	}

	bool SDLApplication::CalibrateSleepGuardBefore(double remaining)
	{

		// The measurement sleeps for about the guard, so it waits for a wait
		// with time to spare, where it can't make the frame start late. The
		// caller reads the time left again when it returns true.
		Uint32 now = SDL_GetTicks();
		if (lastSleepCalibration != 0 && (now - lastSleepCalibration) < 5000)
			return false;

		if (remaining < (double)GetSleepGuardMs() * 2.0 + 2.0)
			return false;

		CalibrateSleepGuard();
		return true;
	}

	Uint32 SDLApplication::GetSleepGuardMs() const
	{

		Uint32 guardMs = (Uint32)(sleepGuardMs + 0.5);
		if (guardMs < 1)
			guardMs = 1;
		return guardMs;
	}

	double SDLApplication::GetCurrentTimeMs() const
	{

		if (performanceFrequency != 0)
		{
			// Both precision modes use the same epoch; only their resolution differs.
			double now = ((double)(SDL_GetPerformanceCounter() - clockStartCounter) * 1000.0) / (double)performanceFrequency;
			return useHighResolutionTimer ? now : std::floor(now);
		}

		return (double)(SDL_GetTicks() - clockStartTicks);
	}

	double SDLApplication::GetDisplayRefreshRate() const
	{

		for (std::vector<SDLWindow*>::const_iterator iter = windows.begin (); iter != windows.end (); ++iter)
		{
			if (*iter)
			{
				double refreshRate = (*iter)->GetRefreshRate ();
				if (refreshRate > 0.0)
					return refreshRate;
			}
		}

		return 60.0;
	}

	void SDLApplication::DispatchFrame(double now, bool renderFrame)
	{

#if defined(IPHONE) || defined(EMSCRIPTEN)
		int top = 0;
		gc_set_top_of_stack(&top, false);
#endif

		currentUpdate = (std::max)(now, lastUpdate);
		applicationEvent.type = UPDATE;

		double delta = currentUpdate - lastUpdate;
		if (delta < 0.0)
			delta = 0.0;

		double elapsed = delta + deltaRemainder;
		double rounded = std::floor(elapsed + 0.5);
		if (rounded > (double)(std::numeric_limits<int>::max)())
		{
			rounded = (double)(std::numeric_limits<int>::max)();
			elapsed = rounded;
		}
		applicationEvent.deltaTime = (int)rounded;
		frameDeltaTime = delta;
		deltaRemainder = elapsed - rounded;
		lastUpdate = currentUpdate;
		dispatchedFrames++;

		// This frame is the one that was asked for. One asked for while it runs comes after it.
		framePending = false;
		frameForced = false;
		SDL_SetAtomicInt(&s_frameRequested, 0);

		// The update runs the timers, which ask again for the next one
		timersRanAt = currentUpdate;
		timedUpdate = -1.0;
		SDL_LockSpinlock(&s_timedLock);
		s_timedRequest = -1.0;
		SDL_UnlockSpinlock(&s_timedLock);

		AdvanceNextUpdate();

		ApplicationEvent::Dispatch(&applicationEvent);

		// The update may have seen the application go to the background, which a watch takes as SDL sends it
		if (renderFrame && !InBackground())
		{
			unsigned int flips = s_contextFlips;
			unsigned int unpacedSwaps = s_unpacedSwaps;
			unsigned int timedSwaps = s_timedSwaps;
			Uint64 swapTicks = s_swapTicks;
			double renderStart = swapPaced ? GetCurrentTimeMs() : 0.0;
			RenderEvent::Dispatch(&renderEvent);

			if (swapPaced)
			{
				// How long the swaps took, apart from the drawing before them: Vulkan's acquires
				// and presents are timed as OpenGL's swaps are, where its whole render stood for
				// them, so a slow render was taken for the display pacing frames (#2694)
				double swapMs = GetCurrentTimeMs() - renderStart;
				if (s_timedSwaps != timedSwaps && performanceFrequency != 0)
					swapMs = ((double)(s_swapTicks - swapTicks) * 1000.0) / (double)performanceFrequency;

				PaceFrameAfterRender(s_contextFlips != flips, swapMs, s_unpacedSwaps != unpacedSwaps);

				// The idle step, as the incremental collector's, gets half of what the swap waited, as a
				// loop paced by swaps never waits before a frame, where idle events are dispatched, so
				// it never ran (#2636). Half, so a step that takes all it is given still leaves the next
				// frame its time before the refresh
				if (schedulerUnthrottled && s_contextFlips != flips && idleEvents && idleArmed && swapMs * 0.5 >= IDLE_MIN_REMAINING)
					DispatchIdle(swapMs * 0.5);
			}
		}
	}

	void SDLApplication::NoteContextFlip()
	{

		s_contextFlips++;
	}

	void SDLApplication::NoteUnpacedSwap()
	{

		s_unpacedSwaps++;
	}

	// A swap with vsync waits for the display for most of a light frame, and the
	// collector needn't wait for it. The flag is the event wait's, so a callback
	// that arrives during the swap leaves the blocking section first.
	static int s_swapWasBlocking = 0;

	void SDLApplication::EnterSwapBlocking()
	{

		System::GCEnterBlocking();
		s_swapWasBlocking = SDL_SetAtomicInt(&s_waitEventBlocking, 1);
		SDL_SetAtomicInt(&s_swapInProgress, 1);
		s_swapStart = SDL_GetPerformanceCounter();
	}

	void SDLApplication::ExitSwapBlocking()
	{

		// Before leaving the blocking section, which waits for a collection under way
		s_swapTicks += SDL_GetPerformanceCounter() - s_swapStart;
		s_timedSwaps++;

		SDL_SetAtomicInt(&s_swapInProgress, 0);
		SDL_SetAtomicInt(&s_waitEventBlocking, s_swapWasBlocking);
		System::GCExitBlocking();
	}

	void SDLApplication::PaceFrameAfterRender(bool swapped, double swapMs, bool unpaced)
	{

		double refreshPeriod = 1000.0 / displayRefreshRate;

		// The loop runs unthrottled while each swap waits for the display. A frame that
		// swaps nothing, as when an application skips drawing an unchanged scene, waits
		// for nothing, so until a frame swaps again, frames come once per refresh.
		if (!swapped)
		{
			schedulerUnthrottled = false;
			activePeriod = refreshPeriod;
			frameSlot = currentUpdate;
			Reschedule();
			return;
		}

		// A swapchain that never waits for the display, as a mailbox or immediate one, is
		// timed from its first frame, no faster than the display, where the loop ran
		// unthrottled until frames came too fast, and went back to that whenever a
		// present happened to take a while (#2694)
		if (unpaced)
		{
			double period = framePeriod > refreshPeriod ? framePeriod : refreshPeriod;

			if (!swapFallback || activePeriod != period)
			{
				swapFallback = true;
				shortSwaps = 0;
				schedulerUnthrottled = false;
				activePeriod = period;
				frameSlot = currentUpdate;
				Reschedule();
			}

			return;
		}

		if (swapFallback)
		{
			// Frames are timed while the swaps don't wait. One that blocks for a good part of a
			// refresh shows the display pacing them again. The time is the swap's own: an
			// application that takes that long to draw would otherwise leave here every frame.
			if (swapMs >= refreshPeriod * 0.25)
			{
				swapFallback = false;
				shortSwaps = 0;
				lastSwapFrame = currentUpdate;
				schedulerUnthrottled = true;
				Reschedule();
			}

			return;
		}

		// A swap can return at once, as when a driver forces vsync off, in a remote session or
		// a virtual machine, which would leave update and render running back to back. Frames
		// that swapped coming under a refresh apart several times running show that.
		double interval = currentUpdate - lastSwapFrame;
		lastSwapFrame = currentUpdate;

		if (interval < refreshPeriod * UNPACED_SWAP_INTERVAL)
		{
			if (++shortSwaps >= UNPACED_SWAP_COUNT)
			{
				swapFallback = true;
				schedulerUnthrottled = false;
				activePeriod = framePeriod;
				frameSlot = currentUpdate;
				Reschedule();
				return;
			}
		}
		else
		{
			shortSwaps = 0;
		}

		if (!schedulerUnthrottled)
		{
			schedulerUnthrottled = true;
			Reschedule();
		}
	}

	bool SDLApplication::IsFrameDue(double now)
	{

		TakeFrameRequest();
		return (now >= nextUpdate);
	}

	bool SDLApplication::IsIdleDue(double now) const
	{

		return idleEvents && idleArmed && now >= nextIdle && nextUpdate - now >= IDLE_MIN_REMAINING;
	}

	void SDLApplication::DispatchIdle(double remaining)
	{

		ApplicationEvent idleEvent;
		idleEvent.type = IDLE;
		idleEvent.deltaTime = (int)remaining;
		ApplicationEvent::Dispatch(&idleEvent);

		// A listener with more to do, as a collector part way through a cycle, answers below zero
		// and is called again while there is time before the frame. The loop isn't woken for one
		// that is done.
		idleArmed = (idleEvent.deltaTime < 0);
		nextIdle = GetCurrentTimeMs() + IDLE_INTERVAL;
	}

	double SDLApplication::NextTimerTime() const
	{

		// Only with an idle frame rate, or while frames are timed at the background frame rate.
		// Without either, timers keep to the updates, as they always have.
		if ((idlePeriod <= 0.0 && !backgroundLimited) || timedUpdate < 0.0)
			return -1.0;

		// No sooner after they last ran than a frame period, which is how often they run where
		// frames keep coming. A timer of no time at all would otherwise be all the loop did.
		double earliest = timersRanAt + (timerPeriod > 1.0 ? timerPeriod : 1.0);
		return (timedUpdate > earliest) ? timedUpdate : earliest;
	}

	bool SDLApplication::IsTimerDue(double now) const
	{

		double time = NextTimerTime();
		return time >= 0.0 && now >= time;
	}

	void SDLApplication::DispatchTimers()
	{

		timersRanAt = GetCurrentTimeMs();
		timedUpdate = -1.0;
		SDL_LockSpinlock(&s_timedLock);
		s_timedRequest = -1.0;
		SDL_UnlockSpinlock(&s_timedLock);

		// The timers that are due, with no update or render: what a timer changes is drawn by
		// the frame it asks for
		ApplicationEvent timerEvent;
		timerEvent.type = TIMER;
		timerEvent.deltaTime = 0;
		ApplicationEvent::Dispatch(&timerEvent);
	}

	bool SDLApplication::IsSchedulerUnthrottled() const
	{

		return schedulerUnthrottled;
	}

	void SDLApplication::RefreshVSyncState()
	{

		ApplyMainLoopSettings();
	}

	bool SDLApplication::SleepsOutTheRemainder() const
	{

		// The precision profile, or busy waiting asked for by name, keeps the spin
		return requestedProfile != MAIN_LOOP_PROFILE_PRECISION && requestedBusyWaitMode != MAIN_LOOP_BUSY_WAIT_ON;
	}

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	int SDLApplication::SleepUntilWork(double ms, unsigned int wakeMask)
	{

		// The wait of a turn on Windows: until the time is up, another thread wakes the loop,
		// or input of a kind the mask names waits in the message queue. The time is kept by
		// the high-resolution timer, or by the system's clock in whole milliseconds where
		// Windows has no such timer.
		HANDLE handles[2];
		DWORD count = 0;
		DWORD wakeIndex = MAXIMUM_WAIT_OBJECTS;
		DWORD timeout = 0;
		bool timed = false;

		if (s_wakeEvent)
		{
			wakeIndex = count;
			handles[count++] = s_wakeEvent;
		}

		if (frameTimer)
		{
			// Relative, in 100 ns units
			LARGE_INTEGER due;
			due.QuadPart = -(LONGLONG)(ms * 10000.0);

			if (due.QuadPart >= 0)
				return SLEEP_TIME_UP;

			if (SetWaitableTimer((HANDLE)frameTimer, &due, 0, NULL, NULL, FALSE))
			{
				handles[count++] = (HANDLE)frameTimer;
				timeout = INFINITE;
				timed = true;
			}
		}

		if (!timed)
		{
			// Whole milliseconds, ending on the system's timer tick. The caller rounds up, or
			// makes up what is left.
			if (ms < 1.0)
				return SLEEP_TIME_UP;

			timeout = (DWORD)ms;
		}

		System::GCEnterBlocking();
		SDL_SetAtomicInt(&s_waitEventBlocking, 1);
		DWORD result = MsgWaitForMultipleObjectsEx(count, handles, timeout, wakeMask, MWMO_INPUTAVAILABLE);
		SDL_SetAtomicInt(&s_waitEventBlocking, 0);
		System::GCExitBlocking();

		if (result == WAIT_OBJECT_0 + wakeIndex)
			return SLEEP_WOKEN;

		if (result == WAIT_OBJECT_0 + count)
			return SLEEP_INPUT;

		// With nothing to wait on, a loop that came straight back would spin
		if (result == WAIT_FAILED)
			SDL_Delay(1);

		return SLEEP_TIME_UP;
	}
#endif

	void SDLApplication::UpdateSleepGuard(Uint32 requestedMs, Uint32 elapsedMs)
	{

		if (requestedMs == 0 || elapsedMs < requestedMs)
			return;

		double overshoot = (double)elapsedMs - (double)requestedMs;
		double targetGuard = overshoot + 1.0;

		if (targetGuard < 1.0)
			targetGuard = 1.0;
		if (targetGuard > 16.0)
			targetGuard = 16.0;

		sleepGuardMs = (sleepGuardMs * 0.9) + (targetGuard * 0.1);
	}

	SDLApplication::~SDLApplication()
	{
		if (currentApplication == this)
			currentApplication = 0;

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		if (frameTimer)
		{
			CloseHandle((HANDLE)frameTimer);
			frameTimer = NULL;
		}
		if (modalWatchInstalled && SDL_WasInit(0))
		{
			SDL_RemoveEventWatch(ModalEventWatch, this);
			modalWatchInstalled = false;
		}
		for (int i = 0; i < 4; ++i)
			delete modalCallbacks[i];
#endif
	}

	// SDL reads its minimize on focus loss hint when a window loses focus. Only the window that has
	// focus can lose it, so the hint follows each window's Window.minimizeOnFocusLoss as it gains focus.
	// A watch is called as SDL raises the event, before the window can lose focus again.
	bool SDLCALL SDLApplication::MinimizeOnFocusLossWatch(void *userdata, SDL_Event *event)
	{

		if (event && event->type == SDL_EVENT_WINDOW_FOCUS_GAINED)
		{
			SDL_Window *window = SDL_GetWindowFromID(event->window.windowID);
			if (window) SDL_SetHint(SDL_HINT_VIDEO_MINIMIZE_ON_FOCUS_LOSS, SDL_GetBooleanProperty(SDL_GetWindowProperties(window), "Lime.KeepOnFocusLoss", false) ? "0" : "auto");
		}

		return true;

	}

	// Whether an event tells of a window's size, in points or in pixels, or of its scale, which changes one of them
	static bool IsResizeEvent(const SDL_Event *event)
	{
		return event->type == SDL_EVENT_WINDOW_RESIZED || event->type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED || event->type == SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED;
	}

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
	void SDLApplication::EnterNativeModalLoop()
	{

		SDL_AddAtomicInt(&s_nativeModalLoopDepth, 1);
	}

	void SDLApplication::ExitNativeModalLoop()
	{

		int previousDepth = SDL_AddAtomicInt(&s_nativeModalLoopDepth, -1);
		if (previousDepth <= 1)
		{
			SDL_SetAtomicInt(&s_nativeModalLoopDepth, 0);
		}
	}


	// native-desktop's modal callback, which its drag source calls while OLE runs the drag's
	// own loop: a frame when one is due, as for a live resize, where no update, render or timer
	// ran for the whole drag (#2617). True lets the drag go on
	bool SDLApplication::AdvanceModal(void *)
	{

		SDLApplication *application = currentApplication;
		if (!application || SDL_GetCurrentThreadID() != application->mainThreadID)
			return true;
		if (!application->active || InBackground() || SDL_GetAtomicInt(&s_swapInProgress) != 0)
			return true;
		if (application->modalExceptionPending || application->modalNativeException || !application->modalCallbacks[3])
			return true;

		ScopedModalWatch watch;
		if (!watch.Entered())
			return true;

		EnterNativeModalLoop();

		try
		{
			ScopedModalCallbacks callbacks(application->modalCallbacks);
			application->PumpOneFrameFromWatch(NULL);
		}
		catch (...)
		{
			application->modalNativeException = std::current_exception();
		}

		ExitNativeModalLoop();
		return true;
	}

	bool SDLCALL SDLApplication::ModalEventWatch(void *userdata, SDL_Event *event)
	{

		SDLApplication *application = (SDLApplication *)userdata;
		if (!application || !event)
			return true;

		if (SDL_GetCurrentThreadID() != application->mainThreadID)
		{
			// SDL wakes only its own wait for an event pushed from another thread, and the
			// loop's wait is not SDL's. The event is queued once the watches return, so the
			// loop looks again if it gets there first.
			SDL_SetAtomicInt(&s_foreignPush, 1);
			Wake();
			return true;
		}

		if (!IsResizeEvent(event) && event->type != SDL_EVENT_WINDOW_EXPOSED && event->type != SDL_EVENT_WINDOW_MOVED)
			return true;
		if (!application->active || InBackground())
			return true;
		if (SDL_GetAtomicInt(&s_waitEventBlocking) == 0 && SDL_GetAtomicInt(&s_nativeModalLoopDepth) == 0)
			return true;

		if (application->modalExceptionPending || application->modalNativeException || !application->modalCallbacks[3])
			return true;

		// A window event queued while a frame is drawn doesn't draw another
		if (SDL_GetAtomicInt(&s_inModalEventWatch) != 0)
			return true;

		// SDL calls every watch with its event lock held, so a frame drawn here would make any
		// thread pushing an event wait for it, and anything the frame waits on that pushes one,
		// such as a local socket's thread it closes, would never finish. The frame is drawn once
		// SDL_PushEvent has returned, from the window's procedure. A resize is kept over other
		// events, as it draws even when no frame is due.
		bool pendingResize = application->modalFramePending && IsResizeEvent(&application->modalFrameEvent);
		if (!pendingResize)
			application->modalFrameEvent = *event;
		application->modalFramePending = true;
		return true;
	}

	void SDLApplication::RunPendingModalFrame()
	{

		SDLApplication *application = currentApplication;
		if (!application || !application->modalFramePending || SDL_GetCurrentThreadID() != application->mainThreadID)
			return;

		SDL_Event event = application->modalFrameEvent;
		application->modalFramePending = false;

		// Otherwise the frame loop draws it, as it handles the window event
		if (!application->active || InBackground())
			return;
		if (SDL_GetAtomicInt(&s_waitEventBlocking) == 0 && SDL_GetAtomicInt(&s_nativeModalLoopDepth) == 0)
			return;
		// A swap ends a frame under way, which the loop finishes before it handles the event
		if (SDL_GetAtomicInt(&s_swapInProgress) != 0)
			return;
		if (application->modalExceptionPending || application->modalNativeException || !application->modalCallbacks[3])
			return;

		// Prevent re-entry if rendering sends the window another message.
		ScopedModalWatch watch;
		if (!watch.Entered())
			return;

		try
		{
			ScopedModalCallbacks callbacks(application->modalCallbacks);
			application->PumpOneFrameFromWatch(&event);
		}
		catch (...)
		{
			application->modalNativeException = std::current_exception();
		}
	}

	void SDLApplication::SetModalCallbacks(ValuePointer* update, ValuePointer* render, ValuePointer* window, ValuePointer* rethrow)
	{
		for (int i = 0; i < 4; ++i)
			delete modalCallbacks[i];
		modalCallbacks[0] = update;
		modalCallbacks[1] = render;
		modalCallbacks[2] = window;
		modalCallbacks[3] = rethrow;
	}

	void SDLApplication::DeferModalException()
	{
		modalExceptionPending = true;
	}

	void SDLApplication::CheckModalException(bool blocking)
	{
		if (!modalExceptionPending && !modalNativeException)
			return;
		if (blocking)
		{
			SDL_SetAtomicInt(&s_waitEventBlocking, 0);
			System::GCExitBlocking();
		}
		if (modalNativeException)
		{
			std::exception_ptr exception = modalNativeException;
			modalNativeException = std::exception_ptr();
			std::rethrow_exception(exception);
		}
		modalExceptionPending = false;
		modalCallbacks[3]->Call();
	}

	void SDLApplication::PumpOneFrameFromWatch(SDL_Event *watchEvent)
	{

		if (!active || InBackground())
			return;

		bool isResizeEvent = watchEvent && IsResizeEvent(watchEvent);

		double now = GetCurrentTimeMs();
		bool frameDue = IsFrameDue(now);
		if (!frameDue && !isResizeEvent)
			return;

		ScopedModalGC gc;

		if (isResizeEvent)
		{
			ProcessWindowEvent(watchEvent);
		}

		// A new size is drawn at once, while Windows is still handling it: until a frame is drawn at that size the
		// window shows the last one stretched to it, so content laid out between due frames jumps as it's resized.
		if (frameDue || isResizeEvent)
		{
			DispatchFrame(now);
		}
	}
#endif

	int SDLApplication::Exec()
	{

		Init();

#ifdef EMSCRIPTEN
		emscripten_cancel_main_loop();
		emscripten_set_main_loop(UpdateFrame, 0, 0);
		emscripten_set_main_loop_timing(EM_TIMING_RAF, 1);
#endif

#if defined(IPHONE) || defined(EMSCRIPTEN)

		return 0;

#else

		while (active)
		{

			Update();
		}

		return Quit();

#endif
	}

	static bool IsWindowOpen(const std::vector<SDLWindow*> &windows, Uint32 windowID)
	{

		for (std::vector<SDLWindow*>::const_iterator iter = windows.begin (); iter != windows.end (); ++iter)
		{
			if (*iter && (*iter)->sdlWindow && SDL_GetWindowID ((*iter)->sdlWindow) == windowID)
				return true;
		}

		return false;
	}

	// The application's own events, as going to the background, are each window's, where they were sent to the window
	// the last window event was for, which was none before one had come. Each is looked up again before it hears it,
	// as a listener may close one
	void SDLApplication::DispatchToEachWindow(int type)
	{
		std::vector<Uint32> windowIDs;

		for (std::vector<SDLWindow*>::const_iterator iter = windows.begin (); iter != windows.end (); ++iter)
		{
			if (*iter && (*iter)->sdlWindow) windowIDs.push_back (SDL_GetWindowID ((*iter)->sdlWindow));
		}

		for (std::vector<Uint32>::const_iterator id = windowIDs.begin (); id != windowIDs.end (); ++id)
		{
			if (!IsWindowOpen (windows, *id)) continue;

			windowEvent.type = (WindowEventType)type;
			windowEvent.windowID = *id;
			WindowEvent::Dispatch(&windowEvent);
		}
	}

	void SDLApplication::HandleEvent(SDL_Event *event)
	{

#if defined(IPHONE) || defined(EMSCRIPTEN)

		int top = 0;
		gc_set_top_of_stack(&top, false);

#endif

		// What the user does here counts for System.userIdleTime where the system has no idle time of its own
		switch (event->type)
		{
		case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
		case SDL_EVENT_GAMEPAD_BUTTON_UP:
		case SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN:
		case SDL_EVENT_FINGER_DOWN:
		case SDL_EVENT_FINGER_MOTION:
		case SDL_EVENT_FINGER_UP:
		case SDL_EVENT_JOYSTICK_BUTTON_DOWN:
		case SDL_EVENT_JOYSTICK_BUTTON_UP:
		case SDL_EVENT_JOYSTICK_HAT_MOTION:
		case SDL_EVENT_KEY_DOWN:
		case SDL_EVENT_KEY_UP:
		case SDL_EVENT_MOUSE_BUTTON_DOWN:
		case SDL_EVENT_MOUSE_BUTTON_UP:
		case SDL_EVENT_MOUSE_MOTION:
		case SDL_EVENT_MOUSE_WHEEL:
		case SDL_EVENT_TEXT_EDITING:
		case SDL_EVENT_TEXT_INPUT:

			System::NoteUserInput();
			break;

		default:

			break;
		}

		switch (event->type)
		{

		case SDL_EVENT_WILL_ENTER_BACKGROUND:

			SDL_SetAtomicInt(&s_inBackground, 1);

			DispatchToEachWindow(WINDOW_DEACTIVATE);
			break;

		case SDL_EVENT_WILL_ENTER_FOREGROUND:

			break;

		case SDL_EVENT_DID_ENTER_FOREGROUND:

			lastUpdate = GetCurrentTimeMs();
			MakeFrameDue(lastUpdate);
			deltaRemainder = 0.0;
			DispatchToEachWindow(WINDOW_ACTIVATE);

			SDL_SetAtomicInt(&s_inBackground, 0);
			break;

		case SDL_EVENT_CLIPBOARD_UPDATE:

			ProcessClipboardEvent(event);
			break;

		case SDL_EVENT_GAMEPAD_AXIS_MOTION:
		case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
		case SDL_EVENT_GAMEPAD_BUTTON_UP:
		case SDL_EVENT_GAMEPAD_ADDED:
		case SDL_EVENT_GAMEPAD_REMOVED:
		case SDL_EVENT_GAMEPAD_SENSOR_UPDATE:
		case SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN:
		case SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION:
		case SDL_EVENT_GAMEPAD_TOUCHPAD_UP:

			ProcessGamepadEvent(event);
			break;

		case SDL_EVENT_DISPLAY_ORIENTATION:

			// this is the orientation of what is rendered, which
			// may not exactly match the orientation of the device,
			// if the app was locked to portrait or landscape.
			orientationEvent.type = DISPLAY_ORIENTATION_CHANGE;
			orientationEvent.orientation = event->display.data1;
			orientationEvent.display = GetDisplayIndex(event->display.displayID, false);
			if (orientationEvent.display >= 0)
				OrientationEvent::Dispatch(&orientationEvent);
			break;

		case SDL_EVENT_DISPLAY_ADDED:

			// The index it has now, as other displays may have come or gone since SDL queued the event (#2550). One
			// that has gone again was never seen
			orientationEvent.type = DISPLAY_CONNECT;
			orientationEvent.orientation = 0;
			orientationEvent.display = GetDisplayIndex(event->display.displayID, true);
			RememberDisplays();
			if (orientationEvent.display >= 0)
				OrientationEvent::Dispatch(&orientationEvent);
			break;

		case SDL_EVENT_DISPLAY_REMOVED:

			// The index it had, which another display may have by now
			orientationEvent.type = DISPLAY_DISCONNECT;
			orientationEvent.orientation = 0;
			orientationEvent.display = GetDisplayIndex(event->display.displayID, false);
			if (orientationEvent.display >= 0)
				OrientationEvent::Dispatch(&orientationEvent);
			s_displays.erase(std::remove(s_displays.begin(), s_displays.end(), event->display.displayID), s_displays.end());
			break;

		case SDL_EVENT_DISPLAY_MOVED:

			// Displays move as they are arranged or the primary display changes
			orientationEvent.type = DISPLAY_MOVE;
			orientationEvent.orientation = 0;
			orientationEvent.display = GetDisplayIndex(event->display.displayID, false);
			if (orientationEvent.display >= 0)
				OrientationEvent::Dispatch(&orientationEvent);
			break;

		case SDL_EVENT_DROP_FILE:
		case SDL_EVENT_DROP_TEXT:
		case SDL_EVENT_DROP_BEGIN:
		case SDL_EVENT_DROP_COMPLETE:

			ProcessDropEvent(event);
			break;

		case SDL_EVENT_FINGER_MOTION:
		case SDL_EVENT_FINGER_DOWN:
		case SDL_EVENT_FINGER_UP:

			ProcessTouchEvent(event);
			break;

		case SDL_EVENT_JOYSTICK_AXIS_MOTION:

			if (SDLJoystick::IsAccelerometer(event->jaxis.which))
			{

				ProcessSensorEvent(event);
			}
			else
			{

				ProcessJoystickEvent(event);
			}

			break;

		case SDL_EVENT_JOYSTICK_BALL_MOTION:
		case SDL_EVENT_JOYSTICK_BUTTON_DOWN:
		case SDL_EVENT_JOYSTICK_BUTTON_UP:
		case SDL_EVENT_JOYSTICK_HAT_MOTION:
		case SDL_EVENT_JOYSTICK_ADDED:
		case SDL_EVENT_JOYSTICK_REMOVED:

			ProcessJoystickEvent(event);
			break;

		case SDL_EVENT_KEY_DOWN:
		case SDL_EVENT_KEY_UP:

			ProcessKeyEvent(event);
			break;

		case SDL_EVENT_MOUSE_MOTION:
		case SDL_EVENT_MOUSE_BUTTON_DOWN:
		case SDL_EVENT_MOUSE_BUTTON_UP:
		case SDL_EVENT_MOUSE_WHEEL:

			ProcessMouseEvent(event);
			break;

#ifndef EMSCRIPTEN
		case SDL_EVENT_RENDER_DEVICE_RESET:

			renderEvent.type = RENDER_CONTEXT_LOST;
			RenderEvent::Dispatch(&renderEvent);

			renderEvent.type = RENDER_CONTEXT_RESTORED;
			RenderEvent::Dispatch(&renderEvent);

			renderEvent.type = RENDER;
			break;
#endif

		case SDL_EVENT_SENSOR_UPDATE:

			ProcessSensorEvent(event);
			break;

		case SDL_EVENT_TEXT_INPUT:
		case SDL_EVENT_TEXT_EDITING:

			ProcessTextEvent(event);
			break;

		case SDL_EVENT_WINDOW_MOUSE_ENTER:
		case SDL_EVENT_WINDOW_MOUSE_LEAVE:
		case SDL_EVENT_WINDOW_SHOWN:
		case SDL_EVENT_WINDOW_HIDDEN:
		case SDL_EVENT_WINDOW_FOCUS_GAINED:
		case SDL_EVENT_WINDOW_FOCUS_LOST:
		case SDL_EVENT_WINDOW_MAXIMIZED:
		case SDL_EVENT_WINDOW_MINIMIZED:
		case SDL_EVENT_WINDOW_MOVED:
		case SDL_EVENT_WINDOW_RESTORED:

			ProcessWindowEvent(event);

			// The frame rate drops while every window is minimised or hidden
			if (event->type == SDL_EVENT_WINDOW_SHOWN || event->type == SDL_EVENT_WINDOW_HIDDEN ||
				event->type == SDL_EVENT_WINDOW_MINIMIZED || event->type == SDL_EVENT_WINDOW_RESTORED ||
				event->type == SDL_EVENT_WINDOW_MAXIMIZED)
				UpdateWindowsHidden(true);

			// A window that comes back into view is drawn without waiting out an idle frame
			if (event->type == SDL_EVENT_WINDOW_SHOWN || event->type == SDL_EVENT_WINDOW_RESTORED ||
				event->type == SDL_EVENT_WINDOW_MAXIMIZED)
				SDL_SetAtomicInt(&s_frameRequested, 1);
			break;

		case SDL_EVENT_WINDOW_DISPLAY_CHANGED:

			// The display's refresh rate decides whether frames are swap paced
			ApplyMainLoopSettings();
			break;

		case SDL_EVENT_WINDOW_EXPOSED:

			ProcessWindowEvent(event);

			// The frame is Update's, once the rest of this turn's events are handled, or
			// the watch's while a native modal loop owns the thread. An exposed window
			// asks for one, which a loop running at its idle rate would otherwise put off.
			SDL_SetAtomicInt(&s_frameRequested, 1);
			break;

		case SDL_EVENT_WINDOW_RESIZED:
		case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
		case SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED:

			ProcessWindowEvent(event);

			// A new size is drawn by the frame that follows this turn's events
			SDL_SetAtomicInt(&s_frameRequested, 1);
			break;

		case SDL_EVENT_WINDOW_CLOSE_REQUESTED:

			ProcessWindowEvent(event);
			break;

		case SDL_EVENT_QUIT:

			// SDL raises SDL_EVENT_QUIT for exits the application did not initiate itself:
			// SIGTERM / SIGINT through its default signal handlers, Cmd+Q on macOS.
			// Stopping the loop here skips the Haxe side entirely: Window.onClose,
			// Application.onExit (documented as cancelable, but dispatched only after
			// Exec has already returned) and anything built on them, such as OpenFL's
			// NativeApplication "exiting". Route the quit as a close request on every
			// open window instead, so the same cancelable chain runs as for a click on
			// the close button. Only stop the loop outright when nothing is open; SDL
			// also raises SDL_EVENT_QUIT when the last window goes away.
#if defined(ANDROID) || defined(IPHONE) || defined(EMSCRIPTEN)
			// On mobile and the web, SDL_EVENT_QUIT means the system is ending the
			// application, which a close handler cannot refuse
			active = false;
#else
			if (windows.empty () || !WindowEvent::callback)
			{
				active = false;
				break;
			}

			{
				// Closing a window unregisters it, so iterate over a copy.
				// Of their IDs: a close listener may close another window, which a collection
				// then frees, so each is looked up again before it is asked. The application's
				// own window, the first, is asked first. One still open after it was asked
				// canceled its close, which ends the request, and the rest stay open.
				std::vector<Uint32> windowIDs;

				for (std::vector<SDLWindow*>::const_iterator iter = windows.begin (); iter != windows.end (); ++iter)
				{
					if (*iter && (*iter)->sdlWindow) windowIDs.push_back (SDL_GetWindowID ((*iter)->sdlWindow));
				}

				for (std::vector<Uint32>::const_iterator id = windowIDs.begin (); id != windowIDs.end (); ++id)
				{
					if (!IsWindowOpen (windows, *id)) continue;

					windowEvent.type = WINDOW_CLOSE;
					windowEvent.windowID = *id;
					WindowEvent::Dispatch (&windowEvent);

					if (!active || IsWindowOpen (windows, *id)) break;
				}
			}
#endif

			break;

		default:

			if (localSocketEventType != 0 && event->type == localSocketEventType)
			{
				LocalSocket::Update();
				break;
			}

			// Pushed by Android's and iOS's code as the keyboard on the screen is shown or hidden
			if (SDLScreenKeyboard::ProcessEvent(event, &windowEvent))
			{
				WindowEvent::Dispatch(&windowEvent);
				break;
			}

#if !defined(HX_WINDOWS) || defined(HX_WINRT)
			// Pushed by Wake to end the wait, with nothing of its own to do
			if (s_wakeEventType != 0 && event->type == s_wakeEventType)
			{
				SDL_SetAtomicInt(&s_wakeQueued, 0);
				break;
			}
#endif

			// Menu and tray icon events queued by SDLMenu use a registered event type
			ProcessMenuEvent(event);
			ProcessTrayIconEvent(event);
			break;
		}
	}

	void SDLApplication::Init()
	{

		active = true;
		deltaRemainder = 0.0;
		lastUpdate = GetCurrentTimeMs();
		MakeFrameDue(lastUpdate);
		frameForced = false;
		framePending = false;
		inputHoldUntil = 0.0;
		firstTime = true;
		dispatchedWindowSizes.clear();
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		SDL_SetAtomicInt(&s_nativeModalLoopDepth, 0);
#endif
		CalibrateSleepGuard(true);
	}

	void SDLApplication::ProcessClipboardEvent(SDL_Event *event)
	{

		if (ClipboardEvent::callback)
		{

			clipboardEvent.type = CLIPBOARD_UPDATE;

			ClipboardEvent::Dispatch(&clipboardEvent);
		}
	}

	void SDLApplication::ProcessDropEvent(SDL_Event *event)
	{

		if (DropEvent::callback)
		{

			switch (event->type)
			{
			case SDL_EVENT_DROP_TEXT:
				dropEvent.type = DROP_TEXT;
				break;
			case SDL_EVENT_DROP_BEGIN:
				dropEvent.type = DROP_BEGIN;
				break;
			case SDL_EVENT_DROP_COMPLETE:
				dropEvent.type = DROP_COMPLETE;
				break;
			default:
				dropEvent.type = DROP_FILE;
				break;
			}

			// SDL frees it once the event is handled
			dropEvent.file = (vbyte *)event->drop.data;
			dropEvent.windowID = event->drop.windowID;

			DropEvent::Dispatch(&dropEvent);
			dropEvent.file = NULL;
		}
	}

	void SDLApplication::ProcessGamepadEvent(SDL_Event *event)
	{

		if (GamepadEvent::callback)
		{

			switch (event->type)
			{

			case SDL_EVENT_GAMEPAD_AXIS_MOTION:

				if (gamepadsAxisMap[event->gaxis.which].empty())
				{

					gamepadsAxisMap[event->gaxis.which][event->gaxis.axis] = event->gaxis.value;
				}
				else if (gamepadsAxisMap[event->gaxis.which][event->gaxis.axis] == event->gaxis.value)
				{

					break;
				}

				gamepadEvent.type = GAMEPAD_AXIS_MOVE;
				gamepadEvent.axis = event->gaxis.axis;
				gamepadEvent.id = event->gaxis.which;
				gamepadEvent.timestamp = GetEventTimestamp(event);

				if (event->gaxis.value > -analogAxisDeadZone && event->gaxis.value < analogAxisDeadZone)
				{

					if (gamepadsAxisMap[event->gaxis.which][event->gaxis.axis] != 0)
					{

						gamepadsAxisMap[event->gaxis.which][event->gaxis.axis] = 0;
						gamepadEvent.axisValue = 0;
						GamepadEvent::Dispatch(&gamepadEvent);
					}

					break;
				}

				gamepadsAxisMap[event->gaxis.which][event->gaxis.axis] = event->gaxis.value;
				gamepadEvent.axisValue = event->gaxis.value / (event->gaxis.value > 0 ? 32767.0 : 32768.0);

				GamepadEvent::Dispatch(&gamepadEvent);
				break;

			case SDL_EVENT_GAMEPAD_BUTTON_DOWN:

				gamepadEvent.type = GAMEPAD_BUTTON_DOWN;
				gamepadEvent.button = SDLGamepad::GetButton(event->gbutton.which, event->gbutton.button);
				gamepadEvent.id = event->gbutton.which;
				gamepadEvent.timestamp = GetEventTimestamp(event);

				GamepadEvent::Dispatch(&gamepadEvent);
				break;

			case SDL_EVENT_GAMEPAD_BUTTON_UP:

				gamepadEvent.type = GAMEPAD_BUTTON_UP;
				gamepadEvent.button = SDLGamepad::GetButton(event->gbutton.which, event->gbutton.button);
				gamepadEvent.id = event->gbutton.which;
				gamepadEvent.timestamp = GetEventTimestamp(event);

				GamepadEvent::Dispatch(&gamepadEvent);
				break;

			case SDL_EVENT_GAMEPAD_ADDED:

				if (SDLGamepad::Connect(event->gdevice.which))
				{

					gamepadEvent.type = GAMEPAD_CONNECT;
					gamepadEvent.id = SDLGamepad::GetInstanceID(event->gdevice.which);
					gamepadEvent.timestamp = GetEventTimestamp(event);

					GamepadEvent::Dispatch(&gamepadEvent);
				}

				break;

			case SDL_EVENT_GAMEPAD_REMOVED:
			{

				gamepadEvent.type = GAMEPAD_DISCONNECT;
				gamepadEvent.id = event->gdevice.which;
				gamepadEvent.timestamp = GetEventTimestamp(event);

				GamepadEvent::Dispatch(&gamepadEvent);
				SDLGamepad::Disconnect(event->gdevice.which);
				break;
			}

			case SDL_EVENT_GAMEPAD_SENSOR_UPDATE:

				// The sensor goes in axis, and its readings in x, y and z
				gamepadEvent.type = GAMEPAD_SENSOR_UPDATE;
				gamepadEvent.id = event->gsensor.which;
				gamepadEvent.axis = event->gsensor.sensor;
				gamepadEvent.x = event->gsensor.data[0];
				gamepadEvent.y = event->gsensor.data[1];
				gamepadEvent.z = event->gsensor.data[2];
				gamepadEvent.timestamp = GetEventTimestamp(event);

				GamepadEvent::Dispatch(&gamepadEvent);
				break;

			case SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN:
			case SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION:
			case SDL_EVENT_GAMEPAD_TOUCHPAD_UP:

				// The finger goes in button, and where it is in x and y
				gamepadEvent.type = event->type == SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN ? GAMEPAD_TOUCHPAD_DOWN : (event->type == SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION ? GAMEPAD_TOUCHPAD_MOVE : GAMEPAD_TOUCHPAD_UP);
				gamepadEvent.id = event->gtouchpad.which;
				gamepadEvent.button = event->gtouchpad.finger;
				gamepadEvent.x = event->gtouchpad.x;
				gamepadEvent.y = event->gtouchpad.y;
				gamepadEvent.z = event->gtouchpad.pressure;
				gamepadEvent.timestamp = GetEventTimestamp(event);

				GamepadEvent::Dispatch(&gamepadEvent);
				break;
			}
		}
	}

	void SDLApplication::ProcessJoystickEvent(SDL_Event *event)
	{

		if (JoystickEvent::callback)
		{

			switch (event->type)
			{

			case SDL_EVENT_JOYSTICK_AXIS_MOTION:

				if (!SDLJoystick::IsAccelerometer(event->jaxis.which))
				{

					joystickEvent.type = JOYSTICK_AXIS_MOVE;
					joystickEvent.index = event->jaxis.axis;
					joystickEvent.x = event->jaxis.value / (event->jaxis.value > 0 ? 32767.0 : 32768.0);
					joystickEvent.id = event->jaxis.which;

					JoystickEvent::Dispatch(&joystickEvent);
				}
				break;

			case SDL_EVENT_JOYSTICK_BUTTON_DOWN:

				if (!SDLJoystick::IsAccelerometer(event->jbutton.which))
				{

					joystickEvent.type = JOYSTICK_BUTTON_DOWN;
					joystickEvent.index = event->jbutton.button;
					joystickEvent.id = event->jbutton.which;

					JoystickEvent::Dispatch(&joystickEvent);
				}
				break;

			case SDL_EVENT_JOYSTICK_BUTTON_UP:

				if (!SDLJoystick::IsAccelerometer(event->jbutton.which))
				{

					joystickEvent.type = JOYSTICK_BUTTON_UP;
					joystickEvent.index = event->jbutton.button;
					joystickEvent.id = event->jbutton.which;

					JoystickEvent::Dispatch(&joystickEvent);
				}
				break;

			case SDL_EVENT_JOYSTICK_HAT_MOTION:

				if (!SDLJoystick::IsAccelerometer(event->jhat.which))
				{

					joystickEvent.type = JOYSTICK_HAT_MOVE;
					joystickEvent.index = event->jhat.hat;
					joystickEvent.eventValue = event->jhat.value;
					joystickEvent.id = event->jhat.which;

					JoystickEvent::Dispatch(&joystickEvent);
				}
				break;

			case SDL_EVENT_JOYSTICK_ADDED:

				if (SDLJoystick::Connect(event->jdevice.which))
				{

					joystickEvent.type = JOYSTICK_CONNECT;
					joystickEvent.id = SDLJoystick::GetInstanceID(event->jdevice.which);

					JoystickEvent::Dispatch(&joystickEvent);
				}
				break;

			case SDL_EVENT_JOYSTICK_REMOVED:

				if (!SDLJoystick::IsAccelerometer(event->jdevice.which))
				{

					joystickEvent.type = JOYSTICK_DISCONNECT;
					joystickEvent.id = event->jdevice.which;

					JoystickEvent::Dispatch(&joystickEvent);
					SDLJoystick::Disconnect(event->jdevice.which);
				}
				break;
			}
		}
	}

	void SDLApplication::ProcessKeyEvent(SDL_Event *event)
	{

		if (KeyEvent::callback)
		{

			switch (event->type)
			{

			case SDL_EVENT_KEY_DOWN:
				keyEvent.type = KEY_DOWN;
				break;
			case SDL_EVENT_KEY_UP:
				keyEvent.type = KEY_UP;
				break;
			}

			keyEvent.keyCode = SDLKeyCode::FromSDL(event->key.key);
			keyEvent.modifier = event->key.mod;
			keyEvent.timestamp = GetEventTimestamp(event);
			keyEvent.windowID = event->key.windowID;

			if (keyEvent.type == KEY_DOWN)
			{

				if (keyEvent.keyCode == SDLK_CAPSLOCK)
					keyEvent.modifier |= SDL_KMOD_CAPS;
				if (keyEvent.keyCode == SDLK_LALT)
					keyEvent.modifier |= SDL_KMOD_LALT;
				if (keyEvent.keyCode == SDLK_LCTRL)
					keyEvent.modifier |= SDL_KMOD_LCTRL;
				if (keyEvent.keyCode == SDLK_LGUI)
					keyEvent.modifier |= SDL_KMOD_LGUI;
				if (keyEvent.keyCode == SDLK_LSHIFT)
					keyEvent.modifier |= SDL_KMOD_LSHIFT;
				if (keyEvent.keyCode == SDLK_MODE)
					keyEvent.modifier |= SDL_KMOD_MODE;
				if (keyEvent.keyCode == SDLK_NUMLOCKCLEAR)
					keyEvent.modifier |= SDL_KMOD_NUM;
				if (keyEvent.keyCode == SDLK_RALT)
					keyEvent.modifier |= SDL_KMOD_RALT;
				if (keyEvent.keyCode == SDLK_RCTRL)
					keyEvent.modifier |= SDL_KMOD_RCTRL;
				if (keyEvent.keyCode == SDLK_RGUI)
					keyEvent.modifier |= SDL_KMOD_RGUI;
				if (keyEvent.keyCode == SDLK_RSHIFT)
					keyEvent.modifier |= SDL_KMOD_RSHIFT;
			}

			KeyEvent::Dispatch(&keyEvent);
		}
	}

	void SDLApplication::ProcessMenuEvent(SDL_Event *event)
	{

		Uint32 windowID;
		int id;

		if (!MenuEvent::callback)
			return;

		if (SDLMenu::GetSelection(event, &windowID, &id))
		{

			menuEvent.type = MENU_SELECT;
			menuEvent.id = id;
			menuEvent.windowID = windowID;

			MenuEvent::Dispatch(&menuEvent);
		}
		else if (SDLMenu::GetDockMenuSelection(event, &id))
		{

			menuEvent.type = MENU_DOCK_SELECT;
			menuEvent.id = id;
			menuEvent.windowID = 0;

			MenuEvent::Dispatch(&menuEvent);
		}
		else
		{

			int source;

			if (SDLMenu::GetClose(event, &windowID, &id, &source) && source >= 0 && source <= 3)
			{

				// One type for each place a menu belongs, in native_desktop's MenuSource order
				menuEvent.type = (MenuEventType)(MENU_CLOSE_WINDOW + source);
				menuEvent.id = id;
				menuEvent.windowID = windowID;

				MenuEvent::Dispatch(&menuEvent);
			}
		}
	}

	void SDLApplication::ProcessMouseEvent(SDL_Event *event)
	{

		if (MouseEvent::callback)
		{

			// The motion, button and wheel events all have the window here
			SDL_Window *window = SDL_GetWindowFromID(event->motion.windowID);
			int dpi = SDLDisplay::GetWindowDPI(window);

			switch (event->type)
			{

			case SDL_EVENT_MOUSE_MOTION:

				mouseEvent.type = MOUSE_MOVE;
				mouseEvent.x = SDLDisplay::ToPoints((double)event->motion.x, dpi);
				mouseEvent.y = SDLDisplay::ToPoints((double)event->motion.y, dpi);

				// A locked mouse moves by what the mouse itself reports, which has no scale
				if (window && SDL_GetWindowRelativeMouseMode(window))
					dpi = 96;

				mouseEvent.movementX = SDLDisplay::ToPoints((double)event->motion.xrel, dpi);
				mouseEvent.movementY = SDLDisplay::ToPoints((double)event->motion.yrel, dpi);
				break;

			case SDL_EVENT_MOUSE_BUTTON_DOWN:

				// SDL captures while buttons are held, before queued events
				// reach Lime. Replaying capture here can recapture after SDL has
				// already processed a complete down/up batch. Lime captures for
				// touch-synthesized mouse events (excluded by SDL auto capture),
				// and applications that disable it.
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
				if (event->button.which == SDL_TOUCH_MOUSEID || !SDL_GetHintBoolean(SDL_HINT_MOUSE_AUTO_CAPTURE, true))
#endif
				{
					SDL_CaptureMouse(true);
					mouseCaptureRequested = true;
				}

				mouseEvent.type = MOUSE_DOWN;
				mouseEvent.button = event->button.button - 1;
				mouseEvent.x = SDLDisplay::ToPoints((double)event->button.x, dpi);
				mouseEvent.y = SDLDisplay::ToPoints((double)event->button.y, dpi);
				mouseEvent.clickCount = event->button.clicks;
				break;

			case SDL_EVENT_MOUSE_BUTTON_UP:

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
				// Release our own request even if the hint changed while held.
				if (mouseCaptureRequested || event->button.which == SDL_TOUCH_MOUSEID || !SDL_GetHintBoolean(SDL_HINT_MOUSE_AUTO_CAPTURE, true))
#endif
				{
					SDL_CaptureMouse(false);
					mouseCaptureRequested = false;
				}

				mouseEvent.type = MOUSE_UP;
				mouseEvent.button = event->button.button - 1;
				mouseEvent.x = SDLDisplay::ToPoints((double)event->button.x, dpi);
				mouseEvent.y = SDLDisplay::ToPoints((double)event->button.y, dpi);
				mouseEvent.clickCount = event->button.clicks;
				break;

			case SDL_EVENT_MOUSE_WHEEL:

				mouseEvent.type = MOUSE_WHEEL;

				// Whole steps, and, in movementX and movementY, the fractions of a
				// step that touchpads and smooth wheels scroll by, for windows
				// with preciseMouseWheel
				if (event->wheel.direction == SDL_MOUSEWHEEL_FLIPPED)
				{

					mouseEvent.x = -event->wheel.integer_x;
					mouseEvent.y = -event->wheel.integer_y;
					mouseEvent.movementX = -event->wheel.x;
					mouseEvent.movementY = -event->wheel.y;
				}
				else
				{

					mouseEvent.x = event->wheel.integer_x;
					mouseEvent.y = event->wheel.integer_y;
					mouseEvent.movementX = event->wheel.x;
					mouseEvent.movementY = event->wheel.y;
				}
				break;
			}

			mouseEvent.windowID = event->button.windowID;
			mouseEvent.timestamp = GetEventTimestamp(event);
			MouseEvent::Dispatch(&mouseEvent);
		}
	}

	void SDLApplication::ProcessSensorEvent(SDL_Event *event)
	{

		if (event->type == SDL_EVENT_SENSOR_UPDATE)
		{

			// Each update carries all three axes, so it needs nothing the accelerometer's event holds
			SensorEvent gyroscopeEvent;

			if (SensorEvent::callback && SDLSensor::ProcessEvent(event, &gyroscopeEvent))
			{

				SensorEvent::Dispatch(&gyroscopeEvent);
			}

			return;
		}

		if (SensorEvent::callback)
		{

			double value = event->jaxis.value / 32767.0f;

			switch (event->jaxis.axis)
			{

			case 0:
				sensorEvent.x = value;
				break;
			case 1:
				sensorEvent.y = value;
				break;
			case 2:
				sensorEvent.z = value;
				break;
			default:
				break;
			}

			SensorEvent::Dispatch(&sensorEvent);
		}
	}

	void SDLApplication::ProcessTextEvent(SDL_Event *event)
	{

		if (TextEvent::callback)
		{

			const char *text = "";

			switch (event->type)
			{

			case SDL_EVENT_TEXT_INPUT:

				textEvent.type = TEXT_INPUT;
				textEvent.windowID = event->text.windowID;
				text = event->text.text ? event->text.text : "";
				break;

			case SDL_EVENT_TEXT_EDITING:

				textEvent.type = TEXT_EDIT;
				textEvent.start = event->edit.start;
				textEvent.length = event->edit.length;
				textEvent.windowID = event->edit.windowID;
				text = event->edit.text ? event->edit.text : "";
				break;
			}

			if (textEvent.text)
			{

				free(textEvent.text);
			}

			textEvent.text = (vbyte *)malloc(strlen(text) + 1);
			strcpy((char *)textEvent.text, text);

			TextEvent::Dispatch(&textEvent);
		}
	}

	void SDLApplication::ProcessTouchEvent(SDL_Event *event)
	{

		if (TouchEvent::callback)
		{

			switch (event->type)
			{

			case SDL_EVENT_FINGER_MOTION:

				touchEvent.type = TOUCH_MOVE;
				break;

			case SDL_EVENT_FINGER_DOWN:

				touchEvent.type = TOUCH_START;
				break;

			case SDL_EVENT_FINGER_UP:

				touchEvent.type = TOUCH_END;
				break;
			}

			touchEvent.x = event->tfinger.x;
			touchEvent.y = event->tfinger.y;
			touchEvent.id = event->tfinger.fingerID;
			touchEvent.dx = event->tfinger.dx;
			touchEvent.dy = event->tfinger.dy;
			touchEvent.pressure = event->tfinger.pressure;
			touchEvent.device = event->tfinger.touchID;
			touchEvent.timestamp = GetEventTimestamp(event);

			TouchEvent::Dispatch(&touchEvent);
		}
	}

	// Reads the size of a window that SDL says has changed, and gives false where Lime has already heard of it. SDL has
	// an event for the size in points, one for the size in pixels and one for the scale, and a resize sends more than
	// one. A window that moves to a display of another scale keeps its size in points, and its size in pixels changes.
	bool SDLApplication::ReadWindowSize(Uint32 windowID, int *width, int *height)
	{
		SDL_Window *window = SDL_GetWindowFromID(windowID);
		if (!window)
			return false;

		SDLDisplay::GetWindowSize(window, width, height);

		std::pair<int, int> points(*width, *height);
		std::pair<int, int> pixels(0, 0);
		SDL_GetWindowSizeInPixels(window, &pixels.first, &pixels.second);

		std::pair<std::pair<int, int>, std::pair<int, int>> size(points, pixels);
		std::map<Uint32, std::pair<std::pair<int, int>, std::pair<int, int>>>::iterator previous = dispatchedWindowSizes.find(windowID);
		if (previous != dispatchedWindowSizes.end() && previous->second == size)
			return false;
		dispatchedWindowSizes[windowID] = size;
		return true;
	}

	// Windows scales a window that is dragged to a display of another scale, and SDL 3 holds one that can't be resized
	// to its size in pixels, where Lime's windows keep their size in points
	void SDLApplication::KeepSizeInPoints(Uint32 windowID)
	{
		SDL_Window *window = SDL_GetWindowFromID(windowID);
		std::map<Uint32, std::pair<std::pair<int, int>, std::pair<int, int>>>::iterator previous = dispatchedWindowSizes.find(windowID);

		if (!SDLDisplay::IsScaled() || !window || previous == dispatchedWindowSizes.end())
			return;
		if (SDL_GetWindowFlags(window) & (SDL_WINDOW_RESIZABLE | SDL_WINDOW_FULLSCREEN | SDL_WINDOW_MAXIMIZED | SDL_WINDOW_MINIMIZED))
			return;

		SDLDisplay::SetWindowSize(window, previous->second.first.first, previous->second.first.second);
	}

	void SDLApplication::ProcessTrayIconEvent(SDL_Event *event)
	{

		int id;
		int type;
		int itemID;
		int x;
		int y;

		if (TrayIconEvent::callback && SDLMenu::GetTrayIconEvent(event, &id, &type, &itemID, &x, &y))
		{

			trayIconEvent.type = (TrayIconEventType)type;
			trayIconEvent.id = id;
			trayIconEvent.itemID = itemID;
			trayIconEvent.x = x;
			trayIconEvent.y = y;

			TrayIconEvent::Dispatch(&trayIconEvent);
		}
	}

	void SDLApplication::ProcessWindowEvent(SDL_Event *event)
	{

		if (WindowEvent::callback)
		{

			switch (event->type)
			{

			case SDL_EVENT_WINDOW_SHOWN:
				windowEvent.type = WINDOW_SHOW;
				break;
			case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
				windowEvent.type = WINDOW_CLOSE;
				break;
			case SDL_EVENT_WINDOW_HIDDEN:
				windowEvent.type = WINDOW_HIDE;
				break;
			case SDL_EVENT_WINDOW_MOUSE_ENTER:
				windowEvent.type = WINDOW_ENTER;
				break;
			case SDL_EVENT_WINDOW_FOCUS_GAINED:
				windowEvent.type = WINDOW_FOCUS_IN;
				break;
			case SDL_EVENT_WINDOW_FOCUS_LOST:
				windowEvent.type = WINDOW_FOCUS_OUT;
				break;
			case SDL_EVENT_WINDOW_MOUSE_LEAVE:
				windowEvent.type = WINDOW_LEAVE;
				break;
			case SDL_EVENT_WINDOW_MAXIMIZED:
				windowEvent.type = WINDOW_MAXIMIZE;
				break;
			case SDL_EVENT_WINDOW_MINIMIZED:
				windowEvent.type = WINDOW_MINIMIZE;
				break;
			case SDL_EVENT_WINDOW_EXPOSED:
				windowEvent.type = WINDOW_EXPOSE;
				break;

			case SDL_EVENT_WINDOW_MOVED:

				windowEvent.type = WINDOW_MOVE;
				windowEvent.x = event->window.data1;
				windowEvent.y = event->window.data2;
				SDLDisplay::PositionToPoints(&windowEvent.x, &windowEvent.y);
				break;

			case SDL_EVENT_WINDOW_RESIZED:
			case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
			case SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED:

				if (event->type == SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED)
					KeepSizeInPoints(event->window.windowID);

				if (!ReadWindowSize(event->window.windowID, &windowEvent.width, &windowEvent.height))
					return;

				windowEvent.type = WINDOW_RESIZE;
				break;

			case SDL_EVENT_WINDOW_RESTORED:
				windowEvent.type = WINDOW_RESTORE;
				break;
			}

			windowEvent.windowID = event->window.windowID;
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
			try {
				// A new size is drawn at once, due or not: until a frame is drawn at that size
				// the window shows the last one stretched to it. Only while Windows resizes it: a size
				// the application set asks for a frame, which comes when one is due.
				if (IsResizeEvent(event) && SDL_GetAtomicInt(&s_nativeModalLoopDepth) != 0)
					frameForced = true;
				WindowEvent::Dispatch(&windowEvent);
				if (modalExceptionPending && IsResizeEvent(event))
					dispatchedWindowSizes.erase(event->window.windowID);
			} catch (...) {
				// A failed resize callback must be retryable at the same dimensions.
				if (IsResizeEvent(event))
					dispatchedWindowSizes.erase(event->window.windowID);
				throw;
			}
#else
			WindowEvent::Dispatch(&windowEvent);
#endif
		}
	}

	int SDLApplication::Quit()
	{

		applicationEvent.type = EXIT;
		ApplicationEvent::Dispatch(&applicationEvent);
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		if (modalWatchInstalled)
		{
			SDL_RemoveEventWatch(ModalEventWatch, this);
			modalWatchInstalled = false;
		}
		SDL_SetAtomicInt(&s_nativeModalLoopDepth, 0);
#endif

		SDL_RemoveEventWatch(BackgroundWatch, NULL);

#ifdef LIME_SDL_SOUND
		// Not under a stream being refilled on another thread
		SDLSound::Quit ();
#endif

		SDL_QuitSubSystem(initFlags);

		SDL_Quit();

		return 0;
	}

	void SDLApplication::RegisterWindow(SDLWindow *window)
	{

		if (window && std::find (windows.begin (), windows.end (), window) == windows.end ())
		{
			windows.push_back (window);
			window->SetVSyncMode (requestedVSyncMode);
			UpdateWindowsHidden (false);
			RefreshVSyncState ();
		}

#ifdef IPHONE
		SDL_SetiOSAnimationCallback(window->sdlWindow, 1, UpdateFrame, NULL);
#endif
	}

	void SDLApplication::UnregisterWindow(SDLWindow *window)
	{

		if (window) dispatchedWindowSizes.erase(window->GetID());
		windows.erase (std::remove (windows.begin (), windows.end (), window), windows.end ());
		UpdateWindowsHidden (false);
		RefreshVSyncState ();
	}

	void SDLApplication::UpdateWindowsHidden(bool apply)
	{

		// An application without windows isn't limited, as it may draw nothing on purpose
		int shown = 0;
		int counted = 0;

		for (std::vector<SDLWindow*>::const_iterator iter = windows.begin (); iter != windows.end (); ++iter)
		{
			if (!*iter || !(*iter)->sdlWindow)
				continue;

			counted++;
			if (!(SDL_GetWindowFlags ((*iter)->sdlWindow) & (SDL_WINDOW_MINIMIZED | SDL_WINDOW_HIDDEN)))
				shown++;
		}

		bool hidden = (counted > 0 && shown == 0);

		if (hidden != windowsHidden)
		{
			windowsHidden = hidden;
			if (apply) ApplyMainLoopSettings ();
		}
	}

	void SDLApplication::SetBackgroundFrameRate(double frameRate)
	{

		double rate = (frameRate > 0.0) ? frameRate : 0.0;
		if (rate == requestedBackgroundFrameRate)
			return;

		requestedBackgroundFrameRate = rate;
		if (windowsHidden) ApplyMainLoopSettings ();
	}

	void SDLApplication::SetIdleEvents(bool enabled)
	{

		idleEvents = enabled;
	}

	void SDLApplication::SetMainLoop(int profile, double frameRate, int timePrecision, int busyWait, int uncapMode)
	{

		requestedProfile = profile;
		requestedFrameRate = frameRate;
		requestedTimePrecisionMode = timePrecision;
		requestedBusyWaitMode = busyWait;
		requestedUncapMode = uncapMode;
		ApplyMainLoopSettings();
	}

	void SDLApplication::SetFrameRate(double frameRate)
	{

		requestedFrameRate = frameRate;
		ApplyMainLoopSettings();
	}

	bool SDLApplication::SetMenu(const unsigned char *data, int length)
	{

		return SDLMenu::SetApplicationMenu(data, length);
	}

	void SDLApplication::SetVSyncMode(int vsyncMode)
	{

		bool changed = (vsyncMode != requestedVSyncMode);
		requestedVSyncMode = vsyncMode;

		for (std::vector<SDLWindow*>::iterator iter = windows.begin (); iter != windows.end (); ++iter)
		{
			// A window applies its mode when it is made, so one already in this mode is left alone
			if (*iter && (*iter)->GetRequestedVSyncMode () != requestedVSyncMode)
			{
				(*iter)->SetVSyncMode (requestedVSyncMode);
				changed = true;
			}
		}

		if (changed)
			RefreshVSyncState();
	}

	bool SDLApplication::Update()
	{

		// Windows the collector finalized, deleted here on the main thread (#2625)
		DeleteQueuedWindows();
		SDLTrayIcon::Update();
		LocalSocket::Update();
		Geolocation::Update();

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		CheckModalException();
#endif
		Uint64 framesBeforeEvents = dispatchedFrames;
		SDL_Event event;
		event.type = -1;
		int waited = WAIT_NONE;
		int handled = 0;

#if (!defined(IPHONE) && !defined(EMSCRIPTEN))

		// A turn of the loop: wait until there is something to do, collect the system's events
		// once, handle every one of them, then run a frame if one is due. A loop with a frame
		// due, as an uncapped one always has, doesn't wait.
		if (active && (InBackground() || !firstTime))
		{
			waited = WaitEvent(&event);

			if (waited == WAIT_EVENT)
			{
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
				CheckModalException();
#endif
				if (!IsWakeEvent(event))
					handled++;
				HandleEvent(&event);
				event.type = -1;
				if (!active)
					return active;
			}
		}

		firstTime = false;

#endif

		// One pump for each turn: the wait's own, where it made one
		if (waited == WAIT_NONE)
			SDL_PumpEvents();

		double collected = GetCurrentTimeMs();

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		CheckModalException();
#endif

		// Every event collected comes before the frame, whether or not one is due: a frame is
		// drawn from the input before it, and a frame that went first would leave input only the
		// time frames don't use. The count is taken before any is handled, so events that arrive
		// meanwhile wait for the next turn and can't hold a frame back. One is fetched at a time,
		// which keeps a SYSWMEVENT's message valid while it is handled.
		int queued = QueuedEvents();

#if defined(HX_WINDOWS) && !defined(HX_WINRT)
		if (SDL_SetAtomicInt(&s_foreignPush, 0) != 0)
		{
			// Woken for an event another thread was pushing, which SDL queues just after
			for (int i = 0; i < 8 && queued == 0; i++)
			{
				SwitchToThread();
				queued = QueuedEvents();
			}

			// A thread running on another processor isn't waited for by that, so the next
			// wait is a short one, and the queue is read again when it ends
			if (queued == 0)
				lookAgain = true;
		}
#endif

		while (queued-- > 0)
		{
			if (SDL_PeepEvents(&event, 1, SDL_GETEVENT, SDL_EVENT_FIRST, SDL_EVENT_LAST) != 1)
				break;

			if (!IsWakeEvent(event))
				handled++;
			HandleEvent(&event);
			event.type = -1;
#if defined(HX_WINDOWS) && !defined(HX_WINRT)
			CheckModalException();
#endif
			if (!active)
				return active;
		}

		// Input that follows within the profile's interval waits for the interval to pass
		if (handled > 0)
			inputHoldUntil = collected + inputInterval;

		currentUpdate = GetCurrentTimeMs();

#if defined(IPHONE) || defined(APPLETV) || defined(EMSCRIPTEN)
		// Called once a refresh by the display, so a frame due within a quarter of one is drawn
		// now, where one due a fraction of a millisecond later waited a whole refresh, and a cap
		// that divides the refresh rate alternated between one and two refreshes (#2615)
		double frameSlack = displayRefreshRate > 0.0 ? 250.0 / displayRefreshRate : 0.0;
#else
		double frameSlack = 0.0;
#endif

		if (!InBackground() && dispatchedFrames == framesBeforeEvents && (frameForced || IsFrameDue(currentUpdate + frameSlack)))
		{

			DispatchFrame(currentUpdate);
		}
#if defined(IPHONE) || defined(EMSCRIPTEN)
		// SDL or the browser calls for an update at each refresh of the display, and no wait runs
		// the timers between frames, so an update without a frame runs those that are due
		else if (!InBackground() && IsTimerDue(currentUpdate))
		{
			int top = 0;
			gc_set_top_of_stack(&top, false);

			DispatchTimers();
		}
#endif

		frameForced = false;
		return active;
	}

	void SDLApplication::UpdateFrame()
	{

#ifdef EMSCRIPTEN
		System::GCTryExitBlocking();
#endif

		currentApplication->Update();

#ifdef EMSCRIPTEN
		System::GCTryEnterBlocking();
#endif
	}

	void SDLApplication::UpdateFrame(void *)
	{

		UpdateFrame();
	}

	int SDLApplication::WaitEvent(SDL_Event *event)
	{

		if (InBackground())
		{
			System::GCEnterBlocking();
			SDL_SetAtomicInt(&s_waitEventBlocking, 1);
			int result = SDL_WaitEventTimeout(event, 100);
			SDL_SetAtomicInt(&s_waitEventBlocking, 0);
			System::GCExitBlocking();
			return (result == 1) ? WAIT_EVENT : WAIT_NONE;
		}

		// An idle event is due as the wait begins
		idleArmed = true;

#if defined(HX_WINDOWS) && !defined(HX_WINRT)

		// One wait for each turn, on a timer set to when the frame is due, which input and Wake
		// end. SDL's own wait counts in whole milliseconds and pumps as it goes round, so it
		// isn't used here, and its pump is left to Update.

		// SDL reads controllers as it pumps, so the wait is cut short to pump for them
		int devicePoll = DevicePollInterval();
		double pollMs = 0.0;
		if (devicePoll > 0)
			pollMs = (devicePoll > 1 || inputInterval < 1.0) ? (double)devicePoll : inputInterval;

		for (;;)
		{

			double now = GetCurrentTimeMs();
			if (IsFrameDue(now))
				return WAIT_NONE;

			// Events the application queued itself, as a window does when a listener resizes
			// it, are in SDL's queue and not the system's, which is all the wait hears
			if (QueuedEvents() > 0)
				return WAIT_NONE;

			if (IsTimerDue(now))
			{
				DispatchTimers();
				continue;
			}

			if (IsIdleDue(now))
			{
				DispatchIdle(nextUpdate - now);
				continue;
			}

			double until = nextUpdate;
			bool forFrame = true;
			bool poll = false;
			double spin = 0.0;

			// Back in time for the next timer, where frames come at an idle rate
			double timer = NextTimerTime();
			if (timer >= 0.0 && timer < until)
			{
				until = timer;
				forFrame = false;
			}

			// Within the profile's interval of the last input, only a key, a mouse button or a
			// message that is waited on ends the wait. The rest is collected when it is up.
			bool watchInput = (now >= inputHoldUntil);
			DWORD wakeMask = watchInput ? WAKE_ON_INPUT : WAKE_ON_HELD;
			if (!watchInput && inputHoldUntil < until)
			{
				until = inputHoldUntil;
				forFrame = false;
			}

			if (lookAgain)
			{
				lookAgain = false;

				if (now + LOOK_AGAIN < until)
				{
					until = now + LOOK_AGAIN;
					forFrame = false;
				}
			}

			// Back in time for the next idle event of a listener with more to do
			if (idleEvents && idleArmed && nextIdle > now && nextIdle < until && nextUpdate - nextIdle >= IDLE_MIN_REMAINING)
			{
				until = nextIdle;
				forFrame = false;
			}

			if (watchInput && pollMs > 0.0 && now + pollMs < until)
			{
				until = now + pollMs;
				forFrame = false;
				poll = true;
			}

			double ms = until - now;

			// A frame at a rate that was asked for is kept on time, the background rate of
			// hidden windows as much as the frame rate. An idle frame is one nobody asked for,
			// so the loop sleeps in one towards it, and towards a timer that comes before it:
			// waiting for a timer in two parts, the last of them short, kept it no nearer its
			// time than this did, and woke the loop twice.
			bool resting = (nextUpdate > earliestUpdate);

			if (!poll && !resting && ms > WAIT_STEP)
			{
				// A step towards it, which leaves a last wait that is short
				ms = (ms * WAIT_STEP_PART < WAIT_STEP) ? ms * WAIT_STEP_PART : WAIT_STEP;
				until = now + ms;
				forFrame = false;
			}

			if (allowBusyWait && busyWaitOnly && nextUpdate <= earliestUpdate)
			{
				// Frames this close together are spun for from one to the next
				until = nextUpdate;
				poll = false;
				spin = 1.0;
				ms = 0.0;
			}
			else if (forFrame && allowBusyWait && (!frameTimer || !SleepsOutTheRemainder()))
			{
				// The precision profile, and busy waiting asked for by name, spin up to the
				// frame. So does a loop without a high-resolution timer, as before, since its
				// waits end on a timer tick.
				spin = frameTimer ? SPIN_MARGIN : (double)GetSleepGuardMs() + 1.0;
				ms -= spin;
			}
			else if (!frameTimer)
			{
				// Whole milliseconds, rounded up rather than spun
				ms = std::ceil(ms);
			}

			int ended = (ms > 0.0) ? SleepUntilWork(ms, wakeMask) : SLEEP_TIME_UP;

			// Input, or an event another thread pushed: Update collects what there is
			if (ended == SLEEP_INPUT || (ended == SLEEP_WOKEN && SDL_GetAtomicInt(&s_foreignPush) != 0))
				return WAIT_NONE;

			// Woken for a frame that was asked for, which is due now or waited for from here
			if (ended == SLEEP_WOKEN)
				continue;

			if (spin > 0.0)
			{
				bool input = false;
				double look = 0.0;
				double spun;

				System::GCEnterBlocking();
				while ((spun = GetCurrentTimeMs()) < until)
				{
					if (spun >= look)
					{
						if (HIWORD(GetQueueStatus(wakeMask)) != 0)
						{
							input = true;
							break;
						}

						look = spun + SPIN_LOOK;
					}

					YieldProcessor();
				}
				System::GCExitBlocking();

				if (input)
					return WAIT_NONE;
			}

			if (poll)
			{
				SDL_PumpEvents();
				CheckModalException();
				if (QueuedEvents() > 0)
					return WAIT_PUMPED;
			}
		}

#else

		// SDL's wait, in whole milliseconds, to within the sleep guard of the frame, and then
		// what the platform does best for the remainder

		for (;;)
		{

			double now = GetCurrentTimeMs();
			if (IsFrameDue(now))
				return WAIT_NONE;

			double remaining = nextUpdate - now;

			if (IsTimerDue(now))
			{
				DispatchTimers();
				continue;
			}

			if (IsIdleDue(now))
			{
				DispatchIdle(remaining);
				continue;
			}

			if (allowBusyWait && busyWaitOnly && nextUpdate <= earliestUpdate)
			{
				// Frames this close together are spun for from one to the next
				bool pumped = false;
				int result = 0;

				System::GCEnterBlocking();
				SDL_SetAtomicInt(&s_waitEventBlocking, 1);
				while (result == 0 && (nextUpdate - GetCurrentTimeMs()) > 0.0)
				{
					SDL_PumpEvents();
					pumped = true;
					result = SDL_PeepEvents(event, 1, SDL_GETEVENT, SDL_EVENT_FIRST, SDL_EVENT_LAST);
				}
				SDL_SetAtomicInt(&s_waitEventBlocking, 0);
				System::GCExitBlocking();

				if (result == 1)
					return WAIT_EVENT;
				return pumped ? WAIT_PUMPED : WAIT_NONE;
			}

#ifdef HX_MACOS
			{
				// macOS lets the timers of an application that isn't in front run late, by
				// several times what was asked of them, and SDL's wait ends on one. A strict
				// timer is held to its time, so one ends the wait when a frame at a rate that
				// was asked for is due, or an idle event or a timer before any frame. SDL's
				// own time is a little later, in case it doesn't. An idle frame is waited for
				// as before: late is as good for it.
				//
				// Only while a window can be seen. With every window minimised or hidden the
				// background frame rate is the most frames a second, and macOS is left to save
				// what it can, unless the application asked for its full rate there.
				bool keepTime = !windowsHidden || requestedBackgroundFrameRate <= 0.0;
				double until = nextUpdate;

				if (idleEvents && idleArmed && nextIdle > now && nextIdle < until && nextUpdate - nextIdle >= IDLE_MIN_REMAINING)
					until = nextIdle;

				double timerAt = NextTimerTime();
				if (timerAt >= 0.0 && timerAt < until)
					until = timerAt;

				if (keepTime && (nextUpdate <= earliestUpdate || until < nextUpdate))
				{
					SetStrictTimer(until - now);

					System::GCEnterBlocking();
					SDL_SetAtomicInt(&s_waitEventBlocking, 1);
					int result = SDL_WaitEventTimeout(event, (int)(until - now + 0.999) + STRICT_TIMER_LATE);
					SDL_SetAtomicInt(&s_waitEventBlocking, 0);
					System::GCExitBlocking();

					SetStrictTimer(-1.0);

					if (result == 1)
						return WAIT_EVENT;
					continue;
				}
			}
#endif

			int waitMs = (int)(remaining + 0.999);
			if (waitMs < 1)
				waitMs = 1;

			bool remainder = false;

			// Resting towards an idle frame, the wait runs to it, or to the timer or idle event
			// before it, in one wait that input and Wake end early, as on Windows, where it woke
			// every 8 or 16 ms, 62 to 125 times a second (#2633). SDL's wait polls controllers
			// itself where they need it
			bool resting = nextUpdate > earliestUpdate;

			if (!allowBusyWait)
			{
				if (!resting && waitMs > 16)
					waitMs = 16;
			}
			else
			{
				// Measuring sleeps, so the time left is read again
				if (CalibrateSleepGuardBefore(remaining))
					continue;

				Uint32 guardMs = GetSleepGuardMs();
				if (remaining > (double)guardMs + 1.0)
				{

					waitMs = (int)(remaining - (double)guardMs);
					if (!resting && waitMs > 8)
						waitMs = 8;
				}
				else
				{
					remainder = true;
				}
			}

			// Back in time for the next idle event of a listener with more to do
			if (idleEvents && idleArmed && nextIdle > now && nextUpdate - nextIdle >= IDLE_MIN_REMAINING)
			{
				int idleMs = (int)(nextIdle - now + 0.999);
				if (idleMs < 1)
					idleMs = 1;

				if (idleMs < waitMs)
				{
					waitMs = idleMs;
					remainder = false;
				}
			}

			// And for the next timer, where frames come at an idle rate
			double timer = NextTimerTime();
			if (timer >= 0.0 && timer < nextUpdate)
			{
				int timerMs = (int)(timer - now + 0.999);
				if (timerMs < 1)
					timerMs = 1;

				if (timerMs <= waitMs)
				{
					waitMs = timerMs;
					remainder = false;
				}
			}

#if !defined(HX_MACOS) && !defined(ANDROID)
			if (remainder)
			{
				// SDL's wait would overshoot what is left, so it is slept in fifths of a
				// millisecond between pumps, or spun where the application asked for that
				int result = 0;

				System::GCEnterBlocking();
				SDL_SetAtomicInt(&s_waitEventBlocking, 1);

				for (;;)
				{
					SDL_PumpEvents();
					result = SDL_PeepEvents(event, 1, SDL_GETEVENT, SDL_EVENT_FIRST, SDL_EVENT_LAST);
					if (result != 0 || (nextUpdate - GetCurrentTimeMs()) <= 0.0)
						break;

#if !defined(HX_WINDOWS)
					if (SleepsOutTheRemainder())
					{
						struct timespec slice;
						slice.tv_sec = 0;
						slice.tv_nsec = 200000;
						nanosleep(&slice, NULL);
					}
#endif
				}

				SDL_SetAtomicInt(&s_waitEventBlocking, 0);
				System::GCExitBlocking();
				return (result == 1) ? WAIT_EVENT : WAIT_PUMPED;
			}
#else
			(void)remainder;
#endif

			Uint32 waitStart = SDL_GetTicks();
			System::GCEnterBlocking();
			SDL_SetAtomicInt(&s_waitEventBlocking, 1);
			int result = SDL_WaitEventTimeout(event, waitMs);
			SDL_SetAtomicInt(&s_waitEventBlocking, 0);
			System::GCExitBlocking();
			Uint32 waitElapsed = SDL_GetTicks() - waitStart;

			if (result == 1)
				return WAIT_EVENT;

			if (allowBusyWait)
				UpdateSleepGuard((Uint32)waitMs, waitElapsed);
		}

#endif
	}

	Application *CreateApplication()
	{

		return new SDLApplication();
	}

}

#ifdef ANDROID
int SDL_main(int argc, char *argv[]) { return 0; }
#endif
