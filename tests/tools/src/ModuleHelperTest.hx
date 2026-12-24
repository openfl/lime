import hxp.Path;
import lime.tools.HXProject;
import lime.tools.ModuleData;
import lime.tools.ModuleHelper;
import sys.FileSystem;
import utest.Assert;
import utest.Test;

/**
	`<module name="" source="" />`, which compiles part of an HTML5 application to a script of its own:
	each class in the module's source folder goes into the module, by its full name, and the application
	links the module's script and leaves its classes out.
**/
class ModuleHelperTest extends Test
{
	private var fixture:Fixture;

	public function new()
	{
		super();
	}

	public function setup():Void
	{
		fixture = new Fixture();
		fixture.target = HTML5;
	}

	public function teardown():Void
	{
		fixture.dispose();
	}

	public function testAModuleHoldsEveryClassInItsSourceFolder():Void
	{
		writeClasses("modules", ["Start", "levels.First", "levels.boss.Last"]);
		fixture.write("modules/levels/notes.txt", "");

		var module = module('<module name="levels" source="modules" />', "levels");
		Fixture.assertSame(["Start", "levels.First", "levels.boss.Last"], classes(module));
		Assert.isTrue(module.haxeflags.indexOf("-cp modules") > -1, Std.string(module.haxeflags));
	}

	// Only the start of a path is the source folder. Its name can be in the path of a class too
	public function testAClassKeepsItsNameWhereItHoldsTheNameOfTheSourceFolder():Void
	{
		writeClasses("lib", ["Calibrator", "lib.Tools", "game.lib.Item"]);

		Fixture.assertSame(["Calibrator", "game.lib.Item", "lib.Tools"], classes(module('<module name="extra" source="lib" />', "extra")));
	}

	public function testAPackageNarrowsAModuleToItsClasses():Void
	{
		writeClasses("modules", ["Start", "game.levels.First", "game.levels.boss.Last", "game.Player"]);

		Fixture.assertSame(["game.levels.First", "game.levels.boss.Last"],
			classes(module('<module name="levels" source="modules" package="game.levels" />', "levels")));
	}

	public function testExcludedClassesAndPackagesAreLeftOut():Void
	{
		writeClasses("modules", ["Start", "Skipped", "levels.First", "editor.Tool"]);

		Fixture.assertSame(["Start", "levels.First"], classes(module('<module name="levels" source="modules" exclude="Skipped|editor" />', "levels")));
	}

	public function testTheApplicationLinksEachModuleAndLeavesItsClassesOut():Void
	{
		writeClasses("modules", ["levels.First", "Start"]);
		var xml = '<project><module name="levels" source="modules"><include type="levels.data" /><exclude type="Main" /></module></project>';

		var project:HXProject = fixture.parse(xml);
		ModuleHelper.updateProject(project);
		Fixture.assertSame(["./lib/levels.js"], [for (dependency in project.dependencies) dependency.name]);

		// Shorter names come first, as each is a filter that matches what starts with it
		var macros = [for (flag in project.haxeflags) if (flag.indexOf("ModuleHelper.exclude") > -1) flag];
		Assert.equals(1, macros.length, Std.string(project.haxeflags));
		Assert.stringContains("['Main','Start','levels.data','levels.First']", macros.join(""));

		project = fixture.parse(xml);
		project.targetFlags = ["final" => ""];
		ModuleHelper.updateProject(project);
		Fixture.assertSame(["./lib/levels.min.js"], [for (dependency in project.dependencies) dependency.name]);
	}

	public function testAProjectWithoutModulesIsLeftAsItIs():Void
	{
		var project:HXProject = fixture.parse("<project />");
		var flags = project.haxeflags.copy();
		ModuleHelper.updateProject(project);

		Fixture.assertSame(flags, project.haxeflags);
		Assert.equals(0, project.dependencies.length);
	}

	private function module(element:String, name:String):ModuleData
	{
		var project:HXProject = fixture.parse("<project>" + element + "</project>");
		return project.modules.get(name);
	}

	private function writeClasses(folder:String, names:Array<String>):Void
	{
		for (name in names)
		{
			fixture.write(folder + "/" + StringTools.replace(name, ".", "/") + ".hx", "");
		}
	}

	private static function classes(module:ModuleData):Array<String>
	{
		var names = module.classNames.copy();
		names.sort(Reflect.compare);
		return names;
	}
}
