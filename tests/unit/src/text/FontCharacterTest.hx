package text;

import lime.text.Font;
import lime.text.Glyph;
import utest.Assert;
import utest.Test;

/**
	`Font.getGlyph()` and `getGlyphs()` for characters of every UTF-8 length, which the HarfBuzz tests
	cover for HarfBuzz but nothing covered for `Font`'s own lookup. 8.4 fixed `Font` glyph lookups for
	characters beyond U+FFFF and for UTF-8 led by 0xE0, 0xED and 0xF0, and a string reaches the lookup
	as bytes on Neko and C++ and as UTF-16 on HashLink, so each target converts it its own way.

	`FontFixture.wideMonoBytes()` maps é, U+0800, €, U+D7FF, U+10000, U+1F600 and U+10FFFF onto glyphs
	of the monospaced font, numbers read from the cmap it writes rather than from Lime.
**/
class FontCharacterTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && sys && !macro)
	public function testGetGlyphFindsCharactersOfEveryUTF8Length():Void
	{
		var font = Font.fromBytes(FontFixture.wideMonoBytes());
		Assert.notNull(font);
		if (font == null) return;

		for (pair in wideCharacters())
		{
			Assert.equals(pair.glyph, (font.getGlyph(pair.character) : Int), "U+" + StringTools.hex(pair.code, 4));
		}
	}

	public function testGetGlyphsGivesOneGlyphForEachCharacter():Void
	{
		var font = Font.fromBytes(FontFixture.wideMonoBytes());
		Assert.notNull(font);
		if (font == null) return;

		var characters = wideCharacters();
		var text = "A" + [for (pair in characters) pair.character].join("") + "Z";
		var expected = [FontFixture.monoGlyph("A".code)].concat([for (pair in characters) pair.glyph]).concat([FontFixture.monoGlyph("Z".code)]);

		Assert.equals(expected.join(","), glyphString(font.getGlyphs(text)));
	}

	public function testGetGlyphsGivesGlyphZeroForACharacterTheFontLacksAndGoesOn():Void
	{
		// FreeType gives glyph 0, .notdef, for a character the cmap does not map, and the
		// characters after it are still looked up
		var font = Font.fromFile(FontFixture.MONO_PATH);
		Assert.notNull(font);
		if (font == null) return;

		var expected = [FontFixture.monoGlyph("A".code), 0, 0, FontFixture.monoGlyph("B".code)];
		Assert.equals(expected.join(","), glyphString(font.getGlyphs("Aé\u{1F600}B")));
	}

	public function testGetGlyphOfACharacterTheFontLacksIsGlyphZero():Void
	{
		var font = Font.fromFile(FontFixture.MONO_PATH);
		Assert.notNull(font);
		if (font == null) return;

		Assert.equals(0, (font.getGlyph("é") : Int));
		Assert.equals(0, (font.getGlyph("\u{1F600}") : Int));
	}

	private static function wideCharacters():Array<{code:Int, character:String, glyph:Int}>
	{
		// The characters as literals, which every target stores in its own encoding
		return [
			{code: 0xE9, character: "é", glyph: 70},
			{code: 0x800, character: "ࠀ", glyph: 35},
			{code: 0x20AC, character: "€", glyph: 38},
			{code: 0xD7FF, character: "퟿", glyph: 37},
			{code: 0x10000, character: "\u{10000}", glyph: 34},
			{code: 0x1F600, character: "\u{1F600}", glyph: 41},
			{code: 0x10FFFF, character: "\u{10FFFF}", glyph: 59}
		];
	}

	private static function glyphString(glyphs:Array<Glyph>):String
	{
		return glyphs == null ? "null" : [for (glyph in glyphs) (glyph : Int)].join(",");
	}
	#else
	public function testFontLookupsNeedTheNativeLibrary():Void
	{
		Assert.pass();
	}
	#end
}
