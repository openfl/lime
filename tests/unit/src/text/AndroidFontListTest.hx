package text;

#if (sys && !macro)
import lime._internal.text.AndroidFontList;
import lime.text.Font;
#end
import utest.Assert;
import utest.Test;

/**
	Android lists its fonts in /system/etc/fonts.xml, which Lime reads for `Font.fromSystem()` and
	`Font.fromSystemFallback()` there. These read a list of the same form with the test fonts in it, so they run
	on every native target.
**/
class AndroidFontListTest extends Test
{
	#if (sys && !macro)
	private static inline var XML = '<?xml version="1.0" encoding="utf-8"?>
<familyset version="23">
	<family name="sans-serif">
		<font weight="300" style="normal">light.ttf</font>
		<font weight="400" style="normal">mono.ttf
			<axis tag="wght" stylevalue="400" />
		</font>
		<font weight="400" style="italic">italic.ttf</font>
		<font weight="700" style="normal">mono-kern.ttf</font>
	</family>
	<alias name="sans-serif-light" to="sans-serif" weight="300" />
	<alias name="arial" to="sans-serif" />
	<alias name="nowhere" to="missing-family" />
	<family name="serif">
		<font weight="400" style="normal">serif.ttf</font>
	</family>
	<!-- fallback fonts -->
	<family lang="und-Zsye">
		<font weight="400" style="normal">emoji.ttf</font>
	</family>
	<family lang="zh-Hans">
		<font weight="400" style="normal" index="2">cjk.ttc</font>
	</family>
	<family lang="zh-Hant zh-Bopo">
		<font weight="400" style="normal" index="3">cjk.ttc</font>
	</family>
	<family lang="ja">
		<font weight="400" style="normal" index="0">cjk.ttc</font>
	</family>
	<family lang="ko">
		<font weight="400" style="normal" index="1">cjk.ttc</font>
	</family>
	<family>
		<font weight="400" style="normal">variable.ttf</font>
	</family>
</familyset>';

	private var list:AndroidFontList;
	#end

	public function new()
	{
		super();
	}

	#if (sys && !macro)
	public function setup():Void
	{
		list = AndroidFontList.parse(XML, "assets");
	}

	public function testAFamilyGivesItsFaceClosestToTheStyle():Void
	{
		Assert.equals("assets/mono.ttf", path(list.find("sans-serif", false, false)));
		Assert.equals("assets/mono-kern.ttf", path(list.find("sans-serif", true, false)));
		Assert.equals("assets/italic.ttf", path(list.find("Sans-Serif", false, true)));
		// No bold italic face, so the closest weight in italic
		Assert.equals("assets/italic.ttf", path(list.find("sans-serif", true, true)));
		Assert.equals("assets/serif.ttf", path(list.find("serif", true, false)));
	}

	public function testAnAliasGivesItsFamilyAtItsWeight():Void
	{
		Assert.equals("assets/mono.ttf", path(list.find("Arial", false, false)));
		Assert.equals("assets/light.ttf", path(list.find("sans-serif-light", false, false)));
		Assert.isNull(list.find("nowhere", false, false));
		Assert.isNull(list.find("not-a-family", false, false));
	}

	public function testAFaceOfACollectionKeepsItsIndex():Void
	{
		var font = list.findFallback(null, false, false, "ko", function(font) return StringTools.endsWith(font.path, "cjk.ttc"));
		Assert.equals("assets/cjk.ttc", path(font));
		Assert.equals(1, font != null ? font.index : -1);
	}

	public function testTheFallbackForTheLanguageComesFirst():Void
	{
		var cjk = function(font:AndroidFont) return StringTools.endsWith(font.path, "cjk.ttc");

		Assert.equals(0, index(list.findFallback("sans-serif", false, false, "ja-JP", cjk)));
		Assert.equals(1, index(list.findFallback("sans-serif", false, false, "ko", cjk)));
		Assert.equals(2, index(list.findFallback("sans-serif", false, false, "zh-Hans-CN", cjk)));
		Assert.equals(3, index(list.findFallback("sans-serif", false, false, "zh-Hant-TW", cjk)));
		// A region names no script, so the first Chinese family serves it
		Assert.equals(2, index(list.findFallback("sans-serif", false, false, "zh_CN", cjk)));
		// Otherwise the fallback families are taken in the order they are listed
		Assert.equals(2, index(list.findFallback("sans-serif", false, false, "fr", cjk)));
	}

	public function testTheFamilyAskedForComesBeforeTheFallbacks():Void
	{
		var any = function(font:AndroidFont) return true;

		Assert.equals("assets/serif.ttf", path(list.findFallback("serif", false, false, "ja", any)));
		// With no family, the default one
		Assert.equals("assets/mono.ttf", path(list.findFallback(null, false, false, "ja", any)));
		Assert.isNull(list.findFallback("serif", false, false, null, function(font) return false));
	}

