import hxp.Path;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	What the 8.4.0 changelog says, as the notes a project upgrading reads to know what it has to change.
**/
class ChangelogTest extends Test
{
	public function new()
	{
		super();
	}

	// The 8.4.0 notes said "zlib to 1.3.2" where the native libraries build zlib-ng, whose compressed bytes differ, and
	// behaviour changes had a thin entry, one under Fixed, or none (#2678). Each is named, each behaviour change as a
	// "Changed" entry, and the Matroska fallback's limits and where the flat image primitives apply are said. Every
	// point missing is reported at once
	public function testThe840NotesNameEachChangeAProjectMeets():Void
	{
		var changelog = File.getContent(Path.combine(LimeRepo.path(), "CHANGELOG.md"));
		var start = changelog.indexOf("8.4.0 (");
		var end = changelog.indexOf("8.3.2 (");
		Assert.isTrue(start > -1 && end > start, "CHANGELOG.md has no 8.4.0 section before 8.3.2's");
		if (start == -1 || end <= start) return;

		var lines = changelog.substring(start, end).split("\n");
		var changed = [for (line in lines) if (StringTools.startsWith(StringTools.trim(line), "- Changed")) line];
		var videoDecoder = File.getContent(Path.combine(LimeRepo.path(), "src/lime/media/VideoDecoder.hx"));

		function inALine(from:Array<String>, all:Array<EReg>):Bool
		{
			for (line in from)
			{
				var every = true;
				for (pattern in all) if (!pattern.match(line)) every = false;
				if (every) return true;
			}
			return false;
		}

		var missing = [];
		if (!inALine(lines, [~/zlib-ng/, ~/compress|bytes|output/i])) missing.push("zlib-ng, and that compressed bytes differ from 8.3.2's");
		if (!inALine(changed, [~/concat/])) missing.push("ColorMatrix.concat() multiplying, under Changed");
		if (!inALine(changed, [~/getPixels/])) missing.push("Image.getPixels() giving only the part inside the image, under Changed");
		if (!inALine(changed, [~/createPerspective/])) missing.push("Matrix4.createPerspective() taking degrees, under Changed");
		if (!inALine(changed, [~/BackgroundWorker/])) missing.push("BackgroundWorker delivering every message a frame, under Changed");
		if (!inALine(changed, [~/deltaTime/])) missing.push("the first deltaTime after returning to the foreground, under Changed");
		if (!inALine(changed, [~/Promise/, ~/main thread/i])) missing.push("a Promise completed on a worker delivering on the main thread, under Changed");
		if (!inALine(changed, [~/then\(/, ~/error/i])) missing.push("an exception in a then() callback becoming the chained future's error, under Changed");
		if (!inALine(changed, [~/getter|synchronous/i, ~/throw/i])) missing.push("synchronous asset getters throwing for an asset that fails to decode, under Changed");
		if (!inALine(changed, [~/icon\.ico|ApplicationMain\.rc/])) missing.push("Windows C++ builds writing no bin/icon.ico, and ApplicationMain.rc needing an ICON line, under Changed");
		if (!inALine(changed, [~/PlatformTarget/, ~/clean/])) missing.push("PlatformTarget.clean() deleting the target directory, under Changed");
		if (!inALine(lines.concat(videoDecoder.split("\n")), [~/Matroska|WebM/, ~/local/i]) || !inALine(lines.concat(videoDecoder.split("\n")), [~/Vorbis/, ~/first/i]))
		{
			missing.push("the Matroska Vorbis fallback working for local files only and playing the first Vorbis track");
		}
		if (!inALine(lines, [~/flat|ImageDataUtil/i, ~/hxcpp|C\+\+/])) missing.push("the flat image primitives being used on hxcpp only");

		Assert.equals("", missing.join("; "), "the 8.4.0 notes don't say: " + missing.join("; "));
	}
}
