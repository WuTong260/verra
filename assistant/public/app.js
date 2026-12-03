const csrfToken = document.querySelector('meta[name="verra-token"]')?.getAttribute("content") || "";
let currentStep = 0;
let ipadMode = "pwa";        // "pwa" | "native"
let ipadStage = "choose";    // "choose" | "pwa" | "native"
let latestState = null;
let lastPairingUrl = "";
let autoQrRequested = false;
let xcodeInspectLoaded = false;
let lastXcodeTaskStatus = "";

const $ = (sel) => document.querySelector(sel);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));

function showToast(msg, isErr = false) {
  const el = $("#inline-toast");
  const gate = $("#gate-hint");
  el.textContent = msg;
  el.className = `inline-toast${isErr ? " err" : ""}`;
  el.classList.remove("hidden");
  gate.classList.add("hidden");
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => {
    el.classList.add("hidden");
    updateGatingAndBottomBar();
  }, 4000);
}

async function copyText(text) {
  if (window.webkit?.messageHandlers?.verraCopy) {
    window.webkit.messageHandlers.verraCopy.postMessage(text);
    return true;
  }
  if (navigator.clipboard?.writeText) {
    await navigator.clipboard.writeText(text);
    return true;
  }
  return false;
}

async function api(method, url, body = null) {
  const headers = { "X-Verra-Token": csrfToken };
  if (body !== null) headers["Content-Type"] = "application/json";
  const res = await fetch(url, {
    method,
    headers,
    body: body !== null ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data.error || `请求失败 (HTTP ${res.status})`);
  }
  return data;
}

function openModal(id) {
  const el = document.getElementById(id);
  if (el) el.classList.remove("hidden");
}

function closeAllModals() {
  $$(".modal-backdrop").forEach((m) => m.classList.add("hidden"));
}

function computeProgress(s) {
  const relayOk = Boolean(s?.relay?.url && s?.relay?.healthy);
  const p = s?.mac?.permissions || {};
  const macInstalled = Boolean(s?.mac?.installed);
  const permScreen = Boolean(p.screen_recording);
  const permAccess = Boolean(p.accessibility);
  const macDoneCount = (macInstalled ? 1 : 0) + (permScreen ? 1 : 0) + (permAccess ? 1 : 0);
  const macReady = macDoneCount === 3;
  const pairedCount = (s?.pairing?.devices || []).length;
  const ipadReady = pairedCount > 0;

  // Strict sequential unlocking: step N unlocks only when all previous steps are done.
  let maxUnlockedStep = 1; // Step 0 -> Step 1 always reachable once user starts
  if (relayOk) maxUnlockedStep = 2;
  if (relayOk && macReady) maxUnlockedStep = 3;
  if (relayOk && macReady && ipadReady) maxUnlockedStep = 4;

  return { relayOk, macInstalled, permScreen, permAccess, macDoneCount, macReady, pairedCount, ipadReady, maxUnlockedStep };
}

