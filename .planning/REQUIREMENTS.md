# Requirements: Wavo

**Defined:** 2026-03-20
**Core Value:** Extensibility without sacrificing performance: Wavo provides low-latency window management and rendering, while allowing users to script layout algorithms and behaviors through a fine-grained Lua API.

## v1 Requirements

### Core Compositor
- [ ] **CORE-01**: Initialize Wayland display and seat via wlroots
- [ ] **CORE-02**: Handle surface creation and window focus
- [ ] **CORE-03**: Support standard Wayland protocols (XDG-shell)

### Lua Extensibility
- [ ] **LUA-01**: Initialize LuaJIT state and load user configuration
- [ ] **LUA-02**: FFI bridge for surface state and layout control
- [ ] **LUA-03**: Lua-defined callback hooks for window events (create, resize, move)

### Rendering
- [ ] **REND-01**: Build abstraction layer for Vulkan and GLES backends
- [ ] **REND-02**: Implement basic damage tracking and surface rendering

### Window Management
- [ ] **WM-01**: User-defined tiling/stacking layout via Lua API
- [ ] **WM-02**: Customizable keybinding registration in Lua
- [ ] **WM-03**: Lua-controllable window animation triggers

## v2 Requirements
- **ANIM-01**: Advanced Lua-scriptable animation engine (tweening/physics)
- **MODR-01**: Built-in moderation/security API for compositors
- **XWAY-01**: Robust XWayland support

## Out of Scope
| Feature | Reason |
|---------|--------|
| Proprietary GPU support | Focus on Mesa/open-source standards |
| Wayland-less support | Design is strictly Wayland-only |

## Traceability
| Requirement | Phase | Status |
|-------------|-------|--------|
| CORE-01 | Phase 1 | Pending |
| CORE-02 | Phase 1 | Pending |
| CORE-03 | Phase 1 | Pending |
| LUA-01 | Phase 2 | Pending |
| LUA-02 | Phase 2 | Pending |
| LUA-03 | Phase 2 | Pending |
| REND-01 | Phase 3 | Pending |
| REND-02 | Phase 3 | Pending |
| WM-01 | Phase 4 | Pending |
| WM-02 | Phase 4 | Pending |
| WM-03 | Phase 4 | Pending |

**Coverage:**
- v1 requirements: 11 total
- Mapped to phases: 11
- Unmapped: 0 ✓

---
*Requirements defined: 2026-03-20*
*Last updated: 2026-03-20 after initial definition*
