# 手机陪伴终端 iOS（SwiftUI）

SwiftUI 原生重写，bundle id `love.muyu.xingyuan`，iOS 17+。
协议与安卓端一致：Reality Companion 移动网关（默认 6322 端口）。

## 生成工程

本机无 Xcode 时用 XcodeGen 从 `project.yml` 生成 `.xcodeproj`：

```bash
brew install xcodegen
cd ios && xcodegen generate
open Xingyuan.xcodeproj
```

签名选自己的开发者账号（付费账号可走 Codemagic 出 IPA 后 SideKite 安装）。

## 已实现（MVP）

- 配对：health 校验 → /pair 换 session，配对/会话令牌存 Keychain，
  401 自动用保存的配对令牌重配对重试；404 回落旧前缀。
- 连接状态：/status 能力（call/watch/novel/work/games）、游戏目录、
  位置同步状态、/persona Bot 称呼，45 秒轮询 + 前后台上报设备状态
  （电量/充电/设备名，platform=ios）。
- 位置：前台共享与持续（后台）共享，移动感知节流（15s/25m、55s 心跳），
  关闭时 /location/revoke。
- 一起：/room/create 建房（稳定 request_id），通话走原生页，
  一起看/一起读/工作协同先 WKWebView 打开房间页。
- 游戏：/status 游戏目录牌堆（TabView 分页），/game/room/create 开局，
  房间页 WKWebView。
- 通话：房间 URL /join/<ticket> 转 ws /ws?ticket=，ready 后 call_state，
  按住说话录 m4a 以 audio_utterance base64 发送，文字 user_text，
  收 bot_delta/bot_text/audio（AVAudioPlayer）/tts_fallback（系统 TTS），
  静音、断线 resume_token 自动重连。

## 未实现

- 通话摄像头推流（call_frame）、持续聆听 VAD、一起看原生播放器。
- 游戏原生棋盘（先网页房间）、地点管理、活动摘要（iOS 无使用情况访问）。
- 屏幕共享、头像/主题设置、推送通知。

## 注意

- 局域网明文网关靠 Info.plist 的 NSAllowsLocalNetworking 放行，
  公网请用 HTTPS 反代。
- 建房 client 标记发 `ios_native`（安卓为 `android_native`）；
  若网关只认安卓标记，需服务端把 ios_native 一并放行 LAN 明文通话。