function updateGatingAndBottomBar() {
  const prog = computeProgress(latestState);
  const prevBtn = $("#btn-prev");
  const cleanBtn = $("#btn-clean-cache");
  const nextBtn = $("#btn-next");
  const gateHint = $("#gate-hint");
  const toastVisible = !$("#inline-toast").classList.contains("hidden");

  // Lock/unlock sidebar steps strictly based on completed prerequisites
  $$(".nav-item").forEach((el) => {
    const step = Number(el.dataset.step);
    const locked = step > prog.maxUnlockedStep;
    el.classList.toggle("locked", locked);
    el.disabled = locked;
  });

  prevBtn.classList.toggle("hidden", currentStep === 0 || currentStep === 4);
  cleanBtn.classList.toggle("hidden", currentStep !== 4);

  let canProceed = true;
  let hintText = "";

  if (currentStep === 0) {
    nextBtn.textContent = "开始配置";
  } else if (currentStep === 1) {
    nextBtn.textContent = "下一步：准备电脑";
    canProceed = prog.relayOk;
    if (!canProceed) hintText = "请先完成上方「去 Cloudflare 登录并建好」";
  } else if (currentStep === 2) {
    nextBtn.textContent = "启动并继续";
    canProceed = prog.macReady;
    if (!canProceed) {
      const missing = [];
      if (!prog.macInstalled) missing.push("安装澄镜");
      if (!prog.permScreen) missing.push("录屏权限");
      if (!prog.permAccess) missing.push("辅助功能");
      hintText = `还差 ${missing.length} 项：${missing.join("、")}`;
    }
  } else if (currentStep === 3) {
    if (ipadStage === "choose") {
      nextBtn.textContent = "下一步";
      canProceed = true;
    } else {
      nextBtn.textContent = "查看完成状态";
      canProceed = prog.ipadReady;
      if (!canProceed) hintText = "请先用 iPad 扫描二维码连入后继续";
    }
  } else {
    nextBtn.textContent = "完成并关闭";
    canProceed = true;
  }

  nextBtn.disabled = !canProceed;
  if (!toastVisible && hintText) {
    gateHint.textContent = hintText;
    gateHint.classList.remove("hidden");
  } else {
    gateHint.classList.add("hidden");
  }
}

function setIpadStage(stage) {
  ipadStage = stage;
  $("#ipad-stage-choose").classList.toggle("hidden", stage !== "choose");
  $("#ipad-stage-pwa").classList.toggle("hidden", stage !== "pwa");
  $("#ipad-stage-native").classList.toggle("hidden", stage !== "native");
  updateGatingAndBottomBar();

  if ((stage === "pwa" || stage === "native") && !lastPairingUrl && !autoQrRequested) {
    autoQrRequested = true;
    generateQr(true);
  }
}

function goStep(step) {
  const prog = computeProgress(latestState);
  const target = Math.max(0, Math.min(4, Number(step)));
  if (target > prog.maxUnlockedStep) return;

  currentStep = target;
  $$(".nav-item").forEach((el) => {
    el.classList.toggle("active", Number(el.dataset.step) === currentStep);
  });
  $$(".view").forEach((el) => {
    el.classList.toggle("hidden", Number(el.dataset.view) !== currentStep);
  });
  updateGatingAndBottomBar();
}

function setNavDone(stepIndex, isDone) {
  const item = $(`.nav-item[data-step="${stepIndex}"]`);
  const badge = $(`#nb-${stepIndex}`);
  if (!item || !badge) return;
  item.classList.toggle("done", isDone);
  badge.textContent = isDone ? "✓" : String(stepIndex + 1);
}

function setTag(el, text, cls) {
  if (!el) return;
  el.textContent = text;
  el.className = `status-tag ${cls}`;
}