	public function testTheFallbackIsTheFirstFontWithTheCharacter():Void
	{
		// Of the files in the list, only the test fonts are there, and the variable one is the first fallback with an H
		var font = list.findFallback("serif", false, false, null, function(candidate)
		{
			// By its full path, as iOS keeps the assets in a folder of the bundle
			var loaded = sys.FileSystem.exists(candidate.path) ? Font.fromFile(sys.FileSystem.fullPath(candidate.path), candidate.index) : null;
			return loaded != null && loaded.getGlyph("H") != 0;
		});

		Assert.equals("assets/variable.ttf", path(font));
	}

	public function testTheNamesAreTheFamiliesAndAliases():Void
	{
		var names = list.getNames();
		names.sort(Reflect.compare);
		Assert.same(["arial", "sans-serif", "sans-serif-light", "serif"], names);
	}

	public function testTheFirstOfTwoFontsAsCloseIsChosen():Void
	{
		// Android lists the serif faces of a fallback family after its sans-serif ones, with nothing else to tell
		// them apart
		var list = AndroidFontList.parse('<familyset>
	<family lang="zh-Hans">
		<font weight="400" style="normal" index="2">NotoSansCJK-Regular.ttc</font>
		<font weight="400" style="normal" index="2" fallbackFor="serif">NotoSerifCJK-Regular.ttc</font>
	</family>
</familyset>', "fonts");
		var any = function(font:AndroidFont) return true;

		Assert.equals("fonts/NotoSansCJK-Regular.ttc", path(list.findFallback(null, false, false, "zh-Hans", any)));
		Assert.equals("fonts/NotoSansCJK-Regular.ttc", path(list.findFallback(null, true, false, "zh-Hans", any)));
	}

	public function testABoldFallbackIsTheFamilysBoldFace():Void
	{
		var list = AndroidFontList.parse('<familyset>
	<family lang="und-Thai">
		<font weight="400" style="normal">Thai-Regular.ttf</font>
		<font weight="700" style="normal">Thai-Bold.ttf</font>
	</family>
</familyset>', "fonts");
		var any = function(font:AndroidFont) return true;

		Assert.equals("fonts/Thai-Regular.ttf", path(list.findFallback("missing", false, false, "th", any)));
		Assert.equals("fonts/Thai-Bold.ttf", path(list.findFallback("missing", true, false, "th", any)));
	}

	public function testEntriesWithoutWhatTheyNeedAreLeftOut():Void
	{
		var list = AndroidFontList.parse('<familyset>
	<family name="empty"></family>
	<family name="no-file"><font weight="400" style="normal"></font><font weight="700"><axis tag="wght" stylevalue="700" /></font></family>
	<family name="plain"><font><![CDATA[plain.ttf]]></font></family>
	<alias name="no-family" />
	<alias to="plain" weight="700" />
	<alias name="other" to="plain" />
</familyset>', "fonts");

		Assert.equals(1, list.families.length);
		Assert.isNull(list.find("empty", false, false));
		Assert.isNull(list.find("no-file", false, false));

		var font = list.find("other", false, false);
		Assert.equals("fonts/plain.ttf", path(font));
		// A font that names none of these has these
		Assert.equals(0, index(font));
		Assert.equals(400, font != null ? font.weight : -1);
		Assert.isFalse(font != null && font.italic);

		var names = list.getNames();
		names.sort(Reflect.compare);
		Assert.same(["other", "plain"], names);
	}

	public function testAFamilySpeaksItsLanguagesInTheirScripts():Void
	{
		Assert.isTrue(speaks("zh-Hant zh-Bopo", "zh-Bopo"));
		Assert.isTrue(speaks("zh-Hant,zh-Bopo", "zh_Hant_HK"));
		Assert.isFalse(speaks("zh-Hant zh-Bopo", "zh-Hans"));
		Assert.isTrue(speaks("en-US", "en-Latn-US"));
		Assert.isFalse(speaks("ja", "jam"));
		// For emoji and symbols, whatever the language
		Assert.isFalse(speaks("und-Zsye", "und"));
		Assert.isFalse(speaks("ja", ""));
		Assert.isFalse(speaks("ja", null));
		Assert.isFalse(speaks(null, "ja"));
		Assert.isFalse(speaks("", "ja"));
	}

	public function testABrokenListHasNoFonts():Void
	{
		var broken = AndroidFontList.parse("<familyset><family name=", "assets");
		Assert.equals(0, broken.families.length);
		Assert.isNull(broken.find("sans-serif", false, false));
	}

	private static function speaks(languages:String, language:String):Bool
	{
		return new AndroidFontFamily(null, languages).speaks(language);
	}

	private static function path(font:AndroidFont):String
	{
		return font != null ? font.path : null;
	}

	private static function index(font:AndroidFont):Int
	{
		return font != null ? font.index : -1;
	}
	#end
}
