// SPDX-FileCopyrightText: 2026 Reion Wong <reionwong@gmail.com>
// SPDX-License-Identifier: BSD-3-Clause
//
// Reconstructed from the published binary.
// CoreFoundation: ten legacy encodings (Mac Japanese, Chinese, Korean, Arabic, Hebrew, Icelandic, ISO Latin 10, Shift-JIS X0213, Big5-E) converted
// with tables when ICU does not know the name.
//
// The tables themselves (Units, Entries, ByUnits and Leads of each encoding) are the original's data and are cut out of the original file by
// tools/macho-extract-data.py when the file is built (target.conf data.CFEncodingTables).  An entry is six bytes: the code in the encoding, the
// number of Unicode units, the offset of the units; ByUnits lists the entries sorted by their units; Leads is a bit set of the lead bytes.
#include "CFInternal.h"
#include "CFStringEncodingConverterExt.h"
#include "CFICUConverters.h"
#include <string.h>

typedef struct {
    uint16_t code;
    uint8_t length;
    uint8_t padding;
    uint16_t offset;
} __attribute__((packed)) ReefEntry;

typedef struct {
    uint64_t encoding;
    const uint16_t *units;
    const ReefEntry *entries;
    const uint16_t *byUnits;
    uint32_t count;
    const uint8_t *leads;
    uint64_t shape;
} ReefTable;

#define TABLE_DATA(name) \
    extern const uint16_t name##Units[], name##ByUnits[]; \
    extern const ReefEntry name##Entries[]; \
    extern const uint8_t name##Leads[];
TABLE_DATA(MacJapanese) TABLE_DATA(MacChineseTrad) TABLE_DATA(MacChineseSimp) TABLE_DATA(MacKorean) TABLE_DATA(MacArabic)
TABLE_DATA(MacHebrew) TABLE_DATA(MacIcelandic) TABLE_DATA(ISOLatin10) TABLE_DATA(ShiftJIS_X0213) TABLE_DATA(Big5_E)

#define TABLE(id, name, count, shape) {id, name##Units, name##Entries, name##ByUnits, count, name##Leads, shape}
static const ReefTable reefEncodingTables[10] = {
    TABLE(0x001, MacJapanese, 0x1cdc, 0x205), TABLE(0x002, MacChineseTrad, 0x3539, 0x202), TABLE(0x019, MacChineseSimp, 0x1ddc, 0x202),
    TABLE(0x003, MacKorean, 0x2532, 0x205), TABLE(0x004, MacArabic, 0x100, 0x101), TABLE(0x005, MacHebrew, 0x100, 0x101),
    TABLE(0x025, MacIcelandic, 0x100, 0x101), TABLE(0x210, ISOLatin10, 0x100, 0x101), TABLE(0x628, ShiftJIS_X0213, 0x2ca0, 0x202),
    TABLE(0xa09, Big5_E, 0x367d, 0x202)};

// Unicode to bytes: the longest entry whose units start the text.
static CFIndex toBytes(const ReefTable *table, const UniChar *characters, CFIndex numChars, uint8_t *bytes, CFIndex maxByteLen, CFIndex *usedByteLen) {
    CFIndex used = 0, done = 0;
    while (done < numChars) {
        const UniChar *text = characters + done;
        uint32_t count = table->count, low = 0, high = count;
        while (low < high) {
            uint32_t middle = (high + low) >> 1;
            if (table->units[table->entries[table->byUnits[middle]].offset] < *text) low = middle + 1; else high = middle;
        }
        if (low >= table->count) break;
        CFIndex left = numChars - done;
        if (left < 1) left = 0;
        const ReefEntry *best = NULL;
        for (uint32_t index = low; index != count; index++) {
            const ReefEntry *entry = &table->entries[table->byUnits[index]];
            if (table->units[entry->offset] != *text) break;
            uint8_t length = entry->length;
            bool same = true;
            for (CFIndex k = 0; k != length; k++) {
                if (left == k || table->units[entry->offset + k] != text[k]) { same = false; break; }
            }
            if (!same) continue;
            if (best == NULL || best->length < length) best = entry;
        }
        if (best == NULL) break;
        uint16_t code = best->code;
        CFIndex next = used + (code < 0x100 ? 1 : 2);
        if (maxByteLen != 0) {
            if (maxByteLen < next) break;
            if (code > 0xff) bytes[used] = code >> 8;
            bytes[next - 1] = best->code;
        }
        done += best->length;
        used = next;
    }
    if (usedByteLen) *usedByteLen = used;
    return done;
}

