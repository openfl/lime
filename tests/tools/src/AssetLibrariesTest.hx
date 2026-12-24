import haxe.io.Bytes;
import lime._internal.format.Base64;
import lime.tools.Asset;
import lime.tools.AssetEncoding;
import lime.tools.AssetHelper;
import lime.tools.AssetType;
import lime.tools.HXProject;
import lime.tools.Library;
import lime.tools.Platform;
import lime.utils.AssetManifest;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	The asset libraries `AssetHelper` makes of a project's assets, and the manifest of each: which assets it
	holds, whether each preloads, and whether the manifest is embedded in the application. "All assets go into
	the "default" library, but by adding `<library>` tags it is possible to modify the default library and also
	define additional libraries", from Lime's XML format documentation.
**/
class AssetLibrariesTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();

		for (file in ["image.png", "font.ttf", "theme.mp3", "theme.ogg", "click.wav", "text.txt"])
		{
			fixture.write("assets/" + file, file);
			fixture.write("other/" + file, file);
		}
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	// A browser needs a font before the application draws with it, whatever its embed attribute
	public function testHtml5FontsAreClassesThatPreload():Void
	{
		for (embed in ["true", "false"])
		{
			var project = parse(HTML5, '<assets path="assets/font.ttf" embed="$embed" />');
			var entry = entry(AssetHelper.createManifest(project), "assets/font.ttf");

			Assert.equals("__ASSET__" + project.assets[0].flatName, entry.className);
			Assert.equals(true, entry.preload);
			Assert.isNull(entry.path);
		}
	}

	// Files of one sound in several formats are a group, of which the browser loads the one it can play
	public function testHtml5SoundsOfOneNameAreAGroup():Void
	{
		var project = parse(HTML5, '<assets path="assets" include="theme.*|click.wav" />');
		var manifest:AssetManifest = null;
		inProjectFolder(function() manifest = AssetHelper.createManifest(project));

		var preloads = 0;

		for (id in ["assets/theme.mp3", "assets/theme.ogg"])
		{
			var sound = entry(manifest, id);
			var paths:Array<String> = sound.pathGroup.copy();
			paths.sort(Reflect.compare);

			Fixture.assertSame(["assets/theme.mp3", "assets/theme.ogg"], paths);
			Assert.equals(2, sound.versionGroup.length);
			Assert.isNull(sound.path);
			Assert.isNull(sound.version);
			if (sound.preload == true) preloads++;
		}

		// The group is one download
		Assert.equals(1, preloads);

		var click = entry(manifest, "assets/click.wav");
		Fixture.assertSame(["assets/click.wav"], click.pathGroup);
		Assert.equals(true, click.preload);
	}

	// <library name="myOtherLibrary" preload="true" />
	public function testALibraryThatPreloadsPreloadsItsAssets():Void
	{
		for (target in [HTML5, WEB_ASSEMBLY, FLASH])
		{
			var project = parse(target, '<library name="eager" preload="true" />
				<library name="lazy" />
				<assets path="other/image.png" rename="eager.png" library="eager" embed="false" />
				<assets path="other/image.png" rename="lazy.png" library="lazy" embed="false" />
				<assets path="assets/image.png" embed="false" />');

			Assert.equals(true, entry(AssetHelper.createManifest(project, "eager"), "eager.png").preload, Std.string(target));
			Assert.isTrue(entry(AssetHelper.createManifest(project, "lazy"), "lazy.png").preload != true, Std.string(target));
			Assert.isTrue(entry(AssetHelper.createManifest(project), "assets/image.png").preload != true, Std.string(target));
		}
	}

	public function testWebAssemblyPreloadsAssetsUnlessEmbedIsFalse():Void
	{
		var assets = '<assets path="assets/image.png" embed="false" />
			<assets path="assets/text.txt" />
			<assets path="assets/click.wav" embed="true" />';
		var manifest = AssetHelper.createManifest(parse(WEB_ASSEMBLY, assets));

		Assert.isNull(entry(manifest, "assets/image.png").preload);
		Assert.equals(true, entry(manifest, "assets/text.txt").preload);
		Assert.equals(true, entry(manifest, "assets/click.wav").preload);

		// A native application reads its files as it needs them
		manifest = AssetHelper.createManifest(parse(WINDOWS, assets));
		for (asset in manifest.assets) Assert.isNull(asset.preload, asset.id);
	}

	// Each library has a manifest of its own assets, except one the project already has a manifest for
	public function testEachLibraryHasAManifest():Void
	{
		var project = parse(WINDOWS, '<assets path="assets" include="*.png|*.txt" />
			<assets path="other/image.png" library="other" />
			<assets path="other/text.txt" rename="README.txt" type="template" />');

		var written = new Asset("", "made/library.json", AssetType.MANIFEST);
		written.library = "made";
		project.assets.push(written);

		var directory = fixture.directory + "/manifests";
		var manifests = AssetHelper.createManifests(project, directory);
		var names = [for (manifest in manifests) manifest.name];
		names.sort(Reflect.compare);

		Fixture.assertSame(["default", "other"], names);
		Fixture.assertSame(["assets/image.png", "assets/text.txt"], ids(AssetManifest.parse(File.getContent(directory + "/default.json"))));
		Fixture.assertSame(["other/image.png"], ids(AssetManifest.parse(File.getContent(directory + "/other.json"))));
		Assert.isFalse(FileSystem.exists(directory + "/made.json"));
	}

	public function testCreateManifestWritesTheFileItIsGiven():Void
	{
		var project = parse(WINDOWS, '<assets path="assets/image.png" />');
		var path = fixture.directory + "/written/manifest.json";

		AssetHelper.createManifest(project, null, path);
		Assert.isTrue(FileSystem.exists(path));
		if (FileSystem.exists(path)) Fixture.assertSame(["assets/image.png"], ids(AssetManifest.parse(File.getContent(path))));
	}

	// "All assets go into the "default" library", which the project needn't name, and so does each other library an asset names
	public function testLibrariesTheAssetsNameAreAdded():Void
	{
		var project = parse(WINDOWS, '<assets path="assets/image.png" />
			<assets path="assets/text.txt" library="other" />
			<assets path="assets/click.wav" library="other" />');
		AssetHelper.processLibraries(project);

		Fixture.assertSame(["other", "default"], [for (library in project.libraries) library.name]);
		Assert.equals(true, library(project, "default").preload, "the default library isn't preloaded");
		Assert.isTrue(library(project, "other").preload != true, "another library is preloaded");

		Fixture.assertSame(["assets/image.png"], ids(manifestOf(project, "default")));
		Fixture.assertSame(["assets/click.wav", "assets/text.txt"], ids(manifestOf(project, "other")));
		Assert.isFalse(project.haxedefs.exists("disable_preloader_assets"));
	}

	public function testALibraryTheProjectNamesIsNotAddedAgain():Void
	{
		var project = parse(WINDOWS, '<library name="default" />
			<library name="other" />
			<assets path="assets/image.png" />
			<assets path="assets/text.txt" library="other" />');
		AssetHelper.processLibraries(project);

		Fixture.assertSame(["default", "other"], [for (library in project.libraries) library.name]);
	}

	// ManifestResources and the preloader leave their asset code out of an application with no assets
	public function testAProjectWithoutAssetsHasNoLibraries():Void
	{
		var project = parse(WINDOWS, "");
		AssetHelper.processLibraries(project);

		Assert.equals(0, project.libraries.length);
		Assert.equals(0, project.assets.length);
		Assert.isTrue(project.haxedefs.exists("disable_preloader_assets"));
	}

	// A manifest whose assets are all in the application is there too. Otherwise it is a file in
	// manifest/, from which the assets are one folder up
	public function testAManifestIsEmbeddedWhereItsAssetsAre():Void
	{
		var project = parse(WINDOWS, '<assets path="assets/image.png" embed="true" />
			<assets path="assets/text.txt" embed="true" />
			<assets path="other/image.png" embed="true" library="mixed" />
			<assets path="other/text.txt" library="mixed" />');
		AssetHelper.processLibraries(project);

		Assert.equals(true, manifestAsset(project, "default").embed);
		Assert.isNull(manifestOf(project, "default").rootPath);

		Assert.equals(false, manifestAsset(project, "mixed").embed);
		Assert.equals("../", manifestOf(project, "mixed").rootPath);
	}

	// A project that brings a library's manifest, as a .bundle folder does, keeps it
	public function testALibraryWithAManifestIsNotGivenAnother():Void
	{
		var project = parse(WINDOWS, '<library name="other" />
			<assets path="assets/image.png" />
			<assets path="other/text.txt" rename="other/library.json" library="other" type="manifest" />');
		AssetHelper.processLibraries(project);

		Fixture.assertSame(["manifest/default.json", "other/library.json"], [
			for (path in Fixture.targetPaths(project)) if (StringTools.endsWith(path, ".json")) path
		]);
	}

	// Flash embeds a library, where the other targets pack it, unless it has embed="false"
	public function testFlashEmbedsAPackedLibraryUnlessEmbedIsFalse():Void
	{
		var packed = process(parse(FLASH, '<library name="default" type="pak" embed="false" />
			<assets path="assets/image.png" />'));
		Assert.equals("lime.utils.PackedAssetLibrary", manifestOf(packed, "default").libraryType);

		var embedded = process(parse(FLASH, '<library name="default" type="pak" />
			<assets path="assets/image.png" />'));
		Assert.isNull(manifestOf(embedded, "default").libraryType);
		Assert.notNull(entry(manifestOf(embedded, "default"), "assets/image.png").className);
		Assert.isNull(Fixture.findAsset(embedded, "lib/default.pak"));
	}

	// A browser loads fonts and sounds by themselves, and each image of the pack before the application starts
	public function testHtml5PacksLeaveOutFontsAndSounds():Void
	{
		var project = process(parse(HTML5, '<library name="default" type="pak" />
			<assets path="assets" />'));
		var manifest = manifestOf(project, "default");

		Assert.equals("__ASSET__" + Fixture.findAsset(project, "assets/font.ttf").flatName, entry(manifest, "assets/font.ttf").className);
		Fixture.assertSame(["assets/click.wav"], entry(manifest, "assets/click.wav").pathGroup);
		Assert.isNull(entry(manifest, "assets/click.wav").position);

		var image = entry(manifest, "assets/image.png");
		Assert.equals("image.png".length, image.length);
		Assert.equals(true, image.preload);
		// The pack starts with text of its own, so it isn't taken for the file it starts with
		Assert.isTrue(image.position > 0);

		var text = entry(manifest, "assets/text.txt");
		Assert.equals("text.txt".length, text.length);
		Assert.isNull(text.preload);

		var pack = File.getContent(fixture.directory + "/out/obj/libraries/default.pak");
		Assert.equals("image.png", pack.substr(image.position, image.length));
		Assert.equals("text.txt", pack.substr(text.position, text.length));
	}

	// Elsewhere they are in the pack with the rest, and nothing preloads by itself
	public function testNativePacksHoldEveryAsset():Void
	{
		var project = process(parse(WINDOWS, '<library name="default" type="pak" />
			<assets path="assets" />'));
		var pack = File.getContent(fixture.directory + "/out/obj/libraries/default.pak");

		for (id in ["image.png", "font.ttf", "theme.mp3", "theme.ogg", "click.wav", "text.txt"])
		{
			var packed = entry(manifestOf(project, "default"), "assets/" + id);
			Assert.equals(id, pack.substr(packed.position, packed.length));
			Assert.isNull(packed.preload, id);
			Assert.isNull(packed.className, id);
		}
	}

	// Each packed library has its own pack, a manifest for PackedAssetLibrary and that class compiled in
	public function testEachPackedLibraryHasAPack():Void
	{
		var project = process(parse(WINDOWS, '<library name="default" type="pak" />
			<library name="other" type="pack" />
			<library name="empty" type="zip" />
			<assets path="assets/image.png" />
			<assets path="other/text.txt" library="other" />'));

		Fixture.assertSame(["assets/image.png"], ids(manifestOf(project, "default")));
		Fixture.assertSame(["lib/default.pak", "pak"], manifestOf(project, "default").libraryArgs);
		Assert.equals(true, manifestAsset(project, "default").embed);
		Assert.equals(true, library(project, "default").preload);

		Fixture.assertSame(["other/text.txt"], ids(manifestOf(project, "other")));
		Fixture.assertSame(["lib/other.pak", "pack"], manifestOf(project, "other").libraryArgs);
		Assert.isTrue(library(project, "other").preload != true);

		// A zip pack is a deflate one, which is what PackedAssetLibrary reads
		Fixture.assertSame(["lib/empty.pak", "deflate"], manifestOf(project, "empty").libraryArgs);

		for (name in ["default", "other", "empty"])
		{
			Assert.equals("lime.utils.PackedAssetLibrary", manifestOf(project, name).libraryType);

			var pack = Fixture.findAsset(project, "lib/" + name + ".pak");
			Assert.notNull(pack, name);
			if (pack == null) continue;
			Assert.equals(name, pack.library);
			Assert.isTrue(FileSystem.exists(pack.sourcePath), pack.sourcePath);
		}

		Assert.contains("lime.utils.PackedAssetLibrary", project.haxeflags);
	}

	public function testAProjectWithoutPacksHasNoPackedLibraryClass():Void
	{
		var project = process(parse(WINDOWS, '<library name="default" />
			<assets path="assets/image.png" />'));

		Assert.equals(-1, project.haxeflags.indexOf("lime.utils.PackedAssetLibrary"));
		Assert.isFalse(FileSystem.exists(fixture.directory + "/out/obj/libraries"));
	}

	// An asset given as data is written as its bytes, its decoded base64 or its text
	public function testDataAssetsAreWrittenAsTheirContent():Void
	{
		var bytes = Bytes.alloc(256);
		for (i in 0...bytes.length) bytes.set(i, i);

		for (newer in [false, true])
		{
			var write = function(data:Dynamic, encoding:AssetEncoding):String
			{
				var asset = new Asset("", "data.bin", AssetType.BINARY);
				asset.data = data;
				asset.encoding = encoding;

				var path = fixture.directory + "/written/" + (newer ? "newer" : "copied") + "/data.bin";
				if (newer) AssetHelper.copyAssetIfNewer(asset, path) else AssetHelper.copyAsset(asset, path);
				return File.getBytes(path).toHex();
			};

			Assert.equals(bytes.toHex(), write(bytes, null));
			Assert.equals(bytes.toHex(), write(Base64.encode(bytes), BASE64));
			Assert.equals(Bytes.ofString("text").toHex(), write("text", null));
		}
	}

	// An update leaves alone what it wrote since the asset last changed
	public function testAnAssetIsCopiedAgainOnlyOnceItIsNewer():Void
	{
		var source = fixture.write("source.txt", "new");
		var destination = fixture.write("copied/source.txt", "old");
		var asset = new Asset(source, "source.txt", AssetType.TEXT);

		Sys.sleep(1.1);
		File.saveContent(destination, "old");
		AssetHelper.copyAssetIfNewer(asset, destination);
		Assert.equals("old", File.getContent(destination));

		Sys.sleep(1.1);
		File.saveContent(source, "newer");
		AssetHelper.copyAssetIfNewer(asset, destination);
		Assert.equals("newer", File.getContent(destination));
	}

	// The version is from the content of a file, which an asset given as data doesn't have
	public function testHtml5DataAssetsHaveNoVersion():Void
	{
		var project = parse(HTML5, '<assets path="assets/text.txt" /><assets path="assets/click.wav" />');

		for (type in [AssetType.TEXT, AssetType.SOUND])
		{
			var asset = new Asset("", "made/" + Std.string(type), type);
			asset.data = "data";
			project.assets.push(asset);
		}

		var manifest:AssetManifest = null;
		inProjectFolder(function() manifest = AssetHelper.createManifest(project));

		Assert.isTrue(Reflect.hasField(entry(manifest, "assets/text.txt"), "version"));
		Assert.isTrue(Reflect.hasField(entry(manifest, "assets/click.wav"), "versionGroup"));
		Assert.isFalse(Reflect.hasField(entry(manifest, "made/TEXT"), "version"));
		Assert.isFalse(Reflect.hasField(entry(manifest, "made/SOUND"), "versionGroup"));
	}

	// What is in the pack isn't copied beside it as well, a font included
	public function testNativePackedAssetsHaveNoFileOfTheirOwn():Void
	{
		var project = process(parse(WINDOWS, '<library name="default" type="pak" />
			<assets path="assets" />'));

		var packed = [for (asset in project.assets) if (asset.sourcePath != null && asset.sourcePath.indexOf("assets/") > -1) asset];
		Assert.equals(6, packed.length);
		for (asset in packed) Assert.isNull(asset.targetPath, asset.id + " is copied to " + asset.targetPath);
	}

	// ::title:: in a file is filled in for a template alone
	public function testOnlyTemplatesAreFilledIn():Void
	{
		var source = fixture.write("source.txt", "::title::");

		for (type in [AssetType.TEXT, AssetType.TEMPLATE])
		{
			var destination = fixture.directory + "/copied/" + Std.string(type) + ".txt";
			AssetHelper.copyAsset(new Asset(source, "source.txt", type), destination, {title: "My Application"});
			Assert.equals(type == AssetType.TEMPLATE ? "My Application" : "::title::", File.getContent(destination));
		}
	}

	private static function entry(manifest:AssetManifest, id:String, ?pos:haxe.PosInfos):Dynamic
	{
		for (asset in manifest.assets)
		{
			if (asset.id == id) return asset;
		}

		Assert.fail("The manifest has no \"" + id + "\"", pos);
		return {};
	}

	private static function ids(manifest:AssetManifest):Array<String>
	{
		var ids = [for (asset in manifest.assets) (asset.id : String)];
		ids.sort(Reflect.compare);
		return ids;
	}

	private static function library(project:HXProject, name:String):Library
	{
		for (library in project.libraries)
		{
			if (library.name == name) return library;
		}

		return null;
	}

	private static function manifestAsset(project:HXProject, library:String, ?pos:haxe.PosInfos):Asset
	{
		var asset = Fixture.findAsset(project, "manifest/" + library + ".json");
		Assert.notNull(asset, "the library \"" + library + "\" has no manifest", pos);
		return asset != null ? asset : new Asset();
	}

	private static function manifestOf(project:HXProject, library:String, ?pos:haxe.PosInfos):AssetManifest
	{
		var manifest = AssetManifest.parse(manifestAsset(project, library, pos).data);
		return manifest != null ? manifest : new AssetManifest();
	}

	private function parse(target:Platform, xml:String):HXProject
	{
		fixture.target = target;
		return fixture.parse('<project>' + xml + '</project>');
	}

	// As a platform's update does, with its output in "out"
	private function process(project:HXProject):HXProject
	{
		inProjectFolder(function() AssetHelper.processLibraries(project, fixture.directory + "/out"));
		return project;
	}

	// The paths of a project's assets are from its folder, which the tools work in
	private function inProjectFolder(work:Void->Void):Void
	{
		var cwd = Sys.getCwd();
		Sys.setCwd(fixture.directory);

		try
		{
			work();
		}
		catch (e:Dynamic)
		{
			Sys.setCwd(cwd);
			throw e;
		}

		Sys.setCwd(cwd);
	}
}
