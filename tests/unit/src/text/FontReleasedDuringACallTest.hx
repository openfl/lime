package text;

#if (lime_cffi && !macro && sys)
import lime.graphics.Image;
import lime.text.Font;
import lime.text.Glyph;
#end
import utest.Assert;
import utest.Test;

/**
	Several of Lime's font bindings read the font after allocating the Haxe values of their result, without holding it.
	On C++ and HashLink an allocation can start a collection, whose finalizers run on the same thread, inside the call,
	so a font nothing else holds can be released under the binding, which then reads freed memory. That is the likely
	cause of a crash seen once on the Android emulator in FontGlyphOutputTest (#2758). The bindings are those of
	`decompose()` and `decomposeUnhinted()`, `getGlyphs()` and `getGlyphMetrics()` on every target, and on HashLink,
	where a `Bytes` grows through the collector, the four renders and a HarfBuzz buffer's glyph infos and positions.

	Each test calls one of them many times on fonts, or buffers, held nowhere else, with garbage made between the calls
	and a full collection now and then, and compares each result with what the same call gives where the font is held.
	A call that reads freed memory gives another result or ends the process, so each runs in a copy of the
	application, which a crash fails without ending the run. On HashLink on Windows, where a copy that crashes shows a
	dialog, they are not run. On Android and iOS, which can't start a copy of themselves, they run in the application.

	These can't be relied on to fail before the fix. Whether a font can be collected during the call depends on what
	the compiled code keeps in registers and on its stack, which the collector scans: on Windows it never happened in
	6,000 decompositions, even with the binding's own copy of the font cleared, and on the Android emulator a full run
	crashed once in twelve. So they guard the fix where the timing lets them, the emulator among those places.
**/
class FontReleasedDuringACallTest extends Test
{
	#if (lime_cffi && !macro && sys)
	private static inline var PATH = "assets/mono.ttf";
	private static inline var KERN_PATH = "assets/mono-kern.ttf";
	private static inline var TEXT = "Lime renders type: AVAWAY 0123456789";

	// How often the collector is made to run, in calls
	private static inline var COLLECT_EVERY = 20;

