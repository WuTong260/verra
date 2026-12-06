const csrfToken = document.querySelector('meta[name="verra-token"]')?.getAttribute("content") || "";
const APP_VERSION = "0.18.0";
const i18n = window.VERRA_LANG_API;
const tr = (...args) => i18n.tr(...args);

let currentStep = 0;
let ipadMode = "pwa";        // "pwa" | "native"
let ipadStage = "choose";    // "choose" | "pwa" | "native"
let latestState = null;
let lastPairingUrl = "";
let autoQrRequested = false;
let xcodeInspectLoaded = false;
let lastXcodeTaskStatus = "";
let turnBusy = false;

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
  const headers = {
    "X-Verra-Token": csrfToken,
    "X-Verra-Lang": i18n.get(),
  };
  if (body !== null) headers["Content-Type"] = "application/json";
  const res = await fetch(url, {
    method,
    headers,
    body: body !== null ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data.error || tr("req_failed", res.status));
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
  let maxUnlockedStep = 1;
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
    nextBtn.textContent = tr("btn_start");
  } else if (currentStep === 1) {
    nextBtn.textContent = tr("btn_next_mac");
    canProceed = prog.relayOk;
    if (!canProceed) hintText = tr("gate_relay");
  } else if (currentStep === 2) {
    nextBtn.textContent = tr("btn_start_continue");
    canProceed = prog.macReady;
    if (!canProceed) {
      const missing = [];
      if (!prog.macInstalled) missing.push(tr("gate_mac_miss_install"));
      if (!prog.permScreen) missing.push(tr("gate_mac_miss_screen"));
      if (!prog.permAccess) missing.push(tr("gate_mac_miss_access"));
      hintText = tr("gate_mac", missing);
    }
  } else if (currentStep === 3) {
    if (ipadStage === "choose") {
      nextBtn.textContent = tr("btn_next");
      canProceed = true;
    } else {
      nextBtn.textContent = tr("btn_view_done");
      canProceed = prog.ipadReady;
      if (!canProceed) hintText = tr("gate_ipad");
    }
  } else {
    nextBtn.textContent = tr("btn_finish_close");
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
  if (!s) return;
  latestState = s;
  const prog = computeProgress(s);

  $("#sandbox-widget").classList.toggle("hidden", s.mode !== "sandbox");
  $("#version-note").textContent = s.mode === "sandbox" ? tr("ver_sandbox", APP_VERSION) : `v${APP_VERSION}`;

  setNavDone(0, currentStep > 0 || prog.relayOk);
  setNavDone(1, prog.relayOk);
  setNavDone(2, prog.macReady);
  setNavDone(3, prog.ipadReady);
  setNavDone(4, prog.relayOk && prog.macReady && prog.ipadReady);

  // Step 1: Relay
  setTag($("#relay-pill"), prog.relayOk ? tr("tag_done_relay") : tr("tag_wait"), prog.relayOk ? "tag-ok" : "tag-wait");
  $("#btn-deploy-cf").disabled = Boolean(s.task.running);
  $("#btn-deploy-cf").textContent = s.task.running
    ? tr("s1_deploy_running")
    : prog.relayOk
      ? tr("s1_deploy_redeploy")
      : tr("s1_deploy_btn");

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

  // Step 1 optional TURN boost
  const turnOn = Boolean(s.relay.turnEnabled);
  const turnMasked = s.relay.turnKeyIdMasked || "";
  setTag($("#turn-status-pill"), turnOn ? tr("tag_turn_on") : tr("tag_turn_off"), turnOn ? "tag-ok" : "tag-muted");
  const turnBanner = $("#turn-active-banner");
  if (turnOn) {
    turnBanner.classList.remove("hidden");
    $("#turn-active-text").textContent = tr("turn_active_info", turnMasked);
  } else {
    turnBanner.classList.add("hidden");
  }
  if (!turnBusy) {
    $("#btn-turn-save").disabled = Boolean(s.task.running);
    $("#btn-turn-save").textContent = tr("s1_turn_save");
    $("#btn-turn-clear").disabled = Boolean(s.task.running) || !turnOn;
    $("#btn-turn-clear").textContent = tr("s1_turn_clear");
  }

  if (s.task.logs && s.task.logs.length > 0) {
    $("#deploy-status-line").classList.remove("hidden");
    $("#deploy-status-text").textContent = s.task.message || tr("log_recorded");
    $("#deploy-logs-pre").textContent = s.task.logs.join("\n");
  } else {
    $("#deploy-status-line").classList.add("hidden");
  }

  // Step 2: Mac App & Permissions
  setTag(
    $("#mac-pill"),
    prog.macReady ? tr("tag_mac_all_done") : tr("tag_mac_progress", prog.macDoneCount),
    prog.macReady ? "tag-ok" : "tag-wait"
  );
  $("#st-mac-inst").classList.toggle("hidden", !prog.macInstalled);
  $("#btn-install-mac").classList.toggle("hidden", prog.macInstalled);

  $("#st-perm-screen").classList.toggle("hidden", !prog.permScreen);
  $("#btn-perm-screen").classList.toggle("hidden", prog.permScreen);

  $("#st-perm-access").classList.toggle("hidden", !prog.permAccess);
  $("#btn-perm-access").classList.toggle("hidden", prog.permAccess);

  // Step 3: iPad Pairing
  const pairLabel = prog.ipadReady ? tr("tag_pair_done", prog.pairedCount) : tr("tag_pair_wait");
  const pairCls = prog.ipadReady ? "tag-ok" : "tag-wait";
  setTag($("#pwa-pair-tag"), pairLabel, pairCls);
  setTag($("#native-pair-tag"), pairLabel, pairCls);

  if (s.pairing.active?.qrSvg) {
    lastPairingUrl = s.pairing.active.url;
    $("#qr-box-pwa").innerHTML = s.pairing.active.qrSvg;
    $("#qr-box-native").innerHTML = s.pairing.active.qrSvg;
  }

  if (s.ipad.exportedIpaPath) {
    $("#ipa-note").textContent = tr("ipa_exported", s.ipad.exportedIpaPath);
  }
  setTag(
    $("#autorenew-tag"),
    s.ipad.autorenewConfigured ? tr("tag_autorenew_on") : tr("tag_autorenew_off"),
    s.ipad.autorenewConfigured ? "tag-ok" : "tag-wait"
  );

  // Xcode one-click install task status
  const xcLine = $("#xcode-status-line");
  const xcBtn = $("#btn-xcode-install");
  if (s.task && s.task.kind === "xcode_install") {
    xcLine.classList.remove("hidden");
    $("#xcode-status-text").textContent = s.task.message || "";
    $("#deploy-logs-pre").textContent = (s.task.logs || []).join("\n") || tr("log_empty");
    xcBtn.disabled = Boolean(s.task.running);
    xcBtn.textContent = s.task.running ? tr("s3_xc_installing") : tr("s3_xc_install");
    if (s.task.status !== lastXcodeTaskStatus) {
      if (s.task.status === "success") {
        showToast(tr("toast_xcode_done"));
        refreshXcodeStatus(false);
      } else if (s.task.status === "error") {
        showToast(s.task.message || tr("toast_xcode_fail"), true);
      }
      lastXcodeTaskStatus = s.task.status;
    }
  } else if (xcBtn) {
    xcBtn.disabled = Boolean(s.task && s.task.running);
    xcBtn.textContent = tr("s3_xc_install");
  }
  if (s.assets.altStoreSource) {
    $("#altstore-pre").textContent = JSON.stringify(s.assets.altStoreSource, null, 2);
  }

  // Step 4: Done & Devices
  const summaryRows = [
    { k: tr("sum_relay_k"), v: s.relay.url || tr("sum_relay_wait"), ok: prog.relayOk },
    { k: tr("sum_turn_k"), v: turnOn ? tr("sum_turn_on", turnMasked) : tr("sum_turn_off"), ok: turnOn },
    { k: tr("sum_mac_k"), v: prog.macReady ? tr("sum_mac_ok") : tr("sum_mac_wait"), ok: prog.macReady },
    { k: tr("sum_renew_k"), v: s.ipad.autorenewConfigured ? tr("sum_renew_ok") : tr("sum_renew_off"), ok: s.ipad.autorenewConfigured },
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
    devList.innerHTML = `<div class="group-row"><span class="sub-note" style="margin:0">${tr("no_devices")}</span></div>`;
  } else {
    devList.innerHTML = s.pairing.devices
      .map((d) => {
        const id = d.id || d.prefix || "unknown";
        const label = d.label || d.name || `iPad (${id})`;
        return `<div class="group-row">
          <div><span class="group-title">${label}</span> <code style="margin-left:6px">${id}</code></div>
          <button class="btn-danger-ghost" data-revoke="${id}">${tr("btn_revoke")}</button>
        </div>`;
      })
      .join("");
  }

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
    if (!silent) showToast(tr("toast_qr_refreshed"));
  } catch (err) {
    const safeMsg = String(err.message || tr("toast_qr_fail")).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const msg = `<span class="qr-err">${safeMsg}</span>`;
    $("#qr-box-pwa").innerHTML = msg;
    $("#qr-box-native").innerHTML = msg;
    if (!silent) showToast(err.message, true);
  }
}

