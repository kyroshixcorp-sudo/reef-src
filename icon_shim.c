typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern Class object_getClass(id obj);
extern SEL   sel_registerName(const char *name);
extern int   class_addMethod(Class cls, SEL name, IMP imp, const char *types);
extern id    class_createInstance(Class cls, unsigned long extraBytes);

static id imageNamed(id self, SEL _cmd, id name) {
    (void)self; (void)_cmd; (void)name;
    Class nsimage = objc_getClass("NSImage");
    if (!nsimage) return (id)0;
    return class_createInstance(nsimage, 0);
}

static id imageWithContentsOfFile(id self, SEL _cmd, id path) {
    (void)self; (void)_cmd; (void)path;
    Class nsimage = objc_getClass("NSImage");
    if (!nsimage) return (id)0;
    return class_createInstance(nsimage, 0);
}

__attribute__((constructor))
static void icon_shim_init(void) {
    Class nsimage = objc_getClass("NSImage");
    if (!nsimage) return;
    Class meta = object_getClass((id)nsimage);
    class_addMethod(meta, sel_registerName("imageNamed:"), (IMP)imageNamed, "@@:@");
    class_addMethod(meta, sel_registerName("imageWithContentsOfFile:"), (IMP)imageWithContentsOfFile, "@@:@");
}
