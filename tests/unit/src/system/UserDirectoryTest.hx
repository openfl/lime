package system;

#if (lime_cffi && !macro && linux && !android)
import haxe.io.Path;
import lime.system.CFFI;
import sys.FileSystem;
import sys.io.File;
#end
import utest.Assert;
import utest.Test;

/**
	The Linux desktop and documents folders, which the desktop names in the user's language in
	$XDG_CONFIG_HOME/user-dirs.dirs, or ~/.config/user-dirs.dirs, as `XDG_DESKTOP_DIR="$HOME/Bureau"`
	(#1481). A folder is "$HOME/..." or an absolute path, in quotes, a line starting with # is a
	comment, and the last line for a folder wins. Without one, they are $HOME/Desktop and
	$HOME/Documents.

	`System.desktopDirectory` and `System.documentsDirectory` read each folder once and keep it, so
	these tests ask the native getter they read it from, with XDG_CONFIG_HOME set to a folder of
	their own.
**/
class UserDirectoryTest extends Test
{
	#if (lime_cffi && !macro && linux && !android)
	// SystemDirectory's DESKTOP and DOCUMENTS, as System passes them
	private static inline var DESKTOP = 2;
	private static inline var DOCUMENTS = 3;

	// Set in a copy of the application started to read a folder that may end it
	private static inline var CHILD = "LIME_TEST_USER_DIRS";

