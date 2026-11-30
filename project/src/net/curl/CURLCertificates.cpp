#include <curl/curl.h>
#include <string>
#include <stdio.h>
#include <string.h>

#if defined (_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <wincrypt.h>
#include <set>
#include <vector>
#elif defined (__APPLE__)
#include <TargetConditionals.h>
#if TARGET_OS_OSX
#include <Security/Security.h>
#endif
#elif defined (__ANDROID__)
#include <dirent.h>
#endif

#include "ca_certificates.h"


namespace lime {


	#if !defined (_WIN32) && !defined (__APPLE__)
	static bool AppendFile (std::string& pem, const char* path) {

		FILE* file = fopen (path, "rb");
		if (!file) return false;

		size_t start = pem.size ();
		char buffer[16384];
		size_t read;

		while ((read = fread (buffer, 1, sizeof (buffer), file)) > 0) {

			pem.append (buffer, read);

		}

		fclose (file);
		pem.append ("\n");
		return pem.size () > start + 1;

	}
	#endif


	static void AppendBundled (std::string& pem) {

		for (size_t i = 0; i < sizeof (lime_ca_certificates) / sizeof (lime_ca_certificates[0]); i++) {

			pem.append (lime_ca_certificates[i]);

		}

	}


	#if defined (_WIN32)
	// What Windows distrusts, as it revokes a certificate by putting it in
	// the Disallowed store, by its encoding
	static std::set<std::string> GetDisallowed () {

		std::set<std::string> disallowed;
		HCERTSTORE store = CertOpenSystemStoreA (0, "Disallowed");

		if (store) {

			PCCERT_CONTEXT context = NULL;

			while ((context = CertEnumCertificatesInStore (store, context)) != NULL) {

				disallowed.insert (std::string ((const char*)context->pbCertEncoded, context->cbCertEncoded));

			}

			CertCloseStore (store, 0);

		}

		return disallowed;

	}


	// Whether Windows takes a root for server authentication: the purposes
	// set on it in the store and those its own extension names, where none
	// at all means every purpose
	static bool IsServerRoot (PCCERT_CONTEXT context) {

		DWORD size = 0;
		if (!CertGetEnhancedKeyUsage (context, 0, NULL, &size)) return GetLastError () == CRYPT_E_NOT_FOUND;

		std::vector<BYTE> buffer (size);
		PCERT_ENHKEY_USAGE usage = (PCERT_ENHKEY_USAGE)&buffer[0];
		if (!CertGetEnhancedKeyUsage (context, 0, usage, &size)) return GetLastError () == CRYPT_E_NOT_FOUND;

		// No purposes is every purpose when none were set, and none when the
		// ones set leave nothing in common
		if (usage->cUsageIdentifier == 0) return GetLastError () == CRYPT_E_NOT_FOUND;

		for (DWORD i = 0; i < usage->cUsageIdentifier; i++) {

			if (strcmp (usage->rgpszUsageIdentifier[i], szOID_PKIX_KP_SERVER_AUTH) == 0) return true;

		}

		return false;

	}


	// The bundled roots that Windows doesn't distrust
	static void AppendBundled (std::string& pem, const std::set<std::string>& disallowed) {

		for (size_t i = 0; i < sizeof (lime_ca_certificates) / sizeof (lime_ca_certificates[0]); i++) {

			const char* block = lime_ca_certificates[i];
			DWORD length = 0;

			if (!disallowed.empty () && CryptStringToBinaryA (block, 0, CRYPT_STRING_BASE64HEADER, NULL, &length, NULL, NULL)) {

				std::string der (length, '\0');

				if (CryptStringToBinaryA (block, 0, CRYPT_STRING_BASE64HEADER, (BYTE*)&der[0], &length, NULL, NULL)) {

					der.resize (length);
					if (disallowed.count (der)) continue;

				}

			}

			pem.append (block);

		}

	}
	#endif


	#if defined (__APPLE__) && TARGET_OS_OSX
	static void AppendDER (std::string& pem, const unsigned char* der, size_t length) {

		static const char* base64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

		pem.append ("-----BEGIN CERTIFICATE-----\n");
		size_t column = 0;

		for (size_t i = 0; i < length; i += 3) {

			unsigned int chunk = der[i] << 16;
			if (i + 1 < length) chunk |= der[i + 1] << 8;
			if (i + 2 < length) chunk |= der[i + 2];

			pem.push_back (base64[(chunk >> 18) & 63]);
			pem.push_back (base64[(chunk >> 12) & 63]);
			pem.push_back (i + 1 < length ? base64[(chunk >> 6) & 63] : '=');
			pem.push_back (i + 2 < length ? base64[chunk & 63] : '=');

			column += 4;
			if (column == 64) {

				pem.push_back ('\n');
				column = 0;

			}

		}

		if (column > 0) pem.push_back ('\n');
		pem.append ("-----END CERTIFICATE-----\n");

	}


