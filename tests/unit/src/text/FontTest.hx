package text;

import lime.text.Font;
import utest.Assert;
import utest.Test;

/**
	assets/mono.ttf is a subset of Noto Mono, under the SIL Open Font License
	in assets/mono-OFL.txt.
**/
class FontTest extends Test
{
	private static inline var PATH = "assets/mono.ttf";
	private static inline var VARIABLE_PATH = "assets/variable.ttf";

	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testAFontWithoutAFullNameIsNamedAfterItsFamily():Void
	{
		// BDF isn't SFNT, so it has no name records, only the family FreeType reads
		var bdf = [
			"STARTFONT 2.1",
			"FONT -lime-test-medium-r-normal--8-80-75-75-c-80-iso10646-1",
			"SIZE 8 75 75",
			"FONTBOUNDINGBOX 8 8 0 0",
			"STARTPROPERTIES 3",
			"FAMILY_NAME \"Lime Test\"",
			"FONT_ASCENT 8",
			"FONT_DESCENT 0",
			"ENDPROPERTIES",
			"CHARS 1",
			"STARTCHAR A",
			"ENCODING 65",
			"SWIDTH 500 0",
			"DWIDTH 8 0",
			"BBX 8 8 0 0",
			"BITMAP",
			"18", "24", "42", "42", "7E", "42", "42", "00",
			"ENDCHAR",
			"ENDFONT",
			""
		].join("\n");

		var font = Font.fromBytes(lime.utils.Bytes.ofString(bdf));
		Assert.notNull(font, "the BDF font did not open");
		if (font != null) Assert.equals("Lime Test", font.name);
	}

	public function testDecomposeGivesTheFontsName():Void
	{
		var font = Font.fromFile(PATH);
		Assert.notNull(font, "cannot open " + PATH);
		if (font == null) return;

		Assert.isTrue(font.name != null && font.name.length > 0, "the font has no name");

		var data = font.decompose();
		Assert.notNull(data, "decompose() gave nothing");
		if (data != null) Assert.equals(font.name, data.family_name);
	}

	private function variableFont():Font
	{
		var font = Font.fromFile(VARIABLE_PATH);
		Assert.notNull(font, "cannot open " + VARIABLE_PATH);
		return font;
	}

	// Compare a glyph to the same font on this runner, not platform-specific golden pixels.
	private function coverage(font:Font):String
	{
		var image = font.renderGlyph(font.getGlyphs("H")[0], 32);
		Assert.notNull(image);
		if (image == null) return "";
		return image.width + "x" + image.height + ":" + haxe.crypto.Md5.make(image.buffer.data.toBytes()).toHex();
	}

	public function testStemDarkeningSetBeforeLoadingIsKept():Void
	{
		// A font with no data used to pass a null handle to the native font
		var early = new Font();
		early.stemDarkening = true;
		early.stemDarkeningParameters = [500, 400, 1000, 275, 1667, 275, 2333, 0];
		@:privateAccess early.__fromFile(PATH);

		var late = Font.fromFile(PATH);
		late.stemDarkening = true;
		late.stemDarkeningParameters = [500, 400, 1000, 275, 1667, 275, 2333, 0];

		Assert.isTrue(early.stemDarkening);

		// mono.ttf is TrueType, which FreeType's CFF and Type 1 drivers don't see, and renderGlyph()'s normal
		// autohinting doesn't darken stems, so compared that way the setting changed no pixel and its loss would pass
		// (#2662). The autohinter darkens in light mode, where darkening on and off render differently
		var plain = Font.fromFile(PATH);
		plain.stemDarkening = false;
		Assert.notEquals(lightCoverage(plain), lightCoverage(late), "stem darkening changes no pixel of the glyph, so the comparison shows nothing");
		Assert.equals(lightCoverage(late), lightCoverage(early), "the stem darkening set before the font loaded was lost");
	}

	// FreeType's FT_LOAD_FORCE_AUTOHINT and FT_LOAD_TARGET_LIGHT, at a small size, as darkening fades out on larger ones
	private function lightCoverage(font:Font):String
	{
		var image = font.renderGlyphWithLoadFlags(font.getGlyphs("H")[0], 10, 96, (1 << 5) | (1 << 16));
		Assert.notNull(image);
		if (image == null) return "";
		return image.width + "x" + image.height + ":" + haxe.crypto.Md5.make(image.buffer.data.toBytes()).toHex();
	}

