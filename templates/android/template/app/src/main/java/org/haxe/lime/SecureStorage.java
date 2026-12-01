package org.haxe.lime;


import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import android.util.Log;
import org.haxe.extension.Extension;

import java.nio.charset.Charset;
import java.security.Key;
import java.security.KeyStore;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;


// Values kept by key for lime.system.SecureStorage, each encrypted with AES-GCM under
// a key the Android Keystore holds and never gives out, in the application's own
// preferences. A value is authenticated with its key, so one moved to another key
// fails to decrypt. Lime's native code calls it through JNI.
public class SecureStorage {


	private static final String KEY_ALIAS = "lime.SecureStorage";
	private static final String PREFERENCES = "lime.SecureStorage";
	private static final String TAG = "SecureStorage";
	private static final String TRANSFORMATION = "AES/GCM/NoPadding";
	private static final int IV_LENGTH = 12;
	private static final int TAG_LENGTH = 128;
	private static final Charset UTF8 = Charset.forName ("UTF-8");

	private static SecretKey secretKey;


	public static synchronized boolean isSupported () {

		return getPreferences () != null && getKey () != null;

	}


	public static synchronized boolean clear () {

		SharedPreferences preferences = getPreferences ();
		return preferences != null && preferences.edit ().clear ().commit ();

	}


	// Null for a key with no value, or one that can't be decrypted, as after the
	// application's data was restored on another device, whose Keystore has no key
	public static synchronized byte[] get (String key) {

		SharedPreferences preferences = getPreferences ();
		SecretKey aesKey = getKey ();
		if (preferences == null || aesKey == null || key == null) return null;

		String stored = preferences.getString (key, null);
		if (stored == null) return null;

		try {

			byte[] data = Base64.decode (stored, Base64.NO_WRAP);
			if (data.length < IV_LENGTH) return null;

			Cipher cipher = Cipher.getInstance (TRANSFORMATION);
			cipher.init (Cipher.DECRYPT_MODE, aesKey, new GCMParameterSpec (TAG_LENGTH, data, 0, IV_LENGTH));
			cipher.updateAAD (key.getBytes (UTF8));
			return cipher.doFinal (data, IV_LENGTH, data.length - IV_LENGTH);

		} catch (Exception e) {

			Log.e (TAG, "The value of a key could not be read: " + e);
			return null;

		}

	}


	public static synchronized boolean remove (String key) {

		SharedPreferences preferences = getPreferences ();
		return preferences != null && key != null && preferences.edit ().remove (key).commit ();

	}


	public static synchronized boolean set (String key, byte[] value) {

		SharedPreferences preferences = getPreferences ();
		SecretKey aesKey = getKey ();
		if (preferences == null || aesKey == null || key == null || value == null) return false;

		try {

			// The Keystore chooses each value's IV
			Cipher cipher = Cipher.getInstance (TRANSFORMATION);
			cipher.init (Cipher.ENCRYPT_MODE, aesKey);
			cipher.updateAAD (key.getBytes (UTF8));
			byte[] encrypted = cipher.doFinal (value);
			byte[] iv = cipher.getIV ();
			if (iv == null || iv.length != IV_LENGTH) return false;

			byte[] data = new byte[IV_LENGTH + encrypted.length];
			System.arraycopy (iv, 0, data, 0, IV_LENGTH);
			System.arraycopy (encrypted, 0, data, IV_LENGTH, encrypted.length);

			return preferences.edit ().putString (key, Base64.encodeToString (data, Base64.NO_WRAP)).commit ();

		} catch (Exception e) {

			Log.e (TAG, "A value could not be kept: " + e);
			return false;

		}

	}


	// The application's AES key, made the first time, from Android 6.0, whose
	// Keystore first kept AES keys
	private static SecretKey getKey () {

		if (secretKey != null) return secretKey;
		if (Build.VERSION.SDK_INT < 23) return null;

		try {

			KeyStore keyStore = KeyStore.getInstance ("AndroidKeyStore");
			keyStore.load (null);
			Key key = keyStore.getKey (KEY_ALIAS, null);

			if (key instanceof SecretKey) {

				secretKey = (SecretKey)key;

			} else {

				KeyGenerator generator = KeyGenerator.getInstance (KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
				generator.init (new KeyGenParameterSpec.Builder (KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
					.setBlockModes (KeyProperties.BLOCK_MODE_GCM)
					.setEncryptionPaddings (KeyProperties.ENCRYPTION_PADDING_NONE)
					.setKeySize (256)
					.build ());
				secretKey = generator.generateKey ();

			}

		} catch (Exception e) {

			Log.e (TAG, "The Android Keystore has no key for the values: " + e);
			secretKey = null;

		}

		return secretKey;

	}


	private static SharedPreferences getPreferences () {

		Context context = Extension.mainContext;
		return context != null ? context.getSharedPreferences (PREFERENCES, Context.MODE_PRIVATE) : null;

	}


}
