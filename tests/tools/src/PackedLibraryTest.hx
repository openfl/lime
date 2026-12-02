import haxe.io.Bytes;
import hxp.Path;
import lime._internal.format.Base64;
import lime.tools.Asset;
import lime.tools.AssetEncoding;
import lime.tools.AssetType;
import lime.tools.HXProject;
import lime.tools.Platform;
import lime.utils.AssetManifest;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
	`<library name="..." type="pak" />` packs the library's assets into one file, lib/<name>.pak,
	which `PackedAssetLibrary` reads each asset from by the position and length its embedded
	manifest gives. An asset can be a file, or data the project was given, as a library handler
	such as openfl/swf adds: bytes, text, or base64 text, which `AssetHelper.copyAsset()` writes
	as the bytes, the text and the decoded bytes when the asset isn't packed. Packed assets are
	in the pack, so they are not copied to the output folder.

	The `deflate`, `zip` and `gzip` packs compress each asset with Lime's native library, which
	these tests run without, so they are left to `PackedAssetLibraryTest` in the unit tests.
**/
class PackedLibraryTest extends Test
{
	private static inline var CONTENT = "generated text, with ünïcode";

	private var fixture:Fixture;
	private var output:PlatformFixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.write("Main.hx", "class Main {}");
		fixture.write("assets/file.txt", "file text");

		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testAFileIsPacked():Void
	{
		var packed = pack(HTML5, null);
		if (packed == null) return;

		Assert.equals("file text", packed.read("assets/file.txt"));
	}

	public function testTextGivenAsDataIsPacked():Void
	{
		var packed = pack(HTML5, function(project) project.assets.push(dataAsset("generated/info.txt", CONTENT, null)));
		if (packed == null) return;

		Assert.equals(CONTENT, packed.read("generated/info.txt"));
		Assert.equals("file text", packed.read("assets/file.txt"));
	}

	public function testBytesGivenAsDataArePacked():Void
	{
		var bytes = Bytes.alloc(256);
		for (i in 0...bytes.length) bytes.set(i, i);

		var packed = pack(HTML5, function(project) project.assets.push(dataAsset("generated/data.bin", bytes, null, BINARY)));
		if (packed == null) return;

		var read = packed.readBytes("generated/data.bin");
		Assert.notNull(read);
		if (read != null) Assert.equals(bytes.toHex(), read.toHex());
	}

	public function testBase64DataIsPackedDecoded():Void
	{
		var encoded = Base64.encode(Bytes.ofString(CONTENT));

		var packed = pack(HTML5, function(project) project.assets.push(dataAsset("generated/info.txt", encoded, BASE64)));
		if (packed == null) return;

		Assert.equals(CONTENT, packed.read("generated/info.txt"));
	}

	public function testDataIsPackedOnNativeTargets():Void
	{
		fixture.targetFlags.set("cpp", "");

		var packed = pack(WINDOWS, function(project) project.assets.push(dataAsset("generated/info.txt", CONTENT, null)));
		if (packed == null) return;

		Assert.equals(CONTENT, packed.read("generated/info.txt"));
		Assert.equals("file text", packed.read("assets/file.txt"));
	}

	public function testPackedAssetsAreNotCopiedToTheOutputFolder():Void
	{
		var configure = function(project:HXProject) project.assets.push(dataAsset("generated/info.txt", CONTENT, null));

		var packed = pack(HTML5, configure);
		if (packed == null) return;

		Assert.isTrue(output.exists("bin/lib/default.pak"), "the pack wasn't copied");
		assertNothingElseIn("bin", ["index.html", "lib/default.pak", "manifest/default.json"]);

		// And not by a later update, once the file is newer than the output folder
		fixture.write("assets/file.txt", "file text");
		packed = pack(HTML5, configure);
		if (packed == null) return;

		assertNothingElseIn("bin", ["index.html", "lib/default.pak", "manifest/default.json"]);
	}

	// A packed file changed since the last update used to be copied onto the output folder itself
	public function testAPackedFileChangedSinceTheLastUpdateIsPackedAgain():Void
	{
		for (target in [HTML5, WINDOWS])
		{
			if (target == WINDOWS) fixture.targetFlags.set("cpp", "");

			if (pack(target, null) == null) continue;

			fixture.write("assets/file.txt", "changed text");

			var packed = pack(target, null);
			if (packed == null) continue;

			Assert.equals("changed text", packed.read("assets/file.txt"), Std.string(target));
			Assert.isFalse(output.exists("bin/assets/file.txt"), "a packed file was copied on " + Std.string(target));

			fixture.write("assets/file.txt", "file text");
		}
	}

	public function testPackedAssetsAreNotCopiedToANativeOutputFolder():Void
	{
		fixture.targetFlags.set("cpp", "");

		var packed = pack(WINDOWS, function(project) project.assets.push(dataAsset("generated/info.txt", CONTENT, null)));
		if (packed == null) return;

		Assert.isFalse(output.exists("bin/assets/file.txt"), "a packed file was copied");
		Assert.isFalse(output.exists("bin/generated/info.txt"), "packed data was written");
		Assert.isTrue(output.exists("bin/lib/default.pak"), "the pack wasn't copied");

		// And not by a later update, once the file is newer than the output folder
		fixture.write("assets/file.txt", "file text");
		packed = pack(WINDOWS, function(project) project.assets.push(dataAsset("generated/info.txt", CONTENT, null)));
		if (packed == null) return;

		Assert.isFalse(output.exists("bin/assets/file.txt"), "a packed file was copied by a later update");
	}

