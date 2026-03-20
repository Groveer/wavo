# Wavo Wayland Compositor

## What This Is
Wavo is a high-performance, highly configurable Wayland compositor written in C, leveraging LuaJIT for extensive user-defined customization. It aims to provide a flexible environment where advanced users can control window management, animations, and keybindings via a robust set of Lua APIs, inspired by the extensibility of Neovim.

## Core Value
Extensibility without sacrificing performance: Wavo provides low-latency window management and rendering, while allowing users to script layout algorithms and behaviors through a fine-grained Lua API.

## Requirements

### Validated
(None yet — ship to validate)

### Active
- [ ] Implement robust Wayland compositor core based on wlroots
- [ ] Develop LuaJIT bindings for fine-grained window state and layout control
- [ ] Build a modular rendering abstraction layer for Vulkan/GLES backends
- [ ] Create API for user-defined window management (tiling/stacking/keybindings)
- [ ] Implement animation engine controllable via Lua

### Out of Scope
- [ ] X11-only support — Wavo is Wayland-first, with XWayland for legacy support
- [ ] Proprietary GPU driver-specific optimizations — Wavo targets standard open-source graphics drivers (Mesa)

## Context
- Development leverages `wlroots` to handle core Wayland protocol complexity.
- Focus on minimizing context-switching overhead between Lua and C layers.
- Architecture mimics `wlroots`' renderer abstraction to support multiple backends (Vulkan/GLES).

## Constraints
- **Language**: C for performance-critical core; LuaJIT for configuration and plugin APIs.
- **Dependency**: Must maintain compatibility with `wlroots` releases.
- **Performance**: API calls from Lua must not introduce perceivable input lag or frame drops.

## Key Decisions
| Decision | Rationale | Outcome |
|----------|-----------|---------|
| Base on wlroots | Avoid reinventing the Wayland protocol stack, focus on unique Lua-driven compositing logic. | — Pending |
| LuaJIT for API | High-performance execution of user scripts while providing familiar Neovim-like configurability. | — Pending |
| Renderer Abstraction | Ensures modularity for Vulkan/GLES support without monolithic branching. | — Pending |

---
*Last updated: 2026-03-20 after initialization*
