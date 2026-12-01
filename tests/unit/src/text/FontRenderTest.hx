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

	// FreeType's FT_LOAD_RENDER, FT_LOAD_TARGET_MONO and FT_LOAD_TARGET_LCD
	private static inline var LOAD_RENDER = 1 << 2;
	private static inline var LOAD_TARGET_MONO = 2 << 16;
	private static inline var LOAD_TARGET_LCD = 3 << 16;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	// With FT_LOAD_RENDER, FreeType renders in the load target's mode while loading, and the later render leaves
	// that bitmap as it is, so a mono glyph's 1-bit rows were read as one byte a pixel, past their end (#2582).
	// A glyph rendered mono has only fully covered and empty pixels, some of each, and the size of the same glyph
	// rendered in grey, give or take the partly covered pixel grey adds at each edge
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
		Assert.isTrue(values.exists(255), "the mono glyph has no fully covered pixel");

		var grey = font.renderGlyphWithLoadFlags(font.getGlyph("A"), 32, 96, LOAD_RENDER);
		if (grey != null)
		{
			Assert.isTrue(Math.abs(image.width - grey.width) <= 2 && Math.abs(image.height - grey.height) <= 2,
				"the mono glyph is " + image.width + "x" + image.height + " where the grey one is " + grey.width + "x" + grey.height);
		}
	}

	// And an LCD render has three bytes a pixel, which read as one byte a pixel made the image three times as wide. It
	// is the grey render's width, give or take the pixel or two of padding LCD filtering adds
	public function testAGlyphRenderedForLCDIsItsOwnWidth():Void
	{
		var font = Font.fromFile("assets/mono.ttf");
		var lcd = font.renderGlyphWithLoadFlags(font.getGlyph("A"), 32, 96, LOAD_RENDER | LOAD_TARGET_LCD);
		var grey = font.renderGlyphWithLoadFlags(font.getGlyph("A"), 32, 96, LOAD_RENDER);
		Assert.isTrue(lcd != null && grey != null, "nothing was rendered");
		if (lcd == null || grey == null) return;

		Assert.isTrue(Math.abs(lcd.width - grey.width) <= 2, "the LCD glyph is " + lcd.width + " wide where the grey one is " + grey.width);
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

	// Cairo copies a face's design coordinates when it first draws with it, and puts that copy back on the face for
	// each glyph it loads, so a setVariation() after Cairo had drawn changed nothing Cairo drew and was undone for
	// renderGlyph() too at Cairo's next glyph (#2562). After it, Cairo's text and renderGlyph() are the new weight's.
	// Cairo is asked for another size after the change, so its cache of glyphs drawn before can't answer
	public function testAVariationSetAfterCairoDrewTheFontIsTheOneUsed():Void
	{
		var font = Font.fromFile("assets/variable.ttf");
		Assert.isTrue(font.setVariation("wght", 400));
		var face = CairoFTFontFace.create(font, 0);
		drawText(face, 32, "H");

		Assert.isTrue(font.setVariation("wght", 700));
		var drawn = drawText(face, 33, "H");
		var rendered = glyphOf(font);

		var bold = Font.fromFile("assets/variable.ttf");
		Assert.isTrue(bold.setVariation("wght", 700));
		var regular = Font.fromFile("assets/variable.ttf");
		Assert.isTrue(regular.setVariation("wght", 400));
		Assert.notEquals(glyphOf(regular), glyphOf(bold), "the fixture's weights render alike");

		Assert.equals(drawText(CairoFTFontFace.create(bold, 0), 33, "H"), drawn, "Cairo drew the weight from before setVariation()");
		Assert.equals(glyphOf(bold), rendered, "renderGlyph() gave the weight from before setVariation(), once Cairo had drawn again");
	}

	private static function glyphOf(font:Font):String
	{
		var image = font.renderGlyph(font.getGlyph("H"), 32);
		return image == null ? "nothing" : image.width + "x" + image.height + ":" + haxe.crypto.Md5.make(image.buffer.data.toBytes()).toHex();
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

	#if (hl && !windows)
	// On HashLink the binding read the bytes of a null string, which ends the process; elsewhere it adds
	// nothing (#2584). In a copy of the application. Not on Windows, where a crashing HashLink program shows a dialog
	// and waits for it to be closed, which would leave one on the screen of whoever runs the tests
	public function testTextPathOfNullAddsNothing():Void
	{
		Assert.equals("ok", inChild("text-path-null"), "textPath(null) in a copy of the application");
	}
	#end

	#if ((cpp || neko) && !mobile)
	// HB.shape() read an Array<HBFeature> as doubles and gave them to HarfBuzz as feature records, so a non-empty
	// array crashed (#2598). Neko's binding reads the array the same way. In a copy of the application, which Android
	// and iOS can't start
	public function testShapingWithFeaturesDoesNotCrash():Void
	{
		Assert.equals("ok", inChild("shape-features"), "HB.shape() with a feature in a copy of the application");
	}
	#end

	// decompose() gave FreeType's style name to alloc_string() on C++ and Neko without checking it, and it is null for a
	// font whose name table has no subfamily, so decompose() crashed (#2596). HashLink's binding checks it, but
	// Font.decompose() then gave the null to String.fromUTF8(), which crashed there too. It gives a null style_name.
	// In a copy of the application, and not on HashLink on Windows, where a crash leaves a dialog on the screen, or on
	// Android or iOS, where an application can't start a process of itself
	#if !((hl && windows) || mobile)
	public function testDecomposingAFontWithoutAStyleNameGivesNull():Void
	{
		var result = inChild("decompose-no-style");
		Assert.equals("ok", result, "decompose() of a font with no style name in a copy of the application: " + result);
	}
	#end

	/** assets/mono.ttf with its subfamily names (IDs 2, 17 and 22) moved to a font-specific ID, so FreeType finds none **/
	private static function fontWithoutAStyleName():lime.utils.Bytes
	{
		var bytes = sys.io.File.getBytes("assets/mono.ttf");
		var tables = (bytes.get(4) << 8) | bytes.get(5);

		for (i in 0...tables)
		{
			var record = 12 + i * 16;
			if (bytes.getString(record, 4) != "name") continue;

			var name = readUInt32(bytes, record + 8);
			var count = (bytes.get(name + 2) << 8) | bytes.get(name + 3);

			for (j in 0...count)
			{
				var id = name + 6 + j * 12 + 6;
				var value = (bytes.get(id) << 8) | bytes.get(id + 1);
				if (value == 2 || value == 17 || value == 22)
				{
					bytes.set(id, 0x80);
					bytes.set(id + 1, value);
				}
			}
		}

		return lime.utils.Bytes.ofData(bytes.getData());
	}

	private static function readUInt32(bytes:haxe.io.Bytes, position:Int):Int
	{
		return (bytes.get(position) << 24) | (bytes.get(position + 1) << 16) | (bytes.get(position + 2) << 8) | bytes.get(position + 3);
	}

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

			case "decompose-no-style":
				var font = Font.fromBytes(fontWithoutAStyleName());
				var data = font != null ? font.decompose() : null;
				if (data == null || data.style_name != null)
				{
					var said = Sys.stdout();
					said.writeString("text-crash " + (data == null ? "decompose() gave nothing" : "the style name was " + data.style_name) + "\n");
					said.flush();
					return;
				}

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

		// Each stream is read on a thread with a time limit, so a copy that hangs, or stops at a crash dialog, fails
		// its test instead of stopping the run
		var read = new sys.thread.Deque<String>();
		var errors = new sys.thread.Deque<String>();
		for (stream in [{input: process.stdout, output: read}, {input: process.stderr, output: errors}])
		{
			sys.thread.Thread.create(function()
			{
				var text = "";
				try
				{
					text = stream.input.readAll().toString();
				}
				catch (_:Dynamic) {}
				stream.output.add(text);
			});
		}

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
				ended = Std.string(e);
			}
		}
		output += errors.pop(true);
		process.close();

		if (output.indexOf("text-crash ok") > -1) return "ok";
		var said = output.indexOf("text-crash ");
		return said > -1 ? StringTools.trim(output.substring(said + 11).split("\n")[0]) : "the copy ended " + ended;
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