// Language switch buttons
$$("[data-set-lang]").forEach((btn) => {
  btn.addEventListener("click", () => i18n.set(btn.dataset.setLang, true));
});
window.__verraOnLangChanged = () => {
  if (latestState) renderState(latestState);
  else updateGatingAndBottomBar();
  if (xcodeInspectLoaded) refreshXcodeStatus(false);
};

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
      showToast(tr("toast_close_win"));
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
      showToast(tr("toast_opened"));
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
      showToast(tr("toast_sim_done", el.textContent));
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
    showToast(tr("toast_cf_done"));
  } catch (err) {
    showToast(err.message, true);
  } finally {
    await refreshState();
  }
});

$("#btn-save-domain").addEventListener("click", async () => {
  const url = $("#custom-domain-input").value.trim();
  if (!url) return showToast(tr("toast_domain_need"), true);
  try {
    await api("POST", "/api/cloudflare/custom-domain", { url });
    closeAllModals();
    showToast(tr("toast_domain_ok"));
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-turn-save").addEventListener("click", async () => {
  const workerName = $("#worker-name").value.trim() || latestState?.relay?.workerName || "verra";
  const turnKeyId = $("#turn-key-id").value.trim();
  const turnApiToken = $("#turn-api-token").value.trim();
  if (!turnKeyId || !turnApiToken) {
    return showToast(tr("toast_turn_need_fields"), true);
  }
  turnBusy = true;
  $("#btn-turn-save").disabled = true;
  $("#btn-turn-clear").disabled = true;
  $("#btn-turn-save").textContent = tr("s1_turn_saving");
  try {
    const res = await api("POST", "/api/cloudflare/turn", {
      action: "save",
      workerName,
      turnKeyId,
      turnApiToken,
    });
    $("#turn-api-token").value = "";
    showToast(res.message || tr("toast_turn_saved"));
  } catch (err) {
    showToast(err.message, true);
  } finally {
    turnBusy = false;
    await refreshState();
  }
});

$("#btn-turn-clear").addEventListener("click", async () => {
  const workerName = $("#worker-name").value.trim() || latestState?.relay?.workerName || "verra";
  turnBusy = true;
  $("#btn-turn-save").disabled = true;
  $("#btn-turn-clear").disabled = true;
  $("#btn-turn-clear").textContent = tr("s1_turn_clearing");
  try {
    const res = await api("POST", "/api/cloudflare/turn", {
      action: "clear",
      workerName,
    });
    $("#turn-key-id").value = "";
    $("#turn-api-token").value = "";
    showToast(res.message || tr("toast_turn_cleared"));
  } catch (err) {
    showToast(err.message, true);
  } finally {
    turnBusy = false;
    await refreshState();
  }
});

// Step 2 install Mac
$("#btn-install-mac").addEventListener("click", async () => {
  try {
    await api("POST", "/api/install-mac", {});
    showToast(tr("toast_mac_installed"));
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
  pXcode.textContent = tr("xc_check_xcode");
  pAcct.className = "xc-pill xc-wait";
  pAcct.textContent = tr("xc_check_account");
  pIpad.className = "xc-pill xc-wait";
  pIpad.textContent = tr("xc_check_ipad");
  try {
    const info = await api("GET", "/api/ipad/xcode-status");
    xcodeInspectLoaded = true;
    pXcode.className = `xc-pill ${info.xcodeInstalled ? "xc-ok" : "xc-warn"}`;
    pXcode.textContent = info.xcodeInstalled ? tr("xc_ok_xcode") : tr("xc_warn_xcode");

    const hasTeam = Array.isArray(info.teams) && info.teams.length > 0;
    pAcct.className = `xc-pill ${hasTeam ? "xc-ok" : "xc-warn"}`;
    pAcct.textContent = hasTeam
      ? tr("xc_ok_acct")
      : info.accountSignedIn
        ? tr("xc_warn_acct_sync")
        : tr("xc_warn_acct_login");

    const reach = Array.isArray(info.reachableIpads) ? info.reachableIpads : [];
    const allIpads = Array.isArray(info.ipads) ? info.ipads : [];
    if (reach.length > 0) {
      pIpad.className = "xc-pill xc-ok";
      pIpad.textContent = tr("xc_ok_ipad", reach[0].name);
    } else if (allIpads.length > 0) {
      pIpad.className = "xc-pill xc-warn";
      pIpad.textContent = tr("xc_warn_ipad_off", allIpads[0].name);
    } else {
      pIpad.className = "xc-pill xc-warn";
      pIpad.textContent = tr("xc_warn_ipad_none");
    }
    if (showNotice) showToast(tr("toast_xcode_updated"));
  } catch (err) {
    pXcode.className = "xc-pill xc-warn";
    pXcode.textContent = tr("xc_check_fail");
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
      showToast(tr("toast_qr_copied"));
    } catch {
      showToast(tr("toast_copy_fail_qr"), true);
    }
  });
});