	static void AppendCertificate (std::string& pem, SecCertificateRef certificate) {

		CFDataRef data = SecCertificateCopyData (certificate);

		if (data) {

			AppendDER (pem, CFDataGetBytePtr (data), CFDataGetLength (data));
			CFRelease (data);

		}

	}


	enum CertificateTrust {

		TRUST_UNSPECIFIED,
		TRUST_ROOT,
		TRUST_DENIED

	};


	// What one domain's trust settings say about a certificate as a root for TLS servers
	static CertificateTrust GetCertificateTrust (SecCertificateRef certificate, SecTrustSettingsDomain domain) {

		CFArrayRef settings = NULL;

		if (SecTrustSettingsCopyTrustSettings (certificate, domain, &settings) != errSecSuccess || !settings) {

			return TRUST_UNSPECIFIED;

		}

		// Settings with no entries trust the certificate as a root for everything
		CertificateTrust trust = (CFArrayGetCount (settings) == 0) ? TRUST_ROOT : TRUST_UNSPECIFIED;

		for (CFIndex i = 0; i < CFArrayGetCount (settings); i++) {

			CFDictionaryRef entry = (CFDictionaryRef)CFArrayGetValueAtIndex (settings, i);

			// Entries for one application or one host name don't apply to every connection
			if (CFDictionaryContainsKey (entry, kSecTrustSettingsApplication) || CFDictionaryContainsKey (entry, kSecTrustSettingsPolicyString)) continue;

			SecPolicyRef policy = (SecPolicyRef)CFDictionaryGetValue (entry, kSecTrustSettingsPolicy);

			if (policy) {

				// Entries for code signing, mail and the other policies don't apply to TLS
				CFDictionaryRef properties = SecPolicyCopyProperties (policy);
				bool ssl = false;

				if (properties) {

					CFTypeRef oid = CFDictionaryGetValue (properties, kSecPolicyOid);
					ssl = (oid && CFEqual (oid, kSecPolicyAppleSSL));
					CFRelease (properties);

				}

				if (!ssl) continue;

			}

			SInt32 result = kSecTrustSettingsResultTrustRoot;
			CFNumberRef number = (CFNumberRef)CFDictionaryGetValue (entry, kSecTrustSettingsResult);
			if (number) CFNumberGetValue (number, kCFNumberSInt32Type, &result);

			if (result == kSecTrustSettingsResultDeny) {

				trust = TRUST_DENIED;
				break;

			}

			if (result == kSecTrustSettingsResultTrustRoot || result == kSecTrustSettingsResultTrustAsRoot) {

				trust = TRUST_ROOT;

			}

		}

		CFRelease (settings);
		return trust;

	}


	// As when macOS checks a certificate itself, the user's trust settings come
	// before the administrator's, and both come before the system's own roots
	static bool IsTrustedRoot (SecCertificateRef certificate, bool systemRoot) {

		SecTrustSettingsDomain domains[] = { kSecTrustSettingsDomainUser, kSecTrustSettingsDomainAdmin };

		for (size_t i = 0; i < 2; i++) {

			CertificateTrust trust = GetCertificateTrust (certificate, domains[i]);
			if (trust != TRUST_UNSPECIFIED) return (trust == TRUST_ROOT);

		}

		return systemRoot;

	}
	#endif


