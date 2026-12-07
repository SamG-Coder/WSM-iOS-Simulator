'use strict';

const $ = (s) => document.querySelector(s);
let toastTimer = null;

function toast(msg) {
  const el = $('#toast');
  el.textContent = msg;
  el.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.hidden = true; }, 3500);
}

async function api(method, path, body) {
  const opts = { method };
  if (body !== undefined) opts.body = body;
  const r = await fetch(path, opts);
  const text = await r.text();
  try { return { ok: r.ok, status: r.status, data: JSON.parse(text) }; }
  catch { return { ok: r.ok, status: r.status, data: text }; }
}

async function loadStatus() {
  const res = await api('GET', '/api/vm/status');
  if (!res.ok || !res.data) return;
  const s = res.data;
  const state = s.state || 'unknown';
  const dot = $('#status');
  dot.dataset.state = state;
  const labels = {
    not_installed: 'Runtime not installed',
    stopped: 'Runtime stopped',
    starting: 'Starting runtime…',
    waiting_for_guest: 'Booting macOS…',
    setup_attention: 'macOS setup needs attention',
    ready: 'Runtime ready',
    paused: 'Runtime sleeping',
    stopping: 'Stopping runtime…'
  };
  $('#status-text').textContent = labels[state] || state;
  $('#rt-state').textContent = labels[state] || state;
  $('#rt-toggle').textContent = state === 'paused' ? 'Resume' : 'Sleep';
  if (s.working_set_mb !== undefined) {
    $('#rt-mem').textContent = `${s.working_set_mb} MB active`;
  }
  const action = $('#status-action');
  if (state === 'not_installed') {
    action.hidden = false;
    action.textContent = 'Run setup';
    action.onclick = () => { location.href = '/setup'; };
  } else {
    action.hidden = true;
  }
}

async function loadDevices() {
  const root = $('#devices-root');
  const empty = $('#empty');
  const res = await api('GET', '/api/simulator/devices');
  if (!res.ok || !res.data || !res.data.devices) {
    root.innerHTML = '';
    empty.hidden = false;
    $('#count').hidden = true;
    $('#empty-msg').textContent = (res.data && res.data.error) || 'Start the runtime and install Xcode to see iOS Simulator devices.';
    return;
  }
  const groups = Object.entries(res.data.devices)
    .filter(([rt, list]) => rt.includes('iOS') && Array.isArray(list) && list.some(d => d.isAvailable !== false));
  if (!groups.length) {
    root.innerHTML = '';
    empty.hidden = false;
    $('#count').hidden = true;
    $('#empty-msg').textContent = 'No iOS Simulator runtimes found. Install an iOS Simulator runtime in Xcode.';
    return;
  }
  empty.hidden = true;
  let total = 0;
  root.innerHTML = '';
  for (const [runtimeKey, devices] of groups) {
    const avail = devices.filter(d => d.isAvailable !== false);
    if (!avail.length) continue;
    total += avail.length;
    const label = runtimeKey.replace(/^com\.apple\.CoreSimulator\.SimRuntime\./, '').replace(/-/g, ' ');
    const sec = document.createElement('section');
    sec.className = 'sim-group';
    const h3 = document.createElement('h3');
    h3.textContent = label;
    sec.appendChild(h3);
    const grid = document.createElement('div');
    grid.className = 'sim-list';
    for (const d of avail) {
      const booted = d.state === 'Booted';
      const card = document.createElement('div');
      card.className = 'sim-card' + (booted ? ' booted' : '');
      card.innerHTML = `
        <div class="sim-card-top">
          <span class="sim-name"></span>
          <span class="sim-badge"></span>
        </div>
        <div class="sim-udid"></div>
        <div class="sim-actions">
          <button class="btn primary" data-act="launch">${booted ? 'Focus' : 'Boot & Open'}</button>
          ${booted ? '<button class="btn" data-act="shutdown">Shut down</button>' : ''}
          <button class="btn" data-act="erase">Erase</button>
        </div>`;
      card.querySelector('.sim-name').textContent = d.name;
      card.querySelector('.sim-badge').textContent = d.state;
      card.querySelector('.sim-udid').textContent = d.udid;
      card.querySelector('[data-act="launch"]').onclick = async () => {
        toast(`Launching ${d.name}…`);
        const r = await api('POST', '/api/simulator/launch', d.udid);
        if (!r.ok) toast(r.data.error || 'Failed to launch simulator');
        else setTimeout(loadDevices, 2500);
      };
      const sd = card.querySelector('[data-act="shutdown"]');
      if (sd) sd.onclick = async () => {
        await api('POST', '/api/simulator/shutdown', d.udid);
        toast(`Shut down ${d.name}`);
        loadDevices();
      };
      card.querySelector('[data-act="erase"]').onclick = async () => {
        if (!confirm(`Erase all data on ${d.name}?`)) return;
        await api('POST', '/api/simulator/erase', d.udid);
        toast(`Erased ${d.name}`);
        loadDevices();
      };
      grid.appendChild(card);
    }
    sec.appendChild(grid);
    root.appendChild(sec);
  }
  const c = $('#count');
  c.textContent = String(total);
  c.hidden = total === 0;
}

