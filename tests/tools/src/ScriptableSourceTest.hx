import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What `-D scriptable` builds need of Lime's Haxe sources. A scriptable build is a C++ application that lets cppia
	scripts call its compiled code. Haxe's C++ generator gives each function of a class that isn't private or
	`@:nativeGen` a cppia wrapper, which reads each argument from the script as an `Int`, a `Float`, a `String` or an
	object, and an object doesn't convert to a raw pointer, so a function that takes one stops the build on every
	target that compiles it. CI builds no target with `scriptable`, and WebAssembly only builds samples, so the sources
	are read here.

	Code is read without its comments and strings.
**/
class ScriptableSourceTest extends Test
{
	public function new()
	{
		super();
	}

	// NativeImageDataUtil's two helpers that took a RawPointer (#2744) and EmscriptenHTTPRequest's three fetch
	// callbacks that took a cpp.Star (#2786) each stopped a scriptable build. A function that takes a raw pointer is
	// extern inline, so it isn't generated, or in an extern, private or @:nativeGen class or an abstract, which get no
	// wrappers. Plain inline isn't enough, as Haxe still generates the function, and neither is @:unreflective, which
	// drops it from the table of script functions but leaves its wrapper. A cpp.Pointer converts from the wrapper's
	// object, and is allowed
	public function testNoGeneratedFunctionTakesARawPointer():Void
	{
		var root = Path.combine(LimeRepo.path(), "src");
		var found = [];

		for (file in haxeFiles(root))
		{
			var source = code(File.getContent(file));
			for (type in typesIn(source))
			{
				if (type.wrapped)
				{
					for (name in functionsTakingARawPointer(source, type.start, type.end))
					{
						found.push(file.substr(root.length + 1) + ": " + type.name + "." + name);
					}
				}
			}
		}

		Assert.equals("", found.join(", "),
			"A -D scriptable build doesn't compile the cppia wrappers of these functions, which take a raw pointer: " + found.join(", "));
	}