	public function testVariableWeightChangesOutlinesAndCanBeReset():Void
	{
		var font = variableFont();
		if (font == null) return;
		Assert.isTrue(font.setVariation("wght", 400));
		var regular = coverage(font);
		Assert.isFalse(font.isBold);
		Assert.isTrue(font.setVariation("wght", 700));
		Assert.isTrue(font.isBold);
		Assert.notEquals(regular, coverage(font), "a successful variation must change the rendered outlines");
		Assert.isTrue(font.setVariation("wght", 400));
		Assert.isFalse(font.isBold);
		Assert.equals(regular, coverage(font), "resetting weight must restore the original outlines");
	}

	public function testVariableAxesKeepTheirOtherCoordinates():Void
	{
		var font = variableFont();
		if (font == null) return;
		var defaultOptical = coverage(font);
		Assert.isTrue(font.setVariation("opsz", 32));
		var optical = coverage(font);
		Assert.notEquals(defaultOptical, optical, "fixture optical size must visibly affect the glyph");
		Assert.isTrue(font.setVariation("wght", 700));
		Assert.isTrue(font.setVariation("wght", 400));
		Assert.equals(optical, coverage(font), "changing weight must not reset optical size");
	}

	public function testVariableCoordinatesAreClampedToAxisBounds():Void
	{
		var font = variableFont();
		if (font == null) return;
		Assert.isTrue(font.setVariation("wght", 900));
		var maximum = coverage(font);
		Assert.isTrue(font.setVariation("wght", 10000));
		Assert.equals(maximum, coverage(font));
		Assert.isTrue(font.isBold);
		Assert.isTrue(font.setVariation("wght", 100));
		var minimum = coverage(font);
		Assert.isTrue(font.setVariation("wght", -10000));
		Assert.equals(minimum, coverage(font));
		Assert.isFalse(font.isBold);
	}

	public function testSeparateVariableFontFacesRemainIndependent():Void
	{
		var regular = variableFont();
		var bold = variableFont();
		if (regular == null || bold == null) return;
		var original = coverage(regular);
		Assert.isTrue(bold.setVariation("wght", 700));
		Assert.notEquals(original, coverage(bold));
		Assert.equals(original, coverage(regular), "another face's variation must not change this face");
		Assert.isFalse(regular.isBold);
		Assert.isTrue(bold.isBold);
	}

	public function testMissingAxisAndStaticFontDoNotChangeOutlines():Void
	{
		var variable = variableFont();
		if (variable == null) return;
		var original = coverage(variable);
		Assert.isFalse(variable.setVariation("xxxx", 700));
		Assert.isFalse(variable.setVariation("ital", 1), "the upright fixture has no italic axis");
		Assert.equals(original, coverage(variable));
		var fixed = Font.fromFile(PATH);
		Assert.notNull(fixed);
		if (fixed == null) return;
		original = coverage(fixed);
		Assert.isFalse(fixed.setVariation("wght", 700));
		Assert.equals(original, coverage(fixed));
	}

	public function testInvalidVariationRequestsAreRejectedWithoutMutation():Void
	{
		var font = variableFont();
		if (font == null) return;
		var original = coverage(font);
		for (tag in [null, "", "wgh", "weight", "\nabc", "\u00e9abc"])
			Assert.isFalse(font.setVariation(tag, 700));
		for (value in [Math.NaN, Math.POSITIVE_INFINITY, Math.NEGATIVE_INFINITY])
			Assert.isFalse(font.setVariation("wght", value));
		Assert.equals(original, coverage(font));
	}

	public function testVariableFontLoadedFromBytes():Void
	{
		var font = Font.fromBytes(sys.io.File.getBytes(VARIABLE_PATH));
		Assert.notNull(font);
		if (font == null) return;
		var original = coverage(font);
		Assert.isTrue(font.setVariation("wght", 700));
		Assert.notEquals(original, coverage(font));
	}