function renderState(s) {
  latestState = s;
  const prog = computeProgress(s);

  // Sandbox discreet toggle
  $("#sandbox-widget").classList.toggle("hidden", s.mode !== "sandbox");
  $("#version-note").textContent = s.mode === "sandbox" ? "v0.16.0 (演示)" : "v0.16.0";

  // Step badges
  setNavDone(0, currentStep > 0 || prog.relayOk);
  setNavDone(1, prog.relayOk);
  setNavDone(2, prog.macReady);
  setNavDone(3, prog.ipadReady);
  setNavDone(4, prog.relayOk && prog.macReady && prog.ipadReady);

  // Step 1: Relay
  setTag($("#relay-pill"), prog.relayOk ? "✓ 已建好" : "待完成", prog.relayOk ? "tag-ok" : "tag-wait");
  $("#btn-deploy-cf").disabled = Boolean(s.task.running);
  $("#btn-deploy-cf").textContent = s.task.running ? "正在自动配置…" : prog.relayOk ? "重新配置" : "去 Cloudflare 登录并建好";

  if (s.task.oauthUrl) {
    $("#cf-oauth-row").classList.remove("hidden");
    $("#cf-oauth-link").href = s.task.oauthUrl;
  } else {
    $("#cf-oauth-row").classList.add("hidden");
  }

  if (s.relay.url) {
    $("#relay-ok-row").classList.remove("hidden");
    $("#relay-url-text").textContent = s.relay.url;
  } else {
    $("#relay-ok-row").classList.add("hidden");
  }

  if (s.task.logs && s.task.logs.length > 0) {
    $("#deploy-status-line").classList.remove("hidden");
    $("#deploy-status-text").textContent = s.task.message || "已记录操作日志";
    $("#deploy-logs-pre").textContent = s.task.logs.join("\n");
  } else {
    $("#deploy-status-line").classList.add("hidden");
  }

  // Step 2: Mac App & Permissions
  setTag($("#mac-pill"), prog.macReady ? "✓ 全部完成" : `已完成 ${prog.macDoneCount}/3`, prog.macReady ? "tag-ok" : "tag-wait");
  $("#st-mac-inst").classList.toggle("hidden", !prog.macInstalled);
  $("#btn-install-mac").classList.toggle("hidden", prog.macInstalled);

  $("#st-perm-screen").classList.toggle("hidden", !prog.permScreen);
  $("#btn-perm-screen").classList.toggle("hidden", prog.permScreen);

  $("#st-perm-access").classList.toggle("hidden", !prog.permAccess);
  $("#btn-perm-access").classList.toggle("hidden", prog.permAccess);

  // Step 3: iPad Pairing
  const pairLabel = prog.ipadReady ? `✓ 已连上 ${prog.pairedCount} 台 iPad` : "等待 iPad 扫码";
  const pairCls = prog.ipadReady ? "tag-ok" : "tag-wait";
  setTag($("#pwa-pair-tag"), pairLabel, pairCls);
  setTag($("#native-pair-tag"), pairLabel, pairCls);

  if (s.pairing.active?.qrSvg) {
    lastPairingUrl = s.pairing.active.url;
    $("#qr-box-pwa").innerHTML = s.pairing.active.qrSvg;
    $("#qr-box-native").innerHTML = s.pairing.active.qrSvg;
  }

  if (s.ipad.exportedIpaPath) {
    $("#ipa-note").textContent = `已导出至：${s.ipad.exportedIpaPath}`;
  }
  setTag($("#autorenew-tag"), s.ipad.autorenewConfigured ? "✓ 已开启续期" : "未开启续期", s.ipad.autorenewConfigured ? "tag-ok" : "tag-wait");

  // Xcode one-click install task status
  const xcLine = $("#xcode-status-line");
  const xcBtn = $("#btn-xcode-install");
  if (s.task && s.task.kind === "xcode_install") {
    xcLine.classList.remove("hidden");
    $("#xcode-status-text").textContent = s.task.message || "";
    $("#deploy-logs-pre").textContent = (s.task.logs || []).join("\n") || "暂无日志";
    xcBtn.disabled = Boolean(s.task.running);
    xcBtn.textContent = s.task.running ? "正在签装到 iPad…" : "一键导入、签装并开启自动续期";
    if (s.task.status !== lastXcodeTaskStatus) {
      if (s.task.status === "success") {
        showToast("已签装到 iPad 并开启每 3.5 天自动续期！");
        refreshXcodeStatus(false);
      } else if (s.task.status === "error") {
        showToast(s.task.message || "Xcode 签装失败", true);
      }
      lastXcodeTaskStatus = s.task.status;
    }
  } else if (xcBtn) {
    xcBtn.disabled = Boolean(s.task && s.task.running);
  }
  if (s.assets.altStoreSource) {
    $("#altstore-pre").textContent = JSON.stringify(s.assets.altStoreSource, null, 2);
  }

  // Step 4: Done & Devices
  const summaryRows = [
    { k: "专属连接通道", v: s.relay.url || "尚未完成", ok: prog.relayOk },
    { k: "Mac 电脑状态", v: prog.macReady ? "已上线，随时可连" : "还有开关未打开", ok: prog.macReady },
    { k: "无线自动续期", v: s.ipad.autorenewConfigured ? "已开启（每 3.5 天自动续期）" : "未开启（Safari 放桌面无需此项）", ok: s.ipad.autorenewConfigured },
  ];
  $("#done-summary").innerHTML = summaryRows
    .map(
      (r) => `<div class="group-row">
        <div class="group-title">${r.k}</div>
        <div class="${r.ok ? "ok-badge" : "sub-note"}" style="margin:0">${r.v}</div>
      </div>`
    )
    .join("");

  const devList = $("#devices-list");
  if (prog.pairedCount === 0) {
    devList.innerHTML = `<div class="group-row"><span class="sub-note" style="margin:0">暂无已配对设备。</span></div>`;
  } else {
    devList.innerHTML = s.pairing.devices
      .map((d) => {
        const id = d.id || d.prefix || "unknown";
        const label = d.label || d.name || `iPad (${id})`;
        return `<div class="group-row">
          <div><span class="group-title">${label}</span> <code style="margin-left:6px">${id}</code></div>
          <button class="btn-danger-ghost" data-revoke="${id}">移除</button>
        </div>`;
      })
      .join("");
  }

  // If reset pushed maxUnlockedStep below currentStep, return to valid step cleanly
  if (currentStep > prog.maxUnlockedStep) {
    goStep(prog.maxUnlockedStep);
  } else {
    updateGatingAndBottomBar();
  }
}

