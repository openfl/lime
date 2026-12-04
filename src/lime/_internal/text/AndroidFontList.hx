package lime._internal.text;

import haxe.io.Path;

/**
	Android's installed fonts, as its `fonts.xml` lists them: families with a name, such as `sans-serif`, aliases of
	them, such as `arial`, and the families text falls back on, in order, some for a language. Android has no font
	service for applications before API level 29, so Lime reads the list itself.
**/
@:noCompletion @:dox(hide) class AndroidFontList
{
	public var aliases(default, null):Map<String, AndroidFontAlias>;
	public var families(default, null):Array<AndroidFontFamily>;

	public function new()
	{
		aliases = new Map();
		families = [];
	}

	/**
		Reads the list from the text of `fonts.xml`, with each font's file in `fontsDirectory`.
	**/
	public static function parse(xml:String, fontsDirectory:String):AndroidFontList
	{
		var list = new AndroidFontList();
		var root:Xml = null;

		try
		{
			root = Xml.parse(xml).firstElement();
		}
		catch (e:Dynamic) {}

		if (root == null) return list;

		for (element in root.elements())
		{
			switch (element.nodeName)
			{
				case "family":
					var name = element.get("name");
					var family = new AndroidFontFamily(name != null ? name.toLowerCase() : null, element.get("lang"));

					for (font in element.elementsNamed("font"))
					{
						// The file is the font's text, which can be followed by axis elements
						var file = null;

						for (child in font)
						{
							if (child.nodeType == Xml.PCData || child.nodeType == Xml.CData)
							{
								var value = StringTools.trim(child.nodeValue);

								if (value.length > 0)
								{
									file = value;
									break;
								}
							}
						}

						if (file == null) continue;

						var weight = font.exists("weight") ? Std.parseInt(font.get("weight")) : null;
						var index = font.exists("index") ? Std.parseInt(font.get("index")) : null;
						family.fonts.push(new AndroidFont(Path.join([fontsDirectory, file]), index != null ? index : 0, weight != null ? weight : 400,
							font.get("style") == "italic"));
					}

					if (family.fonts.length > 0) list.families.push(family);

				case "alias":
					var name = element.get("name");
					var to = element.get("to");

					if (name != null && to != null)
					{
						var weight = element.exists("weight") ? Std.parseInt(element.get("weight")) : null;
						list.aliases.set(name.toLowerCase(), new AndroidFontAlias(to.toLowerCase(), weight));
					}

				default:
			}
		}

		return list;
	}

	/**
		The font of the family or alias `name` closest to the weight and style asked for, or `null`.
	**/
	public function find(name:String, bold:Bool, italic:Bool):AndroidFont
	{
		if (name == null) return null;

		var key = name.toLowerCase();
		var weight = bold ? 700 : 400;
		var alias = aliases.get(key);

		if (alias != null)
		{
			key = alias.to;
			// An alias of a weight, as sans-serif-light is, keeps it unless bold is asked for
			if (alias.weight != null && !bold) weight = alias.weight;
		}

		var family = getFamily(key);
		return family != null ? family.choose(weight, italic) : null;
	}

	/**
		The first font, in the order Android falls back in, for which `covers` is true: the family `name` asked for,
		then the fallback families of `language`, then the other fallback families in the order they are listed.
	**/
	public function findFallback(name:String, bold:Bool, italic:Bool, language:String, covers:AndroidFont->Bool):AndroidFont
	{
		var weight = bold ? 700 : 400;
		var candidates = [];
		var named = find(name, bold, italic);
		if (named != null) candidates.push(named);

		var fallbacks = [for (family in families) if (family.name == null) family];

		for (family in fallbacks)
		{
			if (family.speaks(language)) candidates.push(family.choose(weight, italic));
		}

		for (family in fallbacks)
		{
			if (!family.speaks(language)) candidates.push(family.choose(weight, italic));
		}

		// Without a family asked for, the default one comes first, as Android's own text has it
		if (named == null && families.length > 0 && families[0].name != null)
		{
			candidates.unshift(families[0].choose(weight, italic));
		}

		for (font in candidates)
		{
			if (font != null && covers(font)) return font;
		}

		return null;
	}

	/**
		The names of the families and their aliases, which `find()` takes.
	**/
	public function getNames():Array<String>
	{
		var names = [];

		for (family in families)
		{
			if (family.name != null && names.indexOf(family.name) == -1) names.push(family.name);
		}

		for (name in aliases.keys())
		{
			if (names.indexOf(name) == -1 && getFamily(aliases.get(name).to) != null) names.push(name);
		}

		return names;
	}

	private function getFamily(name:String):AndroidFontFamily
	{
		for (family in families)
		{
			if (family.name == name) return family;
		}

		return null;
	}
}

@:noCompletion @:dox(hide) class AndroidFont
{
	public var index(default, null):Int;
	public var italic(default, null):Bool;
	public var path(default, null):String;
	public var weight(default, null):Int;

	public function new(path:String, index:Int, weight:Int, italic:Bool)
	{
		this.path = path;
		this.index = index;
		this.weight = weight;
		this.italic = italic;
	}
}

@:noCompletion @:dox(hide) class AndroidFontAlias
{
	public var to(default, null):String;
	public var weight(default, null):Null<Int>;

	public function new(to:String, weight:Null<Int>)
	{
		this.to = to;
		this.weight = weight;
	}
}

@:noCompletion @:dox(hide) class AndroidFontFamily
{
	public var fonts(default, null):Array<AndroidFont>;
	public var languages(default, null):Array<String>;
	public var name(default, null):String;

	public function new(name:String, lang:String)
	{
		this.name = name;
		fonts = [];
		languages = lang != null ? [for (tag in ~/[ ,]+/g.split(StringTools.trim(lang))) if (tag.length > 0) tag.toLowerCase()] : [];
	}

	public function choose(weight:Int, italic:Bool):AndroidFont
	{
		var best:AndroidFont = null;
		var bestDistance = 0;

		for (font in fonts)
		{
			var distance = Std.int(Math.abs(font.weight - weight)) + (font.italic != italic ? 1000 : 0);

			if (best == null || distance < bestDistance)
			{
				best = font;
				bestDistance = distance;
			}
		}

		return best;
	}

	// Whether the family is for the language, as "ja" is for a family of "ja" or "ja-Jpan", and "zh-Hant" for one
	// of "zh-Hant", but no language is for a family of "und-Zsye", which is for no language in particular
	public function speaks(language:String):Bool
	{
		if (language == null || language.length == 0) return false;

		var asked = language.toLowerCase().split("_").join("-");
		var askedParts = asked.split("-");
		var askedScript:String = null;

		for (i in 1...askedParts.length)
		{
			if (askedParts[i].length == 4) askedScript = askedParts[i];
		}

		for (tag in languages)
		{
			if (tag == asked) return true;

			var parts = tag.split("-");
			if (parts[0] == "und") continue;

			// Where both name a script, it has to be the same, as zh-Hans and zh-Hant differ
			if (parts[0] == askedParts[0] && (parts.length == 1 || parts[1].length != 4 || askedScript == null || parts[1] == askedScript)) return true;
		}

		return false;
	}
}
