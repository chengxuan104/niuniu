# 币圈牛（Windows 悬浮行情）

这是根据参考视频重新设计的数字货币版桌面悬浮程序。它只读取公开现货行情，不接钱包、不保存账号、不需要 API Key，也不包含下单功能。界面使用 Windows 自带的 WPF，不需要安装 Python 或第三方库。

当前版本已经换成用户提供的 3D 牛角色，并按同一造型补绘成 7 张透明步态关键帧（3 个主姿势 + 4 个中间姿势）。所有帧统一脚底基线和头部中心锚点，以约 60 FPS 按真实时间推进，并只在相邻姿势末段做短促的余弦缓动过渡，从而减少跳帧和腿部叠影：上涨时加速跳动，下跌时放慢下沉，横盘时停在中间帧轻微呼吸。

## 启动

双击“启动币圈牛.cmd”。

如果当前网络不能访问公开行情接口，可双击“演示模式.cmd”先体验完整界面与动作。

运行要求：Windows 10/11。程序使用系统自带的 Windows PowerShell 5.1 和 WPF，没有第三方依赖。

## 操作

- 鼠标拖动：移动悬浮牛。
- 鼠标右键：选择币种、行情源、刷新间隔、大小、配色、声音和置顶。
- 鼠标双击：收起/展开，只保留行情条。
- Esc：收起/展开。

内置币种：BTC、ETH、SOL、BNB、XRP、DOGE、ADA、TRX，交易对均为 USDT 现货。

行情源：

- 自动：优先 Binance 公共只读接口，连接失败时自动切换 OKX。
- Binance：固定使用 Binance 公共只读接口。
- OKX：固定使用 OKX 公共只读接口。
- 演示：本地模拟波动，界面会明确标为“演示”，不会冒充实时行情。

## 安全边界

- 不需要交易所 API Key。
- 不连接钱包，不读取余额，不托管资产。
- 不执行买卖、转账或自动交易。
- 公开行情可能有延迟或暂时中断，仅供信息展示，不构成投资建议。

## 命令行检查

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\CryptoBull.ps1 -SelfTest
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\CryptoBull.ps1 -SmokeTest
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\CryptoBull.ps1 -CheckLive
~~~