async function refreshState() {
  try {
    const s = await api("GET", "/api/state");
    renderState(s);
  } catch (err) {
    console.error(err);
  }
}

async function generateQr(silent = false) {
  try {
    const res = await api("POST", "/api/pairing/create", {});
    lastPairingUrl = res.url;
    $("#qr-box-pwa").innerHTML = res.qrSvg;
    $("#qr-box-native").innerHTML = res.qrSvg;
    if (!silent) showToast("二维码已刷新");
  } catch (err) {
    const safeMsg = String(err.message || "生成失败").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const msg = `<span class="qr-err">${safeMsg}</span>`;
    $("#qr-box-pwa").innerHTML = msg;
    $("#qr-box-native").innerHTML = msg;
    if (!silent) showToast(err.message, true);
  }
}

// Sidebar navigation
$$(".nav-item").forEach((el) => {
  el.addEventListener("click", () => {
    if (!el.disabled) goStep(el.dataset.step);
  });
});

// Bottom primary & back buttons
$("#btn-prev").addEventListener("click", () => {
  if (currentStep === 3 && ipadStage !== "choose") {
    setIpadStage("choose");
  } else {
    goStep(currentStep - 1);
  }
});

$("#btn-next").addEventListener("click", async () => {
  if ($("#btn-next").disabled) return;
  if (currentStep === 0) {
    goStep(1);
  } else if (currentStep === 1) {
    goStep(2);
  } else if (currentStep === 2) {
    try {
      await api("POST", "/api/host/start", { autostart: $("#chk-autostart").checked });
      await refreshState();
      goStep(3);
    } catch (err) {
      showToast(err.message, true);
    }
  } else if (currentStep === 3) {
    if (ipadStage === "choose") {
      setIpadStage(ipadMode);
    } else {
      goStep(4);
    }
  } else if (currentStep === 4) {
    if (window.webkit?.messageHandlers?.verraClose) {
      window.webkit.messageHandlers.verraClose.postMessage("close");
    } else {
      window.close();
      showToast("可以关闭此窗口了");
    }
  }
});

// Modals
$$("[data-modal]").forEach((el) => el.addEventListener("click", () => openModal(el.dataset.modal)));
$$("[data-close-modal]").forEach((el) => el.addEventListener("click", closeAllModals));
$$(".modal-backdrop").forEach((el) => {
  el.addEventListener("click", (ev) => {
    if (ev.target === el) closeAllModals();
  });
});
document.addEventListener("keydown", (ev) => {
  if (ev.key === "Escape") {
    closeAllModals();
    $("#sandbox-popover").classList.add("hidden");
  }
});
$("#btn-open-logs").addEventListener("click", () => openModal("modal-logs"));

