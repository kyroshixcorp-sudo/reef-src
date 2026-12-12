// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// NSDocument's -continueFileAccessUsingBlock: (public, macOS 10.7) and -_discontinueFileAccessUsingBlock: (both
// present on the macOS 26.7 VM, type v24@0:8@?16), absent from Reef's NSDocument. Both run the block at once, on the
// calling thread: the first inside the file access in progress, the second outside it. Reef serialises no file
// access between documents, so there is nothing to hand over or take back around the block. Keynote's TSADocument
// overrides the second and calls super with a stack block that carries on creating the document; ignored, the new
// document never got its window.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>

static void runBlock(__unsafe_unretained id self, SEL _cmd, void (^block)(void)) {
    if (block) block();
}

__attribute__((constructor)) static void ReefDocumentFileAccess(void) {
    Class document = [NSDocument class];
    class_addMethod(document, @selector(continueFileAccessUsingBlock:), (IMP)runBlock, "v24@0:8@?16");
    class_addMethod(document, NSSelectorFromString(@"_discontinueFileAccessUsingBlock:"), (IMP)runBlock, "v24@0:8@?16");
}
