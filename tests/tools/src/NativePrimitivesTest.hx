import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Test;

/**
	The primitives the native library registers, read from project/src, against what Lime's Haxe
	sources and templates load. A primitive that is built and shipped in every lime.ndll and lime.hdll
	but that nothing loads can't be reached or tested, so a mistake in it goes unseen.
**/
class NativePrimitivesTest extends Test
{
	/**
		Primitives kept for code outside Lime, which loads them by name with CFFI.load("lime", ...), as an
		Android extension may. Each is listed with who loads it. lime_jni_get_jobject and
		lime_cffi_set_finalizer are still to be decided with the maintainer, so they aren't listed yet.
	**/
	private static var KEPT = new Map<String, String>();

	public function new()
	{
		super();
	}

	// Ten primitives and their HashLink twins were registered, and no @:cffi, CFFI.load, _loadPrime or
	// @:hlNative named them (#2680). Each primitive the native library registers in code that is compiled is
	// loaded by something in src or templates, or kept for code outside Lime
	public function testEveryRegisteredPrimitiveIsLoaded():Void
	{
		var haxe = new StringBuf();
		for (folder in ["src", "templates"])
		{
			for (file in files(Path.combine(LimeRepo.path(), folder), ".hx"))
			{
				haxe.add(File.getContent(file));
				haxe.add("\n");
			}
		}
		var sources = haxe.toString();

		var registered = new Map<String, Bool>();
		var prime = ~/DEFINE_PRIME[0-9]*v?\s*\(\s*(\w+)/;
		var hl = ~/DEFINE_HL_PRIM\s*\(\s*\w+\s*,\s*(\w+)/;

		for (file in files(Path.combine(LimeRepo.path(), "project/src"), ".cpp").concat(files(Path.combine(LimeRepo.path(), "project/src"), ".mm")))
		{
			var text = compiled(File.getContent(file));
			for (pattern in [prime, hl])
			{
				var rest = text;
				while (pattern.match(rest))
				{
					registered.set(pattern.matched(1), true);
					rest = pattern.matchedRight();
				}
			}
		}

		var unloaded = [];
		for (name in registered.keys())
		{
			if (!KEPT.exists(name) && !new EReg("\\b" + name + "\\b", "").match(sources)) unloaded.push(name);
		}

		unloaded.sort(Reflect.compare);
		Fixture.assertSame([], unloaded);
	}

	/**
		The lines of a C++ source that are compiled: without lines that are only a comment, such as a
		registration commented out, and without what is under `#if 0`, up to its `#else` or `#endif`
	**/
	private static function compiled(text:String):String
	{
		var out = new StringBuf();
		var off = false;
		var depth = 0;

		for (line in text.split("\n"))
		{
			var trimmed = StringTools.trim(line);

			if (off)
			{
				if (~/^#\s*if/.match(trimmed)) depth++;
				else if (~/^#\s*endif/.match(trimmed))
				{
					if (depth == 0) off = false;
					else depth--;
				}
				else if (depth == 0 && ~/^#\s*(else|elif)/.match(trimmed)) off = false;
				continue;
			}

			if (~/^#\s*if\s+0\b/.match(trimmed))
			{
				off = true;
				depth = 0;
				continue;
			}

			if (StringTools.startsWith(trimmed, "//")) continue;

			out.add(line);
			out.add("\n");
		}

		return out.toString();
	}

	private static function files(directory:String, extension:String, found:Array<String> = null):Array<String>
	{
		if (found == null) found = [];
		if (!FileSystem.exists(directory)) return found;

		for (name in FileSystem.readDirectory(directory))
		{
			var path = Path.combine(directory, name);

			if (FileSystem.isDirectory(path))
			{
				files(path, extension, found);
			}
			else if (StringTools.endsWith(name, extension))
			{
				found.push(path);
			}
		}

		return found;
	}
}
