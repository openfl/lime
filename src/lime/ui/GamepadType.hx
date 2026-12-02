package lime.ui;

/**
	The kind of controller a `Gamepad` is, as for showing the right button
	prompts.
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract GamepadType(Int) from Int to Int
{
	/**
		A controller of a kind SDL doesn't know, and every gamepad on HTML5.
	**/
	var UNKNOWN = 0;
	/**
		An Xbox 360 controller.
	**/
	var XBOX_360 = 1;
	/**
		An Xbox One or Xbox Series controller.
	**/
	var XBOX_ONE = 2;
	/**
		A PlayStation 3 controller.
	**/
	var PS3 = 3;
	/**
		A PlayStation 4 controller.
	**/
	var PS4 = 4;
	/**
		A Nintendo Switch Pro Controller.
	**/
	var NINTENDO_SWITCH_PRO = 5;
	/**
		A virtual controller, made in software rather than by a device.
	**/
	var VIRTUAL = 6;
	/**
		A PlayStation 5 controller.
	**/
	var PS5 = 7;
	/**
		An Amazon Luna controller.
	**/
	var AMAZON_LUNA = 8;
	/**
		A Google Stadia controller.
	**/
	var GOOGLE_STADIA = 9;
	/**
		An NVIDIA SHIELD controller.
	**/
	var NVIDIA_SHIELD = 10;
	/**
		A left Nintendo Switch Joy-Con on its own.
	**/
	var NINTENDO_SWITCH_JOYCON_LEFT = 11;
	/**
		A right Nintendo Switch Joy-Con on its own.
	**/
	var NINTENDO_SWITCH_JOYCON_RIGHT = 12;
	/**
		A left and a right Nintendo Switch Joy-Con used together as one
		controller.
	**/
	var NINTENDO_SWITCH_JOYCON_PAIR = 13;
}
