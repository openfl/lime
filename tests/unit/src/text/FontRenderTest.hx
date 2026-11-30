package text;

#if (lime_cffi && !macro && sys)
import lime.graphics.cairo.Cairo;
import lime.graphics.cairo.CairoFTFontFace;
import lime.graphics.cairo.CairoImageSurface;
import lime.text.Font;
import lime.text.Glyph;
#end
import utest.Assert;
import utest.Test;

/**
	Glyphs rendered through FreeType and drawn through Cairo from a Lime `Font`, and the calls that crashed,
	which run in a copy of the application.
**/
class FontRenderTest extends Test
{
	#if (lime_cffi && !macro && sys)
	private static inline var CHILD = "LIME_TEST_TEXT_CRASH";

	// FreeType's FT_LOAD_RENDER and FT_LOAD_TARGET_MONO
	private static inline var LOAD_RENDER = 1 << 2;
	private static inline var LOAD_TARGET_MONO = 2 << 16;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	// With FT_LOAD_RENDER, FreeType renders in the load target's mode while loading, and the later render leaves
	// that bitmap as it is, so a mono glyph's 1-bit rows were read as one byte a pixel, past their end (#2582).
	// A glyph rendered mono has only fully covered and empty pixels
	public function testAGlyphRenderedMonoHasOnlyFullAndEmptyPixels():Void
	{
		var font = Font.fromFile("assets/mono.ttf");
		var image = font.renderGlyphWithLoadFlags(font.getGlyph("A"), 32, 96, LOAD_RENDER | LOAD_TARGET_MONO);
		Assert.notNull(image, "nothing was rendered");
		if (image == null) return;

		var values = new Map<Int, Bool>();
		var data = image.buffer.data;
		for (i in 0...data.length) values.set(data[i], true);

		var others = [for (value in values.keys()) if (value != 0 && value != 255) value];
		Assert.same([], others, "a mono glyph has partly covered pixels, as its bits read as bytes give");
	}

	// renderGlyphs() packs glyphs into an atlas that starts at 128x128 and only grew for height, so a glyph wider
	// than the atlas was written across its rows and past its end, over the glyphs below it (#2591). Each glyph's
	// image is a window into the atlas, and fits inside it
	public function testGlyphsWiderThanTheAtlasFitInsideIt():Void
	{
		var font = Font.fromFile("assets/mono.ttf");
		// Wide and short, so no row runs out of height and the atlas never grows
		var glyphs = [font.getGlyph("_"), font.getGlyph("=")];
		var rendered = font.renderGlyphs(glyphs, 300);
		Assert.notNull(rendered, "renderGlyphs() gave nothing");
		if (rendered == null) return;

		for (glyph in glyphs)
		{
			var image = rendered.get(glyph);
			Assert.notNull(image, "glyph " + glyph + " is missing");
			if (image == null) continue;

			var buffer = image.buffer;
			Assert.isTrue(image.offsetX + image.width <= buffer.width && image.offsetY + image.height <= buffer.height,
				"glyph " + glyph + ", " + image.width + "x" + image.height + " at " + image.offsetX + "," + image.offsetY + ", doesn't fit its " + buffer.width + "x" + buffer.height + " atlas");
		}
	}

	// Cairo remembers the scale it last set on an FT_Face it wraps, the font size times the context's transform,
	// and skips setting it again when it is the same. setFontSize() sized the face to the font size alone first,
	// so on a scaled context Cairo went on with a face of the wrong size, and the text drew small (#2576). A
	// second context drawing at twice the scale draws what a font Cairo alone sized draws
	public function testScaledTextDrawsAtItsSizeOnASecondContext():Void
	{
		var shared = CairoFTFontFace.create(Font.fromFile("assets/mono.ttf"), 0);
		drawText(shared, 20, "HH", 2);
		var second = drawText(shared, 20, "OO", 2);

		var alone = drawText(CairoFTFontFace.create(Font.fromFile("assets/mono.ttf"), 0), 20, "OO", 2);

		Assert.equals(alone, second, "the second context's text at 20, scaled by 2, isn't the size of a font's only context");
	}

