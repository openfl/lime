import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;
import utils.BuildEnvironment;

/**
	Lime 9 needs Haxe 4.3.7, so a condition on an older Haxe has one answer, and the code it leaves out is never
	compiled. 8.4 had 455 of them. They are easy to bring back with code written for 8.x, so the sources are read here.

	Code is read without its comments and strings, as `ScriptableSourceTest` reads it.
**/
@:access(ScriptableSourceTest)
class HaxeVersionSourceTest extends Test
{
	public function new()
	{
		super();
	}

	public function testNoConditionAsksForAHaxeOlderThanTheMinimum():Void
	{
		var found = [];

		for (folder in ["src", "tools", "externs", "templates/haxe"])
		{
			var root = Path.combine(LimeRepo.path(), folder);

			for (file in ScriptableSourceTest.haxeFiles(root))
			{
				for (condition in settledConditions(ScriptableSourceTest.code(File.getContent(file))))
				{
					found.push(folder + "/" + file.substr(root.length + 1) + ":" + condition);
				}
			}
		}

		Assert.equals("", found.join(", "), "Haxe " + BuildEnvironment.MINIMUM_HAXE + " settles these conditions: " + found.join(", "));
	}

	// The check finds what it is meant to, and not a version still to come, the minimum itself, another define
	// or a condition in a comment
	public function testTheCheckFindsOnlySettledConditions():Void
	{
		var source = ScriptableSourceTest.code("
			#if haxe4
			#elseif (cpp && !haxe3)
			#elseif (haxe_ver >= 4.2 && target.threaded)
			#elseif (haxe_ver < 4)
			#end
			#if (haxe_ver < 4.307)
			#elseif (haxe_ver >= 5)
			#elseif (haxe_ver >= 4.31)
			#elseif (haxe4_not_this || hl_ver)
			#end
			// #if haxe4
		");

		Assert.equals("2: haxe4, 3: haxe3, 4: haxe_ver >= 4.2, 5: haxe_ver < 4", settledConditions(source).join(", "));
	}

	// Each version an #if or #elseif asks for that every Haxe Lime builds with has, or is past, with its line
	private static function settledConditions(code:String):Array<String>
	{
		var found = [];
		var lines = code.split("\n");
		var directive = ~/#(if|elseif)\b(.*)/;
		var define = ~/(^|[^\w.])(haxe3|haxe4|haxe_2\d\d)(?![\w])/;
		var version = ~/(^|[^\w.])(haxe_ver\s*(?:>=|<=|==|!=|<|>)\s*(\d+(?:\.\d+)?))/;

		for (i in 0...lines.length)
		{
			if (!directive.match(lines[i])) continue;
			var condition = directive.matched(2);

			if (define.match(condition)) found.push((i + 1) + ": " + define.matched(2));
			if (version.match(condition) && Std.parseFloat(version.matched(3)) < 4.307) found.push((i + 1) + ": " + version.matched(2));
		}

		return found;
	}
}