	private var configHome:String;
	private var home:String;
	private var previousConfigHome:Null<String>;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && linux && !android)
	public function setup():Void
	{
		home = Sys.getEnv("HOME");
		previousConfigHome = Sys.getEnv("XDG_CONFIG_HOME");

		var temp = Sys.getEnv("TMPDIR");
		if (temp == null || temp == "") temp = "/tmp";

		configHome = Path.join([temp, "lime-test-user-dirs-" + Std.random(0x3FFFFFFF)]);
		FileSystem.createDirectory(configHome);
		Sys.putEnv("XDG_CONFIG_HOME", configHome);
	}

	public function teardown():Void
	{
		// Neko can't unset a variable, and an empty XDG_CONFIG_HOME is taken as unset
		Sys.putEnv("XDG_CONFIG_HOME", previousConfigHome != null ? previousConfigHome : "");

		// A copy of the application that ran with this XDG_CONFIG_HOME may have left its libraries' own settings
		// there, as PulseAudio's client does with its cookie
		deleteFolder(configHome);
	}

	private static function deleteFolder(path:String):Void
	{
		if (!FileSystem.exists(path)) return;

		for (name in FileSystem.readDirectory(path))
		{
			var child = Path.join([path, name]);
			if (FileSystem.isDirectory(child)) deleteFolder(child);
			else FileSystem.deleteFile(child);
		}

		FileSystem.deleteDirectory(path);
	}

	public function testADesktopUnderHomeIsTheDesktop():Void
	{
		write('XDG_DESKTOP_DIR="$$HOME/Bureau"');

		Assert.equals(home + "/Bureau", directory(DESKTOP));
		Assert.equals(home + "/Documents", directory(DOCUMENTS), "the documents folder, which the file doesn't name");
	}

	public function testAnAbsoluteDocumentsFolderIsTheDocumentsFolder():Void
	{
		var documents = Path.join([configHome, "Mes documents"]);
		write('XDG_DOCUMENTS_DIR="' + documents + '"');

		Assert.equals(documents, directory(DOCUMENTS));
	}

	public function testACommentedOutLineIsNotRead():Void
	{
		write('# XDG_DESKTOP_DIR="$$HOME/Bureau"');

		Assert.equals(home + "/Desktop", directory(DESKTOP));
	}

	public function testARelativeFolderIsNotRead():Void
	{
		write('XDG_DOCUMENTS_DIR="Mes documents"');

		Assert.equals(home + "/Documents", directory(DOCUMENTS));
	}

	public function testAFolderWithoutItsClosingQuoteIsNotRead():Void
	{
		write('XDG_DESKTOP_DIR="$$HOME/Bureau');

		Assert.equals(home + "/Desktop", directory(DESKTOP));
	}

	public function testTheLastLineForAFolderWins():Void
	{
		write('XDG_DESKTOP_DIR="$$HOME/Bureau"\nXDG_DESKTOP_DIR="$$HOME/Escritorio"');

		Assert.equals(home + "/Escritorio", directory(DESKTOP));
	}

	public function testWithoutTheFileTheFoldersHaveTheirEnglishNames():Void
	{
		Assert.equals(home + "/Desktop", directory(DESKTOP));
		Assert.equals(home + "/Documents", directory(DOCUMENTS));
	}

	// xdg-user-dirs-update writes the folder names in the user's locale, so on a system set up with Latin-1 a
	// name such as "Área de Trabalho" isn't UTF-8. The conversion threw std::range_error, which nothing caught,
	// so reading the desktop folder ended the process (#2624). The documents folder converts its name in a place of
	// its own, so both are read, by a copy of the application
	public function testAFolderNameThatIsNotUTF8DoesNotEndTheProcess():Void
	{
		var lines = new haxe.io.BytesBuffer();
		for (folder in [{variable: "XDG_DESKTOP_DIR", rest: "rea de Trabalho"}, {variable: "XDG_DOCUMENTS_DIR", rest: "rea de Documentos"}])
		{
			lines.addString(folder.variable + '="$$HOME/');
			// Á in Latin-1, which on its own is no UTF-8
			lines.addByte(0xC1);
			lines.addString(folder.rest + '"\n');
		}
		File.saveBytes(Path.join([configHome, "user-dirs.dirs"]), lines.getBytes());

		Sys.putEnv(CHILD, "1");
		// Not programPath(): on HashLink that is the bytecode, not the program
		var process = new sys.io.Process(Sys.executablePath(), []);
		Sys.putEnv(CHILD, "");

		// Read on a thread with a time limit, so a copy that hangs instead of ending can't hang the run
		var read = new sys.thread.Deque<String>();
		sys.thread.Thread.create(function()
		{
			var text = "";
			try
			{
				text = process.stdout.readAll().toString();
			}
			catch (_:Dynamic) {}
			read.add(text);
		});

		var output:String = null;
		var end = haxe.Timer.stamp() + 20;
		while ((output = read.pop(false)) == null && haxe.Timer.stamp() < end)
		{
			Sys.sleep(0.05);
		}

		var ended:String;
		if (output == null)
		{
			process.kill();
			output = read.pop(true);
			ended = "only when it was killed after 20 s";
		}
		else
		{
			try
			{
				ended = "with code " + process.exitCode();
			}
			catch (e:Dynamic)
			{
				// Neko throws for a process that a signal ended, as abort() does
				ended = Std.string(e);
			}
		}

		process.close();

		Assert.isTrue(output.indexOf("desktop read") > -1, "the copy reading a desktop folder name that isn't UTF-8 ended " + ended + ", having said: " + output);
		Assert.isTrue(output.indexOf("documents read") > -1, "the copy reading a documents folder name that isn't UTF-8 ended " + ended + ", having said: " + output);
	}

	/** Whether this is a copy of the application started to read the desktop and documents folders **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode != null && mode != "";
	}

	/** In the copy: reads the desktop folder, then the documents folder, saying so after each that didn't end it **/
	public static function runChild():Void
	{
		var stdout = Sys.stdout();
		stdout.writeString("desktop read: " + directory(DESKTOP) + "\n");
		stdout.flush();
		stdout.writeString("documents read: " + directory(DOCUMENTS) + "\n");
		stdout.flush();
	}

	private function write(lines:String):Void
	{
		File.saveContent(Path.join([configHome, "user-dirs.dirs"]), lines + "\n");
	}

	private static function directory(type:Int):String
	{
		return CFFI.stringValue(@:privateAccess lime._internal.backend.native.NativeCFFI.lime_system_get_directory(type, null, null));
	}
	#end
}
