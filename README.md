# Wavo

基于 zig-wlroots 的高可配置 Wayland 合成器。

## 特性

- 事件驱动架构
- C ABI 插件系统
- 声明式 TOML 配置
- 多渲染后端支持 (OpenGL/Vulkan/Software)

## 构建

```bash
zig build
```

## 运行

```bash
zig build run
```

## 依赖

- Zig 0.15+
- wlroots 0.18+
- wayland-server
- OpenGL ES 3.0
- libinput
- libdrm

## 项目结构

```
src/
├── main.zig          # 入口点
├── compositor.zig    # 核心合成器
├── event_bus.zig     # 事件总线
├── window_manager.zig # 窗口管理
├── output_manager.zig # 输出管理
├── input_handler.zig  # 输入处理
├── types.zig         # 类型定义
└── render/           # 渲染后端
    ├── renderer.zig  # 渲染器抽象
    └── opengl.zig    # OpenGL 后端
```

## 许可证

MIT