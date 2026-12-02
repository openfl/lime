package lime.media;

/**
	How the application's sound plays beside other applications' audio, and
	whether the Ring/Silent switch silences it. Only iOS has these choices.

	@see lime.media.AudioManager.playbackMode
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract AudioPlaybackMode(String) from String to String
{
	/**
		The system's default: the application's sound stops other applications'
		audio, and the Ring/Silent switch and the screen lock silence it. This
		is the solo ambient category of iOS.
	**/
	var SOLO_AMBIENT = "soloAmbient";

	/**
		The application's sound plays together with other applications' audio,
		such as music the user is listening to, and the Ring/Silent switch and
		the screen lock silence it. This is the ambient category of iOS, which
		suits games whose sound is not essential.
	**/
	var AMBIENT = "ambient";

	/**
		The application's sound stops other applications' audio, and plays even
		with the Ring/Silent switch set to silent, as a media player's does. This
		is the playback category of iOS. Playing in the background also needs
		the `audio` background mode in the application's Info.plist.
	**/
	var MEDIA = "media";
}
