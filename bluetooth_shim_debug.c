#include <stdio.h>
#include <dlfcn.h>

typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);
extern void *class_getClassMethod(Class cls, SEL name);

static id registerForConnectNotifications(id self, SEL _cmd, id observer, SEL inSelector) {
    (void)self; (void)_cmd; (void)observer; (void)inSelector;
    return (id)0;
}

__attribute__((constructor))
static void bluetooth_shim_init(void) {
    void *h = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY);
    fprintf(stderr, "[bt-shim] dlopen=%p err=%s\n", h, h ? "ok" : dlerror());

    Class cls = objc_getClass("IOBluetoothDevice");
    fprintf(stderr, "[bt-shim] cls=%p\n", (void*)cls);
    if (!cls) return;

    Class meta = object_getClass((id)cls);
    SEL sel = sel_registerName("registerForConnectNotifications:selector:");
    int ok = class_addMethod(meta, sel, (IMP)registerForConnectNotifications, "@@:@:@");
    fprintf(stderr, "[bt-shim] addMethod ok=%d\n", ok);

    void *m = class_getClassMethod(cls, sel);
    fprintf(stderr, "[bt-shim] class_getClassMethod=%p\n", m);
}
