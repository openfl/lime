import haxe.Json;
import hxp.Haxelib;
import hxp.Path;
import hxp.System;
import sys.FileSystem;
import sys.io.File;

/**
	What a program that the tools run was given. This test program is started in that program's place,
	as `LaunchArgumentsTest` starts it as the tools, and writes down its arguments, its folder and the
	environment it finds, so a test needs neither the program nor what the program needs.
**/
class StandIn
{
	/**
		The variable that starts this program as a stand-in, naming the file it writes to.
	**/
	public static inline var LOG = "LIME_TOOLS_TESTS_STAND_IN_LOG";

	private var fixture:Fixture;
	private var log:String;
	private var previousLog:String;
	private var previousPath:String;

	/**
		Starts stand-ins from now on, until `dispose()`.
	**/
	public function new(fixture:Fixture)
	{
		this.fixture = fixture;
		log = Path.combine(fixture.directory, "stand-in.log");
		previousLog = Sys.getEnv(LOG);
		previousPath = Sys.getEnv("PATH");
		Sys.putEnv(LOG, log);
	}

	/**
		Has the tools run a stand-in for `haxelib`.
	**/
	public function installHaxelib():Void
	{
		var folder = Path.combine(fixture.directory, "stand-in-haxelib");
		FileSystem.createDirectory(folder);
		File.copy(program(), Path.combine(folder, "run.n"));
		Haxelib.pathOverrides.set("haxelib", folder);
	}

	/**
		Puts a stand-in for `command` first on the `PATH`.
	**/
	public function installCommand(command:String):Void
	{
		var folder = Path.combine(fixture.directory, "stand-in-bin");

		if (System.hostPlatform == WINDOWS)
		{
			fixture.write("stand-in-bin/" + command + ".cmd", '@neko "' + StringTools.replace(program(), "/", "\\") + '" %*\r\n');
			Sys.putEnv("PATH", StringTools.replace(folder, "/", "\\") + ";" + previousPath);
		}
		else
		{
			Sys.command("chmod", ["+x", fixture.write("stand-in-bin/" + command, "#!/bin/sh\nexec neko '" + program() + "' \"$@\"\n")]);
			Sys.putEnv("PATH", folder + ":" + previousPath);
		}
	}

	/**
		Each run of a stand-in so far, in order.
	**/
	public function runs():Array<StandInRun>
	{
		if (!FileSystem.exists(log)) return [];
		return [for (line in File.getContent(log).split("\n")) if (line != "") Json.parse(line)];
	}

	public function dispose():Void
	{
		Environment.restore(LOG, previousLog);
		Sys.putEnv("PATH", previousPath);
	}

	public static function isAsked():Bool
	{
		var log = Sys.getEnv(LOG);
		return log != null && log != "";
	}

	/**
		What this program does as a stand-in. As a minifier it also writes its output, and a source map
		where the real one would.
	**/
	public static function run():Void
	{
		var args = Sys.args();
		var environment:Dynamic = {};
		var variables = Sys.environment();

		for (name in variables.keys())
		{
			if (StringTools.startsWith(name, "HXCPP_")) Reflect.setField(environment, name, variables.get(name));
		}

		var file = File.append(Sys.getEnv(LOG), true);
		file.writeString(Json.stringify({args: args, directory: Path.standardize(Sys.getCwd()), environment: environment}) + "\n");
		file.close();

		// The Closure Compiler writes its map where it is told to, and leaves the script without a link to it
		var output = StandInRun.valueAfter(args, "--js_output_file");
		var map = StandInRun.valueAfter(args, "--create_source_map");

		if (output == null)
		{
			// As terser's documentation has it, the map is written beside its output, as output.js.map, and
			// the script links to it only with the "url" option
			output = StandInRun.valueAfter(args, "-o");
			if (output != null && args.indexOf("--source-map") > -1) map = output + ".map";
		}

		if (output != null) File.saveContent(output, "minified();");
		if (map != null) File.saveContent(map, "the map of the minified script");
	}

	private static function program():String
	{
		return Path.combine(LimeRepo.path(), "tests/tools/bin/tools-tests.n");
	}
}

/**
	A run of a stand-in, as it is written down.
**/
@:forward
abstract StandInRun({args:Array<String>, directory:String, environment:Dynamic})
{
	/**
		The argument after `name`, or null without one.
	**/
	public static function valueAfter(args:Array<String>, name:String):String
	{
		var index = args.indexOf(name);
		return (index > -1 && index + 1 < args.length ? args[index + 1] : null);
	}

	public function has(argument:String):Bool
	{
		return this.args.indexOf(argument) > -1;
	}

	/**
		A variable it found in its environment, or null where it isn't set.
	**/
	public function variable(name:String):String
	{
		return Reflect.field(this.environment, name);
	}
}
