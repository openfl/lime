package lime.tools;

class Keystore
{
	public var alias:String;
	public var aliasPassword:String;
	public var password:String;
	public var path:String;
	public var type:String;

	public function new(path:String = null, password:String = null, alias:String = null, aliasPassword:String = null)
	{
		this.path = path;
		this.password = password;
		this.alias = alias;
		this.aliasPassword = aliasPassword;
	}

	public function clone():Keystore
	{
		var keystore = new Keystore(path, password, alias, aliasPassword);
		keystore.type = type;
		return keystore;
	}

	public function merge(keystore:Keystore):Void
	{
		if (keystore != null)
		{
			if (keystore.path != null && keystore.path != "") path = keystore.path;
			if (keystore.type != null) type = keystore.type;
			if (keystore.password != null) password = keystore.password;
			if (keystore.alias != null) alias = keystore.alias;
			if (keystore.aliasPassword != null) aliasPassword = keystore.aliasPassword;
			if (keystore.type != null) type = keystore.type;
		}
	}
}
