#ifndef WAVO_PLUGIN_H
#define WAVO_PLUGIN_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#define WAVO_API_VERSION 2

#ifdef _WIN32
#define WAVO_EXPORT __declspec(dllexport)
#else
#define WAVO_EXPORT __attribute__((visibility("default")))
#endif

typedef struct wavo_compositor wavo_compositor;
typedef struct wavo_view wavo_view;
typedef struct wavo_output wavo_output;

typedef struct {
    int32_t x;
    int32_t y;
} wavo_position;

typedef struct {
    int32_t width;
    int32_t height;
} wavo_size;

typedef struct {
    wavo_position position;
    wavo_size size;
} wavo_geometry;

typedef struct {
    const char* name;
    const char* version;
    const char* author;
    const char* description;
    uint32_t api_version;
} wavo_plugin_info;

typedef struct {
    wavo_plugin_info (*info)(void);
    bool (*init)(void);
    void (*fini)(void);
    void (*handle_event)(uint32_t event_type, void* data);
    void (*config_update)(const char* key, const char* value);
    bool (*layout_view)(wavo_view* view, const wavo_geometry* suggested);
    wavo_view* (*focus_next)(wavo_view* current);
    wavo_view* (*focus_prev)(wavo_view* current);
} wavo_plugin_interface;

WAVO_EXPORT wavo_plugin_interface* wavo_plugin_get_interface(void);

// Event subscription
typedef void (*wavo_event_callback)(wavo_compositor* comp, uint32_t event_type, void* data, void* userdata);

uint64_t wavo_subscribe_event(wavo_compositor* comp, uint32_t event_type, wavo_event_callback callback, void* userdata, int32_t priority);
void wavo_unsubscribe_event(wavo_compositor* comp, uint64_t subscription_id);
void wavo_emit_event(wavo_compositor* comp, uint32_t event_type, void* data);

// Simplified event subscription for plugins
uint64_t wavo_subscribe_event_simple(uint32_t event_type, wavo_event_callback callback, void* userdata);
void wavo_unsubscribe_event_simple(uint64_t subscription_id);

// View operations
wavo_view** wavo_get_views(wavo_compositor* comp, size_t* count);
void wavo_views_free(wavo_view** views);
void wavo_view_set_geometry(wavo_view* view, int32_t x, int32_t y, int32_t width, int32_t height);
void wavo_view_get_geometry(wavo_view* view, int32_t* x, int32_t* y, int32_t* width, int32_t* height);
void wavo_view_set_geometry_struct(wavo_view* view, const wavo_geometry* geometry);
void wavo_view_get_geometry_struct(wavo_view* view, wavo_geometry* geometry);
const char* wavo_view_get_title(wavo_view* view);
const char* wavo_view_get_app_id(wavo_view* view);
bool wavo_view_is_focused(wavo_view* view);
void wavo_view_focus(wavo_view* view);
void wavo_view_close(wavo_view* view);
void wavo_view_set_fullscreen(wavo_view* view, bool fullscreen);
wavo_view* wavo_get_focused_view(wavo_compositor* comp);
uint64_t wavo_view_get_id(wavo_view* view);

// View iteration
wavo_view* wavo_view_get_first(wavo_compositor* comp);
wavo_view* wavo_view_get_next(wavo_view* current);
wavo_view* wavo_view_get_focused(wavo_compositor* comp);

// Output operations
wavo_output** wavo_get_outputs(wavo_compositor* comp, size_t* count);
void wavo_outputs_free(wavo_output** outputs);
void wavo_output_get_size(wavo_output* output, int32_t* width, int32_t* height);
wavo_output* wavo_get_focused_output(wavo_compositor* comp);
uint64_t wavo_output_get_id(wavo_output* output);

// Output iteration and info
size_t wavo_get_output_count(wavo_compositor* comp);
void wavo_get_output_geometry(wavo_output* output, wavo_geometry* geometry);
const char* wavo_get_output_name(wavo_output* output);

// Render hooks
typedef void (*wavo_render_callback)(wavo_compositor* comp, wavo_output* output, void* userdata);
uint64_t wavo_register_render_hook(wavo_compositor* comp, wavo_output* output, wavo_render_callback pre, wavo_render_callback post, void* userdata);
void wavo_unregister_render_hook(wavo_compositor* comp, uint64_t hook_id);

// Simplified render hook for plugins
typedef void (*wavo_render_hook_fn)(wavo_output* output, void* userdata);
uint64_t wavo_register_render_hook_simple(wavo_render_hook_fn pre, wavo_render_hook_fn post, void* userdata);
void wavo_unregister_render_hook_simple(uint64_t hook_id);

typedef enum {
    WAVO_LOG_INFO = 0,
    WAVO_LOG_WARN = 1,
    WAVO_LOG_ERROR = 2,
} wavo_log_level;

void wavo_log(wavo_log_level level, const char* format, ...);

// Configuration access
const char* wavo_config_get_string(const char* key, const char* default_value);
int32_t wavo_config_get_int(const char* key, int32_t default_value);
bool wavo_config_get_bool(const char* key, bool default_value);

#endif