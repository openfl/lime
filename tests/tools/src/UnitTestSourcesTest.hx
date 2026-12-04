import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the unit tests in tests/unit/src must do to keep their results readable, read from their source.
**/
class UnitTestSourcesTest extends Test
{
	public function new()
	{
		super();
	}

	// utest prints an assertion's message only when it fails, so a test that can't run its body here and
	// passes with Assert.pass("why") alone leaves nothing in the log, and a run where it skipped looks
	// the same as one where it ran. Each skip traces why first, as most do (#2710)
	public function testEverySkipTracesWhyItSkipped():Void
	{
		var silent = [];

		for (file in sources(Path.combine(LimeRepo.path(), "tests/unit/src")))
		{
			var lines = File.getContent(file).split("\n");

			for (i in 0...lines.length)
			{
				if (!~/Assert\.pass\("/.match(lines[i])) continue;

				var before = lines.slice(Std.int(Math.max(0, i - 3)), i).join("\n");
				if (before.indexOf("trace(") == -1)
				{
					silent.push(StringTools.replace(file, Path.standardize(LimeRepo.path()) + "/", "") + ":" + (i + 1));
				}
			}
		}

		Fixture.assertSame([], silent);
	}

	private static function sources(directory:String, found:Array<String> = null):Array<String>
	{
		if (found == null) found = [];

		for (name in FileSystem.readDirectory(directory))
		{
			var path = Path.standardize(Path.combine(directory, name));

			if (FileSystem.isDirectory(path))
			{
				sources(path, found);
			}
			else if (StringTools.endsWith(name, ".hx"))
			{
				found.push(path);
			}
		}

		found.sort(Reflect.compare);
		return found;
	}
}
