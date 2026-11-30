package system;

#if (lime_cffi && !macro && sys)
import haxe.io.Path;
import lime.graphics.cairo.Cairo;
import lime.graphics.cairo.CairoImageSurface;
import lime.graphics.cairo.CairoStatus;
import lime.media.AudioBuffer;
import lime.media.vorbis.VorbisFile;
import sys.FileSystem;
import sys.io.File;
#end
import utest.Assert;
import utest.Test;

/**
	Strings with characters beyond ASCII, given to native code. hxcpp keeps such a string as UTF-16, and
	bindings that passed its buffer where native code expects UTF-8 opened the wrong path, or put Cairo into an
	error state for the rest of its life, on C++ alone (#2528). HashLink converts in its own bindings, and Neko's
	strings are UTF-8, so these pass there whatever the C++ bindings do. `System.openFile()`'s case is in
	SystemOpenTest.

	Neko's own file functions take a path in the system's code page on Windows, so the path tests don't make
	their folder there.
**/
class NativeStringTest extends Test
{
	#if (lime_cffi && !macro && sys)
	private var folder:String;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	public function teardown():Void
	{
		if (folder == null) return;

		for (name in FileSystem.readDirectory(folder))
		{
			FileSystem.deleteFile(Path.join([folder, name]));
		}
		FileSystem.deleteDirectory(folder);
		folder = null;
	}

	#if lime_cairo
	// Text that starts beyond ASCII, so its UTF-16 is no UTF-8 from the first byte, which puts Cairo into an
	// error state, where text that starts with ASCII is only cut short at its second byte
	public function testCairoShowsTextBeyondASCII():Void
	{
		var cairo = new Cairo(new CairoImageSurface(ARGB32, 64, 32));
		cairo.moveTo(2, 20);
		cairo.showText("é漢 café");
		Assert.equals(CairoStatus.SUCCESS, cairo.status(), "showText() put Cairo into an error state");
	}

	public function testCairoMakesAPathOfTextBeyondASCII():Void
	{
		var cairo = new Cairo(new CairoImageSurface(ARGB32, 64, 32));
		cairo.moveTo(2, 20);
		cairo.textPath("é漢 café");
		Assert.equals(CairoStatus.SUCCESS, cairo.status(), "textPath() put Cairo into an error state");
	}
	#end

	#if !(neko && windows)
	#if lime_sdl_sound
	public function testASoundStreamsFromAPathBeyondASCII():Void
	{
		var path = copyAsset("tone.wav");
		var buffer = AudioBuffer.fromFileStream(path);

		// fromFileStream() decodes the whole file through fromFile() where SDL_sound can't open it
		Assert.notNull(buffer, "fromFileStream() didn't open " + path);
		if (buffer != null) Assert.equals(path, @:privateAccess buffer.__srcSDLSoundPath, "SDL_sound didn't stream " + path);
	}
	#end

	#if lime_vorbis
	public function testAVorbisFileOpensFromAPathBeyondASCII():Void
	{
		var path = copyAsset("tone.ogg");
		var vorbisFile = VorbisFile.fromFile(path);
		Assert.notNull(vorbisFile, "VorbisFile.fromFile() didn't open " + path);
		if (vorbisFile != null) vorbisFile.clear();
	}
	#end
	#end

	/** A copy of a test asset in a folder whose name has characters beyond ASCII **/
	private function copyAsset(name:String):String
	{
		var temp = Sys.getEnv(Sys.systemName() == "Windows" ? "TEMP" : "TMPDIR");
		if (temp == null || temp == "") temp = "/tmp";

		folder = Path.join([temp, "lime-test-thème 漢-" + Std.random(0x3FFFFFFF)]);
		FileSystem.createDirectory(folder);

		var path = Path.join([folder, name]);
		File.saveBytes(path, File.getBytes("assets/" + name));
		return path;
	}
	#end
}