	public function testAShiftedGlyphIsRenderedAsAnUnshiftedOne():Void
	{
		var font = Font.fromFile(PATH);
		if (font == null)
		{
			Assert.fail("cannot open " + PATH);
			return;
		}

		var glyph = font.getGlyphs("H")[0];
		var whole = font.renderGlyphWithLoadFlags(glyph, 32);
		var shifted = font.renderGlyphWithLoadFlags(glyph, 32, 96, null, 1 / 64);
		Assert.notNull(whole);
		Assert.notNull(shifted);
		if (whole == null || shifted == null) return;

		// A 1/64 pixel shift moves the edges a little, but keeps the hinting and the
		// colored subpixel coverage that renderGlyph() gives
		Assert.equals(whole.height, shifted.height);
		Assert.isTrue(Math.abs(whole.width - shifted.width) <= 1);
		Assert.isTrue(hasColoredCoverage(whole));
		Assert.isTrue(hasColoredCoverage(shifted));
	}

	private static function hasColoredCoverage(image:lime.graphics.Image):Bool
	{
		var data = image.buffer.data;
		var i = 0;

		while (i < data.length)
		{
			if (data[i + 3] > 0 && (data[i] != data[i + 1] || data[i + 1] != data[i + 2])) return true;
			i += 4;
		}

		return false;
	}

	public function testRenderGlyphsGivesEachGlyphItsCoverage():Void
	{
		var font = Font.fromFile(PATH);
		if (font == null)
		{
			Assert.fail("cannot open " + PATH);
			return;
		}

		var glyphs = font.getGlyphs("0123456789");
		var images = font.renderGlyphs(glyphs, 24);
		Assert.notNull(images);
		if (images == null) return;

		var buffer = null;

		for (glyph in glyphs)
		{
			var image = images.get(glyph);
			Assert.notNull(image, "glyph " + glyph + " was not rendered");
			if (image == null) continue;

			// Every glyph shares one 8-bit atlas, and lies inside it
			if (buffer == null) buffer = image.buffer;
			Assert.equals(buffer, image.buffer);
			Assert.equals(8, image.buffer.bitsPerPixel);
			Assert.isTrue(image.width > 0 && image.height > 0);
			Assert.isTrue(image.offsetX + image.width <= buffer.width && image.offsetY + image.height <= buffer.height);

			// A digit covers some of its box fully, and leaves some of it empty
			var covered = 0;
			var empty = 0;

			for (y in 0...image.height)
			{
				for (x in 0...image.width)
				{
					var coverage = buffer.data[(image.offsetY + y) * buffer.width + image.offsetX + x];
					if (coverage > 200) covered++;
					if (coverage == 0) empty++;
				}
			}

			Assert.isTrue(covered > 0, "glyph " + glyph + " has no coverage");
			Assert.isTrue(empty > 0, "glyph " + glyph + " covers its whole box");
		}
	}

	public function testAFontsOwnBitmapsAreRenderedAsTheyAre():Void
	{
		// A BDF font has only 1-bit bitmaps, which FreeType gives as they are,
		// where it renders an outline as LCD. They were read as LCD, a third as
		// wide, and past the end of FreeType's bitmap.
		var rows = ["18", "24", "42", "42", "7E", "42", "42", "00"];
		var bdf = [
			"STARTFONT 2.1",
			"FONT -lime-test-medium-r-normal--8-80-72-72-c-80-iso10646-1",
			"SIZE 8 72 72",
			"FONTBOUNDINGBOX 8 8 0 0",
			"STARTPROPERTIES 3",
			"FAMILY_NAME \"Lime Bitmap Test\"",
			"FONT_ASCENT 8",
			"FONT_DESCENT 0",
			"ENDPROPERTIES",
			"CHARS 1",
			"STARTCHAR A",
			"ENCODING 65",
			"SWIDTH 500 0",
			"DWIDTH 8 0",
			"BBX 8 8 0 0",
			"BITMAP"
		].concat(rows).concat(["ENDCHAR", "ENDFONT", ""]).join("\n");

		var expected = [];
		for (row in rows)
		{
			var bits = Std.parseInt("0x" + row);
			expected.push([for (x in 0...8) (bits & (0x80 >> x)) != 0 ? "#" : "."].join(""));
		}

		var font = Font.fromBytes(lime.utils.Bytes.ofString(bdf));
		Assert.notNull(font, "the BDF font did not open");
		if (font == null) return;

		var glyph = font.getGlyph("A");

		// Twice, as the bytes past the bitmap changed from one render to the next
		for (i in 0...2)
		{
			var image = font.renderGlyphWithLoadFlags(glyph, 8, 72);
			Assert.equals(expected.join("\n"), describeAlpha(image), "renderGlyphWithLoadFlags()");
		}

		var images = font.renderGlyphs([glyph], 8);
		Assert.equals(expected.join("\n"), describeAlpha(images != null ? images.get(glyph) : null), "renderGlyphs()");
	}

