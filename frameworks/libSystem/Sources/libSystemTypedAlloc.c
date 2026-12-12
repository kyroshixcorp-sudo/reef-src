// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// Typed allocation of macOS 15 and later, as Audio MIDI Setup, Preview and Grapher (macOS 26) import it.
// libmalloc's malloc_type_* functions take a type descriptor that only picks the allocator's bucket; the memory is plain
// malloc memory. libc++abi's typed operator new / delete (`operator new(size_t, std::__type_descriptor_t)`, LLVM's
// libcxxabi/src/vendor/apple/shims.cpp) forward to the untyped operators: the same here, by their mangled names. The
// app binds them through the weak-definition lookup, which finds any image's export.

typedef unsigned long long malloc_type_id_t;
typedef unsigned long size_t;
typedef struct _malloc_zone_t malloc_zone_t;

void *calloc(size_t count, size_t size);
void *realloc(void *ptr, size_t size);
void *valloc(size_t size);
void *aligned_alloc(size_t alignment, size_t size);
int posix_memalign(void **memptr, size_t alignment, size_t size);
void *malloc_zone_malloc(malloc_zone_t *zone, size_t size);
void *malloc_zone_calloc(malloc_zone_t *zone, size_t count, size_t size);
void *malloc_zone_realloc(malloc_zone_t *zone, void *ptr, size_t size);
void *malloc_zone_memalign(malloc_zone_t *zone, size_t alignment, size_t size);

void *malloc_type_realloc(void *ptr, size_t size, malloc_type_id_t type) { return realloc(ptr, size); }
void *malloc_type_valloc(size_t size, malloc_type_id_t type) { return valloc(size); }
void *malloc_type_aligned_alloc(size_t alignment, size_t size, malloc_type_id_t type) { return aligned_alloc(alignment, size); }
int malloc_type_posix_memalign(void **memptr, size_t alignment, size_t size, malloc_type_id_t type) { return posix_memalign(memptr, alignment, size); }
void *malloc_type_zone_malloc(malloc_zone_t *zone, size_t size, malloc_type_id_t type) { return malloc_zone_malloc(zone, size); }
void *malloc_type_zone_calloc(malloc_zone_t *zone, size_t count, size_t size, malloc_type_id_t type) { return malloc_zone_calloc(zone, count, size); }
void *malloc_type_zone_realloc(malloc_zone_t *zone, void *ptr, size_t size, malloc_type_id_t type) { return malloc_zone_realloc(zone, ptr, size); }
void *malloc_type_zone_memalign(malloc_zone_t *zone, size_t alignment, size_t size, malloc_type_id_t type) { return malloc_zone_memalign(zone, alignment, size); }

// C++ operators of libc++abi, bound at run time (-U in build.cfg).
typedef struct { char unused; } nothrow_t;
void *cxx_new(size_t size) __asm__("__Znwm");
void *cxx_new_array(size_t size) __asm__("__Znam");
void *cxx_new_nothrow(size_t size, const nothrow_t *nt) __asm__("__ZnwmRKSt9nothrow_t");
void *cxx_new_array_nothrow(size_t size, const nothrow_t *nt) __asm__("__ZnamRKSt9nothrow_t");
void cxx_delete(void *p) __asm__("__ZdlPv");
void cxx_delete_array(void *p) __asm__("__ZdaPv");

void *typed_new(size_t size, malloc_type_id_t type) __asm__("__ZnwmSt19__type_descriptor_t");
void *typed_new(size_t size, malloc_type_id_t type) { return cxx_new(size); }
void *typed_new_array(size_t size, malloc_type_id_t type) __asm__("__ZnamSt19__type_descriptor_t");
void *typed_new_array(size_t size, malloc_type_id_t type) { return cxx_new_array(size); }
void *typed_new_nothrow(size_t size, const nothrow_t *nt, malloc_type_id_t type) __asm__("__ZnwmRKSt9nothrow_tSt19__type_descriptor_t");
void *typed_new_nothrow(size_t size, const nothrow_t *nt, malloc_type_id_t type) { return cxx_new_nothrow(size, nt); }
void *typed_new_array_nothrow(size_t size, const nothrow_t *nt, malloc_type_id_t type) __asm__("__ZnamRKSt9nothrow_tSt19__type_descriptor_t");
void *typed_new_array_nothrow(size_t size, const nothrow_t *nt, malloc_type_id_t type) { return cxx_new_array_nothrow(size, nt); }
void typed_delete(void *p, malloc_type_id_t type) __asm__("__ZdlPvSt19__type_descriptor_t");
void typed_delete(void *p, malloc_type_id_t type) { cxx_delete(p); }
void typed_delete_array(void *p, malloc_type_id_t type) __asm__("__ZdaPvSt19__type_descriptor_t");
void typed_delete_array(void *p, malloc_type_id_t type) { cxx_delete_array(p); }
void typed_delete_sized(void *p, size_t size, malloc_type_id_t type) __asm__("__ZdlPvmSt19__type_descriptor_t");
void typed_delete_sized(void *p, size_t size, malloc_type_id_t type) { cxx_delete(p); }
void typed_delete_array_sized(void *p, size_t size, malloc_type_id_t type) __asm__("__ZdaPvmSt19__type_descriptor_t");
void typed_delete_array_sized(void *p, size_t size, malloc_type_id_t type) { cxx_delete_array(p); }