	// The check finds what it is meant to: the two forms that stopped scriptable builds, and none of the forms that build
	public function testTheCheckFindsARawPointerParameterOnlyWhereItIsWrapped():Void
	{
		var source = code("
			class Wrapped
			{
				@:keep private static function onFetch(fetch:cpp.Star<Fetch>):Void {}
				private static inline function address(fields:RawPointer<Int>):DataPointer { return 0; }
				private static extern inline function inlined(fields:RawPointer<Int>):DataPointer { return 0; }
				private static function typed(fetch:cpp.Pointer<Fetch>):Void { var local = function(p:cpp.Star<Fetch>) {}; }
				private static function text(value:String = \"cpp.Star<Int>\"):Void {}
			}
			private class Hidden
			{
				private static function onFetch(fetch:cpp.Star<Fetch>):Void {}
			}
			@:native(\"fetch\") extern class Native
			{
				public static function close(fetch:Star<Fetch>):Void;
			}
			@:nativeGen class Generated
			{
				public static function close(name:cpp.ConstCharStar):Void {}
			}
			abstract Address(Int)
			{
				public static function from(pointer:cpp.RawConstPointer<Int>):Address { return new Address(0); }
			}
		");

		var found = [];
		for (type in typesIn(source))
		{
			for (name in functionsTakingARawPointer(source, type.start, type.end))
			{
				found.push(type.name + "." + name + (type.wrapped ? "" : " (not wrapped)"));
			}
		}

		Assert.equals("Wrapped.onFetch, Wrapped.address, Hidden.onFetch (not wrapped), Native.close (not wrapped), Generated.close (not wrapped), "
			+ "Address.from (not wrapped)", found.join(", "));
	}

	private static function haxeFiles(folder:String):Array<String>
	{
		var files = [];
		for (name in FileSystem.readDirectory(folder))
		{
			var path = Path.combine(folder, name);
			if (FileSystem.isDirectory(path)) files = files.concat(haxeFiles(path));
			else if (StringTools.endsWith(name, ".hx")) files.push(path);
		}
		files.sort(Reflect.compare);
		return files;
	}

	// Comments, strings and regular expression literals become spaces, so their text is never read as code and every
	// offset stays where it was
	private static function code(source:String):String
	{
		var out = new StringBuf();
		var i = 0;
		var length = source.length;

		function blank(from:Int, to:Int):Void
		{
			for (j in from...to) out.addChar(source.charCodeAt(j) == "\n".code ? "\n".code : " ".code);
		}

		while (i < length)
		{
			var c = source.charCodeAt(i);
			var next = i + 1 < length ? source.charCodeAt(i + 1) : -1;

			if (c == "/".code && next == "/".code)
			{
				var end = source.indexOf("\n", i);
				if (end == -1) end = length;
				blank(i, end);
				i = end;
			}
			else if (c == "/".code && next == "*".code)
			{
				var end = source.indexOf("*/", i + 2);
				end = end == -1 ? length : end + 2;
				blank(i, end);
				i = end;
			}
			else if (c == "\"".code || c == "'".code || (c == "~".code && next == "/".code))
			{
				var quote = c == "~".code ? "/".code : c;
				var j = c == "~".code ? i + 2 : i + 1;
				while (j < length && source.charCodeAt(j) != quote)
				{
					if (source.charCodeAt(j) == "\\".code) j++;
					j++;
				}
				j = j < length ? j + 1 : length;
				out.addChar(c);
				blank(i + 1, j);
				i = j;
			}
			else
			{
				out.addChar(c);
				i++;
			}
		}

		return out.toString();
	}

	// Each class, interface or abstract, with the span of its body, and whether Haxe writes cppia wrappers for its
	// functions: not for an extern, private or @:nativeGen class, nor for an abstract, whose functions Haxe puts in a
	// private class of its own
	private static function typesIn(source:String):Array<{name:String, start:Int, end:Int, wrapped:Bool}>
	{
		var types = [];
		var header = ~/(^|[;{}\s])((?:(?:@:?[\w.]+(?:\([^)]*\))?|private|extern|final)\s+)*)(abstract\s+class|enum\s+abstract|class|interface|abstract)\s+(\w+)/;
		var position = 0;

		while (header.matchSub(source, position))
		{
			var matched = header.matchedPos();
			var open = source.indexOf("{", matched.pos + matched.len);
			if (open == -1) break;

			var depth = 0;
			var close = open;
			while (close < source.length)
			{
				var c = source.charCodeAt(close);
				if (c == "{".code) depth++;
				else if (c == "}".code && --depth == 0) break;
				close++;
			}

			var modifiers = header.matched(2);
			var keyword = header.matched(3);
			var wrapped = (keyword.indexOf("class") > -1 || keyword == "interface") && !~/\b(extern|private)\b|@:nativeGen\b/.match(modifiers);
			types.push({name: header.matched(4), start: open + 1, end: close, wrapped: wrapped});
			position = close;
		}

		return types;
	}

	// The names of the functions declared in a type's body, not in a function of it, with a parameter whose type is a
	// raw pointer, leaving out extern ones, which aren't generated
	private static function functionsTakingARawPointer(source:String, start:Int, end:Int):Array<String>
	{
		var names = [];
		var declaration = ~/function\s+(\w+)\s*(<[^(]*>)?\s*\(/;
		var rawPointer = ~/(^|[^\w.])(cpp\.)?(Star|RawPointer|RawConstPointer|ConstStar|ConstCharStar)\b/;
		var position = start;
		var depth = 0;
		var counted = start;

		while (position < end && declaration.matchSub(source, position, end - position))
		{
			var matched = declaration.matchedPos();
			position = matched.pos + matched.len;

			// Braces from the body's start, so a function declared inside another is left out
			for (i in counted...matched.pos)
			{
				var c = source.charCodeAt(i);
				if (c == "{".code) depth++;
				else if (c == "}".code) depth--;
			}
			counted = matched.pos;
			if (depth != 0) continue;

			// The parameters, to the parenthesis that closes them
			var parentheses = 1;
			var close = position;
			while (close < end && parentheses > 0)
			{
				var c = source.charCodeAt(close);
				if (c == "(".code) parentheses++;
				else if (c == ")".code) parentheses--;
				close++;
			}
			var parameters = source.substring(position, close - 1);

			// The modifiers and metadata since the declaration before it
			var before = matched.pos - 1;
			while (before >= start && ";{}".indexOf(source.charAt(before)) == -1) before--;
			var modifiers = source.substring(before + 1, matched.pos);

			if (!~/\bextern\b|@:extern\b/.match(modifiers) && rawPointer.match(parameters)) names.push(declaration.matched(1));
		}

		return names;
	}
}