	/** Each pixel as # where it is covered and . where it isn't, a line a row **/
	private static function describeAlpha(image:lime.graphics.Image):String
	{
		if (image == null) return "null";

		// renderGlyph() gives RGBA images of their own, renderGlyphs() 8-bit
		// coverage within one buffer
		var buffer = image.buffer;
		var lines = [];
		for (y in 0...image.height)
		{
			var line = "";
			for (x in 0...image.width)
			{
				var pixel = (image.offsetY + y) * buffer.width + image.offsetX + x;
				var coverage = buffer.bitsPerPixel == 8 ? buffer.data[pixel] : buffer.data[pixel * 4 + 3];
				line += coverage > 127 ? "#" : ".";
			}
			lines.push(line);
		}
		return lines.join("\n");
	}

	// Lime 8.3 subclasses override renderGlyph(glyph, fontSize) and decompose(),
	// as OverridingFont does, so a parameter added to either would stop them
	// compiling
	public function testRenderGlyphRendersAt96DPIAsBefore():Void
	{
		var font = new OverridingFont();
		@:privateAccess font.__fromFile(PATH);
		var glyph = font.getGlyphs("H")[0];

		var image = font.renderGlyph(glyph, 32);
		var at96 = font.renderGlyphWithLoadFlags(glyph, 32, 96);
		Assert.notNull(image);
		Assert.notNull(at96);
		if (image == null || at96 == null) return;

		Assert.equals(1, font.rendered);
		Assert.equals(at96.width + "x" + at96.height, image.width + "x" + image.height);
		Assert.isTrue(at96.buffer.data.toBytes().compare(image.buffer.data.toBytes()) == 0, "renderGlyph() and renderGlyphWithLoadFlags() at 96 DPI differ");
	}

	public function testACopyHasEveryMetricAndSetting():Void
	{
		// OpenFL's fonts are copies of the ones Lime loads
		var font = Font.fromFile(PATH);
		font.stemDarkening = true;
		font.stemDarkeningParameters = [500, 400, 1000, 275, 1667, 275, 2333, 0];
		Assert.isTrue(font.strikethroughPosition > 0 && font.strikethroughThickness > 0);

		var copy = new Font();
		@:privateAccess copy.__copyFrom(font);

		for (field in ["name", "ascender", "descender", "height", "numGlyphs", "unitsPerEM", "underlinePosition", "underlineThickness",
			"strikethroughPosition", "strikethroughThickness", "isBold", "isItalic", "stemDarkening"])
		{
			Assert.equals(Reflect.getProperty(font, field), Reflect.getProperty(copy, field), field + " was not copied");
		}
		Assert.same(font.stemDarkeningParameters, copy.stemDarkeningParameters);

		var plain = new Font();
		@:privateAccess plain.__copyFrom(Font.fromFile(PATH));
		Assert.isFalse(plain.stemDarkening == true);
		Assert.isNull(plain.stemDarkeningParameters);
	}

	public function testAFontWithoutDataHasNoGlyphs():Void
	{
		// Each of these threw an access violation on HashLink, and getGlyph(null) ended the application on Neko
		var empty = new Font();
		Assert.equals(0, (empty.getGlyph("a") : Int));
		Assert.equals(0, empty.getGlyphs("ab").length);
		Assert.isNull(empty.getGlyphMetrics(cast 34));
		Assert.isNull(empty.renderGlyph(cast 34, 20));
		Assert.isNull(empty.renderGlyphs([cast 34], 20));

		var font = Font.fromFile(PATH);
		Assert.equals(0, (font.getGlyph(null) : Int));
		Assert.equals(0, (font.getGlyph("") : Int));
		Assert.equals(0, font.getGlyphs("").length);
		Assert.isNull(font.renderGlyphs(null, 20));
	}

	public function testAGlyphTheFontDoesNotHaveHasNoMetrics():Void
	{
		var font = Font.fromFile(PATH);
		Assert.isNull(font.getGlyphMetrics(cast font.numGlyphs));
		Assert.isNull(font.getGlyphMetrics(cast -1));
		Assert.isNull(font.renderGlyph(cast font.numGlyphs, 20));
		Assert.notNull(font.getGlyphMetrics(cast font.numGlyphs - 1));
	}