	private var held:Font;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && sys)
	public function testAFontHeldNowhereElseDecomposesAsAHeldOne():Void
	{
		if (!inChild("testAFontHeldNowhereElseDecomposesAsAHeldOne")) return;

		held = Font.fromFile(KERN_PATH);
		repeat("decompose()", 600, function() return Std.string(held.decompose()), function() return Std.string(Font.fromFile(KERN_PATH).decompose()));
	}

	public function testAFontHeldNowhereElseDecomposesUnhintedAsAHeldOne():Void
	{
		if (!inChild("testAFontHeldNowhereElseDecomposesUnhintedAsAHeldOne")) return;

		held = Font.fromFile(KERN_PATH);
		repeat("decomposeUnhinted()", 600, function() return Std.string(held.decomposeUnhinted()),
			function() return Std.string(Font.fromFile(KERN_PATH).decomposeUnhinted()));
	}

	public function testAFontHeldNowhereElseGivesTheGlyphsAHeldOneGives():Void
	{
		if (!inChild("testAFontHeldNowhereElseGivesTheGlyphsAHeldOneGives")) return;

		held = Font.fromFile(PATH);
		repeat("getGlyphs()", 3000, function() return Std.string(held.getGlyphs(TEXT)), function() return Std.string(Font.fromFile(PATH).getGlyphs(TEXT)));
	}

	public function testAFontHeldNowhereElseGivesTheGlyphMetricsAHeldOneGives():Void
	{
		if (!inChild("testAFontHeldNowhereElseGivesTheGlyphMetricsAHeldOneGives")) return;

		held = Font.fromFile(PATH);
		var glyph = held.getGlyph("W");
		repeat("getGlyphMetrics()", 3000, function() return metrics(held, glyph), function() return metrics(Font.fromFile(PATH), glyph));
	}

	public function testAFontHeldNowhereElseRendersAsAHeldOne():Void
	{
		if (!inChild("testAFontHeldNowhereElseRendersAsAHeldOne")) return;

		held = Font.fromFile(PATH);
		var glyphs = held.getGlyphs("AW");
		repeat("renderGlyph(), renderGlyphWithLoadFlags() with flags and with an offset, and renderGlyphs()", 600, function() return renders(held, glyphs),
			function() return renders(Font.fromFile(PATH), glyphs));
	}

	#if lime_harfbuzz
	public function testABufferHeldNowhereElseGivesTheGlyphsAHeldOneGives():Void
	{
		if (!inChild("testABufferHeldNowhereElseGivesTheGlyphsAHeldOneGives")) return;

		held = Font.fromFile(PATH);
		var font = new lime.text.harfbuzz.HBFTFont(held);
		var buffer = shaped(font);
		repeat("an HBBuffer's getGlyphInfo() and getGlyphPositions()", 1500, function() return glyphsOf(buffer), function() return glyphsOf(shaped(font)));
	}

	private static function shaped(font:lime.text.harfbuzz.HBFTFont):lime.text.harfbuzz.HBBuffer
	{
		var buffer = new lime.text.harfbuzz.HBBuffer();
		buffer.direction = LTR;
		buffer.script = LATIN;
		buffer.addUTF8(TEXT, 0, -1);
		lime.text.harfbuzz.HB.shape(font, buffer);
		return buffer;
	}

	private static function glyphsOf(buffer:lime.text.harfbuzz.HBBuffer):String
	{
		var infos = [for (info in buffer.getGlyphInfo()) info.codepoint + "/" + info.cluster + "/" + info.mask];
		var positions = [for (position in buffer.getGlyphPositions()) position.xAdvance + "/" + position.yAdvance + "/" + position.xOffset + "/" + position.yOffset];
		return infos.join(",") + " " + positions.join(",");
	}
	#end

	/**
		Gives `call` `times` times, with garbage made between and a full collection every `COLLECT_EVERY`, and fails
		where a result isn't the one `expected` gives
	**/
	private static function repeat(what:String, times:Int, expected:Void->String, call:Void->String):Void
	{
		var wanted = expected();
		if (wanted == null || wanted == "null" || wanted.indexOf("none") > -1 || wanted.length < 8)
		{
			Assert.fail(what + " gave " + wanted + " on a font that is held, so there is nothing to compare with");
			return;
		}

		var differed = 0;
		var first:String = null;

		for (i in 0...times)
		{
			var result = call();
			if (result != wanted)
			{
				differed++;
				if (first == null) first = result;
			}

			garbage();
			if (i % COLLECT_EVERY == 0) collect();
		}

		Assert.equals(0, differed, what + " on a font held nowhere else gave " + differed + " of " + times + " results unlike the held font's"
			+ (first != null ? ", the first " + first.substr(0, 200) : ""));
	}

	private static function metrics(font:Font, glyph:Glyph):String
	{
		var m = font.getGlyphMetrics(glyph);
		return m == null ? "null" : [m.advance.x, m.advance.y, m.height, m.horizontalBearing.x, m.horizontalBearing.y, m.verticalBearing.x, m.verticalBearing.y].join(",");
	}

	private static function renders(font:Font, glyphs:Array<Glyph>):String
	{
		var images = [
			font.renderGlyph(glyphs[0], 24),
			font.renderGlyphWithLoadFlags(glyphs[0], 24, 96, 0),
			font.renderGlyphWithLoadFlags(glyphs[0], 24, 96, 0, 0.5)
		];
		var map = font.renderGlyphs(glyphs, 24);
		for (glyph in glyphs) images.push(map != null ? map.get(glyph) : null);
		return [for (image in images) describe(image)].join(" ");
	}

	private static function describe(image:Image):String
	{
		if (image == null || image.buffer == null || image.buffer.data == null) return "none";

		var data = image.buffer.data;
		var sum = 0;
		// Small enough for Neko's 31-bit integers
		for (i in 0...data.length) sum = (sum * 31 + data[i]) % 1000003;
		return image.width + "x" + image.height + "@" + image.x + "," + image.y + ":" + sum;
	}

	// Small objects that die at once, as a program's own allocations are
	private static function garbage():Void
	{
		var made = [];
		for (i in 0...64)
		{
			made.push([i, i + 1, i + 2]);
		}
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

	/**
		Whether the test goes on here: in a copy of the application, which it starts and waits for where this is the run
		itself, as a binding that reads a released font can end the process. On HashLink on Windows, where a copy that
		crashes shows a dialog, it isn't run
	**/
	private static function inChild(test:String):Bool
	{
		#if (hl && windows)
		trace("A font released under a call could end the process, and a copy of the application can't be run on HashLink on Windows, so it wasn't tested");
		Assert.pass();
		return false;
		#elseif (sys && target.threaded && !mobile)
		if (!TestChild.isChild())
		{
			var result = TestChild.run(test, 120);
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return false;
		}
		return true;
		#else
		return true;
		#end
	}
	#else
	public function testFontsAreNativeOnly():Void
	{
		Assert.pass();
	}
	#end
}
