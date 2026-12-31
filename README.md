# Device Status+（仿制版）

仿 Device Status+ 界面的 iOS / iPadOS SwiftUI App，自用学习。深色界面，四个标签：指标 / 硬件 / 工具 / 设置。指标页实时显示 CPU、运行内存、存储、电池、网络（每秒刷新），点 CPU 卡进「CPU 信息」详情页看每核使用率（host_processor_info 真读，E/P 标注按机型规格映射推测，浮动窗口为真画中画悬浮窗（PiP+静音音频保活，每秒刷新；1.2 起四种样式：CPU 使用率卡/每核竖柱卡/图表宽横幅/简洁竖条，另有网速/时钟/温度/速度计小窗），灵动岛为真 Live Activity（带岛 iPhone 上岛，iPad 显示在锁屏，约每 6 秒更新））；硬件页可读 GPS、加速计、陀螺仪、磁力计、气压计、计步等传感器；带本地实时通知（低电量、存储不足、CPU 持续高负载、充电完成，阈值可在设置页调）。

没有电脑也能打包：用 GitHub Actions 的 Mac 机器云编译出**未签名 IPA**，再自己签名安装。

## 一、把代码传到 GitHub

1. 登录 GitHub，新建一个仓库（Repository），比如叫 `device-status-app`，选 Public 或 Private 都行。
2. 上传代码，二选一：
   - **网页上传**：进仓库点 `Add file` → `Upload files`，把本工程所有文件拖进去。注意 `.github/workflows/build-ipa.yml` 在隐藏文件夹里，拖整个文件夹时确认它也传上去了；传完在仓库里能看到 `.github` 文件夹才算成功。
   - **Git 命令**（有电脑时）：
     ```bash
     git init
     git add .
     git commit -m "Device Status+ clone"
     git branch -M main
     git remote add origin https://github.com/你的用户名/device-status-app.git
     git push -u origin main
     ```

## 二、触发云编译

1. 打开仓库的 **Actions** 标签页，第一次会提示启用，点启用。
2. 左边选 **Build Unsigned IPA**，点右边的 **Run workflow** → **Run workflow**。
3. 等几分钟，绿色对勾就是编译成功。推送到 `main` 分支也会自动触发。

## 三、下载 IPA 并自签安装

1. 点进那次成功的运行记录，页面底部 **Artifacts** 里下载 `DeviceStatusPlus-unsigned-ipa`，解压得到 `DeviceStatusPlus-unsigned.ipa`。
2. 这是**未签名** IPA，不能直接装，需要用自签工具签上你自己的 Apple ID 再装到 iPad / iPhone。常见工具名称（自行选择，不保证可用性）：AltStore、SideStore、爱思助手等。
3. **免费 Apple ID 自签的 App 7 天过期**，过期打不开，需要重新签名安装；同时免费账号最多同时签 3 个 App。付费开发者账号签名有效期为 1 年。

## 四、实时通知说明（重要）

- 通知是**本地通知**：App 检测到指标异常（电池低于阈值、存储可用低于阈值、CPU 持续高负载、充电完成）时发通知，阈值在「设置」页可调，工具页有「实时通知」入口可发测试通知。
- **iOS 后台限制**：App 被上划关闭或被系统杀掉后，**不能持续监控**，通知只在 App 前台或短暂后台运行时触发。这不是缺陷，是 iOS 不允许普通 App 后台常驻监控；不要指望它像系统服务一样一直盯着。
- 第一次使用请在设置页点「申请通知权限」并允许，否则收不到通知。

## 五、数据真实性说明

- CPU、内存、存储、电池百分比、网络速率、运行时间、传感器数据均为系统接口真实读数。
- iOS 不开放的数据只能说明、不能显示：电池容量 mAh / 循环次数、芯片温度、实时充电功率（瓦数）。

## 六、工程结构

- `project.yml`：XcodeGen 配置，云编译时自动生成 `.xcodeproj`，所以仓库里不需要工程文件。
- `DeviceStatusPlus/`：SwiftUI 源码（指标 / 硬件 / 工具 / 设置、系统监控、传感器、通知管理）。
- `.github/workflows/build-ipa.yml`：macos runner 上装 XcodeGen → 生成工程 → `xcodebuild archive`（关闭签名）→ 打包未签名 IPA → 上传 artifact。
- 系统要求：iOS / iPadOS 17+。
