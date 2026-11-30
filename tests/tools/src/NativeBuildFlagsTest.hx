import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	How project/lib builds the libraries Lime draws and shapes text with, read from their build files, for
	what can't be seen from a run except as a race.
**/
class NativeBuildFlagsTest extends Test
{
	public function new()
	{
		super();
	}

	// With PIXMAN_NO_TLS, pixman's thread-local fast path cache is a plain static, which its own error text says
	// "will not work with multiple threads", so on Windows two threads drawing with Cairo shared it, and its
	// lookups reorder it without a lock (#2569)
	public function testPixmanKeepsItsFastPathCacheForEachThread():Void
	{
		var files = File.getContent(Path.combine(LimeRepo.path(), "project/lib/pixman-files.xml"));
		Assert.isTrue(files.indexOf("PIXMAN_NO_TLS") == -1, "pixman is built with PIXMAN_NO_TLS");
	}

	// With HB_NO_MT, HarfBuzz's mutexes do nothing and its atomics are plain reads and writes, so faces, fonts and
	// their reference counts aren't safe to use or collect across threads (#2603). Where the limit is kept and
	// documented on HB, HBFace and HBFont instead, this check goes
	public function testHarfBuzzIsBuiltThreadSafe():Void
	{
		var files = File.getContent(Path.combine(LimeRepo.path(), "project/lib/harfbuzz-files.xml"));
		Assert.isTrue(files.indexOf("HB_NO_MT") == -1, "HarfBuzz is built with HB_NO_MT");
	}
}
