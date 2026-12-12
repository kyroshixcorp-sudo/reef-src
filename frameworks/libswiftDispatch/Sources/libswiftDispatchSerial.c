// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// The serial queue API of macOS 14's Dispatch overlay (DispatchSerialQueue, DispatchSerialQueue executors), which
// Reef's overlay lacks:
// - DispatchSerialQueue.init(label:qos:attributes:autoreleaseFrequency:target:) has the arguments of
//   DispatchQueue.init(label:qos:attributes:autoreleaseFrequency:target:) in the same registers and makes the same
//   queue (serial unless .concurrent is asked, which the serial initializer never is): it continues there.
// - DispatchQueue.asyncAfterUnsafe(deadline:qos:flags:execute:) takes the block of asyncAfter(deadline:qos:flags:execute:)
//   (both @convention(block)): it continues there.
// - DispatchSerialQueue.asUnownedSerialExecutor() (self in r13) answers the executor of ReefDispatchExecutor.

__asm__(".text\n.p2align 4\n"
        ".globl \"_$sSo24OS_dispatch_queue_serialC8DispatchE5label3qos10attributes20autoreleaseFrequency6targetABSS_AC0E3QoSVAbCE10AttributesVSo0a1_b1_C0CACE011AutoreleaseJ0OANSgtcfC\"\n"
        "\"_$sSo24OS_dispatch_queue_serialC8DispatchE5label3qos10attributes20autoreleaseFrequency6targetABSS_AC0E3QoSVAbCE10AttributesVSo0a1_b1_C0CACE011AutoreleaseJ0OANSgtcfC\":\n"
        "    jmp \"_$sSo17OS_dispatch_queueC8DispatchE5label3qos10attributes20autoreleaseFrequency6targetABSS_AC0D3QoSVAbCE10AttributesVAbCE011AutoreleaseI0OABSgtcfC\"\n"
        ".p2align 4\n"
        ".globl \"_$sSo17OS_dispatch_queueC8DispatchE16asyncAfterUnsafe8deadline3qos5flags7executeyAC0D4TimeV_AC0D3QoSVAC0D13WorkItemFlagsVyyXBtF\"\n"
        "\"_$sSo17OS_dispatch_queueC8DispatchE16asyncAfterUnsafe8deadline3qos5flags7executeyAC0D4TimeV_AC0D3QoSVAC0D13WorkItemFlagsVyyXBtF\":\n"
        "    jmp \"_$sSo17OS_dispatch_queueC8DispatchE10asyncAfter8deadline3qos5flags7executeyAC0D4TimeV_AC0D3QoSVAC0D13WorkItemFlagsVyyXBtF\"\n"
        ".p2align 4\n"
        ".globl \"_$sSo33OS_dispatch_queue_serial_executorC8DispatchE23asUnownedSerialExecutorSceyF\"\n"
        "\"_$sSo33OS_dispatch_queue_serial_executorC8DispatchE23asUnownedSerialExecutorSceyF\":\n"
        "    movq %r13, %rdi\n"
        "    jmp _reef_dispatch_serial_executor\n");
