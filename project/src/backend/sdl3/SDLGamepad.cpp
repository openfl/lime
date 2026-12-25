#include "SDLGamepad.h"


namespace lime {


	std::map<int, SDL_Gamepad*> gamepads;
	std::map<int, int> gamepadIDs;


	bool SDLGamepad::Connect (int deviceID) {

		if (!SDL_IsGamepad (deviceID))
			return false;

		SDL_Gamepad *gamepad = SDL_OpenGamepad (deviceID);
		if (gamepad == nullptr)
			return false;

		SDL_Joystick *joystick = SDL_GetGamepadJoystick (gamepad);
		if (joystick == nullptr) {

			SDL_CloseGamepad (gamepad);
			return false;

		}

		int id = SDL_GetJoystickID (joystick);

		gamepads[id] = gamepad;
		gamepadIDs[deviceID] = id;

		return true;

	}


	bool SDLGamepad::Disconnect (int id) {

		auto it = gamepads.find (id);
		if (it == gamepads.end ())
			return false;

		SDL_CloseGamepad (it->second);
		gamepads.erase (id);

		for (auto iter = gamepadIDs.begin (); iter != gamepadIDs.end ();) {

			if (iter->second == id) {

				iter = gamepadIDs.erase (iter);

			} else {

				++iter;

			}

		}

		return true;

	}


	int SDLGamepad::GetInstanceID (int deviceID) {

		auto it = gamepadIDs.find (deviceID);
		return it == gamepadIDs.end () ? -1 : it->second;

	}


	int SDLGamepad::GetButton (int id, int button) {

		// SDL 3 names the four by where they are, and Nintendo's A is on the right, where others have B. As SDL 2 had
		// it, Lime goes by the letter
		auto it = gamepads.find (id);
		if (it == gamepads.end () || button < SDL_GAMEPAD_BUTTON_SOUTH || button > SDL_GAMEPAD_BUTTON_NORTH) return button;

		switch (SDL_GetGamepadButtonLabel (it->second, (SDL_GamepadButton)button)) {

			case SDL_GAMEPAD_BUTTON_LABEL_A: return 0;
			case SDL_GAMEPAD_BUTTON_LABEL_B: return 1;
			case SDL_GAMEPAD_BUTTON_LABEL_X: return 2;
			case SDL_GAMEPAD_BUTTON_LABEL_Y: return 3;
			default: return button;

		}

	}


	void Gamepad::AddMapping (const char* content) {

		SDL_AddGamepadMapping (content);

	}


	const char* Gamepad::GetDeviceGUID (int id) {

		auto it = gamepads.find (id);
		if (it == gamepads.end ())
			return nullptr;

		SDL_Joystick* joystick = SDL_GetGamepadJoystick (it->second);
		if (joystick == nullptr)
			return nullptr;

		char* guid = new char[64];
		SDL_GUIDToString (SDL_GetJoystickGUID (joystick), guid, 64);
		return guid;

	}


	const char* Gamepad::GetDeviceName (int id) {

		auto it = gamepads.find (id);
		if (it == gamepads.end ())
			return nullptr;

		return SDL_GetGamepadName (it->second);

	}


	static SDL_Gamepad* GetController (int id) {

		auto it = gamepads.find (id);
		return it != gamepads.end () ? it->second : nullptr;

	}


	static Uint16 ToRumble (double value) {

		if (value < 0.0) value = 0.0;
		if (value > 1.0) value = 1.0;
		return (Uint16)(value * 0xFFFF);

	}


	int Gamepad::GetType (int id) {

		// Lime's GamepadType, whose numbers are SDL 2's. SDL 3 numbers them again, and has none for the last four
		enum { TYPE_UNKNOWN, TYPE_XBOX_360, TYPE_XBOX_ONE, TYPE_PS3, TYPE_PS4, TYPE_SWITCH_PRO, TYPE_VIRTUAL, TYPE_PS5,
			TYPE_LUNA, TYPE_STADIA, TYPE_SHIELD, TYPE_JOYCON_LEFT, TYPE_JOYCON_RIGHT, TYPE_JOYCON_PAIR };

		SDL_Gamepad* controller = GetController (id);
		if (!controller) return TYPE_UNKNOWN;
		if (SDL_IsJoystickVirtual ((SDL_JoystickID)id)) return TYPE_VIRTUAL;

		switch (SDL_GetGamepadType (controller)) {

			case SDL_GAMEPAD_TYPE_XBOX360: return TYPE_XBOX_360;
			case SDL_GAMEPAD_TYPE_XBOXONE: return TYPE_XBOX_ONE;
			case SDL_GAMEPAD_TYPE_PS3: return TYPE_PS3;
			case SDL_GAMEPAD_TYPE_PS4: return TYPE_PS4;
			case SDL_GAMEPAD_TYPE_PS5: return TYPE_PS5;
			case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO: return TYPE_SWITCH_PRO;
			case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_LEFT: return TYPE_JOYCON_LEFT;
			case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_RIGHT: return TYPE_JOYCON_RIGHT;
			case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_PAIR: return TYPE_JOYCON_PAIR;
			default: break;

		}

		// By their USB IDs, as SDL 2 told them apart
		switch (((Uint32)SDL_GetGamepadVendor (controller) << 16) | SDL_GetGamepadProduct (controller)) {

			case 0x01710419: case 0x19490419: return TYPE_LUNA;
			case 0x18D19400: return TYPE_STADIA;
			case 0x09557210: case 0x09557214: return TYPE_SHIELD;
			default: return TYPE_UNKNOWN;

		}

	}


