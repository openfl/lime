package utils;

/**
	The targets that Lime 9 removed, so that a command or a project that still asks for one is told so, rather than
	that the target is unknown, or given a C++ build in its place.
**/
class RemovedTargets
{
	private static var targets:Map<String, String> = [
		"blackberry" => "BlackBerry",
		"cs" => "C#",
		"firefox" => "Firefox OS",
		"firefoxos" => "Firefox OS",
		"java" => "Java",
		"nodejs" => "Node.js",
		"tizen" => "Tizen",
		"uwp" => "WinJS (UWP)",
		"webos" => "webOS",
		"winjs" => "WinJS (UWP)"
	];

	/** What takes the place of each, where something does **/
	private static var replacements:Map<String, String> = [
		"cs" => "Build for C++ or HashLink instead.",
		"firefox" => "Build for HTML5 instead.",
		"firefoxos" => "Build for HTML5 instead.",
		"java" => "Build for C++ or HashLink instead.",
		"nodejs" => "Build for HTML5 with -electron, or for C++ or HashLink, instead.",
		"tizen" => "Build for HTML5 instead.",
		"uwp" => "Build for Windows, or for HTML5, instead.",
		"webos" => "Build for HTML5 instead.",
		"winjs" => "Build for Windows, or for HTML5, instead."
	];

	/**
		The message for a build of `target` with `flags`, or `null` where Lime 9 still has what it asks for.
	**/
	public static function getMessage(target:String, flags:Map<String, String>):String
	{
		if (targets.exists(target)) return format(target);

		// These were flags of the desktop targets, as in "lime build windows -java"
		if (target == "windows" || target == "mac" || target == "linux")
		{
			for (flag in ["java", "nodejs", "cs", "uwp", "winjs"])
			{
				if (flags.exists(flag)) return format(flag);
			}
		}

		return null;
	}

	private static function format(name:String):String
	{
		var message = "Lime 9 removed the " + targets.get(name) + " target.";
		return replacements.exists(name) ? message + " " + replacements.get(name) : message;
	}
}
