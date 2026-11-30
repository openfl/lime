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

	The tray tooltip and the three ALC device name bindings the issue lists can't be checked here: there is no way
	to read a tooltip back, and no device with such a name, so they are fixed by review.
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

	// textPath() returns before it looks at Cairo's status when the text gives no glyphs, so invalid UTF-8 left the
	// status alone and the path empty. What the path holds is checked: filled, it draws "caf", which the test font
	// has, past the first two characters, which it hasn't
	public function testCairoMakesAPathOfTextBeyondASCII():Void
	{
		var font = lime.text.Font.fromFile("assets/mono.ttf");
		Assert.notNull(font, "assets/mono.ttf can't be opened");
		if (font == null) return;

		var fixture = new graphics.CairoFixture(96, 32, 0xFFFFFFFF);
		var cairo = fixture.cairo;
		cairo.fontFace = lime.graphics.cairo.CairoFTFontFace.create(font, 0);
		cairo.setFontSize(16);
		cairo.moveTo(2, 24);
		cairo.textPath("é漢 café");
		cairo.setSourceRGB(0, 0, 0);
		cairo.fill();

		var drawn = 0;
		for (y in 0...32)
		{
			for (x in 24...96)
			{
				if (fixture.pixel(x, y) != 0xFFFFFFFF) drawn++;
			}
		}

		Assert.equals(CairoStatus.SUCCESS, cairo.status(), "textPath() put Cairo into an error state");
		Assert.isTrue(drawn > 0, "the path textPath() made of text beyond ASCII held nothing past its first two characters");
	}
	#end

	// lime_gl_shader_source handed the source's UTF-16 to the driver on C++, so a shader with a character beyond
	// ASCII, even in a comment, reached the compiler as other text and didn't compile. Where the application's window
	// draws with OpenGL
	public function testAShaderWithACharacterBeyondASCIIInACommentCompiles():Void
	{
		var window = lime.app.Application.current != null ? lime.app.Application.current.window : null;
		var gl = window != null && window.context != null ? window.context.gl : null;
		if (gl == null)
		{
			trace("The application's window has no OpenGL context here, so a shader's source beyond ASCII was not tested");
			Assert.pass();
			return;
		}

		var shader = gl.createShader(gl.VERTEX_SHADER);
		gl.shaderSource(shader, "// é, a character beyond ASCII\nattribute vec4 position;\nvoid main () { gl_Position = position; }\n");
		gl.compileShader(shader);
		var compiled = gl.getShaderParameter(shader, gl.COMPILE_STATUS) != 0;
		var log = gl.getShaderInfoLog(shader);
		gl.deleteShader(shader);

		Assert.isTrue(compiled, "a vertex shader with a character beyond ASCII in a comment didn't compile: " + log);
	}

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
