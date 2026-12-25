package lime.tools;

import haxe.rtti.Meta;
import hxp.*;
import lime.tools.AssetHelper;
import lime.tools.CommandHelper;
import lime.tools.SourceWatcher;
import sys.FileSystem;
import sys.io.File;

class PlatformTarget
{
	public var additionalArguments:Array<String>;
	public var buildType:String;
	public var command:String;
	public var noOutput:Bool;
	public var project:HXProject;
	public var targetDirectory:String;
	public var targetFlags:Map<String, String>;
	public var traceEnabled = true;

	public function new(command:String = null, project:HXProject = null, targetFlags:Map<String, String> = null)
	{
		this.command = command;
		this.project = project;
		this.targetFlags = targetFlags;

		buildType = "release";

		if (project != null)
		{
			if (project.debug)
			{
				buildType = "debug";
			}
			else if (project.targetFlags.exists("final"))
			{
				buildType = "final";
			}

			for (haxeflag in project.haxeflags)
			{
				if (haxeflag == "--no-output")
				{
					noOutput = true;
				}
			}
		}
	}

	public function execute(additionalArguments:Array<String>):Void
	{
		// Log.info ("", Log.accentColor + "Using target platform: " + Std.string (project.target).toUpperCase () + Log.resetColor);

		this.additionalArguments = additionalArguments;
		var metaFields = Meta.getFields(Type.getClass(this));

		// known issue: this may not log in `-eval` mode on Linux
		inline function logCommand(command:String):Void
		{
			if (!Reflect.hasField(metaFields, command) || !Reflect.hasField(Reflect.field(metaFields, command), "ignore"))
			{
				Log.info("", "\n" + Log.accentColor + "Running command: " + command.toUpperCase() + Log.resetColor);
			}
		}

		if (project.targetFlags.exists("watch"))
		{
			Log.info("", "\n" + Log.accentColor + "Running command: WATCH" + Log.resetColor);
			watch();
			return;
		}

		if (command == "display")
		{
			display();
		}

		// if (command == "clean" || project.targetFlags.exists ("clean")) {
		if (command == "clean"
			|| (project.targetFlags.exists("clean") && (command == "update" || command == "build" || command == "test")))
		{
			logCommand("CLEAN");
			clean();
		}

		if (command == "rebuild" || project.targetFlags.exists("rebuild"))
		{
			logCommand("REBUILD");

			// hack for now, need to move away from project.rebuild.path, probably

			if (project.targetFlags.exists("rebuild"))
			{
				project.config.set("project.rebuild.path", null);
			}

			rebuild();
		}

		if (command == "update"
				|| ((command == "build" || command == "test") && !project.targetFlags.exists("noupdate")))
		{
			logCommand("update");

			_touchedFiles = [];
			ProjectHelper.copiedTemplates = [];
			update();

			deleteStaleFiles(_touchedFiles);
			_touchedFiles = null;
			ProjectHelper.copiedTemplates = null;
		}

		if (command == "build" || command == "test")
		{
			CommandHelper.executeCommands(project.preBuildCallbacks);

			logCommand("build");
			build();

			CommandHelper.executeCommands(project.postBuildCallbacks);
		}

		if (command == "deploy")
		{
			logCommand("deploy");
			deploy();
		}

		if (command == "install" || command == "run" || command == "test")
		{
			logCommand("install");
			install();
		}

		if (command == "run" || command == "rerun" || command == "test")
		{
			logCommand("run");
			run();
		}

		if ((command == "test" || command == "trace" || command == "run" || command == "rerun") && (traceEnabled || command == "trace"))
		{
			logCommand("trace");
			this.trace();
		}

		if (command == "uninstall")
		{
			logCommand("UNINSTALL");
			uninstall();
		}
	}

	// Command implementations

	@ignore public function build():Void {}

	public function clean():Void
	{
		if (FileSystem.exists(targetDirectory))
		{
			System.removeDirectory(targetDirectory);
		}
	}

	@ignore public function deploy():Void {}

	@ignore public function display():Void {}

	@ignore public function install():Void {}

	@ignore public function rebuild():Void {}

	@ignore public function run():Void {}

	@ignore public function trace():Void {}

	@ignore public function uninstall():Void {}

	@ignore public function update():Void {}

	public function watch():Void
	{
		var hxml = getDisplayHXML();
		if (hxml == null)
		{
			return;
		}

		var dirs = hxml.getClassPaths(true);

		var outputPath = Path.combine(Sys.getCwd(), project.app.path);
		dirs = dirs.filter(function(dir)
		{
			return (!Path.startsWith(dir, outputPath));
		});

		// hxp's System.watch runs a Node.js script that Lime no longer bundles. The command is
		// run with its arguments apart, as a project's path may have spaces in it
		var args = ProjectHelper.getCurrentCommandArgs();
		var command = args.shift();
		SourceWatcher.watch(command, args, dirs);
	}

	// Common functionality used by subclasses

	/**
		Copies all embedded assets into a temporary directory and sets their
		`sourcePath`. This must happen before generating template contexts.
	**/
	private function prepareEmbeddedAssets():Void
	{
		var embedDirectory = Path.combine(targetDirectory, "obj/tmp");

		for (asset in project.assets)
		{
			if (asset.type != AssetType.TEMPLATE && asset.embed == true && asset.sourcePath == "")
			{
				var path = Path.combine(embedDirectory, asset.targetPath);
				System.mkdir(Path.directory(path));
				AssetHelper.copyAsset(asset, path);
				asset.sourcePath = path;
			}
		}
	}

