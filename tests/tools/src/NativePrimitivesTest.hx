import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Test;

/**
	The primitives the native library registers, read from project/src, against what Lime's Haxe
	sources load. A primitive that is built and shipped in every lime.ndll and lime.hdll but that
	nothing loads can't be reached or tested, so a mistake in it goes unseen.
**/
class NativePrimitivesTest extends Test
{
	public function new()
	{
		super();
	}

	// Ten primitives and their HashLink twins were registered, and no @:cffi, CFFI.load, _loadPrime or
	// @:hlNative named them (#2680). Each registered primitive is loaded by something in src
	public function testEveryRegisteredPrimitiveIsLoaded():Void
	{
		var haxe = new StringBuf();
		for (file in files(Path.combine(LimeRepo.path(), "src"), ".hx"))
		{
			haxe.add(File.getContent(file));
			haxe.add("\n");
		}
		var sources = haxe.toString();

		var registered = new Map<String, Bool>();
		var prime = ~/DEFINE_PRIME[0-9]*v?\s*\(\s*(\w+)/;
		var hl = ~/DEFINE_HL_PRIM\s*\(\s*\w+\s*,\s*(\w+)/;

		for (file in files(Path.combine(LimeRepo.path(), "project/src"), ".cpp").concat(files(Path.combine(LimeRepo.path(), "project/src"), ".mm")))
		{
			var text = File.getContent(file);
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
			if (!new EReg("\\b" + name + "\\b", "").match(sources)) unloaded.push(name);
		}

		unloaded.sort(Reflect.compare);
		Fixture.assertSame([], unloaded);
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
