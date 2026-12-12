// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// OpenCL (deprecated on macOS since 10.14): Reef has no OpenCL devices. clGetDeviceIDs answers as the OpenCL 1.2
// specification says for a platform without devices of the asked type: CL_DEVICE_NOT_FOUND and a count of 0.

#include <stdint.h>
#include <stddef.h>

typedef int32_t cl_int;
typedef uint32_t cl_uint;
typedef uint64_t cl_device_type;
typedef struct _cl_platform_id *cl_platform_id;
typedef struct _cl_device_id *cl_device_id;

enum { CL_SUCCESS = 0, CL_DEVICE_NOT_FOUND = -1, CL_INVALID_VALUE = -30 };

cl_int clGetDeviceIDs(cl_platform_id platform, cl_device_type type, cl_uint entries, cl_device_id *devices, cl_uint *count)
{
    if ((entries == 0 && devices) || (!devices && !count))
        return CL_INVALID_VALUE;
    if (count)
        *count = 0;
    return CL_DEVICE_NOT_FOUND;
}

cl_int clGetPlatformIDs(cl_uint entries, cl_platform_id *platforms, cl_uint *count)
{
    if ((entries == 0 && platforms) || (!platforms && !count))
        return CL_INVALID_VALUE;
    if (count)
        *count = 0;
    return CL_SUCCESS;
}
