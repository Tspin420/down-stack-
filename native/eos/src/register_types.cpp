#include "register_types.h"
#include "downstack_eos.h"
#include <godot_cpp/godot.hpp>

void initialize_downstack_eos(godot::ModuleInitializationLevel level) {
    if (level == godot::MODULE_INITIALIZATION_LEVEL_SCENE) {
        GDREGISTER_CLASS(godot::DownstackEOS);
    }
}
void uninitialize_downstack_eos(godot::ModuleInitializationLevel level) {
    if (level == godot::MODULE_INITIALIZATION_LEVEL_SCENE) {
        godot::DownstackEOS::shutdown_sdk();
    }
}

extern "C" {
GDExtensionBool GDE_EXPORT downstack_eos_library_init(
        GDExtensionInterfaceGetProcAddress get_proc_address,
        GDExtensionClassLibraryPtr library,
        GDExtensionInitialization *initialization) {
    godot::GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize_downstack_eos);
    init.register_terminator(uninitialize_downstack_eos);
    init.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
}
