import hxp.Path;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;
import utils.CreateTemplate;

/**
	`lime create` from a haxelib install of Lime. The haxelib package is uploaded with
	`actions/upload-artifact`, which leaves out hidden files, so each test makes a Lime of
	the templates it needs without them, as the package holds them, and creates from it.
**/
class CreateTemplateTest extends Test
{
	private var cwd:String;
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		cwd = Sys.getCwd();
		fixture = new Fixture();
	}

	public function teardown():Void
	{
		Sys.setCwd(cwd);
		fixture.dispose();
	}

	public function testANewProjectHasTheAssetsFolderItsProjectNames():Void
	{
		packagedLime(["project"]);

		var folder = Path.combine(fixture.directory, "Game");
		CreateTemplate.createProject(["project", "Game", folder], new Map(), null);

		Assert.isTrue(FileSystem.exists(Path.combine(folder, "project.xml")), "the project was not created");
		Assert.stringContains("<assets path=\"Assets\"", File.getContent(Path.combine(folder, "project.xml")));

		var assets = Path.combine(folder, "Assets");
		Assert.isTrue(FileSystem.exists(assets) && FileSystem.isDirectory(assets), "the Assets folder the project names was not made");
	}

	public function testANewExtensionHasTheTemplatesGitignore():Void
	{
		packagedLime(["extension"]);

		Sys.setCwd(fixture.directory);
		CreateTemplate.createExtension(["extension", "TestExtension"], new Map());
		Sys.setCwd(cwd);

		var folder = Path.combine(fixture.directory, "TestExtension");
		var gitignore = Path.combine(folder, ".gitignore");

		Assert.isTrue(FileSystem.exists(gitignore), "the extension has no .gitignore");
		Assert.isFalse(FileSystem.exists(Path.combine(folder, "gitignore")), "the template's gitignore was not renamed");

		if (FileSystem.exists(gitignore))
		{
			Assert.equals(File.getContent(Path.combine(LimeRepo.path(), "templates/extension/gitignore")), File.getContent(gitignore));
		}
	}

	/**
		A Lime haxelib as the package holds it: an `include.xml` that names its templates, and
		the templates named, copied from this checkout without their hidden files.
	**/
	private function packagedLime(templates:Array<String>):Void
	{
		var lime = fixture.addHaxelib("lime", '<?xml version="1.0" encoding="utf-8"?>\n<project>\n\t<templatePath name="templates" />\n</project>\n');

		for (template in templates)
		{
			copyWithoutHiddenFiles(Path.combine(LimeRepo.path(), "templates/" + template), Path.combine(lime, "templates/" + template));
		}
	}

	private static function copyWithoutHiddenFiles(source:String, destination:String):Void
	{
		FileSystem.createDirectory(destination);

		for (name in FileSystem.readDirectory(source))
		{
			if (StringTools.startsWith(name, ".")) continue;

			var from = Path.combine(source, name);
			var to = Path.combine(destination, name);

			if (FileSystem.isDirectory(from))
			{
				copyWithoutHiddenFiles(from, to);
			}
			else
			{
				File.copy(from, to);
			}
		}
	}
}
