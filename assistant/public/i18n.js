// Bilingual Simplified Chinese / English dictionary for Verra Setup Assistant.

(() => {
const VERRA_I18N = {
  zh: {
    doc_title: "澄镜安装助手",
    brand_icon: "澄",
    brand_title: "澄镜",
    brand_sub: "iPad 远控 Mac 助手",
    nav_aria: "安装步骤",
    step_0: "开始",
    step_1: "建专属通道",
    step_2: "准备电脑",
    step_3: "连上 iPad",
    step_4: "完成",
    sb_title: "演示模式（不改真实电脑）",
    sb_grant_all: "模拟开好电脑权限",
    sb_connect_ipad: "模拟 iPad 扫码连入",
    sb_reset: "重置演示进度",
    sb_toggle: "演示模式控制 ▴",

    w_mark: "澄",
    w_title: "欢迎使用澄镜",
    w_sub: "只需大约 <strong>3 分钟</strong>，按步骤点完即可用 iPad 高清控制你的 Mac。",
    w_f1_ico: "¥0",
    w_f1_title: '全程免费：<span class="hl-green">额度免费用不完</span>，不用买服务器或苹果开发者账号',
    w_f1_desc: '借用全球知名平台 <span class="hl-blue">Cloudflare</span> 的免费通道（每天 10 万次额度），个人使用<strong>无需绑卡、永不扣费</strong>。',
    w_f2_title: "安全私密：画面只在你自己的两台设备之间直传",
    w_f2_desc: "Cloudflare 仅帮电脑和 iPad 互相找到对方，<strong>绝不经过、也不保存你的电脑画面</strong>。",
    w_f3_title: '网络提醒：<span class="hl-amber">国内使用免费通道需保持 VPN / 代理开启</span>',
    w_f3_desc: "与你平时用的代理软件完全兼容、不冲突；如果你自己有域名，也可以绑上实现国内不开 VPN 直连。",

    s1_title: "建一条你专属的连接通道",
    s1_sub: '使用 <span class="hl-blue">Cloudflare</span> 为你的 Mac 建一个专属门牌号，让外面的 iPad 能找到它。<span class="hl-green">免费额度每天 10 万次用不完、免绑银行卡</span>。',
    s1_worker_label: "通道名称（默认 verra 即可，一般不用改）",
    s1_deploy_btn: "去 Cloudflare 登录并建好",
    s1_deploy_running: "正在自动配置…",
    s1_deploy_redeploy: "重新配置",
    s1_reassure: "点击后会打开浏览器让你登录 <strong>Cloudflare</strong> 并点一次「Allow（允许）」。助手<strong>看不到你的账号密码</strong>，授权后会自动建好全部配置。",
    s1_oauth_wait: '<strong>等待浏览器确认：</strong>请在刚弹出的页面点击蓝色 <strong>Allow</strong> 按钮。',
    s1_oauth_open: "没弹出？点此打开",
    s1_ok_prefix: "✓ 专属通道已就绪：",
    s1_open_logs: "查看详细进度",
    s1_amber: "<strong>网络必看提醒：</strong>免费赠送的 <code>workers.dev</code> 网址在国内访问时，<strong>Mac 和 iPad 需保持日常 VPN / 代理开启状态</strong>（有自有域名可在下方绑定免 VPN 直连）。",
    s1_cf_guide_link: "<strong>还没有 Cloudflare 账号？</strong>点这里看 1 分钟免绑卡注册教程",
    s1_custom_domain_link: "<strong>可选进阶：</strong>绑定自己的域名，实现国内不开 VPN 直连",

    s2_title: "准备你的 Mac 电脑",
    s2_sub: "依次完成下面 <strong>3 项</strong>（全部变绿后「下一步」会自动亮起）。出于苹果安全机制，后两项开关需要你亲手在系统设置里打开。",
    s2_r1_title: "1. 把澄镜主程序装进电脑",
    s2_r1_desc: "自动装到「应用程序」并处理系统拦截，不用敲任何命令",
    s2_r1_ok: "✓ 已装好",
    s2_r1_btn: "一键安装",
    s2_r2_title: "2. 允许传画面给 iPad（录屏与系统录音）",
    s2_r2_desc: "只在连接时实时传画面，<strong>绝不录像</strong>；打开设置后找到「澄镜」拨开开关",
    s2_r2_ok: "✓ 已开启",
    s2_r2_btn: "去打开开关",
    s2_r3_title: "3. 允许 iPad 遥控鼠标键盘（辅助功能）",
    s2_r3_desc: "不开此项只能看画面、点不动电脑；打开设置后勾选「澄镜」即可",
    s2_r3_ok: "✓ 已开启",
    s2_r3_btn: "去打开开关",
    s2_autostart: "电脑开机后自动在后台运行澄镜（出门在外也能随时连，推荐勾选）",

    s3_choose_title: "选择 iPad 上怎么用",
    s3_choose_sub: "两种方式画质同样超清，而且可以同时保留。点击选中一张卡片后点「下一步」。",
    s3_pwa_tag: "最省事 | 永不过期",
    s3_pwa_title: "用 Safari 放到桌面（推荐）",
    s3_pwa_desc: "<strong>30 秒就能连上</strong>，完全不用装软件，也永远不会过期。唯一小区别是屏幕最顶上会留一条显示时间电量的小黑条。",
    s3_nat_tag: "全屏无黑条 | 手写笔最强",
    s3_nat_title: "安装独立 iPad 软件",
    s3_nat_desc: "<strong>彻底隐藏顶部时间电量条</strong>，完整支持 Apple Pencil Pro 悬停与轻捏。需用免费工具每 7 天自动续一次期。",

    s3_back_choose: "← 换一种 iPad 使用方式",
    s3_pwa_head: "用 iPad 扫一扫就能连上",
    s3_qr_gen: "正在生成二维码…",
    s3_qr_gen_sm: "生成中…",
    s3_qr_refresh: "换一个码",
    s3_qr_copy: "复制链接",
    s3_pwa_li1: "打开 iPad 相机扫左边二维码，用 <strong>Safari 浏览器</strong>打开。",
    s3_pwa_li2: "点 Safari 右上角 <strong>分享 → 添加到主屏幕</strong>，桌面就会出现「澄镜」图标。",
    s3_pwa_li3: "点开桌面图标连上后，下方「下一步」会自动亮起！",
    s3_pwa_amber: "<strong>提醒：</strong>若使用免费 <code>workers.dev</code> 通道，请先确保 iPad <strong>已开启 VPN / 代理</strong>。",

    s3_nat_head: "选一种免费装进 iPad 的方式，再扫右侧二维码",
    s3_m1_name: "方式 1：普通安装",
    s3_m1_badge: "推荐",
    s3_m1_hint: "免装 Xcode，用免费 Sideloadly",
    s3_m2_name: "方式 2：AltStore",
    s3_m2_hint: "像应用商店一样一键更新",
    s3_m3_name: "方式 3：Xcode 自动续签",
    s3_m3_hint: "本机已有 Xcode 时最稳",
    s3_sl_li1: "先点下方按钮导出 <code>VerraPad.ipa</code>，并下载免费工具 <strong>Sideloadly</strong>（Mac / Windows 均可）。",
    s3_sl_li2: "把 <code>.ipa</code> 拖进 Sideloadly，填你自己的<strong>免费苹果账号</strong>，勾上 <strong>Wi-Fi Refresh</strong> 点 Start。",
    s3_sl_li3: "在 iPad 设置里信任开发者证书，打开「澄镜」扫右侧二维码即可！",
    s3_sl_export: "导出安装包到「下载」",
    s3_sl_dl: "下载 Sideloadly",
    s3_alt_desc: "如果你平时已经在用 <strong>AltStore</strong>，复制下方官方订阅源链接并添加到 AltStore 即可一键安装与同 Wi-Fi 自动续期（免去手动传 IPA）。",
    s3_alt_copy: "复制订阅源链接",
    s3_alt_json: "查看 JSON",
    s3_alt_site: "AltStore 官网",
    s3_xc_li1: "装好免费 <strong>Xcode</strong> 并登录你的<strong>免费 Apple ID</strong>（免买 99 美元开发者账号）。",
    s3_xc_li2: "用数据线连上 iPad 点「信任」，并开启 iPad <strong>设置 → 隐私与安全性 → 开发者模式</strong>。",
    s3_xc_li3: "点下方蓝色按钮，助手<strong>自动导入工程、签装到 iPad 并开启每 3.5 天纯 Wi-Fi 自动续期</strong>！",
    s3_xc_install: "一键导入、签装并开启自动续期",
    s3_xc_installing: "正在签装到 iPad…",
    s3_xc_guide: "详细操作教程",
    s3_xc_logs: "查看日志",
    s3_xc_refresh: "刷新检测",
    s3_xc_open: "在 Xcode 中打开工程（手动备选）",

    s4_title: "全部准备好了！",
    s4_sub: "以后只要打开 iPad 上的「澄镜」，随时都能流畅控制你的 Mac。",
    s4_devices_cap: "已连过的 iPad（不想让某台设备再连时，点右侧移除就会立刻失效）",

    btn_prev: "上一步",
    btn_clean: "清理临时文件",
    btn_start: "开始配置",
    btn_next_mac: "下一步：准备电脑",
    btn_start_continue: "启动并继续",
    btn_next: "下一步",
    btn_view_done: "查看完成状态",
    btn_finish_close: "完成并关闭",

    m1_title: "1 分钟免费注册 Cloudflare（不用绑卡）",
    m1_green: "<strong>完全免费：</strong>Cloudflare 是全球知名正规云服务商，免费版每天 10 万次额度根本用不完，不会扣费。",
    m1_li1: "点下方「打开注册页」，用任意常用邮箱设个密码注册，并去邮箱点一下验证链接。",
    m1_li2: "若页面让你选套餐，直接选免费的 <strong>Free（$0/月）</strong>，<strong>跳过绑定银行卡</strong>。",
    m1_li3: "<strong>最重要的一步</strong>：进后台后点左侧 <strong>Workers &amp; Pages</strong>，随便起个英文名认领你的免费网址（认领完回到助手就能一键建好）。",
    m1_btn_workers: "去认领免费网址",
    m1_btn_signup: "打开注册页",

    m2_title: "绑定自己的域名（国内不开 VPN 直连）",
    m2_desc: "如果你自己买过域名并托管在 Cloudflare：在后台点进刚建好的 <code>verra</code> → <strong>Settings → Domains &amp; Routes → Add Custom Domain</strong> 填好你的网址，再贴到这里测试生效：",
    m2_placeholder: "https://verra.你的域名.com",
    m2_cancel: "取消",
    m2_save: "测试并切换",

    m3_title: "详细操作记录",
    m3_close: "关闭",
    m4_title: "AltStore 订阅源内容",
    m4_copy: "复制内容",
    m4_close: "关闭",

    m5_title: "Xcode 一键签装与无线自动续期（详细教程）",
    m5_green: "<strong>零成本且最省心：</strong>只需要你平时用的免费 Apple ID（不用买 99 美元开发者账号），不把账号密码交给任何第三方软件。一次装好后，每 3.5 天连着家里 Wi-Fi 自动续期！",
    m5_li1: "<strong>准备 Xcode 并登录免费 Apple ID</strong>：在 Mac App Store 安装免费 <strong>Xcode</strong>（首次打开点一次同意协议），然后点顶部菜单 <strong>Xcode → 设置 (Settings) → 账号 (Accounts) → 左下角 + → Apple Account</strong> 登录。",
    m5_li2: "<strong>用数据线连上 iPad 并开启「开发者模式」</strong>：数据线插上 Mac 后，在 iPad 弹窗点 <strong>「信任」</strong> 并输锁屏密码；再进 iPad <strong>设置 → 隐私与安全性 → 开发者模式</strong> 打开开关并按提示重启一次。",
    m5_li3: "<strong>点「一键导入、签装并开启自动续期」</strong>：助手会自动导入干净的工程、为你的账号生成不冲突的专属签名、编译并直接装到 iPad 桌面，最后自动开启后台每 3.5 天纯 Wi-Fi 续期（首次编译需下载 WebRTC 组件，大约 1–2 分钟）。",
    m5_li4: "<strong>首次打开前在 iPad 上信任一次证书</strong>：若点开 iPad 桌面「澄镜」提示「不受信任的开发者」，前往 iPad <strong>设置 → 通用 → VPN 与设备管理</strong>，点你的 Apple ID 选 <strong>「信任」</strong>，再打开「澄镜」扫右侧二维码即可秒连！",
    m5_li5: "<strong>日常如何维护？</strong>：平时不用管！只要 Mac 开着、iPad 回家连上同一个 Wi-Fi，后台会自动静默续期且配对记录不丢；若出差超 7 天没回家，可先用 Safari 主屏幕图标应急。如果极少数情况下自动识别不到团队，可点「在 Xcode 中打开工程」在 Signing 里手动点一下你的团队后回来重试。",
    m5_btn_appstore: "去 App Store 装 Xcode",
    m5_btn_open_xcode: "打开 Xcode 登录账号",
    m5_btn_ok: "我知道了",

    // Dynamic strings
    tag_wait: "待完成",
    tag_done_relay: "✓ 已建好",
    tag_mac_all_done: "✓ 全部完成",
    tag_mac_progress: (done) => `已完成 ${done}/3`,
    tag_pair_wait: "等待 iPad 扫码",
    tag_pair_done: (n) => `✓ 已连上 ${n} 台 iPad`,
    tag_autorenew_on: "✓ 已开启续期",
    tag_autorenew_off: "未开启续期",
    gate_relay: "请先完成上方「去 Cloudflare 登录并建好」",
    gate_mac_miss_install: "安装澄镜",
    gate_mac_miss_screen: "录屏权限",
    gate_mac_miss_access: "辅助功能",
    gate_mac: (items) => `还差 ${items.length} 项：${items.join("、")}`,
    gate_ipad: "请先用 iPad 扫描二维码连入后继续",
    ver_sandbox: (v) => `v${v} (演示)`,
    log_recorded: "已记录操作日志",
    log_empty: "暂无日志",
    ipa_exported: (p) => `已导出至：${p}`,
    sum_relay_k: "专属连接通道",
    sum_relay_wait: "尚未完成",
    sum_mac_k: "Mac 电脑状态",
    sum_mac_ok: "已上线，随时可连",
    sum_mac_wait: "还有开关未打开",
    sum_renew_k: "无线自动续期",
    sum_renew_ok: "已开启（每 3.5 天自动续期）",
    sum_renew_off: "未开启（Safari 放桌面无需此项）",
    no_devices: "暂无已配对设备。",
    btn_revoke: "移除",
    req_failed: (code) => `请求失败 (HTTP ${code})`,
    toast_qr_refreshed: "二维码已刷新",
    toast_qr_fail: "生成失败",
    toast_close_win: "可以关闭此窗口了",
    toast_opened: "已为你打开对应页面",
    toast_sim_done: (name) => `已执行：${name}`,
    toast_cf_done: "专属通道已建好，可以进入下一步！",
    toast_domain_need: "请输入完整的 https:// 域名",
    toast_domain_ok: "自定义域名验证通过，可以进入下一步！",
    toast_mac_installed: "澄镜主程序已装好",
    toast_xcode_done: "已签装到 iPad 并开启每 3.5 天自动续期！",
    toast_xcode_fail: "Xcode 签装失败",
    toast_xcode_updated: "已更新 Xcode 与 iPad 状态",
    toast_qr_copied: "配对链接已复制",
    toast_copy_fail_qr: "复制失败，请直接扫码",
    toast_ipa_exported: "已导出安装包到「下载」文件夹",
    toast_xcode_started: "开始导入并签装，请保持 iPad 连接…",
    toast_xcode_opened: "已导入干净工程并在 Xcode 中打开",
    toast_alt_url_copied: "AltStore 订阅源链接已复制，可直接贴入 AltStore",
    toast_alt_json_copied: "订阅源内容已复制",
    toast_copy_fail: "复制失败",
    toast_revoked: "已移除该设备",
    toast_cleaned: "临时文件已清理",
    xc_check_xcode: "Xcode 检测中…",
    xc_check_account: "Apple ID 检测中…",
    xc_check_ipad: "iPad 检测中…",
    xc_ok_xcode: "✓ Xcode 已装",
    xc_warn_xcode: "⚠ 需先装 Xcode",
    xc_ok_acct: "✓ Apple ID 已就绪",
    xc_warn_acct_sync: "⚠ 需点手动打开同步团队",
    xc_warn_acct_login: "⚠ 需在 Xcode 登录 Apple ID",
    xc_ok_ipad: (name) => `✓ 已连上 ${name}`,
    xc_warn_ipad_off: (name) => `⚠ ${name} 离线（请插线或解锁）`,
    xc_warn_ipad_none: "⚠ 未发现 iPad（请插线点信任）",
    xc_check_fail: "检测失败，请重试",
  },
  en: {
    doc_title: "Verra Setup Assistant",
    brand_icon: "V",
    brand_title: "Verra",
    brand_sub: "iPad Remote Mac Setup",
    nav_aria: "Setup steps",
    step_0: "Welcome",
    step_1: "Cloudflare Relay",
    step_2: "Prepare Mac",
    step_3: "Connect iPad",
    step_4: "Done",
    sb_title: "Demo Mode (Safe Sandbox)",
    sb_grant_all: "Simulate Mac Permissions",
    sb_connect_ipad: "Simulate iPad QR Pairing",
    sb_reset: "Reset Demo Progress",
    sb_toggle: "Demo Controls ▴",

    w_mark: "V",
    w_title: "Welcome to Verra",
    w_sub: "In about <strong>3 minutes</strong>, follow these steps to control your Apple Silicon Mac from your iPad at full Retina clarity.",
    w_f1_ico: "$0",
    w_f1_title: 'Zero Cost: <span class="hl-green">Free Cloudflare Tier</span>, no VPS or $99 Apple Developer account',
    w_f1_desc: 'Uses your own free <span class="hl-blue">Cloudflare</span> Workers quota (100,000 requests/day). <strong>No credit card required, never billed</strong>.',
    w_f2_title: "Private & Direct: Video streams peer-to-peer between your own devices",
    w_f2_desc: "Cloudflare only helps your Mac and iPad find each other. <strong>Your screen video never passes through or gets stored on Cloudflare</strong>.",
    w_f3_title: 'VPN-Friendly: <span class="hl-amber">Coexists cleanly with everyday VPNs</span>',
    w_f3_desc: "Works alongside Clash, Surge, Shadowrocket, WireGuard, etc. You can also bind your own custom domain on Cloudflare.",

    s1_title: "Create Your Private Relay Channel",
    s1_sub: 'Deploy a tiny <span class="hl-blue">Cloudflare</span> Worker under your own account so your iPad can reach your Mac from anywhere. <span class="hl-green">Free tier (100k req/day), no credit card</span>.',
    s1_worker_label: "Worker Name (default \"verra\" works great)",
    s1_deploy_btn: "Sign in to Cloudflare & Deploy",
    s1_deploy_running: "Deploying automatically…",
    s1_deploy_redeploy: "Re-deploy",
    s1_reassure: "Opens Cloudflare's official OAuth page in your browser—just click <strong>Allow</strong>. Verra <strong>never sees your password</strong> and configures everything automatically.",
    s1_oauth_wait: '<strong>Waiting for browser confirmation:</strong> Click the blue <strong>Allow</strong> button on the Cloudflare page.',
    s1_oauth_open: "Didn't open? Click here",
    s1_ok_prefix: "✓ Relay is live: ",
    s1_open_logs: "View detailed logs",
    s1_amber: "<strong>Mainland China Note:</strong> Free <code>workers.dev</code> URLs require your regular VPN / proxy on both Mac and iPad in Mainland China (or bind a custom domain below for direct access).",
    s1_cf_guide_link: "<strong>New to Cloudflare?</strong> View the 1-minute no-card signup guide",
    s1_custom_domain_link: "<strong>Optional:</strong> Bind your own Cloudflare custom domain",

    s2_title: "Prepare Your Mac",
    s2_sub: "Complete the <strong>3 items</strong> below (Next unlocks automatically once all turn green). macOS requires you to toggle the two privacy permissions manually.",
    s2_r1_title: "1. Install Verra Host App",
    s2_r1_desc: "Installs Verra.app to Applications and clears macOS quarantine automatically",
    s2_r1_ok: "✓ Installed",
    s2_r1_btn: "Install Now",
    s2_r2_title: "2. Screen & System Audio Recording",
    s2_r2_desc: "Streams live only while connected—<strong>never records</strong>. Enable \"Verra\" in System Settings",
    s2_r2_ok: "✓ Granted",
    s2_r2_btn: "Open Settings",
    s2_r3_title: "3. Accessibility (Mouse & Keyboard Control)",
    s2_r3_desc: "Required so your iPad can click and type on your Mac. Enable \"Verra\" in System Settings",
    s2_r3_ok: "✓ Granted",
    s2_r3_btn: "Open Settings",
    s2_autostart: "Launch Verra automatically in the background at login (recommended for remote access)",

    s3_choose_title: "Choose Your iPad Experience",
    s3_choose_sub: "Both deliver the same sharp WebRTC stream and can be used side by side. Pick one and click Next.",
    s3_pwa_tag: "Easiest | Never Expires",
    s3_pwa_title: "Safari Home Screen Web App (Recommended)",
    s3_pwa_desc: "<strong>Connect in 30 seconds</strong> with zero sideloading and no 7-day expiry. Only minor difference: iPadOS keeps the thin top status bar visible.",
    s3_nat_tag: "True Fullscreen | Best Pencil Pro",
    s3_nat_title: "Install Native iPad App (VerraPad)",
    s3_nat_desc: "<strong>Hides the status bar completely</strong> with full Apple Pencil Pro hover & squeeze support. Free Apple ID auto-renews every 7 days.",

    s3_back_choose: "← Choose a different iPad mode",
    s3_pwa_head: "Scan with Your iPad to Connect",
    s3_qr_gen: "Generating QR code…",
    s3_qr_gen_sm: "Generating…",
    s3_qr_refresh: "New code",
    s3_qr_copy: "Copy link",
    s3_pwa_li1: "Scan the QR code on the left with your iPad Camera and open it in <strong>Safari</strong>.",
    s3_pwa_li2: "Tap <strong>Share → Add to Home Screen</strong> in Safari to save the Verra icon.",
    s3_pwa_li3: "Open Verra from your Home Screen—once connected, Next unlocks automatically!",
    s3_pwa_amber: "<strong>Tip:</strong> If using a free <code>workers.dev</code> URL in Mainland China, make sure your iPad VPN / proxy is on.",

    s3_nat_head: "Pick a free iPad install method, then scan the QR code",
    s3_m1_name: "Option 1: Sideloadly",
    s3_m1_badge: "Recommended",
    s3_m1_hint: "No Xcode needed, free tool",
    s3_m2_name: "Option 2: AltStore",
    s3_m2_hint: "One-tap updates like an App Store",
    s3_m3_name: "Option 3: Xcode Auto-Renew",
    s3_m3_hint: "Most reliable if Xcode is installed",
    s3_sl_li1: "Export <code>VerraPad.ipa</code> below and download the free <strong>Sideloadly</strong> app (macOS / Windows).",
    s3_sl_li2: "Drop the <code>.ipa</code> into Sideloadly, enter your <strong>free Apple ID</strong>, check <strong>Wi-Fi Refresh</strong>, and click Start.",
    s3_sl_li3: "Trust the developer certificate in iPad Settings, open VerraPad, and scan the QR code!",
    s3_sl_export: "Export IPA to Downloads",
    s3_sl_dl: "Download Sideloadly",
    s3_alt_desc: "Already using <strong>AltStore</strong>? Copy our official source URL below and add it to AltStore for one-tap install and Wi-Fi auto-refresh.",
    s3_alt_copy: "Copy Source URL",
    s3_alt_json: "View JSON",
    s3_alt_site: "AltStore Website",
    s3_xc_li1: "Install free <strong>Xcode</strong> and sign in with your <strong>free Apple ID</strong> (no $99 Developer account needed).",
    s3_xc_li2: "Connect your iPad via USB, tap <strong>Trust</strong>, and enable <strong>Settings → Privacy &amp; Security → Developer Mode</strong>.",
    s3_xc_li3: "Click the blue button below—Verra <strong>imports the project, installs to your iPad, and sets up automatic Wi-Fi renewal every 3.5 days</strong>!",
    s3_xc_install: "Import, Install & Enable Auto-Renew",
    s3_xc_installing: "Installing to iPad…",
    s3_xc_guide: "Step-by-step Guide",
    s3_xc_logs: "View Logs",
    s3_xc_refresh: "Refresh Check",
    s3_xc_open: "Open Project in Xcode (Manual)",

    s4_title: "You're All Set!",
    s4_sub: "Open Verra on your iPad anytime to control your Mac smoothly.",
    s4_devices_cap: "Paired iPads (click Remove to revoke access immediately)",

    btn_prev: "Back",
    btn_clean: "Clean Temp Cache",
    btn_start: "Get Started",
    btn_next_mac: "Next: Prepare Mac",
    btn_start_continue: "Start Host & Continue",
    btn_next: "Next",
    btn_view_done: "View Summary",
    btn_finish_close: "Done & Close",

    m1_title: "Free 1-Minute Cloudflare Signup (No Credit Card)",
    m1_green: "<strong>100% Free:</strong> Cloudflare's free Workers plan gives you 100,000 requests/day—far more than personal use ever needs, with zero charges.",
    m1_li1: "Click \"Open Signup\" below, register with any email, and verify your email address.",
    m1_li2: "Choose the <strong>Free ($0/mo)</strong> plan and <strong>skip adding a credit card</strong>.",
    m1_li3: "<strong>Important:</strong> Click <strong>Workers &amp; Pages</strong> in the left sidebar and claim your free <code>workers.dev</code> subdomain once, then return here to deploy.",
    m1_btn_workers: "Claim Free Subdomain",
    m1_btn_signup: "Open Signup",

    m2_title: "Bind Your Own Custom Domain",
    m2_desc: "If you have a domain managed on Cloudflare: open your <code>verra</code> Worker → <strong>Settings → Domains &amp; Routes → Add Custom Domain</strong>, then paste the URL below to verify:",
    m2_placeholder: "https://verra.yourdomain.com",
    m2_cancel: "Cancel",
    m2_save: "Test & Switch",

    m3_title: "Detailed Operation Logs",
    m3_close: "Close",
    m4_title: "AltStore Source JSON",
    m4_copy: "Copy JSON",
    m4_close: "Close",

    m5_title: "Xcode One-Click Install & Wi-Fi Auto-Renew Guide",
    m5_green: "<strong>Free & Self-Contained:</strong> Uses your free personal Apple ID (no $99 Developer account) without sharing credentials with third-party tools. Renews silently over home Wi-Fi every 3.5 days.",
    m5_li1: "<strong>Install Xcode & Sign In:</strong> Install free <strong>Xcode</strong> from the Mac App Store, accept the license once, then open <strong>Xcode → Settings → Accounts → + → Apple Account</strong>.",
    m5_li2: "<strong>Connect iPad via USB & Enable Developer Mode:</strong> Plug in your iPad, tap <strong>Trust</strong>, then enable <strong>Settings → Privacy &amp; Security → Developer Mode</strong> and reboot once.",
    m5_li3: "<strong>Click \"Import, Install & Enable Auto-Renew\":</strong> Verra sets up a clean project copy, assigns a unique bundle ID for your team, builds & installs to your iPad, and schedules automatic Wi-Fi renewal every 3.5 days.",
    m5_li4: "<strong>Trust Certificate Once on iPad:</strong> If opening VerraPad shows \"Untrusted Developer\", go to iPad <strong>Settings → General → VPN &amp; Device Management</strong>, tap your Apple ID, and choose <strong>Trust</strong>.",
    m5_li5: "<strong>Zero Daily Maintenance:</strong> Whenever your Mac and iPad share the same Wi-Fi, background renewal runs automatically without losing pairing. If you travel >7 days, Safari PWA works seamlessly as backup.",
    m5_btn_appstore: "Get Xcode on App Store",
    m5_btn_open_xcode: "Open Xcode Accounts",
    m5_btn_ok: "Got It",

    // Dynamic strings
    tag_wait: "Pending",
    tag_done_relay: "✓ Ready",
    tag_mac_all_done: "✓ All Ready",
    tag_mac_progress: (done) => `${done}/3 Complete`,
    tag_pair_wait: "Waiting for iPad",
    tag_pair_done: (n) => (n === 1 ? "✓ 1 iPad Paired" : `✓ ${n} iPads Paired`),
    tag_autorenew_on: "✓ Auto-Renew On",
    tag_autorenew_off: "Auto-Renew Off",
    gate_relay: "Complete Cloudflare deployment above first",
    gate_mac_miss_install: "Install Verra",
    gate_mac_miss_screen: "Screen Recording",
    gate_mac_miss_access: "Accessibility",
    gate_mac: (items) => `Remaining (${items.length}): ${items.join(", ")}`,
    gate_ipad: "Scan the QR code with your iPad to continue",
    ver_sandbox: (v) => `v${v} (Demo)`,
    log_recorded: "Operation log recorded",
    log_empty: "No logs yet",
    ipa_exported: (p) => `Exported to: ${p}`,
    sum_relay_k: "Private Relay",
    sum_relay_wait: "Not configured",
    sum_mac_k: "Mac Host Status",
    sum_mac_ok: "Online and ready",
    sum_mac_wait: "Permissions pending",
    sum_renew_k: "Wi-Fi Auto-Renew",
    sum_renew_ok: "Enabled (every 3.5 days)",
    sum_renew_off: "Off (not needed for Safari Web App)",
    no_devices: "No paired devices yet.",
    btn_revoke: "Remove",
    req_failed: (code) => `Request failed (HTTP ${code})`,
    toast_qr_refreshed: "QR code refreshed",
    toast_qr_fail: "Failed to generate QR",
    toast_close_win: "You can close this window now",
    toast_opened: "Opened requested page",
    toast_sim_done: (name) => `Simulated: ${name}`,
    toast_cf_done: "Private relay is ready! Click Next to continue.",
    toast_domain_need: "Please enter a full https:// URL",
    toast_domain_ok: "Custom domain verified! Click Next to continue.",
    toast_mac_installed: "Verra.app installed",
    toast_xcode_done: "Installed to iPad with 3.5-day Wi-Fi auto-renew!",
    toast_xcode_fail: "Xcode install failed",
    toast_xcode_updated: "Xcode & iPad status refreshed",
    toast_qr_copied: "Pairing link copied",
    toast_copy_fail_qr: "Copy failed; please scan the QR code",
    toast_ipa_exported: "Exported IPA to Downloads folder",
    toast_xcode_started: "Importing & installing—keep your iPad connected…",
    toast_xcode_opened: "Clean project opened in Xcode",
    toast_alt_url_copied: "AltStore source URL copied",
    toast_alt_json_copied: "AltStore JSON copied",
    toast_copy_fail: "Copy failed",
    toast_revoked: "Device removed",
    toast_cleaned: "Temporary cache cleaned",
    xc_check_xcode: "Checking Xcode…",
    xc_check_account: "Checking Apple ID…",
    xc_check_ipad: "Checking iPad…",
    xc_ok_xcode: "✓ Xcode Ready",
    xc_warn_xcode: "⚠ Install Xcode",
    xc_ok_acct: "✓ Apple ID Ready",
    xc_warn_acct_sync: "⚠ Open Xcode to Sync Team",
    xc_warn_acct_login: "⚠ Sign in to Xcode",
    xc_ok_ipad: (name) => `✓ ${name} Connected`,
    xc_warn_ipad_off: (name) => `⚠ ${name} Offline (Plug in / Unlock)`,
    xc_warn_ipad_none: "⚠ No iPad Found (Plug in & Trust)",
    xc_check_fail: "Check failed, retry",
  },
};

function detectInitialLang() {
  const params = new URLSearchParams(window.location.search);
  const qLang = (params.get("lang") || "").toLowerCase();
  if (qLang.startsWith("zh")) return "zh";
  if (qLang.startsWith("en")) return "en";

  try {
    const saved = localStorage.getItem("verra.assistant.lang");
    if (saved === "zh" || saved === "en") return saved;
  } catch {}

  const sysLang = (params.get("syslang") || "").toLowerCase();
  if (sysLang.startsWith("zh")) return "zh";
  if (sysLang.startsWith("en")) return "en";

  return /^zh(?:-|$)/i.test(navigator.language || "") ? "zh" : "en";
}

let currentLang = detectInitialLang();

function tr(key, ...args) {
  const dict = VERRA_I18N[currentLang] || VERRA_I18N.en;
  const val = dict[key] ?? VERRA_I18N.en[key] ?? key;
  return typeof val === "function" ? val(...args) : val;
}

function applyStaticTranslations() {
  document.documentElement.lang = currentLang === "zh" ? "zh-CN" : "en";
  document.title = tr("doc_title");
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    el.textContent = tr(el.dataset.i18n);
  });
  document.querySelectorAll("[data-i18n-html]").forEach((el) => {
    el.innerHTML = tr(el.dataset.i18nHtml);
  });
  document.querySelectorAll("[data-i18n-placeholder]").forEach((el) => {
    el.setAttribute("placeholder", tr(el.dataset.i18nPlaceholder));
  });
  document.querySelectorAll("[data-i18n-aria]").forEach((el) => {
    el.setAttribute("aria-label", tr(el.dataset.i18nAria));
  });
  document.querySelectorAll("[data-set-lang]").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.setLang === currentLang);
  });
}

function setLang(lang, persist = true) {
  if (lang !== "zh" && lang !== "en") return;
  currentLang = lang;
  if (persist) {
    try {
      localStorage.setItem("verra.assistant.lang", lang);
    } catch {}
  }
  if (window.webkit?.messageHandlers?.verraLang) {
    window.webkit.messageHandlers.verraLang.postMessage(lang);
  }
  applyStaticTranslations();
  if (typeof window.__verraOnLangChanged === "function") {
    window.__verraOnLangChanged();
  }
}

window.VERRA_LANG_API = {
  get: () => currentLang,
  set: setLang,
  tr,
  apply: applyStaticTranslations,
};
})();