	bool Gamepad::HasLED (int id) {

		SDL_Gamepad* controller = GetController (id);
		return controller && SDL_GetBooleanProperty (SDL_GetGamepadProperties (controller), SDL_PROP_GAMEPAD_CAP_RGB_LED_BOOLEAN, false);

	}


	bool Gamepad::HasRumbleTriggers (int id) {

		SDL_Gamepad* controller = GetController (id);
		return controller && SDL_GetBooleanProperty (SDL_GetGamepadProperties (controller), SDL_PROP_GAMEPAD_CAP_TRIGGER_RUMBLE_BOOLEAN, false);

	}


	bool Gamepad::HasSensor (int id, int sensor) {

		SDL_Gamepad* controller = GetController (id);
		return controller && SDL_GamepadHasSensor (controller, (SDL_SensorType)sensor);

	}


	bool Gamepad::RumbleTriggers (int id, double leftRumble, double rightRumble, int duration) {

		SDL_Gamepad* controller = GetController (id);
		return controller && SDL_RumbleGamepadTriggers (controller, ToRumble (leftRumble), ToRumble (rightRumble), duration);

	}


	bool Gamepad::SetLED (int id, int red, int green, int blue) {

		SDL_Gamepad* controller = GetController (id);
		return controller && SDL_SetGamepadLED (controller, red, green, blue);

	}


	bool Gamepad::SetSensorEnabled (int id, int sensor, bool enabled) {

		SDL_Gamepad* controller = GetController (id);
		return controller && SDL_SetGamepadSensorEnabled (controller, (SDL_SensorType)sensor, enabled);

	}


	struct VirtualGamepadOutput {

		int led;
		int lowRumble;
		int highRumble;
		int leftRumble;
		int rightRumble;

	};


	static std::map<int, VirtualGamepadOutput*> virtualGamepads;


	static bool SDLCALL VirtualRumble (void* userdata, Uint16 lowRumble, Uint16 highRumble) {

		VirtualGamepadOutput* output = (VirtualGamepadOutput*)userdata;
		output->lowRumble = lowRumble;
		output->highRumble = highRumble;
		return true;

	}


	static bool SDLCALL VirtualRumbleTriggers (void* userdata, Uint16 leftRumble, Uint16 rightRumble) {

		VirtualGamepadOutput* output = (VirtualGamepadOutput*)userdata;
		output->leftRumble = leftRumble;
		output->rightRumble = rightRumble;
		return true;

	}


	static bool SDLCALL VirtualSetLED (void* userdata, Uint8 red, Uint8 green, Uint8 blue) {

		VirtualGamepadOutput* output = (VirtualGamepadOutput*)userdata;
		output->led = (red << 16) | (green << 8) | blue;
		return true;

	}


	int Gamepad::AttachVirtual () {

		VirtualGamepadOutput* output = new VirtualGamepadOutput ();
		output->led = -1;
		output->lowRumble = output->highRumble = output->leftRumble = output->rightRumble = -1;

		SDL_VirtualJoystickDesc desc;
		SDL_INIT_INTERFACE (&desc);
		desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
		desc.naxes = SDL_GAMEPAD_AXIS_COUNT;
		desc.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
		desc.name = "Lime Virtual Gamepad";
		desc.userdata = output;
		desc.Rumble = VirtualRumble;
		desc.RumbleTriggers = VirtualRumbleTriggers;
		desc.SetLED = VirtualSetLED;

		SDL_JoystickID deviceID = SDL_AttachVirtualJoystick (&desc);

		if (deviceID == 0 || !SDLGamepad::Connect (deviceID)) {

			if (deviceID != 0) SDL_DetachVirtualJoystick (deviceID);
			delete output;
			return -1;

		}

		int id = SDLGamepad::GetInstanceID (deviceID);
		virtualGamepads[id] = output;
		return id;

	}


	void Gamepad::DetachVirtual (int id) {

		SDLGamepad::Disconnect (id);

		if (SDL_IsJoystickVirtual ((SDL_JoystickID)id)) SDL_DetachVirtualJoystick ((SDL_JoystickID)id);

		auto it = virtualGamepads.find (id);

		if (it != virtualGamepads.end ()) {

			delete it->second;
			virtualGamepads.erase (it);

		}

	}


	bool Gamepad::GetVirtualOutput (int id, int* led, int* lowRumble, int* highRumble, int* leftRumble, int* rightRumble) {

		auto it = virtualGamepads.find (id);
		if (it == virtualGamepads.end ()) return false;

		*led = it->second->led;
		*lowRumble = it->second->lowRumble;
		*highRumble = it->second->highRumble;
		*leftRumble = it->second->leftRumble;
		*rightRumble = it->second->rightRumble;
		return true;

	}


	void Gamepad::Rumble (int id, double lowFrequencyRumble, double highFrequencyRumble, int duration) {

		auto it = gamepads.find (id);
		if (it == gamepads.end ())
			return;

		if (highFrequencyRumble < 0.0f)
			highFrequencyRumble = 0.0f;
		else if (highFrequencyRumble > 1.0f)
			highFrequencyRumble = 1.0f;

		if (lowFrequencyRumble < 0.0f)
			lowFrequencyRumble = 0.0f;
		else if (lowFrequencyRumble > 1.0f)
			lowFrequencyRumble = 1.0f;

		SDL_RumbleGamepad (it->second, lowFrequencyRumble * 0xFFFF, highFrequencyRumble * 0xFFFF, duration);

	}


}
