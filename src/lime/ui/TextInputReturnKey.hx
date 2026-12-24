package lime.ui;

/**
	What the return key says on the keyboard on the screen. Whatever it says, it is heard as `KeyCode.RETURN`.

	@see `lime.ui.Window.textInputReturnKey`
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract TextInputReturnKey(String) from String to String
{
	/** What the keyboard has it say: usually return. **/
	var DEFAULT = "default";

	/** Done, as in the last field of a form. **/
	var DONE = "done";

	/** Go, as in a field that takes an address to go to. **/
	var GO = "go";

	/** Next, as in a field that another comes after. **/
	var NEXT = "next";

	/** Search, as in a field that takes what to look for. **/
	var SEARCH = "search";

	/** Send, as in a field that takes a message. **/
	var SEND = "send";
}
