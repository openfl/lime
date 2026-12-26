import haxe.Json;
import hxp.Path;
import sys.FileSystem;
import sys.io.File;

/**
	A stand-in for the `zest` command of the zest library, which `ZestTargetTest` gives the tools: this
	program booted as `zest`, `zest.exe` on Windows. It writes each command line it is given beside itself, and the files a
	later step of the tools reads, and compiles and runs nothing. The script it writes holds the defines
	it was given, so a project that gives two platforms different defines gets two different scripts.
**/
class ZestCommand
{
	public static inline var LOG = "commands.txt";

	public static function isThisProgram():Bool
	{
		var name = Path.withoutDirectory(Path.standardize(Sys.programPath()));
		return name == "zest" || name == "zest.exe";
	}

	public static function main():Void
	{
		var args = Sys.args();
		var folder = Path.directory(Path.standardize(Sys.programPath()));
		var log = File.append(Path.combine(folder, LOG));
		log.writeString(Json.stringify(args) + "\n");
		log.close();

		var out = args.indexOf("--out") > -1 ? args[args.indexOf("--out") + 1] : null;

		switch (args[0])
		{
			case "build":
				File.saveContent(out, [for (i in 1...args.length) if (args[i - 1] == "-D") args[i]].join("\n"));

			case "pack":
				File.saveContent(out, "");

			case "package":
				FileSystem.createDirectory(out);

			default:
		}
	}
}
