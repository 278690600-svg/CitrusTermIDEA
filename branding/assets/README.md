# 品牌资源放置说明

把你自己的图标资源按下面文件名放进对应目录，重新执行：

```powershell
node .\scripts\apply-branding.mjs
```

推荐放置的文件：

- `branding/assets/win32/code.ico`
- `branding/assets/win32/code_70x70.png`
- `branding/assets/win32/code_150x150.png`
- `branding/assets/darwin/code.icns`
- `branding/assets/linux/code.png`
- `branding/assets/server/code-192.png`
- `branding/assets/server/code-512.png`
- `branding/assets/server/favicon.ico`

说明：

- 文件名故意沿用 VS Code OSS 目标文件名，脚本可以直接覆盖到上游资源目录。
- 如果某个资源不存在，脚本会跳过，不会报错中断。
- 真正对外发布前，建议补齐 Windows、macOS、Linux 三套图标资源。

