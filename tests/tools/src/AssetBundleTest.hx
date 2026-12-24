import haxe.Serializer;
import haxe.Json;
import lime.tools.AssetType;
import lime.tools.HXProject;
import lime.utils.AssetManifest;
import utest.Assert;
import utest.Test;

/**
	A folder whose name ends in ".bundle" is an asset library of its own when it holds a library.json, the
	manifest `Assets.loadLibrary("name.bundle")` reads: the library is named after the folder, and its assets
	are those the manifest names. A bundle without one is an ordinary folder.
**/
class AssetBundleTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();

		fixture.write("Main.hx", "class Main {}");
		writeBundle("assets/pack.bundle");
		fixture.write("assets/beside.txt", "beside");
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testABundleIsALibraryOfTheAssetsItsManifestNames():Void
	{
		assertBundle(fixture.parse('<project>
			<assets path="assets/pack.bundle" />
		</project>'), "assets/pack.bundle", "assets/pack.bundle");
	}

	public function testABundleCanBeRenamed():Void
	{
		assertBundle(fixture.parse('<project>
			<assets path="assets/pack.bundle" rename="lib/pack.bundle" embed="false" />
		</project>'), "assets/pack.bundle", "lib/pack.bundle", false);
	}

	public function testABundleInAnAssetsFolderIsALibraryToo():Void
	{
		var project = fixture.parse('<project>
			<assets path="assets" rename="out" />
		</project>');

		assertBundle(project, "assets/pack.bundle", "out/pack.bundle");

		var beside = Fixture.findAsset(project, "out/beside.txt");
		Assert.notNull(beside);
		if (beside != null) Assert.isNull(beside.library);
	}

	// Without a library.json, or with one that isn't a manifest, a bundle is a folder like any other
	public function testABundleWithoutAManifestIsAFolder():Void
	{
		fixture.write("plain/one.bundle/a.txt", "a");
		fixture.write("plain/one.bundle/sub/b.txt", "b");

		var project = fixture.parse('<project>
			<assets path="plain/one.bundle" library="mine" glyphs="48-57" />
		</project>');

		Fixture.assertSame(["plain/one.bundle/a.txt", "plain/one.bundle/sub/b.txt"], Fixture.targetPaths(project));

		for (asset in project.assets)
		{
			Assert.equals("mine", asset.library);
			Assert.equals("48-57", asset.glyphs);
		}

		fixture.write("plain/one.bundle/library.json", "not a manifest");
		project = fixture.parse('<project>
			<assets path="plain" rename="out" include="*.txt" />
		</project>');

		Fixture.assertSame(["out/one.bundle/a.txt", "out/one.bundle/sub/b.txt"], Fixture.targetPaths(project));
	}

	// A bundle can bring a project file, for the haxelib or flags its library needs
	public function testABundlesIncludeXmlIsAddedToTheProject():Void
	{
		fixture.write("assets/pack.bundle/include.xml", '<project>
			<haxedef name="toolstest-pack" />
		</project>');

		var project = fixture.parse('<project>
			<assets path="assets" />
		</project>');

		Assert.isTrue(project.haxedefs.exists("toolstest-pack"));
	}

	// An HTML5 application holds the bundle's manifest, and finds its assets from the folder they were copied to
	public function testAnHtml5BundlesAssetsAreFoundFromTheApplication():Void
	{
		var output = new PlatformFixture(fixture);
		fixture.target = HTML5;
		fixture.write("shared/extra.xml", '<project>
			<assets path="inner.bundle" rename="inner.bundle" />
		</project>');
		writeBundle("shared/inner.bundle");

		output.update('<project>
			<app main="Main" file="MyApplication" />
			<include path="shared/extra.xml" />
			<assets path="assets/pack.bundle" rename="lib/pack.bundle" />
		</project>');

		var resources = output.read("haxe/ManifestResources.hx");

		for (name in ["lib/pack.bundle", "inner.bundle"])
		{
			var manifest = PlatformFixture.embeddedManifest(resources, name);
			Assert.notNull(manifest, name + " isn't registered");
			if (manifest == null) continue;

			var root = (manifest.rootPath != null && manifest.rootPath != "") ? manifest.rootPath + "/" : "";

			for (asset in manifest.assets)
			{
				Assert.isTrue(output.exists("bin/" + root + asset.path), name + " looks for " + asset.id + " at " + root + asset.path);
			}
		}
	}

	private function assertBundle(project:HXProject, source:String, target:String, embed:Null<Bool> = null, ?pos:haxe.PosInfos):Void
	{
		var manifest = Fixture.findAsset(project, target + "/library.json");
		Assert.notNull(manifest, "the bundle's manifest isn't an asset", pos);
		if (manifest == null) return;

		Assert.equals(AssetType.MANIFEST, manifest.type, pos);
		Assert.equals(source + "/library.json", manifest.sourcePath, pos);
		Assert.equals(target, manifest.library, pos);
		Assert.equals(embed, manifest.embed, pos);
		Assert.equals(2, AssetManifest.parse(manifest.data).assets.length, pos);

		var logo = Fixture.findAsset(project, target + "/images/logo.png");
		Assert.notNull(logo, "the bundle's image isn't an asset", pos);
		if (logo != null)
		{
			Assert.equals(source + "/images/logo.png", logo.sourcePath, pos);
			Assert.equals("logo", logo.id, pos);
			Assert.equals(AssetType.IMAGE, logo.type, pos);
			Assert.equals(target, logo.library, pos);
			Assert.equals(embed, logo.embed, pos);
		}

		Assert.notNull(Fixture.findAsset(project, target + "/readme.txt"), pos);
		// A file the manifest doesn't name isn't part of the library
		Assert.isNull(Fixture.findAsset(project, target + "/unnamed.txt"), pos);
	}

	private function writeBundle(path:String):Void
	{
		fixture.write(path + "/images/logo.png", "logo");
		fixture.write(path + "/readme.txt", "readme");
		fixture.write(path + "/unnamed.txt", "unnamed");
		fixture.write(path + "/library.json", Json.stringify({
			version: 2,
			name: null,
			assets: Serializer.run(([{id: "logo", path: "images/logo.png", type: "IMAGE", size: 4}, {id: "readme", path: "readme.txt", type: "TEXT", size: 6}] : Array<Dynamic>))
		}));
	}
}
