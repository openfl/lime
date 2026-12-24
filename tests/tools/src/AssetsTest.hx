import lime.tools.Asset;
import lime.tools.AssetType;
import utest.Assert;
import utest.Test;

/**
	`<assets />` paths, renames, patterns, types and the `embed` attribute, from the
	"assets" entry of Lime's XML format documentation.
**/
class AssetsTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();

		for (file in [
			"assets/images/a.png", "assets/images/b.jpg", "assets/images/example.jpg", "assets/images/sub/c.png", "assets/sound/MySound.wav",
			"assets/sound/BackgroundMusic.ogg", "assets/fonts/f.ttf", "assets/data/readme.txt", "assets/data/blob.bin"
		])
		{
			fixture.write(file, file);
		}
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// A file of zero bytes, which the tools read as binary rather than text
	private function writeBytes(path:String, length:Int):Void
	{
		var fullPath = fixture.write(path, "");
		var bytes = haxe.io.Bytes.alloc(length);
		bytes.fill(0, length, 0);
		sys.io.File.saveBytes(fullPath, bytes);
	}

	// "The path attribute can point to either a file or a directory."
	public function testAssetPathCanPointToAFile():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images/a.png" />
		</project>');

		Assert.equals(1, project.assets.length);
		var asset = project.assets[0];
		Assert.equals("assets/images/a.png", asset.sourcePath);
		// "The target path will mirror the source path by default"
		Assert.equals("assets/images/a.png", asset.targetPath);
		// "The lime.Assets class will use the target path by default"
		Assert.equals("assets/images/a.png", asset.id);
		Assert.equals(AssetType.IMAGE, asset.type);
	}

	// "If you would prefer to set the ID for your asset file yourself, use an “id” attribute."
	public function testIdNamesAFileAsset():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images/a.png" id="logo" />
		</project>');

		Assert.equals("logo", project.assets[0].id);
		Assert.equals("assets/images/a.png", project.assets[0].targetPath);
	}

	// "using the rename attribute will alter the names you use to reference your files"
	public function testRenameChangesTheTargetPathOfAFile():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images/a.png" rename="img/logo.png" />
		</project>');

		Assert.equals("assets/images/a.png", project.assets[0].sourcePath);
		Assert.equals("img/logo.png", project.assets[0].targetPath);
		Assert.equals("img/logo.png", project.assets[0].id);
	}

	// "To include all the files under the directory, for example, use an include value of “*”."
	public function testStarIncludesEveryFileInADirectory():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images" include="*" />
		</project>');

		Fixture.assertSame([
			"assets/images/a.png",
			"assets/images/b.jpg",
			"assets/images/example.jpg",
			"assets/images/sub/c.png"
		], Fixture.targetPaths(project));
	}

	// <assets path="../../assets" rename="assets" include="*" />
	public function testRenameAppliesToEveryFileInADirectory():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images" rename="images" include="*" />
		</project>');

		Fixture.assertSame(["images/a.png", "images/b.jpg", "images/example.jpg", "images/sub/c.png"], Fixture.targetPaths(project));
		Assert.equals("assets/images/sub/c.png", Fixture.findAsset(project, "images/sub/c.png").sourcePath);
	}

	// <assets path="assets/images" rename="images" include="*.jpg|*.png" exclude="example.jpg" />
	public function testIncludeAndExcludeFilterFiles():Void
	{
		fixture.write("assets/images/notes.txt", "notes");

		var project = fixture.parse('<project>
			<assets path="assets/images" rename="images" include="*.jpg|*.png" exclude="example.jpg" />
		</project>');

		Fixture.assertSame(["images/a.png", "images/b.jpg", "images/sub/c.png"], Fixture.targetPaths(project));
	}

	// "Wildcards are supported." A pattern describes the whole file name, as it does for exclude
	public function testIncludePatternMatchesTheWholeName():Void
	{
		fixture.write("assets/globs/x.png", "x");
		fixture.write("assets/globs/x.png.bak", "x");
		fixture.write("assets/globs/x.pngx", "x");

		var project = fixture.parse('<project>
			<assets path="assets/globs" include="*.png" />
		</project>');

		Fixture.assertSame(["assets/globs/x.png"], Fixture.targetPaths(project));
	}

	// Outside of wildcards and "|", a pattern is a file name, so it matches that file
	public function testPatternsMatchFileNamesLiterally():Void
	{
		fixture.write("assets/names/keep.png", "x");
		fixture.write("assets/names/skip (old).png", "x");
		fixture.write("assets/names/c++.txt", "x");

		var project = fixture.parse('<project>
			<assets path="assets/names" include="*" exclude="skip (old).png|c++.txt" />
		</project>');

		Fixture.assertSame(["assets/names/keep.png"], Fixture.targetPaths(project));
	}

	// "The type for each file will be determined automatically, based on each file extension"
	public function testTypeIsInferredFromTheExtension():Void
	{
		for (file in ["a.png", "b.jpg", "c.gif", "d.ttf", "e.otf", "f.wav", "g.mp3", "h.txt", "i.json", "j.xml", "k.bin"])
		{
			fixture.write("assets/types/" + file, "x");
		}

		var project = fixture.parse('<project>
			<assets path="assets/types" rename="types" />
		</project>');

		var type = function(file:String):AssetType
		{
			var asset = Fixture.findAsset(project, "types/" + file);
			return asset != null ? asset.type : null;
		};

		Assert.equals(AssetType.IMAGE, type("a.png"));
		Assert.equals(AssetType.IMAGE, type("b.jpg"));
		Assert.equals(AssetType.IMAGE, type("c.gif"));
		Assert.equals(AssetType.FONT, type("d.ttf"));
		Assert.equals(AssetType.FONT, type("e.otf"));
		Assert.equals(AssetType.SOUND, type("f.wav"));
		Assert.isTrue(type("g.mp3") == AssetType.SOUND || type("g.mp3") == AssetType.MUSIC, "mp3 is not audio");
		Assert.equals(AssetType.TEXT, type("h.txt"));
		Assert.equals(AssetType.TEXT, type("i.json"));
		Assert.equals(AssetType.TEXT, type("j.xml"));
		Assert.equals(AssetType.BINARY, type("k.bin"));
	}

	// Audio that not every target plays stays BINARY, as in 8.3.2, so an HTML5 build
	// still loads its bytes. A project can still give it type="sound".
	public function testAudioNotEveryTargetPlaysIsBinary():Void
	{
		var files = ["a.flac", "b.mid", "c.midi", "d.spx", "e.au", "f.aiff", "g.oga"];

		for (file in files)
		{
			writeBytes("assets/types/" + file, 512);
		}

		var project = fixture.parse('<project>
			<assets path="assets/types" rename="types" />
		</project>');

		for (file in files)
		{
			var asset = Fixture.findAsset(project, "types/" + file);
			Assert.notNull(asset, file);
			if (asset != null) Assert.equals(AssetType.BINARY, asset.type, file + " is " + asset.type);
		}
	}

	// An ogg file of more than 1 MiB is music, a smaller one a sound
	public function testOggTypeFollowsItsSize():Void
	{
		writeBytes("assets/types/small.ogg", 1024 * 1024);
		writeBytes("assets/types/large.ogg", 1024 * 1024 + 1);

		var project = fixture.parse('<project>
			<assets path="assets/types" rename="types" />
		</project>');

		var small = Fixture.findAsset(project, "types/small.ogg");
		var large = Fixture.findAsset(project, "types/large.ogg");
		Assert.notNull(small);
		Assert.notNull(large);
		if (small != null) Assert.equals(AssetType.SOUND, small.type);
		if (large != null) Assert.equals(AssetType.MUSIC, large.type);
	}

	// "you can use the type attribute to set it for the file or directory yourself"
	public function testTypeAttributeSetsTheTypeOfAFileOrDirectory():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/data" rename="data" type="binary" />
			<assets path="assets/images/a.png" rename="raw.png" type="text" />
		</project>');

		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "data/readme.txt").type);
		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "data/blob.bin").type);
		Assert.equals(AssetType.TEXT, Fixture.findAsset(project, "raw.png").type);
	}

	// <assets path="assets"><sound path="sound/MySound.wav" id="MySound" /><music path="sound/BackgroundMusic.ogg" /></assets>
	public function testNestedNodesAppendTheParentPath():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<sound path="sound/MySound.wav" id="MySound" />
				<music path="sound/BackgroundMusic.ogg" />
			</assets>
		</project>');

		Assert.equals(2, project.assets.length);

		var sound = project.assets[0];
		Assert.equals("assets/sound/MySound.wav", sound.sourcePath);
		Assert.equals("MySound", sound.id);
		Assert.equals(AssetType.SOUND, sound.type);

		var music = Fixture.findAsset(project, "assets/sound/BackgroundMusic.ogg");
		Assert.notNull(music);
		if (music != null)
		{
			Assert.equals("assets/sound/BackgroundMusic.ogg", music.sourcePath);
			Assert.equals(AssetType.MUSIC, music.type);
		}
	}

	// "If you are nesting a node inside of another assets node, you can also use the name of the type as the name of your node."
	public function testNestedNodesCanBeNamedAfterTheirType():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<image path="images/a.png" />
				<font path="fonts/f.ttf" />
				<sound path="sound/BackgroundMusic.ogg" />
				<music path="sound/MySound.wav" />
			</assets>
		</project>');

		Assert.equals(AssetType.IMAGE, Fixture.findAsset(project, "assets/images/a.png").type);
		Assert.equals(AssetType.FONT, Fixture.findAsset(project, "assets/fonts/f.ttf").type);
		Assert.equals(AssetType.SOUND, Fixture.findAsset(project, "assets/sound/BackgroundMusic.ogg").type);
		Assert.equals(AssetType.MUSIC, Fixture.findAsset(project, "assets/sound/MySound.wav").type);
	}

	// The documented types include "binary" and "text", so they name nodes too
	public function testNestedNodesCanBeNamedBinaryOrText():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<binary path="data/readme.txt" />
				<text path="data/blob.bin" />
			</assets>
		</project>');

		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "assets/data/readme.txt").type);
		Assert.equals(AssetType.TEXT, Fixture.findAsset(project, "assets/data/blob.bin").type);
	}

	public function testNestedNodesUseTheParentRename():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/sound" rename="audio">
				<sound path="MySound.wav" />
			</assets>
		</project>');

		Assert.equals("assets/sound/MySound.wav", project.assets[0].sourcePath);
		Assert.equals("audio/MySound.wav", project.assets[0].targetPath);
	}

	// "You can nest assets nodes inside of each other. If you specify a directory in the top assets node,
	// its path will be appended to the paths you specify in subsequent nodes."
	// <assets path="assets"> <assets path="images" include="*" type="image" />
	public function testNestedAssetsNodeCanNameADirectory():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<assets path="images" include="*.png" type="image" />
			</assets>
		</project>');

		Fixture.assertSame(["assets/images/a.png", "assets/images/sub/c.png"], Fixture.targetPaths(project));

		for (asset in project.assets)
		{
			Assert.equals(AssetType.IMAGE, asset.type);
		}
	}

	// A node named after a type is read the same way, with that type
	public function testNestedTypeNodeCanNameADirectory():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<image path="images" include="*.png" />
			</assets>
		</project>');

		Fixture.assertSame(["assets/images/a.png", "assets/images/sub/c.png"], Fixture.targetPaths(project));

		for (asset in project.assets)
		{
			Assert.equals(AssetType.IMAGE, asset.type);
		}
	}

	// A nested <assets> node without a path only groups others, under its parent's path and rename
	public function testNestedAssetsNodeCanGroupWithoutAPath():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets" rename="out">
				<assets library="lib">
					<image path="images/a.png" />
				</assets>
			</assets>
		</project>');

		Assert.equals(1, project.assets.length);
		if (project.assets.length != 1) return;

		var asset = project.assets[0];
		Assert.equals("assets/images/a.png", asset.sourcePath);
		Assert.equals("out/images/a.png", asset.targetPath);
		Assert.equals("lib", asset.library);
		Assert.equals(AssetType.IMAGE, asset.type);
	}

	// "every node in the project file format supports if and unless attributes"
	public function testNestedNodesHonourIfAndUnless():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<image path="images/a.png" if="never-set" />
				<image path="images/b.jpg" unless="never-set" />
			</assets>
		</project>');

		Fixture.assertSame(["assets/images/b.jpg"], Fixture.targetPaths(project));
	}

	public function testEmbedIsTakenFromTheAttribute():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images/a.png" embed="true" />
			<assets path="assets/images/b.jpg" embed="false" />
			<assets path="assets/images/example.jpg" />
		</project>');

		Assert.equals(true, Fixture.findAsset(project, "assets/images/a.png").embed);
		Assert.equals(false, Fixture.findAsset(project, "assets/images/b.jpg").embed);
		Assert.isNull(Fixture.findAsset(project, "assets/images/example.jpg").embed);
	}

	public function testDirectoryEmbedAppliesToEveryFile():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images" embed="true" />
		</project>');

		Assert.equals(4, project.assets.length);

		for (asset in project.assets)
		{
			Assert.equals(true, asset.embed);
		}
	}

	public function testNestedNodesInheritEmbedUnlessTheyOverrideIt():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets" embed="false">
				<image path="images/a.png" />
				<image path="images/b.jpg" embed="true" />
			</assets>
		</project>');

		Assert.equals(false, Fixture.findAsset(project, "assets/images/a.png").embed);
		Assert.equals(true, Fixture.findAsset(project, "assets/images/b.jpg").embed);
	}

	// <assets path="assets/other" library="myOtherLibrary" />
	public function testLibraryAssignsAssetsToALibrary():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images" library="myOtherLibrary" />
			<assets path="assets/data/readme.txt" />
		</project>');

		for (asset in project.assets)
		{
			if (asset.targetPath == "assets/data/readme.txt")
			{
				Assert.isNull(asset.library);
			}
			else
			{
				Assert.equals("myOtherLibrary", asset.library);
			}
		}
	}

	// "If an asset is specified as “template”, it will not be copied/embedded as an ordinary asset,
	// but instead will be copied to the root directory of your project"
	public function testTemplateTypeMakesATemplateAsset():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/data/readme.txt" rename="README.txt" type="template" />
		</project>');

		Assert.equals(AssetType.TEMPLATE, project.assets[0].type);
		Assert.equals("README.txt", project.assets[0].targetPath);
	}

	public function testAssetPathsCanUseSubstitution():Void
	{
		var project = fixture.parse('<project>
			<set name="folder" value="assets/images" />
			<assets path="$${folder}" rename="images" include="*.png" />
		</project>');

		Fixture.assertSame(["images/a.png", "images/sub/c.png"], Fixture.targetPaths(project));
	}

	// The docs' list of types, and "bytes", which the XML schema also allows
	public function testBytesIsAnotherNameForBinary():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/data/readme.txt" rename="top.txt" type="bytes" />
			<assets path="assets/data">
				<asset path="readme.txt" rename="nested.txt" type="bytes" />
			</assets>
		</project>');

		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "top.txt").type);
		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "assets/data/nested.txt").type, "a nested asset of type bytes isn't binary");
	}

	// A mistyped type is left out with a warning, so the asset has the type it would have without one
	public function testAnUnknownTypeIsIgnoredWithAWarning():Void
	{
		PlatformFixture.forgetWarnings("unknown asset type");

		var project = fixture.parse('<project>
			<assets path="assets/data/readme.txt" rename="top.txt" type="toolstest-top" />
			<assets path="assets/data" type="binary">
				<asset path="readme.txt" rename="nested.txt" type="toolstest-nested" />
			</assets>
		</project>');

		Assert.equals(AssetType.TEXT, Fixture.findAsset(project, "top.txt").type);
		Assert.isTrue(PlatformFixture.warned('Ignoring unknown asset type "toolstest-top"'));

		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "assets/data/nested.txt").type, "the type of the node around it was lost");
		Assert.isTrue(PlatformFixture.warned('Ignoring unknown asset type "toolstest-nested"'), "a nested asset's unknown type wasn't warned of");
	}

	// "you can use the type attribute to set it for the file or directory yourself"
	public function testNestedNodesCanHaveATypeAttribute():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/data" type="binary">
				<asset path="readme.txt" />
				<asset path="blob.bin" type="text" />
			</assets>
		</project>');

		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "assets/data/readme.txt").type);
		Assert.equals(AssetType.TEXT, Fixture.findAsset(project, "assets/data/blob.bin").type);
	}

	// A font is drawn with the characters "glyphs" names, and with 32-255 where it names none
	public function testGlyphsAreTakenFromTheAttribute():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/fonts/f.ttf" rename="file.ttf" glyphs="65-90" />
			<assets path="assets/fonts" rename="folder" glyphs="48-57" />
			<assets path="assets/fonts" rename="none" />
			<assets path="assets/fonts/f.ttf" rename="none.ttf" />
			<assets path="assets/fonts" rename="nested">
				<font path="f.ttf" />
			</assets>
		</project>');

		Assert.equals("65-90", Fixture.findAsset(project, "file.ttf").glyphs);
		Assert.equals("48-57", Fixture.findAsset(project, "folder/f.ttf").glyphs);
		Assert.equals("32-255", Fixture.findAsset(project, "none/f.ttf").glyphs);
		Assert.equals("32-255", Fixture.findAsset(project, "none.ttf").glyphs);
		Assert.equals("32-255", Fixture.findAsset(project, "nested/f.ttf").glyphs);
	}

	// A nested node takes glyphs, embed and library from the node around it, unless it has its own
	public function testNestedNodesInheritAttributesUnlessTheyOverrideThem():Void
	{
		fixture.write("assets/fonts/g.ttf", "g");

		var project = fixture.parse('<project>
			<assets path="assets/fonts" glyphs="48-57" library="fonts" embed="true">
				<font path="f.ttf" />
				<font path="g.ttf" rename="own.ttf" glyphs="65-90" library="own" embed="false" />
			</assets>
		</project>');

		var inherits = Fixture.findAsset(project, "assets/fonts/f.ttf");
		Assert.equals("48-57", inherits.glyphs);
		Assert.equals("fonts", inherits.library);
		Assert.equals(true, inherits.embed);

		var own = Fixture.findAsset(project, "assets/fonts/own.ttf");
		Assert.equals("assets/fonts/g.ttf", own.sourcePath);
		Assert.equals("65-90", own.glyphs);
		Assert.equals("own", own.library);
		Assert.equals(false, own.embed);
	}

	// The same, for a nested node that names a folder
	public function testNestedFoldersInheritAttributesUnlessTheyOverrideThem():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets" rename="out" glyphs="48-57" library="all" embed="true">
				<assets path="fonts" />
				<assets path="data" rename="own" glyphs="65-90" library="own" embed="false" />
			</assets>
		</project>');

		var inherits = Fixture.findAsset(project, "out/fonts/f.ttf");
		Assert.notNull(inherits);
		if (inherits != null)
		{
			Assert.equals("48-57", inherits.glyphs);
			Assert.equals("all", inherits.library);
			Assert.equals(true, inherits.embed);
		}

		for (name in ["out/own/readme.txt", "out/own/blob.bin"])
		{
			var own = Fixture.findAsset(project, name);
			Assert.notNull(own, name);
			if (own == null) continue;

			Assert.equals("65-90", own.glyphs);
			Assert.equals("own", own.library);
			Assert.equals(false, own.embed);
		}
	}

	// "The path attribute can point to either a file or a directory", with no pattern needed for a directory
	public function testANestedNodeThatNamesAFolderAddsItsFiles():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<image path="images" />
				<sound path="sound/MySound.wav" />
			</assets>
		</project>');

		Fixture.assertSame([
			"assets/images/a.png",
			"assets/images/b.jpg",
			"assets/images/example.jpg",
			"assets/images/sub/c.png",
			"assets/sound/MySound.wav"
		], Fixture.targetPaths(project));
	}

	// <assets path="assets"><assets path="images" exclude="..." />, as at the top level
	public function testANestedFolderCanExcludeFiles():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<image path="images" exclude="*.jpg" />
			</assets>
		</project>');

		Fixture.assertSame(["assets/images/a.png", "assets/images/sub/c.png"], Fixture.targetPaths(project));
	}

	// A node without a path only groups the nodes in it, which name their own files
	public function testAnAssetsNodeCanGroupWithoutAPath():Void
	{
		var project = fixture.parse('<project>
			<assets library="lib" embed="false">
				<image path="assets/images/a.png" />
				<assets path="assets/data" include="*.txt" />
			</assets>
			<assets />
		</project>');

		Fixture.assertSame(["assets/data/readme.txt", "assets/images/a.png"], Fixture.targetPaths(project));

		for (asset in project.assets)
		{
			Assert.equals(asset.targetPath, asset.sourcePath);
			Assert.equals("lib", asset.library);
			Assert.equals(false, asset.embed);
		}
	}

	// A nested node can give its file as "name" too, which is then its ID as well, unless it has one
	public function testANestedNodeCanNameItsFile():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images" rename="images">
				<image name="a.png" />
				<image name="b.jpg" id="bee" />
			</assets>
		</project>');

		Assert.equals(2, project.assets.length);
		Assert.equals("assets/images/a.png", project.assets[0].sourcePath);
		Assert.equals("images/a.png", project.assets[0].targetPath);
		Assert.equals("a.png", project.assets[0].id);
		Assert.equals("assets/images/b.jpg", project.assets[1].sourcePath);
		Assert.equals("bee", project.assets[1].id);
	}

	// Files the system or a version control tool leaves in a folder are never assets
	public function testFilesThatAreNotAssetsAreLeftOutOfAFolder():Void
	{
		for (file in [
			".gitignore", ".git/config", "CVS/Entries", "Thumbs.db", "desktop.ini", "source.fla", "a.png.hash", "sub/.DS_Store", "sub/kept.png"
		])
		{
			fixture.write("assets/mixed/" + file, "x");
		}

		var project = fixture.parse('<project>
			<assets path="assets/mixed" rename="mixed" />
		</project>');

		Fixture.assertSame(["mixed/sub/kept.png"], Fixture.targetPaths(project));
	}

	// "you can use the include or exclude attributes to specify patterns": one that names a folder leaves it out
	public function testAFolderCanBeExcluded():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/images" rename="images" exclude="sub" />
		</project>');

		Fixture.assertSame(["images/a.png", "images/b.jpg", "images/example.jpg"], Fixture.targetPaths(project));
	}

	// rename="" puts a folder's files at the root of the application
	public function testAFolderCanBeRenamedToTheRoot():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets/data" rename="" />
			<assets path="assets/images" rename="">
				<image path="a.png" />
				<assets path="sub" />
			</assets>
		</project>');

		Fixture.assertSame(["a.png", "blob.bin", "readme.txt", "sub/c.png"], Fixture.targetPaths(project));
	}

	// "every node in the project file format supports if and unless attributes", as those that name a folder do
	public function testNestedFoldersHonourIfAndUnless():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets">
				<assets path="images" if="never-set" />
				<image path="images/sub" unless="mobile || desktop || web" />
				<assets path="data" unless="never-set" />
			</assets>
		</project>');

		Fixture.assertSame(["assets/data/blob.bin", "assets/data/readme.txt"], Fixture.targetPaths(project));
	}

	// Any other extension is text where the file holds text, and binary where it doesn't
	public function testTheTypeOfAnUnknownExtensionFollowsItsContent():Void
	{
		fixture.write("assets/types/level.toolstest", "text of a level, long enough to be told from data");
		writeBytes("assets/types/data.toolstest", 512);

		var project = fixture.parse('<project>
			<assets path="assets/types" rename="types" />
		</project>');

		Assert.equals(AssetType.TEXT, Fixture.findAsset(project, "types/level.toolstest").type);
		Assert.equals(AssetType.BINARY, Fixture.findAsset(project, "types/data.toolstest").type);
	}

	public function testTheCaseOfAnExtensionDoesNotMatter():Void
	{
		fixture.write("assets/types/A.PNG", "x");
		fixture.write("assets/types/B.Ogg", "x");

		var project = fixture.parse('<project>
			<assets path="assets/types" rename="types" />
		</project>');

		Assert.equals(AssetType.IMAGE, Fixture.findAsset(project, "types/A.PNG").type);
		Assert.equals("png", Fixture.findAsset(project, "types/A.PNG").format);
		Assert.equals(AssetType.SOUND, Fixture.findAsset(project, "types/B.Ogg").type);
	}

	// An asset a tool gives as data has no file to look at
	public function testAnAssetWithoutAFileHasTheTypeOfItsName():Void
	{
		Assert.equals(AssetType.SOUND, new Asset("missing.ogg").type);
		Assert.equals(AssetType.BINARY, new Asset("", "data.toolstest").type);
	}

	// The tools end on these, so they are started for each
	public function testAnAssetPathThatIsWrongEndsWithAnError():Void
	{
		fixture.write("Main.hx", "class Main {}");

		for (asset in [
			['<assets path="assets/missing.png" />', 'Could not find asset path "assets/missing.png"'],
			['<assets include="*.png" />', "specify a 'path' attribute"]
		])
		{
			fixture.write("project.xml", '<project>
				<app main="Main" file="MyApplication" path="Export" />
				${asset[0]}
			</project>');

			var printed = fixture.runTools(["update", "html5", "-dryrun"]);
			Assert.isTrue(printed.indexOf(asset[1]) > -1, asset[0] + " printed: " + printed);
		}
	}

	// "Specifying the path attribute will grab assets from the desired folder", however deep they are in it
	public function testAFolderIsReadToItsDeepestFolder():Void
	{
		fixture.write("assets/deep/one/two/three/four.txt", "four");

		var project = fixture.parse('<project>
			<assets path="assets/deep" rename="deep" />
		</project>');

		Fixture.assertSame(["deep/one/two/three/four.txt"], Fixture.targetPaths(project));
	}

	public function testAnAssetWithoutARenameKeepsItsPath():Void
	{
		var asset = new Asset("assets/images/a.png");

		Assert.equals("assets/images/a.png", asset.targetPath);
		Assert.equals("assets/images/a.png", asset.id);
		Assert.equals("other/b.png", new Asset("assets/images/a.png", "other/b.png").targetPath);
	}
}