	public function testNoFontIsGivenForNoData():Void
	{
		Assert.isNull(Font.fromBytes(null));
		Assert.isNull(Font.fromBytes(haxe.io.Bytes.alloc(0)));
		Assert.isNull(Font.fromBytes(haxe.io.Bytes.ofString("not a font")));
		Assert.isNull(Font.fromFile(null));
		Assert.isNull(Font.fromFile(""));
		Assert.isNull(Font.fromFile("assets/missing.ttf"));
		Assert.isNull(Font.fromFile(PATH, 5), "a font the file does not have was given");
		Assert.isNull(Font.fromSystem(null));
		Assert.isNull(Font.fromSystem(""));
		Assert.isNull(Font.fromSystemFallback(null));
		Assert.isNull(Font.fromSystemFallback(""));
	}

	public function testStemDarkeningParametersAreEightNumbers():Void
	{
		var font = Font.fromFile(PATH);
		for (parameters in [null, [], [500, 400]])
		{
			var threw = false;
			try
			{
				font.stemDarkeningParameters = parameters;
			}
			catch (e:Dynamic)
			{
				threw = true;
			}
			Assert.isTrue(threw, parameters + " was taken");
			Assert.isNull(font.stemDarkeningParameters);
		}
	}

	public function testDecomposeUnhintedGivesTheSameGlyphs():Void
	{
		var font = new OverridingFont();
		@:privateAccess font.__fromFile(PATH);

		var hinted = font.decompose();
		var unhinted = font.decomposeUnhinted();
		Assert.notNull(hinted);
		Assert.notNull(unhinted);
		if (hinted == null || unhinted == null) return;

		Assert.equals(1, font.decomposed);
		Assert.equals(hinted.family_name, unhinted.family_name);
		// HashLink gives glyphs as a native array, not an Array, so they are counted by num_glyphs
		Assert.equals(hinted.num_glyphs, unhinted.num_glyphs);
		Assert.isTrue(unhinted.num_glyphs > 0);

		// The name and count are the same hinted or not, so a decomposeUnhinted() that gave the hinted outlines passed
		// (#2682). The autohinter moves the points of curved glyphs, so the two give different points for them
		var moved = [];
		for (char in ["O", "S"])
		{
			var before = glyphPoints(hinted, char.charCodeAt(0));
			var after = glyphPoints(unhinted, char.charCodeAt(0));
			Assert.isTrue(before != null && before.length > 0, "decompose() gave no points for " + char);
			if (before != after) moved.push(char);
		}
		Assert.isTrue(moved.length > 0, "decompose() and decomposeUnhinted() gave the same points for O and S, as both hinted would");
	}

	/** The points of the glyph for `charCode` in decomposed data, which HashLink gives as native arrays **/
	private static function glyphPoints(data:lime.text.Font.NativeFontData, charCode:Int):String
	{
		#if hl
		// Read untyped, as the field is declared an Array, which the native array can't be cast to
		var glyphs:hl.NativeArray<Dynamic> = Reflect.field(data, "glyphs");
		for (i in 0...glyphs.length)
		{
			var glyph:Dynamic = glyphs[i];
			if (glyph.char_code == charCode)
			{
				var points:hl.NativeArray<Int> = glyph.points;
				return [for (j in 0...points.length) points[j]].join(",");
			}
		}
		#else
		for (glyph in data.glyphs)
		{
			if (glyph.char_code == charCode) return glyph.points.join(",");
		}
		#end
		return null;
	}
	#end

	#if (js && html5)
	// On HTML5, loadFromName() loads a web font through the CSS Font Loading API wherever the browser
	// has it, Safari included, rather than measuring text in it every 50 ms for up to 3 seconds (#1125).
	// The test page declares the font in assets/mono.ttf as 'Lime Samples Mono Regular'.

