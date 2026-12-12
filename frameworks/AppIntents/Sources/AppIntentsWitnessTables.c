// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// AppIntents exports the witness table of FileEntityIdentifier : EntityIdentifierConvertible (a static "WP" symbol,
// protocol and type are in the same module there) and apps bind it directly. Ours is a cross-module conformance whose
// table the Swift runtime instantiates, so the exported table is filled from it when the library loads:
// [conformance descriptor, entityIdentifierString getter, entityIdentifier(for:)].
#include <stddef.h>

struct MetadataResponse { const void *metadata; size_t state; };
extern struct MetadataResponse ReefFileEntityIdentifierMetadata(size_t request)
    __asm__("_$s17AppIntentsSupport24ReefFileEntityIdentifierVMa");
extern const char ReefFileEntityIdentifierConvertible[]
    __asm__("_$s17AppIntentsSupport24ReefFileEntityIdentifierV0aB00fG11ConvertibleAAMc");
extern const void *const *swift_getWitnessTable(const void *conformance, const void *type, const void *const *args);

const void *FileEntityIdentifierConvertibleTable[3]
    __asm__("_$s10AppIntents20FileEntityIdentifierVAA0dE11ConvertibleAAWP");

__attribute__((constructor)) static void ReefFillFileEntityIdentifierTable(void) {
    const void *type = ReefFileEntityIdentifierMetadata(0).metadata;
    const void *const *table = swift_getWitnessTable(ReefFileEntityIdentifierConvertible, type, NULL);
    if (!table) return;
    for (int i = 0; i < 3; i++) FileEntityIdentifierConvertibleTable[i] = table[i];
}
