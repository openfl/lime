package lime.media;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end

/**
	The `AudioOutputDevice` class describes an audio output device, such as
	speakers or headphones, that sound can play through.

	@see lime.media.AudioManager.outputDevices
	@see lime.media.AudioManager.setOutputDevice
**/
class AudioOutputDevice
{
	/**
		The backend identifier for this device, when one is available.
	**/
	public var id(default, null):String;

	/**
		Whether this device is the system's default audio output device.
	**/
	public var isDefault(default, null):Bool;

	/**
		The user-visible name of this audio output device.
	**/
	public var name(default, null):String;

	/**
		Creates a new `AudioOutputDevice` instance.
	**/
	public function new(name:String = null, id:String = null, isDefault:Bool = false)
	{
		this.name = name;
		this.id = id != null ? id : name;
		this.isDefault = isDefault;
	}
}
