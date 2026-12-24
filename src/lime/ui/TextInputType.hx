package lime.ui;

/**
	What kind of text a window takes, which the keyboard on the screen is told.

	@see `lime.ui.Window.textInputType`
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract TextInputType(String) from String to String
{
	/** Words, which the keyboard may complete, correct and learn. **/
	var TEXT = "text";

	/** A password: the keyboard offers no words for it, and doesn't learn it. **/
	var PASSWORD = "password";

	/** An e-mail address: the keyboard has `@` and `.` to hand. **/
	var EMAIL = "email";
}