// Bytes to Unicode for the encodings with lead bytes (the code is one or two bytes).
#define TO_UNICODE_MULTIBYTE(N, NAME, COUNT) \
static CFIndex toUnicode##N(uint32_t flags, const uint8_t *bytes, CFIndex numBytes, UniChar *characters, CFIndex maxCharLen, CFIndex *usedCharLen) { \
    CFIndex done = 0, used = 0; \
    while (done < numBytes) { \
        uint8_t first = bytes[done]; \
        uint16_t code = first; \
        CFIndex size = 1; \
        if ((NAME##Leads[first >> 3] >> (first & 7)) & 1) { \
            if (numBytes <= done + 1) break; \
            code = (uint16_t)(first << 8 | bytes[done + 1]); \
            size = 2; \
        } \
        uint32_t high = COUNT, low = 0, middle; \
        for (;;) { \
            if (high <= low) goto finish; \
            middle = (low + high) >> 1; \
            if (code <= NAME##Entries[middle].code) high = middle; else low = middle + 1; \
            if (NAME##Entries[middle].code == code) break; \
        } \
        CFIndex next = used + NAME##Entries[middle].length; \
        if (maxCharLen != 0) { \
            if (maxCharLen < next) break; \
            memcpy(characters + used, NAME##Units + NAME##Entries[middle].offset, NAME##Entries[middle].length * 2); \
        } \
        done += size; \
        used = next; \
    } \
finish: \
    if (usedCharLen) *usedCharLen = used; \
    return done; \
}

// Bytes to Unicode for a single-byte encoding whose entries may hold several units.
#define TO_UNICODE_SINGLE_BYTE(N, NAME, COUNT) \
static CFIndex toUnicode##N(uint32_t flags, const uint8_t *bytes, CFIndex numBytes, UniChar *characters, CFIndex maxCharLen, CFIndex *usedCharLen) { \
    CFIndex done = 0, used = 0; \
    while (done < numBytes) { \
        uint16_t code = bytes[done]; \
        uint32_t high = COUNT, low = 0, middle; \
        for (;;) { \
            if (high <= low) goto finish; \
            middle = (low + high) >> 1; \
            if (code <= NAME##Entries[middle].code) high = middle; else low = middle + 1; \
            if (NAME##Entries[middle].code == code) break; \
        } \
        CFIndex next = used + NAME##Entries[middle].length; \
        if (maxCharLen != 0) { \
            if (maxCharLen < next) goto finish; \
            memcpy(characters + used, NAME##Units + NAME##Entries[middle].offset, NAME##Entries[middle].length * 2); \
        } \
        done++; \
        used = next; \
    } \
finish: \
    if (usedCharLen) *usedCharLen = used; \
    return done; \
}

// Bytes to Unicode for a single-byte encoding with one unit for each byte.
#define TO_UNICODE_ONE_UNIT(N, NAME, COUNT) \
static CFIndex toUnicode##N(uint32_t flags, const uint8_t *bytes, CFIndex numBytes, UniChar *characters, CFIndex maxCharLen, CFIndex *usedCharLen) { \
    CFIndex done = 0; \
    while (done < numBytes) { \
        uint16_t code = bytes[done]; \
        uint32_t high = COUNT, low = 0, middle; \
        for (;;) { \
            if (high <= low) goto finish; \
            middle = (low + high) >> 1; \
            if (code <= NAME##Entries[middle].code) high = middle; else low = middle + 1; \
            if (NAME##Entries[middle].code == code) break; \
        } \
        if (maxCharLen != 0) { \
            if (maxCharLen <= done) goto finish; \
            characters[done] = NAME##Units[NAME##Entries[middle].offset]; \
        } \
        done++; \
    } \
finish: \
    if (usedCharLen) *usedCharLen = done; \
    return done; \
}

#define TO_BYTES(N) \
static CFIndex toBytes##N(uint32_t flags, const UniChar *characters, CFIndex numChars, uint8_t *bytes, CFIndex maxByteLen, CFIndex *usedByteLen) { \
    return toBytes(&reefEncodingTables[N], characters, numChars, bytes, maxByteLen, usedByteLen); \
}

TO_BYTES(0) TO_UNICODE_MULTIBYTE(0, MacJapanese, 0x1cdc)
TO_BYTES(1) TO_UNICODE_MULTIBYTE(1, MacChineseTrad, 0x3539)
TO_BYTES(2) TO_UNICODE_MULTIBYTE(2, MacChineseSimp, 0x1ddc)
TO_BYTES(3) TO_UNICODE_MULTIBYTE(3, MacKorean, 0x2532)
TO_BYTES(4) TO_UNICODE_ONE_UNIT(4, MacArabic, 0x100)
TO_BYTES(5) TO_UNICODE_SINGLE_BYTE(5, MacHebrew, 0x100)
TO_BYTES(6) TO_UNICODE_ONE_UNIT(6, MacIcelandic, 0x100)
TO_BYTES(7) TO_UNICODE_ONE_UNIT(7, ISOLatin10, 0x100)
TO_BYTES(8) TO_UNICODE_MULTIBYTE(8, ShiftJIS_X0213, 0x2ca0)
TO_BYTES(9) TO_UNICODE_MULTIBYTE(9, Big5_E, 0x367d)

#define CONVERTER(N) {.toBytes.standard = toBytes##N, .toUnicode.standard = toUnicode##N, .maxBytesPerChar = 2, .maxDecomposedCharLen = 1}
static const CFStringEncodingConverter definitions[10] = {
    CONVERTER(0), CONVERTER(1), CONVERTER(2), CONVERTER(3), CONVERTER(4), CONVERTER(5), CONVERTER(6), CONVERTER(7), CONVERTER(8), CONVERTER(9)};

// The converter of one of the table encodings, NULL for any other.
const CFStringEncodingConverter *__reefTableConverter(uint32_t encoding) {
    long index = 0;
    switch (encoding) {
        case 1: break;
        case 2: index = 1; break;
        case 3: index = 3; break;
        case 4: index = 4; break;
        case 5: index = 5; break;
        case 0x19: index = 2; break;
        case 0x25: index = 6; break;
        case 0x210: index = 7; break;
        case 0x628: index = 8; break;
        case 0xa09: index = 9; break;
        default: return NULL;
    }
    return &definitions[index];
}

// The table encodings ICU has no name for.
CFStringEncoding *__reefTableEncodings(CFAllocatorRef allocator, CFIndex *numberOfConverters) {
    static const CFStringEncoding all[10] = {1, 2, 0x19, 3, 4, 5, 0x25, 0x210, 0x628, 0xa09};
    CFStringEncoding *list = (CFStringEncoding *)CFAllocatorAllocate(allocator, 0x28, 0);
    CFIndex count = 0;
    for (int i = 0; i < 10; i++) if (__CFStringEncodingGetICUName(all[i]) == NULL) list[count++] = all[i];
    *numberOfConverters = count;
    return list;
}