// External open targets
$$("[data-open]").forEach((el) => {
  el.addEventListener("click", async () => {
    try {
      await api("POST", "/api/open-settings", { target: el.dataset.open });
      showToast("已为你打开对应页面");
    } catch (err) {
      showToast(err.message, true);
    }
  });
});

// Sandbox popover
$("#btn-sandbox-toggle").addEventListener("click", () => {
  $("#sandbox-popover").classList.toggle("hidden");
});
$$("[data-sim]").forEach((el) => {
  el.addEventListener("click", async () => {
    try {
      await api("POST", "/api/sandbox/simulate", { action: el.dataset.sim });
      $("#sandbox-popover").classList.add("hidden");
      if (el.dataset.sim === "reset") {
        lastPairingUrl = "";
        autoQrRequested = false;
        setIpadStage("choose");
        currentStep = 0;
      }
      await refreshState();
      showToast(`已执行：${el.textContent}`);
    } catch (err) {
      showToast(err.message, true);
    }
  });
});

// Step 1 actions
$("#btn-deploy-cf").addEventListener("click", async () => {
  const workerName = $("#worker-name").value.trim() || "verra";
  $("#btn-deploy-cf").disabled = true;
  try {
    await api("POST", "/api/cloudflare/deploy", { workerName });
    showToast("专属通道已建好，可以进入下一步！");
  } catch (err) {
    showToast(err.message, true);
  } finally {
    await refreshState();
  }
});

