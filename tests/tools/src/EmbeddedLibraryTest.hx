import lime.tools.Platform;
import utest.Assert;
import utest.Test;

/**
	`<library name="..." embed="true" />` embeds the library's asset manifest in the
	application, as the default library's is on HTML5, so the generated ManifestResources
	registers the library when the application starts. It is then found and loaded without
	its manifest being loaded first, and with `preload="true"` it is preloaded with the
	default library rather than after it. A library that isn't marked to embed still has its
	manifest loaded from a file. (#1386)
**/
class EmbeddedLibraryTest extends Test
{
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
		fixture.write("assets/main/a.txt", "main");
		fixture.write("assets/preloader/logo.png", "png bytes");
		fixture.write("assets/preloader/label.txt", "label");

		output = new PlatformFixture(fixture);
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testAnEmbeddedLibraryIsRegisteredWhenAnHtml5ApplicationStarts():Void
	{
		update(HTML5, '<library name="preloader" embed="true" />');

		var resources = output.read("haxe/ManifestResources.hx");
		var manifest = PlatformFixture.embeddedManifest(resources, "preloader");

		Assert.notNull(manifest, "the library's manifest isn't embedded");
		Assert.isFalse(resources.indexOf('Assets.libraryPaths["preloader"]') > -1, "the library's manifest is still loaded from a file");
		if (manifest == null) return;

		Fixture.assertSame(["preloader/label.txt", "preloader/logo.png"], ids(manifest.assets));
	}

	public function testAnEmbeddedHtml5LibrarysAssetsAreFoundFromTheApplication():Void
	{
		update(HTML5, '<library name="preloader" embed="true" />');

		var manifest = PlatformFixture.embeddedManifest(output.read("haxe/ManifestResources.hx"), "preloader");
		Assert.notNull(manifest);
		if (manifest == null) return;

		// Embedded, the manifest is read from the application's root, not from manifest/
		Assert.isNull(manifest.rootPath, "the embedded manifest has a root path of its own");

		for (asset in manifest.assets)
		{
			Assert.isTrue(output.exists("bin/" + asset.path), "bin/" + asset.path + " wasn't copied, or the manifest names another path for " + asset.id);
		}
	}

	public function testAnEmbeddedLibraryThatPreloadsIsPreloadedWithTheDefaultLibrary():Void
	{
		update(HTML5, '<library name="preloader" embed="true" preload="true" />');

		var resources = output.read("haxe/ManifestResources.hx");
		var registered = resources.indexOf('Assets.registerLibrary ("preloader"');
		var preloaded = resources.indexOf('library = Assets.getLibrary ("preloader");');

		// ManifestResources preloads a library it has registered with the default library, and
		// one it only knows by name once those have loaded
		Assert.isTrue(registered > -1, "the library isn't registered when the application starts");
		Assert.isTrue(preloaded > -1, "the library isn't preloaded");
		Assert.isTrue(registered < preloaded, "the library is registered after it is looked for to preload");
		Assert.isTrue(resources.indexOf('Assets.registerLibrary ("default"') > -1, "the default library isn't registered when the application starts");
	}

	public function testLibrariesNotMarkedToEmbedStillLoadTheirManifestFromAFile():Void
	{
		update(HTML5, '<library name="preloader" embed="false" preload="true" />');

		var resources = output.read("haxe/ManifestResources.hx");

		Assert.isNull(PlatformFixture.embeddedManifest(resources, "preloader"), "a library with embed=\"false\" has its manifest embedded");
		Assert.isTrue(resources.indexOf('Assets.libraryPaths["preloader"] = rootPath + "manifest/preloader.json";') > -1);
		Assert.isTrue(output.exists("bin/manifest/preloader.json"));

		// And without the attribute, as before
		fixture.dispose();
		setup();
		update(HTML5, '<library name="preloader" />');

		resources = output.read("haxe/ManifestResources.hx");
		Assert.isNull(PlatformFixture.embeddedManifest(resources, "preloader"), "a library without embed has its manifest embedded");
		Assert.isTrue(resources.indexOf('Assets.libraryPaths["preloader"] = rootPath + "manifest/preloader.json";') > -1);
		Assert.isTrue(output.exists("bin/manifest/preloader.json"));
	}

	public function testTheDefaultHtml5LibraryIsStillEmbedded():Void
	{
		update(HTML5, '<library name="preloader" embed="true" />');

		var manifest = PlatformFixture.embeddedManifest(output.read("haxe/ManifestResources.hx"), "default");
		Assert.notNull(manifest);
		if (manifest != null) Fixture.assertSame(["main/a.txt"], ids(manifest.assets));
	}

	public function testAnEmbeddedLibraryIsRegisteredWhenANativeApplicationStarts():Void
	{
		fixture.targetFlags.set("cpp", "");
		update(WINDOWS, '<library name="preloader" embed="true" />');

		var resources = output.read("haxe/ManifestResources.hx");
		var manifest = PlatformFixture.embeddedManifest(resources, "preloader");

		Assert.notNull(manifest, "the library's manifest isn't embedded");
		Assert.isFalse(resources.indexOf('Assets.libraryPaths["preloader"]') > -1, "the library's manifest is still loaded from a file");
		if (manifest == null) return;

		Assert.isNull(manifest.rootPath, "the embedded manifest has a root path of its own");

		// The library's assets are not embedded with it: they are still files beside the application
		for (asset in manifest.assets)
		{
			Assert.notNull(asset.path, asset.id + " has no path");
			Assert.isFalse(Reflect.hasField(asset, "className"), asset.id + " is embedded");
		}
	}

	public function testANativeLibraryNotMarkedToEmbedStillLoadsItsManifestFromAFile():Void
	{
		fixture.targetFlags.set("cpp", "");
		update(WINDOWS, '<library name="preloader" />');

		var resources = output.read("haxe/ManifestResources.hx");

		Assert.isNull(PlatformFixture.embeddedManifest(resources, "preloader"));
		Assert.isTrue(resources.indexOf('Assets.libraryPaths["preloader"] = rootPath + "manifest/preloader.json";') > -1);
	}

	private function update(target:Platform, library:String):Void
	{
		fixture.target = target;
		output.update('<project>
			<app main="Main" file="MyApplication" />
			' + library + '
			<assets path="assets/main" rename="main" />
			<assets path="assets/preloader" rename="preloader" library="preloader" />
		</project>');
	}

	private static function ids(assets:Array<Dynamic>):Array<String>
	{
		var ids = [for (asset in assets) (asset.id : String)];
		ids.sort(Reflect.compare);
		return ids;
	}
}
