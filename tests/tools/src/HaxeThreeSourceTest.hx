import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What Haxe 3 needs of Lime's Haxe sources. CI builds the samples with Haxe 3.4.7, but only once the native libraries
	are built, and only the classes the samples use are compiled there, so the sources are read here.

	Code is read without its comments and strings, as `ScriptableSourceTest` reads it.
**/
@:access(ScriptableSourceTest)
class HaxeThreeSourceTest extends Test
{
	public function new()
	{
		super();
	}

	// Haxe 3 reads a condition in parentheses, or after "!", as identifiers and operators, and stops at the dot of a
	// define such as target.threaded, which only Haxe 4 has. AudioBuffer's #if (target.threaded && lime_cffi && !macro)
	// stopped every sample built with Haxe 3.4.7, and UTF8String's #if !(haxe4 && target.unicode) stopped any Haxe 3
	// build that compiled it. Asked alone, as #if target.threaded, the define parses there and is false
	public function testNoConditionAsksADottedDefineWhereHaxe3CantParseIt():Void
	{
		var root = Path.combine(LimeRepo.path(), "src");
		var found = [];

		for (file in ScriptableSourceTest.haxeFiles(root))
		{
			for (condition in conditionsHaxe3CantParse(ScriptableSourceTest.code(File.getContent(file))))
			{
				found.push(file.substr(root.length + 1) + ":" + condition);
			}
		}

		Assert.equals("", found.join(", "), "Haxe 3 can't parse these conditions: " + found.join(", "));
	}

	// The check finds what it is meant to: a dotted define in parentheses or after "!", and not one asked alone, a
	// version number, code after the condition, or a condition in a comment or a string
	public function testTheCheckFindsADottedDefineOnlyWhereHaxe3CantParseIt():Void
	{
		var source = ScriptableSourceTest.code("
			#if (target.threaded && lime_cffi && !macro)
			#elseif !(haxe4 && target.unicode)
			#elseif !target.sys
			#end
			#if target.threaded
			#elseif (haxe_ver >= 4.2)
			#end
			var name = #if (!doc_gen || lime_cffi) CFFI.stringValue(data.name) #else cast data.name #end;
			// #if (haxe_ver >= 4.2 && target.threaded)
			var text = \"#if (target.threaded)\";
		");

		Assert.equals("2: (target.threaded && lime_cffi && !macro), 3: !(haxe4 && target.unicode), 4: !target.sys",
			conditionsHaxe3CantParse(source).join(", "));
	}

	// Each #if or #elseif condition in code that Haxe 3 can't parse, with its line
	private static function conditionsHaxe3CantParse(code:String):Array<String>
	{
		var found = [];
		var directive = ~/#(if|elseif)\b/;
		var dotted = ~/[A-Za-z_]\w*\.[A-Za-z_]/;
		var position = 0;
		var line = 1;
		var counted = 0;

		while (directive.matchSub(code, position))
		{
			var matched = directive.matchedPos();
			var start = matched.pos + matched.len;
			var i = skipSpaces(code, start);
			position = start;

			var negated = code.charCodeAt(i) == "!".code;
			if (negated) i = skipSpaces(code, i + 1);

			var end = i;
			if (code.charCodeAt(i) == "(".code)
			{
				// To the parenthesis that closes it
				var depth = 0;
				while (end < code.length)
				{
					var c = code.charCodeAt(end++);
					if (c == "(".code) depth++;
					else if (c == ")".code && --depth == 0) break;
				}
			}
			else
			{
				// A define asked alone parses on Haxe 3, unless "!" comes before it
				while (end < code.length && isNameChar(code.charCodeAt(end))) end++;
				if (!negated) continue;
			}

			var condition = StringTools.trim(code.substring(start, end));
			if (dotted.match(condition))
			{
				for (j in counted...matched.pos)
				{
					if (code.charCodeAt(j) == "\n".code) line++;
				}
				counted = matched.pos;
				found.push(line + ": " + condition);
			}
		}

		return found;
	}

	private static function skipSpaces(code:String, i:Int):Int
	{
		while (i < code.length && (code.charCodeAt(i) == " ".code || code.charCodeAt(i) == "\t".code)) i++;
		return i;
	}

	private static function isNameChar(c:Int):Bool
	{
		return (c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code) || (c >= "0".code && c <= "9".code) || c == "_".code
			|| c == ".".code;
	}
}