	@:timeout(5000)
	public function testSafariLoadsWebFontsThroughTheFontLoadingAPI(async:utest.Async):Void
	{
		var page = new WebFontPage(SAFARI);

		Font.loadFromName(WEB_FONT).onComplete(function(font)
		{
			page.restore();

			Assert.equals(WEB_FONT, font.name);
			Assert.equals(1, page.loads.length, "calls to document.fonts.load(): " + page.loads.join(", "));
			Assert.isTrue(page.loads.length > 0 && page.loads[0].indexOf(WEB_FONT) > -1, "loaded " + page.loads.join(", "));
			// Loaded, so text can be drawn in it now
			var faces = [];
			(untyped js.Browser.document).fonts.forEach(function(face:Dynamic)
			{
				if (StringTools.replace(face.family, "\"", "") == WEB_FONT) faces.push(face.status);
			});
			Assert.isTrue(faces.length > 0 && faces.indexOf("loaded") > -1, "the font's faces are " + faces.join(", ") + ", not loaded");
			async.done();
		}).onError(function(error)
		{
			page.restore();
			Assert.fail("loading failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testAnIOSWebViewLoadsWebFontsThroughTheFontLoadingAPI(async:utest.Async):Void
	{
		var page = new WebFontPage(IOS_WEB_VIEW);

		Font.loadFromName(WEB_FONT).onComplete(function(font)
		{
			page.restore();

			Assert.equals(1, page.loads.length, "calls to document.fonts.load(): " + page.loads.join(", "));
			async.done();
		}).onError(function(error)
		{
			page.restore();
			Assert.fail("loading failed: " + error);
			async.done();
		});
	}

	@:timeout(5000)
	public function testAMissingWebFontDoesNotKeepSafariWaiting(async:utest.Async):Void
	{
		// The font loading API says at once that no font of that name is declared, where measuring
		// text in it would wait out its three seconds
		var page = new WebFontPage(SAFARI);
		var started = haxe.Timer.stamp();

		Font.loadFromName("Lime Test No Such Font").onComplete(function(font)
		{
			var elapsed = haxe.Timer.stamp() - started;
			page.restore();

			Assert.equals("Lime Test No Such Font", font.name);
			Assert.isTrue(elapsed < 1, "took " + Math.round(elapsed * 1000) + " ms");
			async.done();
		}).onError(function(error)
		{
			page.restore();
			Assert.fail("loading failed: " + error);
			async.done();
		});
	}

	@:timeout(10000)
	public function testWithoutTheFontLoadingAPIWebFontsStillLoad(async:utest.Async):Void
	{
		// A browser without document.fonts measures text in the font instead
		var page = new WebFontPage(null, false);

		Font.loadFromName(WEB_FONT).onComplete(function(font)
		{
			page.restore();

			Assert.equals(WEB_FONT, font.name);
			async.done();
		}).onError(function(error)
		{
			page.restore();
			Assert.fail("loading failed: " + error);
			async.done();
		});
	}

	private static inline var WEB_FONT = "Lime Samples Mono Regular";
	private static inline var SAFARI = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15";
	private static inline var IOS_WEB_VIEW = "Mozilla/5.0 (iPhone; CPU iPhone OS 12_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148";
	#end
}

#if (js && html5)
/**
	The page as another browser shows it: `navigator.userAgent` reads `userAgent` when one is
	given, and `document.fonts` is gone when `fontLoadingAPI` is false. Otherwise each call to
	`document.fonts.load()` is noted in `loads` and goes on to the browser's own. `restore()`
	puts the page back as it was.
**/
private class WebFontPage
{
	public var loads(default, null):Array<String> = [];

	public function new(userAgent:String, fontLoadingAPI:Bool = true)
	{
		if (userAgent != null)
		{
			js.lib.Object.defineProperty(js.Browser.navigator, "userAgent", {configurable: true, get: function() return userAgent});
		}

		var document:Dynamic = js.Browser.document;

		if (!fontLoadingAPI)
		{
			js.lib.Object.defineProperty(document, "fonts", {configurable: true, value: null});
		}
		else
		{
			var fonts:Dynamic = document.fonts;
			var load:Dynamic = fonts.load;
			fonts.load = function(font:String, ?text:String):Dynamic
			{
				loads.push(font);
				return load.call(fonts, font, text);
			};
		}
	}

	public function restore():Void
	{
		js.Syntax.delete(js.Browser.navigator, "userAgent");
		js.Syntax.delete(js.Browser.document, "fonts");
		js.Syntax.delete((untyped js.Browser.document).fonts, "load");
	}
}
#end

#if (lime_cffi && !macro)
private class OverridingFont extends Font
{
	public var decomposed:Int = 0;
	public var rendered:Int = 0;

	override public function decompose():lime.text.Font.NativeFontData
	{
		decomposed++;
		return super.decompose();
	}

	override public function renderGlyph(glyph:lime.text.Glyph, fontSize:Int):lime.graphics.Image
	{
		rendered++;
		return super.renderGlyph(glyph, fontSize);
	}
}
#end
