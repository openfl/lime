package media;

/**
	What video the unit tests can expect of the system they run on, so a test that can't open its clip knows whether
	that is a failure or a missing decoder. The same as the video smoke test's own check (#2673).
**/
class VideoSupport
{
	/**
		Whether this system decodes H.264 and AAC: Media Foundation and AVFoundation always do, GStreamer does
		with its libav plugin, gstreamer1.0-libav, which CI installs, and a browser does where it says it can
	**/
	public static function decoderExpected():Bool
	{
		#if (windows || mac)
		return true;
		#elseif (linux && sys)
		var directories = [];
		for (variable in ["GST_PLUGIN_SYSTEM_PATH_1_0", "GST_PLUGIN_SYSTEM_PATH", "GST_PLUGIN_PATH_1_0", "GST_PLUGIN_PATH"])
		{
			var value = Sys.getEnv(variable);
			if (value != null && value != "") directories = directories.concat(value.split(":"));
		}
		directories = directories.concat([
			"/usr/lib/x86_64-linux-gnu/gstreamer-1.0", "/usr/lib/aarch64-linux-gnu/gstreamer-1.0", "/usr/lib64/gstreamer-1.0",
			"/usr/lib/gstreamer-1.0"
		]);

		for (directory in directories)
		{
			if (sys.FileSystem.exists(directory + "/libgstlibav.so")) return true;
		}
		return false;
		#elseif (js && html5)
		// open() only sets the element's source, so a browser without H.264 is found here: the Chromium that
		// Playwright runs on Linux is built without it
		var element:js.html.VideoElement = cast js.Browser.document.createElement("video");
		return element.canPlayType('video/mp4; codecs="avc1.42E01E, mp4a.40.2"') != "";
		#else
		return false;
		#end
	}
}