	static std::string LoadCertificates () {

		std::string pem;

		#if defined (_WIN32)

		// As Windows decides itself, a root it distrusts, or that it doesn't
		// take for server authentication, is left out, where every root in its
		// store and every bundled one was trusted (#2600)
		std::set<std::string> disallowed = GetDisallowed ();

		// Windows adds some roots to its store only when it first needs them,
		// which the bundled roots stand in for
		HCERTSTORE store = CertOpenSystemStoreA (0, "ROOT");

		if (store) {

			PCCERT_CONTEXT context = NULL;

			while ((context = CertEnumCertificatesInStore (store, context)) != NULL) {

				if (disallowed.count (std::string ((const char*)context->pbCertEncoded, context->cbCertEncoded))) continue;
				if (!IsServerRoot (context)) continue;

				DWORD length = 0;

				if (CryptBinaryToStringA (context->pbCertEncoded, context->cbCertEncoded, CRYPT_STRING_BASE64HEADER, NULL, &length)) {

					std::string block (length, '\0');

					if (CryptBinaryToStringA (context->pbCertEncoded, context->cbCertEncoded, CRYPT_STRING_BASE64HEADER, &block[0], &length)) {

						pem.append (block.c_str ());

					}

				}

			}

			CertCloseStore (store, 0);

		}

		AppendBundled (pem, disallowed);

		#elif defined (__APPLE__) && TARGET_OS_OSX

		CFArrayRef anchors = NULL;
		if (SecTrustCopyAnchorCertificates (&anchors) != errSecSuccess) anchors = NULL;

		// A system root that the user or the administrator set to Never Trust is left out
		if (anchors) {

			for (CFIndex i = 0; i < CFArrayGetCount (anchors); i++) {

				SecCertificateRef certificate = (SecCertificateRef)CFArrayGetValueAtIndex (anchors, i);
				if (IsTrustedRoot (certificate, true)) AppendCertificate (pem, certificate);

			}

		}

		// Every certificate with trust settings is listed here, those set to Never Trust included
		CFMutableArrayRef checked = CFArrayCreateMutable (NULL, 0, &kCFTypeArrayCallBacks);
		SecTrustSettingsDomain domains[] = { kSecTrustSettingsDomainAdmin, kSecTrustSettingsDomainUser };

		for (size_t i = 0; i < 2; i++) {

			CFArrayRef certificates = NULL;

			if (SecTrustSettingsCopyCertificates (domains[i], &certificates) == errSecSuccess && certificates) {

				for (CFIndex j = 0; j < CFArrayGetCount (certificates); j++) {

					SecCertificateRef certificate = (SecCertificateRef)CFArrayGetValueAtIndex (certificates, j);
					CFRange range = CFRangeMake (0, CFArrayGetCount (checked));

					if (CFArrayContainsValue (checked, range, certificate)) continue;
					if (anchors && CFArrayContainsValue (anchors, CFRangeMake (0, CFArrayGetCount (anchors)), certificate)) continue;

					CFArrayAppendValue (checked, certificate);
					if (IsTrustedRoot (certificate, false)) AppendCertificate (pem, certificate);

				}

				CFRelease (certificates);

			}

		}

		CFRelease (checked);
		if (anchors) CFRelease (anchors);

		if (pem.empty ()) AppendBundled (pem);

		#elif defined (__APPLE__)

		AppendBundled (pem);

		#elif defined (__ANDROID__)

		// Android 14 updates its roots through the Conscrypt module
		const char* directories[] = { "/apex/com.android.conscrypt/cacerts", "/system/etc/security/cacerts" };

		for (size_t i = 0; i < 2 && pem.empty (); i++) {

			DIR* directory = opendir (directories[i]);
			if (!directory) continue;

			struct dirent* entry;

			while ((entry = readdir (directory)) != NULL) {

				if (entry->d_name[0] == '.') continue;
				std::string path = std::string (directories[i]) + "/" + entry->d_name;
				AppendFile (pem, path.c_str ());

			}

			closedir (directory);

		}

		if (pem.empty ()) AppendBundled (pem);

		#else

		const char* bundles[] = {

			"/etc/ssl/certs/ca-certificates.crt",
			"/etc/pki/tls/certs/ca-bundle.crt",
			"/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem",
			"/etc/ssl/ca-bundle.pem",
			"/etc/ssl/cert.pem",
			"/usr/local/share/certs/ca-root-nss.crt",
			"/usr/share/ssl/certs/ca-bundle.crt"

		};

		for (size_t i = 0; i < sizeof (bundles) / sizeof (bundles[0]); i++) {

			if (AppendFile (pem, bundles[i])) break;

		}

		if (pem.empty ()) AppendBundled (pem);

		#endif

		return pem;

	}


	const std::string& CURL_GetCertificates () {

		static std::string pem = LoadCertificates ();
		return pem;

	}


	void CURL_SetCertificates (CURL* curl) {

		const std::string& pem = CURL_GetCertificates ();

		if (pem.empty ()) return;

		struct curl_blob blob;
		blob.data = (void*)pem.c_str ();
		blob.len = pem.size () + 1;
		blob.flags = CURL_BLOB_NOCOPY;

		curl_easy_setopt (curl, CURLOPT_CAINFO_BLOB, &blob);
		curl_easy_setopt (curl, CURLOPT_PROXY_CAINFO_BLOB, &blob);

	}


	void CURL_UseOwnCertificates (CURL* curl, int option) {

		if (option == CURLOPT_PROXY_CAINFO || option == CURLOPT_PROXY_CAPATH) {

			curl_easy_setopt (curl, CURLOPT_PROXY_CAINFO_BLOB, NULL);

		} else {

			curl_easy_setopt (curl, CURLOPT_CAINFO_BLOB, NULL);

		}

	}


}