$("#btn-export-ipa").addEventListener("click", async () => {
  try {
    await api("POST", "/api/ipad/reveal-ipa", {});
    showToast(tr("toast_ipa_exported"));
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-xcode-install").addEventListener("click", async () => {
  try {
    lastXcodeTaskStatus = "running";
    await api("POST", "/api/ipad/xcode-install", {});
    showToast(tr("toast_xcode_started"));
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-xcode-refresh").addEventListener("click", () => refreshXcodeStatus(true));

$("#btn-xcode-open").addEventListener("click", async () => {
  try {
    await api("POST", "/api/ipad/xcode-open", {});
    showToast(tr("toast_xcode_opened"));
  } catch (err) {
    showToast(err.message, true);
  }
});

const ALTSTORE_SOURCE_URL =
  "https://raw.githubusercontent.com/WuTong260/verra/main/docs/altstore-source.json";

$("#btn-copy-altstore-url").addEventListener("click", async () => {
  try {
    await copyText(ALTSTORE_SOURCE_URL);
    showToast(tr("toast_alt_url_copied"));
  } catch {
    showToast(tr("toast_copy_fail"), true);
  }
});

$("#btn-copy-altstore").addEventListener("click", async () => {
  try {
    await copyText($("#altstore-pre").textContent || "");
    showToast(tr("toast_alt_json_copied"));
  } catch {
    showToast(tr("toast_copy_fail"), true);
  }
});

// Step 4 actions
$("#devices-list").addEventListener("click", async (ev) => {
  const btn = ev.target.closest("[data-revoke]");
  if (!btn) return;
  try {
    await api("POST", "/api/pairing/revoke", { id: btn.dataset.revoke });
    showToast(tr("toast_revoked"));
    await refreshState();
  } catch (err) {
    showToast(err.message, true);
  }
});

$("#btn-clean-cache").addEventListener("click", async () => {
  try {
    await api("POST", "/api/cleanup-cache", {});
    showToast(tr("toast_cleaned"));
  } catch (err) {
    showToast(err.message, true);
  }
});

// Init
i18n.apply();
goStep(0);
refreshState();
setInterval(refreshState, 2000);