	// The Android target gave every asset that isn't a template a path again just before it copied
	// them, so a packed asset was copied into the application's assets beside the pack that holds it,
	// and the APK carried it twice (#2594)
	public function testPackedAssetsAreNotCopiedIntoAnAndroidApplication():Void
	{
		var packed = pack(ANDROID, function(project) project.assets.push(dataAsset("generated/info.txt", CONTENT, null)));
		if (packed == null) return;

		var assets = "bin/app/src/main/assets";
		Assert.isTrue(output.exists(assets + "/lib/default.pak"), "the pack wasn't copied");
		Assert.isFalse(output.exists(assets + "/assets/file.txt"), "a packed file was copied beside its pack");
		Assert.isFalse(output.exists(assets + "/generated/info.txt"), "packed data was written beside its pack");
		Assert.equals("file text", packed.read("assets/file.txt"));
	}

	public function testTemplatesAreNotPacked():Void
	{
		var packed = pack(HTML5, function(project) project.assets.push(dataAsset("../haxe/_generated/Generated.hx", "class Generated {}", null, TEMPLATE)));
		if (packed == null) return;

		Assert.isNull(packed.entry("../haxe/_generated/Generated.hx"), "a template was packed");
		Assert.isTrue(output.exists("haxe/_generated/Generated.hx"), "the template wasn't written");
		if (output.exists("haxe/_generated/Generated.hx")) Assert.equals("class Generated {}", output.read("haxe/_generated/Generated.hx"));
	}

	// openfl/swf 3.4.0 gives the classes it generates for a library openfl.utils.AssetType.TEMPLATE, the
	// text "TEMPLATE", which isn't Lime's TEMPLATE, so Lime packs one as text. Packing it ended the update.
	public function testTextOfATypeLimeDoesNotKnowIsPacked():Void
	{
		var packed = pack(HTML5, function(project) project.assets.push(dataAsset("generated/Generated.hx", "class Generated {}", null, cast "TEMPLATE")));
		if (packed == null) return;

		Assert.equals("class Generated {}", packed.read("generated/Generated.hx"));
	}

	public function testAnotherLibrarysDataIsNotPackedIntoTheDefaultLibrary():Void
	{
		var packed = pack(HTML5, function(project) project.assets.push(dataAsset("other/info.txt", CONTENT, null, TEXT, "other")));
		if (packed == null) return;

		Assert.isNull(packed.entry("other/info.txt"), "another library's asset was packed into the default library");
	}

	private function assertNothingElseIn(directory:String, expected:Array<String>, ?pos:haxe.PosInfos):Void
	{
		var found = [];
		list(output.path(directory), "", found);

		var unexpected = [for (file in found) if (expected.indexOf(file) == -1) file];
		Fixture.assertSame([], unexpected, pos);
	}

	private function list(directory:String, prefix:String, found:Array<String>):Void
	{
		if (!FileSystem.exists(directory)) return;

		for (name in FileSystem.readDirectory(directory))
		{
			var path = Path.combine(directory, name);

			if (FileSystem.isDirectory(path))
			{
				list(path, prefix + name + "/", found);
			}
			else
			{
				found.push(prefix + name);
			}
		}
	}

	private function pack(target:Platform, configure:HXProject->Void):Pack
	{
		fixture.target = target;

		try
		{
			output.update('<project>
				<app main="Main" file="MyApplication" />
				<library name="default" type="pak" />
				<assets path="assets/file.txt" />
			</project>', configure);
		}
		catch (e:Dynamic)
		{
			Assert.fail("lime update " + Std.string(target) + " with a packed default library failed: " + e);
			return null;
		}

		var manifest = PlatformFixture.embeddedManifest(output.read("haxe/ManifestResources.hx"), "default");
		Assert.notNull(manifest, "the packed library has no embedded manifest");
		if (manifest == null) return null;

		var file = output.path("obj/libraries/default.pak");
		Assert.isTrue(FileSystem.exists(file), "no pack was written at " + file);
		if (!FileSystem.exists(file)) return null;

		return new Pack(manifest, File.getBytes(file));
	}

	private static function dataAsset(id:String, data:Dynamic, encoding:AssetEncoding, type:AssetType = TEXT, library:String = null):Asset
	{
		var asset = new Asset("", id, type);
		asset.data = data;
		asset.encoding = encoding;
		asset.library = library;
		return asset;
	}
}

private class Pack
{
	private var bytes:Bytes;
	private var manifest:AssetManifest;

	public function new(manifest:AssetManifest, bytes:Bytes)
	{
		this.manifest = manifest;
		this.bytes = bytes;
	}

	public function entry(id:String):Dynamic
	{
		for (asset in manifest.assets)
		{
			if (asset.id == id) return asset;
		}

		return null;
	}

	public function read(id:String):String
	{
		var data = readBytes(id);
		return data != null ? data.toString() : null;
	}

	public function readBytes(id:String):Bytes
	{
		var asset = entry(id);
		Assert.notNull(asset, "the pack's manifest has no \"" + id + "\"");
		if (asset == null) return null;

		return bytes.sub(asset.position, asset.length);
	}
}
