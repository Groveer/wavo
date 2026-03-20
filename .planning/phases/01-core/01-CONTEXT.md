# Phase 1: Core - Context

**Gathered:** 2026-03-20
**Status:** Ready for planning

<domain>
## Phase Boundary
Setup base wlroots compositor core, including display/seat initialization, surface handling, and basic XDG-shell protocol support. This phase establishes the foundation for Lua integration and rendering.
</domain>

<decisions>
## Implementation Decisions

### Surface Management
- C layer fully encapsulates surface lifecycle; Lua receives high-level events only.

### Output/Display
- Support dynamic hot-plugging (plug-and-play) for displays.

### Input Management
- Utilize standard `wlr_seat` automatic handling for keyboard/mouse initialization.

### Claude's Discretion
- Basic XDG-shell configuration and initial seat setup details.
</decisions>

<canonical_refs>
## Canonical References
**Downstream agents MUST read these before planning or implementing.**

### Wayland/wlroots Docs
- `https://gitlab.freedesktop.org/wlroots/wlroots/-/tree/master/docs` — Core wlroots API and compositor setup guides.
- `https://wayland.app/protocols/xdg-shell` — XDG-shell protocol definitions.
</canonical_refs>

<code_context>
## Existing Code Insights
- None (Phase 1 is the entry point).
</code_context>

<deferred>
## Deferred Ideas
- Complex window management logic (Phase 4).
- Vulkan/GLES abstraction (Phase 3).
</deferred>

---
*Phase: 01-core*
*Context gathered: 2026-03-20*
