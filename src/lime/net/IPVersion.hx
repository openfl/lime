package lime.net;

/**
	The version of the Internet Protocol an address belongs to.
**/
enum abstract IPVersion(String) from String to String
{
	/**
		An IPv4 address, such as `192.168.0.1`.
	**/
	var IPV4 = "IPv4";
	/**
		An IPv6 address, such as `fe80::1`.
	**/
	var IPV6 = "IPv6";
}
