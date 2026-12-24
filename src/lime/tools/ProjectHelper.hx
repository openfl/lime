package lime.tools;

import hxp.*;
import sys.io.File;
import sys.FileSystem;
#if neko
import neko.Lib;
#elseif cpp
import cpp.Lib;
#end

class ProjectHelper
{
	// private static var doubleVarMatch = new EReg ("\\$\\${(.*?)}", "");
	private static var varMatch = new EReg("{{(.*?)}}", "");

	/**
		If set, `recursiveSmartCopyTemplate()` adds each file it writes, so a `PlatformTarget` knows
		which files its update wrote.
	**/
	@:noCompletion public static var copiedTemplates:Array<String> = null;

	public static function copyLibrary(project:HXProject, ndll:NDLL, directoryName:String, namePrefix:String, nameSuffix:String, targetDirectory:String,
			allowDebug:Bool = false, targetSuffix:String = null)
	{
		var path = NDLL.getLibraryPath(ndll, directoryName, namePrefix, nameSuffix, allowDebug);

		if (FileSystem.exists(path))
		{
			NativeSourcesHelper.checkLibrary(path);

			var targetPath = Path.combine(targetDirectory, namePrefix + ndll.name);

			if (targetSuffix != null)
			{
				targetPath += targetSuffix;
			}
			else
			{
				targetPath += nameSuffix;
			}

			if (project.config.getBool("tools.copy-ndlls"))
			{
				Log.info("", " - \x1b[1mCopying library file:\x1b[0m " + path + " \x1b[3;37m->\x1b[0m " + targetPath);

				System.mkdir(targetDirectory);

				try
				{
					File.copy(path, targetPath);
				}
				catch (e:Dynamic)
				{
					Log.error("Cannot copy to \"" + targetPath + "\", is the file in use?");
				}
			}
			else
			{
				Log.info("", " - \x1b[1mSkipping library file:\x1b[0m " + path + " \x1b[3;37m->\x1b[0m " + targetPath);
			}
		}
		else
		{
			Log.error("Source path \"" + path + "\" does not exist");
		}
	}

	/**
		The running command without `-watch`, as the program and then each of its
		arguments, for `-watch` to run again. Unlike `getCurrentCommand`, an
		argument with spaces in it, such as the project's path, stays one argument.
	**/
	public static function getCurrentCommandArgs(args:Array<String> = null):Array<String>
	{
		args = (args != null ? args : Sys.args()).copy();
		args.remove("-watch");

		if (Haxelib.pathOverrides.exists("lime-tools"))
		{
			var tools = Haxelib.pathOverrides.get("lime-tools");

			return ["neko", tools + "/tools.n"].concat(args);
		}
		else
		{
			args.pop();

			return ["lime"].concat(args);
		}
	}

	public static function getCurrentCommand():String
	{
		var args = Sys.args();
		args.remove("-watch");

		if (Haxelib.pathOverrides.exists("lime-tools"))
		{
			var tools = Haxelib.pathOverrides.get("lime-tools");

			return "neko " + tools + "/tools.n " + args.join(" ");
		}
		else
		{
			args.pop();

			return "lime " + args.join(" ");
		}
	}

	public static function recursiveSmartCopyTemplate(project:HXProject, source:String, destination:String, context:Dynamic = null, process:Bool = true,
			warnIfNotFound:Bool = true)
	{
		var destinations:Array<String> = [];
		var paths = System.findTemplateRecursive(project.templatePaths, source, warnIfNotFound, destinations);

		if (paths != null)
		{
			System.mkdir(destination);
			var itemDestination:String;

			for (i in 0...paths.length)
			{
				itemDestination = Path.combine(destination, ProjectHelper.substitutePath(project, destinations[i]));
				System.copyFile(paths[i], itemDestination, context, process);
				if (copiedTemplates != null) copiedTemplates.push(itemDestination);
			}
		}
	}

	public static function replaceVariable(project:HXProject, string:String):String
	{
		if (string.substr(0, 8) == "haxelib:")
		{
			var path = Haxelib.getPath(new Haxelib(string.substr(8)), true);
			return Path.standardize(path);
		}
		else if (project.defines.exists(string))
		{
			return project.defines.get(string);
		}
		else if (project.environment != null && project.environment.exists(string))
		{
			return project.environment.get(string);
		}
		// TODO: Should we start phasing this out?
		else if (string == "projectDirectory")
		{
			Log.info("", "Consider using ${project.workingDirectory} instead of ${projectDirectory}.");
			return project.workingDirectory;
		}
		else
		{
			var substring = StringTools.replace(string, " ", "");
			var index:Int;
			var value:String;

			if (substring.indexOf("==") > -1)
			{
				index = substring.indexOf("==");
				value = ProjectHelper.replaceVariable(project, substring.substr(0, index));

				return Std.string(value == substring.substr(index + 2));
			}
			else if (substring.indexOf("!=") > -1)
			{
				index = substring.indexOf("!=");
				value = ProjectHelper.replaceVariable(project, substring.substr(0, index));

				return Std.string(value != substring.substr(index + 2));
			}
			else if (substring.indexOf("<=") > -1)
			{
				index = substring.indexOf("<=");
				value = ProjectHelper.replaceVariable(project, substring.substr(0, index));

				return Std.string(compareValues(value, substring.substr(index + 2)) <= 0);
			}
			else if (substring.indexOf("<") > -1)
			{
				index = substring.indexOf("<");
				value = ProjectHelper.replaceVariable(project, substring.substr(0, index));

				return Std.string(compareValues(value, substring.substr(index + 1)) < 0);
			}
			else if (substring.indexOf(">=") > -1)
			{
				index = substring.indexOf(">=");
				value = ProjectHelper.replaceVariable(project, substring.substr(0, index));

				return Std.string(compareValues(value, substring.substr(index + 2)) >= 0);
			}
			else if (substring.indexOf(">") > -1)
			{
				index = substring.indexOf(">");
				value = ProjectHelper.replaceVariable(project, substring.substr(0, index));

				return Std.string(compareValues(value, substring.substr(index + 1)) > 0);
			}
			else if (substring.indexOf(".") > -1)
			{
				var fields = substring.split(".");
				if (fields[0] == "project") fields.shift();

				var object:Dynamic = project;
				while (object != null && fields.length > 0)
				{
					object = Reflect.getProperty(object, fields.shift());
				}

				if (object != null && object != project)
				{
					return Std.string(object);
				}
			}
		}

		return string;
	}

