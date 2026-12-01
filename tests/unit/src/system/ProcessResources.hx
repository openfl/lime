package system;

#if (sys && target.threaded)
import haxe.io.Bytes;

/**
	What the test process holds of the system: its open handles (files on Linux), threads, private memory, and on
	Windows its USER and GDI objects, which a window, cursor, icon or menu takes and which run out at 10,000 a process.
	The leak tests take a sample before and after doing something many times. Where these can't be read, `supported`
	is false and every count is 0.
**/
class ProcessResources
{
	public var handles(default, null):Int = 0;
	public var threads(default, null):Int = 0;
	public var privateBytes(default, null):Float = 0;
	public var userObjects(default, null):Int = 0;
	public var gdiObjects(default, null):Int = 0;

	private static var shell:sys.io.Process;
	private static var shellFailed:Bool;

	private function new() {}

	/** Whether this system's resources can be read **/
	public static var supported(get, never):Bool;

	/** The resources the process holds now, after a full collection, so what nothing refers to has been finalized **/
	public static function sample():ProcessResources
	{
		collect();
		collect();

		var sample = new ProcessResources();

		if (Sys.systemName() == "Windows")
		{
			var line = ask();
			if (line != null)
			{
				var values = line.split(" ");
				sample.handles = Std.parseInt(values[0]);
				sample.threads = Std.parseInt(values[1]);
				sample.privateBytes = Std.parseFloat(values[2]);
				sample.userObjects = Std.parseInt(values[3]);
				sample.gdiObjects = Std.parseInt(values[4]);
			}
		}
		else if (Sys.systemName() == "Linux")
		{
			// Neko reads /proc files as empty with getContent
			var input = sys.io.File.read("/proc/self/status", false);
			var text = input.readAll().toString();
			input.close();
			for (line in text.split("\n"))
			{
				var parts = ~/\s+/g.split(StringTools.trim(line));
				if (parts.length < 2) continue;
				switch (parts[0])
				{
					case "Threads:":
						sample.threads = Std.parseInt(parts[1]);
					case "RssAnon:":
						sample.privateBytes = Std.parseFloat(parts[1]) * 1024;
					default:
				}
			}
			sample.handles = sys.FileSystem.readDirectory("/proc/self/fd").length;
		}

		return sample;
	}

	/** Each count's change from `before` to this sample, for a message **/
	public function since(before:ProcessResources):String
	{
		return 'handles ${before.handles} to ${handles}, threads ${before.threads} to ${threads}, USER objects ${before.userObjects} to ${userObjects}, GDI objects ${before.gdiObjects} to ${gdiObjects}, private memory ${megabytes(before.privateBytes)} to ${megabytes(privateBytes)}';
	}

	public static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}

	public static function megabytes(bytes:Float):String
	{
		return (Math.round(bytes / 1048576 * 10) / 10) + " MB";
	}

	private static function get_supported():Bool
	{
		return switch (Sys.systemName())
		{
			case "Windows": ask() != null;
			case "Linux": sys.FileSystem.exists("/proc/self/status");
			default: false;
		}
	}

	/**
		A line of counts from a PowerShell that stays open for the whole run, as starting one takes half a second.
		It reads them from the process that started it, which is this one, and answers each line it is sent
	**/
	private static function ask():String
	{
		if (shellFailed) return null;

		try
		{
			if (shell == null)
			{
				var script = [
					"$ProgressPreference = 'SilentlyContinue'",
					"Add-Type -Name G -Namespace LimeTest -MemberDefinition '[DllImport(\"user32.dll\")] public static extern int GetGuiResources(IntPtr process, int flags);'",
					"$parent = (Get-CimInstance Win32_Process -Filter \"ProcessId=$PID\").ParentProcessId",
					"$p = [Diagnostics.Process]::GetProcessById($parent)",
					"while (($line = [Console]::In.ReadLine()) -ne $null) { $p.Refresh(); [Console]::Out.WriteLine((\"{0} {1} {2} {3} {4}\" -f $p.HandleCount, $p.Threads.Count, $p.PrivateMemorySize64, [LimeTest.G]::GetGuiResources($p.Handle, 1), [LimeTest.G]::GetGuiResources($p.Handle, 0))); [Console]::Out.Flush() }"
				].join("\n");

				// Encoded, as the quotes in it would not survive the command line
				var utf16 = Bytes.alloc(script.length * 2);
				for (i in 0...script.length)
				{
					utf16.set(i * 2, script.charCodeAt(i) & 0xFF);
					utf16.set(i * 2 + 1, script.charCodeAt(i) >> 8);
				}

				shell = new sys.io.Process("powershell", ["-NoProfile", "-NonInteractive", "-EncodedCommand", haxe.crypto.Base64.encode(utf16)]);
			}

			shell.stdin.writeString("sample\n");
			shell.stdin.flush();

			// Lines that aren't five numbers are PowerShell's own, such as the start of its progress records
			for (i in 0...20)
			{
				var line = StringTools.trim(shell.stdout.readLine());
				if (~/^\d+ \d+ \d+ \d+ \d+$/.match(line)) return line;
			}
		}
		catch (e:Dynamic)
		{
			trace("The process's resources could not be read: " + e);
		}

		shellFailed = true;
		return null;
	}
}
#end
