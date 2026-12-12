// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// CFHTTPMessageCopyRequestURL for a request received by a server (CFHTTPMessageCreateEmpty(NULL, true) and
// CFHTTPMessageAppendBytes): the request line carries a path ("GET /a/b?c HTTP/1.1"), and Apple's CFNetwork answers a
// URL relative to that path whose base is made of the Host header: relativeString "/a/b?c", baseURL "http://host/".
// Reef's answers the absolute URL without a base, so servers that work on [url relativeString] (CocoaHTTPServer and the
// apps built on it, Tumult Hype's preview server among them) see "http://host/a/b?c" and find nothing.
// Observed on the Mac VM (macOS 26.7.2) with a test program, evidence in EVIDENCE.md.

#include <CFNetwork/CFNetwork.h>
#include <dlfcn.h>
#include <string.h>

static CFURLRef (*original)(CFHTTPMessageRef);

CFURLRef CFHTTPMessageCopyRequestURL(CFHTTPMessageRef message) {
    if (!original) {
        Dl_info info;   // Reef's CFNetwork, re-exported by this wrapper, holds the original
        if (dladdr((const void *)CFHTTPMessageCreateEmpty, &info))
            original = (CFURLRef (*)(CFHTTPMessageRef))dlsym(info.dli_fbase, "CFHTTPMessageCopyRequestURL");
        if (!original)
            return NULL;
    }
    CFURLRef url = original(message);
    if (!url || CFURLGetBaseURL(url))
        return url;
    CFStringRef host = CFHTTPMessageCopyHeaderFieldValue(message, CFSTR("Host"));
    if (!host)
        return url;
    // the absolute URL that Reef made from the Host header and the path: scheme "://" host path
    CFStringRef absolute = CFURLGetString(url);
    char text[8192], hostText[1024];
    CFURLRef result = url;
    if (CFStringGetCString(absolute, text, sizeof text, kCFStringEncodingUTF8) &&
        CFStringGetCString(host, hostText, sizeof hostText, kCFStringEncodingUTF8)) {
        const char *rest = strstr(text, "://");
        size_t hostLength = strlen(hostText);
        if (rest && strncasecmp(rest + 3, hostText, hostLength) == 0 && (rest[3 + hostLength] == '/' || !rest[3 + hostLength])) {
            const char *path = rest[3 + hostLength] ? rest + 3 + hostLength : "/";
            char baseText[1200];
            size_t schemeLength = (size_t)(rest - text);
            if (schemeLength + 3 + hostLength + 2 < sizeof baseText) {
                memcpy(baseText, text, schemeLength + 3 + hostLength);
                baseText[schemeLength + 3 + hostLength] = '/';
                baseText[schemeLength + 3 + hostLength + 1] = 0;
                CFURLRef base = CFURLCreateWithBytes(NULL, (const UInt8 *)baseText, (CFIndex)strlen(baseText), kCFStringEncodingUTF8, NULL);
                CFURLRef relative = base ? CFURLCreateWithBytes(NULL, (const UInt8 *)path, (CFIndex)strlen(path), kCFStringEncodingUTF8, base) : NULL;
                if (relative) {
                    result = relative;
                    CFRelease(url);
                }
                if (base)
                    CFRelease(base);
            }
        }
    }
    CFRelease(host);
    return result;
}