	/**
		Keeps each window's scale as it was created, with `lime_disable_window_scale_change`,
		for a project that uses OpenFL 9.5.2 or earlier. Those versions read the scale once,
		so a window that followed a change of the display's scale would be drawn at the old
		one. A project can define `lime_window_scale_change` to follow it anyway.
	**/
	public static function keepWindowScaleForOlderOpenFL(project:HXProject):Void
	{
		for (define in project.haxedefs.keys())
		{
			// Haxe reads dashes in a define's name as underscores, so lime-window-scale-change is the same define
			var name = StringTools.replace(define, "-", "_");

			if (name == "lime_disable_window_scale_change" || name == "lime_window_scale_change")
			{
				return;
			}
		}

		for (haxelib in project.haxelibs)
		{
			if (haxelib.name == "openfl")
			{
				var version:Version = Haxelib.getVersion(haxelib);

				if (version != null && version < ("9.5.3" : Version))
				{
					project.haxedefs.set("lime_disable_window_scale_change", "1");
				}

				return;
			}
		}
	}

	/**
		Compares two values of a condition: numbers as numbers, dotted versions such as
		10.0.0 part by part, and anything else as text. A number with at most one dot,
		such as `haxe_ver`'s 4.307, is a decimal number, so 4.005 comes before 4.1.
		A version may have a pre-release and build metadata, as in semver: 10.0.0-alpha.1
		comes after 9.5.0 and before 10.0.0, and what follows a + doesn't order versions.
	**/
	public static function compareValues(a:String, b:String):Int
	{
		var version = ~/^([0-9]+(\.[0-9]+)*)(-([0-9A-Za-z.-]+))?(\+[0-9A-Za-z.-]*)?$/;

		if (!version.match(a))
		{
			return compareText(a, b);
		}

		var aCore = version.matched(1);
		var aPre = version.matched(4);

		if (!version.match(b))
		{
			return compareText(a, b);
		}

		var bCore = version.matched(1);
		var bPre = version.matched(4);

		var aParts = aCore.split(".");
		var bParts = bCore.split(".");

		if (aParts.length <= 2 && bParts.length <= 2 && aPre == null && bPre == null)
		{
			var aValue = Std.parseFloat(aCore);
			var bValue = Std.parseFloat(bCore);
			return (aValue < bValue) ? -1 : (aValue > bValue ? 1 : 0);
		}

		for (i in 0...Std.int(Math.max(aParts.length, bParts.length)))
		{
			var aPart = (i < aParts.length) ? Std.parseFloat(aParts[i]) : 0;
			var bPart = (i < bParts.length) ? Std.parseFloat(bParts[i]) : 0;
			if (aPart != bPart) return (aPart < bPart) ? -1 : 1;
		}

		// A pre-release comes before its release
		if (aPre == null || bPre == null)
		{
			return (aPre == bPre) ? 0 : (aPre == null ? 1 : -1);
		}

		var aIDs = aPre.split(".");
		var bIDs = bPre.split(".");
		var numeric = ~/^[0-9]+$/;

		for (i in 0...Std.int(Math.min(aIDs.length, bIDs.length)))
		{
			var aNumeric = numeric.match(aIDs[i]);
			var bNumeric = numeric.match(bIDs[i]);

			if (aNumeric && bNumeric)
			{
				var aValue = Std.parseFloat(aIDs[i]);
				var bValue = Std.parseFloat(bIDs[i]);
				if (aValue != bValue) return (aValue < bValue) ? -1 : 1;
			}
			else if (aNumeric != bNumeric)
			{
				// A numeric identifier comes before a named one
				return aNumeric ? -1 : 1;
			}
			else if (aIDs[i] != bIDs[i])
			{
				return compareText(aIDs[i], bIDs[i]);
			}
		}

		return (aIDs.length == bIDs.length) ? 0 : (aIDs.length < bIDs.length ? -1 : 1);
	}

	private static inline function compareText(a:String, b:String):Int
	{
		return (a < b) ? -1 : (a > b ? 1 : 0);
	}

	public static function substitutePath(project:HXProject, path:String):String
	{
		var newString = path;

		// while (doubleVarMatch.match (newString)) {

		// 	newString = doubleVarMatch.matchedLeft () + "${" + ProjectHelper.replaceVariable (this, doubleVarMatch.matched (1)) + "}" + doubleVarMatch.matchedRight ();

		// }

		while (varMatch.match(newString))
		{
			newString = varMatch.matchedLeft() + ProjectHelper.replaceVariable(project, varMatch.matched(1)) + varMatch.matchedRight();
		}

		return newString;
	}
}