async function loadResources() {
  const res = await api('GET', '/api/settings/resources');
  if (!res.ok || !res.data) return;
  const r = res.data;
  $('#resources-row').hidden = false;
  const memSel = $('#res-memory');
  const cpuSel = $('#res-cpus');
  memSel.innerHTML = '';
  cpuSel.innerHTML = '';
  const maxGb = Math.max(8, Math.floor((r.max_mib || 16384) / 1024));
  for (let gb = 4; gb <= maxGb; gb += 2) {
    const opt = new Option(`${gb} GB`, String(gb * 1024));
    if (Math.round((r.memory_mib || 8192) / 1024) === gb) opt.selected = true;
    memSel.add(opt);
  }
  const maxCpu = Math.min(16, r.max_cpus || r.host_cpus || 8);
  for (let c = 2; c <= maxCpu; c += 2) {
    const opt = new Option(`${c} cores`, String(c));
    if ((r.cpus || 8) === c) opt.selected = true;
    cpuSel.add(opt);
  }
  const enable = () => { $('#res-apply').disabled = false; };
  memSel.onchange = enable;
  cpuSel.onchange = enable;
  $('#preset-8g').onclick = () => { memSel.value = '8192'; cpuSel.value = '6'; enable(); };
  $('#preset-12g').onclick = () => { memSel.value = String(Math.min(12288, maxGb * 1024)); cpuSel.value = String(Math.min(8, maxCpu)); enable(); };
  $('#res-apply').onclick = async () => {
    const out = await api('POST', '/api/settings/resources', `${cpuSel.value} ${memSel.value}`);
    if (out.ok) {
      $('#res-apply').disabled = true;
      toast(out.data.restart_needed ? 'Saved. Restart runtime to apply.' : 'Resources updated.');
    } else toast(out.data.error || 'Failed to update resources');
  };
}

async function loadSettings() {
  const scale = await api('GET', '/api/settings/ui-scale');
  if (scale.ok && scale.data && scale.data.value) $('#ui-scale-select').value = scale.data.value;
  const idle = await api('GET', '/api/settings/idle-shutdown');
  if (idle.ok && idle.data) {
    const on = !!idle.data.enabled;
    const btn = $('#idle-shutdown-toggle');
    btn.setAttribute('aria-pressed', on ? 'true' : 'false');
    btn.textContent = on ? 'On' : 'Off';
  }
}

function toggleSettings(open) {
  $('#settings').setAttribute('aria-hidden', open ? 'false' : 'true');
  $('#settings').classList.toggle('open', open);
  $('#scrim').hidden = !open;
}

$('#open-settings').onclick = () => toggleSettings(true);
$('#close-settings').onclick = () => toggleSettings(false);
$('#scrim').onclick = () => toggleSettings(false);

$('#launch-sim').onclick = async () => {
  toast('Launching iOS Simulator…');
  const r = await api('POST', '/api/simulator/launch', '');
  if (!r.ok) toast(r.data.error || 'Could not launch Simulator');
  else setTimeout(loadDevices, 3000);
};
$('#empty-launch').onclick = async () => {
  toast('Starting macOS runtime…');
  await api('POST', '/api/vm/start');
  setTimeout(() => { loadStatus(); loadDevices(); }, 2500);
};
$('#install-xcode').onclick = async () => {
  const r = await api('POST', '/api/dialog/pick-app');
  if (r.ok && r.data && r.data.path) {
    toast('Installing Xcode…');
    await api('POST', '/api/apps/install', r.data.path);
  }
};
$('#tune-sim').onclick = async () => {
  await api('POST', '/api/simulator/tune');
  toast('Running aggressive iOS Simulator optimizer…');
};
$('#refresh-sim').onclick = () => { loadStatus(); loadDevices(); };
$('#shutdown-all').onclick = async () => {
  await api('POST', '/api/simulator/shutdown', 'all');
  toast('Shut down all simulator devices');
  loadDevices();
};
$('#open-url').onclick = async () => {
  const url = $('#sim-url').value.trim();
  if (!url) return;
  const r = await api('POST', '/api/simulator/openurl', url);
  toast(r.ok ? 'Opened URL in Simulator' : (r.data.error || 'Failed to open URL'));
};
$('#rt-toggle').onclick = async () => {
  const st = $('#status').dataset.state;
  await api('POST', st === 'paused' ? '/api/vm/start' : '/api/vm/sleep');
  setTimeout(loadStatus, 1000);
};
$('#rt-stop').onclick = async () => {
  await api('POST', '/api/vm/stop');
  setTimeout(loadStatus, 1500);
};
$('#ui-scale-select').onchange = async (e) => {
  await api('POST', '/api/settings/ui-scale', e.target.value);
  toast('Display scale updated');
};
$('#idle-shutdown-toggle').onclick = async () => {
  const btn = $('#idle-shutdown-toggle');
  const next = btn.getAttribute('aria-pressed') !== 'true';
  const r = await api('POST', '/api/settings/idle-shutdown', next ? 'on' : 'off');
  if (r.ok) {
    btn.setAttribute('aria-pressed', next ? 'true' : 'false');
    btn.textContent = next ? 'On' : 'Off';
    toast(next ? 'Idle shutdown enabled' : 'Idle shutdown disabled');
  }
};
$('#free-space').onclick = async () => {
  const r = await api('POST', '/api/vm/compact');
  toast(r.ok ? 'Disk compaction scheduled for next idle.' : 'Could not schedule compaction');
};
$('#export-report').onclick = async () => {
  const r = await api('POST', '/api/diagnostics/export');
  toast(r.ok ? `Saved report: ${r.data.path || 'Desktop'}` : 'Export failed');
};

loadStatus();
loadDevices();
loadResources();
loadSettings();
setInterval(loadStatus, 3000);
