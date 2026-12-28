import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	The source files a native library's build file names, which only a build for the platform that
	compiles them would find missing. Lime's own copies of a library's files are in project/lib/custom,
	as SDL's UIKit files for the iOS scene life cycle are (#1990), and are checked every time. A
	library's own files are checked where its submodule is checked out.

	The headers Lime's build file names are what a rebuild without -clean goes by, so those are checked too.
**/
class NativeFilesTest extends Test
{
	private static inline var TOOLKIT = "${NATIVE_TOOLKIT_PATH}/";

	public function new()
	{
		super();
	}

	public function testEveryFileTheSDLBuildNamesIsThere():Void
	{
		var lib = Path.combine(LimeRepo.path(), "project/lib");
		var xml = Xml.parse(File.getContent(Path.combine(lib, "sdl-files.xml")));
		var missing = [];
		var checked = 0;
		var skipped = 0;

		for (name in fileNames(xml))
		{
			if (!StringTools.startsWith(name, TOOLKIT)) continue;

			var relative = name.substr(TOOLKIT.length);
			if (relative.indexOf("${") > -1) continue;

			if (!StringTools.startsWith(relative, "custom/") && !checkedOut(Path.combine(lib, relative.split("/")[0])))
			{
				skipped++;
				continue;
			}

			checked++;
			if (!FileSystem.exists(Path.combine(lib, relative))) missing.push(relative);
		}

		Assert.isTrue(checked > 0, "no file of sdl-files.xml was checked");
		Assert.equals("", missing.join(", "), "files sdl-files.xml names that aren't there");

		if (skipped > 0)
		{
			trace(skipped + " files of SDL's own were not checked, as its submodule isn't checked out here");
		}
	}

	// hxcpp doesn't read #include, so a header Build.xml doesn't name could change without the files that include it
	// being compiled again. Window.h gained a method, SDLApplication.cpp kept calling by the old order, and setting
	// Application.vsyncMode set a window title from a number, which crashed
	public function testTheLimeBuildDependsOnEveryHeader():Void
	{
		var project = Path.combine(LimeRepo.path(), "project");
		var build = Xml.parse(File.getContent(Path.combine(project, "Build.xml"))).firstElement();
		var headers = findHeaders(project, "include").concat(findHeaders(project, "src"));
		var listed = [];
		var used = false;

		for (files in build.elementsNamed("files"))
		{
			switch (files.get("id"))
			{
				// Without a condition, as a header left out on one platform is as stale there
				case "lime-depends":
					listed = [for (depend in files.elementsNamed("depend")) if (!depend.exists("if") && !depend.exists("unless")) depend.get("name")];

				// hxcpp reads the groups in order, and only knows those before this one
				case "lime":
					for (depend in files.elementsNamed("depend")) if (depend.get("files") == "lime-depends" && listed.length > 0) used = true;

				default:
			}
		}

		var unlisted = [for (header in headers) if (listed.indexOf(header) == -1) header];
		var gone = [for (header in listed) if (headers.indexOf(header) == -1) header];

		Assert.isTrue(headers.length > 0, "no header was found in project/include and project/src");
		Assert.isTrue(used, "the lime files in Build.xml don't depend on lime-depends, or come before it");
		Assert.equals("", unlisted.join(", "), "headers to add to lime-depends in project/Build.xml");
		Assert.equals("", gone.join(", "), "headers lime-depends in project/Build.xml names that aren't there");
	}

	/** Every header in a folder and those in it, as Build.xml names them, from the project folder **/
	private static function findHeaders(project:String, folder:String):Array<String>
	{
		var headers = [];

		for (name in FileSystem.readDirectory(Path.combine(project, folder)))
		{
			var path = folder + "/" + name;

			if (FileSystem.isDirectory(Path.combine(project, path)))
			{
				headers = headers.concat(findHeaders(project, path));
			}
			else if (~/\.(h|hh|hpp|hxx|inc|inl)$/.match(name))
			{
				headers.push(path);
			}
		}

		return headers;
	}

	/** The name of every <file> in a build file, in sections and targets too **/
	private static function fileNames(xml:Xml):Array<String>
	{
		var names = [];

		for (element in xml.elements())
		{
			if (element.nodeName == "file" && element.exists("name")) names.push(element.get("name"));
			names = names.concat(fileNames(element));
		}

		return names;
	}

	private static function checkedOut(directory:String):Bool
	{
		return FileSystem.exists(directory) && FileSystem.isDirectory(directory) && FileSystem.readDirectory(directory).length > 0;
	}
}