	#if linux
	// popGroup() took another reference to the pattern cairo_pop_group() hands over, so the finalizer released
	// one of two and every popped group's pattern and surface leaked (#2588). 300 groups of a 512x512 surface
	// are about 300 MB where they leak
	public function testPoppedGroupsAreFreed():Void
	{
		var cairo = new Cairo(new CairoImageSurface(ARGB32, 512, 512));
		collect();
		var before = residentKilobytes();

		for (i in 0...300)
		{
			cairo.pushGroup();
			cairo.setSourceRGB(1, 0, 0);
			cairo.paint();
			cairo.popGroup();
			if (i % 50 == 49) collect();
		}

		collect();
		var grown = residentKilobytes() - before;
		Assert.isTrue(grown < 100 * 1024, "300 popped groups grew the process by " + Std.int(grown / 1024) + " MB");
	}
	#end

	#if hl
	// On HashLink the binding read the bytes of a null string, which ends the process; elsewhere it adds
	// nothing (#2584). In a copy of the application
	public function testTextPathOfNullAddsNothing():Void
	{
		Assert.equals("ok", inChild("text-path-null"), "textPath(null) in a copy of the application");
	}
	#end

	#if cpp
	// HB.shape() read an Array<HBFeature> as doubles and gave them to HarfBuzz as feature records, so a non-empty
	// array crashed (#2598). In a copy of the application
	public function testShapingWithFeaturesDoesNotCrash():Void
	{
		Assert.equals("ok", inChild("shape-features"), "HB.shape() with a feature in a copy of the application");
	}
	#end

	/** Whether this is a copy of the application started to make a call that may crash **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode != null && mode != "";
	}

	/** In the copy: makes the call the environment names, and says "ok" if it returned **/
	public static function runChild():Void
	{
		switch (Sys.getEnv(CHILD))
		{
			case "text-path-null":
				var cairo = new Cairo(new CairoImageSurface(ARGB32, 16, 16));
				cairo.textPath(null);

			case "shape-features":
				var font = Font.fromFile("assets/mono.ttf");
				var buffer = new lime.text.harfbuzz.HBBuffer();
				buffer.direction = LTR;
				buffer.script = LATIN;
				buffer.addUTF8("fi", 0, -1);
				lime.text.harfbuzz.HB.shape(new lime.text.harfbuzz.HBFTFont(font), buffer, [new lime.text.harfbuzz.HBFeature()]);

			default:
		}

		var stdout = Sys.stdout();
		stdout.writeString("text-crash ok\n");
		stdout.flush();
	}

	private static function inChild(mode:String):String
	{
		Sys.putEnv(CHILD, mode);
		// Not programPath(): on HashLink that is the bytecode, not the program
		var process = new sys.io.Process(Sys.executablePath(), []);
		Sys.putEnv(CHILD, "");

		var output = "";
		var ended = "";
		try
		{
			output = process.stdout.readAll().toString();
			ended = "with code " + process.exitCode();
		}
		catch (e:Dynamic)
		{
			ended = Std.string(e);
		}
		process.close();

		return output.indexOf("text-crash ok") > -1 ? "ok" : "the copy ended " + ended;
	}

	private static function drawText(face:CairoFTFontFace, size:Float, text:String, scale:Float = 1):String
	{
		var fixture = new graphics.CairoFixture(200, 80);
		fixture.cairo.scale(scale, scale);
		fixture.cairo.fontFace = face;
		fixture.cairo.setFontSize(size);
		fixture.cairo.setSourceRGB(1, 1, 1);
		fixture.cairo.moveTo(2, 30);
		fixture.cairo.showText(text);
		fixture.surface.flush();
		return haxe.crypto.Md5.make(fixture.image.buffer.data.toBytes()).toHex();
	}

	private static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#elseif neko
		neko.vm.Gc.run(true);
		#end
	}

	#if linux
	private static function residentKilobytes():Int
	{
		for (line in sys.io.File.getContent("/proc/self/status").split("\n"))
		{
			if (StringTools.startsWith(line, "VmRSS:")) return Std.parseInt(StringTools.trim(line.substr(6)).split(" ")[0]);
		}

		return 0;
	}
	#end
	#end
}