$("#btn-save-domain").addEventListener("click", async () => {
  const url = $("#custom-domain-input").value.trim();
  if (!url) return showToast("请输入完整的 https:// 域名", true);
  try {
    await api("POST", "/api/cloudflare/custom-domain", { url });
    closeAllModals();
    showToast("自定义域名验证通过，可以进入下一步！");
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

// Step 2 install Mac
$("#btn-install-mac").addEventListener("click", async () => {
  try {
    await api("POST", "/api/install-mac", {});
    showToast("澄镜主程序已装好");
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

// Step 3 mode picker & stages
$$("[data-pick-mode]").forEach((card) => {
  card.addEventListener("click", () => {
    $$("[data-pick-mode]").forEach((c) => c.classList.remove("selected"));
    card.classList.add("selected");
    ipadMode = card.dataset.pickMode;
  });
  card.addEventListener("dblclick", () => {
    ipadMode = card.dataset.pickMode;
    setIpadStage(ipadMode);
  });
});

$$("[data-ipad-stage]").forEach((el) => {
  el.addEventListener("click", () => setIpadStage(el.dataset.ipadStage));
});

async function refreshXcodeStatus(showNotice = false) {
  const pXcode = $("#xc-xcode");
  const pAcct = $("#xc-account");
  const pIpad = $("#xc-ipad");
  if (!pXcode) return;
  pXcode.className = "xc-pill xc-wait";
  pXcode.textContent = "Xcode 检测中…";
  pAcct.className = "xc-pill xc-wait";
  pAcct.textContent = "Apple ID 检测中…";
  pIpad.className = "xc-pill xc-wait";
  pIpad.textContent = "iPad 检测中…";
  try {
    const info = await api("GET", "/api/ipad/xcode-status");
    xcodeInspectLoaded = true;
    pXcode.className = `xc-pill ${info.xcodeInstalled ? "xc-ok" : "xc-warn"}`;
    pXcode.textContent = info.xcodeInstalled ? "✓ Xcode 已装" : "⚠ 需先装 Xcode";

    const hasTeam = Array.isArray(info.teams) && info.teams.length > 0;
    pAcct.className = `xc-pill ${hasTeam ? "xc-ok" : "xc-warn"}`;
    pAcct.textContent = hasTeam
      ? "✓ Apple ID 已就绪"
      : info.accountSignedIn
        ? "⚠ 需点手动打开同步团队"
        : "⚠ 需在 Xcode 登录 Apple ID";

    const reach = Array.isArray(info.reachableIpads) ? info.reachableIpads : [];
    const allIpads = Array.isArray(info.ipads) ? info.ipads : [];
    if (reach.length > 0) {
      pIpad.className = "xc-pill xc-ok";
      pIpad.textContent = `✓ 已连上 ${reach[0].name}`;
    } else if (allIpads.length > 0) {
      pIpad.className = "xc-pill xc-warn";
      pIpad.textContent = `⚠ ${allIpads[0].name} 离线（请插线或解锁）`;
    } else {
      pIpad.className = "xc-pill xc-warn";
      pIpad.textContent = "⚠ 未发现 iPad（请插线点信任）";
    }
    if (showNotice) showToast("已更新 Xcode 与 iPad 状态");
  } catch (err) {
    pXcode.className = "xc-pill xc-warn";
    pXcode.textContent = "检测失败，请重试";
    if (showNotice) showToast(err.message, true);
  }
}

$$("[data-native-tab]").forEach((tab) => {
  tab.addEventListener("click", () => {
    $$("[data-native-tab]").forEach((t) => t.classList.remove("active"));
    tab.classList.add("active");
    const key = tab.dataset.nativeTab;
    $$("[data-native-pane]").forEach((p) => p.classList.toggle("hidden", p.dataset.nativePane !== key));
    if (key === "xcode" && !xcodeInspectLoaded) {
      refreshXcodeStatus(false);
    }
  });
});

$$("[data-action='refresh-qr']").forEach((el) => el.addEventListener("click", () => generateQr(false)));
$$("[data-action='copy-qr']").forEach((el) => {
  el.addEventListener("click", async () => {
    if (!lastPairingUrl) return;
    try {
      await copyText(lastPairingUrl);
      showToast("配对链接已复制");
    } catch {
      showToast("复制失败，请直接扫码", true);
    }
  });
});

$("#btn-export-ipa").addEventListener("click", async () => {
  try {
    await api("POST", "/api/ipad/reveal-ipa", {});
    showToast("已导出安装包到「下载」文件夹");
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-xcode-install").addEventListener("click", async () => {
  try {
    lastXcodeTaskStatus = "running";
    await api("POST", "/api/ipad/xcode-install", {});
    showToast("开始导入并签装，请保持 iPad 连接…");
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-xcode-refresh").addEventListener("click", () => refreshXcodeStatus(true));

$("#btn-xcode-open").addEventListener("click", async () => {
  try {
    await api("POST", "/api/ipad/xcode-open", {});
    showToast("已导入干净工程并在 Xcode 中打开");
  } catch (err) {
    showToast(err.message, true);
  }
});

const ALTSTORE_SOURCE_URL =
  "https://raw.githubusercontent.com/WuTong260/verra/main/docs/altstore-source.json";

$("#btn-copy-altstore-url").addEventListener("click", async () => {
  try {
    await copyText(ALTSTORE_SOURCE_URL);
    showToast("AltStore 订阅源链接已复制，可直接贴入 AltStore");
  } catch {
    showToast("复制失败", true);
  }
});

$("#btn-copy-altstore").addEventListener("click", async () => {
  try {
    await copyText($("#altstore-pre").textContent || "");
    showToast("订阅源内容已复制");
  } catch {
    showToast("复制失败", true);
  }
});

// Step 4 actions
$("#devices-list").addEventListener("click", async (ev) => {
  const btn = ev.target.closest("[data-revoke]");
  if (!btn) return;
  try {
    await api("POST", "/api/pairing/revoke", { id: btn.dataset.revoke });
    showToast("已移除该设备");
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-clean-cache").addEventListener("click", async () => {
  try {
    await api("POST", "/api/cleanup-cache", {});
    showToast("临时文件已清理");
  } catch (err) {
    showToast(err.message, true);
  }
});

// Init
goStep(0);
refreshState();
setInterval(refreshState, 2000);
