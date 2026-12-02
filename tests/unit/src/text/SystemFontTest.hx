package text;

import lime.text.Font;
import utest.Assert;
import utest.Test;

/**
	`Font.fromSystem()` loads an installed font by its family name, or Flash's device fonts `_sans`, `_serif` and
	`_typewriter` as the system's usual font of each kind. `Font.fromSystemFallback()` loads an installed font with
	the characters a font lacks, as the system chooses one, and `Font.getSystemFontNames()` lists the installed
	families. HTML5 and Flash draw device fonts by name themselves, so they find none.
**/
class SystemFontTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro)
	public function testAFaceOfACollectionIsLoadedByItsIndex():Void
	{
		// The fixture holds one face, so there is no second one to load
		// By its full path, as iOS keeps the assets in a folder of the bundle
		var path = sys.FileSystem.fullPath("assets/mono.ttf");
		Assert.notNull(Font.fromFile(path, 0));
		Assert.isNull(Font.fromFile(path, 1));
	}

	#if (windows || mac || ios || linux || android)
	public function testTheDeviceFontsAreInstalledFonts():Void
	{
		for (name in ["_sans", "_serif", "_typewriter"])
		{
			var font = Font.fromSystem(name);
			Assert.notNull(font, "there is no font for " + name);

			if (font != null)
			{
				Assert.isTrue(font.name != null && font.name.length > 0, name + " has no family name");
				Assert.notEquals(0, font.getGlyph("A"), name + " (" + font.name + ") has no glyph for A");
			}
		}
	}

	public function testBoldAndItalicChooseTheFamilysFaces():Void
	{
		var regular = Font.fromSystem("_sans");
		var bold = Font.fromSystem("_sans", true);
		var italic = Font.fromSystem("_sans", false, true);

		Assert.notNull(regular);
		Assert.notNull(bold);
		Assert.notNull(italic);

		if (regular != null && bold != null && italic != null)
		{
			Assert.isFalse(regular.isBold, regular.name + " regular is bold");
			Assert.isTrue(bold.isBold, bold.name + " bold is not bold");
			#if (windows || mac || ios)
			Assert.isTrue(italic.isItalic, italic.name + " italic is not italic");
			#else
			// The family's closest face where it has no italic one, as DejaVu Sans without fonts-dejavu-extra
			if (!italic.isItalic) trace(italic.name + " has no italic face here, so the regular one was given");
			#end
			// Font.name is the face's full name, as "Arial Bold" is
			Assert.isTrue(StringTools.startsWith(bold.name, regular.name), "the bold face is " + bold.name + ", not of " + regular.name);
		}
	}

	public function testAFamilyThatIsNotInstalledIsNotFound():Void
	{
		Assert.isNull(Font.fromSystem("Lime Test Family That Is Not Installed"));
	}

	public function testTheInstalledFamiliesAreListedInOrder():Void
	{
		var names = Font.getSystemFontNames();
		Assert.isTrue(names.length > 0, "no installed family was listed");

		for (i in 1...names.length)
		{
			Assert.isTrue(names[i - 1].toLowerCase() <= names[i].toLowerCase(), "\"" + names[i - 1] + "\" is listed before \"" + names[i] + "\"");
			Assert.notEquals(names[i - 1], names[i]);
		}

		// Each listed family is one fromSystem() finds
		var font = names.length > 0 ? Font.fromSystem(names[0]) : null;
		Assert.notNull(font, "\"" + names[0] + "\" is listed but not found");
	}

	public function testTextAFontLacksFallsBackOnAFontThatHasIt():Void
	{
		// Latin text stays in a font with Latin letters
		var latin = Font.fromSystemFallback("Lime", "_sans");
		Assert.notNull(latin);
		if (latin != null) Assert.notEquals(0, latin.getGlyph("L"));

		var japanese = Font.fromSystemFallback("日本語", "_sans", false, false, "ja");

		if (japanese != null)
		{
			Assert.notEquals(0, japanese.getGlyph("日"), japanese.name + " was chosen for 日 but has no glyph for it");
		}
		else
		{
			#if (windows || mac || ios)
			Assert.fail("no installed font was found for 日, which Windows, macOS and iOS have fonts for");
			#else
			// Linux and Android may have no font with Japanese characters
			trace("No installed font has Japanese characters, so falling back on one was not tested");
			Assert.pass();
			#end
		}
	}
	#end
	#end

	#if (js && html5)
	public function testTheWebHasNoInstalledFontsToLoad():Void
	{
		Assert.isNull(Font.fromSystem("_sans"));
		Assert.isNull(Font.fromSystemFallback("Lime"));
		Assert.equals(0, Font.getSystemFontNames().length);
	}
	#end
}
