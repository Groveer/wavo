# ARCHITECTURE.md

## Overview
Wavo is designed with a core in C (`wlroots` based) and an extensibility layer in LuaJIT. The architectural goal is to keep the rendering and Wayland protocol processing logic in C, while exposing a fine-grained, high-performance API to Lua for window management and customization.

## Key Architectural Principles

### 1. C-Lua Boundary (Performance)
*   **Avoid Granular Calls in Render Loops**: Never trigger Lua code directly inside the frame render loop unless strictly necessary (e.g., dynamic animation parameters).
*   **FFI Over Traditional C API**: Use LuaJIT’s Foreign Function Interface (FFI) to interface with C structures. This is significantly faster than standard Lua C-API calls because it avoids unnecessary data conversions.
*   **Event-Driven API**: Expose C events (e.g., `new_surface`, `surface_commit`) to Lua as callback hooks. Cache frequently accessed surface state in Lua-side tables, updated by C-side hooks.
*   **Pre-processed Headers**: Since LuaJIT FFI does not include a C preprocessor, build a CI step using `gcc -E` on wlroots and Wavo headers to generate clean, FFI-compatible definitions.

### 2. Rendering Abstraction
*   **Renderer Interface**: Define an internal `WavoRenderer` abstract type (struct of function pointers).
*   **Implementations**:
    *   `WavoRendererVulkan`: Uses Vulkan (e.g., via `wlr_renderer_vulkan`).
    *   `WavoRendererGLES`: Uses OpenGL ES (e.g., via `wlr_renderer_gles2`).
*   **Dispatch**: Compositor core uses the `WavoRenderer` interface, ensuring that the backend selection (Vulkan/GLES) is opaque to the window management logic.

### 3. Window Management (Lua-driven)
*   **State Containers**: Maintain window state (`x`, `y`, `width`, `height`) in C structs.
*   **Lua Mirror**: Mirrors these states to Lua-side tables.
*   **Layout Engine**: User-defined layout algorithms (e.g., `tiling.lua`) take a table of windows and return a table of new geometries. Wavo C-core applies these changes efficiently.

## Confidence
- High: `wlroots` is a proven base for this architecture.
- Medium: The overhead of the Lua-C bridge for fine-grained movements needs rigorous profiling to ensure frame-time consistency.

---
*Last updated: 2026-03-20 after initial architecture research*