	/**
		Copies all non-embedded assets into the given directories.
		@param outputDirectory The root directory for template assets.
		@param assetDirectory The root directory for non-template assets. If not
		an absolute path, interpreted relative to `outputDirectory`. If null,
		defaults to `outputDirectory`.
		@param context What template assets are filled in with: the platform's
		own context, so they see the same values as its other templates. If
		null, the project's is built once, when the first template asset needs it.
	**/
	private function copyProjectAssets(outputDirectory:String, assetDirectory:String = null, context:Dynamic = null)
	{
		if (assetDirectory == null)
		{
			assetDirectory = outputDirectory;
		}
		else if (!StringTools.startsWith(assetDirectory, targetDirectory))
		{
			assetDirectory = Path.combine(outputDirectory, assetDirectory);
		}

		for (asset in project.assets)
		{
			// An asset packed into its library's pack has no file of its own
			if (asset.targetPath == null) continue;

			var path = Path.combine(assetDirectory, asset.targetPath);

			if (asset.type == AssetType.TEMPLATE)
			{
				path = Path.combine(outputDirectory, asset.targetPath);
				System.mkdir(Path.directory(path));
				// Building the project's context opens every font asset for its name
				if (context == null) context = project.templateContext;
				AssetHelper.copyAsset(asset, path, context);
			}
			else if (asset.embed == true)
			{
				if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				{
					System.deleteFile(path);
				}
			}
			else
			{
				System.mkdir(Path.directory(path));
				AssetHelper.copyAssetIfNewer(asset, path);
				// Not every target has its assets in the bin folder, where deleteStaleFiles() takes them to be
				if (_touchedFiles != null) _touchedFiles.push(path);
			}
		}
	}

	private function getDisplayHXML():HXML
	{
		return null;
	}

	// Functions to track and delete stale files

	/**
		Files that were copied into the output directory due to something in
		project.xml, but which might not be included next time.

		`PlatformTarget` will handle assets and templates, but subclasses are
		responsible for adding any other files they copy (e.g., dependencies).
	**/
	private var _touchedFiles:Array<String> = null;

	/**
		Calls `System.copyIfNewer()` with the given arguments, then records the
		file in `_touchedFiles`. See `_touchedFiles` for information about what
		needs to be recorded.
	**/
	private function copyIfNewer(source:String, destination:String):Void
	{
		System.copyIfNewer(source, destination);

		if (_touchedFiles != null)
		{
			_touchedFiles.push(destination);
		}
	}

	private function deleteStaleFiles(touchedFiles:Array<String>):Void
	{
		if (project.defines.exists("lime-ignore-stale-files")) return;

		for (asset in project.assets)
		{
			touchedFiles.push(targetDirectory + "/bin/" + asset.targetPath);
		}

		var record:String = targetDirectory + "/.files";
		if (FileSystem.exists(record))
		{
			// A file of the project's that replaced one of Lime's templates, and was taken out since, has
			// Lime's own written in its place by this update
			var templates = new Map<String, Bool>();

			if (ProjectHelper.copiedTemplates != null)
			{
				for (template in ProjectHelper.copiedTemplates)
				{
					templates.set(Path.normalize(template), true);
				}
			}

			// A project can have thousands of files, so each of the last update's is looked up rather than searched for
			var touched = new Map<String, Bool>();
			var touchedNames = new Map<String, String>();

			for (file in touchedFiles)
			{
				touched.set(file, true);
				var name = file.toLowerCase();
				if (!touchedNames.exists(name)) touchedNames.set(name, file);
			}

			for (oldFile in File.getContent(record).split("\n"))
			{
				if (oldFile.length > 0 && !touched.exists(oldFile) && !templates.exists(Path.normalize(oldFile))
					&& !renameToTouchedFile(oldFile, touchedNames.get(oldFile.toLowerCase())))
				{
					System.deleteFile(oldFile);
				}
			}
		}

		File.saveContent(record, touchedFiles.join("\n"));
	}

	/**
		Where file names ignore case, a file whose name only changed its case is still the file that
		was there, under its old name. This gives it the new one, and returns whether it was such a
		file, which must not be deleted. `file` is the one of the touched files whose name is the same
		but for its case, or null.
	**/
	private function renameToTouchedFile(oldFile:String, file:String):Bool
	{
		if (file == null || System.hostPlatform == LINUX || !FileSystem.exists(oldFile)) return false;

		var oldName = Path.withoutDirectory(oldFile);
		var name = Path.withoutDirectory(file);
		var names = FileSystem.readDirectory(Path.directory(oldFile));

		// Both are there on a disk that tells them apart, as one of a Mac's can
		if (oldName != name && names.indexOf(oldName) > -1 && names.indexOf(name) > -1) return false;

		if (names.indexOf(name) == -1) FileSystem.rename(oldFile, file);
		return true;
	}

	/**
		Calls `System.recursiveCopy()` with the given arguments, then records
		the files in `_touchedFiles`. See `_touchedFiles` for information about
		what needs to be recorded.
	**/
	private function recursiveCopy(source:String, destination:String, context:Dynamic = null, process:Bool = true):Void
	{
		System.recursiveCopy(source, destination, context, process);

		if (_touchedFiles == null || !FileSystem.exists(source)) return;

		function recurse(source:String, destination:String):Void
		{
			for (file in FileSystem.readDirectory(source))
			{
				if (file.charAt(0) == ".") continue;

				if (FileSystem.isDirectory(source + "/" + file))
				{
					recurse(source + "/" + file, destination + "/" + file);
				}
				else
				{
					_touchedFiles.push(destination + "/" + file);
				}
			}
		}

		recurse(source, destination);
	}
}
