/**
	Bounds on how quickly or how evenly something happens. A test holds the behaviour itself with a bound
	that a loaded CI runner keeps to, several times what a working Lime takes or wide of it, and that a
	broken one still misses. The tight bound, which a busy runner's stalls can take a working Lime past, is
	held only where the tests are built with `lime_strict_timing`, as soak.py builds them, running them over
	and over to count how often each one misses. soak.py runs native builds only, so an HTML5 test's tight
	bound is held only in a browser build made by hand with `-Dlime_strict_timing`.

	`atMost` is for a ceiling and `atLeast` for a floor. Each throws where its pair is the wrong way round,
	so a swap fails the first run rather than leaving a tight bound in CI or a loose one in soak.
**/
class StrictTiming
{
	/** Whether the tight bounds are held: the tests were built with `lime_strict_timing` **/
	public static inline var ENABLED = #if lime_strict_timing true #else false #end;

	/** A ceiling: `strict` where the tight bounds are held, and the higher `wide` everywhere else **/
	public static function atMost(strict:Float, wide:Float):Float
	{
		if (wide < strict) throw "StrictTiming.atMost(" + strict + ", " + wide + "): the wide ceiling is below the strict one";
		return #if lime_strict_timing strict #else wide #end;
	}

	/** A floor: `strict` where the tight bounds are held, and the lower `wide` everywhere else **/
	public static function atLeast(strict:Float, wide:Float):Float
	{
		if (wide > strict) throw "StrictTiming.atLeast(" + strict + ", " + wide + "): the wide floor is above the strict one";
		return #if lime_strict_timing strict #else wide #end;
	}
}
