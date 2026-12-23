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
		// The flag itself, not a comment or note that names it
		Assert.isFalse(~/<compilerflag[^>]*-DPIXMAN_NO_TLS/.match(files), "pixman is built with PIXMAN_NO_TLS");
	}

	// With HB_NO_MT, HarfBuzz's mutexes do nothing and its atomics are plain reads and writes, so faces, fonts and
	// their reference counts aren't safe to use or collect across threads (#2603). The issue also takes keeping the
	// limit and saying so on HB, HBFace and HBFont, which passes too
	public function testHarfBuzzIsBuiltThreadSafe():Void
	{
		var files = File.getContent(Path.combine(LimeRepo.path(), "project/lib/harfbuzz-files.xml"));
		var builtSingleThreaded = ~/<compilerflag[^>]*-DHB_NO_MT/.match(files);
		var documented = true;
		for (name in ["HB", "HBFace", "HBFont"])
		{
			var source = File.getContent(Path.combine(LimeRepo.path(), "src/lime/text/harfbuzz/" + name + ".hx"));
			var doc = source.substring(0, source.indexOf("class " + name) > -1 ? source.indexOf("class " + name) : source.indexOf("abstract " + name));
			if (!~/thread/i.match(doc)) documented = false;
		}
		Assert.isFalse(builtSingleThreaded && !documented, "HarfBuzz is built with HB_NO_MT, and HB, HBFace and HBFont don't say they aren't safe across threads");
	}

	// zlib-ng makes its own vld1q_u8_x4, vld1q_u16_x4 and vst1q_u16_x4 unless it is told the compiler has them. It
	// takes away those of Clang before 20 itself, but with a later one, as in NDK 29, the two clashed in ARMv7
	// builds (#2816). Each group of files has its own flags
	public function testZlibUsesTheNEONLoadsOfAndroidsCompiler():Void
	{
		var files = File.getContent(Path.combine(LimeRepo.path(), "project/lib/zlib-files.xml"));
		var sections = files.split('<section if="LIME_ZLIB_ARM32">');
		sections.shift();
		Assert.isTrue(sections.length > 0, "zlib-files.xml has no flags for 32-bit ARM");

		for (i in 0...sections.length)
		{
			var section = sections[i].substring(0, sections[i].indexOf("</section>"));
			Assert.isTrue(~/<compilerflag value="-DARM_NEON_HASLD4" if="android"/.match(section), "32-bit ARM section " + (i + 1) + " doesn't define ARM_NEON_HASLD4 for Android");
		}
	}
}
