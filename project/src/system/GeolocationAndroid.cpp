#include <system/Geolocation.h>
#include <jni.h>
#include <SDL.h>


#ifdef __GNUC__
#define JAVA_EXPORT __attribute__ ((visibility("default"))) JNIEXPORT
#else
#define JAVA_EXPORT JNIEXPORT
#endif


namespace lime {


	// org.haxe.lime.Geolocation, found from SDL's thread, where Lime calls it, which finds the application's classes
	static jclass geolocationClass = 0;


	static JNIEnv* GetEnv () {

		return (JNIEnv*)SDL_AndroidGetJNIEnv ();

	}


	static jclass GetClass (JNIEnv* env) {

		if (!geolocationClass && env) {

			jclass local = env->FindClass ("org/haxe/lime/Geolocation");

			if (local) {

				geolocationClass = (jclass)env->NewGlobalRef (local);
				env->DeleteLocalRef (local);

			} else if (env->ExceptionCheck ()) {

				env->ExceptionClear ();

			}

		}

		return geolocationClass;

	}


	static jmethodID GetMethod (JNIEnv* env, jclass cls, const char* name, const char* signature) {

		jmethodID method = env->GetStaticMethodID (cls, name, signature);
		if (!method && env->ExceptionCheck ()) env->ExceptionClear ();
		return method;

	}


	static bool ClearException (JNIEnv* env) {

		if (!env->ExceptionCheck ()) return false;

		env->ExceptionDescribe ();
		env->ExceptionClear ();
		return true;

	}


	int Geolocation::GetPermissionStatus () {

		JNIEnv* env = GetEnv ();
		jclass cls = GetClass (env);
		if (!cls) return 2;

		jmethodID method = GetMethod (env, cls, "getPermissionStatus", "()I");
		if (!method) return 2;

		int status = env->CallStaticIntMethod (cls, method);
		return ClearException (env) ? 2 : status;

	}


	bool Geolocation::IsSupported () {

		JNIEnv* env = GetEnv ();
		jclass cls = GetClass (env);
		if (!cls) return false;

		jmethodID method = GetMethod (env, cls, "isSupported", "()Z");
		if (!method) return false;

		bool supported = env->CallStaticBooleanMethod (cls, method);
		return !ClearException (env) && supported;

	}


	void Geolocation::RequestPermission () {

		JNIEnv* env = GetEnv ();
		jclass cls = GetClass (env);
		if (!cls) return;

		jmethodID method = GetMethod (env, cls, "requestPermission", "()V");
		if (!method) return;

		env->CallStaticVoidMethod (cls, method);
		ClearException (env);

	}


	bool Geolocation::Start (int accuracy, int interval) {

		JNIEnv* env = GetEnv ();
		jclass cls = GetClass (env);
		if (!cls) return false;

		jmethodID method = GetMethod (env, cls, "start", "(II)Z");
		if (!method) return false;

		bool started = env->CallStaticBooleanMethod (cls, method, (jint)accuracy, (jint)interval);
		return !ClearException (env) && started;

	}


	void Geolocation::Stop () {

		JNIEnv* env = GetEnv ();
		jclass cls = GetClass (env);
		if (!cls) return;

		jmethodID method = GetMethod (env, cls, "stop", "()V");
		if (!method) return;

		env->CallStaticVoidMethod (cls, method);
		ClearException (env);

	}


}


// Called by org.haxe.lime.Geolocation on the main thread's looper, or on SDL's thread from start
extern "C" {


	JAVA_EXPORT void JNICALL Java_org_haxe_lime_Geolocation_onError (JNIEnv* env, jclass cls, jint code) {

		lime::Geolocation::PushError (code);

	}


	JAVA_EXPORT void JNICALL Java_org_haxe_lime_Geolocation_onLocation (JNIEnv* env, jclass cls, jdouble latitude, jdouble longitude, jdouble altitude, jdouble horizontalAccuracy, jdouble verticalAccuracy, jdouble speed, jdouble heading, jdouble timestamp) {

		lime::Geolocation::PushLocation (latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy, speed, heading, timestamp);

	}


}
